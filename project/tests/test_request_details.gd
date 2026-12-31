extends "res://tests/test_collisions.gd"
## Headless checks of what HAT/HOT and line of sight answers say beyond the first hit and its height:
##   godot --headless --path project -s res://tests/test_request_details.gd
## heights above mean sea level against the published geoid models, entities hit at their triangles (people in their pose),
## the opacity threshold, every surface along a line, the destination's own entity, points on the entity hit, and all of it as a
## host over Sen, with the host's frame number.

const GEO := SenBasicTypes.CoordinateSystemType.geodetic
const SEA := SenBasicTypes.HeightReference.meanSeaLevel
## Mean sea level above the ellipsoid (m), out of the full grids of the PROJ data (EGM2008 at 2.5', in Spain EGM08-REDNAP)
const PLACES := [["Madrid", 40.41150, -3.71020, 51.113], ["Huelva", 37.26, -6.95, 51.869], ["Palma", 39.57, 2.65, 49.038],
	["Tenerife", 28.29, -16.63, 48.214], ["Everest", 27.988, 86.925, -28.428], ["New York", 40.7, -74.0, -32.73],
	["south of India", 4.7, 78.8, -106.898], ["east of the date line", 10.0, 179.99, 12.875], ["west of it", 10.0, -179.99, 12.833],
	["the south pole", -90.0, 0.0, -30.15], ["the north pole", 90.0, 12.0, 14.899]]

var los: LineOfSightService


func run() -> void:
	_facing = heading_east_orientation(LAT, LON)
	_geoid()
	var world := Node3D.new()
	root.add_child(world)
	georef = CesiumGeoreference.new()
	world.add_child(georef)
	georef.set_origin_lla(LAT, LON, 0.0)
	service = HatHotService.new()
	service.georeference = georef
	world.add_child(service)
	add_ground(world, LAT, LON, GROUND, 0.0, StandardMaterial3D.new())
	await physics_frame
	await physics_frame
	los = service.line_of_sight
	collisions = CollisionService.new(service)
	manager = BaseEntityManager.new()
	service.entity_manager = manager
	_sea_level()
	_shapes_of_entities(world)
	await _person(world)
	manager._entities.clear()
	manager.free()
	service.entity_manager = null
	await _over_sen(world)
	world.free()
	print("== done, failures: ", failures)
	quit(failures)


func _geoid() -> void:
	print("== mean sea level")
	for p in PLACES:
		var h := Geoid.height(p[1], p[2])
		check(near(h, p[3], 0.1), "%s: %.2f m (%.2f)" % [p[0], h, p[3]])
	check(near(Geoid.height(10.0, 180.0), Geoid.height(10.0, -180.0), 0.001), "the date line from both sides: the same")
	var worst := 0.0
	for i in 400:
		worst = maxf(worst, absf(Geoid.height(40.0, -10.0 + i * 0.0025) - Geoid.height(40.0, -9.9975 + i * 0.0025)))
	check(worst < 0.03, "no step at the edge of the Spanish model (%.3f m in 200 m)" % worst)


func _sea_level() -> void:
	print("== heights above mean sea level")
	var sea := Geoid.height(LAT, LON)
	var r := service.query_geodetic(LAT, LON, 150.0)
	check(near(r.hot, GROUND, 0.1) and near(r.to_response_body().hotMeanSeaLevel, GROUND - sea, 0.1), "HOT %.1f m, above the sea %.1f m" % [r.hot, r.hot_sea_level])
	check(service.query_geodetic(LAT, LON, 150.0, HatHotService.RequestType.hat).to_response_body().hotMeanSeaLevel == null, "  only the HAT asked: not set")
	var request := {"key": 0, "value": {"source": {"lat": LAT, "lon": LON, "alt": 150.0}, "type": 2, "heightReference": SEA}}
	check(near(service.query_request(request).hat, 100.0 + sea, 0.1), "a point 150 m above the sea: HAT %.1f m" % service.query_request(request).hat)
	request.value.heightReference = null
	check(near(service.query_request(request).hat, 100.0, 0.1), "  the same without saying so: above the ellipsoid")
	var hit := _first(los.vector(_place(LAT, LON, 150.0, 0, 0, 0), 0.0, -90.0, 0.0, 1000.0, ALL, GEO, false, "", _options({"height_reference": SEA})))
	check(near(hit.range, 100.0 + sea, 0.1) and near(hit.heightMeanSeaLevel, GROUND - sea, 0.1) and near(hit.intersection.value.position.alt, GROUND, 0.1),
			"line of sight from there: %.1f m down, hit %.1f m above the sea" % [hit.range, hit.heightMeanSeaLevel])


func _shapes_of_entities(world: Node3D) -> void:
	print("== entities as they are")
	var car := _entity(world, 1, "car", LAT, LON, 200.0, Vector3(4, 4, 4))
	var tin := StandardMaterial3D.new()
	tin.albedo_color = Color(0.8, 0.2, 0.2)
	tin.set_meta(&"surface_material", "metal_sheet")
	_give(car, _ball(2.0, tin))
	var over := func(east: float, north: float) -> Dictionary: return _place(_north(LAT, north), _east(east), 1200.0, 0, 0, 0)
	var down := func(from: Dictionary, options := {}, extended := true) -> Array:
		return los.vector(from, 0.0, -90.0, 0.0, 3000.0, ALL, GEO, extended, "", _options(options)).response
	var hit: Dictionary = down.call(over.call(0.0, 0.0))[0]
	check(hit.entityCollided == "car" and near(hit.range, 998.0, 0.05) and hit.material == MAT.metal and hit.color.red == 204 and hit.opacity == 1.0,
			"the top of a ball of tin: %.2f m, metal, red" % hit.range)
	check(near(hit.normal.elevation, 90.0, 5.0) and near(hit.pointOnEntity.offset.z, 2.0, 0.05) and hit.pointOnEntity.name == "car", "  its normal up, and the point on the car (%s)" % hit.pointOnEntity)
	hit = down.call(over.call(1.8, 1.8))[0]
	check(hit.entityCollided == null and near(hit.range, 1150.0, 0.2) and hit.pointOnEntity == null, "through the empty corner of the box around it: the ground")

	# Every surface
	var all: Array = down.call(over.call(0.0, 0.0), {"all_surfaces": true})
	check(all.size() == 3 and near(all[0].range, 998.0, 0.05) and near(all[1].range, 1002.0, 0.05) and near(all[2].range, 1150.0, 0.2) and all[2].entityCollided == null,
			"every surface: in, out, and the ground (%s)" % [all.map(func(h): return snappedf(h.range, 0.01))])
	check(all.all(func(h): return not h.visible), "  none of them visible through")
	all = los.vector(over.call(0.0, 0.0), 0.0, 90.0, 0.0, 3000.0, ALL, GEO, false, "", _options({"all_surfaces": true})).response
	check(all.size() == 1 and all[0].visible, "  into the sky: one answer, visible")

	# Opacity
	var pane := StandardMaterial3D.new()
	pane.albedo_color = Color(0.5, 0.7, 0.9, 0.3)
	pane.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	pane.set_meta(&"surface_material", "glass")
	var glass := _ball(3.0, pane)
	car.visual.add_child(glass)
	hit = down.call(over.call(0.0, 0.0))[0]
	check(near(hit.range, 997.0, 0.05) and hit.material == MAT.glass and near(hit.opacity, 0.3, 0.01) and hit.color.alpha == 77, "glass around it: hit, opacity %.2f" % hit.opacity)
	hit = down.call(over.call(0.0, 0.0), {"minimum_opacity": 0.5})[0]
	check(near(hit.range, 998.0, 0.05) and hit.material == MAT.metal, "  from half opaque on: the tin inside")
	hit = down.call(over.call(0.0, 0.0), {"minimum_opacity": 0.3 - 0.01})[0]
	check(near(hit.range, 997.0, 0.05), "  from 0.29 on: the glass")
	pane.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
	hit = down.call(over.call(0.0, 0.0), {"minimum_opacity": 0.5})[0]
	check(near(hit.range, 997.0, 0.05), "  a material drawn opaque is, whatever its alpha")
	glass.free()

	# A version for the distance, and a rotor's disc
	var far := _ball(3.0, tin)
	far.visibility_range_begin = 100.0
	car.visual.add_child(far)
	var disc := _ball(4.0, tin)
	disc.set_meta(&"iris_rotor_disc", true)
	car.visual.add_child(disc)
	check(near(down.call(over.call(0.0, 0.0))[0].range, 998.0, 0.05), "its version for the distance and the disc of a rotor do not count")

	# The destination's own entity
	var to_car := _entity_owner("car")
	var a := los.segment(over.call(0.0, 0.0), to_car, ALL, GEO)
	check(a.response[0].visible, "to the middle of the car: its own model does not hide it")
	a = los.segment(over.call(0.0, 0.0), to_car, ALL, GEO, false, "", _options({"hit_destination_entity": true}))
	check(not a.response[0].visible and a.response[0].entityCollided == "car" and near(a.response[0].range, 998.0, 0.05), "  unless asked: hidden, 2 m before")

	# Far from the scene's origin, and a turned entity
	_move(car, _north(LAT, 60000.0), LON, 200.0)
	hit = down.call(_place(_north(LAT, 60000.0), LON, 1200.0, 0, 0, 0))[0]
	check(hit.entityCollided == "car" and near(hit.range, 998.0, 0.02), "60 km from the scene's origin: %.3f m" % hit.range)
	_clear(car)


func _person(world: Node3D) -> void:
	print("== a person")
	var person := _entity(world, 1, "man", LAT, LON, 200.0, Vector3.ONE)
	var model: Node3D = (load("res://models/man_01/man_01.glb") as PackedScene).instantiate()
	person.visual.free()
	person.visual = model
	person.add_child(model)
	var skeleton: Skeleton3D = model.find_children("*", "Skeleton3D", true, false)[0]
	await process_frame
	var started := Time.get_ticks_usec()
	var top := ModelRays.hit(person, Vector3(0, 5, 0), Vector3(0, -5, 0))
	print("  the first ray took %.1f ms" % ((Time.get_ticks_usec() - started) * 1e-3))
	started = Time.get_ticks_usec()
	for i in 100:
		ModelRays.hit(person, Vector3(0, 5, 0), Vector3(0, -5, 0))
	print("  the next ones %.2f ms" % ((Time.get_ticks_usec() - started) * 1e-5))
	check(not top.is_empty() and top.position.y > 1.4 and top.position.y < 2.1, "from above: the head at %.2f m" % (top.position.y if not top.is_empty() else NAN))
	# The hand's place in the present pose, against the pieces: a ray through it from the front meets it
	var hand := skeleton.find_bone("Bip01 L Forearm")
	check(hand >= 0, "it has a forearm")
	for turn: float in [0.0, 1.2]:
		var upper := skeleton.find_bone("Bip01 L UpperArm")
		skeleton.set_bone_pose_rotation(upper, skeleton.get_bone_rest(upper).basis.get_rotation_quaternion() * Quaternion(Vector3(0, 0, 1), turn))
		var placed := ModelRays._placed(skeleton, person)
		var elbow: Vector3 = placed * skeleton.get_bone_global_pose(hand).origin
		var wrist: Vector3 = placed * skeleton.get_bone_global_pose(skeleton.find_bone("Bip01 L Hand")).origin
		var at := elbow.lerp(wrist, 0.5)
		var hit := ModelRays.hit(person, at + Vector3(0, 0, 2), at - Vector3(0, 0, 2))
		check(not hit.is_empty() and absf(hit.position.x - at.x) < 0.01 and absf(hit.position.z - at.z) < 0.35, "arm turned %.1f: met where it is (%s)" % [turn, at])
		if turn > 0.0:
			check(at.distance_to(_arm) > 0.2, "  it moved %.2f m" % at.distance_to(_arm))
			check(ModelRays.hit(person, _arm + Vector3(0, 0, 2), _arm - Vector3(0, 0, 2)).is_empty(), "  and is no longer where it was")
		_arm = at
	_clear(person)


var _arm := Vector3.ZERO


func _over_sen(world: Node3D) -> void:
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
	var sea := Geoid.height(LAT, LON)

	var clock := SenHostFrame.HostFrameBase.new("host_frame")
	var heights := SenTerrainRequests.PersistentHatHotRequestBase.new("heights")
	heights.sen_local.set_property(&"request", {"key": 0, "type": "ig_interface.GeodeticHatHotRequest",
		"value": {"source": {"lat": LAT, "lon": LON, "alt": 150.0}, "type": 2, "heightReference": SEA}})
	heights.updatePeriod = 1
	var line := SenLineOfSightRequests.LineOfSightVectorRequestBase.new("line")
	line.sen_local.set_property(&"source", _place(LAT, LON, 150.0, 0, 0, 0))
	line.sen_local.set_property(&"materialMask", ALL)
	line.elevation = -90.0
	line.maxRange = 1000.0
	line.updatePeriod = 1
	line.allSurfaces = true
	line.heightReference = SEA
	line.extended = true
	check(heights.publish(BUS) == OK and line.publish(BUS) == OK, "the host publishes its requests")
	var found := sen.open("SELECT ig_interface.GeodeticHatHotResponse FROM %s" % BUS)
	var lines := sen.open("SELECT ig_interface.LineOfSightResponse FROM %s" % BUS)
	await _until(func(): return found.size() == 1 and lines.size() == 1)
	check(found.size() == 1 and lines.size() == 1, "both are answered")
	if found.size() != 1 or lines.size() != 1:
		return
	var height := SenTerrainRequests.GeodeticHatHotResponse.new(found.get_objects()[0])
	var seen := SenLineOfSightRequests.LineOfSightResponse.new(lines.get_objects()[0])
	await _until(func(): return height.answered.igFrame > 0 and seen.latestResponse.size() == 1)
	check(near(height.response.hat, 100.0 + sea, 0.1) and near(height.response.hotMeanSeaLevel, GROUND - sea, 0.1), "HAT from a height above the sea, and the HOT above it")
	check(height.answered.hostFrame == null, "  no host frame while the host publishes none")
	check(absf(height.answered.time * 1e-9 - Time.get_unix_time_from_system()) < 5.0, "  the time of the answer")
	check(near(seen.latestResponse[0].heightMeanSeaLevel, GROUND - sea, 0.1) and near(seen.latestResponse[0].range, 100.0 + sea, 0.1), "the line of sight too")
	clock.frame = 41
	clock.publish(BUS)
	await _until(func(): return height.answered.hostFrame == 41 and seen.answered.hostFrame == 41)
	check(height.answered.hostFrame == 41 and seen.answered.hostFrame == 41, "the host's frame 41 comes back")
	clock.frame = 42
	await _until(func(): return height.answered.hostFrame == 42 and seen.answered.hostFrame == 42)
	check(height.answered.hostFrame == 42 and seen.answered.hostFrame == 42, "  then 42")
	var before: int = height.answered.igFrame
	await _frames(5)
	check(height.answered.igFrame > before, "  Iris' own frame goes on")
	clock.unpublish()
	await _until(func(): return height.answered.hostFrame == null)
	check(height.answered.hostFrame == null, "  gone with the host's object")

	await _standing(requests)

	# One-off, as a host calls them
	var managers := sen.open("SELECT ig_interface.RequestManager FROM %s" % BUS)
	await _until(func(): return managers.size() == 1)
	var rm: SenObject = managers.get_objects()[0]
	var options := {"materialMask": ALL, "responseCoordinateSystem": GEO, "extended": true, "heightReference": SEA, "allSurfaces": false,
		"minimumOpacity": 0.0, "hitDestinationEntity": true}
	var r: Dictionary = await _call(rm, "requestVectorLineOfSightWith", [_place(LAT, LON, 150.0, 0, 0, 0), 0.0, -90.0, 0.0, 1000.0, options])
	check(r.ok and r.value.size() == 1 and near(r.value[0].range, 100.0 + sea, 0.1) and r.value[0].material != null and near(r.value[0].normal.elevation, 90.0, 0.1),
			"requestVectorLineOfSightWith: extended (%s)" % [r])
	r = await _call(rm, "requestSegmentLineOfSightWith", [_place(LAT, LON, 150.0, 0, 0, 0), _place(LAT, LON, -100.0, 0, 0, 0), options])
	check(r.ok and near(r.value[0].range, 100.0 + sea, 0.1) and r.value[0].color != null, "requestSegmentLineOfSightWith")
	r = await _call(rm, "requestGeoidHeight", [LAT, LON])
	check(r.ok and near(r.value, sea, 0.001), "requestGeoidHeight: %s" % [r.get("value")])
	line.unpublish()
	heights.unpublish()


func _call(object: SenObject, method: String, args: Array) -> Dictionary:
	var out := {}
	object.call_method(method, args).completed.connect(func(ok, value, error): out.merge({"ok": ok, "value": value, "error": error}))
	await _until(func(): return not out.is_empty())
	return out if not out.is_empty() else {"ok": false, "error": "no answer"}


static func _options(values: Dictionary) -> LineOfSightService.Options:
	var out := LineOfSightService.Options.new()
	for key in values:
		out.set(key, values[key])
	return out


static func _first(answer: Dictionary) -> Dictionary:
	return answer.response[0]


static func _east(metres: float) -> float:
	return LON + metres / (111320.0 * cos(deg_to_rad(LAT)))


static func _ball(radius: float, material: Material) -> MeshInstance3D:
	var out := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = radius
	sphere.height = radius * 2.0
	sphere.material = material
	out.mesh = sphere
	return out


## Looks at the standing answers right after they are given, in the same frame.
class AfterRequests extends Node:
	var requests: IgRequestManager
	var entity: SenEntity
	var worst := 0.0
	var answers := 0

	func _init() -> void:
		process_priority = IrisOrder.REQUESTS + 1

	func _process(_delta: float) -> void:
		for id in requests._persistent:
			var p: Dictionary = requests._persistent[id]
			if p.entity != "climber" or p.object == null or entity == null or not entity.has_spatial:
				continue
			var r: Variant = p.object.sen_local.get_property(&"response")
			if r is Dictionary and r.get("valid", false) and r.get("hat") != null:
				worst = maxf(worst, absf(float(r.hat) + float(r.hot) - entity.get_lla()[2]))
				answers += 1


## The standing answers hold for the frame that is drawn, and share a time per frame.
func _standing(requests: IgRequestManager) -> void:
	print("== standing requests keep up")
	check(requests.process_priority > manager.process_priority, "they are answered after the entities have this frame's places")
	var lat := deg_to_rad(LAT)
	var lon := deg_to_rad(LON)
	var up := Vector3(cos(lat) * cos(lon), cos(lat) * sin(lon), sin(lat))
	var at := CesiumGeoreference.lla_to_ecef(LAT, LON, 500.0)
	var type := {"entityKind": 1, "domain": 2, "countryCode": 999, "category": 1, "subcategory": 1, "specific": 1, "extra": 0}
	var jet := SenRprPhysicalV20.AircraftBase.new("climber")
	jet.publish(BUS, {"entityType": type, "alternateEntityType": type,
		"spatial": {"key": 1, "type": "", "value": {"isFrozen": false, "worldLocation": {"x": at[0], "y": at[1], "z": at[2]},
			"orientation": {"psi": 0.0, "theta": 0.0, "phi": 0.0},
			"velocityVector": {"xVelocity": up.x * 300.0, "yVelocity": up.y * 300.0, "zVelocity": up.z * 300.0}}},
		"entityIdentifier": {"federateIdentifier": {"siteID": 1, "applicationID": 1}, "entityNumber": 77}})
	await _until(func(): return manager.find_entity("climber") != null and manager.find_entity("climber").has_spatial)
	var asked := SenTerrainRequests.PersistentHatHotRequestBase.new("climb_height")
	asked.sen_local.set_property(&"request", {"key": 1, "type": "ig_interface.EntityHatHotRequest",
		"value": {"entityName": "climber", "offset": {"x": 0.0, "y": 0.0, "z": 0.0}, "type": 2, "modelPoints": null}})
	asked.updatePeriod = 1
	asked.publish(BUS)
	var probe := AfterRequests.new()
	probe.requests = requests
	probe.entity = manager.find_entity("climber")
	root.add_child(probe)
	await _until(func(): return probe.answers > 20)
	check(probe.answers > 20 and probe.worst < 0.001, "an aircraft that climbs at 300 m/s: its height is answered for the frame that is drawn (%.4f m off in %d answers)" % [probe.worst, probe.answers])
	probe.queue_free()
	asked.unpublish()
	jet.unpublish()

	# More than fits in the time of a frame: 40 heights, and time for about one
	var many: Array = []
	for i in 40:
		var r := SenTerrainRequests.PersistentHatHotRequestBase.new("many_%d" % i)
		r.sen_local.set_property(&"request", {"key": 0, "type": "ig_interface.GeodeticHatHotRequest",
			"value": {"source": {"lat": LAT + i * 1e-5, "lon": LON, "alt": 150.0}, "type": 2, "heightReference": 0}})
		r.updatePeriod = 1
		r.publish(BUS)
		many.append(r)
	await _until(func(): return requests.get_request_stats().standing >= 42)
	await _frames(5)
	requests.get_request_stats(true)
	requests.standing_budget_msec = 0.001
	var since: int = requests.get_request_stats().answers
	var frames := 30
	await _frames(frames)
	var stats := requests.get_request_stats()
	var per_frame := float(stats.answers - since) / frames
	check(stats.late > 30 and per_frame < 3.0, "with time for one, the others wait: %d late, %.1f answers a frame" % [stats.late, per_frame])
	check(stats.late_frames > 10 and stats.worst_late_frames >= stats.late_frames, "and Iris says how late (%d frames)" % stats.late_frames)
	var oldest := 1 << 30
	var frame := Engine.get_process_frames()
	for id in requests._persistent:
		var p: Dictionary = requests._persistent[id]
		if p.object != null:
			oldest = mini(oldest, int(p.object.sen_local.get_property(&"answered").igFrame))
	await _frames(60)
	var still_old := 0
	for id in requests._persistent:
		var p: Dictionary = requests._persistent[id]
		if p.object != null and int(p.object.sen_local.get_property(&"answered").igFrame) <= frame:
			still_old += 1
	check(still_old == 0, "each gets its turn: none waits for ever (%d not answered in 60 frames)" % still_old)
	requests.standing_budget_msec = 0.0
	await _frames(3)
	check(requests.get_request_stats().late == 0, "without a limit all are answered in every frame")
	requests.standing_budget_msec = 4.0
	for r in many:
		r.unpublish()
	await _until(func(): return requests.get_request_stats().standing <= 2)
