extends SceneTree
## Windowed test of multi-view rendering with cameras attached to Sen entities: three F-18s in
## formation over Madrid (the simple_planes recording), each followed by a chase GeoViewCamera in
## its own SubViewport (scenarios/formation_madrid.tscn), under the main GeoCamera view.
##   godot --path project -s res://tests/test_formation.gd --resolution 1600x900 -- [options]
## Options: shots=<dir> (save views), seconds=<measured time, 40>, replay=<recording dir> (starts
## the replay itself with replay_a400.bat once the tiles are loaded, and stops it at the end),
## dr.<property>=<value> (BaseEntityManager dead reckoning, e.g. dr.orientation_convergence_time=0.5).
## Without replay=, start the replay yourself (it lasts ~145 s).
##
## In every chase view, each aircraft's screen position is sampled every frame (what was just
## rendered). Jitter is the second difference of that position (pixels): constant motion gives 0,
## a camera that lags its anchor by a frame or entities placed in a different order give
## frame-to-frame jumps. The followed aircraft must stay put in its own view, and its wingmen
## must move smoothly.

## Limits (pixels in a view): the followed aircraft, and the others.
const MAX_ANCHOR_RMS := 0.25
const MAX_ANCHOR_PEAK := 1.5
const MAX_WINGMAN_RMS := 0.5
const MAX_WINGMAN_PEAK := 6.0
## Frames longer than this (seconds) are hitches: the second difference across them says nothing
## about jitter, so the measurement restarts after them.
const HITCH := 0.1

var _failures := 0
var _replay_pid := -1


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  ", "ok  " if ok else "FAIL", " ", what)
	if not ok:
		_failures += 1


func _now() -> float:
	return Time.get_ticks_usec() * 1e-6


func run() -> void:
	var options := {}
	for arg in OS.get_cmdline_user_args():
		var parts := arg.split("=", true, 1)
		options[parts[0]] = parts[1] if parts.size() > 1 else ""
	var shots: String = options.get("shots", "")
	var seconds := float(options.get("seconds", "40"))
	if shots != "":
		DirAccess.make_dir_recursive_absolute(shots)

	var main: Node = load("res://scenarios/formation_madrid.tscn").instantiate()
	main.get_node("CelestialClock").paused = true
	main.get_node("DebugPanel").start_visible = false
	root.add_child(main)
	var manager: BaseEntityManager = main.get_node("BaseEntityManager")
	manager.verbose = false
	# dr.<BaseEntityManager dead-reckoning property>=<value>, e.g. dr.orientation_convergence_time=0.5
	for key in options:
		if key.begins_with("dr."):
			manager.set(key.trim_prefix("dr."), float(options[key]))
			print("  %s = %s" % [key.trim_prefix("dr."), manager.get(key.trim_prefix("dr."))])
	var views: EntityViews = main.get_node("EntityViews")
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
	if options.has("replay"):
		_start_replay(options["replay"])

	print("== waiting for three aircraft")
	start = _now()
	while _now() - start < 120.0:
		await process_frame
		if _ready_aircraft(manager).size() >= 3 and views.get_entities().all(func(e): return e != null):
			break
	var aircraft := _ready_aircraft(manager)
	check(aircraft.size() >= 3, "%d aircraft (%s)" % [aircraft.size(), ", ".join(aircraft.map(func(e): return e.display_name))])
	if aircraft.size() < 3:
		_finish()
		return
	for e in aircraft:
		e.proxy.spatial_changed.connect(_on_spatial.bind(e.display_name))
	for i in 60: # dead reckoning settles
		await process_frame

	print("== measuring %.0f s" % seconds)
	var cameras := views.get_cameras()
	var anchors: Array = views.get_entities()
	# Per (view, aircraft): last two screen positions, sum of squares, peak, count
	var stats := {}
	var frame_times := PackedFloat64Array()
	var hitches := 0
	var last := _now()
	var t0 := last
	var next_shot := 2.0
	var shot := 0
	while _now() - t0 < seconds:
		await process_frame
		var now := _now()
		var dt := now - last
		frame_times.append(dt)
		last = now
		# A hitch (a long frame) breaks the frame-to-frame comparison: restart after it
		if dt > HITCH:
			hitches += 1
			for key in stats:
				stats[key].p1 = null
				stats[key].p2 = null
			continue
		for v in cameras.size():
			var cam := cameras[v]
			for e in aircraft:
				if not is_instance_valid(e):
					continue
				var key := "%d/%s" % [v, e.display_name]
				var s: Dictionary = stats.get(key, {p1 = null, p2 = null, sum2 = 0.0, peak = 0.0, n = 0,
						anchor = anchors[v] == e, view = v, name = e.display_name})
				stats[key] = s
				var p := cam.unproject_position(e.global_position)
				# Only while it is on screen (off-screen projections near the camera plane explode)
				if cam.is_position_behind(e.global_position) or not cam.get_viewport().get_visible_rect().has_point(p):
					s.p1 = null
					s.p2 = null
					continue
				if s.p1 != null and s.p2 != null:
					var jerk: float = (p - 2.0 * s.p1 + s.p2).length()
					s.sum2 += jerk * jerk
					s.peak = maxf(s.peak, jerk)
					s.n += 1
				s.p2 = s.p1
				s.p1 = p
		if shots != "" and now - t0 >= next_shot:
			var path := shots.path_join("formation_%02d.png" % shot)
			root.get_texture().get_image().save_png(path)
			print("  saved ", path)
			shot += 1
			next_shot += seconds / 4.0

	var sorted := frame_times.duplicate()
	sorted.sort()
	print("  frames %d, frame time mean %.1f ms, p99 %.1f ms, max %.1f ms, %d hitches over %.0f ms (skipped)" % [
			frame_times.size(), 1000.0 * _mean(frame_times), 1000.0 * sorted[int(sorted.size() * 0.99)],
			1000.0 * sorted[-1], hitches, 1000.0 * HITCH])
	print("== updates (arrival intervals, and how far each lands from the previous one extrapolated)")
	for aircraft_name in _updates:
		var u: Dictionary = _updates[aircraft_name]
		if u.n < 2:
			continue
		var mean_dt: float = u.sum_dt / u.n
		print("  %-8s %d updates (+%d repeats), every %.1f ms (sd %.1f ms), miss rms %.2f m, peak %.2f m (= %.1f ms at its speed)" % [
				aircraft_name, u.n, u.repeats, 1000.0 * mean_dt, 1000.0 * sqrt(maxf(u.sum_dt2 / u.n - mean_dt * mean_dt, 0.0)),
				sqrt(u.sum_miss2 / u.n), u.peak_miss, 1000.0 * sqrt(u.sum_miss2 / u.n) / maxf(u.speed, 1.0)])
	print("== jitter (pixels, second difference of the screen position per frame)")
	var keys := stats.keys()
	keys.sort()
	for key in keys:
		var s: Dictionary = stats[key]
		if s.n < 10:
			print("  view %d  %-8s  not in view" % [s.view + 1, s.name])
			continue
		var rms := sqrt(s.sum2 / s.n)
		var what := "view %d (%s)  %-8s %s  rms %.3f px  peak %.2f px  (%d frames)" % [s.view + 1,
				anchors[s.view].display_name if is_instance_valid(anchors[s.view]) else "?", s.name,
				"followed" if s.anchor else "wingman ", rms, s.peak, s.n]
		if s.anchor:
			check(rms <= MAX_ANCHOR_RMS and s.peak <= MAX_ANCHOR_PEAK, what)
		else:
			check(rms <= MAX_WINGMAN_RMS and s.peak <= MAX_WINGMAN_PEAK, what)
	_finish()


var _updates := {} # name -> arrival statistics


## Records when each spatial update arrives and how far it lands from the previous update
## extrapolated (FPW) to its arrival: what the dead reckoning has to absorb.
func _on_spatial(spatial, aircraft_name: String) -> void:
	var value: Dictionary = spatial.get("value", {})
	var loc: Dictionary = value.get("worldLocation", {})
	var vel: Dictionary = value.get("velocityVector", {})
	var acc: Dictionary = value.get("accelerationVector", {})
	var p := PackedFloat64Array([loc.get("x", 0.0), loc.get("y", 0.0), loc.get("z", 0.0)])
	var v := Vector3(vel.get("xVelocity", 0.0), vel.get("yVelocity", 0.0), vel.get("zVelocity", 0.0))
	var a := Vector3(acc.get("xAcceleration", 0.0), acc.get("yAcceleration", 0.0), acc.get("zAcceleration", 0.0))
	var now := _now()
	var u: Dictionary = _updates.get(aircraft_name, {n = 0, sum_dt = 0.0, sum_dt2 = 0.0, sum_miss2 = 0.0,
			peak_miss = 0.0, speed = 0.0, last = null, repeats = 0})
	_updates[aircraft_name] = u
	if u.last != null and spatial == u.last.raw:
		u.repeats += 1 # the dead reckoner ignores these
		return
	if u.last != null:
		var dt: float = now - u.last.t
		var predicted: Vector3 = u.last.v * dt + u.last.a * 0.5 * dt * dt
		var moved := Vector3(p[0] - u.last.p[0], p[1] - u.last.p[1], p[2] - u.last.p[2])
		var miss := (moved - predicted).length()
		u.n += 1
		u.sum_dt += dt
		u.sum_dt2 += dt * dt
		u.sum_miss2 += miss * miss
		u.peak_miss = maxf(u.peak_miss, miss)
		u.speed = v.length()
	u.last = {t = now, p = p, v = v, a = a, raw = spatial}


func _ready_aircraft(manager: BaseEntityManager) -> Array:
	var result := manager.get_entities("rpr.Aircraft").filter(func(e): return e.has_spatial)
	result.sort_custom(func(a, b): return a.display_name.naturalnocasecmp_to(b.display_name) < 0)
	return result


func _mean(values: PackedFloat64Array) -> float:
	var total := 0.0
	for v in values:
		total += v
	return total / maxf(values.size(), 1)


func _start_replay(recording: String) -> void:
	var bat := ProjectSettings.globalize_path("res://").path_join("../tests/replay_a400.bat").simplify_path()
	if not FileAccess.file_exists(bat):
		push_error("test_formation: no %s to start the replay" % bat)
		return
	_replay_pid = OS.create_process("cmd.exe", ["/c", bat.replace("/", "\\"), recording.replace("/", "\\")])
	print("  replay started: %s (pid %d)" % [recording, _replay_pid])


func _finish() -> void:
	if _replay_pid > 0:
		OS.execute("taskkill", ["/F", "/T", "/PID", str(_replay_pid)])
	print("== %s" % ("PASS" if _failures == 0 else "%d FAILURES" % _failures))
	quit(1 if _failures > 0 else 0)
