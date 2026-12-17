extends SceneTree
## Windowed test of the fake infrared (Infrared + ThermalEffect) on the formation over Madrid:
##   godot --path project -s res://tests/test_infrared.gd --resolution 1600x900 -- [shots=<dir>] [replay=<recording>]
## Loads scenarios/formation_madrid.tscn, waits for the tiles (and the aircraft, with replay=), then makes the
## free-fly camera and the first chase camera thermal and checks: heat markers exist and only thermal cameras
## draw them, the thermal image is grey (no colour left) and differs from the visible one, white hot vs black
## hot invert, night is not the same as day, restore() brings the visible image back. With shots=, saves
## visible / ir_day / ir_black_hot / ir_night screenshots.

var _failures := 0
var _replay_pid := -1


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  ", "ok  " if ok else "FAIL", " ", what)
	if not ok:
		_failures += 1


func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


func run() -> void:
	var options := {}
	for arg in OS.get_cmdline_user_args():
		var parts := arg.split("=", true, 1)
		options[parts[0]] = parts[1] if parts.size() > 1 else ""
	var shots: String = options.get("shots", "")
	if shots != "":
		DirAccess.make_dir_recursive_absolute(shots)

	var main: Node = load("res://scenarios/formation_madrid.tscn").instantiate()
	var clock = main.get_node("CelestialClock")
	clock.paused = true
	main.get_node("DebugPanel").start_visible = false
	root.add_child(main)
	var manager: BaseEntityManager = main.get_node("BaseEntityManager")
	manager.verbose = false
	var infrared: Infrared = main.get_node("Infrared")
	var cam: GeoCamera = main.get_node("GeoCamera")
	var ts: Cesium3DTileset = main.get_node("CesiumGeoreference/LocalTileset")

	print("== loading tiles")
	var start := _now()
	var quiet := 0
	while quiet <= 60 and _now() - start < 120.0:
		await process_frame
		var st: Dictionary = ts.get_frame_stats()
		quiet = quiet + 1 if int(st.get("load_queue", 0)) == 0 and int(st.get("tiles_created", 0)) == 0 else 0
	var ls := main.get_node_or_null("LoadingScreen")
	if ls:
		ls.visible = false

	var views: EntityViews = main.get_node_or_null("EntityViews")
	var chase: GeoViewCamera = null
	if options.has("replay"):
		_start_replay(options["replay"])
		print("== waiting for aircraft")
		start = _now()
		while _now() - start < 90.0:
			await process_frame
			if manager.get_entities("rpr.Aircraft").filter(func(e): return e.has_spatial).size() >= 3:
				break
		for i in 90:
			await process_frame
		var aircraft := manager.get_entities("rpr.Aircraft")
		check(aircraft.size() >= 1, "%d aircraft" % aircraft.size())
		check(aircraft.all(func(e): return e.has_node(^"Heat")), "every aircraft has heat markers")
		if not aircraft.is_empty():
			var heat: Node = aircraft[0].get_node_or_null(^"Heat")
			check(heat != null and heat.get_child_count() >= 3, "aircraft: skin, engine and plume")
		if views != null and not views.get_cameras().is_empty():
			chase = views.get_cameras()[0]

	print("== visible")
	check(cam.cull_mask & Infrared.LAYER == 0, "visible camera does not draw heat markers")
	var visible := await _shot(shots, "visible")

	print("== thermal, day")
	var effect := infrared.make_thermal(cam)
	if chase != null:
		infrared.make_thermal(chase)
	check(cam.cull_mask & Infrared.LAYER != 0, "thermal camera draws heat markers")
	check(cam.cull_mask & Infrared.ANNOTATION_LAYER == 0, "thermal camera hides labels")
	check(effect.daylight > 0.5, "daylight at 10:00 UTC (%.2f)" % effect.daylight)
	var day := await _shot(shots, "ir_day")
	var stats_day := _stats(day)
	print("  day: mean %.3f, spread %.3f, chroma %.4f" % [stats_day.mean, stats_day.spread, stats_day.chroma])
	check(stats_day.chroma < 0.02, "thermal image is grey")
	check(stats_day.spread > 0.05, "thermal image has contrast")
	check(_difference(day, visible) > 0.03, "thermal differs from visible")

	print("== black hot")
	effect.black_hot = true
	var black := await _shot(shots, "ir_black_hot")
	var stats_black := _stats(black)
	check(absf(stats_black.mean - (1.0 - stats_day.mean)) < 0.25 and _difference(black, day) > 0.1,
			"black hot inverts (mean %.3f vs %.3f)" % [stats_black.mean, stats_day.mean])
	effect.black_hot = false

	print("== thermal, night")
	clock.start_utc = "2026-06-15T23:30:00Z"
	for i in 10:
		await process_frame
	check(effect.daylight < 0.05, "no daylight at night (%.2f)" % effect.daylight)
	var night := await _shot(shots, "ir_night")
	var stats_night := _stats(night)
	print("  night: mean %.3f, spread %.3f" % [stats_night.mean, stats_night.spread])
	check(stats_night.spread > 0.03 and _difference(night, day) > 0.02, "night has its own contrast")

	print("== restore")
	clock.start_utc = "2026-06-15T10:00:00Z"
	infrared.restore(cam)
	check(cam.cull_mask & Infrared.LAYER == 0 and cam.compositor == null, "restored camera is visible again")
	for i in 30:
		await process_frame
	var back := await _shot("", "")
	check(_stats(back).chroma > stats_day.chroma, "visible again has colour")
	_finish()


func _shot(dir: String, name: String) -> Image:
	for i in 12:
		await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	if dir != "":
		image.save_png(dir.path_join(name + ".png"))
	return image


## Mean luminance, its 5-95 % spread, and mean chroma (max - min channel), on a grid of samples.
func _stats(image: Image) -> Dictionary:
	var values := PackedFloat32Array()
	var chroma := 0.0
	for y in range(4, int(image.get_height() * 0.62), 16): # the main view, above the chase views
		for x in range(4, image.get_width(), 16):
			var c := image.get_pixel(x, y)
			values.append(c.get_luminance())
			chroma += maxf(c.r, maxf(c.g, c.b)) - minf(c.r, minf(c.g, c.b))
	values.sort()
	var mean := 0.0
	for v in values:
		mean += v
	var n := values.size()
	return {"mean": mean / n, "spread": values[int(n * 0.95)] - values[int(n * 0.05)], "chroma": chroma / n}


func _difference(a: Image, b: Image) -> float:
	var total := 0.0
	var n := 0
	for y in range(4, int(a.get_height() * 0.62), 16):
		for x in range(4, a.get_width(), 16):
			total += absf(a.get_pixel(x, y).get_luminance() - b.get_pixel(x, y).get_luminance())
			n += 1
	return total / n


func _start_replay(recording: String) -> void:
	var bat := ProjectSettings.globalize_path("res://").path_join("../tests/replay_a400.bat").simplify_path()
	_replay_pid = OS.create_process("cmd.exe", ["/c", bat.replace("/", "\\"), recording.replace("/", "\\")])
	print("  replay started: %s (pid %d)" % [recording, _replay_pid])


func _finish() -> void:
	if _replay_pid > 0:
		OS.execute("taskkill", ["/F", "/T", "/PID", str(_replay_pid)])
	print("== %s" % ("PASS" if _failures == 0 else "%d FAILURES" % _failures))
	quit(1 if _failures > 0 else 0)
