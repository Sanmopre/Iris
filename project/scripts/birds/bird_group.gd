class_name BirdGroup
extends RefCounted
## Birds that live together: one flock, or the birds of one place. A group works out where all its birds are from the time alone (place)
## and draws those of one kind in one call per level of detail. Places are in metres in the group's own axes: x east, y up, z south.

## Until these distances (m) a bird with a span of 1 m has its first and its second level of detail.
const LEVEL_DISTANCE: PackedFloat32Array = [15.0, 55.0]
const LEVELS := 3
## A bird is not drawn farther away than its span times this: it would be smaller than a pixel or two.
const FAINT := 1000.0

var birds: Birds
var node := Node3D.new()
var species := ""
var ref := ""
var ecef := PackedFloat64Array()
var frame := Basis.IDENTITY # the group's axes in ECEF
var radius := 0.0
var count := 0
var number := 0 # made of its ref: what is by chance in this group
var eye := Vector3.ZERO
var zoom := 1.0
var placed := false
var placed_at := 0.0
var drawn := 0
var drift := Vector3.ZERO # how the whole flock moves (m/s): between two frames in which a far one is placed
var middle := Vector3.ZERO # of the birds drawn
var _drawers := {} # kind -> [MultiMeshInstance3D per level]
var _buffers := {} # kind -> [PackedFloat32Array per level]


func _init(owner: Birds, species_name: String, ref_name: String, lat: float, lon: float, height: float) -> void:
	birds = owner
	species = species_name
	ref = ref_name
	number = hash(ref_name)
	ecef = CesiumGeoreference.lla_to_ecef(lat, lon, height)
	var a := deg_to_rad(lat)
	var o := deg_to_rad(lon)
	var up := Vector3(cos(a) * cos(o), cos(a) * sin(o), sin(a))
	var east := Vector3(-sin(o), cos(o), 0.0)
	frame = Basis(east, up, east.cross(up))
	node.name = "%s_%s" % [species, ref.validate_node_name()]
	node.visible = false
	owner.add_child(node)


## Where every bird is and what it does at this time; sun: its elevation (degrees). Calls stand() and fly() for each of them.
func place(_time: float, _sun: float, _month: int) -> void:
	pass


## Whether the group is still finding out about its surroundings.
func prepare() -> void:
	pass


## The distance (m) up to which its birds can be seen.
func reach() -> float:
	return minf(birds.reach, Birds.KINDS[species].span * FAINT)


## A number 0..1 that belongs to the k-th thing of the i-th bird.
func chance(i: int, k: int) -> float:
	return Birds.chance(i * 7919 + number, k)


## How many of the birds are awake: they go to rest one after the other when it gets dark.
func awake(sun: float) -> int:
	return int(ceilf(count * minf(birds.amount, 1.0) * smoothstep(-5.0, 2.0, sun)))


## A place of the lists ([lon, lat, height]) in the group's axes.
func local(p: Array) -> Vector3:
	var e := CesiumGeoreference.lla_to_ecef(float(p[1]), float(p[0]), float(p[2]))
	return frame.transposed() * Vector3(e[0] - ecef[0], e[1] - ecef[1], e[2] - ecef[2])


func begin() -> void:
	drawn = 0
	middle = Vector3.ZERO
	for kind: String in _buffers:
		_buffers[kind] = [PackedFloat32Array(), PackedFloat32Array(), PackedFloat32Array()]


## A bird on its feet. step: where in its walk it is (radians), walks: 0..1, peck: 0 head up .. 1 bill on the ground.
func stand(at: Vector3, facing: Basis, step: float, walks: float, peck: float, own: float) -> void:
	_add(species, facing, at, Vector4(fposmod(step, TAU), walks, peck, own))


## A bird in the air. way: its velocity (m/s); bank: radians, positive to the left wing up; beats: where in the beat of its wings it is
## (radians); flap: how far they go, 0: it glides; fold: how far they are drawn in, 0..1; pitch: nose up beyond the way it goes (radians).
func fly(at: Vector3, way: Vector3, bank: float, beats: float, flap: float, fold: float, own: float, pitch := 0.0) -> void:
	var flat := sqrt(way.x * way.x + way.z * way.z)
	var facing := Basis.IDENTITY
	if flat > 1e-3:
		facing = Basis(Vector3(-way.z / flat, 0.0, way.x / flat), Vector3.UP, Vector3(-way.x / flat, 0.0, -way.z / flat))
	facing = facing * Basis(Vector3.RIGHT, clampf(atan2(way.y, maxf(flat, 0.5)), -0.9, 0.9) * 0.8 + pitch) * Basis(Vector3.BACK, bank)
	_add(species + "_flying", facing, at, Vector4(fposmod(beats, TAU), flap, fold, own))


func _add(kind: String, basis: Basis, at: Vector3, custom: Vector4) -> void:
	if not _buffers.has(kind):
		_prepare(kind)
	var span: float = Birds.KINDS[species].span
	var away := at.distance_to(eye) * zoom / span
	if away > FAINT:
		return
	var level := 0 if away < LEVEL_DISTANCE[0] else (1 if away < LEVEL_DISTANCE[1] else 2)
	var size := 0.94 + 0.12 * fposmod(custom.w * 5.3, 1.0)
	var b := basis * size
	_buffers[kind][level].append_array(PackedFloat32Array([b.x.x, b.y.x, b.z.x, at.x, b.x.y, b.y.y, b.z.y, at.y, b.x.z, b.y.z, b.z.z, at.z,
			custom.x, custom.y, custom.z, custom.w]))
	drawn += 1
	middle += (at - middle) / drawn


func end() -> void:
	for kind: String in _buffers:
		for level in LEVELS:
			var buffer: PackedFloat32Array = _buffers[kind][level]
			var drawer: MultiMeshInstance3D = _drawers[kind][level]
			var n := buffer.size() / 16
			var room := drawer.multimesh.instance_count
			if n > room or n > 0 and n < room / 4:
				room = n + n / 4 + 1
				drawer.multimesh.instance_count = room
			if n > 0:
				buffer.resize(room * 16)
				drawer.multimesh.buffer = buffer
			drawer.multimesh.visible_instance_count = n
			drawer.visible = n > 0


func _prepare(kind: String) -> void:
	var meshes := birds.model(kind)
	var drawers := []
	for level in LEVELS:
		var multi := MultiMesh.new()
		multi.transform_format = MultiMesh.TRANSFORM_3D
		multi.use_custom_data = true
		multi.mesh = meshes[level]
		var drawer := MultiMeshInstance3D.new()
		drawer.multimesh = multi
		drawer.visible = false
		drawer.custom_aabb = AABB(Vector3(-radius - 10.0, -150.0, -radius - 10.0), Vector3(radius * 2.0 + 20.0, 700.0, radius * 2.0 + 20.0))
		node.add_child(drawer)
		drawers.append(drawer)
	_drawers[kind] = drawers
	_buffers[kind] = [PackedFloat32Array(), PackedFloat32Array(), PackedFloat32Array()]


func free_nodes() -> void:
	node.queue_free()
