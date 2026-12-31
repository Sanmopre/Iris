class_name Wildlife
extends Node3D
## The animals of the tileset: herds of sheep, goats, cattle and Iberian pigs that graze their way over the pastures, pigeons on the
## squares, storks on the church towers, swifts over the roofs in the evenings of spring and summer, gulls over the harbours.
##
## The tileset lists them (asset.extras.digital_twin.animals of its tileset.json: files with "herds" and "birds", see
## spain_tileset_generator); a tileset without the list has none. Where an animal is and what it does depends on the time alone
## (IrisTime.now()), so several computers show the same. Animals are not entities: nothing collides with them and hosts don't see them.
##
## The models are project/models/animals (tools/animals/make_animals.py), the movement of legs, necks and wings is in
## animal_move.gdshaderinc. A group (one herd, the birds of one place) draws all its animals of one kind in one call per level of detail.

const DIR := "res://models/animals/"
const SHADER := preload("res://scripts/wildlife/animal.gdshader")
const MOVE := "res://scripts/wildlife/animal_move.gdshaderinc"
const PARTS: PackedStringArray = ["body", "front_left", "front_right", "back_left", "back_right", "head", "tail", "wing_left", "wing_right"]
const LEVELS := 3
## Until these distances (m) an animal of 1 m has its first and its second level of detail.
const LEVEL_DISTANCE: PackedFloat32Array = [16.0, 60.0]
## A group within this distance (m) is moved in every frame, others in every EVERY-th.
const NEAR := 90.0
const EVERY := 6
## Animals nearer than this (m) stand on the ground that is drawn; others on the height of the list.
const FEET := 70.0

## How the kinds look and move. coats: one for each quarter of the animals (the last can have white patches); walk: m/s; pause: s at a
## place; stride: swing of the legs (radians); step: length of a whole pace (m); hair: depth and size (1/m) of the coat.
const KINDS := {
	"sheep": {"coats": ["cbbfa4", "c2b498", "b7a688", "d2c8b2"], "walk": 0.55, "pause": 70.0, "stride": 0.42, "step": 0.75, "hair": 1.0, "grain": 42.0},
	"goat": {"coats": ["5c3a26", "3a2a20", "8a7052", "56412f"], "patches": 0.55, "walk": 0.7, "pause": 45.0, "stride": 0.42, "step": 0.8, "hair": 0.35, "grain": 90.0},
	"cow": {"coats": ["57301e", "1d1916", "86684a", "26211e"], "patches": 0.5, "walk": 0.6, "pause": 110.0, "stride": 0.36, "step": 1.35, "hair": 0.12, "grain": 80.0},
	"pig": {"coats": ["2b2827", "332d2a", "252220", "3a312d"], "walk": 0.6, "pause": 40.0, "stride": 0.4, "step": 0.6, "hair": 0.3, "grain": 110.0, "material": "skin"},
	"gull": {"coats": ["ffffff", "ffffff", "ffffff", "ffffff"], "walk": 0.3, "stride": 0.4, "step": 0.2, "hair": 0.1, "grain": 160.0},
	"pigeon": {"coats": ["9a9ca2", "7f848e", "5c6068", "a39a92"], "walk": 0.35, "stride": 0.5, "step": 0.14, "hair": 0.1, "grain": 220.0},
	"stork": {"coats": ["ffffff", "ffffff", "ffffff", "ffffff"], "walk": 0.4, "stride": 0.4, "step": 0.6, "hair": 0.1, "grain": 120.0},
	"gull_flying": {"coats": ["ffffff", "ffffff", "ffffff", "ffffff"], "beat": 1.0, "hair": 0.1, "grain": 160.0},
	"pigeon_flying": {"coats": ["9a9ca2", "7f848e", "5c6068", "a39a92"], "beat": 1.0, "hair": 0.1, "grain": 220.0},
	"stork_flying": {"coats": ["ffffff", "ffffff", "ffffff", "ffffff"], "beat": 1.0, "hair": 0.1, "grain": 120.0},
	"swift_flying": {"coats": ["ffffff", "ffffff", "ffffff", "ffffff"], "beat": 1.0, "hair": 0.1, "grain": 200.0},
	"nest": {"coats": ["ffffff", "ffffff", "ffffff", "ffffff"], "hair": 0.2, "grain": 60.0},
}
const WINGSPAN := {"gull": 1.3, "pigeon": 0.65, "stork": 2.0, "swift": 0.42}

@export var tileset: Cesium3DTileset
@export var georeference: CesiumGeoreference
@export var atmosphere: Atmosphere
@export var clock: CelestialClock
@export var hat_hot_service: HatHotService
@export var enabled := true
## Herds farther from the camera than this are not drawn (m); birds in the air: two thirds of it.
@export_range(100.0, 5000.0, 50.0, "suffix:m") var reach := 1800.0
## The share of the listed animals that is there.
@export_range(0.0, 1.0, 0.05) var amount := 1.0

## The lists have been read (or the tileset has none).
signal loaded
var is_loaded := false

var _groups: Array[Group] = []
var _about := {}
var _models := {} # name -> [Mesh, Mesh, Mesh]
var _frame := 0
var _drawn := 0


func _ready() -> void:
	process_priority = IrisOrder.ON_ENTITIES
	_load.call_deferred()


## Groups known, and animals drawn in the last frame.
func get_stats() -> Dictionary:
	return {"groups": _groups.size(), "drawn": _drawn}


## The places of the groups, the middle of their animals just now: [{species, ref, latitude, longitude, height, animals}].
func places() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for g in _groups:
		_place(g)
		var at := g.frame * g.middle
		var lla := CesiumGeoreference.ecef_to_lla(g.ecef[0] + at.x, g.ecef[1] + at.y, g.ecef[2] + at.z)
		out.append({"species": g.species, "ref": g.ref, "latitude": lla[0], "longitude": lla[1], "height": lla[2], "animals": g.count})
	return out


func _load() -> void:
	if tileset != null and not tileset.url.strip_edges().is_empty():
		var root: Variant = await TilesetFiles.json(self, tileset.url)
		var twin: Dictionary = {}
		if root is Dictionary:
			twin = ((root.get("asset", {}) as Dictionary).get("extras", {}) as Dictionary).get("digital_twin", {})
		for file in twin.get("animals", []):
			var list: Variant = await TilesetFiles.json(self, tileset.url.get_base_dir().path_join(str(file)))
			if list is Dictionary:
				add_list(list)
	for g in _groups: # now, behind the loading screen, not when the first of them comes near
		for kind: String in [g.species, g.species + "_flying"] + (["nest"] if g.species == "stork" else []):
			if KINDS.has(kind):
				model(kind)
	is_loaded = true
	loaded.emit()


## Adds the animals of a list (the content of an animals.json).
func add_list(list: Dictionary) -> void:
	for h: Dictionary in list.get("herds", []):
		if KINDS.has(h.species) and not (h.paths as Array).is_empty():
			_groups.append(Herd.new(self, h))
	for b: Dictionary in list.get("birds", []):
		if WINGSPAN.has(b.species):
			_groups.append(Flock.new(self, b))


func _process(_delta: float) -> void:
	_frame += 1
	_drawn = 0
	if _groups.is_empty() or georeference == null:
		return
	var camera := get_viewport().get_camera_3d()
	var to_engine := georeference.get_tx_ecef_to_engine().basis
	var origin := PackedFloat64Array([georeference.get_ecef_x(), georeference.get_ecef_y(), georeference.get_ecef_z()])
	for i in _groups.size():
		var g := _groups[i]
		g.node.transform = Transform3D(to_engine * g.frame, to_engine * Vector3(g.ecef[0] - origin[0], g.ecef[1] - origin[1], g.ecef[2] - origin[2]))
		var seen := enabled and camera != null
		var away := 0.0
		if seen:
			away = maxf(g.node.position.distance_to(camera.global_position) - g.radius, 0.0)
			seen = away < (reach if g is Herd else reach * 0.67)
		if seen != g.node.visible:
			g.node.visible = seen
		if not seen:
			continue
		if away < NEAR or not g.placed or (_frame + i) % EVERY == 0:
			g.eye = g.node.transform.affine_inverse() * camera.global_position
			g.zoom = tan(deg_to_rad(camera.fov * 0.5)) / tan(deg_to_rad(30.0)) if camera.projection == Camera3D.PROJECTION_PERSPECTIVE else 1.0
			_place(g)
			g.placed = true
		_drawn += g.drawn


func _place(g: Group) -> void:
	var sun := atmosphere.celestial_lights.sun_azimuth_elevation.y if atmosphere != null and atmosphere.celestial_lights != null else 45.0
	var month := int(Time.get_datetime_dict_from_unix_time(int(clock.unix_time)).month) if clock != null else 6
	g.begin()
	g.place(IrisTime.now(), sun, month)
	g.end()


## The three levels of detail of a model, with the material of its kind.
func model(kind: String) -> Array:
	if _models.has(kind):
		return _models[kind]
	if _about.is_empty():
		_about = JSON.parse_string(FileAccess.get_file_as_string(DIR + "animals.json"))
	var scene: Node = (load(DIR + kind + ".glb") as PackedScene).instantiate()
	var meshes := []
	for level in LEVELS:
		var node := scene.find_child("lod%d*" % level, true, false) as MeshInstance3D
		meshes.append(node.mesh if node != null else meshes.back())
	scene.free()
	var material := _material(kind)
	for mesh: Mesh in meshes:
		mesh.surface_set_material(0, material)
	_models[kind] = meshes
	return meshes


func _material(kind: String) -> ShaderMaterial:
	var look: Dictionary = KINDS[kind]
	var about: Dictionary = _about[kind]
	var pivots: Dictionary = about.pivots
	var m := ShaderMaterial.new()
	m.shader = SHADER
	var at := PackedVector3Array()
	var knee := PackedVector3Array()
	for part in PARTS:
		at.append(_vector(pivots.get(part, {}).get("at", [0, 0, 0])))
	for i in 5:
		knee.append(_vector(pivots.get(PARTS[i], {}).get("knee", [0, 0, 0])))
	m.set_shader_parameter(&"pivot", at)
	m.set_shader_parameter(&"knee", knee)
	m.set_shader_parameter(&"skull", _vector(pivots.get("head", {}).get("to", [0, 0, -1])))
	m.set_shader_parameter(&"graze", _vector(about.get("graze", [0.0, 0.0, 1.0])))
	m.set_shader_parameter(&"stride", look.get("stride", 0.0))
	m.set_shader_parameter(&"beat", look.get("beat", 0.0))
	var coats := PackedVector3Array()
	for c: String in look.coats:
		var colour := Color(c).srgb_to_linear()
		coats.append(Vector3(colour.r, colour.g, colour.b))
	m.set_shader_parameter(&"coats", coats)
	m.set_shader_parameter(&"patches", look.get("patches", 0.0))
	m.set_shader_parameter(&"hair", look.hair)
	m.set_shader_parameter(&"grain", look.grain)
	# Fur and feathers keep the warmth in, like clothes do; the twins of the infrared camera move alike (IRScene)
	if kind != "nest":
		m.set_meta(&"surface_material", look.get("material", "clothing"))
	m.set_meta(&"ir_move", MOVE)
	return m


static func _vector(v: Array) -> Vector3:
	return Vector3(float(v[0]), float(v[1]), float(v[2]))


## A number 0..1 that belongs to these two.
static func chance(a: int, b: int) -> float:
	return float(hash(Vector2i(a, b)) & 0xffffff) / 16777216.0


# --- Groups of animals ------------------------------------------------------------------------------------------------

## Animals that are drawn together. Their places are in metres in the group's own axes: x east, y up, z south.
class Group:
	extends RefCounted
	var wildlife: Wildlife
	var node := Node3D.new()
	var species := ""
	var ref := ""
	var lla := PackedFloat64Array()
	var ecef := PackedFloat64Array()
	var frame := Basis.IDENTITY # the group's axes in ECEF
	var radius := 0.0
	var count := 0
	var eye := Vector3.ZERO
	var zoom := 1.0
	var placed := false
	var drawn := 0
	var middle := Vector3.ZERO # of the animals drawn
	var _drawers := {} # kind -> [MultiMeshInstance3D per level]
	var _buffers := {} # kind -> [PackedFloat32Array per level]

	func _init(owner: Wildlife, species_name: String, ref_name: String, lat: float, lon: float, height: float) -> void:
		wildlife = owner
		species = species_name
		ref = ref_name
		lla = PackedFloat64Array([lat, lon, height])
		ecef = CesiumGeoreference.lla_to_ecef(lat, lon, height)
		var a := deg_to_rad(lat)
		var o := deg_to_rad(lon)
		var up := Vector3(cos(a) * cos(o), cos(a) * sin(o), sin(a))
		var east := Vector3(-sin(o), cos(o), 0.0)
		frame = Basis(east, up, east.cross(up))
		node.name = "%s_%s" % [species, ref.validate_node_name()]
		node.visible = false
		owner.add_child(node)

	## A place of the lists ([lon, lat, height]) in the group's axes.
	func local(p: Array) -> Vector3:
		var e := CesiumGeoreference.lla_to_ecef(float(p[1]), float(p[0]), float(p[2]))
		return frame.transposed() * Vector3(e[0] - ecef[0], e[1] - ecef[1], e[2] - ecef[2])

	func place(_time: float, _sun: float, _month: int) -> void:
		pass

	func begin() -> void:
		drawn = 0
		middle = Vector3.ZERO
		for kind: String in _buffers:
			_buffers[kind] = [PackedFloat32Array(), PackedFloat32Array(), PackedFloat32Array()]

	## One animal in this frame; custom: see animal_move.gdshaderinc.
	func add(kind: String, basis: Basis, at: Vector3, custom: Vector4, size: float) -> void:
		if not _buffers.has(kind):
			_prepare(kind)
		var away := at.distance_to(eye) * zoom / size
		var level := 0 if away < LEVEL_DISTANCE[0] else (1 if away < LEVEL_DISTANCE[1] else 2)
		_buffers[kind][level].append_array(PackedFloat32Array([basis.x.x, basis.y.x, basis.z.x, at.x, basis.x.y, basis.y.y, basis.z.y, at.y,
				basis.x.z, basis.y.z, basis.z.z, at.z, custom.x, custom.y, custom.z, custom.w]))
		drawn += 1
		middle += (at - middle) / drawn

	func end() -> void:
		for kind: String in _buffers:
			for level in LEVELS:
				var buffer: PackedFloat32Array = _buffers[kind][level]
				var drawer: MultiMeshInstance3D = _drawers[kind][level]
				var n := buffer.size() / 16
				if n > drawer.multimesh.instance_count or n > 0 and n < drawer.multimesh.instance_count / 4:
					drawer.multimesh.instance_count = n + n / 4 + 1
				if n > 0:
					buffer.resize(drawer.multimesh.instance_count * 16)
					drawer.multimesh.buffer = buffer
				drawer.multimesh.visible_instance_count = n
				drawer.visible = n > 0

	func _prepare(kind: String) -> void:
		var meshes := wildlife.model(kind)
		var drawers := []
		for level in LEVELS:
			var multi := MultiMesh.new()
			multi.transform_format = MultiMesh.TRANSFORM_3D
			multi.use_custom_data = true
			multi.mesh = meshes[level]
			var drawer := MultiMeshInstance3D.new()
			drawer.multimesh = multi
			drawer.visible = false
			drawer.custom_aabb = AABB(Vector3(-radius - 5.0, -60.0, -radius - 5.0), Vector3(radius * 2.0 + 10.0, 180.0, radius * 2.0 + 10.0))
			if level == LEVELS - 1:
				drawer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			node.add_child(drawer)
			drawers.append(drawer)
		_drawers[kind] = drawers
		_buffers[kind] = [PackedFloat32Array(), PackedFloat32Array(), PackedFloat32Array()]

	## Height of the drawn ground over the place (m), when it is known and near what the list says.
	func ground(probe: GroundHeight, at: Vector3, most: float) -> float:
		var p := node.transform * at
		var up := node.transform.basis.y
		probe.ask(p, up)
		return clampf(probe.offset(p, up), -most, most)

	static func heading(way: Vector3) -> Basis: # models look along -Z
		var flat := Vector3(way.x, 0.0, way.z)
		return Basis.looking_at(flat if flat.length_squared() > 1e-8 else Vector3.FORWARD, Vector3.UP)


## A herd: every animal goes from place to place of its line and back, and grazes at each of them.
class Herd:
	extends Group
	var _paths: Array[PackedVector3Array] = []
	var _times: Array[PackedFloat32Array] = [] # when it arrives at each place and when it leaves it, there and back
	var _probes: Array[GroundHeight] = []
	var _bends: Array[PackedFloat32Array] = [] # and how far beside the straight line it goes to the next one (m)
	var _round := 0.0 # there and back (s)
	var _early := PackedFloat32Array() # how long before the last one each animal is back
	var _feet := PackedFloat32Array()
	var _slopes := PackedVector3Array() # normals of the ground under them
	var _look := {}
	var _tall := 1.0

	func _init(owner: Wildlife, h: Dictionary) -> void:
		var middle: Array = h.paths[0][0]
		super(owner, str(h.species), str(h.ref), float(middle[1]), float(middle[0]), float(middle[2]))
		_look = KINDS[species]
		_tall = {"cow": 1.9, "sheep": 1.0, "goat": 1.0, "pig": 0.95}.get(species, 1.0)
		count = h.paths.size()
		for i in count:
			var path := PackedVector3Array()
			for p: Array in h.paths[i]:
				path.append(local(p))
				radius = maxf(radius, path[-1].length())
			for k in range(path.size() - 2, 0, -1): # and back
				path.append(path[k])
			_paths.append(path)
			_probes.append(GroundHeight.new())
			_probes[i].step = 1.2
			_probes[i].above = 2.0
		_feet.resize(count)
		_slopes.resize(count)
		_slopes.fill(Vector3.UP)
		_plan()

	## The herd leaves a place together, those in front first, so nobody runs into another; the next pause begins when all are there.
	func _plan() -> void:
		var walk := float(_look.walk)
		var stops := _paths[0].size()
		for i in count:
			_times.append(PackedFloat32Array())
			_bends.append(PackedFloat32Array())
		var t := 0.0
		for k in stops:
			t += float(_look.pause) * (0.6 + 0.8 * Wildlife.chance(k, 7))
			var way := Vector3.ZERO
			for path in _paths:
				way += path[(k + 1) % stops] - path[k]
			way = way.normalized()
			var front := range(count)
			front.sort_custom(func(a: int, b: int) -> bool: return _paths[a][k].dot(way) > _paths[b][k].dot(way))
			var first := _paths[front[0]][k].dot(way)
			var gone: Array[int] = []
			var own_bend := (Wildlife.chance(k, hash(ref)) - 0.5) * 3.0
			var all_there := t
			for i: int in front:
				var leaves := t + (first - _paths[i][k].dot(way)) / walk * 0.5 + Wildlife.chance(i, k)
				var takes := _paths[i][k].distance_to(_paths[i][(k + 1) % stops]) / walk
				var bend := 0.0
				for attempt in 24: # it waits, or goes round, while another one is in its way
					bend = (own_bend if attempt < 4 else [1.3, -1.3, 2.6, -2.6, 4.0][attempt % 5] * _tall)
					if not _meets(i, leaves, leaves + takes, bend, k, front, gone):
						break
					leaves += 1.0 if attempt < 4 or attempt % 5 == 4 else 0.0
				gone.append(i)
				_bends[i].append(bend)
				_times[i].append(leaves)
				_times[i].append(leaves + takes)
				all_there = maxf(all_there, leaves + takes)
			t = all_there
		_round = t
		for i in count: # count from when it arrived at its first place
			_early.append(_round - _times[i][-1])
			var times := PackedFloat32Array([0.0])
			for at in _times[i]:
				times.append(at + _early[i])
			_times[i] = times

	## Does an animal that goes from place k at these times, along this bend, come too near to another one: those that have gone already
	## (gone) on their way or where they go, the others still where they graze?
	func _meets(i: int, leaves: float, there: float, bend: float, k: int, all: Array, gone: Array[int]) -> bool:
		var next := (k + 1) % _paths[i].size()
		var from := _paths[i][k]
		var to := _paths[i][next]
		for j: int in all:
			if j == i:
				continue
			var went := gone.has(j)
			var before := from - _paths[j][k]
			for n in range(1, 13):
				var share := n / 12.0
				var other := _paths[j][k]
				if went:
					var starts := _times[j][-2]
					other = on_way(other, _paths[j][next], clampf((lerpf(leaves, there, share) - starts) / (_times[j][-1] - starts), 0.0, 1.0), _bends[j][-1])
				var apart := on_way(from, to, share, bend) - other
				if Geometry3D.get_closest_point_to_segment(Vector3.ZERO, before, apart).length() < _tall:
					return true
				before = apart
		return false

	## Where an animal is when it has done this share of its way; it goes a little to one side of the straight line (bend, m).
	static func on_way(from: Vector3, to: Vector3, share: float, bend: float) -> Vector3:
		var way := to - from
		return from + way * share + Vector3(way.z, 0.0, -way.x).normalized() * sin(share * PI) * bend

	## All four feet on a slope: along it the animal leans with the ground, across it half as much (its legs bend). At most 35 degrees.
	static func _on_slope(facing: Basis, normal: Vector3) -> Basis:
		var up := maxf(normal.y, 0.3)
		var along := clampf(atan2(normal.dot(facing.z), up), -0.6, 0.6)
		var across := clampf(atan2(normal.dot(facing.x), up), -0.6, 0.6)
		return facing * Basis(Vector3.RIGHT, along) * Basis(Vector3.BACK, -across * 0.5)

	func place(time: float, _sun: float, _month: int) -> void:
		var walk := float(_look.walk)
		var pace := TAU / float(_look.step)
		for i in count:
			var own := Wildlife.chance(i, hash(ref))
			if own >= wildlife.amount and wildlife.amount < 1.0:
				continue
			var path := _paths[i]
			var times := _times[i]
			var t := fmod(time + 40.0 + _early[i], _round)
			var k := 0
			while k < path.size() - 1 and times[k * 2 + 2] <= t:
				k += 1
			var from := path[k]
			var to := path[(k + 1) % path.size()]
			var out := to - from
			var length := out.length()
			var coming := from - path[posmod(k - 1, path.size())]
			var leave := times[k * 2 + 1]
			var at := from
			var ahead := out if length > 0.5 else Vector3(sin(own * TAU), 0.0, cos(own * TAU))
			var facing := heading(ahead)
			var steps := 0.0
			var walks := 0.0
			var down := 0.0
			if t >= leave: # on its way
				var gone := (t - leave) * walk
				at = on_way(from, to, clampf(gone / maxf(length, 0.01), 0.0, 1.0), _bends[i][k])
				steps = gone * pace
				walks = clampf(minf(gone, length - gone) / 0.4, 0.0, 1.0) if length > 0.5 else 0.0
			else:
				# It arrives looking the way it came and turns to the next place, a little at a time, grazing in between
				var here := t - times[k * 2]
				var turning := smoothstep(0.35, 0.75, here / maxf(leave - times[k * 2], 1.0))
				if coming.length() > 0.5 and turning < 1.0:
					var a := heading(coming).get_euler().y
					facing = Basis(Vector3.UP, a + wrapf(facing.get_euler().y - a, -PI, PI) * turning)
				if turning > 0.0 and turning < 1.0:
					steps = here * 1.6
					walks = 0.22
				down = smoothstep(1.0, 3.5, here) * smoothstep(0.5, 2.5, leave - t)
				var look := fmod(here + own * 50.0, 38.0 + own * 30.0) # it looks up now and then
				down *= 1.0 - smoothstep(0.0, 1.2, look) * smoothstep(8.0, 6.5, look) if own < 0.8 else 0.0
				down *= 0.94 + 0.06 * sin(time * 2.6 + own * 40.0) # it tears the grass
			if at.distance_squared_to(eye) < FEET * FEET:
				var foot := ground(_probes[i], at + Vector3.UP * _feet[i], 1.5)
				if _probes[i].found:
					_feet[i] = clampf(_feet[i] + foot * 0.25, -1.5, 1.5) if placed else _feet[i] + foot
					var slope := node.transform.basis.inverse() * _probes[i].normal
					_slopes[i] = _slopes[i].lerp(slope, 0.2 if placed else 1.0)
			facing = _on_slope(facing, _slopes[i])
			at.y += _feet[i]
			var flick := pow(maxf(sin(time * 0.31 + own * 60.0), 0.0), 4.0) * sin(time * 6.5 + own * 20.0) # flies
			var tail := roundf((flick * 0.5 + 0.5) * 62.0)
			var size := 0.88 + 0.2 * Wildlife.chance(i, 3)
			var young := species != "pig" and Wildlife.chance(i, 5) < 0.1
			if young:
				size *= 0.62
			add(species, facing.scaled(Vector3.ONE * size), at, Vector4(fmod(steps / size, TAU), walks, minf(down, 0.999) * 0.999 + 2.0 * tail, own), _tall * size)


## The birds of one place.
class Flock:
	extends Group
	const UNKNOWN := -1e6
	var _outline := PackedVector2Array()
	var _probes: Array[GroundHeight] = []
	var _top := Vector3(0.0, UNKNOWN, 0.0) # of a tower
	var _looks := 0
	var _look_at_time := 0.0

	func _init(owner: Wildlife, b: Dictionary) -> void:
		var middle: Array = b.middle
		super(owner, str(b.species), str(b.ref), float(middle[1]), float(middle[0]), float(middle[2]))
		count = int(b.get("count", 1))
		radius = float(b.get("radius", 50.0))
		for p: Array in b.get("outline", []):
			var q := local([p[0], p[1], middle[2]])
			_outline.append(Vector2(q.x, q.z))
		if _outline.size() < 3:
			for i in 12:
				_outline.append(Vector2.from_angle(TAU * i / 12.0) * radius)
		for i in count:
			var probe := GroundHeight.new()
			probe.step = 0.8
			probe.above = 3.0
			probe.below = 5.0
			_probes.append(probe)

	func place(time: float, sun: float, month: int) -> void:
		# Birds go to sleep one after the other when it gets dark
		var awake := count * wildlife.amount * smoothstep(-5.0, 3.0, sun)
		match species:
			"pigeon": _pigeons(time, int(ceilf(awake)))
			"gull": _gulls(time, int(ceilf(awake)))
			"stork": _storks(time, sun, month)
			"swift": # here from April to August, over the roofs when the sun is low
				if month >= 4 and month <= 8:
					_swifts(time, int(ceilf(count * wildlife.amount * smoothstep(-7.0, -2.0, sun) * lerpf(1.0, 0.25, smoothstep(12.0, 30.0, sun)))))

	## A place inside the outline that belongs to these numbers.
	func spot(i: int, k: int) -> Vector2:
		var low := _outline[0]
		var high := _outline[0]
		for p in _outline:
			low = low.min(p)
			high = high.max(p)
		for attempt in 12:
			var p := low + (high - low) * Vector2(Wildlife.chance(i * 31 + attempt, k), Wildlife.chance(i * 31 + attempt, k + 9999))
			if Geometry2D.is_point_in_polygon(p, _outline):
				return p
		return (low + high) * 0.5

	func wings(kind: String, at: Vector3, way: Vector3, bank: float, beats: float, flap: float, own: float) -> void:
		var facing := heading(way) * Basis(Vector3.RIGHT, asin(clampf(way.normalized().y, -0.7, 0.7))) * Basis(Vector3.BACK, bank)
		add(kind + "_flying", facing, at, Vector4(fmod(beats, TAU), flap, 0.0, own), WINGSPAN[kind])

	func _pigeons(time: float, awake: int) -> void:
		var pace: float = TAU / float(KINDS.pigeon.step)
		for i in awake:
			var own := Wildlife.chance(i, hash(ref))
			if i % 4 == 3: # a few turn over the roofs, close together
				var r := 24.0 + 7.0 * sin(time * 0.11)
				var a := time * 11.0 / 27.0 + own * 0.9
				var high := 24.0 + 5.0 * sin(time * 0.17 + own) + own * 4.0
				var c := Vector3(cos(a), 0.0, sin(a))
				wings("pigeon", c * (r + 5.0 * Wildlife.chance(i, 8)) + Vector3.UP * high, Vector3(-sin(a), 0.05 * cos(time * 0.17 + own), cos(a)), -0.5, time * 38.0 + own * 9.0,
						0.95 if fmod(time * 0.4 + own, 1.0) < 0.75 else 0.12, own)
				continue
			# The others walk about, peck and walk on
			var home := spot(i / 5, 1) + Vector2(Wildlife.chance(i, 21) - 0.5, Wildlife.chance(i, 22) - 0.5) * 6.0 # five to a crumb
			var period := 7.0 + own * 6.0
			var k := int(floorf(time / period))
			var t := time - k * period
			var from := home + (Vector2(Wildlife.chance(i, k), Wildlife.chance(i, k + 5000)) - Vector2(0.5, 0.5)) * 2.6
			var to := home + (Vector2(Wildlife.chance(i, k + 1), Wildlife.chance(i, k + 5001)) - Vector2(0.5, 0.5)) * 2.6
			if not Geometry2D.is_point_in_polygon(from, _outline) or not Geometry2D.is_point_in_polygon(to, _outline):
				from = home
				to = home + Vector2.from_angle(own * TAU) * 0.02
			var length := from.distance_to(to)
			var takes := length / 0.35
			var on := clampf(t / maxf(takes, 0.01), 0.0, 1.0)
			var flat := from.lerp(to, on)
			var walks := 1.0 if on < 1.0 and length > 0.05 else 0.0
			var peck := 0.0 if walks > 0.0 else pow(maxf(sin(t * (3.0 + own * 2.0)), 0.0), 3.0) * float(own < 0.75)
			_stand("pigeon", i, Vector3(flat.x, 0.0, flat.y), heading(Vector3(to.x - from.x, 0.0, to.y - from.y)), Vector4(fmod(on * length * pace, TAU), walks, peck * 0.99 + 64.0, own), 0.55)

	## A bird on its feet, where there is ground to stand on.
	func _stand(kind: String, i: int, at: Vector3, facing: Basis, custom: Vector4, size: float) -> bool:
		if at.distance_squared_to(eye) > 250.0 * 250.0: # too small to see
			return false
		at.y = _probes[i].get_meta(&"height", 0.0)
		var foot := ground(_probes[i], at, 6.0)
		if not _probes[i].found:
			return false
		at.y += foot
		_probes[i].set_meta(&"height", at.y)
		add(kind, facing, at, custom, size)
		return true

	func _gulls(time: float, awake: int) -> void:
		for i in awake:
			var own := Wildlife.chance(i, hash(ref))
			if i % 4 == 0: # on the quay, looking into the wind
				var p := spot(i, 1)
				if _stand("gull", i, Vector3(p.x, 0.0, p.y), Basis(Vector3.UP, 0.6 + own + 0.3 * sin(time * 0.05 + own * 9.0)), Vector4(0.0, 0.0, 64.0, own), 0.8):
					continue
			var c := spot(i, 2)
			var r := 14.0 + 26.0 * own
			var speed := 8.5 + 2.0 * own
			var side := 1.0 if i % 2 == 0 else -1.0
			var a := side * time * speed / r + own * TAU * 5.0
			c += Vector2(sin(time * 0.031 + own * 20.0), cos(time * 0.027 + own * 30.0)) * 18.0 # the circle drifts
			var high := 9.0 + 26.0 * Wildlife.chance(i, 4) + 4.0 * sin(time * 0.13 + own * 11.0)
			var way := Vector3(-sin(a), 0.06 * cos(time * 0.13 + own * 11.0), cos(a)) * side
			var row := smoothstep(0.35, 0.7, sin(time * 0.45 + own * 25.0)) # rows a few beats, then glides
			wings("gull", Vector3(c.x + cos(a) * r, high, c.y + sin(a) * r), way, -side * atan(speed * speed / (r * 9.81)), time * 17.0 + own * 9.0, 0.06 + 0.55 * row, own)

	func _swifts(time: float, awake: int) -> void:
		for i in awake:
			var own := Wildlife.chance(i, hash(ref))
			var party := i / 6 # they race in parties
			var t := time - (i % 6) * 0.22
			var p := _swift_at(t, party) + Vector3(sin(time * 0.9 + own * 30.0) * 2.2, cos(time * 1.1 + own * 17.0) * 1.4, sin(time * 0.7 + own * 50.0) * 2.2)
			var before := _swift_at(t - 0.05, party)
			var next := _swift_at(t + 0.05, party)
			var here := _swift_at(t, party)
			var way := (next - before) / 0.1
			var pull := (next + before - here * 2.0) / 0.0025
			var right := way.cross(Vector3.UP).normalized()
			var glide := fmod(time * 0.55 + own * 3.0, 1.0) > 0.6
			wings("swift", p, way, clampf(-atan(pull.dot(right) / 9.81), -1.2, 1.2), time * 48.0 + own * 9.0, 0.1 if glide else 0.75, own)

	func _swift_at(t: float, party: int) -> Vector3:
		var a := Wildlife.chance(party, hash(ref)) * TAU
		return Vector3(sin(t * 0.17 + a) * 75.0 + sin(t * 0.41 + a * 3.0) * 28.0, 24.0 + 7.0 * sin(t * 0.29 + a * 5.0), sin(t * 0.13 + a * 2.0) * 75.0 + cos(t * 0.37 + a) * 28.0)

	func _storks(time: float, sun: float, month: int) -> void:
		if at_top(time):
			var own := Wildlife.chance(1, hash(ref))
			add("nest", Basis(Vector3.UP, own * TAU), _top - Vector3.UP * 0.12, Vector4(0.0, 0.0, 64.0, own), 1.5)
			if wildlife.amount > 0.0 and month <= 8: # they leave for Africa in August, and are back by Christmas
				var preens := smoothstep(0.75, 0.9, sin(time * 0.07 + own * 9.0)) * 0.35
				add("stork", Basis(Vector3.UP, own * 9.0 + 0.5 * sin(time * 0.021)), _top + Vector3(0.12, 0.2, 0.05), Vector4(0.0, 0.0, preens + 64.0, own), 1.3)
		if count > 1 and month <= 8 and sun > 4.0 and wildlife.amount > 0.0: # the other one sails round on the warm air
			var own := Wildlife.chance(2, hash(ref))
			var r := 45.0
			var a := time * 10.0 / r + own * TAU
			var c := Vector2(sin(time * 0.011 + own * 9.0), cos(time * 0.013 + own * 5.0)) * 90.0
			var high := 60.0 + 18.0 * sin(time * 0.02 + own * 7.0)
			var row := smoothstep(0.8, 0.95, sin(time * 0.21 + own * 25.0))
			wings("stork", Vector3(c.x + cos(a) * r, high, c.y + sin(a) * r), Vector3(-sin(a), 0.0, cos(a)), -atan(100.0 / (r * 9.81)), time * 12.0, 0.03 + 0.4 * row, own)

	## The highest place of the tower is known. It is looked for from above, twice, because the finer tiles arrive one after the other.
	func at_top(time: float) -> bool:
		if _looks < 4 and wildlife.hat_hot_service != null and eye.length() < 900.0 and absf(time - _look_at_time) > 3.0:
			_look_at_time = time
			_looks += 1
			var best := Vector3(0.0, UNKNOWN, 0.0)
			for i in 40:
				var p := spot(i, 3)
				best = _higher(best, p)
			for i in 16 if best.y > UNKNOWN else 0: # and close around the highest
				best = _higher(best, Vector2(best.x, best.z) + Vector2.from_angle(i * 2.4) * 0.35 * sqrt(i + 1.0))
			if best.y == UNKNOWN:
				_looks = 0
			else:
				if best.y > _top.y + 0.1:
					_looks = mini(_looks, 2)
				_top = best
		return _top.y > UNKNOWN

	func _higher(best: Vector3, p: Vector2) -> Vector3:
		var from := frame * Vector3(p.x, 150.0, p.y)
		var down := -frame.y
		var hit := wildlife.hat_hot_service.cast_ray(PackedFloat64Array([ecef[0] + from.x, ecef[1] + from.y, ecef[2] + from.z]), PackedFloat64Array([down.x, down.y, down.z]), 0.0, 220.0)
		var y := 150.0 - float(hit.range) if not hit.is_empty() else UNKNOWN
		return Vector3(p.x, y, p.y) if y > best.y else best
