class_name WildfireShaders
extends RefCounted
## Shader code of wildfires for the materials of the tiles: burnt ground with embers, black trees without leaves, the shade of the smoke.

const SurfaceShader := preload("res://addons/cesium_godot/atmosphere/surface_shader.gd")
const INCLUDE := "#include \"res://addons/iris_world/fire/fire_ground.gdshaderinc\"\n"
## Fires drawn at once: the nearest.
const MOST := 4

const GLOBALS := {
	&"fire_maps": RenderingServer.GLOBAL_VAR_TYPE_SAMPLER2DARRAY,
	&"fire_places": RenderingServer.GLOBAL_VAR_TYPE_MAT4,
	&"fire_outs": RenderingServer.GLOBAL_VAR_TYPE_VEC4,
	&"fire_light": RenderingServer.GLOBAL_VAR_TYPE_VEC4,
	&"fire_shades": RenderingServer.GLOBAL_VAR_TYPE_SAMPLER2DARRAY,
	&"fire_shade_places": RenderingServer.GLOBAL_VAR_TYPE_MAT4,
	&"fire_sun": RenderingServer.GLOBAL_VAR_TYPE_VEC4,
}

const GROUND := """
	if (fire_light.z > 0.5) {
		vec3 fire_world = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
		FireMark fire = fire_mark(fire_world);
		if (fire.burnt > 0.0) {
			float fire_pixel = length(fwidth(fire_world.xz));
			ALBEDO = fire_ground(ALBEDO, fire, fire_pixel);
			ROUGHNESS = mix(ROUGHNESS, 1.0, fire.burnt);
			SPECULAR *= 1.0 - 0.7 * fire.burnt;
			EMISSION += fire_ember_light(fire_embers(fire, fire_pixel));
		}
		ALBEDO *= mix(0.42, 1.0, fire_shade(fire_world));
	}
"""

## Before the wind: a leaf keeps its place in the plant.
const PLANT_HEAD := INCLUDE + """
#ifndef FIRE_PLANT
#define FIRE_PLANT
varying vec3 fire_leaf;  // the place in the plant at rest
varying vec4 fire_plant; // burnt 0..1, seconds since, its own number 0..1, height over the foot (m)
varying vec2 fire_where;
#endif
"""
const PLANT_VERTEX := """
	fire_leaf = VERTEX;
	fire_plant = vec4(0.0, 0.0, 0.0, 1.0);
	if (fire_light.z > 0.5) {
		vec3 fire_foot = (MODEL_MATRIX * vec4(CUSTOM1.xyz, 1.0)).xyz;
		FireMark fire = fire_mark(fire_foot);
		float fire_high = max((MODEL_MATRIX * vec4(VERTEX, 1.0)).y - fire_foot.y, 0.0);
		fire_plant = vec4(fire.burnt, fire.age, fire_hash(floor(fire.at * 2.0)), fire_high);
		fire_where = fire.at;
		FIELD
	}
"""
## Crops and grass burn down to stubble.
const FIELD := """if (abs(CUSTOM1.w) * length(MODEL_MATRIX[1].xyz) < 2.0) {
			VERTEX = CUSTOM1.xyz + (VERTEX - CUSTOM1.xyz) * mix(1.0, 0.1, fire.burnt * smoothstep(2.0, 25.0, fire.age));
		}"""
## GONE is what happens to a leaf that burnt.
const LEAVES := """
	if (fire_plant.x > 0.01) {
		float fire_lump = fire_hash(floor(fire_leaf.xz * 2.3) + floor(fire_leaf.y * 2.3) * 17.0);
		// Some trees lose everything, in others the top stays on, brown
		float fire_all = mix(0.45, 1.25, fire_plant.z) - smoothstep(6.0, 22.0, fire_plant.w) * 0.35;
		float fire_time = smoothstep(4.0, 45.0, fire_plant.y + fire_lump * 8.0) * fire_plant.x;
		if (fire_lump < fire_all * fire_time * REST) {
			GONE
		}
		float fire_l = dot(ALBEDO, vec3(0.2126, 0.7152, 0.0722));
		vec3 fire_brown = mix(vec3(0.5, 0.27, 0.11), vec3(0.16, 0.12, 0.10), smoothstep(0.35, 0.8, fire_all + fire_lump * 0.3)) * (fire_l * 1.3 + 0.015);
		ALBEDO = mix(ALBEDO, fire_brown, fire_time * fire_light.w);
	}
	ALBEDO *= mix(0.42, 1.0, fire_light.z > 0.5 ? fire_shade((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz) : 1.0);
"""
const WOOD := """
	if (fire_plant.x > 0.01) {
		float fire_soot = fire_plant.x * smoothstep(3.0, 30.0, fire_plant.y) * (1.0 - 0.65 * smoothstep(3.0, 14.0, fire_plant.w)) * fire_light.w;
		ALBEDO = mix(ALBEDO, vec3(0.018, 0.016, 0.015), fire_soot * 0.95);
		float fire_glow = exp(-fire_plant.y / 260.0) * smoothstep(0.62, 0.8, fire_noise(fire_leaf.xz * 9.0 + fire_leaf.y * 5.0)) * (1.0 - smoothstep(0.5, 3.0, fire_plant.w));
		EMISSION += fire_ember_light(fire_glow * fire_plant.x * 0.8);
	}
	ALBEDO *= mix(0.42, 1.0, fire_light.z > 0.5 ? fire_shade((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz) : 1.0);
"""

static var _added := false
static var _none: Texture2DArray
static var _clear: Texture2DArray


static func register_globals() -> void:
	if _added:
		return
	_added = true
	_none = Texture2DArray.new()
	_none.create_from_images([Image.create(1, 1, false, Image.FORMAT_RGH)])
	_clear = Texture2DArray.new()
	var white := Image.create(1, 1, false, Image.FORMAT_RGBA8)
	white.fill(Color.WHITE)
	_clear.create_from_images([white])
	for key in GLOBALS:
		var value: Variant = Vector4.ZERO
		match GLOBALS[key]:
			RenderingServer.GLOBAL_VAR_TYPE_MAT4: value = Projection(Vector4.ZERO, Vector4.ZERO, Vector4.ZERO, Vector4.ZERO)
			RenderingServer.GLOBAL_VAR_TYPE_SAMPLER2DARRAY: value = (_clear if key == &"fire_shades" else _none).get_rid()
		RenderingServer.global_shader_parameter_add(key, GLOBALS[key], value)


## No fire anywhere.
static func clear() -> void:
	RenderingServer.global_shader_parameter_set(&"fire_light", Vector4.ZERO)
	RenderingServer.global_shader_parameter_set(&"fire_places", Projection(Vector4.ZERO, Vector4.ZERO, Vector4.ZERO, Vector4.ZERO))
	RenderingServer.global_shader_parameter_set(&"fire_shade_places", Projection(Vector4.ZERO, Vector4.ZERO, Vector4.ZERO, Vector4.ZERO))
	RenderingServer.global_shader_parameter_set(&"fire_maps", _none.get_rid())
	RenderingServer.global_shader_parameter_set(&"fire_shades", _clear.get_rid())


## "ground", "wood", "leaves", "far" (pictures of trees) or "" for what does not burn.
static func key_of(m: BaseMaterial3D) -> String:
	if m.has_meta(&"landcover_class_texture"):
		return "ground"
	var plant := str(m.get_meta(&"plant_name", ""))
	if plant.contains("_far") or plant.contains("billboard"):
		return "far"
	return ["", "wood", "leaves"][clampi(int(m.get_meta(&"plant", 0)), 0, 2)]


static func places(key: String) -> SurfaceShader.Lines:
	if key == "views":
		key = "far"
	if key == "" or key == "ground":
		return null
	return SurfaceShader.Lines.new(PLANT_HEAD, PLANT_VERTEX.replace("FIELD", "" if key == "far" else FIELD), "")


static func looks(key: String, lit: bool) -> SurfaceShader.Lines:
	match key:
		"ground": return SurfaceShader.Lines.new(INCLUDE, "", GROUND) if lit else null
		"wood": return SurfaceShader.Lines.new(PLANT_HEAD, "", WOOD)
		"leaves", "far", "views": return SurfaceShader.Lines.new(PLANT_HEAD, "", _leaves(key, "ALPHA = 0.0;"))
	return null


static func _leaves(key: String, gone: String) -> String:
	var lines := LEAVES.replace("REST", "0.7" if key != "leaves" else "1.0").replace("GONE", gone)
	# (the card of TreeViews is not where the tree is: it says which place of the tree a pixel shows)
	return lines.replace("fire_leaf", "views_at") if key == "views" else lines


## For a thermal twin: {head, vertex, leaves}; `a` is the pixel's alpha there.
static func twin(key: String) -> Dictionary:
	var leaves := LEAVES.substr(0, LEAVES.find("		float fire_l =")) + "	}\n"
	return {"head": PLANT_HEAD, "vertex": PLANT_VERTEX.replace("FIELD", "" if key == "far" else FIELD),
			"leaves": leaves.replace("REST", "0.7" if key == "far" else "1.0").replace("GONE", "a = 0.0;") if key != "wood" else ""}
