extends SceneTree
## Test of the performance test's parts (IrisProfiler, IrisFrameProfiler, IrisPerformanceReport), headless:
##   godot --headless --path project -s res://tests/test_performance.gd
## A frame's time is all accounted for and the work of a slow node is found; two runs are compared by more than chance; the
## page has everything in it.

var _failures := 0


class Slow extends Node:
	func _process(_delta: float) -> void:
		IrisProfiler.begin(&"Entities: slow work")
		OS.delay_usec(3000)
		IrisProfiler.end()
		OS.delay_usec(2000)


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  ", "ok  " if ok else "FAIL", " ", what)
	if not ok:
		_failures += 1


func _run_of(ms: float, error: float, label: String) -> Dictionary:
	var run := {"schema": "iris-performance", "version": 1, "run": {"when": "2026-01-01 00:00:00", "label": label, "iris": "1", "quick": false},
		"computer": {"graphics_card": "a", "processor": "b", "system": "c", "window": "1 x 1", "scale_3d": 1.0, "tileset": "t"}, "problems": [],
		"start": {"milestones": {"Scene ready": 1000.0}, "terrain_s": 1.0}, "effects": [], "sen": {},
		"scenarios": [{"id": "world/street", "group": "world", "name": "street", "limit": "main thread",
			"frame": {"mean_ms": ms, "error_ms": error, "p99_ms": 20.0, "fps": 1000.0 / ms},
			"counters": {"gpu_ms": 0.0, "render_cpu_ms": 1.0, "draws": 10.0, "triangles_m": 1.0, "video_memory_mb": 5.0},
			"profile": {"scale": 1.0, "parts": {"Terrain": 2.0}, "gpu": []}}]}
	run["metrics"] = IrisPerformanceReport.metrics(run)
	return run


func run() -> void:
	var slow := Slow.new()
	root.add_child(slow)
	var profiler := IrisFrameProfiler.new()
	root.add_child(profiler)
	await profiler.calibrate()
	profiler.start(true)
	for i in 20:
		await process_frame
	profiler.stop()
	var result := profiler.result()
	var rows := {}
	var sum := 0.0
	for r in result.cpu:
		rows[r.path] = r
		sum += r.self_ms
	check(result.frames >= 15, "frames recorded: %d" % result.frames)
	check(absf(sum - result.frame_ms) < 0.05 * result.frame_ms, "the frame's time is accounted for: %.2f of %.2f ms" % [sum, result.frame_ms])
	var paths := rows.keys().filter(func(p: String) -> bool: return p.ends_with("/Entities: slow work"))
	check(paths.size() == 1, "the zone is inside its node: %s" % [paths])
	if paths.size() == 1:
		var node: Dictionary = rows[String(paths[0]).get_base_dir()]
		check(rows[paths[0]].ms >= 3.0 and node.ms >= 5.0 and node.self_ms >= 2.0 and node.self_ms < node.ms - 2.5,
			"what the zone and its node took: %.2f, %.2f, %.2f by itself" % [rows[paths[0]].ms, node.ms, node.self_ms])
	check(result.timeline.has("usual") and result.timeline.has("slowest"), "timelines of a usual and of the slowest frame")

	var a := _run_of(10.0, 0.05, "before")
	check(IrisPerformanceReport.compare(_run_of(10.2, 0.05, ""), a).is_empty(), "2 % more is not a change")
	check(IrisPerformanceReport.compare(_run_of(11.0, 0.5, ""), a).is_empty(), "nor is 10 % when the mean is not sure")
	var worse := IrisPerformanceReport.compare(_run_of(11.0, 0.05, ""), a)
	check(worse.size() == 1 and worse["world/street/frame"].worse, "10 %% more is worse: %s" % [worse])
	check(not IrisPerformanceReport.compare(_run_of(9.0, 0.05, ""), a)["world/street/frame"].worse, "10 % less is better")

	var page := IrisPerformanceReport.html(_run_of(11.0, 0.05, "</script>"), a, "user://")
	check(not page.contains("/*RUN*/") and not page.contains("/*STYLE*/") and page.contains("--amber"), "the page has its data and the TALOS style")
	check(page.count("</script>") == 4, "text of the run cannot end a script of the page")
	print("FAILED: %d" % _failures if _failures else "passed")
	quit(1 if _failures else 0)
