extends SceneTree
## Test of the GeoCamera terrain floor and ground speed on main.tscn (needs the local tileset):
##   godot --path project -s res://tests/test_camera_terrain.gd --resolution 1280x720
## Waits for tiles under the start view, then: the terrain under the camera is found, the fly
## speed is lower near the ground, a camera put below the terrain is lifted to clearance, and
## flying down (Q) stops at the surface.

var _failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  ", "ok  " if ok else "FAIL", " ", what)
	if not ok:
		_failures += 1


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func run() -> void:
	var main: Node = load("res://main.tscn").instantiate()
	main.get_node("LoadingScreen").queue_free()
	main.get_node("QuitDialog").queue_free()
	root.add_child(main)
	var cam: GeoCamera = main.get_node("GeoCamera")

	var ground := NAN
	for i in 1200: # up to ~20 s for the first tiles
		await process_frame
		ground = cam.terrain_height
		if not is_nan(ground) and i > 120:
			break
	check(not is_nan(ground), "terrain under the camera: %.1f m (camera %.1f m)" % [ground, cam.height])
	if is_nan(ground):
		quit(1)
		return

	# Speed: 0.8 x height above the terrain, not above the ellipsoid
	cam.set_lla(cam.latitude, cam.longitude, ground + 5.0)
	await _frames(5)
	check(absf(cam.height_above_terrain() - 5.0) < 1.0, "5 m above the terrain: %.2f" % cam.height_above_terrain())

	# Below the terrain: lifted next frame
	cam.set_lla(cam.latitude, cam.longitude, ground - 50.0)
	await _frames(3)
	var floor_h := cam.terrain_height + cam.terrain_clearance
	check(cam.height >= floor_h - 0.01, "lifted from below the terrain: %.2f >= %.2f" % [cam.height, floor_h])

	# Holding Q (down) for a while stops at the surface
	cam.set_lla(cam.latitude, cam.longitude, ground + 20.0)
	await _frames(3)
	var q := InputEventKey.new()
	q.keycode = KEY_Q
	q.physical_keycode = KEY_Q
	q.pressed = true
	Input.parse_input_event(q)
	var lowest := INF
	for i in 240:
		await process_frame
		lowest = minf(lowest, cam.height - cam.terrain_height)
	q.pressed = false
	Input.parse_input_event(q)
	check(lowest >= cam.terrain_clearance - 0.5, "flying down stops above the terrain: lowest %.2f m" % lowest)

	# Off: no floor
	cam.terrain_floor = false
	cam.set_lla(cam.latitude, cam.longitude, cam.terrain_height - 30.0)
	await _frames(3)
	check(cam.height < cam.terrain_height, "terrain_floor off leaves the camera where it is")

	print("camera terrain: ", "PASS" if _failures == 0 else "%d FAILURES" % _failures)
	quit(1 if _failures > 0 else 0)
