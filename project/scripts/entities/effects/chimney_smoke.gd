class_name ChimneySmoke
extends Node3D
## Smoke from the chimneys and steam from the cooling towers of the tiles. The tileset marks where they come out (materials with
## extras.motion "smoke" or "steam", on a small disc in the mouth); each of the nearest ones gets a plume (chimney_smoke.gdshader)
## that rises, bends with the wind of the Atmosphere and streams. Chimneys of homes smoke when it is cold, some of them.
##
## Which ones smoke, and how, follows from the place on the Earth, and the movement from IrisTime: the same on every computer of a
## wall. Infrared cameras do not see the plumes: water drops and fine dust that thin out quickly hide little there.

@export var tileset: Node
@export var atmosphere: Atmosphere
@export var georeference: CesiumGeoreference
@export var enabled := true
## How much comes out, compared with what is usual.
@export_range(0.0, 3.0, 0.05) var strength := 1.0
## Share of the chimneys of homes that smoke when it freezes; at 15 degrees Celsius none does.
@export_range(0.0, 1.0, 0.05) var homes := 0.35
## Plumes drawn at once: the nearest and largest. This computer's own business.
@export_range(0, 64) var most := 24

const SMOKE := "smoke"
const STEAM := "steam"
## What a plume is made of: colour, optical depth through the mouth, seconds it is seen, speed (m/s) and warmth (share over the air's
## temperature) with which it comes out.
const WORKS := {"color": Color(0.80, 0.79, 0.78), "deep": 1.3, "seconds": 45.0, "speed": 7.0, "warm": 0.35}
const HOME := {"color": Color(0.74, 0.76, 0.80), "deep": 0.8, "seconds": 11.0, "speed": 1.0, "warm": 0.25}
const TOWER := {"color": Color(0.95, 0.95, 0.96), "deep": 5.0, "seconds": 55.0, "speed": 3.5, "warm": 0.045}

var _shader: Shader = preload("res://scripts/entities/effects/chimney_smoke.gdshader")
var _material: ShaderMaterial
var _flues := {} # node instance id -> {node: WeakRef, flues: [{at, radius, steam, home}]} (at: in the node)
var _plumes: Array[MeshInstance3D] = []
var _choice: Array = [] # of what is drawn: [flue, node]
var _wait := 0


func _ready() -> void:
	process_priority = IrisOrder.TRAILS
	_material = ShaderMaterial.new()
	_material.shader = _shader
	_material.set_shader_parameter(&"grain", IrisFx.grain())
	IrisFx.cloud_mask(_material)
	TileNodes.follow(self, tileset, _add)


func _add(node: GeometryInstance3D) -> void:
	if _flues.has(node.get_instance_id()) or node.has_meta(&"ir_twin"):
		return
	var found := flues_of(node)
	if not found.is_empty():
		_flues[node.get_instance_id()] = {"node": weakref(node), "flues": found}


## The mouths in a node of the tiles: {at: place in the node, above: m that the plume begins over it, radius: m, steam: bool, home: bool}.
static func flues_of(node: GeometryInstance3D) -> Array:
	var copies: Array[Transform3D] = [Transform3D.IDENTITY]
	var mesh: Mesh = null
	if node is MeshInstance3D:
		mesh = (node as MeshInstance3D).mesh
	elif node is MultiMeshInstance3D and (node as MultiMeshInstance3D).multimesh != null:
		mesh = (node as MultiMeshInstance3D).multimesh.mesh
	if mesh == null:
		return []
	var found := []
	for s in mesh.get_surface_count():
		var m := mesh.surface_get_material(s)
		var kind := str(m.get_meta(&"motion", "")) if m != null else ""
		if (kind != SMOKE and kind != STEAM) or m.get_meta(&"shadow_only", false):
			continue
		if node is MultiMeshInstance3D and copies.size() == 1:
			copies = _copies((node as MultiMeshInstance3D).multimesh)
		var numbers: Vector4 = m.get_meta(&"motion_values", Vector4.ZERO)
		for mouth in mouths(mesh.surface_get_arrays(s), numbers.x):
			for copy in copies:
				found.append({"at": copy * Vector3(mouth.at), "above": mouth.above, "radius": mouth.radius * copy.basis.x.length(),
						"steam": kind == STEAM, "home": numbers.y > 0.5})
	return found


static func _copies(multimesh: MultiMesh) -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	var rows: PackedFloat32Array = multimesh.get_meta(&"transforms", PackedFloat32Array())
	if rows.is_empty():
		rows = multimesh.buffer
	var each := rows.size() / maxi(multimesh.instance_count, 1)
	for i in multimesh.instance_count:
		var o := i * each
		out.append(Transform3D(Vector3(rows[o], rows[o + 4], rows[o + 8]), Vector3(rows[o + 1], rows[o + 5], rows[o + 9]),
				Vector3(rows[o + 2], rows[o + 6], rows[o + 10]), Vector3(rows[o + 3], rows[o + 7], rows[o + 11])))
	return out


## The separate discs of a surface: {at: Vector3, radius: float, above: m that the plume begins over it}. Without `radius` it is in
## the texture coordinates with `above`, or as wide as the disc.
static func mouths(arrays: Array, radius: float) -> Array:
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var numbers: Variant = arrays[Mesh.ARRAY_TEX_UV]
	# Points that share a triangle, or a place, belong to one disc
	var disc := PackedInt32Array(range(points.size()))
	var root := func(i: int) -> int:
		while disc[i] != i:
			i = disc[i]
		return i
	var there := {}
	for i in points.size():
		disc[root.call(i)] = root.call(there.get_or_add(points[i].snappedf(0.01), i))
	var triangles: Variant = arrays[Mesh.ARRAY_INDEX]
	if triangles == null or triangles.is_empty():
		triangles = PackedInt32Array(range(points.size()))
	for i in range(0, triangles.size() - 2, 3):
		for k in [1, 2]:
			disc[root.call(triangles[i + k])] = root.call(triangles[i])
	var by_root := {}
	for i in points.size():
		var f: Array = by_root.get_or_add(root.call(i), [Vector3.ZERO, 0.0, [], numbers[i] if numbers != null and radius <= 0.0 else Vector2.ZERO])
		f[0] += points[i]
		f[1] += 1.0
		f[2].append(points[i])
	var found := by_root.values()
	return found.map(func(f: Array) -> Dictionary:
		var at: Vector3 = f[0] / f[1]
		var reach := 0.0
		for p: Vector3 in f[2]:
			reach = maxf(reach, at.distance_to(p))
		return {"at": at, "radius": radius if radius > 0.0 else f[3].x if f[3].x > 0.0 else reach, "above": f[3].y})


## Of 100 chimneys of homes, how many smoke at a temperature.
func share_of_homes(temperature: float) -> float:
	return homes * clampf((15.0 - temperature) / 15.0, 0.0, 1.0)


## How fast a plume rises: K of height = K t^(2/3) (Briggs, for hot air that comes out with a speed into a wind).
static func rise(radius: float, speed: float, warm: float, wind: float) -> float:
	return 1.6 * pow(9.81 * speed * radius * radius * warm, 1.0 / 3.0) * pow(maxf(wind, 1.0), -1.0 / 3.0)


func _process(_delta: float) -> void:
	_wait -= 1
	if _wait <= 0:
		_wait = 20
		_choose()
	var speed := 0.0
	var to := Vector3(0.0, 0.0, -1.0)
	var dampness := 60.0
	if atmosphere != null:
		var from := deg_to_rad(atmosphere.wind_direction)
		speed = atmosphere.wind_speed
		to = Vector3(-sin(from), 0.0, cos(from))
		dampness = atmosphere.humidity if atmosphere.humidity > 0.0 else 60.0 + 30.0 * float(atmosphere.precipitation != 0)
	speed = maxf(speed, 0.7)
	_material.set_shader_parameter(&"now", IrisTime.shader_time())
	IrisFx.cloud_mask(_material)
	for i in _plumes.size():
		var plume := _plumes[i]
		plume.visible = i < _choice.size() and _is_there(_choice[i][1])
		if not plume.visible:
			continue
		var flue: Dictionary = _choice[i][0]
		var kind: Dictionary = TOWER if flue.steam else HOME if flue.home else WORKS
		plume.global_position = _choice[i][1].global_transform * flue.at + Vector3.UP * flue.above
		var seconds: float = kind.seconds * (clampf(dampness / 60.0, 0.6, 1.6) if flue.steam else 1.0)
		if flue.steam:
			seconds *= clampf(sqrt(flue.radius / 12.0), 0.35, 1.6) # (what is wider dries later)
		var k := rise(flue.radius, kind.speed, kind.warm, speed)
		plume.set_instance_shader_parameter(&"plume", Vector4(flue.radius, k, seconds, flue.number))
		plume.set_instance_shader_parameter(&"wind", Vector4(to.x, to.y, to.z, speed))
		var color: Color = kind.color
		plume.set_instance_shader_parameter(&"body", Color(color, kind.deep * strength))
		plume.set_instance_shader_parameter(&"steam", float(flue.steam))
		var far := speed * seconds
		var high := k * pow(seconds, 2.0 / 3.0)
		var wide: float = (flue.radius + 0.36 * high + 0.05 * far) * 1.45 + 2.0 # REACH of the shader
		plume.custom_aabb = AABB(Vector3(-far - wide, -wide, -far - wide), Vector3(2.0 * (far + wide), high + 2.0 * wide, 2.0 * (far + wide)))


## Tiles leave the scene, or are hidden, when others take their place.
static func _is_there(node: Variant) -> bool:
	return is_instance_valid(node) and node.is_inside_tree() and node.is_visible_in_tree()


## The nearest and largest mouths that smoke now.
func _choose() -> void:
	_choice.clear()
	var camera := get_viewport().get_camera_3d()
	var here := camera.global_position if camera != null else Vector3.ZERO
	var temperature := atmosphere.air_temperature if atmosphere != null else 15.0
	var share := share_of_homes(temperature)
	var found := []
	for id in _flues.keys():
		var node: GeometryInstance3D = _flues[id].node.get_ref()
		if node == null:
			_flues.erase(id)
			continue
		if not enabled or strength <= 0.0 or not _is_there(node):
			continue
		for flue in _flues[id].flues:
			var at: Vector3 = node.global_transform * flue.at
			if not flue.has("number"):
				flue["number"] = number_of(at, georeference)
			if flue.home and fposmod(flue.number * 7.919, 1.0) >= share:
				continue
			found.append([at.distance_to(here) / sqrt(flue.radius + 0.05), flue, node, at])
	found.sort_custom(func(a, b): return a[0] < b[0])
	for f in found:
		if _choice.size() >= most:
			break
		# (a tile and the finer one that takes its place may both be there for a moment)
		if _choice.any(func(c: Array) -> bool: return c[2].distance_to(f[3]) < 1.5):
			continue
		_choice.append([f[1], f[2], f[3]])
	while _plumes.size() < _choice.size():
		var plume := MeshInstance3D.new()
		plume.mesh = BoxMesh.new()
		plume.material_override = _material
		plume.layers = IrisFx.PARTICLE_LAYER
		plume.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		plume.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		plume.top_level = true
		plume.set_meta(&"ir_ignore", true)
		add_child(plume)
		_plumes.append(plume)


## The number of a chimney, 0 to 1: from its place on the Earth, whole metres.
static func number_of(at: Vector3, of: CesiumGeoreference) -> float:
	var ecef := IrisFx.engine_to_ecef(of, at) if of != null else PackedFloat64Array([at.x, at.y, at.z])
	return IrisFx.random([roundi(ecef[0] / 2.0), roundi(ecef[1] / 2.0), roundi(ecef[2] / 2.0)]).randf()
