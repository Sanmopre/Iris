@tool
class_name ThermalEffect
extends CompositorEffect
## Fake infrared (thermal) image for one camera: turns the rendered scene into apparent temperatures and draws
## them as a thermal sensor would. Not a radiometric simulation: plausible looks from what the frame already has.
##
## Pass 1, temperature (0 cold .. 1 hot) per pixel:
##   sky      cold, warmer towards the horizon (longer path through warm air); clouds warmer than clear sky.
##   ground   a base by material, guessed from the colour (vegetation green, water blue, the rest bare / built),
##            different by day and by night (water is the coolest by day and the warmest at night); plus solar
##            loading by day: surfaces facing the sun and not in shadow are warmer. Image detail is kept.
##   heat     marker meshes drawn only for thermal cameras (Infrared.LAYER) carry their own temperature, encoded
##            as colour (heat, 0, 1) * MARKER, so blending at their edges keeps the ratio: entities' skin, engines,
##            flares. Exhaust plumes are added as (0, heat * density * MARKER, 0): heat on top of the background.
##   air      everything fades towards the air's temperature with distance.
## Pass 2, sensor: slight optical blur, glare around hot spots, white hot or black hot, gain and level (around
## the typical ground temperature, a crude automatic gain control), noise
## with fixed-pattern column stripes, vignette.
##
## The camera needs a linear tonemap for the values to reach the screen as written (Infrared sets this up).

## Marker colour: heat markers are drawn as (heat * MARKER, 0, MARKER) in linear HDR (see Infrared).
const MARKER := 10000.0

const COMMON := """
#version 450
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
layout(set = 0, binding = 3, std430) restrict readonly buffer View {
	mat4 inv_projection;
	mat4 cam_to_world;  // engine space
	vec4 sun;           // xyz engine-space direction to the sun, w daylight 0..1
	vec4 sensor;        // x gain, y level, z polarity (0 white hot, 1 black hot), w noise
	vec4 misc;          // x frame, y attenuation distance (m), z marker colour, w glare
	vec4 extra;         // x luminance of a white surface under the scene's illuminance (display units)
} v;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}
"""

const TEMPERATURE := COMMON + """
layout(set = 0, binding = 0, rgba16f) uniform restrict readonly image2D color_image;
layout(set = 0, binding = 1) uniform sampler2D depth_texture;
layout(set = 0, binding = 2) uniform sampler2D normal_texture;
layout(set = 0, binding = 4, rgba16f) uniform restrict writeonly image2D temp_image;

void main() {
	ivec2 id = ivec2(gl_GlobalInvocationID.xy);
	ivec2 size = imageSize(color_image);
	if (id.x >= size.x || id.y >= size.y) {
		return;
	}
	vec2 uv = (vec2(id) + 0.5) / vec2(size);
	vec4 c = imageLoad(color_image, id);
	float depth = textureLod(depth_texture, uv, 0.0).r;
	float day = v.sun.w;
	vec3 cam = v.cam_to_world[3].xyz;
	// View ray (and the surface position when there is one)
	vec4 view_pos = v.inv_projection * vec4(uv * 2.0 - 1.0, max(depth, 1e-7), 1.0);
	view_pos.xyz /= view_pos.w;
	vec3 world = (v.cam_to_world * vec4(view_pos.xyz, 1.0)).xyz;
	vec3 dir = normalize(world - cam);
	float air = mix(0.24, 0.32, day);

	// Exhaust plumes are added in green only (Infrared's plume shader): heat added on top of what is behind.
	// Over a heat marker (green 0) all the green is plume; elsewhere what is far above a natural green.
	float plume = 0.0;
	if (c.b > v.misc.z * 0.05) {
		plume = c.g / v.misc.z;
		c.g = 0.0;
	} else {
		float excess = c.g - 1.5 * max(c.r, c.b);
		if (excess > 1.0 + 4.0 * max(c.r, c.b)) {
			plume = excess / v.misc.z;
			c.g = 0.5 * (c.r + c.b); // the background's green is lost: grey
		}
	}
	float mx = max(c.r, max(c.g, c.b));
	float mn = min(c.r, min(c.g, c.b));
	float lum = dot(c.rgb, vec3(0.2126, 0.7152, 0.0722));
	float t;
	if (c.b > v.misc.z * 0.05) {
		// Heat marker (possibly behind smoke): heat = r / b * MARKER, coverage = b / MARKER
		float heat = clamp(c.r / c.b, 0.0, 1.2);
		float cover = clamp(c.b / v.misc.z, 0.0, 1.0);
		t = mix(air, heat, cover);
		float dist = length(world - cam);
		t = mix(t, air, (1.0 - exp(-dist / v.misc.y)) * 0.6);
	} else if (depth <= 0.0) {
		// Sky: cold overhead, warmer near the horizon; clouds (grey or white, not blue) warmer
		float el = max(dir.y, 0.0);
		t = mix(0.03, 0.08, day) + 0.22 * pow(1.0 - el, 5.0);
		float sat = mx > 1e-5 ? (mx - mn) / mx : 0.0;
		float cloud = (1.0 - smoothstep(0.08, 0.35, sat)) * smoothstep(0.0, 0.05, mx);
		t = mix(t, mix(0.22, 0.30, day) - 0.08 * el, cloud * 0.85);
	} else {
		vec3 n = normalize(textureLod(normal_texture, uv, 0.0).xyz * 2.0 - 1.0);
		vec3 normal = normalize(mat3(v.cam_to_world) * n);
		// Material from the hue (independent of the light): vegetation, water, the rest bare or built
		vec3 k = c.rgb / max(mx, 1e-12);
		float veg = clamp((k.g - max(k.r, k.b)) * 5.0, 0.0, 1.0);
		float water = clamp((k.b - max(k.r, k.g * 0.92)) * 4.0, 0.0, 1.0);
		float bare = clamp(1.0 - veg - water, 0.0, 1.0);
		// Apparent albedo: luminance over that of a white surface under the scene's illuminance
		float albedo = clamp(lum / max(v.extra.x, 1e-12), 0.0, 1.5);
		float by_day = bare * 0.46 + veg * 0.36 + water * 0.27;
		float by_night = bare * 0.33 + veg * 0.27 + water * 0.40;
		t = mix(by_night, by_day, day);
		// Solar loading: lit faces towards the sun; darker surfaces absorb more (shadows read as cool:
		// they look dark but are not lit)
		float sunlit = clamp(dot(normal, normalize(v.sun.xyz)), 0.0, 1.0);
		float lit = smoothstep(0.02, 0.12, albedo);
		t += day * 0.26 * sunlit * lit * (1.1 - albedo) * (1.0 - 0.5 * veg - 0.8 * water);
		// Dark, dense surfaces (asphalt, roofs, built-up areas) keep the heat at night
		t += (1.0 - day) * 0.12 * bare * (0.35 - clamp(albedo, 0.0, 0.7));
		// Horizontal surfaces lose heat to the cold sky at night
		t -= (1.0 - day) * 0.03 * clamp(normal.y, 0.0, 1.0) * (1.0 - water);
		// Texture: local contrast of the scene, so fields, streets and roofs stay readable
		float around = 0.0;
		for (int i = 0; i < 4; i++) {
			ivec2 o = ivec2(i < 2 ? (i == 0 ? 3 : -3) : 0, i >= 2 ? (i == 2 ? 3 : -3) : 0);
			vec3 cn = imageLoad(color_image, clamp(id + o, ivec2(0), size - 1)).rgb;
			around += dot(cn, vec3(0.2126, 0.7152, 0.0722));
		}
		float local = log2(max(lum, 1e-12) / max(around * 0.25, 1e-12));
		t += 0.035 * clamp(local, -1.5, 1.5) * mix(1.0, -0.6, (1.0 - day) * bare);
		float dist = length(world - cam);
		t = mix(t, air, 1.0 - exp(-dist / v.misc.y));
	}
	t += clamp(plume, 0.0, 1.0) * (1.0 - t);
	float hot = max(t - 0.7, 0.0) * 3.0;
	imageStore(temp_image, id, vec4(t, hot, 0.0, 1.0));
}
"""

const SENSOR := COMMON + """
layout(set = 0, binding = 0, rgba16f) uniform restrict writeonly image2D color_image;
layout(set = 0, binding = 4, rgba16f) uniform restrict readonly image2D temp_image;

float temp_at(ivec2 p, ivec2 size) {
	return imageLoad(temp_image, clamp(p, ivec2(0), size - 1)).r;
}

void main() {
	ivec2 id = ivec2(gl_GlobalInvocationID.xy);
	ivec2 size = imageSize(temp_image);
	if (id.x >= size.x || id.y >= size.y) {
		return;
	}
	// Optics: a little softer than the visible image
	float t = temp_at(id, size) * 0.6 + 0.1 * (temp_at(id + ivec2(1, 0), size) + temp_at(id - ivec2(1, 0), size)
			+ temp_at(id + ivec2(0, 1), size) + temp_at(id - ivec2(0, 1), size));
	// Glare around hot spots
	float glare = 0.0;
	for (int y = -4; y <= 4; y++) {
		for (int x = -4; x <= 4; x++) {
			float h = imageLoad(temp_image, clamp(id + ivec2(x, y), ivec2(0), size - 1)).g;
			glare = max(glare, h * exp(-float(x * x + y * y) / 6.0));
		}
	}
	t += glare * v.misc.w * (1.0 - t);
	if (v.sensor.z > 0.5) {
		t = 1.0 - t;
	}
	// Automatic level: the scene's typical ground temperature at mid grey (cooler at night)
	float mid = mix(0.31, 0.42, v.sun.w);
	if (v.sensor.z > 0.5) {
		mid = 1.0 - mid;
	}
	float value = (t - mid) * v.sensor.x + 0.5 + v.sensor.y;
	// Sensor noise: temporal grain and fixed-pattern column stripes
	float frame = v.misc.x;
	value += (hash(vec2(id) + fract(frame * 0.618) * 97.0) - 0.5) * v.sensor.w;
	value += (hash(vec2(float(id.x), 7.0)) - 0.5) * v.sensor.w * 0.25;
	vec2 uv = (vec2(id) + 0.5) / vec2(size) - 0.5;
	value *= 1.0 - 0.18 * pow(length(uv) * 1.35, 3.0);
	value = clamp(value, 0.0, 1.0);
	// Linear output (the camera's tonemap is linear; the screen applies sRGB): pre-compensate
	imageStore(color_image, id, vec4(vec3(pow(value, 2.2)), 1.0));
}
"""

## Sensor settings (per camera).
@export var gain := 1.6
@export var level := 0.0
@export var black_hot := false
@export_range(0.0, 0.2) var noise := 0.035
## Distance (m) over which the air's own emission takes over (larger = clearer air).
@export var attenuation_distance := 30000.0
## Strength of the glare around hot spots.
@export_range(0.0, 1.0) var glare := 0.6

## Set every frame by Infrared.
var sun_direction := Vector3.UP
var daylight := 1.0
## Luminance (display units) of a white surface lit by the scene's illuminance: to tell dark from bright surfaces
## whatever the light.
var white_luminance := 1.0

var _rd: RenderingDevice
var _shader_t := RID()
var _shader_s := RID()
var _pipeline_t := RID()
var _pipeline_s := RID()
var _sampler := RID()
var _view_buffer := RID()
var _temp := RID()
var _temp_size := Vector2i.ZERO
var _failed := false
var _frame := 0


func _init() -> void:
	effect_callback_type = EFFECT_CALLBACK_TYPE_POST_TRANSPARENT
	access_resolved_color = true
	access_resolved_depth = true
	needs_normal_roughness = true


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _rd != null:
		for rid in [_pipeline_t, _pipeline_s, _shader_t, _shader_s, _sampler, _view_buffer, _temp]:
			if rid.is_valid():
				_rd.free_rid(rid)


func _compile(code: String, label: String) -> RID:
	var source := RDShaderSource.new()
	source.language = RenderingDevice.SHADER_LANGUAGE_GLSL
	source.source_compute = code
	var spirv := _rd.shader_compile_spirv_from_source(source)
	if spirv.compile_error_compute != "":
		push_error("ThermalEffect: %s shader failed to compile:\n%s" % [label, spirv.compile_error_compute])
		return RID()
	return _rd.shader_create_from_spirv(spirv, label)


func _ensure_pipeline() -> bool:
	if _pipeline_s.is_valid():
		return true
	if _failed:
		return false
	_rd = RenderingServer.get_rendering_device()
	if _rd == null:
		_failed = true
		return false
	_shader_t = _compile(TEMPERATURE, "thermal_temperature")
	_shader_s = _compile(SENSOR, "thermal_sensor")
	if not _shader_t.is_valid() or not _shader_s.is_valid():
		_failed = true
		return false
	_pipeline_t = _rd.compute_pipeline_create(_shader_t)
	_pipeline_s = _rd.compute_pipeline_create(_shader_s)
	var sampler_state := RDSamplerState.new()
	sampler_state.mag_filter = RenderingDevice.SAMPLER_FILTER_NEAREST
	sampler_state.min_filter = RenderingDevice.SAMPLER_FILTER_NEAREST
	_sampler = _rd.sampler_create(sampler_state)
	_view_buffer = _rd.storage_buffer_create(52 * 4)
	return true


func _ensure_temp(size: Vector2i) -> void:
	if _temp.is_valid() and _temp_size == size:
		return
	if _temp.is_valid():
		_rd.free_rid(_temp)
	var format := RDTextureFormat.new()
	format.format = RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT
	format.width = size.x
	format.height = size.y
	format.usage_bits = RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT
	_temp = _rd.texture_create(format, RDTextureView.new())
	_temp_size = size


func _render_callback(callback_type: int, render_data: RenderData) -> void:
	if callback_type != effect_callback_type or not _ensure_pipeline():
		return
	var buffers := render_data.get_render_scene_buffers() as RenderSceneBuffersRD
	var scene_data := render_data.get_render_scene_data() as RenderSceneDataRD
	if buffers == null or scene_data == null:
		return
	var size := buffers.get_internal_size()
	if size.x == 0 or size.y == 0:
		return
	if not buffers.has_texture(&"forward_clustered", &"normal_roughness"):
		return
	_ensure_temp(size)
	_frame += 1
	var normal_texture := buffers.get_texture(&"forward_clustered", &"normal_roughness")
	var cam := scene_data.get_cam_transform()
	for view in buffers.get_view_count():
		var inv_projection := scene_data.get_view_projection(view).inverse()
		var data := PackedFloat32Array()
		for c in 4:
			var column: Vector4 = inv_projection[c]
			data.append_array([column.x, column.y, column.z, column.w])
		var b := cam.basis
		data.append_array([b.x.x, b.x.y, b.x.z, 0.0, b.y.x, b.y.y, b.y.z, 0.0, b.z.x, b.z.y, b.z.z, 0.0,
				cam.origin.x, cam.origin.y, cam.origin.z, 1.0])
		data.append_array([sun_direction.x, sun_direction.y, sun_direction.z, daylight,
				gain, level, 1.0 if black_hot else 0.0, noise,
				float(_frame % 100000), attenuation_distance, MARKER, glare,
				white_luminance, 0.0, 0.0, 0.0])
		var bytes := data.to_byte_array()
		_rd.buffer_update(_view_buffer, 0, bytes.size(), bytes)

		var color := buffers.get_color_layer(view)
		var groups := Vector2i(ceili(size.x / 8.0), ceili(size.y / 8.0))
		var uniforms_t: Array[RDUniform] = [
			_uniform(RenderingDevice.UNIFORM_TYPE_IMAGE, 0, [color]),
			_uniform(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 1, [_sampler, buffers.get_depth_layer(view)]),
			_uniform(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 2, [_sampler, normal_texture]),
			_uniform(RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER, 3, [_view_buffer]),
			_uniform(RenderingDevice.UNIFORM_TYPE_IMAGE, 4, [_temp]),
		]
		var uniforms_s: Array[RDUniform] = [
			_uniform(RenderingDevice.UNIFORM_TYPE_IMAGE, 0, [color]),
			_uniform(RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER, 3, [_view_buffer]),
			_uniform(RenderingDevice.UNIFORM_TYPE_IMAGE, 4, [_temp]),
		]
		var set_t := UniformSetCacheRD.get_cache(_shader_t, 0, uniforms_t)
		var set_s := UniformSetCacheRD.get_cache(_shader_s, 0, uniforms_s)
		var list := _rd.compute_list_begin()
		_rd.compute_list_bind_compute_pipeline(list, _pipeline_t)
		_rd.compute_list_bind_uniform_set(list, set_t, 0)
		_rd.compute_list_dispatch(list, groups.x, groups.y, 1)
		_rd.compute_list_add_barrier(list)
		_rd.compute_list_bind_compute_pipeline(list, _pipeline_s)
		_rd.compute_list_bind_uniform_set(list, set_s, 0)
		_rd.compute_list_dispatch(list, groups.x, groups.y, 1)
		_rd.compute_list_end()


static func _uniform(type: int, binding: int, ids: Array) -> RDUniform:
	var u := RDUniform.new()
	u.uniform_type = type
	u.binding = binding
	for id in ids:
		u.add_id(id)
	return u
