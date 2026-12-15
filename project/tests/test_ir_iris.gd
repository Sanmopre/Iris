extends SceneTree
## The IR camera on Iris' scene (main.tscn): IrisIr switches the free-fly camera to IR, mouse-wheel zooming in
## and out while tiles stream (they are freed while their twins wait in the queue: this used to stop the game
## with "Trying to assign invalid previously freed instance"), then back to the plain camera.
##   godot --path project -s res://tests/test_ir_iris.gd --resolution 1280x720
## Script errors are printed by the engine; the run also fails when the twin queue does not drain.

var _failures := 0


func check(ok: bool, what: String) -> void:
	print("  ", "ok  " if ok else "FAIL", " ", what)
	if not ok:
		_failures += 1


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var main: Node = load("res://main.tscn").instantiate()
	var clock = main.get_node("CelestialClock")
	clock.start_utc = "2026-12-15T13:00:00Z"
	clock.paused = true
	main.get_node("DebugPanel").start_visible = false
	var cam = main.get_node("GeoCamera")
	cam.pitch = -12.0
	cam.height = 250.0
	root.add_child(main)
	var ts: Node = main.get_node("CesiumGeoreference/LocalTileset")
	var start := Time.get_ticks_msec()
	var quiet := 0
	while quiet <= 60 and Time.get_ticks_msec() - start < 120000:
		await process_frame
		var st: Dictionary = ts.call(&"get_frame_stats")
		quiet = quiet + 1 if int(st.get("load_queue", 0)) == 0 and int(st.get("tiles_created", 0)) == 0 else 0
	var ls := main.get_node_or_null("LoadingScreen")
	if ls:
		ls.visible = false
	var ir := IrisIr.find(self)
	check(ir != null and IrisIr.available(), "IrisIr in the scene, module installed")
	var sensor: Node = ir.set_ir(cam, true)
	check(sensor != null and sensor.call(&"is_enabled"), "free-fly camera in IR")
	for i in 30:
		await process_frame
	# The wheel, as the user does it: in to the narrowest field and out again, three times
	var centre := Vector2(640, 360)
	for round_trip in 3:
		for direction in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			for step in 25:
				var e := InputEventMouseButton.new()
				e.button_index = direction
				e.pressed = true
				e.position = centre
				e.global_position = centre
				Input.parse_input_event(e)
				await process_frame
				await process_frame
	var zoomed: float = float(sensor.get(&"zoom"))
	print("  sensor zoom after the wheel: %.2f (camera %.2f)" % [zoomed, float(cam.get(&"zoom"))])
	var scene: Node = sensor.get(&"scene")
	var t0 := Time.get_ticks_msec()
	while int(scene.call(&"get_status").queued) > 0 and Time.get_ticks_msec() - t0 < 30000:
		await process_frame
	var st: Dictionary = scene.call(&"get_status")
	check(int(st.queued) == 0, "twin queue drained (%d twins made)" % int(st.twins_made))
	ir.set_ir(cam, false)
	for i in 5:
		await process_frame
	check(not sensor.call(&"is_enabled") and cam.compositor == null, "plain camera again")
	print("%s: %d failure(s)" % ["PASSED" if _failures == 0 else "FAILED", _failures])
	quit(1 if _failures > 0 else 0)
