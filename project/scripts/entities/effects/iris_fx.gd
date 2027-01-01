class_name IrisFx
extends RefCounted
## Helpers shared by the entity and detonation effects (SmokeTrail, ExhaustEffect, EntityEffects, DetonationEffect):
## the clock particle birth times are measured on, the Atmosphere (exposure, wind), and ECEF <-> engine conversions
## through the georeference (positions kept in ECEF doubles so they stay put while the floating origin moves).

## Render layer of the effect particles (smoke, fire, explosion puffs), and only that one: the effects' own lights
## (explosion, afterburner, fire) leave it out of their cull mask, so a puff is not lit from inside by the fire it
## belongs to (it would turn white); the sun, the moon and the other lights still light it. Cameras see it (their
## default cull mask has every layer).
const PARTICLE_LAYER := 1 << 17
## The layers of an effect that infrared cameras see too (the second is IRScene.TWIN_LAYER): its shader then ends with a line of
## iris_ir/shaders/ir_seen.gdshaderinc. Also what the effects' own lights leave out.
const EFFECT_LAYERS := PARTICLE_LAYER | 1 << 24
## Render layer of annotations (entity labels). IR cameras draw only their twins, so they do not show it.
const ANNOTATION_LAYER := 1 << 18

## Exposure (display units per lux) without an Atmosphere in the scene: about noon.
const FALLBACK_EXPOSURE := 0.85 / 100000.0

## Render priority of the cloud masks: after every other translucent surface.
const CLOUD_MASK_PRIORITY := Material.RENDER_PRIORITY_MAX

static var _clock_start := IrisTime.steady()
static var _grain: ImageTexture3D
static var _mask_shaders := {} # effect Shader -> its cloud mask Shader


## Seconds on the clock particle birth times are measured on (shared by every effect, so shaders can be given one
## `now`).
static func now() -> float:
	return IrisTime.steady() - _clock_start


## Random numbers for an effect that every computer showing the scene draws alike: from what the effect belongs to (an entity's
## Sen id, a place).
static func random(of: Variant) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(of)
	return rng


## Random numbers in a cube of 32, for the noise of smoke_volume.gdshaderinc: the same on every computer.
static func grain() -> ImageTexture3D:
	if _grain == null:
		var rng := random("grain")
		var slices: Array[Image] = []
		for z in 32:
			var data := PackedByteArray()
			data.resize(1024)
			for i in 1024:
				data[i] = rng.randi() & 0xff
			slices.append(Image.create_from_data(32, 32, false, Image.FORMAT_R8, data))
		_grain = ImageTexture3D.new()
		_grain.create(Image.FORMAT_R8, 32, 32, 32, false, slices)
	return _grain


## Display units per lux: luminances times this are what the screen shows (the Atmosphere follows the sky).
static func exposure(tree: SceneTree) -> float:
	var atmo := IrisNodes.atmosphere(tree)
	return atmo.exposure if atmo != null else FALLBACK_EXPOSURE


## The georeference entities are placed with: the BaseEntityManager's above `node`, else the first in the scene.
static func find_georeference(node: Node) -> CesiumGeoreference:
	var n := node.get_parent() if node != null else null
	while n != null:
		if n is BaseEntityManager and n.georeference != null:
			return n.georeference
		n = n.get_parent()
	if node == null or not node.is_inside_tree():
		return null
	return IrisNodes.georeference(node.get_tree())


## Engine position of an ECEF point (doubles until the offset from the floating origin).
static func ecef_to_engine(georeference: CesiumGeoreference, ecef: PackedFloat64Array) -> Vector3:
	var basis := georeference.get_tx_ecef_to_engine().basis
	return basis * Vector3(ecef[0] - georeference.get_ecef_x(), ecef[1] - georeference.get_ecef_y(),
			ecef[2] - georeference.get_ecef_z())


## ECEF of an engine position.
static func engine_to_ecef(georeference: CesiumGeoreference, p: Vector3) -> PackedFloat64Array:
	var d := georeference.get_tx_ecef_to_engine().basis.inverse() * p
	return PackedFloat64Array([georeference.get_ecef_x() + d.x, georeference.get_ecef_y() + d.y,
			georeference.get_ecef_z() + d.z])


## Local vertical (geodetic up) at an ECEF point, in ECEF.
static func up_ecef(ecef: PackedFloat64Array) -> Vector3:
	var lla := CesiumGeoreference.ecef_to_lla(ecef[0], ecef[1], ecef[2])
	var lat := deg_to_rad(lla[0])
	var lon := deg_to_rad(lla[1])
	return Vector3(cos(lat) * cos(lon), cos(lat) * sin(lon), sin(lat))


## Wind (from the Atmosphere) at an ECEF point, in ECEF, m/s.
static func wind_ecef(tree: SceneTree, ecef: PackedFloat64Array) -> Vector3:
	var atmo := IrisNodes.atmosphere(tree)
	if atmo == null or atmo.wind_speed <= 0.0:
		return Vector3.ZERO
	var lla := CesiumGeoreference.ecef_to_lla(ecef[0], ecef[1], ecef[2])
	var lat := deg_to_rad(lla[0])
	var lon := deg_to_rad(lla[1])
	var east := Vector3(-sin(lon), cos(lon), 0.0)
	var north := Vector3(-sin(lat) * cos(lon), -sin(lat) * sin(lon), cos(lat))
	var from := deg_to_rad(atmo.wind_direction)
	return -(east * sin(from) + north * cos(from)) * atmo.wind_speed


## Gives `material` (an effect's ShaderMaterial) a cloud mask: a next pass, drawn after every other translucent
## surface, that runs the effect's own shader but adds no colour: it writes the effect's depth where it shows, and
## adds what glows (additive shaders: their colour; the others: their emission) to the colour's alpha. The volumetric
## clouds read both after the transparent pass (VolumetricCloudsEffect): the cloud in front of the effect covers it,
## the cloud behind shows through it only by what it leaves uncovered. Without one, a translucent effect writes no
## depth and any cloud behind it is drawn over it.
## Call it again after changing the material's parameters: the mask takes them (instance uniforms are shared).
static func cloud_mask(material: ShaderMaterial) -> ShaderMaterial:
	if material == null or material.shader == null:
		return null
	var mask := material.next_pass as ShaderMaterial
	if mask == null:
		var shader := _mask_shader(material.shader)
		if shader == null:
			return null
		mask = ShaderMaterial.new()
		mask.shader = shader
		mask.render_priority = CLOUD_MASK_PRIORITY
		material.next_pass = mask
	for uniform in material.shader.get_shader_uniform_list():
		var key: String = uniform["name"]
		mask.set_shader_parameter(key, material.get_shader_parameter(key))
	return mask


## The cloud mask of an effect shader (cached): its code with the render mode of a mask and, at the end of
## fragment(), the coverage of what glows (as alpha, added: blend_add adds alpha * alpha) and no colour.
static func _mask_shader(shader: Shader) -> Shader:
	if _mask_shaders.has(shader):
		return _mask_shaders[shader]
	var code := shader.code
	var mode := RegEx.create_from_string("render_mode([^;]*);").search(code)
	var start := code.find("void fragment()")
	var open := code.find("{", start)
	if mode == null or start < 0 or open < 0:
		push_error("IrisFx.cloud_mask: cannot read the shader %s" % shader.resource_path)
		_mask_shaders[shader] = null
		return null
	var depth := 0
	var close := -1
	for i in range(open, code.length()):
		if code[i] == "{":
			depth += 1
		elif code[i] == "}":
			depth -= 1
			if depth == 0:
				close = i
				break
	var additive := mode.get_string(1).contains("blend_add")
	var flags := "unshaded, blend_add, depth_draw_always, cull_disabled, fog_disabled, shadows_disabled"
	if mode.get_string(1).contains("skip_vertex_transform"):
		flags += ", skip_vertex_transform"
	var tail := ""
	if additive:
		tail = """
	// Cloud mask (IrisFx.cloud_mask): depth where the effect shows, its light as coverage
	float iris_glow = clamp(max(ALBEDO.r, max(ALBEDO.g, ALBEDO.b)), 0.0, 1.0);
	if (iris_glow < 0.004) {
		discard;
	}
	ALPHA = sqrt(iris_glow);
	ALBEDO = vec3(0.0);
"""
	else:
		tail = """
	// Cloud mask (IrisFx.cloud_mask): depth where the effect shows, its glow as coverage (the smoke's own alpha
	// is already in the colour's alpha)
	float iris_glow = clamp(max(EMISSION.r, max(EMISSION.g, EMISSION.b)), 0.0, 1.0) * (1.0 - clamp(ALPHA, 0.0, 1.0));
	if (ALPHA < 0.004 && iris_glow < 0.004) {
		discard;
	}
	ALPHA = sqrt(iris_glow);
	ALBEDO = vec3(0.0);
	EMISSION = vec3(0.0);
"""
	# Infrared cameras have no clouds of that kind, and read the depth as that of what is behind the effect
	tail = "\n\tif ((CAMERA_VISIBLE_LAYERS & 0x01000001u) == 0x01000000u) { discard; }" + tail
	code = code.substr(0, close) + tail + code.substr(close)
	code = code.substr(0, mode.get_start()) + "render_mode %s;" % flags + code.substr(mode.get_end())
	var mask := Shader.new()
	mask.code = code
	_mask_shaders[shader] = mask
	return mask

