extends SceneTree
## IR screenshots on Iris' own scene (main.tscn with its tileset), the iris_ir module on the free-fly camera:
##   godot --path project -s res://tests/probe_ir_iris.gd --resolution 1280x720 -- <dir> [utc=..] [heading=..]
##       [pitch=..] [height=..] [lat=..] [lon=..] [profiles=a,b] [hours=h1,h2,..] [off=<stage>,..] [views] [keepfov]
## Saves off.png (plain camera), then <profile>_<hour>.png per profile and hour of the day (UTC, the date of
## `utc`), with `views` also the temperature and emissivity views; prints the sensor's status for each.

func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var args := OS.get_cmdline_user_args()
	var dir := args[0] if not args.is_empty() else OS.get_user_data_dir()
	var o := {}
	for a in args:
		var p := a.split("=", true, 1)
		o[p[0]] = p[1] if p.size() > 1 else ""
	DirAccess.make_dir_recursive_absolute(dir)
	var main: Node = load("res://main.tscn").instantiate()
	var clock = main.get_node("CelestialClock")
	var utc: String = o.get("utc", "2026-12-15T13:00:00Z")
	clock.start_utc = utc
	clock.paused = true
	main.get_node("DebugPanel").start_visible = false
	var cam = main.get_node("GeoCamera")
	cam.heading = float(o.get("heading", "75"))
	cam.pitch = float(o.get("pitch", "-12"))
	cam.height = float(o.get("height", "250"))
	if o.has("lat"):
		cam.latitude = float(o.lat)
	if o.has("lon"):
		cam.longitude = float(o.lon)
	root.add_child(main)
	var ts: Node = main.get_node("CesiumGeoreference/LocalTileset")
	await _settle(ts, 120000)
	var ls := main.get_node_or_null("LoadingScreen")
	if ls:
		ls.visible = false
	for i in 30:
		await process_frame
	await _shot(dir, "off")
	var plain_ms := await _frame_ms()
	var sensor := IRSensor.new()
	sensor.camera = cam
	sensor.use_profile_fov = not o.has("keepfov") # keepfov: the plain camera's field of view, to compare
	main.add_child(sensor)
	if o.has("off"):
		for stage in str(o.off).split(","):
			sensor.set_stage(stage, false)
	var profiles: PackedStringArray = str(o.get("profiles", "lwir_uncooled_640,mwir_cooled_640")).split(",")
	var hours: PackedStringArray = str(o.get("hours", "13")).split(",")
	var date := utc.substr(0, 10)
	sensor.enable()
	for hour in hours:
		clock.set_utc("%sT%02d:00:00Z" % [date, int(hour)])
		# The thermal model spins up for the new time (a worker thread), the twins are made
		var scene := sensor.scene
		var t0 := Time.get_ticks_msec()
		while Time.get_ticks_msec() - t0 < 30000:
			await process_frame
			var st := scene.get_status()
			if int(st.queued) == 0 and absf(float(st.get("model_state_time", 0.0)) - clock.unix_time) < 5.0:
				break
		for p in profiles:
			sensor.load_profile(p)
			for i in 90:
				await process_frame
			await _shot(dir, "%s_%02d" % [p, int(hour)])
			_print_status(p, hour, sensor.get_status())
			print("   frame: plain camera %.2f ms, IR camera %.2f ms" % [plain_ms, await _frame_ms()])
			if o.has("views"):
				sensor.view = IRSensor.View.TEMPERATURE
				for i in 10:
					await process_frame
				await _shot(dir, "%s_%02d_temperature" % [p, int(hour)])
				sensor.view = IRSensor.View.EMISSIVITY
				for i in 10:
					await process_frame
				await _shot(dir, "%s_%02d_emissivity" % [p, int(hour)])
				sensor.view = IRSensor.View.SENSOR
	sensor.disable()
	for i in 5:
		await process_frame
	await _shot(dir, "restored")
	quit()


func _print_status(p: String, hour: String, st: Dictionary) -> void:
	print("IR %s %sh: air %.1f C, twins %d (queued %d), model %.0f ms, gpu %.2f ms, AGC span %s C, nuc %d" % [
		p, hour, float(st.get("air_c", 0.0)), int(st.get("twins_made", 0)), int(st.get("queued", 0)),
		float(st.get("model_ms", 0.0)), float(st.get("gpu_ms", 0.0)), st.get("agc_span_c", "?"),
		int(st.get("nuc_count", 0))])


## Mean frame time (ms) over 120 frames
func _frame_ms() -> float:
	var t0 := Time.get_ticks_usec()
	for i in 120:
		await process_frame
	return (Time.get_ticks_usec() - t0) / 120.0 / 1000.0


func _settle(ts: Node, max_ms: int) -> void:
	var start := Time.get_ticks_msec()
	var quiet := 0
	while quiet <= 60 and Time.get_ticks_msec() - start < max_ms:
		await process_frame
		var st: Dictionary = ts.call(&"get_frame_stats")
		quiet = quiet + 1 if int(st.get("load_queue", 0)) == 0 and int(st.get("tiles_created", 0)) == 0 else 0


func _shot(dir: String, shot_name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(dir.path_join(shot_name + ".png"))
