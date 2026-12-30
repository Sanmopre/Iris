class_name GasFlares
extends Node
## The flares of refineries (tiler layer `industry`): surfaces of the tiles whose material is "flame" get a flame that moves
## (gas_flare.gdshader), and a light at the burner that flickers and lights the units around it at night.
##
## A host switches them like other lights, by the group of their material (industry/flares). The clock is IrisTime's, so the
## flames are the same on every computer of a wall. The infrared camera takes the surfaces as they are: burning gas (IRMaterials "flame").

const SURFACE := "flame"

@export var tileset: Node
@export var atmosphere: Node
## Radiance of the flame, cd/m2, and the brightest it is drawn (display units, 1 = white).
@export var luminance := 40000.0
@export var max_display := 3.5
@export var min_display := 1.6
## The light at the burner: intensity (cd), the most it adds at 30 m (display units), how far it reaches (m).
@export var intensity := 250000.0
@export var pool_max_display := 8.0
@export var light_range := 400.0
@export var light_color := Color(1.0, 0.56, 0.22)

var _shader: Shader = preload("res://scripts/entities/effects/gas_flare.gdshader")
var _materials := {} # light group -> ShaderMaterial
var _lights: Array[OmniLight3D] = []


func _ready() -> void:
	get_tree().node_added.connect(_on_node_added)
	var root: Node = tileset if tileset != null else get_tree().current_scene
	if root != null:
		for n in root.find_children("*", "MeshInstance3D", true, false):
			_on_node_added(n)


func _on_node_added(node: Node) -> void:
	if node is MeshInstance3D and (tileset == null or tileset.is_ancestor_of(node)):
		_dress.call_deferred(node)


func _dress(node: Variant) -> void:
	if not is_instance_valid(node) or not node.is_inside_tree() or node.has_meta(&"ir_twin") or node.mesh == null:
		return
	var mesh: Mesh = node.mesh
	for s in mesh.get_surface_count():
		var m := mesh.surface_get_material(s)
		if m == null or str(m.get_meta(&"surface_material", "")) != SURFACE:
			continue
		# In the mesh itself: while the detail changes softly, the loader has a material of its own on the node (TileFader)
		var group := str(m.get_meta(&"light_group", ""))
		if m != _material(group):
			mesh.surface_set_material(s, _material(group))
		if node.has_meta(&"gas_flares"):
			continue # (a tile that comes back)
		if mesh.get_surface_count() == 1:
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		for at in burners(mesh.surface_get_arrays(s)):
			_add_light(node, at, group)
		node.set_meta(&"gas_flares", true)


func _material(group: String) -> ShaderMaterial:
	if not _materials.has(group):
		var m := ShaderMaterial.new()
		m.shader = _shader
		m.set_meta(&"surface_material", SURFACE)
		m.set_meta(&"light_group", group)
		_materials[group] = m
	return _materials[group]


## Where the flames of a surface start: the middle of the lowest vertices of each flare: {position: Vector3, seed: float}.
static func burners(arrays: Array) -> Array:
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	if arrays[Mesh.ARRAY_TEX_UV] == null:
		return []
	var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var tint: Variant = arrays[Mesh.ARRAY_COLOR]
	var found := [] # [sum, count, seed]
	for i in points.size():
		if uv[i].y > 0.001:
			continue
		var seed := roundf((1.0 - tint[i].r) * 255.0) if tint != null else 0.0
		var into: Array = []
		for f in found:
			if (f[0] / f[1]).distance_to(points[i]) < 6.0:
				into = f
				break
		if into.is_empty():
			found.append([points[i], 1.0, seed])
		else:
			into[0] += points[i]
			into[1] += 1.0
	return found.map(func(f: Array) -> Dictionary: return {"position": f[0] / f[1], "seed": f[2]})


func _add_light(node: MeshInstance3D, at: Dictionary, group: String) -> void:
	var light := OmniLight3D.new()
	light.name = "GasFlare"
	light.position = at.position
	light.set_meta(&"light_group", group)
	light.set_meta(&"seed", at.seed)
	light.light_color = light_color
	light.omni_range = light_range
	light.omni_attenuation = 2.0
	light.light_specular = 0.4
	light.shadow_enabled = false
	light.distance_fade_enabled = true
	light.distance_fade_begin = 2500.0
	light.distance_fade_length = 500.0
	node.add_child(light)
	# In the middle of the flame, whatever way is up in the tile's own axes
	light.global_position += Vector3.UP * 5.0
	_lights.append(light)


## How bright a flare's light is at this moment, about 1.
static func flicker(time: float, seed: float) -> float:
	var t := time + seed * 7.3
	return 1.0 + 0.10 * sin(t * 5.1) + 0.07 * sin(t * 11.7 + 1.0) + 0.05 * sin(t * 23.0 + 2.0)


func _process(_delta: float) -> void:
	if _materials.is_empty():
		return
	var exposure := float(atmosphere.get(&"exposure")) if atmosphere != null else 1.0
	var clock := IrisTime.shader_time()
	for group in _materials:
		var m: ShaderMaterial = _materials[group]
		m.set_shader_parameter(&"clock", clock)
		m.set_shader_parameter(&"level", _level(group))
		m.set_shader_parameter(&"brightness", clampf(luminance * exposure, min_display, max_display))
	var energy := minf(intensity * exposure, pool_max_display * 900.0)
	for i in range(_lights.size() - 1, -1, -1):
		var light := _lights[i]
		if not is_instance_valid(light):
			_lights.remove_at(i)
			continue
		light.light_energy = energy * _level(light.get_meta(&"light_group")) * flicker(clock, light.get_meta(&"seed"))
		light.visible = light.light_energy > 1.0


func _level(group: String) -> float:
	return tileset.get_light_group_level(group) if tileset != null and tileset.has_method(&"get_light_group_level") and group != "" else 1.0
