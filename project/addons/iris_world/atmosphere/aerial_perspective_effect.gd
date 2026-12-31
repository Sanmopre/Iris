@tool
class_name AerialPerspectiveEffect
extends CompositorEffect
## Aerial perspective: the atmosphere between the camera and every opaque surface.
## color = color * transmittance + in-scattered light, ray-marched per pixel from the
## depth buffer with the Atmosphere node's LUTs (haze included: it is part of the medium).
## Sky pixels (depth = 0, reversed Z) get no air: the sky shader already contains it.
##
## The fog layer (Atmosphere fog_*) is analytic: the length of each ray inside the fog shell gives its
## transmittance, and the fog's own light (sun, moon, skylight, lit ground) is added in its place, the sky
## included. The air behind the fog is applied first, then the fog, then the air in front of it.
##
## Cloud shadows (VolumetricClouds' shadow map): each surface keeps its skylight and loses the sunlight the clouds
## block, estimated from its normal (normal-roughness buffer) and the sun's and sky's light at it. The fog's light is
## shaded the same way.
##
## Sunbeams (SunShade): the sun's light that mountains and clouds keep from the air is worked out at half the resolution
## with few steps, each of 16 neighbours at other places (SHADED), and taken out of the picture at full resolution, from
## neighbours at the same distance. Beyond the sun's shadow map the mountains also shade the land.
##
## Created and fed by Atmosphere (atmosphere.gd); runs before transparent objects.

const LutShaders := preload("atmosphere_lut_shaders.gd")
const ShadeShaders := preload("sun_shade_shaders.gd")

## Distance (km) that stands for the sky, and how far the shade in the air is looked at.
const DEFINES := "#define USE_MULTISCATTERING\n#define SHADE_AT 9\n#define SKY_KM 10000.0\n#define SHADE_KM 90.0\n"
const VIEW := """
layout(set = 0, binding = 4) uniform sampler2D depth_texture;
layout(set = 0, binding = 5, std430) restrict readonly buffer View {
	mat4 inv_projection;
	mat4 cam_to_world;  // engine space, metres
	vec4 sun;           // xyz engine-space direction to the sun, w luminance scale
	vec4 settings;      // x max steps, y km per engine metre, z strength, w camera radius (km)
	vec4 moon;          // xyz engine-space direction to the moon, w moon/sun illuminance ratio
	vec4 shadow;        // cloud shadow map: xyz centre of its square (engine, on the plane of the lowest cloud base), w side (m)
	vec4 shadow_settings; // x strength (0 = no cloud shadows), y 1 when the normals are bound, z sun_share, w sun_share_nearness
	vec4 air;           // x texels of the picture per texel of the shaded air (0 = there is none), y steps through it, z, w distances
	                    // over which the mountains' shade takes over from the sun's shadow map (m)
} v;
"""

const SHADER := LutShaders.COMMON + DEFINES + LutShaders.LUT_SAMPLERS + LutShaders.AERIAL_SEGMENT \
		+ VIEW + ShadeShaders.LOOK_UP + """
layout(set = 0, binding = 1, rgba16f) uniform restrict image2D color_image;
layout(set = 0, binding = 6) uniform sampler2D cloud_shadow;
layout(set = 0, binding = 7) uniform sampler2D normal_roughness;
layout(set = 0, binding = 8) uniform sampler2D shaded; // SHADED: rgb light missing in the air, a distance (km)

// The clouds' transmittance of the sunlight reaching W (engine metres), from the shadow map; 1 outside it.
float cloud_transmittance(vec3 W) {
	vec3 L = normalize(v.sun.xyz);
	if (v.shadow_settings.x <= 0.0 || L.y < 0.02 || W.y > v.shadow.y) {
		return 1.0;
	}
	vec3 Q = W + L * ((v.shadow.y - W.y) / L.y);
	vec2 uv = (Q.xz - v.shadow.xz) / v.shadow.w + 0.5;
	float edge = smoothstep(0.0, 0.08, min(min(uv.x, uv.y), min(1.0 - uv.x, 1.0 - uv.y)));
	return mix(1.0, textureLod(cloud_shadow, uv, 0.0).r, edge);
}

// The light missing in the air up to dist (km): the mean of 4 x 4 texels, which looked at different places on their rays, as far
// as they end about as far away. The square moves smoothly with the pixel: its first and last rows count in part.
vec3 missing_light(vec2 pixel, float dist) {
	ivec2 size = textureSize(shaded, 0);
	vec2 at = pixel / v.air.x - 2.0;
	ivec2 from = ivec2(floor(at));
	vec2 f = at - vec2(from);
	vec4 sum = vec4(0.0);
	for (int y = 0; y < 5; y++) {
		float row = y == 0 ? 1.0 - f.y : y == 4 ? f.y : 1.0;
		for (int x = 0; x < 5; x++) {
			vec4 s = texelFetch(shaded, clamp(from + ivec2(x, y), ivec2(0), size - 1), 0);
			float apart = abs(s.a - dist) / (0.06 * dist + 0.02);
			sum += vec4(s.rgb, 1.0) * (exp(-apart * apart) + 1e-5) * row * (x == 0 ? 1.0 - f.x : x == 4 ? f.x : 1.0);
		}
	}
	return sum.rgb / sum.a;
}

// The colour without that light. The sky comes from a coarser table, so around the sun more can be missing than there is: then all
// colours lose the same share less, or the sky would turn violet.
vec3 without(vec3 color, vec3 missing) {
	vec3 share = missing / max(color, vec3(1e-9));
	float most = max(share.r, max(share.g, share.b));
	return color - missing * (most > 0.6 ? (0.6 + 0.3 * (1.0 - exp(-(most - 0.6) / 0.3))) / most : 1.0);
}

// The air between t0 and t1 along the ray (km, atmosphere frame) over the colour.
vec3 apply_air(vec3 color, vec3 o, vec3 dir, float t0, float t1) {
	if (v.settings.z <= 0.0 || t1 - t0 <= 1e-6) {
		return color;
	}
	o += dir * t0;
	float dist = t1 - t0;
	if (dot(o, o) > p.radii.y * p.radii.y) {
		// Above the atmosphere: only the part of the segment inside it counts
		float t_enter = ray_sphere(o, dir, p.radii.y);
		if (t_enter < 0.0 || t_enter >= dist) {
			return color;
		}
		o += dir * t_enter;
		dist -= t_enter;
	}
	int steps = clamp(int(ceil(dist / 3.0)) + 3, 4, int(v.settings.x));
	vec3 L;
	vec3 T;
	integrate_segment(o, dir, dist, normalize(v.sun.xyz), vec4(normalize(v.moon.xyz), v.moon.w), steps, L, T);
	T = mix(vec3(1.0), T, v.settings.z);
	return color * T + L * v.sun.w * v.settings.z;
}

void main() {
	ivec2 id = ivec2(gl_GlobalInvocationID.xy);
	ivec2 size = imageSize(color_image);
	if (id.x >= size.x || id.y >= size.y) {
		return;
	}
	vec2 uv = (vec2(id) + 0.5) / vec2(size);
	float depth = textureLod(depth_texture, uv, 0.0).r;
	bool sky = depth <= 0.0; // reversed Z
	if (sky && p.fog.x <= 0.0 && v.air.x <= 0.0) {
		return;
	}
	vec3 cam = v.cam_to_world[3].xyz;
	vec3 dir;
	float dist;
	vec3 world = cam;
	if (sky) {
		vec4 near_pos = v.inv_projection * vec4(uv * 2.0 - 1.0, 1.0, 1.0);
		dir = normalize(mat3(v.cam_to_world) * (near_pos.xyz / near_pos.w));
		dist = SKY_KM;
	} else {
		vec4 view_pos = v.inv_projection * vec4(uv * 2.0 - 1.0, depth, 1.0);
		view_pos.xyz /= view_pos.w;
		world = (v.cam_to_world * vec4(view_pos.xyz, 1.0)).xyz;
		vec3 delta = (world - cam) * v.settings.y;
		dist = length(delta);
		if (dist <= 1e-6) {
			return;
		}
		dir = delta / dist;
	}
	// Atmosphere frame: planet centre at the origin, camera above it on +Y (local frame).
	// The real camera radius (the parameter buffer's is clamped inside the atmosphere for the LUTs).
	vec3 o = vec3(0.0, v.settings.w, 0.0) + cam * v.settings.y;
	vec4 c = imageLoad(color_image, id);
	vec3 sun = normalize(v.sun.xyz);
	if (!sky && (v.shadow_settings.x > 0.0 || sh.ground.y > 0.0)) {
		// Cloud shadow: the sunlit share of the surface's light, darkened by the clouds' transmittance. The sun light
		// already has that of the camera's place (sun_share): only the difference is left. Whether a house shades the
		// surface is not known here, so near the camera there is no difference: it would darken the shade
		float has = v.shadow_settings.z;
		float tc = 1.0 - (1.0 - cloud_transmittance(world)) * v.shadow_settings.x;
		if (sh.clouds.y > 0.0) {
			tc = light_past_clouds(world); // farther than the map near the camera too
		}
		tc = mix(tc, has, v.shadow_settings.w * (1.0 - smoothstep(80.0, 400.0, distance(world, cam))));
		float metres = distance(world, cam);
		if (sh.ground.y > 0.0 && metres > v.air.z) {
			tc *= mix(1.0, light_past_ground(world, 160.0), smoothstep(v.air.z, v.air.w, metres));
		}
		if (abs(tc - has) > 0.001) {
			vec3 pk = o + dir * dist;
			vec3 up = normalize(pk);
			vec3 n = up;
			float mirrored = 0.0; // the share of its light that is the sky's reflection: that is not in the shade
			if (v.shadow_settings.y > 0.0) {
				vec4 nr = textureLod(normal_roughness, uv, 0.0);
				n = normalize(mat3(v.cam_to_world) * (nr.xyz * 2.0 - 1.0));
				float rough = (nr.w > 0.5 ? 1.0 - nr.w : nr.w) * 255.0 / 127.0; // (Godot's encoding: over 0.5 is a moving thing)
				// smooth and seen from low: the sea far away, or the shade of a cloud would lie on it like an island
				mirrored = pow(1.0 - clamp(dot(n, -dir), 0.0, 1.0), 5.0) * smoothstep(0.6, 0.35, rough);
			}
			vec3 ts = transmittance_to_top(length(pk), dot(sun, up));
			float e_sun = dot(ts, vec3(0.2126, 0.7152, 0.0722)) * max(dot(n, sun), 0.0);
			float e_sky = p.ambient.x * (0.55 + 0.45 * dot(n, up)) + 1e-5;
			c.rgb *= mix((e_sun * tc + e_sky) / (e_sun * has + e_sky), 1.0, mirrored);
		}
	}
	vec3 span = fog_span(o, dir, dist);
	vec3 missing = v.air.x > 0.0 ? missing_light(vec2(id) + 0.5, sky ? SKY_KM : dist) * v.sun.w * v.settings.z : vec3(0.0);
	if (span.z <= 0.0) {
		if (!sky) {
			c.rgb = apply_air(c.rgb, o, dir, 0.0, dist);
		}
		c.rgb = without(c.rgb, missing);
	} else {
		if (!sky) {
			c.rgb = apply_air(c.rgb, o, dir, span.y, dist);
		}
		float t_fog = exp(-p.fog.x * span.z);
		vec3 P = o + dir * (0.5 * (span.x + span.y));
		float fog_tc = cloud_transmittance(cam + dir * (0.5 * (span.x + span.y) / v.settings.y));
		vec3 F = fog_radiance(P, dir, sun, vec4(normalize(v.moon.xyz), v.moon.w), mix(1.0, fog_tc, v.shadow_settings.x));
		c.rgb = c.rgb * t_fog + F * v.sun.w * (1.0 - t_fog);
		if (!sky) {
			c.rgb = apply_air(c.rgb, o, dir, 0.0, span.x);
		}
		c.rgb = without(c.rgb, missing);
	}
	imageStore(color_image, id, c);
}
"""

## The light missing in the air behind mountains and clouds, at half the resolution.
const SHADED := LutShaders.COMMON + DEFINES + LutShaders.LUT_SAMPLERS + LutShaders.AERIAL_SEGMENT \
		+ VIEW + ShadeShaders.LOOK_UP + ShadeShaders.SHADED_AIR + """
layout(set = 0, binding = 1, rgba16f) uniform restrict writeonly image2D shaded;

void main() {
	ivec2 id = ivec2(gl_GlobalInvocationID.xy);
	ivec2 size = imageSize(shaded);
	if (id.x >= size.x || id.y >= size.y) {
		return;
	}
	ivec2 full = textureSize(depth_texture, 0);
	ivec2 pixel = min(id * int(v.air.x) + int(v.air.x) / 2, full - 1);
	vec2 uv = (vec2(pixel) + 0.5) / vec2(full);
	float depth = texelFetch(depth_texture, pixel, 0).r;
	vec4 view_pos = v.inv_projection * vec4(uv * 2.0 - 1.0, depth > 0.0 ? depth : 1.0, 1.0);
	view_pos.xyz /= view_pos.w;
	vec3 cam = v.cam_to_world[3].xyz;
	vec3 dir = normalize(mat3(v.cam_to_world) * view_pos.xyz);
	float dist = depth > 0.0 ? length(view_pos.xyz) * v.settings.y : SKY_KM;
	vec3 o = vec3(0.0, v.settings.w, 0.0) + cam * v.settings.y;
	float end = min(dist, SHADE_KM);
	vec3 span = fog_span(o, dir, end);
	if (span.z > 0.0) {
		end = span.x; // what is in the fog and behind it hardly shows
	}
	// Each of 4 x 4 neighbours looks at other places on its ray, the same ones in every picture
	const float order[16] = float[](0.0, 8.0, 2.0, 10.0, 12.0, 4.0, 14.0, 6.0, 3.0, 11.0, 1.0, 9.0, 15.0, 7.0, 13.0, 5.0);
	float jitter = (order[(id.y & 3) * 4 + (id.x & 3)] + 0.5) / 16.0;
	vec3 missing = dot(o, o) < p.radii.y * p.radii.y && end > 1e-4
			? shaded_air(o, cam, dir, end, normalize(v.sun.xyz), jitter, int(v.air.y)) : vec3(0.0);
	imageStore(shaded, id, vec4(missing, dist));
}
"""

## Set by Atmosphere every frame.
var params_buffer := RID()
var transmittance_lut := RID()
var multiscattering_lut := RID()
var lut_sampler := RID()
var sun_direction := Vector3.UP
var moon_direction := Vector3.DOWN
var moon_illuminance_ratio := 0.0
var luminance_scale := PI
## 0 = no aerial perspective, 1 = physical.
var strength := 1.0
## A fog layer is set (the effect then also runs with strength 0, and on the sky).
var fog := false
## Cloud shadows, set by VolumetricClouds every frame: the shadow map (RenderingDevice texture) and its sampler, its
## square (centre xyz in engine space on the plane of the lowest cloud base, side; then two unused vec4) and the
## strength (0 = off).
var cloud_shadow_map := RID()
var cloud_shadow_sampler := RID()
var cloud_shadow_frame := PackedFloat32Array()
var cloud_shadow_strength := 0.0
## The share of the sunlight that the sun light itself has, after the clouds over the camera (Atmosphere.cloud_sun_share),
## and how much that counts (1 near the ground).
var sun_share := 1.0
var sun_share_nearness := 0.0
var max_steps := 16
var camera_radius_km := 6361.0
## What knows where the sun does not get to (null: everything is lit), the texels of the picture per texel of the shaded air and the
## steps through it.
var sun_shade: SunShade
var shade_divider := 2
var shade_steps := 20
## Distances (m) over which the mountains' shade takes over from the sun's shadow map.
var shadow_map_end := Vector2(5000.0, 6000.0)

var _rd: RenderingDevice
var _shader := RID()
var _pipeline := RID()
var _shaded_shader := RID()
var _shaded_pipeline := RID()
var _depth_sampler := RID()
var _view_buffer := RID()
var _fallback := RID()
var _failed := false


func _init() -> void:
	effect_callback_type = EFFECT_CALLBACK_TYPE_PRE_TRANSPARENT
	access_resolved_color = true
	access_resolved_depth = true
	needs_normal_roughness = true


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _rd != null:
		for rid in [_pipeline, _shader, _shaded_pipeline, _shaded_shader, _depth_sampler, _view_buffer, _fallback]:
			if rid.is_valid():
				_rd.free_rid(rid)


func _ensure_pipeline() -> bool:
	if _pipeline.is_valid():
		return true
	if _failed:
		return false
	_rd = RenderingServer.get_rendering_device()
	if _rd == null:
		_failed = true
		return false
	_shader = _compile(SHADER, "atmosphere_aerial_perspective")
	_shaded_shader = _compile(SHADED, "atmosphere_shaded_air")
	if _failed:
		return false
	_pipeline = _rd.compute_pipeline_create(_shader)
	_shaded_pipeline = _rd.compute_pipeline_create(_shaded_shader)
	var sampler_state := RDSamplerState.new()
	sampler_state.mag_filter = RenderingDevice.SAMPLER_FILTER_NEAREST
	sampler_state.min_filter = RenderingDevice.SAMPLER_FILTER_NEAREST
	_depth_sampler = _rd.sampler_create(sampler_state)
	_view_buffer = _rd.storage_buffer_create(60 * 4)
	# Bound when there is no shadow map or no normal buffer
	var f := RDTextureFormat.new()
	f.width = 1
	f.height = 1
	f.format = RenderingDevice.DATA_FORMAT_R8G8B8A8_UNORM
	f.usage_bits = RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT
	_fallback = _rd.texture_create(f, RDTextureView.new(), [PackedByteArray([255, 255, 255, 255])])
	return true


func _compile(code: String, shader_name: String) -> RID:
	var source := RDShaderSource.new()
	source.language = RenderingDevice.SHADER_LANGUAGE_GLSL
	source.source_compute = code
	var spirv := _rd.shader_compile_spirv_from_source(source)
	if spirv.compile_error_compute != "":
		push_error("AerialPerspectiveEffect: %s failed to compile:\n%s" % [shader_name, spirv.compile_error_compute])
		_failed = true
		return RID()
	return _rd.shader_create_from_spirv(spirv, shader_name)


func _render_callback(callback_type: int, render_data: RenderData) -> void:
	if callback_type != effect_callback_type or (strength <= 0.0 and not fog and cloud_shadow_strength <= 0.0):
		return
	if not (params_buffer.is_valid() and transmittance_lut.is_valid() and multiscattering_lut.is_valid()):
		return
	if sun_shade == null or not is_instance_valid(sun_shade) or not sun_shade.is_ready() or not _ensure_pipeline():
		return
	var buffers := render_data.get_render_scene_buffers() as RenderSceneBuffersRD
	var scene_data := render_data.get_render_scene_data() as RenderSceneDataRD
	if buffers == null or scene_data == null:
		return
	var size := buffers.get_internal_size()
	if size.x == 0 or size.y == 0:
		return

	var beams := strength > 0.0 and sun_shade.enabled and sun_shade.beams > 0.0
	var divider := maxi(shade_divider, 1)
	var low := Vector2i(ceili(float(size.x) / divider), ceili(float(size.y) / divider))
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
		data.append_array([sun_direction.x, sun_direction.y, sun_direction.z, luminance_scale,
				float(max_steps), 0.001, strength, camera_radius_km,
				moon_direction.x, moon_direction.y, moon_direction.z, moon_illuminance_ratio])
		var shadows := cloud_shadow_strength > 0.0 and cloud_shadow_map.is_valid() and cloud_shadow_sampler.is_valid() \
				and cloud_shadow_frame.size() >= 4
		var normals := buffers.has_texture(&"forward_clustered", &"normal_roughness")
		if shadows:
			data.append_array(cloud_shadow_frame.slice(0, 4))
		else:
			data.append_array([0.0, 0.0, 0.0, 1.0])
		data.append_array([cloud_shadow_strength if shadows else 0.0, 1.0 if normals else 0.0,
				sun_share, sun_share_nearness, float(divider) if beams else 0.0, float(shade_steps), shadow_map_end.x, shadow_map_end.y])
		var bytes := data.to_byte_array()
		_rd.buffer_update(_view_buffer, 0, bytes.size(), bytes)

		var shaded := _fallback
		if beams:
			shaded = _shaded_texture(buffers, low, view)
			var shaded_uniforms: Array[RDUniform] = [
				_uniform(RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER, 0, [params_buffer]),
				_uniform(RenderingDevice.UNIFORM_TYPE_IMAGE, 1, [shaded]),
				_uniform(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 2, [lut_sampler, transmittance_lut]),
				_uniform(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 3, [lut_sampler, multiscattering_lut]),
				_uniform(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 4, [_depth_sampler, buffers.get_depth_layer(view)]),
				_uniform(RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER, 5, [_view_buffer]),
			]
			sun_shade.add_uniforms(shaded_uniforms, 9)
			_dispatch(_shaded_shader, _shaded_pipeline, shaded_uniforms, low)

		var uniforms: Array[RDUniform] = [
			_uniform(RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER, 0, [params_buffer]),
			_uniform(RenderingDevice.UNIFORM_TYPE_IMAGE, 1, [buffers.get_color_layer(view)]),
			_uniform(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 2, [lut_sampler, transmittance_lut]),
			_uniform(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 3, [lut_sampler, multiscattering_lut]),
			_uniform(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 4, [_depth_sampler, buffers.get_depth_layer(view)]),
			_uniform(RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER, 5, [_view_buffer]),
			_uniform(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 6,
					[cloud_shadow_sampler if shadows else _depth_sampler, cloud_shadow_map if shadows else _fallback]),
			_uniform(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 7, [_depth_sampler,
					buffers.get_texture(&"forward_clustered", &"normal_roughness") if normals else _fallback]),
			_uniform(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 8, [_depth_sampler, shaded]),
		]
		sun_shade.add_uniforms(uniforms, 9)
		_dispatch(_shader, _pipeline, uniforms, size)


func _dispatch(shader: RID, pipeline: RID, uniforms: Array[RDUniform], size: Vector2i) -> void:
	var list := _rd.compute_list_begin()
	_rd.compute_list_bind_compute_pipeline(list, pipeline)
	_rd.compute_list_bind_uniform_set(list, UniformSetCacheRD.get_cache(shader, 0, uniforms), 0)
	_rd.compute_list_dispatch(list, ceili(size.x / 8.0), ceili(size.y / 8.0), 1)
	_rd.compute_list_end()


## The shaded air of a viewport: it goes with the viewport's own buffers.
func _shaded_texture(buffers: RenderSceneBuffersRD, size: Vector2i, view: int) -> RID:
	var texture_name := StringName("shaded_air_%d" % view)
	if buffers.has_texture(&"iris_world", texture_name):
		var format := buffers.get_texture_format(&"iris_world", texture_name)
		if format.width == size.x and format.height == size.y:
			return buffers.get_texture(&"iris_world", texture_name)
		buffers.clear_context(&"iris_world")
	return buffers.create_texture(&"iris_world", texture_name, RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT,
			RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_STORAGE_BIT,
			RenderingDevice.TEXTURE_SAMPLES_1, size, 1, 1, true, false)


static func _uniform(type: int, binding: int, ids: Array) -> RDUniform:
	var u := RDUniform.new()
	u.uniform_type = type
	u.binding = binding
	for id in ids:
		u.add_id(id)
	return u
