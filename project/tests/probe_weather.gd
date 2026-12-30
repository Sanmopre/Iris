extends SceneTree
## Screenshot of the weather and lighting with chosen settings (visibility, fog, cloud layers, cloud shadows,
## night lights):
##   godot --path project -s res://tests/probe_weather.gd --resolution 1280x720 -- <out.png> <lat> <lon> <height>
##       <heading> <pitch> <utc> [Node.property=value ...]
## Node is a child of main.tscn (Atmosphere, VolumetricClouds, NightLights...); value is parsed with str_to_var
## (numbers, Vector2(...), true...). layer=<type>,<amount>,<base>,<top> adds a CloudLayer to VolumetricClouds
## (type and amount by index: CloudLayer.Type, CloudLayer.Amount). area={<property>: value ...} adds a WeatherArea to the
## Atmosphere ("clouds": [[type, amount, base, top], ...]). Waits for the tiles, lets the clouds settle, saves
## the window.
## approach=<m>[,<dy>[,<pitch>]] puts the camera <m> metres south of the street lamp nearest to it, <dy> metres above
## the lamp's light (default -2), looking north with <pitch> (default 0); move=<x>,<y>,<z>,<frames> then moves it by that step (m: right, up, forward) every frame and saves
## <out>_<i>.png every frames/4 frames (5 images), to see the lights in motion.

func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 7:
		printerr("usage: -- <out.png> <lat> <lon> <height> <heading> <pitch> <utc> [Node.property=value ...]")
		quit(2)
		return
	var main: Node = load("res://main.tscn").instantiate()
	var cam = main.get_node("GeoCamera")
	cam.latitude = float(args[1])
	cam.longitude = float(args[2])
	cam.height = float(args[3])
	cam.heading = float(args[4])
	cam.pitch = float(args[5])
	var clock = main.get_node("CelestialClock")
	clock.start_utc = args[6]
	clock.paused = true
	main.get_node("DebugPanel").start_visible = false
	for a in args.slice(7):
		if a.begins_with("layer="):
			var f := a.substr(6).split(",")
			var clouds = main.get_node("VolumetricClouds")
			clouds.extra_layers.append(CloudLayer.make(int(f[0]), int(f[1]), float(f[2]), float(f[3])))
			print("layer ", f)
			continue
		if a.begins_with("area="):
			var given: Dictionary = str_to_var(a.substr(5))
			var area := WeatherArea.new()
			for key in given:
				if key == "clouds":
					area.own_clouds = true
					for f in given.clouds:
						area.clouds.append(CloudLayer.make(int(f[0]), int(f[1]), float(f[2]), float(f[3])))
				else:
					area.set(key, given[key])
			main.get_node("Atmosphere").areas.append(area)
			print("area ", given)
			continue
		var eq := a.find("=")
		var dot := a.find(".")
		if eq < 0 or dot < 0 or dot > eq:
			printerr("bad setting ", a)
			continue
		var node := main.get_node_or_null(a.substr(0, dot))
		if node == null:
			printerr("no node ", a.substr(0, dot))
			continue
		var value = str_to_var(a.substr(eq + 1))
		node.set(a.substr(dot + 1, eq - dot - 1), value)
		print("set ", a.substr(0, eq), " = ", value)
	root.add_child(main)
	var ts: Cesium3DTileset = main.get_node("CesiumGeoreference/LocalTileset")
	var start := Time.get_ticks_msec()
	var quiet := 0
	while quiet <= 60 and Time.get_ticks_msec() - start < 180000:
		await process_frame
		var st: Dictionary = ts.get_frame_stats()
		quiet = quiet + 1 if int(st.get("load_queue", 0)) == 0 and int(st.get("tiles_created", 0)) == 0 else 0
	var ls := main.get_node_or_null("LoadingScreen")
	if ls:
		ls.visible = false
	var approach := -1.0
	var approach_dy := -2.0
	var approach_pitch := 0.0
	var move := Vector4.ZERO
	for a in args.slice(7):
		if a.begins_with("approach="):
			var f := a.substr(9).split(",")
			approach = float(f[0])
			if f.size() > 1:
				approach_dy = float(f[1])
			if f.size() > 2:
				approach_pitch = float(f[2])
		elif a.begins_with("move="):
			var f := a.substr(5).split(",")
			move = Vector4(float(f[0]), float(f[1]), float(f[2]), float(f[3]))
	for i in 90:
		await process_frame
	if approach >= 0.0:
		var near: Array = main.get_node("NightLights")._lamps_near(cam.global_position, 5000.0, 1)
		if near.is_empty():
			printerr("no street lamp within 5 km")
		else:
			var d: Vector3 = near[0][1] - cam.global_position
			var enu: Array[Vector3] = cam.get_enu_basis()
			cam.set_view(0.0, approach_pitch)
			cam.move_local(Vector3(d.dot(enu[0]), d.dot(enu[2]) + approach_dy, d.dot(enu[1]) - approach))
			print("approached the lamp ", d.length(), " m away")
			for i in 60:
				await process_frame
	if move.w > 0.0:
		var every := maxi(int(move.w / 4.0), 1)
		var shot := 0
		var base := args[0].get_basename()
		for i in int(move.w) + 1:
			if i % every == 0 and shot < 5:
				root.get_texture().get_image().save_png("%s_%d.png" % [base, shot])
				shot += 1
			cam.move_local(Vector3(move.x, move.y, move.z))
			await process_frame
	root.get_texture().get_image().save_png(args[0])
	print("saved ", args[0])
	quit(0)
