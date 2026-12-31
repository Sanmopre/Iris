class_name IRTwinShader
extends RefCounted
## The shaders of the thermal twins (IRScene): what an IR camera draws instead of the visible scene.
##
## A twin writes, into the HDR colour buffer of the IR camera:
##   R  the radiance leaving the surface towards the camera, in band, minus the radiance of a black body at the
##      air's temperature (signed; W/(m2 sr)): emitted eps B(T) plus the reflected sky (1 - eps) L_sky
##   G  the effective emissivity (with the angle of view)
##   B  the surface temperature minus the air's (K)
## The surface temperature is the thermal model's (IRThermalModel), for the surface's material and orientation:
## shaded in fragment(); light() adds the difference to the sunlit temperature times the sun's ATTENUATION, so
## the renderer's own shadow maps decide what is in the sun. The band is the camera's: CAMERA_VISIBLE_LAYERS
## carries its slot in the table of bands (IRScene.camera_layers(), up to 8 bands at once). Glint (the sun reflected by water and metal) is added in light().

## Global uniforms (IRScene registers and updates them).
const GLOBALS := {
	&"ir_table": RenderingServer.GLOBAL_VAR_TYPE_SAMPLER2D,
	&"ir_classes": RenderingServer.GLOBAL_VAR_TYPE_SAMPLER2D,
	&"ir_up": RenderingServer.GLOBAL_VAR_TYPE_VEC4,
	&"ir_north": RenderingServer.GLOBAL_VAR_TYPE_VEC4,
	&"ir_sun": RenderingServer.GLOBAL_VAR_TYPE_VEC4,
	&"ir_air": RenderingServer.GLOBAL_VAR_TYPE_VEC4,
	&"ir_bands": RenderingServer.GLOBAL_VAR_TYPE_SAMPLER2D,
}

## Shared by every twin shader (and mirrored in shaders/common.comp for the compositor).
const COMMON := """
global uniform sampler2D ir_table : filter_nearest;   // [material row][orientation bin] (T_sun, T_shade); BINS: props
global uniform sampler2D ir_classes : filter_nearest; // land-cover class -> material row
global uniform vec4 ir_up;     // world up
global uniform vec4 ir_north;  // world north
global uniform vec4 ir_sun;    // xyz world direction to the sun; w: weight of the sunlit history where no shadow is known
global uniform vec4 ir_air;    // T_air (K), T_cloud (K), cloud cover, texture detail
// One column per band in use. Row 0: B(T_air), B(T_cloud), sky emissivity at the zenith, solar irradiance in band (W/m2);
// row 1: lo, hi (um), 1 for MWIR
global uniform sampler2D ir_bands : filter_nearest;

const int IR_BINS = 17;
const uint IR_BAND_SHIFT = 25u; // IRScene.BAND_SHIFT

float ir_planck(float t, float lo, float hi) {
	float dl = (hi - lo) / 12.0;
	float s = 0.0;
	for (int i = 0; i < 12; i++) {
		float l = lo + (float(i) + 0.5) * dl;
		float x = 14387.77 / (l * max(t, 1.0));
		s += x < 80.0 ? 1.191042e8 / (l * l * l * l * l * (exp(x) - 1.0)) : 0.0;
	}
	return s * dl;
}

float ir_sky(float sin_el, vec4 sky) {
	float s = max(sin_el, 0.03);
	float eps = 1.0 - pow(1.0 - sky.z, 1.0 / s);
	float clear_sky = eps * sky.x;
	float cloudy = clear_sky + (1.0 - eps) * 0.97 * sky.y;
	return mix(clear_sky, cloudy, ir_air.z);
}

vec2 ir_fetch(int row, int bin) {
	return texelFetch(ir_table, ivec2(bin, row), 0).rg;
}

// (T_sun, T_shade) for a world normal
vec2 ir_state(int row, vec3 n) {
	float cz = clamp(dot(n, ir_up.xyz), -1.0, 1.0);
	float tilt = degrees(acos(cz));
	vec3 east = normalize(cross(ir_north.xyz, ir_up.xyz));
	float az = mod(degrees(atan(dot(n, east), dot(n, ir_north.xyz))) + 360.0, 360.0);
	float f = az / 45.0;
	int i0 = int(floor(f)) % 8;
	int i1 = (i0 + 1) % 8;
	float w = fract(f);
	vec2 flat_t = ir_fetch(row, 0);
	vec2 s45 = mix(ir_fetch(row, 1 + i0), ir_fetch(row, 1 + i1), w);
	vec2 s90 = mix(ir_fetch(row, 9 + i0), ir_fetch(row, 9 + i1), w);
	return tilt < 45.0 ? mix(flat_t, s45, tilt / 45.0) : mix(s45, s90, clamp((tilt - 45.0) / 45.0, 0.0, 1.0));
}
"""

## The camera's band, in fragment() (CAMERA_VISIBLE_LAYERS is not known outside of it): sky, lo, hi, mw.
const BAND := """
	int band_slot = int((CAMERA_VISIBLE_LAYERS >> IR_BAND_SHIFT) & 7u);
	vec4 sky = texelFetch(ir_bands, ivec2(band_slot, 0), 0);
	vec3 band = texelFetch(ir_bands, ivec2(band_slot, 1), 0).rgb;
	float lo = band.x;
	float hi = band.y;
	bool mw = band.z > 0.5;
"""

const TWIN := """
shader_type spatial;
render_mode CULL, ambient_light_disabled, fog_disabled, specular_disabled, diffuse_lambert, depth_draw_opaque;
#include_common
uniform int row = -1;                      // material row, -1: the land-cover class map
uniform sampler2D class_map : filter_nearest, repeat_disable;
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform bool has_albedo = false;
uniform vec4 albedo_color : source_color = vec4(1.0);
uniform vec3 uv_scale = vec3(1.0);
uniform vec3 uv_offset = vec3(0.0);
instance uniform float temperature_offset = 0.0; // K, added to the surface (aerodynamic heating, warm hulls)
uniform float scissor = 0.5;
uniform int snow_row = -1;                 // the row of snow: rain and snow reach this surface (GroundWeather); -1: not
#include_weather
#include_move
#include_wind

varying float v_dl;
varying float v_dt;
varying float v_refl;
varying float v_rough;
varying float v_sun;

void vertex() {
	MOVE_LINE
	UV = UV * uv_scale.xy + uv_offset.xy;
	WIND_LINES
}

void fragment() {
	vec3 n = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec3 v = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
	int r = row;
	if (r < 0) {
		float cls = textureLod(class_map, UV, 0.0).r * 255.0;
		r = int(texelFetch(ir_classes, ivec2(int(cls + 0.5), 0), 0).r + 0.5);
	}
	float detail = ir_air.w;
	vec4 props = texelFetch(ir_table, ivec2(IR_BINS, r), 0);     // eps LWIR, eps MWIR, roughness, solar albedo
	vec4 flags = texelFetch(ir_table, ivec2(IR_BINS + 1, r), 0); // water, metal
	IR_BAND
	vec2 t = ir_state(r, n) + temperature_offset;
	SNOW_LINES
	// Texture: the visible albedo of the pixel against the material's (darker absorbs more sun)
	float a = 1.0;
	if (has_albedo) {
		vec4 c = texture(albedo_tex, UV) * albedo_color;
		a = c.a;
		float lum = dot(c.rgb, vec3(0.2126, 0.7152, 0.0722));
		float k = clamp((1.0 - lum) / max(1.0 - props.w, 0.05), 0.4, 1.5);
		t.x = t.y + (t.x - t.y) * mix(1.0, k, detail);
		t.y += detail * (0.25 - lum) * 1.5 * clamp((t.x - t.y) * 0.2 + 0.3, 0.0, 1.0);
	}
	SCISSOR_LINE
	// No shadow information (the sun is down): most of the surfaces carry the day's sun
	float t_base = mix(t.y, t.x, ir_sun.w);
	// Emissivity with the angle: Fresnel (Schlick) for smooth surfaces, near Lambertian for rough ones
	float rough = props.z;
	float eps0 = mw ? props.y : props.x;
	float cv = clamp(dot(n, v), 0.02, 1.0);
	float r0 = 1.0 - eps0;
	float fres = r0 + (1.0 - r0) * pow(1.0 - cv, 5.0);
	float eps = 1.0 - mix(fres, r0 + (1.0 - r0) * pow(1.0 - cv, 5.0) * 0.15, rough);
	// The reflected sky (specular: along the mirror direction; rough: the hemisphere seen by the surface)
	vec3 refl = reflect(-v, n);
	float sin_r = dot(refl, ir_up.xyz);
	float l_mirror = sin_r > 0.0 ? ir_sky(sin_r, sky) : sky.x;
	float view_sky = 0.5 * (1.0 + dot(n, ir_up.xyz));
	float l_hemi = mix(sky.x, ir_sky(0.6, sky), view_sky);
	float l_refl = mix(l_mirror, l_hemi, rough);
	float b_base = ir_planck(t_base, lo, hi);
	EMISSION = vec3(eps * b_base + (1.0 - eps) * l_refl - sky.x, eps, t_base - ir_air.x);
	ALBEDO = vec3(1.0);
	v_dl = eps * (ir_planck(t.x, lo, hi) - ir_planck(t.y, lo, hi)) * (1.0 - ir_sun.w);
	v_dt = (t.x - t.y) * (1.0 - ir_sun.w);
	v_refl = 1.0 - eps;
	v_rough = rough;
	v_sun = sky.w;
}

void light() {
	vec3 l_world = (INV_VIEW_MATRIX * vec4(LIGHT, 0.0)).xyz;
	if (LIGHT_IS_DIRECTIONAL && dot(l_world, ir_sun.xyz) > 0.999) {
		float glint = 0.0;
		float nl = dot(NORMAL, LIGHT);
		if (nl > 0.0 && v_refl > 0.01) {
			// GGX reflection of the sun's in-band beam (W/m2) on the reflectance 1 - eps
			vec3 h = normalize(LIGHT + VIEW);
			float nh = max(dot(NORMAL, h), 0.0);
			float alpha = max(v_rough * v_rough, 0.004);
			float a2 = alpha * alpha;
			float d = nh * nh * (a2 - 1.0) + 1.0;
			float ndf = a2 / (3.14159265 * d * d);
			glint = v_sun * v_refl * ndf / (4.0 * max(dot(NORMAL, VIEW), 0.05));
		}
		DIFFUSE_LIGHT += vec3((v_dl + glint) * ATTENUATION, 0.0, v_dt * ATTENUATION);
	}
}
"""

## Hot parts of entities (engines, nozzles, exhausts, flares, a detonation's fireball) at a set temperature. An unshaded
## material shows its ALBEDO alone: Godot leaves EMISSION out.
const EMITTER := """
shader_type spatial;
render_mode unshaded, cull_back, fog_disabled, shadows_disabled;
#include_common
uniform float temperature = 600.0; // K
uniform float emissivity = 0.9;

void fragment() {
	IR_BAND
	vec3 n = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec3 v = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
	float eps = emissivity * mix(0.8, 1.0, clamp(dot(n, v), 0.0, 1.0));
	float b = ir_planck(temperature, lo, hi);
	ALBEDO = vec3(eps * b + (1.0 - eps) * sky.x - sky.x, eps, temperature - ir_air.x);
}
"""

## An exhaust plume (hot gas: CO2 and water bands, much brighter in MWIR): additive, thinning out along its
## length; the cylinder's top (+Y) is at the nozzle.
const PLUME := """
shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled, shadows_disabled, depth_draw_never, blend_add;
#include_common
uniform float temperature = 700.0;
uniform float plume_length = 10.0;
uniform float density = 0.5;
varying float along;

void vertex() {
	along = clamp(0.5 - VERTEX.y / plume_length, 0.0, 1.0);
}

void fragment() {
	IR_BAND
	float edge = smoothstep(0.0, 0.6, abs(dot(NORMAL, VIEW)));
	// Gas emissivity: the CO2 band at 4.3 um makes plumes far more visible in MWIR
	float eps = density * pow(1.0 - along, 1.6) * mix(0.3, 0.55, edge) * (mw ? 1.0 : 0.25);
	float t = mix(temperature, ir_air.x + 20.0, along);
	float b = ir_planck(t, lo, hi);
	ALBEDO = vec3(eps * max(b - sky.x, 0.0), 0.0, 0.0);
}
"""

## The snow on a surface, as the visible materials work it out (GroundWeather of the tile loader's addon): the surface
## has the temperature and emissivity of snow, and its own picture does not show through.
const WEATHER := "res://addons/iris_world/atmosphere/ground_weather_shaders.gd"
const SNOW := """
	vec3 p = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float snow = snow_row >= 0 ? gw_here(p).z : 0.0;
	if (snow > 0.001) {
		vec3 e = (ground_weather_earth * vec4(p, 1.0)).xyz;
		float hollow;
		float open = gw_open(p, n, hollow);
		vec2 noise = vec2(textureLod(ground_weather_noise, e / 16.0, 0.0).r * 0.6 + textureLod(ground_weather_noise, e / 128.0, 0.0).g * 0.4, 0.5);
		float white = gw_snow(snow, n, dot(n, gw_up(p)), open, noise, 1.0);
		t = mix(t, ir_state(snow_row, n), white);
		props = mix(props, texelFetch(ir_table, ivec2(IR_BINS, snow_row), 0), white);
		detail *= 1.0 - white;
	}
"""

## The movement of trees and crops, the same as the visible materials' (PlantWind of the tile loader's addon).
const WIND := "res://addons/iris_world/atmosphere/plant_wind_shaders.gd"
## The movement of turbines, flags, wires (TileMotion), and the kinds that change a shape.
const MOTION := "res://addons/iris_world/motion/tile_motion_shaders.gd"
const MOTIONS := ["rotor", "yaw", "hang", "on_wire", "flag", "windsock"]

static var _cache := {}


## The twin shader for a cull mode ("cull_back", "cull_disabled", "cull_front") and alpha scissor or not.
## `move`: a shader include with the function vehicle_move(), or with IR_MOVE defined as the call that moves VERTEX and NORMAL, for surfaces
## whose vertices the visible shader moves ("": none).
## `plant`: part of a plant that moves in the wind (0: not one, 1: wood, 2: leaves; meta "plant" of the loader's materials).
## `motion`: how a thing of the tiles moves by itself (meta "motion"); its uniform motion_values is the caller's.
static func twin(cull: String, alpha_scissor: bool, move := "", plant := 0, motion := "") -> Shader:
	if not motion in MOTIONS:
		motion = ""
	var key := "%s|%s|%s|%d|%s" % [cull, alpha_scissor, move, plant, motion]
	if not _cache.has(key):
		var code := TWIN.replace("CULL", cull).replace("#include_common", COMMON).replace("IR_BAND\n", BAND)
		code = code.replace("SCISSOR_LINE", "ALPHA = a;\n\tALPHA_SCISSOR_THRESHOLD = scissor;" if alpha_scissor else "")
		code = code.replace("#include_move", '#include "%s"' % move if not move.is_empty() else "")
		code = code.replace("MOVE_LINE", "#ifdef IR_MOVE\n\tIR_MOVE;\n#else\n\tvehicle_move(VERTEX, NORMAL, int(UV2.x * 255.0 + 0.5));\n#endif" if not move.is_empty() else "")
		var weather := has_weather()
		code = code.replace("#include_weather", (load(WEATHER) as GDScript).get_script_constant_map().HEAD if weather else "")
		code = code.replace("SNOW_LINES", SNOW if weather else "")
		var wind := {"HEAD": "", "LINES": ""}
		if plant > 0 and ResourceLoader.exists(WIND):
			load("res://addons/iris_world/atmosphere/plant_wind.gd").register_globals()
			wind = (load(WIND) as GDScript).get_script_constant_map()
		elif motion != "" and ResourceLoader.exists(MOTION):
			load("res://addons/iris_world/motion/tile_motion.gd").register_globals()
			var lines: RefCounted = load(MOTION).lines(motion)
			wind = {"HEAD": lines.head, "LINES": lines.vertex}
		code = code.replace("#include_wind", wind.HEAD).replace("WIND_LINES", wind.LINES.replace("LEAF", "1.0" if plant == 2 else "0.0"))
		var s := Shader.new()
		s.code = code
		_cache[key] = s
	return _cache[key]


## Whether the tile loader's addon has GroundWeather; its global uniforms are registered then.
static func has_weather() -> bool:
	if not ResourceLoader.exists(WEATHER):
		return false
	load("res://addons/iris_world/atmosphere/ground_weather.gd").register_globals()
	return true


static func emitter() -> Shader:
	if not _cache.has("emitter"):
		var s := Shader.new()
		s.code = EMITTER.replace("#include_common", COMMON).replace("IR_BAND\n", BAND)
		_cache["emitter"] = s
	return _cache["emitter"]


static func plume() -> Shader:
	if not _cache.has("plume"):
		var s := Shader.new()
		s.code = PLUME.replace("#include_common", COMMON).replace("IR_BAND\n", BAND)
		_cache["plume"] = s
	return _cache["plume"]
