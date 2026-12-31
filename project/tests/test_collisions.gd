extends "res://tests/test_hat_hot.gd"
## Headless checks of collision detection (CollisionShapes, CollisionService, CollisionRequests):
##   godot --headless --path project -s res://tests/test_collisions.gd
## spheres and boxes against each other, segments against synthetic terrain and the triangles of models, material masks, fast
## movement between two frames, volumes of entities and places, enabling, and all of it as a host over Sen.

const ALL := {"object": true, "building": true, "biomeTree": true, "biomeBush": true, "solidGround": true,
	"water": true, "particle": true, "dynamicObject": true, "streamedObject": true, "softGround": true}
const GROUND := 50.0 # height of the flat ground
const BUS := "test.collisions"
const Phase := SenCollisionRequests.CollisionPhase
const Reporting := SenCollisionRequests.CollisionReporting

var collisions: CollisionService
var manager: BaseEntityManager
var _facing := Vector3.ZERO # east


func run() -> void:
	_facing = heading_east_orientation(LAT, LON)
	_shapes()
	var world := Node3D.new()
	root.add_child(world)
	georef = CesiumGeoreference.new()
	world.add_child(georef)
	georef.set_origin_lla(LAT, LON, 0.0)
	service = HatHotService.new()
	service.georeference = georef
	world.add_child(service)
	add_ground(world, LAT, LON, GROUND, 0.0, StandardMaterial3D.new())
	var water := StandardMaterial3D.new()
	water.set_meta(&"hat_hot_water", true)
	add_two_surface_tile(world, LAT, LON + 0.33, StandardMaterial3D.new(), water)
	await physics_frame
	await physics_frame

	manager = BaseEntityManager.new()
	service.entity_manager = manager
	_terrain(world)
	_models(world)
	_volumes(world)
	manager._entities.clear()
	manager.free()
	service.entity_manager = null
	await _sen(world)
	world.free()
	print("== done, failures: ", failures)
	quit(failures)


# -------------------------------------------------------------------------------------------------

func _shapes() -> void:
	print("== spheres and boxes")
	var ball := _shape(1.0)
	var box := _shape(Vector3(1, 2, 3))
	var at := func(x: float, y: float, z: float, turn := Basis.IDENTITY) -> Transform3D: return Transform3D(turn, Vector3(x, y, z))
	check(CollisionShapes.touch(ball, ball, at.call(1.99, 0, 0)) and not CollisionShapes.touch(ball, ball, at.call(2.01, 0, 0)), "two spheres")
	check(CollisionShapes.touch(ball, box, at.call(1.99, 1.9, 0)) and not CollisionShapes.touch(ball, box, at.call(2.01, 1.9, 0)), "a sphere at the side of a box")
	check(not CollisionShapes.touch(ball, box, at.call(1.8, 2.8, 0)), "  past its edge, inside the box around both")
	check(CollisionShapes.touch(box, ball, at.call(-1.99, 0, 0)) and not CollisionShapes.touch(box, ball, at.call(-2.01, 0, 0)), "  and the other way round")
	var turn := Basis(Vector3.UP, PI / 4.0)
	var cube := _shape(Vector3.ONE)
	check(CollisionShapes.touch(cube, cube, at.call(2.4, 0, 0, turn)) and not CollisionShapes.touch(cube, cube, at.call(2.42, 0, 0, turn)), "a cube turned by 45 degrees reaches 1.41 m")
	# Against points of the box: one inside the other box says they touch, all of them far from it that they do not
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var wrong := 0
	var touching := 0
	for i in 400:
		var a := Vector3(rng.randf_range(0.3, 2), rng.randf_range(0.3, 2), rng.randf_range(0.3, 2))
		var b := Vector3(rng.randf_range(0.3, 2), rng.randf_range(0.3, 2), rng.randf_range(0.3, 2))
		var place := Transform3D(Basis.from_euler(Vector3(rng.randf(), rng.randf(), rng.randf()) * TAU),
			Vector3(rng.randf_range(-3, 3), rng.randf_range(-3, 3), rng.randf_range(-3, 3)))
		var nearest := INF
		for n in 729:
			var p := place * ((Vector3(n % 9, (n / 9) % 9, n / 81) / 4.0 - Vector3.ONE) * a)
			nearest = minf(nearest, p.distance_to(p.clamp(-b, b)))
		var touch := CollisionShapes.touch(_shape(a), _shape(b), place)
		touching += int(touch)
		if (nearest == 0.0 and not touch) or (touch and nearest > a.length() / 8.0):
			wrong += 1
	check(wrong == 0 and touching > 80 and touching < 320, "400 pairs of turned boxes agree with their points (%d wrong, %d touch)" % [wrong, touching])


func _terrain(world: Node3D) -> void:
	print("== segments against the terrain")
	var plane := _entity(world, 1, "plane", LAT, LON, GROUND + 10.0, Vector3(4, 2, 8))
	var r := _request("probe", "plane", [_segment(7, Vector3(0, 0, 0), Vector3(0, 0, -20))])
	collisions.step()
	var hit := _hit(r)
	check(r.found and r.segment_collisions.size() == 1 and hit.segmentId == 7 and hit.phase == Phase.began, "a probe 20 m down from 10 m above the ground")
	check(near(hit.distance, 10.0, 0.02) and hit.contactedEntity == null, "  hits the terrain after 10 m (%.3f)" % hit.distance)
	check(near(hit.position.alt, GROUND, 0.02) and near(hit.position.lat, LAT, 1e-6) and near(hit.normal.elevation, 90.0, 0.1), "  the point and the normal (%s)" % hit.position)
	collisions.step()
	check(_hit(r).phase == Phase.ongoing, "  the next frame: ongoing")
	_move(plane, LAT, LON, GROUND + 21.0)
	collisions.step()
	check(r.segment_collisions.is_empty() and r.ended_segments.size() == 1 and r.ended_segments[0].phase == Phase.ended, "  21 m above it: ended")
	collisions.step()
	check(r.ended_segments.is_empty(), "  and that is said once")

	# The mask and the materials
	_ask(r, [_segment(1, Vector3.ZERO, Vector3(0, 0, -30), {"water": true, "dynamicObject": true})])
	collisions.step()
	check(r.segment_collisions.is_empty(), "a mask without the ground: nothing")
	_move(plane, LAT, LON + 0.34, 15.0)
	collisions.step()
	check(_hit(r).get("material") == MAT.water, "  over water: the water")
	_ask(r, [_segment(1, Vector3.ZERO, Vector3(0, 0, -30), ALL, [MAT.asphalt, MAT.unknown])])
	collisions.step()
	check(r.segment_collisions.is_empty(), "only asphalt and unknown: not the water")
	_ask(r, [_segment(1, Vector3.ZERO, Vector3(0, 0, -30), ALL, [MAT.water])])
	collisions.step()
	check(_hit(r).get("material") == MAT.water, "only water: the water")

	# Off, doubled, turned
	_ask(r, [_segment(1, Vector3.ZERO, Vector3(0, 0, -30)), _segment(1, Vector3.ZERO, Vector3(0, 0, -3))])
	collisions.step()
	check(r.segment_collisions.is_empty() and r.segments.size() == 1, "of two segments with one number the last one counts")
	var off := _segment(1, Vector3.ZERO, Vector3(0, 0, -30))
	off.enabled = false
	_ask(r, [off])
	collisions.step()
	check(r.segment_collisions.is_empty(), "a segment that is off")
	_ask(r, [_segment(1, Vector3.ZERO, Vector3(0, 0, -30))], [], false)
	collisions.step()
	check(r.found and r.segment_collisions.is_empty(), "a request that is off")

	# Through the ground between two frames
	_move(plane, LAT, LON, GROUND + 40.0)
	_ask(r, [_segment(1, Vector3(2, 0, 0), Vector3(6, 0, 0))])
	collisions.step()
	_move(plane, LAT, LON, GROUND - 40.0)
	collisions.step()
	hit = _hit(r)
	check(not hit.is_empty() and near(hit.position.alt, GROUND, 0.05), "80 m down between two frames: the ground on the way (%s)" % [hit.get("position")])
	check(near(hit.get("normal", {}).get("elevation"), 90.0, 0.1), "  its normal towards where it came from")
	collisions.step()
	check(r.segment_collisions.is_empty(), "  below the ground: nothing")
	_move(plane, LAT, LON, GROUND + 700.0)
	collisions.step()
	check(r.segment_collisions.is_empty(), "740 m at once is a new place, not a movement")

	# An owner that is not there, and a place as the owner
	var lost := _request("lost", "nobody", [_segment(1, Vector3.ZERO, Vector3(0, 0, -20))])
	collisions.step()
	check(not lost.found and "unknown entity" in lost.error, "an unknown entity: not found")
	plane.visible = false
	collisions.step()
	check(not r.found, "an entity that is not shown: not found")
	plane.visible = true
	var place := _request("place", _place(LAT, LON, GROUND + 5.0, 90.0, 0.0, 0.0), [_segment(1, Vector3.ZERO, Vector3(30, 0, -10))])
	collisions.step()
	hit = _hit(place)
	check(near(hit.get("distance"), sqrt(15.0 * 15.0 + 25.0), 0.05) and hit.position.lon > LON + 1e-4 and near(hit.position.lat, LAT, 1e-5), "a place turned to the east: forward is east (%s)" % [hit.get("position")])
	_clear(plane)


func _models(world: Node3D) -> void:
	print("== segments against models")
	var truck := _entity(world, 1, "truck", LAT, LON, 500.0, Vector3(3, 3, 10))
	var car := _entity(world, 2, "car", _north(LAT, 20.0), LON, 500.0, Vector3(2, 2, 4))
	# heading east, so the car, north of it, is on its left: y negative. The car's near side is 1 m from its middle
	var r := _request("feeler", "truck", [_segment(3, Vector3(1, 0, 0), Vector3(1, -40, 0))])
	collisions.step()
	var hit := _hit(r)
	check(hit.get("contactedEntity") == "car" and near(hit.distance, 19.0, 0.05), "the car's side after 19 m, not its own model (%s)" % [hit.get("distance")])
	check(near(hit.normal.azimuth, 180.0, 0.5) and near(hit.normal.elevation, 0.0, 0.5), "  its normal: south (%s)" % hit.normal)
	check(hit.material == MAT.unknown, "  what it is made of is not known")
	_ask(r, [_segment(3, Vector3(1, 0, 0), Vector3(1, -40, 0), {"solidGround": true, "building": true})])
	collisions.step()
	check(r.segment_collisions.is_empty(), "a mask without moving objects: nothing")

	# Triangles, not the box: a ball of 4 m whose box's corner is empty
	var ball := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 2.0
	sphere.height = 4.0
	var tin := StandardMaterial3D.new()
	tin.set_meta(&"surface_material", "metal_sheet")
	sphere.material = tin
	ball.mesh = sphere
	_give(car, ball)
	_ask(r, [_segment(1, Vector3(1.8, 0, 1.8), Vector3(1.8, -40, 1.8)), _segment(2, Vector3(1, 0, 0), Vector3(1, -40, 0))])
	collisions.step()
	hit = _hit(r)
	check(r.segment_collisions.size() == 1 and hit.segmentId == 2, "a ball: past it through the corner of its box, and into it")
	check(near(hit.distance, 20.0 - sqrt(3.0), 0.05) and hit.material == MAT.metal, "  at its surface, %.2f m, of metal" % hit.distance)
	ball.position = Vector3(0, 0, -6) # a part that moved forward, east
	collisions.step()
	check(r.segment_collisions.is_empty(), "  the part moves away: nothing")
	ball.position = Vector3.ZERO
	ball.visible = false
	collisions.step()
	check(r.segment_collisions.is_empty(), "  hidden: nothing")

	# The nearest of terrain and models
	_give(car, _box_mesh(Vector3(2, 2, 4)))
	_ask(r, [_segment(1, Vector3(1, 0, 0), Vector3(1, -40, 0))])
	var third := _entity(world, 3, "third", _north(LAT, 10.0), LON, 500.0, Vector3(1, 1, 4))
	collisions.step()
	check(r.segment_collisions.size() == 1 and _hit(r).contactedEntity == "third", "two cars in the way: the nearer one only")
	third.has_spatial = false
	collisions.step()
	check(_hit(r).contactedEntity == "car" and r.ended_segments.size() == 1 and r.ended_segments[0].contactedEntity == "third", "  it goes: ended with it, began with the other")
	_clear(third)

	# Something small and fast through a short segment that stands still
	_ask(r, [_segment(1, Vector3(20, 0, 0), Vector3(21, 0, 0))])
	_give(car, _box_mesh(Vector3(0.3, 0.3, 0.6)))
	var east := LON + 20.5 / (111320.0 * cos(deg_to_rad(LAT)))
	_move(car, _north(LAT, 7.3), east, 500.0)
	collisions.step()
	check(r.segment_collisions.is_empty(), "a small thing 7 m beside a segment")
	_move(car, _north(LAT, -7.4), east, 500.0)
	collisions.step()
	check(_hit(r).get("contactedEntity") == "car", "  14.7 m further in one frame, on the other side: it went through")
	collisions.step()
	check(r.segment_collisions.is_empty() and r.ended_segments.size() == 1, "  and is gone the next")
	_clear(truck)
	_clear(car)


func _volumes(world: Node3D) -> void:
	print("== volumes")
	var a := _entity(world, 1, "a", LAT, LON, 500.0, Vector3.ONE)
	var b := _entity(world, 2, "b", _north(LAT, 10.0), LON, 500.0, Vector3.ONE)
	# heading east: 10 m to the left of a
	var ra := _request("ra", "a", [], [_volume(1, Vector3.ZERO, 4.0), _volume(2, Vector3(50, 0, 0), 4.0)])
	var rb := _request("rb", "b", [], [_volume(9, Vector3.ZERO, Vector3(2, 14, 2))], false)
	collisions.step()
	var touch: Dictionary = ra.volume_collisions.values()[0] if not ra.volume_collisions.is_empty() else {}
	check(ra.volume_collisions.size() == 1 and touch.volumeId == 1 and touch.contactedEntity == "b" and touch.contactedRequest == "rb"
			and touch.contactedVolumeId == 9, "a sphere touches a box 14 m wide, 10 m away (%s)" % touch)
	check(rb.volume_collisions.is_empty(), "  b's request is off: a target, not a source")
	_ask(rb, [], [_volume(9, Vector3.ZERO, Vector3(2, 14, 2))])
	collisions.step()
	check(rb.volume_collisions.size() == 1 and rb.volume_collisions.values()[0].contactedVolumeId == 1, "  on: both tell it")
	_ask(rb, [], [_volume(9, Vector3.ZERO, Vector3(2, 14, 2), 90.0)])
	collisions.step()
	check(ra.volume_collisions.is_empty() and ra.ended_volumes.size() == 1, "  the box turned by 90 degrees no longer reaches")
	_ask(rb, [], [_volume(9, Vector3.ZERO, Vector3(14, 2, 2), 90.0)])
	collisions.step()
	check(ra.volume_collisions.size() == 1, "  14 m long and turned it does")
	_ask(rb, [], [_volume(9, Vector3.ZERO, Vector3(2, 2, 14), 0.0, 90.0)])
	collisions.step()
	check(ra.volume_collisions.size() == 1, "  or 14 m high and rolled to its side")
	_ask(rb, [], [_volume(9, Vector3(0, 12, 0), 3.0)])
	collisions.step()
	check(ra.volume_collisions.size() == 1, "  or a sphere 12 m to its right, which is where a is")
	var idle := _volume(9, Vector3(0, 12, 0), 3.0)
	idle.enabled = false
	_ask(rb, [], [idle])
	collisions.step()
	check(ra.volume_collisions.is_empty(), "a volume that is off is no target either")
	var twin := _request("twin", "a", [], [_volume(1, Vector3.ZERO, 5.0)])
	collisions.step()
	check(ra.volume_collisions.is_empty() and twin.volume_collisions.is_empty(), "volumes of the same entity do not touch, whatever request they are from")
	collisions.requests.erase(twin)

	# Three that touch: six notifications, as CIGI says
	var c := _entity(world, 3, "c", LAT, LON, 503.0, Vector3.ONE)
	_move(b, LAT, LON, 497.0)
	_ask(ra, [], [_volume(1, Vector3.ZERO, 4.0)])
	_ask(rb, [], [_volume(1, Vector3.ZERO, 4.0)])
	var rc := _request("rc", "c", [], [_volume(1, Vector3.ZERO, 4.0)])
	collisions.step()
	check(ra.volume_collisions.size() + rb.volume_collisions.size() + rc.volume_collisions.size() == 6, "three volumes that touch each other: six reports")
	collisions.requests.erase(rc)
	_clear(c)

	# Past each other between two frames, and a place on the Earth
	_ask(ra, [], [_volume(1, Vector3.ZERO, 0.5)])
	_ask(rb, [], [_volume(1, Vector3.ZERO, Vector3.ONE)])
	_move(b, _north(LAT, 9.0), LON, 500.0)
	collisions.step()
	check(ra.volume_collisions.is_empty(), "9 m apart")
	_move(b, _north(LAT, -9.0), LON, 500.0)
	collisions.step()
	check(ra.volume_collisions.size() == 1 and rb.volume_collisions.size() == 1, "  18 m in one frame, through the other: both tell it")
	collisions.requests.erase(rb)
	_clear(b)
	var gate := _request("gate", _place(LAT, LON, 500.0, 0.0, 0.0, 0.0), [], [_volume(5, Vector3.ZERO, Vector3(1, 6, 6))])
	georef.set_origin_lla(LAT + 0.018, LON, 0.0) # 2 km, as when a view travels
	collisions.step()
	touch = ra.volume_collisions.values()[0] if not ra.volume_collisions.is_empty() else {}
	check(touch.get("contactedRequest") == "gate" and touch.contactedEntity == null and gate.volume_collisions.values()[0].contactedEntity == "a",
			"a volume at a place: no entity, the name of its request")
	georef.set_origin_lla(LAT, LON, 0.0)

	# Many
	collisions.requests.clear()
	_clear(a)
	var many: Array[SenEntity] = []
	for i in 100:
		many.append(_entity(world, 10 + i, "m%d" % i, _north(LAT, (i % 10) * 12.0), LON + (i / 10) * 12.0 / 88000.0, GROUND + 3.0, Vector3(2, 2, 5)))
		_request("rm%d" % i, "m%d" % i, [_segment(1, Vector3(2, 0, 0), Vector3(4, 0, 0)), _segment(2, Vector3.ZERO, Vector3(0, 0, -4))], [_volume(1, Vector3.ZERO, Vector3(5, 2, 2))])
	collisions.step()
	var from := Time.get_ticks_usec()
	for i in 10:
		collisions.step()
	var spent := (Time.get_ticks_usec() - from) / 10000.0
	check(collisions.requests.all(func(q): return q.segment_collisions.size() == 1 and q.volume_collisions.is_empty()), "100 entities with two segments and a volume each: every one touches the ground only")
	print("       %.1f ms a frame" % spent)
	collisions.requests.clear()
	for e in many:
		e.free()


# -------------------------------------------------------------------------------------------------

func _sen(world: Node3D) -> void:
	print("== a host over Sen")
	var sen := root.get_node_or_null(^"Sen") as SenClient
	check(sen != null and sen.is_running(), "the Sen kernel is running")
	if sen == null or not sen.is_running():
		return
	manager = BaseEntityManager.new()
	manager.georeference = georef
	manager.model_registry = IrisModelRegistry.new()
	manager.bus = BUS
	manager.verbose = false
	world.add_child(manager)
	service.entity_manager = manager
	var requests := IgRequestManager.new()
	requests.hat_hot_service = service
	requests.bus = BUS
	requests.requests_bus = BUS
	requests.verbose = false
	world.add_child(requests)

	var host := SenCollisionRequests.CollisionDetectionRequestBase.new("bump")
	host.sen_local.set_property(&"owner", _entity_owner("jet"))
	host.enabled = true
	host.sen_local.set_property(&"segments", [_segment(4, Vector3.ZERO, Vector3(0, 0, -30))])
	host.sen_local.set_property(&"volumes", [_volume(8, Vector3(0, 0, 0), Vector3(10, 10, 4))])
	host.reporting = Reporting.beginAndEnd
	check(host.publish(BUS) == OK, "the host publishes a request")
	var answers := sen.open("SELECT ig_interface.CollisionDetectionResponse FROM %s" % BUS)
	await _until(func(): return answers.size() == 1)
	check(answers.size() == 1 and answers.get_objects()[0].get_name() == "bump_response", "bump_response is there")
	if answers.size() != 1:
		return
	var answer := SenCollisionRequests.CollisionDetectionResponse.new(answers.get_objects()[0])
	var segment_events := []
	var volume_events := []
	answer.segmentCollision.connect(func(c): segment_events.append(c))
	answer.volumeCollision.connect(func(c): volume_events.append(c))
	check(answer.requestName == "bump" and not answer.ownerFound, "  its entity is not there yet: ownerFound false")

	var jet := _publish_jet("jet", 1, GROUND + 20.0)
	await _until(func(): return answer.ownerFound and answer.segmentCollisions.size() == 1)
	check(answer.ownerFound and answer.segmentCollisions.size() == 1, "the entity comes: found, and its segment hits the ground")
	if answer.segmentCollisions.size() == 1:
		var c: SenCollisionRequests.SegmentCollision = answer.segmentCollisions[0]
		check(c.segmentId == 4 and near(c.distance, 20.0, 0.05) and c.contactedEntity == null and near(c.position.alt, GROUND, 0.05), "  after %.2f m, the terrain" % c.distance)
	await _frames(10)
	check(segment_events.size() == 1 and segment_events[0].phase == Phase.began, "  one event, at the beginning (%d)" % segment_events.size())
	host.reporting = Reporting.everyFrame
	await _until(func(): return segment_events.size() > 1) # (the change takes some frames to get there)
	var had := segment_events.size()
	var frame := Engine.get_process_frames()
	await _until(func(): return segment_events.size() >= had + 100)
	var took := Engine.get_process_frames() - frame
	check(absi(took - 100) < 30 and segment_events[-1].phase == Phase.ongoing, "every frame, as CIGI: 100 events in %d frames" % took)
	var other := SenCollisionRequests.CollisionDetectionRequestBase.new("zone")
	other.sen_local.set_property(&"owner", _place(LAT, LON, GROUND + 26.0, 0.0, 0.0, 0.0))
	other.sen_local.set_property(&"volumes", [_volume(2, Vector3.ZERO, 5.0)])
	other.publish(BUS)
	await _until(func(): return not volume_events.is_empty())
	check(not volume_events.is_empty() and volume_events[0].volumeId == 8 and volume_events[0].contactedRequest == "zone"
			and volume_events[0].contactedVolumeId == 2 and volume_events[0].contactedEntity == null, "a zone on the map: its volume touches the jet's")
	check(answer.volumeCollisions.size() == 1, "  and is in the list")
	other.unpublish()
	# (Sen's thread hands over changes and events one by one: a frame may begin between two of the same answer, so wait
	# for all that is checked)
	await _until(func(): return answer.volumeCollisions.is_empty() and volume_events[-1].phase == Phase.ended)
	check(answer.volumeCollisions.is_empty() and volume_events[-1].phase == Phase.ended, "  the host removes it: ended")
	host.enabled = false
	await _until(func(): return answer.segmentCollisions.is_empty() and segment_events[-1].phase == Phase.ended)
	check(answer.segmentCollisions.is_empty() and segment_events[-1].phase == Phase.ended, "switched off: ended")
	host.enabled = true
	await _until(func(): return answer.segmentCollisions.size() == 1)
	jet.unpublish()
	await _until(func(): return not answer.ownerFound and answer.segmentCollisions.is_empty())
	check(not answer.ownerFound and answer.segmentCollisions.is_empty(), "the entity goes: not found, nothing touched")
	host.unpublish()
	await _until(func(): return answers.size() == 0)
	check(answers.size() == 0 and requests.collisions.service.requests.is_empty(), "the request goes: so does the answer")


func _publish_jet(jet_name: String, number: int, height: float) -> SenLocalObjectBase:
	var type := {"entityKind": 1, "domain": 2, "countryCode": 225, "category": 1, "subcategory": 9, "specific": 0, "extra": 0}
	var at := CesiumGeoreference.lla_to_ecef(LAT, LON, height)
	var jet := SenRprPhysicalV20.AircraftBase.new(jet_name)
	jet.publish(BUS, {"entityType": type, "alternateEntityType": type,
		"entityIdentifier": {"federateIdentifier": {"siteID": 1, "applicationID": 1}, "entityNumber": number},
		"spatial": {"key": SenDeadReckoner.Algorithm.STATIC, "type": "", "value": {"isFrozen": true,
			"worldLocation": {"x": at[0], "y": at[1], "z": at[2]}, "orientation": {"psi": _facing.x, "theta": _facing.y, "phi": _facing.z}}}})
	return jet


func _until(done: Callable) -> void:
	var start := Time.get_ticks_msec()
	while not done.call() and Time.get_ticks_msec() - start < 10000:
		await process_frame


func _frames(count: int) -> void:
	for i in count:
		await process_frame


# -------------------------------------------------------------------------------------------------

func _request(request_name: String, owner: Variant, segments := [], volumes := [], on := true) -> CollisionService.Request:
	if collisions == null:
		collisions = CollisionService.new(service)
	var r := CollisionService.Request.new()
	r.name = request_name
	r.read(_entity_owner(owner) if owner is String else owner, on, segments, volumes)
	collisions.requests.append(r)
	return r


static func _ask(r: CollisionService.Request, segments := [], volumes := [], on := true) -> void:
	r.read(r.owner, on, segments, volumes)


static func _hit(r: CollisionService.Request) -> Dictionary:
	return r.segment_collisions.values()[0] if not r.segment_collisions.is_empty() else {}


static func _entity_owner(entity_name: String) -> Dictionary:
	return {"key": 1, "type": "ig_interface.LineOfSightEntityPosition", "value": {"name": entity_name, "offset": {"x": 0.0, "y": 0.0, "z": 0.0}}}


static func _place(lat: float, lon: float, height: float, yaw: float, pitch: float, roll: float) -> Dictionary:
	return {"key": 0, "type": "ig_interface.GeodeticSituation", "value": {"position": {"lat": lat, "lon": lon, "alt": height},
		"orientation": {"yaw": yaw, "pitch": pitch, "roll": roll}}}


static func _xyz(p: Vector3) -> Dictionary:
	return {"x": p.x, "y": p.y, "z": p.z}


## Ends as CIGI has them: x forward, y right, but z up.
static func _segment(id: int, start: Vector3, end: Vector3, mask := ALL, materials := []) -> Dictionary:
	return {"id": id, "enabled": true, "start": _xyz(start), "end": _xyz(end), "materialMask": _only(mask),
		"materials": materials}


static func _only(mask: Dictionary) -> Dictionary:
	var out := {}
	for kind in ALL:
		out[kind] = bool(mask.get(kind, false))
	return out


## `size`: the radius of a sphere, or depth, width and height of a box.
static func _volume(id: int, centre: Vector3, size: Variant, yaw := 0.0, roll := 0.0) -> Dictionary:
	return {"id": id, "enabled": true, "centre": _xyz(centre), "orientation": {"yaw": yaw, "pitch": 0.0, "roll": roll},
		"shape": {"key": 1, "type": "ig_interface.CollisionCuboid", "value": {"depth": size.x, "width": size.y, "height": size.z}} if size is Vector3
			else {"key": 0, "type": "ig_interface.CollisionSphere", "value": {"radius": size}}}


static func _shape(size: Variant) -> CollisionShapes.Shape:
	var s := CollisionShapes.Shape.new()
	if size is Vector3:
		s.half = size
	else:
		s.radius = size
	return s


static func _north(lat: float, metres: float) -> float:
	return lat + metres / 110996.0


func _entity(world: Node3D, id: int, entity_name: String, lat: float, lon: float, height: float, size: Vector3) -> SenEntity:
	var entity := SenEntity.new()
	entity.display_name = entity_name
	entity.has_spatial = true
	entity.orientation = _facing
	world.add_child(entity)
	_give(entity, _box_mesh(size))
	manager._entities[id] = entity
	manager._by_name.clear()
	_move(entity, lat, lon, height)
	return entity


func _move(entity: SenEntity, lat: float, lon: float, height: float) -> void:
	entity.ecef = CesiumGeoreference.lla_to_ecef(lat, lon, height)
	var axes := entity.body_axes_ecef()
	var b := georef.get_tx_ecef_to_engine().basis
	entity.global_transform = Transform3D(b * Basis(axes[1], -axes[2], -axes[0]), service._ecef_to_engine(entity.ecef))


func _clear(entity: SenEntity) -> void:
	for id in manager._entities.keys():
		if manager._entities[id] == entity:
			manager._entities.erase(id)
	manager._by_name.clear()
	for r in collisions.requests.duplicate():
		if r.entity == entity or not r.found:
			collisions.requests.erase(r)
	entity.free()


static func _box_mesh(size: Vector3) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.mesh = BoxMesh.new()
	(part.mesh as BoxMesh).size = size
	return part


static func _give(entity: SenEntity, part: MeshInstance3D) -> void:
	if entity.visual != null:
		entity.visual.free()
	entity.visual = Node3D.new()
	entity.add_child(entity.visual)
	entity.visual.add_child(part)
