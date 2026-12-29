extends SceneTree
## Test of the video streaming glue (IrisStreaming, IrisStreamingSen) over the optional godot_streaming module
## (submodules/godot_streaming, linked by tools/link_addons.py once built):
##   godot --headless --path project -s res://tests/test_streaming.gd       (CI: settings, Sen adapter, no capture)
##   godot --path project -s res://tests/test_streaming.gd                  (GPU: recordings read back)
## Headless: the configuration's values (names, YAML strings), main.tscn's IrisStreaming and its sources, starting
## and stopping, a bitrate change in place and a url change restarting, the configuration's streams started at
## load, the iris.VideoStream objects (settings from the host, status).
## Windowed: the window and the free-fly camera recorded for 2 s each at their own size and frame rate, read back
## (size, frame rate, the camera's position in every frame's SEI metadata), and 20 start / stop cycles freeing every
## stream. Without the module (not built) the test is skipped.

var _failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  ", "ok  " if ok else "FAIL", " ", what)
	if not ok:
		_failures += 1


func frames(n: int) -> void:
	for i in n:
		await process_frame


## Waits `t` seconds; returns the game's frame rate meanwhile.
func seconds(t: float) -> float:
	var start := Time.get_ticks_msec()
	var end := start + int(t * 1000.0)
	var n := 0
	while Time.get_ticks_msec() < end:
		await process_frame
		n += 1
	return n * 1000.0 / maxf(Time.get_ticks_msec() - start, 1.0)


func run() -> void:
	if not IrisStreaming.available():
		# IRIS_REQUIRE_STREAMING=1 (CI builds it): a failure
		var required := OS.get_environment("IRIS_REQUIRE_STREAMING") == "1"
		print("== godot_streaming is not built (submodules/godot_streaming): %s" % ("FAIL" if required else "skipped"))
		quit(1 if required else 0)
		return
	var gpu := RenderingServer.get_rendering_device() != null \
			and DisplayServer.get_name() != "headless"
	test_values()
	await test_iris(gpu)
	print("== %s" % ("all passed" if _failures == 0 else "%d failures" % _failures))
	quit(1 if _failures > 0 else 0)


func test_values() -> void:
	print("== configuration values")
	check(IrisStreaming._convert("codec", "hevc") == 2, "codec by name")
	check(IrisStreaming._convert("codec", "AV1") == 3, "codec name, any case")
	check(IrisStreaming._convert("codec", "auto") == 0 and IrisStreaming._convert("codec", "4") == 4, "codec auto, by number")
	check(IrisStreaming._convert("quality", "ultraLowLatency") == 1, "quality by name")
	check(IrisStreaming._convert("enabled", "true") == true and IrisStreaming._convert("enabled", "0") == false, "YAML strings to bool")
	check(IrisStreaming._convert("width", "1280") == 1280 and IrisStreaming._convert("fps", 25.0) == 25, "YAML strings and floats to int")
	check(IrisStreaming._convert("width", "-5") == 0, "no negative sizes")


func _main(streams: Array) -> Node:
	var config := root.get_node_or_null(^"IrisConfig")
	var saved = null
	if config != null:
		saved = config.config.get("streaming")
		config.config["streaming"] = streams
	var main: Node = load("res://main.tscn").instantiate()
	main.get_node("DebugPanel").start_visible = false
	root.add_child(main)
	if config != null:
		if saved == null:
			config.config.erase("streaming")
		else:
			config.config["streaming"] = saved
	return main


func test_iris(gpu: bool) -> void:
	print("== Iris (main.tscn: IrisStreaming)")
	var dir := OS.get_user_data_dir().path_join("test_streaming")
	DirAccess.make_dir_recursive_absolute(dir)
	var configured := dir.path_join("configured.mkv")
	DirAccess.remove_absolute(configured)
	var main := _main([{"source": "free", "url": configured, "codec": "h264", "width": "640", "height": "360",
			"fps": "30", "enabled": "true"}])
	await frames(5)
	var st := IrisStreaming.find(self)
	check(st != null, "IrisStreaming in main.tscn")
	if st == null:
		main.queue_free()
		return
	check(st.sources()[0] == "window" and "free" in st.sources(), "sources: window and free (%s)" % ", ".join(st.sources()))
	check(st.is_streaming("free"), "the configuration's stream started at load")
	var c := st.get_config("free")
	check(c["width"] == 640 and c["codec"] == 1 and c["url"] == configured, "with the configuration's settings")
	check(st.get_config("window")["url"].begins_with("srt://0.0.0.0:90") and not st.get_config("window")["enabled"],
			"other sources: off, an SRT listener each (%s)" % st.get_config("window")["url"])
	check(st.get_config("window")["url"] != st.get_config("other")["url"], "default ports differ")
	var game_fps := 0.0
	if gpu:
		# Recorded again from here. The new camera viewport makes the scene load tiles and compile for it: the game
		# runs slowly for about a second, so the rate is measured after that
		st.set_enabled("free", false)
		st.set_enabled("free", true)
		await seconds(1.0)
		game_fps = await seconds(2.0)
		var capture_fps := float(st.get_stats("free").get("fps_captured", 0))
		var expected := minf(30.0, game_fps)
		check(capture_fps >= 0.8 * expected and capture_fps <= 31.0,
				"free-fly camera captured at %.0f fps (asked 30, the game ran at %.1f)" % [capture_fps, game_fps])
	st.set_enabled("free", false)
	check(not st.is_streaming("free"), "stopped")
	if gpu:
		var r: Dictionary = Engine.get_singleton("Streamer").inspect(configured, 300, 10.0)
		check(r.get("error", "x") == "" and r.width == 640 and r.height == 360, "free-fly camera recording 640x360 (%s)" % r.get("error", ""))
		check(r.frames >= 45 and r.fps < 33.0, "%d frames recorded (%.1f fps on average, warm-up included)" % [r.frames, r.fps])
		var meta: Array = r.metadata
		var data = JSON.parse_string(meta[0].get_string_from_utf8()) if not meta.is_empty() else null
		check(data is Dictionary and data.get("source") == "free" and data.has("latitude") and data.has("heading") and data.has("t"),
				"SEI metadata per frame (%d): %s" % [meta.size(), str(data).left(120)])

	# KLV (IrisKlv): only with MPEG-TS, and the packet is this camera's
	for extension in ["ts", "mkv"]:
		st.configure("free", {"url": dir.path_join("klv." + extension), "enabled": true})
		await frames(3)
		check(bool(st.get_stats("free").get("klv", false)) == (extension == "ts"), ".%s: %s KLV stream" % [extension, "a" if extension == "ts" else "no"])
		var klv := IrisKlv.decode(st._klv(0, "free"))
		check(absf(float(klv.get("latitude", 0.0)) - float(st.geo_camera.get(&"latitude"))) < 1e-5 and klv.has("horizontalFov")
				and absf(float(klv.get("timestamp", 0)) / 1e6 - Time.get_unix_time_from_system()) < 5.0, "its packet: %s" % str(klv).left(160))
		if gpu:
			await seconds(2.0)
		st.set_enabled("free", false)
		if gpu:
			var r: Dictionary = Engine.get_singleton("Streamer").inspect(dir.path_join("klv." + extension), 300, 10.0)
			check(r.klv.size() == (r.frames if extension == "ts" else 0), "%d packets in %d recorded frames" % [r.klv.size(), r.frames])
	st.configure("free", {"url": configured})

	# Changes while running: the bitrate in place, the rest by a restart
	var url := dir.path_join("window.mkv")
	st.configure("window", {"url": url, "width": 320, "height": 180, "fps": 15, "codec": "h264", "enabled": true})
	check(st.is_streaming("window"), "window stream started")
	var out: Object = st.get_output("window")
	var encoder := str(out.get_encoder_name()) if out != null else ""
	st.configure("window", {"targetBitrateKbps": 800})
	var in_place := encoder.contains("nvenc")
	check(st.is_streaming("window") and (not in_place or st.get_output("window") == out),
			"bitrate change: %s (%s)" % ["in place" if st.get_output("window") == out else "restart", encoder])
	st.configure("window", {"fps": 20})
	check(st.get_output("window") != out and st.is_streaming("window"), "fps change restarts it")
	if gpu:
		await seconds(2.0)
	st.set_enabled("window", false)
	if gpu:
		var r: Dictionary = Engine.get_singleton("Streamer").inspect(url, 300, 10.0)
		check(r.get("error", "x") == "" and r.width == 320 and r.height == 180 and r.frames >= 25,
				"window recording 320x180, %d frames at %.1f fps" % [r.get("frames", 0), r.get("fps", 0.0)])

	# Sen adapter
	var sen: RefCounted = st._sen
	if sen != null:
		var obj = sen._objects.get("free")
		check(obj != null and obj.get_object_name() == "stream_free" and sen._objects.has("window"),
				"Sen objects stream_window, stream_free")
		if obj != null:
			check(int(obj.sen_local.get_property(&"width")) == 640 and str(obj.sen_local.get_property(&"url")) == configured,
					"stream_free shows the settings")
			var url2 := dir.path_join("sen.mkv")
			sen._on_remote_set(&"url", url2, "free")
			sen._on_remote_set(&"enabled", true, "free")
			check(st.is_streaming("free") and st.get_config("free")["url"] == url2, "host sets the url and starts it")
			await frames(3)
			sen.update(10.0)
			var status = obj.sen_local.get_property(&"status")
			check(status is Dictionary and status.get("running") == true and str(status.get("encoder", "")) != "",
					"stream_free.status: %s" % str(status).left(140))
			sen._on_remote_set(&"enabled", false, "free")
			check(not st.is_streaming("free"), "host stops it")
	else:
		print("  (Sen not running: adapter not tested)")

	# Start / stop cycles: every stream is freed (the object count would also count the scene's tiles loading)
	var outputs: Array[WeakRef] = []
	for i in 20:
		st.set_enabled("window", true)
		outputs.append(weakref(st.get_output("window")))
		await frames(2)
		st.set_enabled("window", false)
		await frames(1)
	await frames(5)
	var alive := outputs.filter(func(w: WeakRef): return w.get_ref() != null).size()
	check(alive == 0 and Engine.get_singleton("Streamer").get_streams().is_empty(),
			"20 start / stop cycles: every stream freed (%d alive)" % alive)
	main.queue_free()
	await frames(5)
