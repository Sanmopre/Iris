extends SceneTree
## Performance benchmark (windowed, vsync off):
##   godot --path project -s res://tests/bench.gd --resolution 1920x1080 -- [scenarios] [options] [shots=<dir>]
## scenarios (comma separated, default all): start, town, coast, fly, spin
## options (comma separated, for A/B tests): noshadow, nossao, nossil, noglow, noclouds, noocean, nofsr, nophysics, notreeshadow, shadowfilter=<0-5>, shadowdist=<m>, worst, url=<tileset.json>, utc=<ISO time, default 2026-12-04T14:00:00Z>, sse=<n>, treerange=<m>
##
## Each still scenario waits until the tiles have loaded, then records 300 frames. The fly and spin scenarios record the
## frames while the camera moves (tile loading included), so their p99 / max show the hitches.
## Per scenario it prints: frame time avg / p50 / p95 / p99 / max (ms), fps, GPU time, render-thread CPU time, the
## time spent in _process (all scripts, the tileset update included), draw calls, objects, primitives (millions), and the tileset's own work.

const SCENARIOS := {
	"start": {"lat": 37.252, "lon": -6.934, "h": 380.0, "heading": 310.0, "pitch": -20.0},
	"town": {"lat": 37.2595, "lon": -6.95, "h": 180.0, "heading": 300.0, "pitch": -18.0},
	"coast": {"lat": 37.1745, "lon": -6.962, "h": 62.0, "heading": 200.0, "pitch": -12.0},
	# 20 s at 120 m/s, 300 m above the town, heading west-north-west
	"fly": {"lat": 37.262, "lon": -6.925, "h": 350.0, "heading": 290.0, "pitch": -15.0, "speed": 120.0, "seconds": 20.0},
	# 10 s turning at 72 deg/s above the town
	"spin": {"lat": 37.2595, "lon": -6.95, "h": 180.0, "heading": 300.0, "pitch": -18.0, "turn": 72.0, "seconds": 10.0},
}

var main: Node
var cam
var ts: Cesium3DTileset
var vp_rid: RID
var _t_first := 0
var _t_scripts := 0.0  # ms: from the first to the last _process of the frame (all scripts + the tileset update)


class _Mark extends Node:
	var on_process: Callable
	func _process(_d: float) -> void:
		on_process.call()


func _initialize() -> void:
	run.call_deferred()


func _opt(opts: PackedStringArray, key: String, default := "") -> String:
	for o in opts:
		if o == key:
			return "1"
		if o.begins_with(key + "="):
			return o.substr(key.length() + 1)
	return default


func run() -> void:
	var args := OS.get_cmdline_user_args()
	var names: PackedStringArray = args[0].split(",") if args.size() > 0 and args[0] != "all" else PackedStringArray(SCENARIOS.keys())
	var opts: PackedStringArray = args[1].split(",") if args.size() > 1 else PackedStringArray()
	var shots := ""
	for a in args:
		if a.begins_with("shots="):
			shots = a.substr(6)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	vp_rid = root.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp_rid, true)

	main = load("res://main.tscn").instantiate()
	cam = main.get_node("GeoCamera")
	cam.fly_controls = false
	var first: Dictionary = SCENARIOS[names[0]]
	_place(first)
	main.get_node("WeatherPanel").start_visible = false
	ts = main.get_node("CesiumGeoreference/LocalTileset")
	var env: Environment = main.get_node("WorldEnvironment").environment
	if _opt(opts, "noshadow") != "":
		main.get_node("Sun").shadow_enabled = false
	if _opt(opts, "nossao") != "":
		env.ssao_enabled = false
	if _opt(opts, "nossil") != "":
		env.ssil_enabled = false
	if _opt(opts, "noglow") != "":
		env.glow_enabled = false
	if _opt(opts, "noclouds") != "":
		main.get_node("VolumetricClouds").free()
	if _opt(opts, "noocean") != "":
		main.get_node("Ocean").free()
	if _opt(opts, "nofsr") != "":
		root.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	if _opt(opts, "nophysics") != "":
		ts.create_physics_meshes = false
	# The sun follows the clock: a fixed time, so runs at different hours compare (shadows change with the sun)
	var clock = main.get_node("CelestialClock")
	clock.start_utc = _opt(opts, "utc", "2026-12-04T14:00:00Z")
	clock.paused = true
	var url := _opt(opts, "url")
	if url != "":
		ts.url = url
	var sse := _opt(opts, "sse")
	if sse != "":
		ts.maximum_screen_space_error = float(sse)
	if _opt(opts, "notreeshadow") != "":
		node_added.connect(func(n: Node) -> void:
			if n is MultiMeshInstance3D:
				n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	var sf := _opt(opts, "shadowfilter")
	if sf != "":
		RenderingServer.directional_soft_shadow_filter_set_quality(int(sf))
	var sd := _opt(opts, "shadowdist")
	if sd != "":
		main.get_node("Sun").directional_shadow_max_distance = float(sd)
	var tr := _opt(opts, "treerange")
	if tr != "":
		node_added.connect(func(n: Node) -> void:
			if n is MultiMeshInstance3D:
				n.visibility_range_end = float(tr)
				n.visibility_range_end_margin = float(tr) * 0.25
				n.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF)
	var mark_first := _Mark.new()
	mark_first.process_priority = -100000
	mark_first.on_process = func() -> void: _t_first = Time.get_ticks_usec()
	var mark_last := _Mark.new()
	mark_last.process_priority = 100000
	mark_last.on_process = func() -> void: _t_scripts = (Time.get_ticks_usec() - _t_first) / 1000.0
	root.add_child(mark_first)
	root.add_child(main)
	root.add_child(mark_last)
	var ls := main.get_node_or_null("LoadingScreen")

	print("BENCH %s  %dx%d  opts=%s" % [OS.get_name(), root.size.x, root.size.y, ",".join(opts)])
	print("BENCH scenario |  avg  p50  p95  p99   max ms |  fps | gpu  rcpu scr  ms | draws (shadow)  Mprim | view load nodes ms | tiles")
	for n in names:
		var s: Dictionary = SCENARIOS[n]
		_place(s)
		var t0 := Time.get_ticks_msec()
		await _wait_loaded()
		var load_s := (Time.get_ticks_msec() - t0) / 1000.0
		if ls != null:
			ls.visible = false
		for i in 60:
			await process_frame
		var r := await _record(s)
		r["load_s"] = load_s
		_report(n, r)
		if shots != "":
			root.get_texture().get_image().save_png(shots.path_join("%s.png" % n))
	quit()


func _place(s: Dictionary) -> void:
	cam.latitude = s.lat
	cam.longitude = s.lon
	cam.height = s.h
	cam.heading = s.heading
	cam.pitch = s.pitch
	if cam.is_node_ready():
		cam.apply_now()  # GeoCamera moves the origin only through apply_now() / move_local()


func _wait_loaded() -> void:
	var t := Time.get_ticks_msec()
	var quiet := 0
	while quiet <= 60 and Time.get_ticks_msec() - t < 180000:
		await process_frame
		var st: Dictionary = ts.get_frame_stats()
		quiet = quiet + 1 if int(st.get("load_queue", 0)) == 0 and int(st.get("tiles_created", 0)) == 0 else 0


func _record(s: Dictionary) -> Dictionary:
	var moving: bool = s.has("seconds")
	var n := 300
	var frames := PackedFloat32Array()
	var sums := {"gpu": 0.0, "rcpu": 0.0, "proc": 0.0, "draws": 0.0, "shadow_draws": 0.0, "objs": 0.0, "prims": 0.0, "view": 0.0, "load": 0.0, "nodes": 0.0, "tiles": 0.0}
	var count := 0
	var detail: Array[PackedFloat32Array] = []  # per frame, for the worst-frame report
	var start := Time.get_ticks_usec()
	var last := start
	var m_per_deg_lat := 111132.0
	var m_per_deg_lon := 111320.0 * cos(deg_to_rad(float(s.lat)))
	while true:
		await process_frame
		var now := Time.get_ticks_usec()
		var dt := (now - last) / 1000000.0
		var elapsed := (now - start) / 1000000.0
		last = now
		if moving:
			if elapsed >= float(s.seconds):
				break
			if s.has("speed"):
				var hd := deg_to_rad(float(s.heading))
				var d := float(s.speed) * dt
				cam.latitude += d * cos(hd) / m_per_deg_lat
				cam.longitude += d * sin(hd) / m_per_deg_lon
				cam._apply_position()  # moves the origin; GeoViews updates the tiles later this frame
			if s.has("turn"):
				cam.heading = fmod(cam.heading + float(s.turn) * dt, 360.0)
		elif count >= n:
			break
		if count > 0:  # the first sample includes the wait
			frames.append(dt * 1000.0)
		count += 1
		sums.gpu += RenderingServer.viewport_get_measured_render_time_gpu(vp_rid)
		sums.rcpu += RenderingServer.viewport_get_measured_render_time_cpu(vp_rid) + RenderingServer.get_frame_setup_time_cpu()
		sums.proc += _t_scripts
		sums.draws += RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
		sums.objs += RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME)
		sums.shadow_draws += RenderingServer.viewport_get_render_info(vp_rid, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_SHADOW, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME)
		sums.prims += RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
		var st: Dictionary = ts.get_frame_stats()
		sums.view += float(st.get("view_ms", 0.0))
		sums.load += float(st.get("load_ms", 0.0))
		sums.nodes += float(st.get("nodes_ms", 0.0))
		sums.tiles += float(st.get("tiles_rendered", 0))
		if count > 1:
			detail.append(PackedFloat32Array([dt * 1000.0, _t_scripts, float(st.get("load_ms", 0.0)),
					float(st.get("create_mesh_ms", 0.0)), float(st.get("create_multimesh_ms", 0.0)),
					float(st.get("create_collision_ms", 0.0)), float(st.get("create_max_tile_ms", 0.0)),
					float(st.get("tiles_created", 0)), float(st.get("nodes_ms", 0.0)), float(st.get("view_ms", 0.0)),
					RenderingServer.viewport_get_measured_render_time_gpu(vp_rid),
					RenderingServer.viewport_get_measured_render_time_cpu(vp_rid) + RenderingServer.get_frame_setup_time_cpu()]))
	var r := {"frames": frames, "detail": detail}
	for k in sums:
		r[k] = sums[k] / maxf(count, 1)
	return r


func _report(name: String, r: Dictionary) -> void:
	var f: PackedFloat32Array = r.frames
	var sorted := f.duplicate()
	sorted.sort()
	var avg := 0.0
	for v in f:
		avg += v
	avg /= maxf(f.size(), 1)
	var pct := func(p: float) -> float: return sorted[clampi(int(p * (sorted.size() - 1)), 0, sorted.size() - 1)]
	print("BENCH %-8s | %4.1f %4.1f %4.1f %4.1f %5.1f    | %4.0f | %4.1f %4.1f %4.1f    | %5.0f (%5.0f) %5.2f | %4.2f %4.2f %4.2f    | %5.0f  (load %.0f s)" % [
		name, avg, pct.call(0.5), pct.call(0.95), pct.call(0.99), sorted[sorted.size() - 1], 1000.0 / avg,
		r.gpu, r.rcpu, r.proc, r.draws, r.shadow_draws, r.prims / 1e6, r.view, r.load, r.nodes, r.tiles, r.load_s])
	if _opt(OS.get_cmdline_user_args()[1].split(",") if OS.get_cmdline_user_args().size() > 1 else PackedStringArray(), "worst") != "":
		_report_worst(r.detail)


## The slowest frames, with where their time went. Note: tile work shows in the frame it ran in, and the frame time
## is measured at the following process_frame, so a spike may show one row later.
func _report_worst(detail: Array) -> void:
	var order := range(detail.size())
	order.sort_custom(func(a, b): return detail[a][0] > detail[b][0])
	print("BENCH   worst: frame  scr  load (mesh  mm   col  maxtile  n)  nodes view | gpu  rcpu")
	for i in order.slice(0, 8):
		var d: PackedFloat32Array = detail[i]
		print("BENCH   %4d  %6.1f %5.1f %5.1f (%5.1f %5.1f %5.1f %6.1f %3d) %5.1f %4.1f | %4.1f %5.1f" % [
				i, d[0], d[1], d[2], d[3], d[4], d[5], d[6], int(d[7]), d[8], d[9], d[10], d[11]])
