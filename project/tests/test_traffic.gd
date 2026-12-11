extends SceneTree
## Headless test of road traffic (godot_twin's optional twin_traffic module, IrisTraffic):
##   godot --headless --path project -s res://tests/test_traffic.gd
##
## Uses the module's test town (submodules/godot_twin/traffic/tests/fixture: a 5 x 5 street grid at 40 N 3 W) and
## checks:
##   - IrisTraffic: density presets and numbers from the configuration (strings, as Sen's YAML loader gives them);
##   - the network is built from the tileset and SUMO runs: cars and pedestrians appear, about the density asked;
##   - every agent drawn is inside the circle and on the ground;
##   - lowering the density lowers the target; draw distances cull per camera, and with N cameras (a second one in a
##     SubViewport) agents near any of them are drawn.
## Without the module (not built: project/addons/twin_traffic missing) the test is skipped, unless
## IRIS_REQUIRE_TRAFFIC=1 (CI builds it).

const LAT := 40.0
const LON := -3.0
const RADIUS := 500.0
const TIMEOUT := 60.0
const FIXTURE := "../submodules/godot_twin/traffic/tests/fixture/tileset.json"

var _failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  ", "ok  " if ok else "FAIL", " ", what)
	if not ok:
		_failures += 1


func run() -> void:
	print("== Traffic")
	if not ClassDB.class_exists(&"TrafficSimulation"):
		var required := OS.get_environment("IRIS_REQUIRE_TRAFFIC") == "1"
		print("  ", "FAIL" if required else "skip", " the twin_traffic module is not installed (addons/twin_traffic)")
		quit(1 if required else 0)
		return

	# IrisTraffic: the configuration section
	var t: Node = ClassDB.instantiate(&"TrafficSimulation")
	IrisTraffic.configure(t, {"density": "mid", "latitude": "40", "longitude": "-3", "radius": "500"})
	check(is_equal_approx(t.car_density, 6.0) and is_equal_approx(t.pedestrian_density, 10.0), "density mid: 6 cars, 10 people per km")
	IrisTraffic.configure(t, {"density": "HIGH"})
	check(is_equal_approx(t.car_density, 12.0), "density high: 12 cars per km (%s)" % t.car_density)
	IrisTraffic.configure(t, {"density": "low", "carDensity": "4.5", "maxCars": "50"})
	check(is_equal_approx(t.car_density, 4.5) and is_equal_approx(t.pedestrian_density, 5.0) and t.max_cars == 50,
			"carDensity and maxCars override the preset")
	check(t.get_areas()[0].radius == 500.0 and t.get_areas()[0].latitude == 40.0, "area from strings")
	t.free()
	var georef0 := Node.new()
	check(IrisTraffic.attach(georef0, {"enabled": "false"}, "x") == null, "enabled: false adds nothing")
	georef0.free()

	# The test town
	var fixture := ProjectSettings.globalize_path("res://").path_join(FIXTURE).simplify_path()
	if not FileAccess.file_exists(fixture):
		check(false, "the test town is at " + fixture)
		quit(1)
		return
	var world := Node3D.new()
	root.add_child(world)
	var georef := CesiumGeoreference.new()
	world.add_child(georef)
	georef.set_origin_lla(LAT, LON, 0.0)
	var camera := Camera3D.new()
	world.add_child(camera)
	camera.current = true
	camera.position = Vector3(0, 50, 0)

	var cache := ProjectSettings.globalize_path("user://test_traffic")
	var traffic: Node = ClassDB.instantiate(&"TrafficSimulation")
	traffic.set("tileset_path", fixture)
	traffic.set("cache_dir", cache)
	traffic.set("draw_distance_cars", 5000.0)
	traffic.set("draw_distance_pedestrians", 5000.0)
	traffic.call(&"set_area", LAT, LON, RADIUS)
	world.add_child(traffic)
	traffic.set("georeference", traffic.get_path_to(georef))
	var ready_stats := {}
	traffic.connect(&"network_ready", func(stats: Dictionary) -> void: ready_stats.merge(stats))
	traffic.set("enabled", true)

	var s: Dictionary = await wait_for(traffic, func(st: Dictionary) -> bool:
		return st.get("drawn_cars", 0) > 0 and st.get("drawn_pedestrians", 0) > 0 \
				and st.get("cars", 0) >= st.get("target_cars", 1) * 0.8)
	check(s.get("state") == "running", "running (%s)" % s)
	check(not ready_stats.is_empty() and ready_stats.get("edges", 0) > 20, "network built: %s" % ready_stats)
	# 15.4 lane km at 6 per km, 13.6 km of walkways at 10 per km
	check(s.get("target_cars", 0) > 60 and s.get("target_cars", 0) < 130, "car target ~6 per lane km (%s)" % s.get("target_cars"))
	check(s.get("target_pedestrians", 0) > 90 and s.get("target_pedestrians", 0) < 180, "pedestrian target ~10 per km (%s)" % s.get("target_pedestrians"))
	check(s.get("drawn_cars", 0) > 0, "cars drawn (%d of %d)" % [s.get("drawn_cars", 0), s.get("cars", 0)])
	check(s.get("drawn_pedestrians", 0) > 0, "pedestrians drawn (%d of %d)" % [s.get("drawn_pedestrians", 0), s.get("pedestrians", 0)])
	check(s.get("outside", 1) == 0, "no agent left the circle (engine)")

	# Everything drawn: inside the circle, on the ground (the engine frame is the local tangent plane at the origin)
	var cars := instances(traffic, "Cars_")
	var people := instances(traffic, "Pedestrians")
	var worst_r := 0.0
	var worst_h := 0.0
	for xf in cars:
		worst_r = maxf(worst_r, Vector2(xf.origin.x, xf.origin.z).length())
		worst_h = maxf(worst_h, absf(xf.origin.y))
	check(cars.size() > 0, "car instances (%d)" % cars.size())
	check(worst_r <= RADIUS + 1.0, "cars inside the circle (farthest %.1f m)" % worst_r)
	check(worst_h < 1.0, "cars on the ground (worst %.2f m)" % worst_h)
	var upright := true
	for xf in cars:
		upright = upright and xf.basis.y.normalized().dot(Vector3.UP) > 0.95
	check(upright, "cars upright")
	worst_r = 0.0
	for xf in people:
		worst_r = maxf(worst_r, Vector2(xf.origin.x, xf.origin.z).length())
	check(people.size() > 0 and worst_r <= RADIUS + 1.0, "pedestrians inside the circle (%d, farthest %.1f m)" % [people.size(), worst_r])

	# Moving: the same cars a second later are elsewhere
	var before := cars
	await wait_seconds(1.5)
	var after := instances(traffic, "Cars_")
	var moved := 0
	for xf in after:
		var nearest := INF
		for b in before:
			nearest = minf(nearest, xf.origin.distance_to(b.origin))
		if nearest > 0.5:
			moved += 1
	check(moved > 0, "cars move (%d of %d)" % [moved, after.size()])

	# N cameras: culling to 120 m around each camera that renders
	traffic.set("draw_distance_cars", 120.0)
	traffic.set("draw_distance_pedestrians", 120.0)
	camera.position = Vector3(-300, 20, 0)
	camera.add_to_group(&"geo_cameras")
	await wait_seconds(0.3)
	var one := instances(traffic, "Cars_") + instances(traffic, "Pedestrians")
	var near_one := true
	for xf in one:
		near_one = near_one and xf.origin.distance_to(camera.position) <= 121.0
	check(near_one, "one camera: only agents within 120 m drawn (%d)" % one.size())
	var sub := SubViewport.new()
	sub.size = Vector2i(64, 64)
	sub.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	world.add_child(sub)
	var camera2 := Camera3D.new()
	sub.add_child(camera2)
	camera2.current = true
	camera2.position = Vector3(300, 20, 0)
	camera2.add_to_group(&"geo_cameras")
	await wait_seconds(0.3)
	var two := instances(traffic, "Cars_") + instances(traffic, "Pedestrians")
	var at_second := 0
	var near_any := true
	for xf in two:
		var d1: float = xf.origin.distance_to(camera.position)
		var d2: float = xf.origin.distance_to(camera2.position)
		near_any = near_any and minf(d1, d2) <= 121.0
		if d2 <= 121.0:
			at_second += 1
	check(near_any and at_second > 0, "two cameras: agents near either drawn (%d, %d near the second)" % [two.size(), at_second])
	sub.render_target_update_mode = SubViewport.UPDATE_DISABLED
	await wait_seconds(0.3)
	var off := 0
	for xf in instances(traffic, "Cars_") + instances(traffic, "Pedestrians"):
		if xf.origin.distance_to(camera2.position) <= 121.0 and xf.origin.distance_to(camera.position) > 121.0:
			off += 1
	check(off == 0, "a SubViewport that does not render does not count (%d)" % off)

	# Density down
	traffic.set("car_density", 2.0)
	await wait_seconds(0.5)
	var low: Dictionary = traffic.call(&"get_status")
	check(low.get("target_cars", 999) < s.get("target_cars", 0) / 2, "lower density, lower target (%s)" % low.get("target_cars"))

	# Built once: a second simulation of the same area uses the cache
	traffic.set("enabled", false)
	ready_stats.clear()
	traffic.set("enabled", true)
	await wait_for(traffic, func(st: Dictionary) -> bool: return st.get("state") == "running")
	check(ready_stats.get("cached", false), "the second build comes from the cache")

	traffic.set("enabled", false)
	world.queue_free()
	await process_frame
	print("traffic: ", "all passed" if _failures == 0 else "%d FAILED" % _failures)
	quit(0 if _failures == 0 else 1)


## What the module drew this frame (engine frame): "Cars_" or "Pedestrians". Read from the module, not from its
## MultiMeshes: the headless renderer keeps no MultiMesh data. The MultiMeshes are checked to hold as many instances.
func instances(traffic: Node, prefix: String) -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	out.assign(traffic.call(&"get_drawn_transforms", prefix == "Pedestrians"))
	var visible := 0
	for child in traffic.get_children(true):
		if child is MultiMeshInstance3D and child.name.begins_with(prefix) and child.multimesh != null:
			visible += child.multimesh.visible_instance_count
	if visible != out.size():
		check(false, "%s: %d instances visible, %d drawn" % [prefix, visible, out.size()])
	return out


func wait_for(traffic: Node, done: Callable) -> Dictionary:
	var start := Time.get_ticks_msec()
	var st: Dictionary = traffic.call(&"get_status")
	while (Time.get_ticks_msec() - start) / 1000.0 < TIMEOUT:
		st = traffic.call(&"get_status")
		if st.get("state") == "failed" or done.call(st):
			break
		await process_frame
	return st


func wait_seconds(seconds: float) -> void:
	var end := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < end:
		await process_frame
