extends SceneTree
## Windowed test of the decoy flares (FlareEffect on rpr.Expendables), against a Sen replay:
##   tests\replay_a400.bat   (in another window), then
##   godot --path project -s res://tests/test_flares.gd --resolution 1280x720 -- <screenshot dir> [utc] [timeout s]
## Chases the first aircraft until expendables appear, then holds the camera beside the first
## flare, looking at the flares, and saves views at fixed delays after the first one. Checks that
## each expendable gets a FlareEffect with a core, a light and a trail of puffs, and prints when
## they appear and go away.

const SHOT_DELAYS := [0.3, 0.8, 1.5, 2.5, 4.0, 6.0, 9.0, 13.0]

var _failures := 0
var _added := {} # entity name -> time (s)


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  ", "ok  " if ok else "FAIL", " ", what)
	if not ok:
		_failures += 1


func _now() -> float:
	return Time.get_ticks_msec() * 0.001


func run() -> void:
	var args := OS.get_cmdline_user_args()
	var shots := args[0] if args.size() >= 1 else ""
	var main: Node = load("res://main.tscn").instantiate()
	var clock = main.get_node("CelestialClock")
	if args.size() >= 2:
		clock.start_utc = args[1]
	var timeout := float(args[2]) if args.size() >= 3 else 900.0
	clock.paused = true
	main.get_node("DebugPanel").start_visible = false
	root.add_child(main)
	var cam: GeoCamera = main.get_node("GeoCamera")
	cam.fly_controls = false
	var manager: BaseEntityManager = main.get_node("BaseEntityManager")
	manager.verbose = false
	manager.entity_added.connect(func(e: SenEntity):
		_added[e.name] = _now()
		if e.is_sen_class("rpr.Expendables"):
			print("  + %s at %.1f s, entityType %s, visual %s" % [e.name, _now(), e.sen_object.get_property("entityType"), e.visual]))
	manager.entity_removed.connect(func(e: SenEntity):
		print("  - %s after %.1f s" % [e.name, _now() - float(_added.get(e.name, _now()))]))
	if shots != "":
		DirAccess.make_dir_recursive_absolute(shots)
	var ls := main.get_node_or_null("LoadingScreen")

	print("== waiting for expendables")
	var start := _now()
	var flares: Array = []
	while _now() - start < timeout:
		await process_frame
		if ls:
			ls.visible = false
		flares = manager.get_entities("rpr.Expendables").filter(func(e): return e.has_spatial)
		if not flares.is_empty():
			break
		var aircraft := manager.get_entities("rpr.Aircraft").filter(func(e): return e.has_spatial)
		if not aircraft.is_empty():
			_chase(cam, aircraft[0])
	check(not flares.is_empty(), "expendables appeared (%.0f s)" % (_now() - start))
	if flares.is_empty():
		_finish()
		return

	# Hold the camera beside the first flare, across the aircraft's track
	var first: SenEntity = flares[0]
	var t0 := _now()
	var aircraft := manager.get_entities("rpr.Aircraft")
	var side := Vector3(1.0, 0.0, 0.0)
	var lla := first.get_lla()
	var enu := _enu(lla[0], lla[1])
	if not aircraft.is_empty():
		var fwd: Vector3 = aircraft[0].body_axes_ecef()[0]
		var fe := Vector2(fwd.dot(enu[0]), fwd.dot(enu[1]))
		if fe.is_finite() and fe.length() > 0.01:
			fe = fe.normalized()
			side = Vector3(fe.y, -fe.x, 0.0) # right of the track, ENU
	var e := side.x * 300.0
	var n := side.y * 300.0
	cam.set_lla(lla[0] + n / 111000.0, lla[1] + e / (111000.0 * cos(deg_to_rad(lla[0]))), lla[2] + 40.0)
	_look_at(cam, first.ecef)

	print("== flares")
	var shot := 0
	while shot < SHOT_DELAYS.size() and _now() - t0 < 30.0:
		await process_frame
		flares = manager.get_entities("rpr.Expendables").filter(func(e): return e.has_spatial)
		if not flares.is_empty():
			_look_at(cam, _centroid(flares))
		if _now() - t0 >= SHOT_DELAYS[shot]:
			if shot == 2:
				_check_flares(manager)
			if shots != "":
				var path := shots.path_join("flares_%02d_%.1fs.png" % [shot, SHOT_DELAYS[shot]])
				root.get_texture().get_image().save_png(path)
				print("  saved ", path)
			shot += 1
	_finish()


func _check_flares(manager: BaseEntityManager) -> void:
	var flares := manager.get_entities("rpr.Expendables")
	check(not flares.is_empty(), "%d expendables" % flares.size())
	for f in flares:
		var fx := f.visual as FlareEffect
		check(fx != null, "%s shown as a FlareEffect" % f.name)
		if fx == null:
			continue
		var core := fx.get_node("Core") as MeshInstance3D
		var light := fx.get_node("Light") as OmniLight3D
		var trail := fx.get_node("Trail") as MultiMeshInstance3D
		check(core.visible and light.visible and light.light_energy > 0.0,
				"%s burning (light %.1f, range %.0f m)" % [f.name, light.light_energy, light.omni_range])
		check(trail.visible, "%s has a trail" % f.name)
		return # one is enough


func _finish() -> void:
	print("== %s" % ("PASS" if _failures == 0 else "%d FAILURES" % _failures))
	quit(1 if _failures > 0 else 0)


## Camera 250 m behind-left of the entity and 60 m above, looking at it.
func _chase(cam: GeoCamera, entity: SenEntity) -> void:
	var lla := entity.get_lla()
	var enu := _enu(lla[0], lla[1])
	var fwd: Vector3 = entity.body_axes_ecef()[0]
	var f := Vector2(fwd.dot(enu[0]), fwd.dot(enu[1]))
	f = f.normalized() if f.length() > 0.01 else Vector2(0.0, 1.0)
	var offset := -f * 250.0 + Vector2(-f.y, f.x) * 80.0 # behind, to the left (e, n)
	cam.set_lla(lla[0] + offset.y / 111000.0, lla[1] + offset.x / (111000.0 * cos(deg_to_rad(lla[0]))), lla[2] + 60.0)
	_look_at(cam, entity.ecef)


func _look_at(cam: GeoCamera, target: PackedFloat64Array) -> void:
	if not (is_finite(target[0]) and is_finite(target[1]) and is_finite(target[2])):
		return
	var from := CesiumGeoreference.lla_to_ecef(cam.latitude, cam.longitude, cam.height)
	var d := Vector3(target[0] - from[0], target[1] - from[1], target[2] - from[2])
	var enu := _enu(cam.latitude, cam.longitude)
	var e := d.dot(enu[0])
	var n := d.dot(enu[1])
	var u := d.dot(enu[2])
	cam.set_view(rad_to_deg(atan2(e, n)), rad_to_deg(atan2(u, Vector2(e, n).length())))


func _centroid(entities: Array) -> PackedFloat64Array:
	var c := PackedFloat64Array([0.0, 0.0, 0.0])
	for ent in entities:
		for i in 3:
			c[i] += ent.ecef[i] / entities.size()
	return c


## East, north, up unit vectors (ECEF) at a latitude and longitude (degrees).
func _enu(lat_deg: float, lon_deg: float) -> Array[Vector3]:
	var lat := deg_to_rad(lat_deg)
	var lon := deg_to_rad(lon_deg)
	return [
		Vector3(-sin(lon), cos(lon), 0.0),
		Vector3(-sin(lat) * cos(lon), -sin(lat) * sin(lon), cos(lat)),
		Vector3(cos(lat) * cos(lon), cos(lat) * sin(lon), sin(lat)),
	]
