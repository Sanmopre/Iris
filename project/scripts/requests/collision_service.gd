class_name CollisionService
extends RefCounted
## Collision detection as CIGI defines it, for ig_interface.CollisionDetectionRequest (collision_requests.stl). Sen is not
## involved here: CollisionRequests reads the hosts' objects into a Request each and publishes what step() finds.
##
##   segments  lines fixed to an owner, against surfaces: the terrain and what stands on it (LineOfSightService.first_surface:
##             the query layer, or the tiles shown) and the triangles of the other entities' models. The hit nearest to the
##             segment's start counts. A model that bends (people) counts as the box around it.
##   volumes   spheres and boxes fixed to an owner, against the volumes of other owners only
##
## The owner is an entity, whose own model and volumes are left out, or a place on the Earth. A request that is not enabled
## tests nothing itself, but its volumes are there for the others.
##
## step() is called once per frame, with the entities placed. What moved since the last one is also tested on the way, in
## steps no longer than what it could jump over (MAX_STEPS at most); a jump of more than MAX_SWEEP metres is a new place, not
## a movement. Positions are kept in ECEF: the scene's origin moves.

const Phase := SenCollisionRequests.CollisionPhase
const MAX_STEPS := 64
const MAX_SWEEP := 500.0
## Movement below this (m) is not looked at on the way.
const MIN_SWEEP := 0.02
## Room for rounding when looking for what is near.
const SLACK := 1.0


## Where an owner or an entity is: `basis` right, up, back in ECEF axes.
class Pose:
	var ecef: PackedFloat64Array
	var basis: Basis

	func _init(at: PackedFloat64Array, axes: Basis) -> void:
		ecef = at
		basis = axes

	## A point given in the owner's frame (right, up, back), ECEF.
	func point(p: Vector3) -> PackedFloat64Array:
		var d := basis * p
		return PackedFloat64Array([ecef[0] + d.x, ecef[1] + d.y, ecef[2] + d.z])

	## This pose in the frame of another.
	func seen_from(other: Pose) -> Transform3D:
		var inverse := other.basis.transposed()
		return Transform3D(inverse * basis, inverse * CollisionService.between(other.ecef, ecef))


## What may be near something else: spheres sorted by one coordinate.
class Neighbours:
	var _items := []
	var _at := PackedVector3Array()
	var _reach := PackedFloat32Array()
	var _order := PackedVector2Array() # coordinate, number of the item
	var _largest := 0.0

	func add(item: Variant, at: Vector3, reach: float) -> void:
		_order.append(Vector2(at.x, _items.size()))
		_items.append(item)
		_at.append(at)
		_reach.append(reach)
		_largest = maxf(_largest, reach)

	func sort() -> void:
		_order.sort()

	func near(at: Vector3, reach: float) -> Array:
		var out := []
		var i := _order.bsearch(Vector2(at.x - reach - _largest, 0.0))
		var last := at.x + reach + _largest
		while i < _order.size() and _order[i].x <= last:
			var n := int(_order[i].y)
			if _at[n].distance_to(at) <= reach + _reach[n]:
				out.append(_items[n])
			i += 1
		return out


class Segment:
	var start: Vector3
	var end: Vector3
	var mask: Dictionary
	var materials: Array


## What a host asks for, and what is touched now.
class Request:
	var name := ""
	var owner := {} ## ig_interface.RequestPosition
	var enabled := false
	var segments: Dictionary[int, Segment] = {}
	var volumes: Dictionary[int, CollisionShapes.Shape] = {}
	## The owner is there.
	var found := false
	## Why not.
	var error := ""
	## Collisions now: key -> ig_interface.SegmentCollision / VolumeCollision as a dictionary.
	var segment_collisions := {}
	var volume_collisions := {}
	## Those that ended in the last step.
	var ended_segments: Array[Dictionary] = []
	var ended_volumes: Array[Dictionary] = []

	var entity: SenEntity
	var pose: Pose
	var before: Pose
	var at := Vector3.ZERO # from the scene's origin (ECEF axes), to find what is near
	var moved := 0.0 # since the last step
	var reach := 0.0 # of the volumes, from the owner's point
	var segment_reach := 0.0


	## Reads the properties of a CollisionDetectionRequest (plain dictionaries).
	func read(new_owner: Dictionary, on: bool, segment_list: Array, volume_list: Array) -> void:
		if new_owner != owner:
			pose = null
		owner = new_owner
		enabled = on
		segments.clear()
		for s: Dictionary in segment_list:
			segments.erase(int(s.id))
			if not bool(s.enabled):
				continue
			var segment := Segment.new()
			segment.start = CollisionService.local(s.start)
			segment.end = CollisionService.local(s.end)
			segment.mask = s.materialMask
			segment.materials = s.materials.map(func(m): return int(m))
			segments[int(s.id)] = segment
		segment_reach = 0.0
		for id in segments:
			segment_reach = maxf(segment_reach, maxf(segments[id].start.length(), segments[id].end.length()))
		volumes.clear()
		reach = 0.0
		for v: Dictionary in volume_list:
			volumes.erase(int(v.id))
			if not bool(v.enabled):
				continue
			var shape := CollisionShapes.Shape.new()
			var size: Dictionary = v.shape.value
			if size.has("radius"):
				shape.radius = float(size.radius)
			else:
				shape.half = Vector3(size.width, size.height, size.depth) * 0.5
			if shape.thinnest() <= 0.0:
				continue # CIGI: sizes are above 0
			shape.local = Transform3D(CollisionService.turned(v.orientation), CollisionService.local(v.centre))
			volumes[int(v.id)] = shape
		for id in volumes:
			reach = maxf(reach, volumes[id].local.origin.length() + volumes[id].reach())


var service: HatHotService
var requests: Array[Request] = []

var _entities := {} # SenEntity -> [Pose now, Pose one step before or null]
var _origin := PackedFloat64Array([0.0, 0.0, 0.0])


func _init(hat_hot_service: HatHotService) -> void:
	service = hat_hot_service


## Finds what every request touches now.
func step() -> void:
	_origin = PackedFloat64Array([service.georeference.get_ecef_x(), service.georeference.get_ecef_y(), service.georeference.get_ecef_z()])
	var with_models := false
	var volume_owners := Neighbours.new()
	for r in requests:
		_place(r)
		with_models = with_models or (r.enabled and r.found and r.segments.values().any(func(s): return bool(s.mask.get("dynamicObject", false))))
		if r.found and not r.volumes.is_empty():
			volume_owners.add(r, r.at, r.reach + r.moved)
	volume_owners.sort()
	var models := _place_entities(with_models)
	for r in requests:
		var segments := {}
		var volumes := {}
		if r.enabled and r.found:
			if not r.segments.is_empty():
				var near := models.near(r.at, r.segment_reach + r.moved + SLACK)
				for id in r.segments:
					_test_segment(r, id, near, segments)
			if not r.volumes.is_empty():
				for other: Request in volume_owners.near(r.at, r.reach + r.moved + SLACK):
					if other != r and (r.entity == null or other.entity != r.entity):
						_test_volumes(r, other, volumes)
		r.ended_segments = _follow(r.segment_collisions, segments)
		r.ended_volumes = _follow(r.volume_collisions, volumes)
		r.segment_collisions = segments
		r.volume_collisions = volumes


## Sets the phase of the collisions of this step; returns those of the last one that are over.
static func _follow(before: Dictionary, now: Dictionary) -> Array[Dictionary]:
	var ended: Array[Dictionary] = []
	for key in now:
		now[key].phase = Phase.ongoing if before.has(key) else Phase.began
	for key in before:
		if not now.has(key):
			var last: Dictionary = before[key].duplicate()
			last.phase = Phase.ended
			ended.append(last)
	return ended


# -------------------------------------------------------------------------------------------------
# Where everything is

func _place(r: Request) -> void:
	r.before = r.pose
	r.pose = null
	r.entity = null
	var at := service.line_of_sight.resolve(r.owner)
	r.error = str(at.get("error", ""))
	r.found = r.error.is_empty()
	if not r.found:
		return
	if at.entity == null:
		var axes := LineOfSightService._enu(at.ecef) # east, north, up
		var o: Dictionary = r.owner.value.get("orientation", {})
		r.pose = Pose.new(at.ecef, Basis(axes[0], axes[2], -axes[1]) * turned(o))
		_find_place(r)
		return
	r.entity = at.entity
	if not r.entity.is_visible_in_tree():
		r.found = false
		r.error = "entity '%s' is not shown" % at.name
		return
	r.pose = Pose.new(at.ecef, _axes(r.entity))
	_find_place(r)


func _find_place(r: Request) -> void:
	r.at = between(_origin, r.pose.ecef)
	r.moved = _moved(r.before, r.pose)


## The models that segments may hit.
func _place_entities(wanted: bool) -> Neighbours:
	var last := _entities
	var out := Neighbours.new()
	_entities = {}
	if not wanted or service.entity_manager == null:
		return out
	for entity in service.entity_manager.get_entities():
		if not entity.has_spatial or not entity.is_visible_in_tree():
			continue
		var box := service.line_of_sight._box(entity)
		if box.size == Vector3.ZERO:
			continue
		var pose := Pose.new(entity.ecef.duplicate(), _axes(entity))
		var before: Pose = last[entity][0] if last.has(entity) else null
		_entities[entity] = [pose, before]
		out.add(entity, between(_origin, pose.ecef), box.get_center().length() + box.size.length() * 0.625 + _moved(before, pose))
	out.sort()
	return out


## Metres moved between two steps; 0 when it was not there or is in a new place.
static func _moved(before: Pose, now: Pose) -> float:
	var metres := between(before.ecef, now.ecef).length() if before != null else 0.0
	return metres if metres <= MAX_SWEEP else 0.0


static func _axes(entity: SenEntity) -> Basis:
	var axes := entity.body_axes_ecef() # forward, right, down
	return Basis(axes[1], -axes[2], -axes[0]).orthonormalized()


## A CartesianPosition (x forward, y right, z up) in the frame used here (right, up, back: Godot's of an entity).
static func local(p: Dictionary) -> Vector3:
	return Vector3(float(p.y), float(p.z), -float(p.x))


## An Orientation (degrees; yaw right, then pitch up, then roll right) in that frame.
static func turned(o: Dictionary) -> Basis:
	return Basis(Vector3.DOWN, deg_to_rad(float(o.get("yaw", 0.0)))) * Basis(Vector3.RIGHT, deg_to_rad(float(o.get("pitch", 0.0)))) \
			* Basis(Vector3.FORWARD, deg_to_rad(float(o.get("roll", 0.0))))


static func between(a: PackedFloat64Array, b: PackedFloat64Array) -> Vector3:
	return Vector3(b[0] - a[0], b[1] - a[1], b[2] - a[2])


## The poses of something in another's frame to test, the present one first, then those on the way to it: steps no longer than
## `thickness`.
static func _way(now: Transform3D, a_before: Pose, b_before: Pose, reach: float, thickness: float) -> Array[Transform3D]:
	var out: Array[Transform3D] = [now]
	if a_before == null or b_before == null:
		return out
	var before := a_before.seen_from(b_before)
	var moved := before.origin.distance_to(now.origin)
	if moved > MAX_SWEEP:
		return out
	moved += before.basis.get_rotation_quaternion().angle_to(now.basis.get_rotation_quaternion()) * reach
	if moved < MIN_SWEEP:
		return out
	var steps := clampi(ceili(moved / maxf(thickness, 0.01)), 1, MAX_STEPS)
	for i in range(1, steps):
		out.append(before.interpolate_with(now, float(i) / steps))
	return out


# -------------------------------------------------------------------------------------------------
# Segments

func _test_segment(r: Request, id: int, near: Array, out: Dictionary) -> void:
	var s: Segment = r.segments[id]
	var a := r.pose.point(s.start)
	var d := between(a, r.pose.point(s.end))
	var length := d.length()
	var best := {} # distance, ecef, normal (ECEF axes), entity, material
	if length > 1e-4:
		var hit := service.line_of_sight.first_surface(a, PackedFloat64Array([d.x, d.y, d.z]), 0.0, length, s.mask, s.materials, 0.0)
		if not hit.is_empty():
			best = _of_terrain(hit, hit.range, d)
	if best.is_empty():
		best = _terrain_on_the_way(r, s, length)
	if bool(s.mask.get("dynamicObject", false)):
		for entity: SenEntity in near:
			if entity != r.entity:
				_test_entity(r, s, entity, length, best)
	if best.is_empty():
		return
	var lla := CesiumGeoreference.ecef_to_lla(best.ecef[0], best.ecef[1], best.ecef[2])
	var normal := service._normal_az_el(service.georeference.get_tx_ecef_to_engine().basis * (best.normal as Vector3), lla[0], lla[1], false)
	var entity_name: Variant = service.line_of_sight._entity_name(best.entity) if best.entity != null else null
	out[[id, entity_name]] = {"segmentId": id, "phase": Phase.began, "contactedEntity": entity_name, "material": int(best.material),
		"distance": clampf(best.distance, 0.0, length), "position": {"lat": lla[0], "lon": lla[1], "alt": lla[2]},
		"normal": {"azimuth": normal.x, "elevation": normal.y}}


func _of_terrain(hit: Dictionary, distance: float, direction: Vector3) -> Dictionary:
	return {"distance": distance, "ecef": hit.ecef, "normal": _against(service._engine_to_ecef_basis() * (hit.normal as Vector3), direction),
		"entity": null, "material": hit.material}


## A normal on the side that something moving in `direction` comes from.
static func _against(normal: Vector3, direction: Vector3) -> Vector3:
	return -normal if normal.dot(direction) > 0.0 else normal


## The terrain that the segment went through since the last step: on the ways of its ends and its middle.
func _terrain_on_the_way(r: Request, s: Segment, length: float) -> Dictionary:
	if r.before == null:
		return {}
	var first := INF
	var best := {}
	for part: float in [0.0, 1.0, 0.5] if length > 1e-4 else [0.0]:
		var p := s.start.lerp(s.end, part)
		var from := r.before.point(p)
		var way := between(from, r.pose.point(p))
		var moved := way.length()
		if moved < MIN_SWEEP or moved > MAX_SWEEP:
			continue
		var hit := service.line_of_sight.first_surface(from, PackedFloat64Array([way.x, way.y, way.z]), 0.0, moved, s.mask, s.materials, 0.0)
		if not hit.is_empty() and hit.range / moved < first:
			first = hit.range / moved
			best = _of_terrain(hit, part * length, way)
	return best


## The model of an entity: `best` becomes its hit when that is nearer to the segment's start.
func _test_entity(r: Request, s: Segment, entity: SenEntity, length: float, best: Dictionary) -> void:
	var box := service.line_of_sight._box(entity)
	var pose: Pose = _entities[entity][0]
	var before: Pose = _entities[entity][1]
	var seen := r.pose.seen_from(pose)
	# Parts that move (doors, turrets) may leave the box of the model as it came
	var room := box.grow(box.get_longest_axis_size() * 0.125)
	var thin := box.size[box.size.min_axis_index()] * 0.5
	for at: Transform3D in _way(seen, r.before, before, r.segment_reach, thin):
		var a := at * s.start
		var b := at * s.end
		if not room.has_point(a) and not room.has_point(b) and room.intersects_segment(a, b) == null:
			continue
		var hit := _hit_model(entity, a, b, s.materials)
		if hit.is_empty():
			continue
		var distance: float = (hit.position as Vector3).distance_to(a)
		if best.is_empty() or distance < best.distance:
			best.merge({"distance": distance, "ecef": pose.point(hit.position), "normal": pose.basis * _against(hit.normal, b - a),
				"entity": entity, "material": hit.material}, true)
		return


## The first triangle of an entity's model between two points of its frame: {position, normal, material} or {}.
func _hit_model(entity: SenEntity, a: Vector3, b: Vector3, materials: Array) -> Dictionary:
	var best := {}
	var nearest := INF
	var meshes := entity.visual.find_children("*", "MeshInstance3D", true, false)
	if entity.visual is MeshInstance3D:
		meshes.append(entity.visual)
	for node: MeshInstance3D in meshes:
		if node.mesh == null or not node.is_visible_in_tree() or node.has_meta(&"iris_rotor_disc"):
			continue
		var placed := Transform3D.IDENTITY # in the entity's frame
		var up: Node = node
		while up != entity:
			if up is Node3D:
				placed = (up as Node3D).transform * placed
			up = up.get_parent()
		if is_zero_approx(placed.basis.determinant()):
			continue
		var inverse := placed.affine_inverse()
		var from := inverse * a
		var to := inverse * b
		var box := node.get_aabb()
		if not box.has_point(from) and not box.has_point(to) and box.intersects_segment(from, to) == null:
			continue
		var hit := {}
		if node.skin != null:
			var p: Variant = from if box.has_point(from) else box.intersects_segment(from, to)
			hit = {"position": p, "normal": LineOfSightService._box_normal(box, p), "face_index": -1}
		else:
			var triangles := node.mesh.generate_triangle_mesh() # (kept by the mesh)
			if triangles != null:
				hit = triangles.intersect_segment(from, to)
		if hit.is_empty():
			continue
		var position: Vector3 = placed * (hit.position as Vector3)
		var distance := position.distance_to(a)
		if distance >= nearest:
			continue
		var surface := service._surface_of_face(node, int(hit.face_index))
		var drawn := node.get_active_material(surface) if surface >= 0 else null
		var said: Variant = SurfaceMaterials.code_of(SurfaceMaterials.id_of({}, drawn))
		var material: int = said if said != null else SenBasicTypes.Material_.unknown
		if not materials.is_empty() and not material in materials:
			continue
		nearest = distance
		best = {"position": position, "normal": (inverse.basis.transposed() * (hit.normal as Vector3)).normalized(), "material": material}
	return best


# -------------------------------------------------------------------------------------------------
# Volumes

func _test_volumes(r: Request, other: Request, out: Dictionary) -> void:
	var now := r.pose.seen_from(other.pose)
	var other_name: Variant = service.line_of_sight._entity_name(other.entity) if other.entity != null else null
	for id in r.volumes:
		var a: CollisionShapes.Shape = r.volumes[id]
		for other_id in other.volumes:
			var b: CollisionShapes.Shape = other.volumes[other_id]
			var to_b := b.local.affine_inverse()
			for at: Transform3D in _way(now, r.before, other.before, r.reach, maxf(a.thinnest(), b.thinnest())):
				if CollisionShapes.touch(a, b, to_b * at * a.local):
					out[[id, other.name, other_id]] = {"volumeId": id, "phase": Phase.began, "contactedEntity": other_name,
						"contactedRequest": other.name, "contactedVolumeId": other_id}
					break
