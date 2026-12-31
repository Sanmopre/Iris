class_name IrisPerformanceTest
extends IrisSpeedTest
## `Iris --gpu-profile -- --performance-test`: measures everything Iris spends time on, writes a report and quits. About ten minutes,
## by itself.
##
##   start       how long each step of the start takes, and the loading of the terrain
##   world       the views of the speed test: from the air, over the roofs, in the streets, turning, flying
##   conditions  a street by night, in the rain, through the infrared and the EO camera, next to the same street by day
##   effects     the slowest view again with one effect off at a time
##   sen         a host (IrisPerformanceHost, a second process) publishes aircraft, views and requests: what they cost per
##               frame, how old an update is when Iris has it, how long answers take, how fast objects come and go
##
## Every scenario is measured twice: first as it is, only reading the clock once per frame (these are the times and frame
## rates reported), then taken apart by IrisFrameProfiler, which itself costs a little.
##
## Options, after `--` (besides those of the speed test: --at, --views, --quick, --tileset):
##   --performance-test[=<folder>]  where the reports go; default: performance-reports next to Iris, or in its user folder
##   --only=<groups>                some of world,conditions,effects,sen; or single views: "--only=world/street 1,world/flight"
##   --label=<text>                 a name for this run, such as "with new trees"
##   --baseline=<run.json>|none     the run to compare with; default: the newest one of the same computer, window and tileset
##   --inside                       the host runs inside Iris, not as a second process
## The engine option --gpu-profile (before `--`) lets the graphics card's time be told apart by step (see IrisFrameProfiler).
##
## Results: report.html (open it in a browser; everything is in the file), run.json (for programs and for comparing: see
## docs/development/performance.md), trace.json (for ui.perfetto.dev or chrome://tracing), a picture of every view.

const SCHEMA := "iris-performance"
const SCHEMA_VERSION := 1
const GROUPS := ["world", "conditions", "effects", "sen"]
const DEEP_SECONDS := 3.0
const BLOCKS := 10
const CROWDS := [100, 400, 1000]
const RATE := 20.0
const MORE_PARTS := ["contact shadows", "sea", "haze of the air", "lights of the night", "wind in the plants", "grass, bushes and stones", "rooms behind windows"]

var _profiler: IrisFrameProfiler
var _scenarios: Array[Dictionary] = []
var _sen := {}
var _groups: PackedStringArray = []
var _wanted: PackedStringArray = []
var _started := Time.get_datetime_string_from_system(false, true)
var _baseline := {}
var _host: IrisPerformanceHost  # inside Iris
var _host_pid := -1
var _number := 0
var _server: TCPServer
var _socket: StreamPeerTCP
var _text := ""
var _answers := {}
var _command := 0
var _clock_ages := PackedFloat32Array()
var _problems: PackedStringArray = []


static func wanted() -> bool:
	return option("--performance-test") != null


func _process(_delta: float) -> void:
	_listen()


func _run() -> void:
	get_tree().process_frame.connect(IrisProfiler.milestone.bind("Scene ready"), CONNECT_ONE_SHOT)
	RenderingServer.frame_post_draw.connect(IrisProfiler.milestone.bind("First picture"), CONNECT_ONE_SHOT)
	var only = option("--only")
	_groups = PackedStringArray(GROUPS) if only == null else str(only).split(",", false)
	for i in _groups.size():
		if "/" in _groups[i]:  # one scenario of a group
			_wanted.append(_groups[i])
			_groups[i] = _groups[i].get_slice("/", 0)
	if "sen" in _groups:
		_start_host()
	if not await _prepare("--performance-test", "performance-reports"):
		return
	_baseline = _find_baseline()
	if _baseline.has("run") and option("--views") == null and option("--at") == null and not _views.is_empty():
		_stand_as_before()
	_profiler = IrisFrameProfiler.new()
	add_child(_profiler)
	await _profiler.calibrate()
	if not _profiler.engine_passes and DisplayServer.get_name() != "headless":
		_problems.append("Started without the engine option --gpu-profile: the steps of the drawing are told apart roughly.")
	var day: Dictionary = _views[0]
	for v in _views:
		if v.name == "street 1":
			day = v
	if "world" in _groups:
		for i in _views.size():
			if not _wants("world", _views[i].name):
				continue
			_say("Views, %d of %d" % [i + 1, _views.size()])
			await _scenario("world", _views[i].name, _views[i])
	if "conditions" in _groups:
		await _measure_conditions(day)
	if "effects" in _groups:
		await _measure_effects()
	if "sen" in _groups:
		await _measure_sen()
	_finish()


## Whether --only leaves this scenario in.
func _wants(group: String, what: String) -> bool:
	var named := Array(_wanted).filter(func(w: String) -> bool: return w.begins_with(group + "/"))
	return named.is_empty() or "%s/%s" % [group, what] in named


## Where the run before stood, for the same tileset: so both saw the same.
func _stand_as_before() -> void:
	var before: Array = _baseline.scenarios.filter(func(s: Dictionary) -> bool: return s.group == "world")
	if before.size() == _views.size():
		_views.assign(before.map(func(s: Dictionary) -> Dictionary: return s.view))


# ------------------------------------------------------------------------------------------------- a scenario

## Measures a view, twice; the scenario is added to the results and returned.
func _scenario(group: String, what: String, view: Dictionary, picture := true) -> Dictionary:
	_place(view)
	var loading := await _wait_loaded()
	var s := {"id": "%s/%s" % [group, what], "group": group, "name": what, "view": view, "loading_s": loading}
	_label.visible = false
	if picture and DisplayServer.get_name() != "headless":
		for i in 2:
			await get_tree().process_frame
		s["picture"] = "%s.jpg" % s.id.replace("/", "_").replace(" ", "_")
		get_tree().root.get_texture().get_image().save_jpg(_folder.path_join(s.picture), 0.85)
	var compiled := _pipelines()
	var clean := await _record(view, 4)
	s["frame"] = _frame_times(_samples)
	s["counters"] = _counters(clean, compiled)
	# the same again, taken apart
	if view.has("seconds"):
		_place(view)
		await _wait_loaded()
	var deep_view := view.duplicate()
	if not view.has("seconds"):
		deep_view["seconds"] = DEEP_SECONDS
	for i in (1 if _quick else 10):
		await get_tree().process_frame
	_profiler.start(true)
	await _record(deep_view, 10)
	# the graphics card's times come some frames late
	for i in 12:
		if _profiler.gpu_frame_count() >= 2 or DisplayServer.get_name() == "headless":
			break
		await get_tree().process_frame
	_profiler.stop()
	s["profile"] = _profiler.result()
	s["profile"]["overhead_ms"] = s.profile.frame_ms - s.frame.mean_ms
	if view.has("seconds"):
		s.profile.erase("overhead_ms")  # the way it took is not the same
	# What looking inside added on top (it slows every node down a little) is taken out in proportion where parts are given
	s["profile"]["scale"] = minf(s.frame.mean_ms / maxf(s.profile.frame_ms - s.profile.parts.get("Test", 0.0), 0.001), 1.0)
	s["limit"] = _limit(s)
	_scenarios.append(s)
	print("Iris %s: %s: %.1f ms, %.0f fps, %s" % [_key, s.id, s.frame.mean_ms, s.frame.fps, s.limit])
	return s


func _frame_times(samples: PackedFloat32Array) -> Dictionary:
	var n := samples.size()
	var sorted := samples.duplicate()
	sorted.sort()
	var mean := 0.0
	for x in samples:
		mean += x / n
	# How sure the mean is: from the means of stretches of the run, as frames next to each other are alike
	var blocks: Array[float] = []
	var length := maxi(n / BLOCKS, 1)
	for i in range(0, n - length + 1, length):
		var m := 0.0
		for x in samples.slice(i, i + length):
			m += x / length
		blocks.append(m)
	var spread := 0.0
	for m in blocks:
		spread += (m - mean) ** 2
	var error := sqrt(spread / maxf(blocks.size() - 1, 1) / blocks.size())
	var slow := sorted.slice(int(n * 0.99)) if n >= 100 else sorted.slice(-1)
	var low := 0.0
	for x in slow:
		low += x / slow.size()
	var median := sorted[n / 2]
	return {"mean_ms": mean, "error_ms": error, "median_ms": median, "p95_ms": sorted[int(0.95 * (n - 1))], "p99_ms": sorted[int(0.99 * (n - 1))],
		"worst_ms": sorted[-1], "fps": 1000.0 / mean, "low_1_fps": 1000.0 / low, "frames": n,
		"hitches": Array(samples).filter(func(x: float) -> bool: return x > 2.0 * median and x > 1000.0 / 60.0).size(),
		"over_60fps": Array(samples).filter(func(x: float) -> bool: return x > 1000.0 / 60.0).size() * 100.0 / n,
		"samples": Array(samples).map(func(x: float) -> float: return snappedf(x, 0.01))}


func _pipelines() -> int:
	var n := 0
	for i in [RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_CANVAS, RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_MESH,
			RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_SURFACE, RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_DRAW,
			RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_SPECIALIZATION]:
		n += int(RenderingServer.get_rendering_info(i))
	return n


func _counters(r: Dictionary, compiled: int) -> Dictionary:
	var shadow := RenderingServer.VIEWPORT_RENDER_INFO_TYPE_SHADOW
	var visible := RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE
	var draws := RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME
	var triangles := RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME
	var tiles: Dictionary = _tileset.get_frame_stats()
	return {"gpu_ms": r.gpu_ms, "render_cpu_ms": r.cpu_ms, "draws": r.draws, "triangles_m": r.triangles_m,
		"draws_seen": RenderingServer.viewport_get_render_info(_viewport, visible, draws),
		"draws_shadows": RenderingServer.viewport_get_render_info(_viewport, shadow, draws),
		"triangles_seen_m": RenderingServer.viewport_get_render_info(_viewport, visible, triangles) / 1e6,
		"triangles_shadows_m": RenderingServer.viewport_get_render_info(_viewport, shadow, triangles) / 1e6,
		"objects": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME),
		"video_memory_mb": r.video_memory_mb,
		"textures_mb": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED) / 1048576.0,
		"meshes_mb": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_BUFFER_MEM_USED) / 1048576.0,
		"memory_mb": OS.get_static_memory_usage() / 1048576.0, "nodes": Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
		"tiles": tiles.get("tiles_rendered", 0), "pipelines_compiled": _pipelines() - compiled}


## What holds the frame rate back.
func _limit(s: Dictionary) -> String:
	var frame: float = s.frame.mean_ms
	if s.profile.gpu_ms > 0.0 and maxf(s.profile.gpu_ms, s.counters.gpu_ms) > 0.8 * frame:
		return "graphics card"
	var scripts := 0.0
	for part in s.profile.parts:
		if part != "Drawing" and part != "Test":
			scripts += s.profile.parts[part]
	# between the frames there is next to nothing to do, but a frame limit is kept there (without a window: 144 per second)
	var frame_ms: float = s.profile.frame_ms - s.profile.parts.get("Test", 0.0)
	var between: float = _zone(s, "Engine: between the frames (input, physics, sound)").ms
	if between > 0.5 * frame_ms:
		return "a frame limit"
	if scripts > 0.5 * frame_ms:
		return "main thread"
	return "drawing commands" if s.counters.render_cpu_ms > 0.5 * frame else "mixed"


# ------------------------------------------------------------------------------------------------- conditions, effects

func _measure_conditions(day: Dictionary) -> void:
	var clock = _main.get_node("CelestialClock")
	var air = _main.get_node("Atmosphere")
	var noon: String = clock.start_utc
	var camera: Camera3D = _cam
	_say("Conditions: day")
	await _scenario("conditions", "day", day)
	_say("Conditions: night")
	clock.start_utc = "2026-06-10T21:30:00Z"
	await _settle()
	await _scenario("conditions", "night", day)
	clock.start_utc = noon
	await _settle()
	_say("Conditions: rain")
	air.precipitation = Precipitation.Type.RAIN
	await _settle()
	await _scenario("conditions", "rain", day)
	air.precipitation = Precipitation.Type.NONE
	for sensor in [["infrared camera", IrisIr.find(get_tree())], ["EO camera", IrisEo.find(get_tree())]]:
		var host: IrisSensorHost = sensor[1]
		if host == null or DisplayServer.get_name() == "headless":
			continue
		_say("Conditions: " + sensor[0])
		_place(day)
		host.set_on(camera, true)
		await _settle()
		await _scenario("conditions", sensor[0], day)
		host.set_on(camera, false)
	await _settle()


## Time for the light and the brightness to follow a change.
func _settle() -> void:
	for i in 5:
		await get_tree().process_frame
	if not _quick:
		await get_tree().create_timer(4.0).timeout


func _measure_effects() -> void:
	var slowest := {}
	for s in _scenarios:
		if s.group == "world" and not s.view.has("seconds") and (slowest.is_empty() or s.frame.mean_ms > slowest.frame.mean_ms):
			slowest = s
	if slowest.is_empty():
		slowest = {"view": _views[0]}
	var view: Dictionary = slowest.view.merged({"seconds": 1.0 if _quick else 3.0})
	_place(view)
	await _wait_loaded()
	var all := await _cost(view)
	for part: String in PARTS + MORE_PARTS:
		_say("Effects: without " + part if part != "half the resolution" else "Effects: at " + part)
		var back := _switch_off(part)
		if not back.is_valid():
			continue
		await _adapt()
		var without := await _cost(view)
		back.call()
		await _adapt()
		# everything on again, before and after: so a slow drift of the computer does not count as an effect
		var again := await _cost(view)
		var ms: float = (all.frame.mean_ms + again.frame.mean_ms) / 2.0 - without.frame.mean_ms
		var error := sqrt((all.frame.error_ms ** 2 + again.frame.error_ms ** 2) / 4.0 + without.frame.error_ms ** 2)
		_costs.append({"name": part, "view": view.name, "ms": ms, "error_ms": maxf(error, absf(all.frame.mean_ms - again.frame.mean_ms) / 2.0),
			"gpu_ms": (all.gpu_ms + again.gpu_ms) / 2.0 - without.gpu_ms, "cpu_ms": (all.cpu_ms + again.cpu_ms) / 2.0 - without.cpu_ms})
		all = again


## Time for what an effect leaves behind (light that was gathered, clouds of the frames before) to go or to come back.
func _adapt() -> void:
	if not _quick:
		await get_tree().create_timer(1.0).timeout


func _cost(view: Dictionary) -> Dictionary:
	var r := await _record(view, 3)
	return {"frame": _frame_times(_samples), "gpu_ms": r.gpu_ms, "cpu_ms": r.cpu_ms}


func _switch_off(part: String) -> Callable:
	match part:
		"haze of the air":
			var effect = _main.get_node("Atmosphere").get_aerial_perspective_effect()
			if effect == null or not effect.enabled:
				return Callable()
			effect.enabled = false
			return func() -> void: effect.enabled = true
		"sea":
			var sea := _main.get_node_or_null("Ocean")
			if sea == null:
				return Callable()
			sea.process_mode = Node.PROCESS_MODE_DISABLED
			return func() -> void: sea.process_mode = Node.PROCESS_MODE_INHERIT
		"lights of the night":
			var lights := _main.get_node_or_null("NightLights")
			if lights == null or not lights.enabled:
				return Callable()
			lights.enabled = false
			return func() -> void: lights.enabled = true
		"contact shadows":
			var setting := IrisGlobalSettings.CONTACT_SHADOWS + "enabled"
			if not ProjectSettings.get_setting(setting, false):
				return Callable()
			ProjectSettings.set_setting(setting, false)
			return func() -> void: ProjectSettings.set_setting(setting, true)
		"grass, bushes and stones":
			var cover := _main.get_node_or_null("GroundCover")
			if cover == null or not cover.enabled:
				return Callable()
			cover.enabled = false
			return func() -> void: cover.enabled = true
		"wind in the plants":
			var wind := _main.get_node_or_null("PlantWind")
			if wind == null or not wind.enabled:
				return Callable()
			wind.enabled = false
			return func() -> void: wind.enabled = true
		"rooms behind windows":
			var rooms := _main.get_node_or_null("FacadeRooms")
			if rooms == null or not rooms.enabled:
				return Callable()
			rooms.enabled = false
			return func() -> void: rooms.enabled = true
	return super(part)


# ------------------------------------------------------------------------------------------------- Sen

func _measure_sen() -> void:
	_say("Sen: finding the host")
	if not await _connect_host():
		return
	var names := IrisPerformanceHost.new()  # (only for the names of the buses)
	names.use(_number)
	var query := "SELECT * FROM %s" % names.bus
	var control: IrisSenControl = _main.get_node("IrisSenControl")
	var entities: BaseEntityManager = _main.get_node("BaseEntityManager")
	var problem: String = await control.add_query(query)
	if not problem.is_empty():
		_problems.append("Sen: " + problem)
	# the entities as cubes in any case: their models are not what is measured
	var models := entities.entity_models
	entities.entity_models = {} as Dictionary[String, String]
	entities.verbose = false
	for n in ["IgRequestManager", "IgViewManager"]:
		_main.get_node(n).verbose = false
	var sen: SenClient = get_node(^"/root/Sen")
	var clock := sen.open("SELECT * FROM %s" % names.clock_bus)
	names.free()
	clock.object_added.connect(func(o: SenObject) -> void:
		o.property_changed.connect(func(property: StringName, value: Variant) -> void:
			if property == &"sensorObject":
				_clock_ages.append((Time.get_unix_time_from_system() - float(str(value))) * 1000.0)))
	await _ask({"do": "clock", "on": true})
	# Looking down on the middle from the south: all aircraft fly in the picture
	var ground := _height(0, 0)
	if is_nan(ground):
		ground = float(_views[0].h) - 230.0
	var p := _at(0, -2600)
	var view := {"name": "sky over the district", "lat": p.x, "lon": p.y, "h": ground + 1100.0, "heading": 0.0, "pitch": -12.0}
	_say("Sen: no aircraft")
	var idle := await _sen_scenario("no aircraft", view, 0)
	var crowds: Array = [20, 60] if _quick else CROWDS
	var rows := []
	for count: int in crowds:
		_say("Sen: %d aircraft" % count)
		var come := await _crowd(count, ground, entities)
		var row := await _sen_scenario("%d aircraft" % count, view, count)
		row.merge(come)
		row["ms_more"] = row.frame_ms - idle.frame_ms
		rows.append(row)
	_sen["idle"] = idle
	_sen["crowds"] = rows
	_say("Sen: all aircraft go")
	var from := Time.get_ticks_usec()
	await _ask({"do": "entities", "count": 0})
	await _until(func() -> bool: return entities.get_entities().is_empty(), 20.0)
	_sen["go"] = {"count": crowds[-1], "seconds": (Time.get_ticks_usec() - from) / 1e6}
	await _measure_requests(view, ground)
	await _measure_views(view, ground)
	await _measure_battle(view, ground, entities)
	await _ask({"do": "clock", "on": false})
	clock.close()
	control.remove_query(query)
	entities.entity_models = models
	_stop_host()


## Aircraft are published until there are `count`: how long until Iris shows them all, and its longest frame meanwhile.
func _crowd(count: int, ground: float, entities: BaseEntityManager) -> Dictionary:
	var before := entities.get_entities().size()
	var from := Time.get_ticks_usec()
	var longest := [0.0, from]
	var watch := func() -> void:
		var now := Time.get_ticks_usec()
		longest[0] = maxf(longest[0], (now - longest[1]) / 1000.0)
		longest[1] = now
	get_tree().process_frame.connect(watch)
	await _ask({"do": "entities", "count": count, "rate": RATE, "lat": _middle.x, "lon": _middle.y, "h": ground})
	var shown := await _until(func() -> bool: return entities.get_entities().size() >= count, 60.0)
	get_tree().process_frame.disconnect(watch)
	if not shown:
		_problems.append("Sen: %d of %d aircraft arrived" % [entities.get_entities().size(), count])
	return {"came": count - before, "come_s": (Time.get_ticks_usec() - from) / 1e6, "come_worst_ms": longest[0]}


func _sen_scenario(what: String, view: Dictionary, count: int) -> Dictionary:
	_place(view)
	await _wait_loaded()
	_clock_ages.clear()
	var before := await _ask({"do": "sent"})
	var manager: BaseEntityManager = _main.get_node("BaseEntityManager")
	var taken_before: Dictionary = manager.get_entity_stats()
	var from := Time.get_ticks_usec()
	var s := await _scenario("sen", what, view)
	var seconds := (Time.get_ticks_usec() - from) / 1e6
	var taken: Dictionary = manager.get_entity_stats()
	var after := await _ask({"do": "sent"})
	var row := {"scenario": s.id, "aircraft": count, "frame_ms": s.frame.mean_ms, "updates_sent_per_s": 0.0}
	if after.has("updates") and before.has("updates"):
		row.updates_sent_per_s = (after.updates - before.updates) / maxf(after.seconds - before.seconds, 0.001)
	var updates := _zone(s, "Sen: entity updates")
	row["updates_per_s"] = updates.calls * 1000.0 / maxf(s.profile.frame_ms, 0.001)
	row["update_us"] = s.profile.scale * updates.ms * 1000.0 / maxf(updates.calls, 0.001) if updates.calls > 0.0 else 0.0
	if taken.get("native", false) and taken.has("updates"):
		# Updates are taken in C++ (SenEntityStates), outside the scripts the profiler sees: it counts them itself, and says
		# how long after the host committed them they arrived
		row["updates_per_s"] = (float(taken.updates) - float(taken_before.get("updates", 0))) / maxf(seconds, 0.001)
		row["update_delay_ms"] = {"mean": taken.get("mean_delay_ms", 0.0), "worst": taken.get("max_delay_ms", 0.0)}
	row["sen_ms"] = s.profile.scale * s.profile.parts.get("Sen", 0.0)
	row["entities_ms"] = s.profile.scale * s.profile.parts.get("Entities", 0.0)
	row["requests_ms"] = s.profile.scale * s.profile.parts.get("Requests", 0.0)
	if _clock_ages.size() > 0:
		row["update_age_ms"] = _spread(_clock_ages)
	return row


## Time and calls per frame of a zone, wherever it was entered.
static func _zone(s: Dictionary, zone: String) -> Dictionary:
	var out := {"ms": 0.0, "calls": 0.0}
	for row in s.profile.cpu:
		if row.path == zone or row.path.ends_with("/" + zone):
			out.ms += row.ms
			out.calls += row.calls
	return out


static func _spread(values: Array) -> Dictionary:
	if values.is_empty():
		return {}
	var v := values.duplicate()
	v.sort()
	var mean := 0.0
	for x in v:
		mean += x / v.size()
	return {"mean": mean, "median": v[v.size() / 2], "p95": v[int(0.95 * (v.size() - 1))], "worst": v[-1], "count": v.size()}


func _measure_requests(view: Dictionary, ground: float) -> void:
	_say("Sen: requests")
	var points := []
	for i in 40:
		var q := _at(-60.0 + 17.0 * (i % 8), -60.0 + 23.0 * (i / 8))
		points.append([q.x, q.y, ground + 60.0])
	_place(view)
	await _wait_loaded()
	var found := await _ask({"do": "find"})
	if found.has("error"):
		_problems.append("Sen: " + found.error)
		return
	var few := 10 if _quick else 100
	var many := 60 if _quick else 2000
	var calls := []
	for what in ["height", "sight"]:
		var name_of: String = {"height": "Height of the terrain", "sight": "Line of sight"}[what]
		for together in [1, 100]:
			var count := few if together == 1 else many
			var r := await _ask({"do": "requests", "what": what, "count": count, "together": together, "points": points}, 120.0)
			if r.has("error"):
				_problems.append("Sen: %s: %s" % [name_of, r.error])
			var row := {"what": name_of, "together": together, "count": count, "failed": r.get("failed", 0), "ms": _spread(r.get("ms", []))}
			if r.has("seconds"):
				row["per_second"] = count / maxf(r.seconds, 0.001)
			calls.append(row)
	_sen["calls"] = calls
	await _ask({"do": "persistent", "height": 25, "sight": 25, "points": points})
	var requests: IgRequestManager = _main.get_node("IgRequestManager")
	await _until(func() -> bool: return requests.get_persistent_requests().size() + requests.get_line_of_sight_requests().size() >= 50, 10.0)
	_sen["standing"] = await _sen_scenario("50 standing requests", view, 0)
	await _ask({"do": "persistent", "height": 0, "sight": 0, "points": points})


func _measure_views(view: Dictionary, ground: float) -> void:
	var manager: IgViewManager = _main.get_node("IgViewManager")
	var rows := []
	for count in ([1, 2] if _quick else [1, 2, 4]):
		_say("Sen: %d views of the host" % count)
		var views := []
		for i in count:
			var p := _at([0, -500, 500, 0][i], [-900, 0, 0, 900][i])
			views.append({"lat": p.x, "lon": p.y, "h": ground + 200.0, "heading": [0.0, 90.0, 270.0, 180.0][i], "pitch": -10.0})
		await _ask({"do": "views", "views": views})
		await _until(func() -> bool: return manager.get_views().size() == count, 10.0)
		await get_tree().process_frame
		var row := await _sen_scenario("%d host view%s" % [count, "s" if count > 1 else ""], view, 0)
		row["views"] = count
		rows.append(row)
	_sen["views"] = rows
	await _ask({"do": "views", "views": []})
	await _until(func() -> bool: return manager.get_views().is_empty(), 10.0)


## The demo of the effects: afterburners, missiles, smoke, explosions. Iris publishes it itself.
func _measure_battle(view: Dictionary, ground: float, entities: BaseEntityManager) -> void:
	_say("Sen: a battle")
	var demo := IrisEffectsDemo.new()
	demo.name = "Battle"
	add_child(demo)
	_place(view)
	if demo.start(entities, null, 0.0, PackedFloat64Array([_middle.x, _middle.y, ground])) == OK:
		if not _quick:
			await get_tree().create_timer(8.0).timeout
		_sen["battle"] = await _sen_scenario("battle with effects", view, 0)
	demo.stop()
	demo.queue_free()


func _until(done: Callable, seconds: float) -> bool:
	var until := Time.get_ticks_msec() + seconds * 1000.0 * (6.0 if _quick else 1.0)
	while not done.call():
		if Time.get_ticks_msec() > until:
			return false
		await get_tree().process_frame
	return true


# ------------------------------------------------------------------------------------------------- the host's process

func _start_host() -> void:
	if option("--inside") != null:
		return
	_server = TCPServer.new()
	if _server.listen(0, "127.0.0.1") != OK:
		return
	var args: PackedStringArray = ["--headless"]
	if not OS.has_feature("template"):
		args.append_array(["--path", ProjectSettings.globalize_path("res://")])
	args.append_array(["--", "--performance-host=%d" % _server.get_local_port(), "--tileset="])
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--config="):
			args.append(arg)
	_number = _server.get_local_port()
	_host_pid = OS.create_process(OS.get_executable_path(), args)


func _connect_host() -> bool:
	if _server != null and _host_pid > 0:
		await _until(func() -> bool:
			if _socket == null and _server.is_connection_available():
				_socket = _server.take_connection()
			return _socket != null, 30.0)
		if _socket != null:
			var hello := await _ask({"do": "hello"})
			var found := await _ask({"do": "find"}, 60.0)
			if not hello.has("error") and not found.has("error"):
				_sen["host"] = "a second process, over Sen's network"
				return true
		_stop_host()
		_problems.append("Sen: the host's process and Iris did not find each other (a firewall?). The host ran inside Iris instead: its own work is part of the frames.")
	_host = IrisPerformanceHost.new()
	add_child(_host)
	_host.use(_number)
	_sen["host"] = "inside Iris"
	return true


func _stop_host() -> void:
	if _socket != null:
		_socket.put_data((JSON.stringify({"id": 0, "do": "quit"}) + "\n").to_utf8_buffer())
		_socket = null
	elif _host_pid > 0 and OS.is_process_running(_host_pid):
		OS.kill(_host_pid)
	_host_pid = -1
	_server = null


func _exit_tree() -> void:
	_stop_host()


## Has the host do something and waits for the answer.
func _ask(command: Dictionary, seconds := 60.0) -> Dictionary:
	if _host != null:
		return await _host.run(command)
	if _socket == null:
		return {"error": "no host"}
	_command += 1
	var id := _command
	_socket.put_data((JSON.stringify(command.merged({"id": id})) + "\n").to_utf8_buffer())
	if not await _until(func() -> bool: return _answers.has(id), seconds):
		return {"error": "the host did not answer"}
	var answer: Dictionary = _answers[id]
	_answers.erase(id)
	return answer


func _listen() -> void:
	if _socket == null:
		return
	_socket.poll()
	var n := _socket.get_available_bytes()
	if n > 0:
		_text += _socket.get_utf8_string(n)
	while "\n" in _text:
		var line := _text.get_slice("\n", 0)
		_text = _text.substr(line.length() + 1)
		var answer = JSON.parse_string(line)
		if answer is Dictionary:
			_answers[int(answer.id)] = answer


# ------------------------------------------------------------------------------------------------- results

func _finish() -> void:
	_say("Writing the report")
	var run := {"schema": SCHEMA, "version": SCHEMA_VERSION,
		"run": {"when": _started, "label": str(option("--label")) if option("--label") != null else "", "iris": _iris_version(),
			"seconds": Time.get_ticks_msec() / 1000.0, "quick": _quick, "engine_passes": _profiler.engine_passes, "groups": _groups},
		"computer": _computer(), "problems": _problems,
		"start": {"milestones": IrisProfiler.milestones, "terrain_s": _load_seconds, "memory_peak_mb": OS.get_static_memory_peak_usage() / 1048576.0},
		"scenarios": _scenarios, "effects": _costs, "sen": _sen}
	IrisPerformanceReport.round_numbers(run)
	run["metrics"] = IrisPerformanceReport.metrics(run)
	_save("run.json", JSON.stringify(run, " ", false))
	_save("trace.json", JSON.stringify(IrisPerformanceReport.trace(run)))
	_save("report.html", IrisPerformanceReport.html(run, _baseline, _folder))
	print(IrisPerformanceReport.text(run, _baseline))
	var report := _folder.path_join("report.html")
	print("Iris %s: %s" % [_key, report])
	if DisplayServer.get_name() != "headless" and not _quick:
		OS.shell_open(report)
	get_tree().quit(0)


## version.txt of a release, or the commit of a clone.
static func _iris_version() -> String:
	var file := OS.get_executable_path().get_base_dir().path_join("version.txt")
	if OS.has_feature("template"):
		return FileAccess.get_file_as_string(file).strip_edges() if FileAccess.file_exists(file) else ""
	var out := []
	OS.execute("git", ["-C", ProjectSettings.globalize_path("res://"), "describe", "--always", "--dirty"], out)
	return str(out[0]).strip_edges() if not out.is_empty() else ""


## The run to compare with (see --baseline), {} if there is none.
func _find_baseline() -> Dictionary:
	var given = option("--baseline")
	if given == "none":
		return {}
	if given != null:
		var run = JSON.parse_string(FileAccess.get_file_as_string(str(given)))
		if run is Dictionary and run.get("schema") == SCHEMA:
			return run
		_problems.append("The run to compare with could not be read: %s" % given)
		return {}
	var here := _computer()
	var folder := _folder.get_base_dir()
	var names := Array(DirAccess.get_directories_at(folder))
	names.sort()
	names.reverse()
	for n: String in names:
		var file := folder.path_join(n).path_join("run.json")
		if not FileAccess.file_exists(file):
			continue
		var run = JSON.parse_string(FileAccess.get_file_as_string(file))
		if run is Dictionary and run.get("schema") == SCHEMA and int(run.version) == SCHEMA_VERSION and run.run.quick == _quick \
				and ["graphics_card", "processor", "window", "scale_3d", "tileset"].all(func(k: String) -> bool: return run.computer[k] == here[k]):
			return run
	return {}
