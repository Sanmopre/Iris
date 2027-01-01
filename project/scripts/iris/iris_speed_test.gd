class_name IrisSpeedTest
extends Node
## `Iris -- --speed-test`: measures how fast this computer draws the configured tileset, writes what it found and quits.
## About four minutes, by itself: still views from the air, over the roofs and in the streets, a turn and a flight, and the
## slowest still view again with one effect off at a time (what each of them costs).
##
## It looks for the detailed district of the tileset (the layer `district`), and stands in open spots of its streets, found on
## the terrain that is loaded. Without a district it stays around `--at`, or around the camera of the scene.
##
## Options, after `--`:
##   --speed-test[=<folder>]   where the results go; default: speed-test-results next to Iris, or in its user folder
##   --at=<lat>,<lon>          the middle of the views
##   --views=<results.json>    stand exactly where an earlier run stood, to compare two versions
##   --quick                   a few frames per view, to try it out
##
## The results are one zip: results.txt to read, results.json, and a picture of every view.

const STILL_SECONDS := 5.0
const WARM_UP_FRAMES := 60
const LOAD_SECONDS := 180.0
const GRID := 3.0  # m between the points where the ground is looked for
const REACH := 75.0  # m from the middle
const EYE := 1.7
## What is switched off, one at a time, in the slowest view
const PARTS := ["shadows", "indirect light (SSIL)", "bounced light and reflections", "shade in corners (SSAO)", "glow", "half the resolution", "clouds"]

var _main: Node
var _cam
var _tileset: Cesium3DTileset
var _viewport: RID
var _folder := ""
var _quick := false
var _label: Label
var _middle := Vector2.ZERO  # lat, lon
var _ground := {}  # Vector2i -> ellipsoid height
var _views: Array[Dictionary] = []
var _results: Array[Dictionary] = []
var _costs: Array[Dictionary] = []
var _load_seconds := 0.0
var _key := "--speed-test"
var _samples := PackedFloat32Array()  # the frames of the last _record(), ms


static func wanted() -> bool:
	return option("--speed-test") != null


## The value of a command-line option: null if it is not there, "" if it has no value.
static func option(key: String) -> Variant:
	for arg in OS.get_cmdline_user_args() + OS.get_cmdline_args():
		if arg == key:
			return ""
		if arg.begins_with(key + "="):
			return arg.substr(key.length() + 1)
	return null


func _ready() -> void:
	_quick = option("--quick") != null
	_run.call_deferred()


func _run() -> void:
	if not await _prepare("--speed-test", "speed-test-results"):
		return
	for i in _views.size():
		_say("Speed test: view %d of %d" % [i + 1, _views.size()])
		_results.append(await _measure(_views[i]))
	await _measure_parts()
	_write()
	get_tree().quit(0)


## Sets Iris up for measuring and finds the views; false when that did not work (Iris then quits).
func _prepare(key: String, folder: String) -> bool:
	_key = key
	while _main == null:
		await get_tree().process_frame
		_main = get_tree().root.get_node_or_null("Main")
	_cam = _main.get_node("GeoCamera")
	_tileset = _main.get_node("CesiumGeoreference/LocalTileset")
	_viewport = get_tree().root.get_viewport_rid()
	_folder = _make_folder(str(option(key)), folder)
	_cam.fly_controls = false
	var clock = _main.get_node("CelestialClock")
	clock.start_utc = "2026-06-10T09:30:00Z"  # always the same sun
	clock.paused = true
	_add_label()
	if str(_tileset.url).is_empty():
		_fail("no tileset: start Iris with --tileset=<tileset.json>, or set it in config/sen_configuration.yaml")
		return false
	RenderingServer.viewport_set_measure_render_time(_viewport, true)
	_find_middle()
	await _find_views()
	if _views.is_empty():
		_fail("no terrain at %.5f, %.5f: say where to stand with --at=<lat>,<lon>" % [_middle.x, _middle.y])
		return false
	return true


func _fail(why: String) -> void:
	printerr("Iris: the test could not run: ", why)
	get_tree().quit(1)


# ------------------------------------------------------------------------------------------------- where to stand

func _find_middle() -> void:
	_middle = Vector2(_cam.latitude, _cam.longitude)
	var at = option("--at")
	if at != null and str(at).get_slice_count(",") == 2:
		_middle = Vector2(float(str(at).get_slice(",", 0)), float(str(at).get_slice(",", 1)))
		return
	var url := str(_tileset.url)
	if url.contains("://"):
		return
	# The middle of the first district; without districts that of the buildings; else the middle of all it covers.
	# The whole is the last choice: the far land of the layer "horizon" puts its middle tens of kilometres away,
	# and the squares of the layer "terrain" reach past the area on one side
	var folder := url.get_base_dir()
	var region := []
	for file in [folder.path_join("district/tileset.json"), folder.path_join("buildings/tileset.json"), url]:
		var doc: Variant = JSON.parse_string(FileAccess.get_file_as_string(file)) if FileAccess.file_exists(file) else null
		if not doc is Dictionary or not doc.get("root") is Dictionary:
			continue
		var node: Dictionary = doc.root
		if file.ends_with("/district/tileset.json") and node.get("children", []).size() > 0:
			node = node.children[0]
		region = node.get("boundingVolume", {}).get("region", [])
		if region.size() == 6:
			break
	if region.size() == 6:
		_middle = Vector2(rad_to_deg((region[1] + region[3]) / 2.0), rad_to_deg((region[0] + region[2]) / 2.0))


## The point `east`, `north` metres from the middle.
func _at(east: float, north: float) -> Vector2:
	return Vector2(_middle.x + north / 111132.0, _middle.y + east / (111320.0 * cos(deg_to_rad(_middle.x))))


func _find_views() -> void:
	var earlier = option("--views")
	if earlier != null:
		var d = JSON.parse_string(FileAccess.get_file_as_string(str(earlier)))
		if d is Dictionary:
			# of a speed test, or of a performance test
			var seen: Array = d.get("views", d.get("scenarios", []).filter(func(v: Dictionary) -> bool: return v.group == "world"))
			_views.assign(seen.map(func(v: Dictionary) -> Dictionary: return v.view))
			_place(_views[0])
			_load_seconds = await _wait_loaded()
			return
	_say("Loading the terrain")
	# From above first: the heights of the ground come from the tiles that are loaded
	_place({"lat": _middle.x, "lon": _middle.y, "h": 1000.0, "heading": 0.0, "pitch": -89.0})
	_load_seconds = await _wait_loaded()
	if is_nan(_height(0, 0)):
		return
	_place({"lat": _middle.x, "lon": _middle.y, "h": _height(0, 0) + 110.0, "heading": 0.0, "pitch": -89.0})
	_load_seconds += await _wait_loaded()
	var n := int(REACH / GRID)
	for x in range(-n, n + 1):
		for y in range(-n, n + 1):
			_ground[Vector2i(x, y)] = _height(x * GRID, y * GRID)
		if x % 8 == 0:
			await get_tree().process_frame
	var base := _height(0, 0) if _streets().is_empty() else float(_streets()[0].ground)
	_add("aerial", _at(0, -320), base + 230.0, 0.0, -34.0)
	_add("roofs", _at(-70, -70), base + 38.0, 45.0, -16.0)
	var streets := _streets()
	for i in streets.size():
		var s := streets[i]
		_add("street %d" % (i + 1), _at(s.x, s.y), s.ground + EYE, s.heading, 2.0)
	if not streets.is_empty():
		var s := streets[0]
		_add("turn in the street", _at(s.x, s.y), s.ground + EYE, s.heading, 2.0, {"turn": 45.0, "seconds": 8.0})
	_add("flight", _at(0, -900), base + 110.0, 0.0, -14.0, {"speed": 80.0, "seconds": 20.0})


func _add(view_name: String, at: Vector2, h: float, heading: float, pitch: float, more := {}) -> void:
	var v := {"name": view_name, "lat": at.x, "lon": at.y, "h": h, "heading": heading, "pitch": pitch}
	v.merge(more)
	_views.append(v)


## Ellipsoid height of what lies under a point, NAN without terrain.
func _height(east: float, north: float) -> float:
	var p := _at(east, north)
	var r = _main.get_node("HatHotService").query_geodetic(p.x, p.y, 1500.0)
	return r.hot if r.valid else NAN


## Up to three spots on the ground, far from each other, with the longest open view along the street from each. Ground: not
## higher than the lowest points around it.
func _streets() -> Array[Dictionary]:
	var low := {}
	for c: Vector2i in _ground:
		var lowest := INF
		for x in range(-6, 7):
			for y in range(-6, 7):
				var h: float = _ground.get(c + Vector2i(x, y), NAN)
				if not is_nan(h):
					lowest = minf(lowest, h)
		low[c] = lowest
	var free := func(c: Vector2i) -> bool:
		return _ground.has(c) and not is_nan(_ground[c]) and _ground[c] < low[c] + 2.2
	var spots: Array[Dictionary] = []
	for c: Vector2i in _ground:
		var room := true
		for d in [Vector2i.ZERO, Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			room = room and free.call(c + d)
		if not room or Vector2(c).length() * GRID > REACH * 0.8:
			continue
		var best := 0
		var heading := 0.0
		for i in 16:
			var dir := Vector2.from_angle(i * TAU / 16.0)
			var steps := 1
			while steps < 30 and free.call(c + Vector2i((dir * steps).round())):
				steps += 1
			if steps > best:
				best = steps
				heading = fposmod(90.0 - i * 22.5, 360.0)
		spots.append({"x": c.x * GRID, "y": c.y * GRID, "ground": _ground[c], "heading": heading, "view": best})
	spots.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.view > b.view)
	var out: Array[Dictionary] = []
	for s in spots:
		if out.size() < 3 and out.all(func(o: Dictionary) -> bool: return Vector2(o.x - s.x, o.y - s.y).length() > 35.0):
			out.append(s)
	return out


func _place(v: Dictionary) -> void:
	_cam.latitude = v.lat
	_cam.longitude = v.lon
	_cam.height = v.h
	_cam.heading = v.heading
	_cam.pitch = v.pitch
	_cam.apply_now()


## Waits until no tile has been loaded for a while; the seconds it took.
func _wait_loaded() -> float:
	var t := Time.get_ticks_msec()
	var quiet := 0
	RenderingServer.render_loop_enabled = not _quick  # (a computer without a graphics card needs seconds for a picture)
	while quiet < (10 if _quick else 60) and Time.get_ticks_msec() - t < LOAD_SECONDS * 1000.0:
		await get_tree().process_frame
		var s: Dictionary = _tileset.get_frame_stats()
		quiet = quiet + 1 if int(s.get("load_queue", 0)) == 0 and int(s.get("tiles_created", 0)) == 0 and int(s.get("tile_nodes", 1)) > 0 else 0
	RenderingServer.render_loop_enabled = true
	for i in 3:
		await get_tree().process_frame
	return (Time.get_ticks_msec() - t) / 1000.0


# ------------------------------------------------------------------------------------------------- measuring

func _measure(v: Dictionary) -> Dictionary:
	_place(v)
	var loading := await _wait_loaded()
	var picture := "%s.jpg" % str(v.name).replace(" ", "_")
	_label.visible = false
	for i in 2:
		await get_tree().process_frame
	if DisplayServer.get_name() != "headless":
		get_tree().root.get_texture().get_image().save_jpg(_folder.path_join(picture), 0.85)
	var r := await _record(v)
	r.merge({"view": v, "picture": picture, "loading_s": loading})
	print("Iris %s: %s: %.0f fps, %.1f ms (loaded in %.0f s)" % [_key, v.name, r.fps, r.ms, loading])
	return r


func _record(v: Dictionary, quick_frames := 2) -> Dictionary:
	# as fast as it goes: a host or the configuration may have set a limit
	Engine.max_fps = 0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	_label.visible = false
	for i in (1 if _quick else WARM_UP_FRAMES):
		await get_tree().process_frame
	var seconds := float(v.get("seconds", STILL_SECONDS))
	var frames := PackedFloat32Array()
	var sums := {"gpu_ms": 0.0, "cpu_ms": 0.0, "draws": 0.0, "triangles_m": 0.0}
	var start := Time.get_ticks_usec()
	var last := start
	while (last - start) / 1e6 < seconds and not (_quick and frames.size() >= quick_frames):
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		var dt := (now - last) / 1e6
		last = now
		frames.append(dt * 1000.0)
		sums.gpu_ms += RenderingServer.viewport_get_measured_render_time_gpu(_viewport)
		sums.cpu_ms += RenderingServer.viewport_get_measured_render_time_cpu(_viewport) + RenderingServer.get_frame_setup_time_cpu()
		sums.draws += RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
		sums.triangles_m += RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME) / 1e6
		if v.has("turn"):
			_cam.heading = fposmod(_cam.heading + float(v.turn) * dt, 360.0)
			_cam.apply_now()
		if v.has("speed"):
			_cam.move_local(Vector3(0, 0, float(v.speed) * dt))
	_label.visible = true
	_samples = frames
	var sorted := frames.duplicate()
	sorted.sort()
	var ms := 0.0
	for f in frames:
		ms += f / frames.size()
	var r := {"ms": ms, "fps": 1000.0 / ms, "p95_ms": sorted[int(0.95 * (sorted.size() - 1))], "p99_ms": sorted[int(0.99 * (sorted.size() - 1))],
		"worst_ms": sorted[-1], "frames": frames.size(),
		"video_memory_mb": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / 1048576.0}
	for k in sums:
		r[k] = sums[k] / frames.size()
	return r


func _measure_parts() -> void:
	var slowest := {}
	for r in _results:
		if not r.view.has("seconds") and (slowest.is_empty() or r.ms > slowest.ms):
			slowest = r
	if slowest.is_empty():
		return
	_say("Speed test: what each effect costs")
	_place(slowest.view)
	await _wait_loaded()
	var short: Dictionary = slowest.view.merged({"seconds": 3.0})
	_costs.append({"name": "everything on (%s)" % slowest.view.name}.merged(await _record(short)))
	for part: String in PARTS:
		var back := _switch_off(part)
		if back.is_valid():
			_costs.append({"name": "without " + part if part != "half the resolution" else part}.merged(await _record(short)))
			back.call()


## Switches a part of the picture off; the function that switches it on again (not valid: there is no such part).
func _switch_off(part: String) -> Callable:
	var env: Environment = _main.get_node("WorldEnvironment").environment
	var root := get_tree().root
	var off := func(o: Object, property: String, value: Variant) -> Callable:
		var was = o.get(property)
		o.set(property, value)
		return func() -> void: o.set(property, was)
	match part:
		"shadows":
			return off.call(_main.get_node("Sun"), "shadow_enabled", false)
		"indirect light (SSIL)":
			return off.call(env, "ssil_enabled", false) if env.ssil_enabled else Callable()
		"bounced light and reflections":
			var bounced := _main.get_node_or_null("BouncedLight")
			return off.call(bounced, "enabled", false) if bounced != null and bounced.enabled else Callable()
		"shade in corners (SSAO)":
			return off.call(env, "ssao_enabled", false) if env.ssao_enabled else Callable()
		"glow":
			return off.call(env, "glow_enabled", false) if env.glow_enabled else Callable()
		"clouds":
			var clouds := _main.get_node_or_null("VolumetricClouds")
			if clouds == null:
				return Callable()
			var effects: Array = [clouds.get("_effect"), clouds.get("_composite_effect")].filter(func(e: Variant) -> bool: return e is CompositorEffect)
			var draw := func(on: bool) -> void:
				clouds.set_process(on)
				for e: CompositorEffect in effects:
					e.enabled = on
			draw.call(false)
			return draw.bind(true)
		"half the resolution":
			return off.call(root, "scaling_3d_scale", root.scaling_3d_scale * 0.5)
	return Callable()


# ------------------------------------------------------------------------------------------------- results

func _make_folder(given: String, name_in_iris: String) -> String:
	var stamp := Time.get_datetime_string_from_system().replace(":", "-").replace("T", "_")
	var places := [given] if not given.is_empty() else [OS.get_executable_path().get_base_dir().path_join(name_in_iris), "user://" + name_in_iris]
	for place: String in places:
		var folder := ProjectSettings.globalize_path(place).path_join(stamp)
		if DirAccess.make_dir_recursive_absolute(folder) == OK:
			return folder
	return OS.get_user_data_dir()


func _computer() -> Dictionary:
	var root := get_tree().root
	return {
		"engine": Engine.get_version_info().string,
		"graphics_card": RenderingServer.get_video_adapter_name(), "graphics_api": "%s %s" % [RenderingServer.get_current_rendering_driver_name(), RenderingServer.get_video_adapter_api_version()],
		"driver": " ".join(OS.get_video_adapter_driver_info()), "processor": OS.get_processor_name(), "threads": OS.get_processor_count(),
		"memory_gb": snappedf(OS.get_memory_info().get("physical", 0) / 1073741824.0, 0.1), "system": "%s %s" % [OS.get_name(), OS.get_version()],
		"window": "%d x %d" % [root.size.x, root.size.y], "scale_3d": snappedf(root.scaling_3d_scale, 0.01), "tileset": str(_tileset.url).get_base_dir().get_file()}


func _write() -> void:
	var computer := _computer()
	var out := PackedStringArray(["Iris speed test, %s" % Time.get_datetime_string_from_system(false, true), ""])
	for k: String in computer:
		out.append("%-14s %s" % [k.replace("_", " "), computer[k]])
	out.append("%-14s %.0f s" % ["first loading", _load_seconds])
	out.append_array(["", "%-20s %6s %8s %8s %8s %8s %8s %8s %9s %8s" % ["view", "fps", "ms", "p95 ms", "p99 ms", "worst", "gpu ms", "draws", "M tris", "MB gpu"]])
	for r in _results:
		out.append("%-20s %6.0f %8.1f %8.1f %8.1f %8.1f %8.1f %8.0f %9.1f %8.0f" % [r.view.name, r.fps, r.ms, r.p95_ms, r.p99_ms, r.worst_ms, r.gpu_ms, r.draws, r.triangles_m, r.video_memory_mb])
	if not _costs.is_empty():
		out.append_array(["", "%-36s %6s %8s %8s" % ["what the effects cost", "fps", "ms", "gpu ms"]])
		for r in _costs:
			out.append("%-36s %6.0f %8.1f %8.1f" % [r.name, r.fps, r.ms, r.gpu_ms])
	var text := "\n".join(out) + "\n"
	print(text)
	_save("results.txt", text)
	_save("results.json", JSON.stringify({"computer": computer, "first_loading_s": _load_seconds, "views": _results, "costs": _costs}, " ", false))
	var zip := ZIPPacker.new()
	var path := _folder + ".zip"
	if zip.open(path) == OK:
		for file in DirAccess.get_files_at(_folder):
			zip.start_file(file)
			zip.write_file(FileAccess.get_file_as_bytes(_folder.path_join(file)))
			zip.close_file()
		zip.close()
		print("Iris --speed-test: ", path)
		if DisplayServer.get_name() != "headless" and not _quick:
			OS.shell_show_in_file_manager(path)


func _save(file: String, text: String) -> void:
	var f := FileAccess.open(_folder.path_join(file), FileAccess.WRITE)
	if f != null:
		f.store_string(text)


func _add_label() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 127
	add_child(layer)
	_label = Label.new()
	_label.position = Vector2(32, 24)
	_label.add_theme_font_size_override("font_size", 26)
	_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_label.add_theme_constant_override("outline_size", 8)
	layer.add_child(_label)


func _say(text: String) -> void:
	_label.text = text + "   (leave Iris in front; it closes by itself)"
	print("Iris %s: %s" % [_key, text])
