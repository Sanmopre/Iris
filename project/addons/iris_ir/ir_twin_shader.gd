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

## Shared by every twin shader.
const COMMON := "#include \"res://addons/iris_ir/shaders/ir_common.gdshaderinc\"\n"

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
instance uniform float temperature_offset : instance_index(15) = 0.0; // (the last: an included shader numbers its own from 0)
                                           // K, added to the surface (aerodynamic heating, warm hulls)
uniform float scissor = 0.5;
uniform float lamp_warmth = 0.0;           // K that a lamp is warmer than what is around it while it burns (at night)
uniform bool lamp_by_day = false;          // it burns day and night (road tunnels)
uniform int water_row = 0;
uniform int snow_row = -1;                 // the row of snow: rain and snow reach this surface (GroundWeather); -1: not
uniform float ice_kind = 0.0;              // how easily puddles and ice stay on this surface (GroundWeather)
uniform ivec2 garden_rows = ivec2(-2, 0);  // what built-up land is made of, and what its gardens are
uniform ivec3 lying_rows = ivec3(0);       // water, soil, snow: what lies on an entity
#include_weather
#include_move
#include_lying
#include_wind
#include_leaves
#include_fire

float ir_hash(vec2 p) {
	p = fract(p * vec2(0.1031, 0.1030));
	p += dot(p, p.yx + 33.33);
	return fract((p.x + p.y) * p.x);
}

varying float v_dl;
varying float v_dt;
varying float v_refl;
varying float v_rough;
varying float v_sun;
#ifdef IR_LYING
varying vec3 v_rest;
varying vec3 v_rest_normal;
varying float v_top;
#endif

#ifdef GROUND_WEATHER_NOISE
// Patches that are warmer or colder than the rest, from 80 m down to 6 cm, about 1 sigma wide; those smaller than a pixel drop out.
// e: coordinates fixed to the Earth, wide: a pixel there (m)
float ir_patches(vec3 e, float wide) {
	float sum = 0.0;
	float tile = 400.0;
	float share = 0.45;
	for (int i = 0; i < 6; i++) {
		float there = 1.0 - smoothstep(tile * 0.05, tile * 0.16, wide);
		if (there <= 0.0) {
			break;
		}
		vec4 n = textureLod(ground_weather_noise, e / tile, 0.0) - 0.5;
		sum += share * there * (i % 2 == 0 ? n.r + n.b : n.g + n.a);
		tile *= 0.235;
		share *= i < 2 ? 1.35 : 0.88; // (wide differences are those between kinds of ground: the map has them)
	}
	return sum * 1.6;
}
#endif

void vertex() {
#ifdef IR_LYING
	v_rest = VERTEX;
	v_rest_normal = NORMAL;
#endif
	MOVE_LINE
#ifdef IR_LYING
	v_top = ir_lying_lift(VERTEX, NORMAL, v_rest, UV2, MODEL_MATRIX);
#endif
	UV = UV * uv_scale.xy + uv_offset.xy;
	LEAF_VERTEX
	FIRE_VERTEX
	WIND_LINES
}

void fragment() {
	vec3 n = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec3 v = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
	int r = row;
	if (r < 0) {
		// The map's squares end in steps: in nature one kind of ground peters out into the next
		vec2 cells = vec2(textureSize(class_map, 0));
		vec2 q = UV * cells;
		vec2 fray = vec2(ir_hash(floor(q * 1.7)), ir_hash(floor(q * 1.7) + 17.0)) - 0.5;
		fray = fray * 0.9 + (vec2(ir_hash(q * 37.0), ir_hash(q * 37.0 + 5.0)) - 0.5) * 1.3;
		float cls = textureLod(class_map, UV + fray / cells, 0.0).r * 255.0;
		r = int(texelFetch(ir_classes, ivec2(int(cls + 0.5), 0), 0).r + 0.5);
	}
	// Land that the map calls built up is paved here and a garden there: the colour of the photo tells them apart (grey or green and brown)
	float garden = 0.0;
	if (row < 0 && r == garden_rows.x && has_albedo) {
		// (a coarser copy of the photo: its colours come in blocks; and a lawn is half earth, dry leaves, bushes)
		float fine = max(textureQueryLod(albedo_tex, UV).y, 3.0);
		vec2 step_uv = exp2(fine) * 0.75 / vec2(textureSize(albedo_tex, 0));
		vec3 seen = (textureLod(albedo_tex, UV + step_uv, fine) + textureLod(albedo_tex, UV - step_uv, fine)
				+ textureLod(albedo_tex, UV + vec2(step_uv.x, -step_uv.y), fine) + textureLod(albedo_tex, UV + vec2(-step_uv.x, step_uv.y), fine)).rgb * 0.25 * albedo_color.rgb;
		float most = max(seen.r, max(seen.g, seen.b));
		garden = 0.65 * smoothstep(0.08, 0.38, (most - min(seen.r, min(seen.g, seen.b))) / max(most, 0.02));
	}
	float detail = ir_air.w;
	vec4 props = texelFetch(ir_table, ivec2(IR_BINS, r), 0);     // eps LWIR, eps MWIR, roughness, solar albedo
	vec4 flags = texelFetch(ir_table, ivec2(IR_BINS + 1, r), 0); // water, metal, how uneven (K)
	flags.w *= row < 0 ? 0.0 : 1.0; // (a meadow on the land-cover map is ground, not a crown)
	IR_BAND
	vec2 t = ir_state(r, n) + temperature_offset + lamp_warmth * (lamp_by_day ? 1.0 : 1.0 - smoothstep(-0.1, 0.03, dot(ir_sun.xyz, ir_up.xyz)));
	t = mix(t, ir_state(garden_rows.y, n), garden);
	// A leaf is as warm as the air that blows through the crown, much the same above and below
	if (flags.w > 0.0) {
		t = mix(t, 0.35 * ir_state(r, ir_up.xyz) + 0.65 * ir_state(r, -ir_up.xyz), flags.w);
	}
	SNOW_LINES
#ifdef IR_LYING
	// What the weather left on an entity. A film of water takes the sun's warmth out of the skin, dust and mud hide bare metal, and
	// snow has its own temperature, whatever is under it
	vec4 lies_on = ir_lying(v_rest, normalize(v_rest_normal), v_top, n);
	props.xyz = mix(props.xyz, texelFetch(ir_table, ivec2(IR_BINS, lying_rows.y), 0).xyz, lies_on.y);
	t.x = mix(t.x, t.y, 0.5 * lies_on.x);
	t -= 2.0 * lies_on.x * lies_on.z; // wet mud dries
#ifdef IR_HEAT
	t += ir_heat(v_rest, v_rest_normal, UV2);
#endif
	props.xyz = mix(props.xyz, texelFetch(ir_table, ivec2(IR_BINS, lying_rows.x), 0).xyz, 0.7 * lies_on.x);
	t = mix(t, ir_state(lying_rows.z, n), lies_on.w);
	props = mix(props, texelFetch(ir_table, ivec2(IR_BINS, lying_rows.z), 0), lies_on.w);
	detail *= (1.0 - lies_on.w) * (1.0 - lies_on.y);
#endif
	// Texture: the visible albedo of the pixel against the material's (darker absorbs more sun)
	float a = 1.0;
	if (has_albedo) {
		vec4 c = texture(albedo_tex, UV) * albedo_color;
		a = c.a;
		LEAF_LINES
		FIRE_LEAVES
		float lum = dot(c.rgb, vec3(0.2126, 0.7152, 0.0722));
		float k = clamp((1.0 - lum) / max(1.0 - props.w, 0.05), 0.4, 1.5);
		t.x = t.y + (t.x - t.y) * mix(1.0, k, detail);
		t.y += detail * (0.25 - lum) * 1.5 * clamp((t.x - t.y) * 0.2 + 0.3, 0.0, 1.0);
		// At night what is darker than its surroundings is still a little warmer: it took more sun, it is damp or overgrown
		float usual = dot((textureLod(albedo_tex, UV, 7.0) * albedo_color).rgb, vec3(0.2126, 0.7152, 0.0722));
		t -= detail * clamp((lum - usual) * 5.0, -1.2, 1.2) * ir_sun.w * (1.0 - flags.w) * step(0.3, flags.z); // (ground; the paint of a car keeps no warmth)
	}
#ifdef GROUND_WEATHER_NOISE
	if (flags.z > 0.0) {
		vec3 earth = (ground_weather_earth * INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
		float patches = ir_patches(earth, length(fwidth(earth)) * 0.6) * flags.z * detail;
		t += patches * vec2(1.0 + 0.1 * max(t.x - t.y, 0.0), 1.0);
	}
#endif
	FIRE_LINES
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
const GROUND_WEATHER := "res://addons/iris_world/atmosphere/ground_weather.gd"
const SNOW := """
	vec3 p = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec4 lies = snow_row >= 0 ? gw_all(p, n) : vec4(0.0);
	lies.z *= 1.0 - ground_weather_ice.y * clamp(n.z * 2.0, -0.8, 0.8); // the sun clears the south slopes first
	// Puddles: open water in the hollows of what is level, as the visible ground has them
	if (lies.y > 0.001 && dot(n, gw_up(p)) > 0.985) {
		vec3 e = (ground_weather_earth * vec4(p, 1.0)).xyz;
		float hollow;
		float open = gw_open(p, n, hollow);
		float shore = gw_shore(lies.y);
		float low = gw_low(hollow, textureLod(ground_weather_noise, e / 128.0, 0.0), textureLod(ground_weather_noise, e / 16.0, 0.0), textureLod(ground_weather_noise, e / 2.0, 0.0));
		float pool = smoothstep(shore, shore + 0.1, low) * smoothstep(0.985, 0.997, dot(n, gw_up(p))) * smoothstep(0.3, 0.9, open) * (1.0 - smoothstep(0.0, 0.02, lies.z));
		vec2 wet = ir_state(water_row, ir_up.xyz);
		t = mix(t, mix(wet, min(wet, vec2(273.15)), smoothstep(0.0, 0.25, lies.w)), pool); // (in frost it is ice)
		props = mix(props, texelFetch(ir_table, ivec2(IR_BINS, water_row), 0), pool);
		n = normalize(mix(n, ir_up.xyz, pool));
		detail *= 1.0 - pool;
	}
	// Ice in patches on roads and runways: smooth, and never warmer than it melts
	if (lies.w > 0.001 && ice_kind > 0.01 && dot(n, gw_up(p)) > 0.95) {
		vec3 e = (ground_weather_earth * vec4(p, 1.0)).xyz;
		float hollow;
		float open = gw_open(p, n, hollow);
		float thick = clamp(hollow * 16.0, -0.3, 0.4) + (textureLod(ground_weather_noise, e / 128.0, 0.0).b + textureLod(ground_weather_noise, e / 16.0, 0.0).a - 1.0) * 1.1;
		float rim = mix(0.62, -0.45, lies.w) + (1.0 - ice_kind) * 0.35;
		float glaze = smoothstep(rim, rim + 0.15, thick) * smoothstep(0.95, 0.99, dot(n, gw_up(p))) * smoothstep(0.2, 0.8, open);
		t = mix(t, min(t, vec2(273.15)), glaze);
		props.xyz = mix(props.xyz, vec3(0.97, 0.96, 0.15), glaze);
		detail *= 1.0 - 0.7 * glaze;
	}
	float snow = lies.z;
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
## Leaves that fall in autumn (Seasons).
const SEASONS := "res://addons/iris_world/ground/seasons_shaders.gd"
## Burnt land and trees (Wildfires).
const FIRE := "res://addons/iris_world/fire/wildfire_shaders.gd"
const FIRE_GROUND := """
	if (FIRE_WHERE fire_light.z > 0.5) {
		FireMark fire = fire_mark((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);
		// Black ground takes up more sun, and what still glows under the ash is hot
		t += fire.burnt * vec2(6.0 * clamp((t.x - t.y) * 0.1, 0.0, 1.0), 0.0) + fire_heat(fire) + 500.0 * fire_embers(fire, 1.0);
	}
"""
const MOTIONS := ["rotor", "yaw", "hang", "on_wire", "flag", "windsock", "afloat"]

static var _cache := {}


## The twin shader for a cull mode ("cull_back", "cull_disabled", "cull_front") and alpha scissor or not.
## `move`: a shader include with the function vehicle_move(), or with IR_MOVE defined as the call that moves VERTEX and NORMAL, for surfaces
## whose vertices the visible shader moves ("": none).
## `plant`: part of a plant that moves in the wind (0: not one, 1: wood, 2: leaves; meta "plant" of the loader's materials).
## `leaves`: "tree" or "far" for the leaves of a deciduous tree: they fall with Seasons, whose uniform season_autumn is the caller's.
## `burns`: what wildfires do to it: "ground", "wood", "leaves", "far" (WildfireShaders.key_of()), "": nothing.
## `lying`: a shader include that says what the weather left on an entity (it defines IR_LYING, ir_lying_lift() and ir_lying()); that of
## `move` may say it too.
## `motion`: how a thing of the tiles moves by itself (meta "motion"); its uniform motion_values is the caller's.
static func twin(cull: String, alpha_scissor: bool, move := "", plant := 0, motion := "", leaves := "", burns := "", lying := "") -> Shader:
	if not motion in MOTIONS:
		motion = ""
	var key := "%s|%s|%s|%d|%s|%s|%s|%s" % [cull, alpha_scissor, move, plant, motion, leaves, burns, lying]
	if not _cache.has(key):
		var code := TWIN.replace("CULL", cull).replace("#include_common", COMMON).replace("\tIR_BAND", "\t" + BAND)
		code = code.replace("SCISSOR_LINE", "ALPHA = a;\n\tALPHA_SCISSOR_THRESHOLD = scissor;" if alpha_scissor else "")
		code = code.replace("#include_lying", '#include "%s"' % lying if not lying.is_empty() else "")
		code = code.replace("#include_move", '#include "%s"' % move if not move.is_empty() else "")
		code = code.replace("MOVE_LINE", "#ifdef IR_MOVE\n\tIR_MOVE;\n#else\n\tvehicle_move(VERTEX, NORMAL, int(UV2.x * 255.0 + 0.5));\n#endif" if not move.is_empty() else "")
		var weather := has_weather()
		code = code.replace("#include_weather", (load(WEATHER) as GDScript).get_script_constant_map().HEAD + "\n#define GROUND_WEATHER_NOISE\n" if weather else "")
		code = code.replace("SNOW_LINES", SNOW if weather else "")
		var wind := {"HEAD": "", "LINES": ""}
		if plant > 0 and ResourceLoader.exists(WIND):
			load("res://addons/iris_world/atmosphere/plant_wind.gd").register_globals()
			wind = (load(WIND) as GDScript).get_script_constant_map()
		elif motion != "" and ResourceLoader.exists(MOTION):
			load("res://addons/iris_world/motion/tile_motion.gd").register_globals()
			var lines: RefCounted = load(MOTION).lines(motion)
			if lines != null:
				wind = {"HEAD": lines.head, "LINES": lines.vertex}
		code = code.replace("#include_wind", wind.HEAD).replace("WIND_LINES", wind.LINES.replace("LEAF", "1.0" if plant == 2 else "0.0"))
		var fall := {"head": "", "vertex": "", "leaves": ""}
		if leaves != "" and alpha_scissor and ResourceLoader.exists(SEASONS):
			load("res://addons/iris_world/ground/seasons.gd").register_globals()
			fall = load(SEASONS).leaves(leaves)
		code = code.replace("#include_leaves", fall.head).replace("LEAF_VERTEX", fall.vertex).replace("LEAF_LINES", fall.leaves)
		var fire := {"head": "", "vertex": "", "leaves": ""}
		if burns != "":
			var shaders: GDScript = load(FIRE)
			shaders.register_globals()
			fire = shaders.twin(burns) if burns != "ground" else {"head": shaders.INCLUDE, "vertex": "", "leaves": ""}
		code = code.replace("#include_fire", fire.head).replace("FIRE_VERTEX", fire.vertex).replace("FIRE_LEAVES", fire.leaves if alpha_scissor else "") \
				.replace("FIRE_LINES", FIRE_GROUND.replace("FIRE_WHERE", "row < 0 &&") if burns == "ground" else "")
		var s := Shader.new()
		s.code = code
		_cache[key] = s
	return _cache[key]


## Whether the tile loader's addon has GroundWeather; its global uniforms are registered then.
static func has_weather() -> bool:
	if not ResourceLoader.exists(WEATHER):
		return false
	load(GROUND_WEATHER).register_globals()
	return true


static var _globals_added := false


## Adds the globals that the project does not have yet (Iris names them in project.godot, for the effects that are compiled before any
## infrared camera is there). Once per process: removing them would break the shaders.
static func register_globals() -> void:
	if _globals_added:
		return
	_globals_added = true
	for g in GLOBALS:
		if ProjectSettings.has_setting("shader_globals/" + g):
			continue
		var value: Variant = Vector4.ZERO
		if GLOBALS[g] == RenderingServer.GLOBAL_VAR_TYPE_SAMPLER2D:
			var img := Image.create(IRThermalModel.BINS + 2, 1, false, Image.FORMAT_RGBAF)
			img.fill(Color(290, 290, 0, 0))
			value = ImageTexture.create_from_image(img)
		RenderingServer.global_shader_parameter_add(g, GLOBALS[g], value)


static func emitter() -> Shader:
	if not _cache.has("emitter"):
		var s := Shader.new()
		s.code = EMITTER.replace("#include_common", COMMON).replace("\tIR_BAND", "\t" + BAND)
		_cache["emitter"] = s
	return _cache["emitter"]


static func plume() -> Shader:
	if not _cache.has("plume"):
		var s := Shader.new()
		s.code = PLUME.replace("#include_common", COMMON).replace("\tIR_BAND", "\t" + BAND)
		_cache["plume"] = s
	return _cache["plume"]
