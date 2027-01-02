extends SceneTree
## Test of the vapour and shock waves of fast aircraft (AircraftVapour) and of the trails without gaps (SmokeTube):
##   godot --headless --path project -s res://tests/test_vapour.gd
## measures the wings of a shape, checks when air makes a cloud, publishes aircraft on a test bus that fly straight, turn hard,
## and pass the speed of sound, and looks at every piece of a trail.

const TIMEOUT := 10.0
const BUS := "test.vapour"
const FIGHTER := {"entityKind": 1, "domain": 2, "countryCode": 225, "category": 1, "subcategory": 3, "specific": 0, "extra": 0}
const HELICOPTER := {"entityKind": 1, "domain": 2, "countryCode": 225, "category": 21, "subcategory": 1, "specific": 0, "extra": 0}
const LATITUDE := 40.41
const LONGITUDE := -3.71

var _failures := 0
var _earth: CesiumGeoreference
var _next_number := 1


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  ", "ok  " if ok else "FAIL", " ", what)
	if not ok:
		_failures += 1


func until(condition: Callable, timeout := TIMEOUT) -> bool:
	var start := Time.get_ticks_msec()
	while not condition.call():
		if Time.get_ticks_msec() - start > timeout * 1000.0:
			return false
		await process_frame
	return true


func run() -> void:
	_check_wings()
	_check_air()
	_earth = CesiumGeoreference.new()
	root.add_child(_earth)
	var at := CesiumGeoreference.lla_to_ecef(LATITUDE, LONGITUDE, 600.0)
	_earth.set_ecef_x(at[0])
	_earth.set_ecef_y(at[1])
	_earth.set_ecef_z(at[2])
	await process_frame
	await _check_tube()
	await _check_sen()
	print("== %s" % ("PASS" if _failures == 0 else "%d FAILURES" % _failures))
	quit(1 if _failures > 0 else 0)


func _check_wings() -> void:
	print("== wings of a shape")
	# A body 12 m long and 1 m wide, wings swept back to 5 m from the middle, a tank under each
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for side in [-1.0, 1.0]:
		for height in [0.0, 0.1]:
			var corners := [Vector3(0, height, -2), Vector3(side * 5.0, height, 1), Vector3(side * 5.0, height, 2), Vector3(0, height, 2)]
			for i in [0, 1, 2, 0, 2, 3]:
				tool.add_vertex(corners[i])
	var scene := Node3D.new()
	var wings := MeshInstance3D.new()
	wings.mesh = tool.commit()
	scene.add_child(wings)
	for part in [[Vector3(1, 1, 12), Vector3.ZERO], [Vector3(0.4, 0.4, 5), Vector3(2.5, -0.5, 0)], [Vector3(0.4, 0.4, 5), Vector3(-2.5, -0.5, 0)]]:
		var node := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = part[0]
		node.mesh = box
		node.position = part[1]
		scene.add_child(node)
	var s := WingShape.measure(scene, Transform3D.IDENTITY)
	check(not s.is_empty() and is_equal_approx(s.half_span, 5.0), "half the span")
	if not s.is_empty():
		check((s.front as Vector2).distance_to(Vector2(-2.0, 0.6)) < 0.15, "front edge, not moved by the tanks (%s)" % s.front)
		check((s.back as Vector2).distance_to(Vector2(2.0, 0.0)) < 0.15, "back edge (%s)" % s.back)
		check(absf(s.top.x - 0.1) < 0.1 and s.root < 1.0, "upper side and root (%s, %s)" % [s.top, s.root])
		check(is_equal_approx(s.nose, -6.0) and is_equal_approx(s.tail, 6.0), "nose and tail")
		check(absf(s.left.x + 5.0) < 0.05 and absf(s.right.x - 5.0) < 0.05, "tips")
	scene.free()
	check(WingShape.measure(Node3D.new(), Transform3D.IDENTITY).is_empty(), "nothing: no wings")
	# Iris' own aircraft: also one without rotors, whose imported scene is taken as it is
	var registry := IrisModelRegistry.shared()
	for model: String in ["fa-18e", "airliner"]:
		var packed = IrisModelRegistry._load_scene(registry.get_definition(model))
		check(packed is PackedScene and not (packed.get_meta(WingShape.META, {}) as Dictionary).is_empty(), "the wings of %s are measured" % model)
	check(AircraftVapour.has_wings("1:2:225:1:3:0:0") and not AircraftVapour.has_wings("1:2:225:21:1:0:0"), "a fighter has wings, a helicopter none")


func _check_air() -> void:
	print("== the air")
	var low := VapourAir.at(0.0, 15.0, 0.6)
	check(absf(low.density - 1.225) < 0.01 and absf(low.sound - 340.3) < 0.5, "density and speed of sound at sea level")
	check(absf(low.spread - 7.7) < 0.4, "15 degrees and 60 %% become a cloud %.1f degrees colder" % low.spread)
	check(VapourAir.at(0.0, 15.0, 0.95).spread < 1.0, "damp air almost at once")
	check(VapourAir.at(10000.0, 15.0, 0.6).whiteness() < low.whiteness() * 0.5, "high up there is little water")
	var one := low.cloud(low.over_wing(4000.0))
	var eight := low.cloud(low.over_wing(4000.0 * 8.0))
	check(one == 0.0 and eight > 0.5, "over a wing at 8 g and not at 1 g (%.2f, %.2f)" % [eight, one])
	check(low.cloud(VapourAir.near_sound(0.99)) > 0.9, "a cone just below the speed of sound")
	check(VapourAir.near_sound(0.8) == 0.0 and VapourAir.near_sound(1.2) == 0.0, "none far from it")


## A source at 300 m/s, moved by hand: the trail has no gaps, however far apart the frames are.
func _check_tube() -> void:
	print("== a trail without gaps")
	var source := Node3D.new()
	root.add_child(source)
	var tube := SmokeTube.new()
	tube.piece = 5.0
	tube.lifetime = 30.0
	tube.rise = 0.0
	source.add_child(tube)
	var held := IrisTime.now()
	var angle := 0.0
	for i in 60:
		var step := 0.005 + 0.03 * fmod(i * 0.37, 1.0)
		held += step
		IrisTime.hold(held)
		angle += step * 0.4
		source.position += Vector3(cos(angle), 0.0, sin(angle)) * 300.0 * step
		await process_frame
	check(tube.pieces > 30, "%d pieces" % tube.pieces)
	check(_widest_gap(tube) < 0.01, "each begins where the last one ends (%.4f m)" % _widest_gap(tube))
	var end := tube._rel(IrisFx.engine_to_ecef(_earth, source.global_position))
	var last := tube._next if tube._births[tube._next] > 0.0 else tube._next - 1
	var gap := (tube._froms[last] + tube._wholes[last]).distance_to(end)
	check(gap < 0.1, "and the trail reaches its source (%.3f m)" % gap)

	# A late update puts the source 40 m back: no smoke stays before it
	var way := Vector3(cos(angle), 0.0, sin(angle))
	source.position -= way * 40.0
	held += 0.016
	IrisTime.hold(held)
	await process_frame
	var ahead := 0
	var here := tube._rel(IrisFx.engine_to_ecef(_earth, source.global_position))
	for i in tube.max_puffs:
		if tube._births[i] > 0.0 and (tube._froms[i] - here).dot(tube._ways[i]) > 0.5:
			ahead += 1
	check(ahead == 0, "put back: no smoke before it (%d)" % ahead)
	var before := tube.pieces
	for i in 10:
		held += 0.02
		IrisTime.hold(held)
		source.position += way * 6.0
		await process_frame
	check(tube.pieces > before + 5, "and it goes on")
	check(_widest_gap(tube) < 0.01, "still without a gap (%.4f m)" % _widest_gap(tube))
	IrisTime.release()
	source.queue_free()


func _widest_gap(tube: SmokeTube) -> float:
	var worst := 0.0
	for i in tube._next - 1:
		worst = maxf(worst, (tube._froms[i] + tube._wholes[i]).distance_to(tube._froms[i + 1]))
	return worst


func _check_sen() -> void:
	print("== through Sen and BaseEntityManager")
	var sen := root.get_node_or_null(^"Sen") as SenClient
	if sen == null or not sen.is_running():
		check(false, "the Sen kernel is running")
		return
	var manager := BaseEntityManager.new()
	manager.georeference = _earth
	manager.model_registry = IrisModelRegistry.new()
	manager.bus = BUS
	manager.show_labels = false
	manager.verbose = false
	root.add_child(manager)
	var cam := Camera3D.new()
	root.add_child(cam)
	cam.make_current()

	var v := await _fly(manager, "straight", FIGHTER, 200.0, 1.0)
	if v != null:
		check(absf(v.load_factor - 1.0) < 0.3 and absf(v.mach - 0.59) < 0.05, "straight and level: %.2f g, Mach %.2f" % [v.load_factor, v.mach])
		check(v.over_wings == 0.0 and v.in_cone == 0.0 and v.get_cloud() == null, "no cloud")
		check(v.get_threads().size() == 2 and not v.get_threads()[0].emitting, "two threads, not drawn")
	v = await _fly(manager, "turning", FIGHTER, 230.0, 8.0)
	if v != null:
		check(absf(v.load_factor - 8.0) < 1.6, "a turn of 8 g, from the velocities alone: %.1f g" % v.load_factor)
		check(v.over_wings > 0.5 and v.get_cloud() != null and v.get_cloud().visible, "cloud over the wings (%.2f)" % v.over_wings)
		check(v.in_vortices > 0.5 and v.get_threads()[0].emitting and v.get_threads()[0].pieces > 3, "threads behind the tips")
		manager.vapour = 0.0
		manager.shock_waves = 0.0
		check(manager.find_entity("turning").effects.get_vapour() == null, "vapour 0 and shock_waves 0: none")
		manager.vapour = 1.0
		manager.shock_waves = 1.0
		check(manager.find_entity("turning").effects.get_vapour() != null, "and on again")
	v = await _fly(manager, "transonic", FIGHTER, 334.0, 1.0)
	if v != null:
		check(v.in_cone > 0.8 and v.get_cloud() != null and v.get_cloud().visible, "Mach %.2f: a cone of cloud (%.2f)" % [v.mach, v.in_cone])
		check(v.get_shells().is_empty(), "no shock waves drawn yet")
	v = await _fly(manager, "supersonic", FIGHTER, 440.0, 1.0)
	if v != null:
		check(v.in_cone == 0.0, "Mach %.2f: no cone" % v.mach)
		check(v.get_shells().size() == 3 and v.get_shells()[0].visible, "but shock waves")
	v = await _fly(manager, "helicopter", HELICOPTER, 60.0, 1.0)
	check(v == null, "a helicopter has no such vapour")

	var flare := SenRprPhysicalV20.ExpendablesBase.new("flare")
	var place := CesiumGeoreference.lla_to_ecef(LATITUDE, LONGITUDE, 600.0)
	var kind := {"entityKind": 8, "domain": 2, "countryCode": 225, "category": 1, "subcategory": 0, "specific": 0, "extra": 0}
	var begun := Time.get_ticks_usec()
	var falling := func() -> Dictionary:
		var t := (Time.get_ticks_usec() - begun) * 1e-6
		return {"key": 1, "type": "", "value": {"isFrozen": false, "worldLocation": {"x": place[0], "y": place[1], "z": place[2] + 80.0 * t},
			"orientation": {"psi": 0.0, "theta": 0.0, "phi": 0.0}, "velocityVector": {"xVelocity": 0.0, "yVelocity": 0.0, "zVelocity": 80.0}}}
	flare.publish(BUS, {"entityType": kind, "alternateEntityType": kind, "spatial": falling.call(),
		"entityIdentifier": {"federateIdentifier": {"siteID": 1, "applicationID": 1}, "entityNumber": 99}})
	await until(func(): return manager.find_entity("flare") != null)
	for i in 10:
		flare.spatial = falling.call()
		await until(func(): return false, 0.05)
	var tubes := manager.find_entity("flare").find_children("Trail", "SmokeTube", true, false)
	check(tubes.size() == 1 and tubes[0].pieces > 3, "a decoy flare leaves such a trail too")
	flare.unpublish()
	check(await until(func(): return not manager.find_children("*", "FlareEffect", false, false).is_empty()), "which stays when the flare is gone")
	manager.queue_free()


## Publishes an aircraft for 1.2 s, level or in a level turn of `g`, and returns its vapour (null: none).
func _fly(manager: BaseEntityManager, called: String, type: Dictionary, speed: float, g: float) -> AircraftVapour:
	var lat := deg_to_rad(LATITUDE)
	var lon := deg_to_rad(LONGITUDE)
	var up := Vector3(cos(lat) * cos(lon), cos(lat) * sin(lon), sin(lat))
	var north := Vector3(-sin(lat) * cos(lon), -sin(lat) * sin(lon), cos(lat))
	var east := Vector3(-sin(lon), cos(lon), 0.0)
	var from := CesiumGeoreference.lla_to_ecef(LATITUDE, LONGITUDE, 600.0)
	var rate := VapourAir.GRAVITY * sqrt(g * g - 1.0) / speed
	var bank := acos(1.0 / g)
	var spatial := func(t: float) -> Dictionary:
		var a := rate * t
		var ahead := north * cos(a) + east * sin(a)
		var to_side := east * cos(a) - north * sin(a)
		var p := north * speed * t if rate == 0.0 else (east * (1.0 - cos(a)) + north * sin(a)) * speed / rate
		var top := up * cos(bank) + to_side * sin(bank)
		var o := SenDeadReckoner.euler_from_quat(Basis(ahead, ahead.cross(top), -top).get_rotation_quaternion())
		return {"key": 1, "type": "", "value": {"isFrozen": false,
			"worldLocation": {"x": from[0] + p.x, "y": from[1] + p.y, "z": from[2] + p.z},
			"orientation": {"psi": o.x, "theta": o.y, "phi": o.z},
			"velocityVector": {"xVelocity": ahead.x * speed, "yVelocity": ahead.y * speed, "zVelocity": ahead.z * speed}}}
	var aircraft := SenRprPhysicalV20.AircraftBase.new(called)
	aircraft.publish(BUS, {"entityType": type, "alternateEntityType": type, "spatial": spatial.call(0.0),
		"entityIdentifier": {"federateIdentifier": {"siteID": 1, "applicationID": 1}, "entityNumber": _next_number}})
	_next_number += 1
	if not await until(func(): return manager.find_entity(called) != null):
		check(false, "%s shown" % called)
		return null
	var begun := Time.get_ticks_usec()
	var told := 0.0
	while true:
		await process_frame
		var t := (Time.get_ticks_usec() - begun) * 1e-6
		if t > 1.2:
			break
		if t - told > 0.04:
			told = t
			aircraft.spatial = spatial.call(t)
	return manager.find_entity(called).effects.get_vapour()
