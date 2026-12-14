extends SceneTree
## EO screenshots on Iris' own scene (main.tscn with its tileset):
##   godot --path project -s res://tests/probe_eo_iris.gd --resolution 1920x1080 -- <dir> [utc=..] [heading=..]
##       [pitch=..] [height=..] [lat=..] [lon=..] [profile=<name>] [zoom=<x>] [off=<stage>,..] [crop]
## Saves off.png (plain camera) and eo.png (EO camera), and with `crop` 3x crops of the centre of both.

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
	clock.start_utc = o.get("utc", "2026-06-15T06:30:00Z")
	clock.paused = true
	main.get_node("DebugPanel").start_visible = false
	var cam = main.get_node("GeoCamera")
	cam.heading = float(o.get("heading", "75"))
	cam.pitch = float(o.get("pitch", "-6"))
	cam.height = float(o.get("height", "250"))
	if o.has("lat"):
		cam.latitude = float(o.lat)
	if o.has("lon"):
		cam.longitude = float(o.lon)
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
	for i in 60:
		await process_frame
	await _shot(dir, "off", o.has("crop"))
	var eo := IrisEo.find(self)
	var s: Node = eo.set_eo(cam, true)
	if o.has("profile"):
		s.call(&"load_profile", o.profile)
	if o.has("off"):
		for stage in str(o.off).split(","):
			s.call(&"set_stage", stage, false)
	if o.has("zoom"):
		s.call(&"set_zoom", float(o.zoom))
	var end := Time.get_ticks_msec() + 3000
	while Time.get_ticks_msec() < end:
		await process_frame
	await _shot(dir, "eo", o.has("crop"))
	var st: Dictionary = s.call(&"get_status")
	print("EO: 1/%d s %+.1f dB  sun %.2f  level %.2f  gpu %.2f ms  fov %s" % [roundi(1.0 / maxf(st.exposure_time_s, 1e-6)),
			st.gain_db, st.sun_visibility, st.mean_level, st.gpu_ms, st.fov_deg])
	quit()


func _shot(dir: String, shot_name: String, crop: bool) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	img.save_png(dir.path_join(shot_name + ".png"))
	if crop:
		var w := img.get_width() / 3
		var h := img.get_height() / 3
		var c := img.get_region(Rect2i(w, h, w, h))
		c.resize(w * 3, h * 3, Image.INTERPOLATE_NEAREST)
		c.save_png(dir.path_join(shot_name + "_crop.png"))
