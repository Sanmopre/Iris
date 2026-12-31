class_name IrisPerformanceReport
## Turns a run of the performance test (IrisPerformanceTest, run.json) into what people and programs read: the list of
## plain numbers two runs are compared by, a text, a trace for a profiler's viewer, and the page report.html.

const FOLDER := "res://scripts/performance/report"
const STYLE := FOLDER + "/talos.css"  # of submodules/talos-style, put there by tools/link_addons.py
const FONT := "res://addons/talos_style/manrope.woff2"


## Three decimals are plenty, and keep the file small.
static func round_numbers(value: Variant) -> Variant:
	if value is Dictionary:
		for k in value:
			value[k] = round_numbers(value[k])
	elif value is Array:
		for i in value.size():
			value[i] = round_numbers(value[i])
	elif value is float:
		# places (latitude...) keep theirs
		return snappedf(value, 0.001) if absf(value) >= 1000.0 or value != value else snappedf(value, 0.0000001) if absf(value) < 0.001 else snappedf(value, 0.000001)
	return value


## Every number worth comparing, by a name that stays the same from run to run:
## name -> {value, unit, better ("lower", "higher"), error (standard error, where it was measured)}.
static func metrics(run: Dictionary) -> Dictionary:
	var out := {}
	var add := func(key: String, value: float, unit: String, better := "lower", error := 0.0) -> void:
		out[key] = {"value": value, "unit": unit, "better": better}
		if error > 0.0:
			out[key]["error"] = error
	# measured only once, or by few frames: these vary from run to run by themselves
	for name in run.start.milestones:
		add.call("start/%s" % name, run.start.milestones[name], "ms", "lower", 0.05 * run.start.milestones[name])
	add.call("start/Terrain loaded in", run.start.terrain_s, "s", "lower", 0.05 * run.start.terrain_s)
	for s in run.scenarios:
		add.call(s.id + "/frame", s.frame.mean_ms, "ms", "lower", s.frame.error_ms)
		add.call(s.id + "/frame p99", s.frame.p99_ms, "ms", "lower", 0.03 * s.frame.p99_ms)
		if s.counters.gpu_ms > 0.0:
			add.call(s.id + "/graphics card", s.counters.gpu_ms, "ms")
		add.call(s.id + "/drawing commands", s.counters.render_cpu_ms, "ms")
		for part in s.profile.parts:
			if not part in ["Drawing", "Test"]:
				add.call("%s/main thread, %s" % [s.id, part], s.profile.scale * s.profile.parts[part], "ms")
		add.call(s.id + "/draws", s.counters.draws, "")
		add.call(s.id + "/triangles", s.counters.triangles_m, "M")
		add.call(s.id + "/video memory", s.counters.video_memory_mb, "MB")
	for e in run.effects:
		add.call("effects/%s" % e.name, e.ms, "ms", "lower", e.error_ms)
	for c in run.sen.get("crowds", []):
		add.call("sen/%d aircraft/time per update" % c.aircraft, c.update_us, "µs")
		if c.has("update_delay_ms"):
			add.call("sen/%d aircraft/delay of an update, host to Iris" % c.aircraft, c.update_delay_ms.mean, "ms")
		if c.has("update_age_ms"):
			add.call("sen/%d aircraft/age of an update" % c.aircraft, c.update_age_ms.median, "ms")
		add.call("sen/%d aircraft/longest frame while they come" % c.aircraft, c.come_worst_ms, "ms", "lower", 0.05 * c.come_worst_ms)
	for c in run.sen.get("calls", []):
		var key := "sen/%s, %d at a time" % [c.what, c.together]
		if not c.ms.is_empty():
			add.call(key + "/answer", c.ms.median, "ms")
		if c.has("per_second"):
			add.call(key + "/answers", c.per_second, "per second", "higher")
	return out


## Differences between two runs that are more than chance: {name: {before, now, change (%), worse}}. A difference counts
## from 3 % and 0.1 ms (0.1 of any unit), and from three standard errors where they are known. The page and
## tools/performance/compare.py go by the same rule.
static func compare(run: Dictionary, before: Dictionary) -> Dictionary:
	var out := {}
	for key in run.metrics:
		if not before.get("metrics", {}).has(key):
			continue
		var a: Dictionary = before.metrics[key]
		var b: Dictionary = run.metrics[key]
		var difference: float = b.value - a.value
		var noise := 3.0 * sqrt(float(a.get("error", 0.0)) ** 2 + float(b.get("error", 0.0)) ** 2)
		if absf(difference) < maxf(maxf(0.1, 0.03 * absf(a.value)), noise):
			continue
		out[key] = {"before": a.value, "now": b.value, "change": 100.0 * difference / absf(a.value) if a.value != 0.0 else INF,
			"worse": (difference > 0.0) == (b.better == "lower")}
	return out


static func text(run: Dictionary, before: Dictionary) -> String:
	var out := PackedStringArray(["", "Iris performance, %s  %s  %s" % [run.run.when, run.run.iris, run.run.label], ""])
	for k: String in run.computer:
		out.append("%-14s %s" % [k.replace("_", " "), run.computer[k]])
	out.append_array(["", "%-34s %7s %8s %8s %8s %8s %8s  %s" % ["scenario", "fps", "ms", "p99 ms", "gpu ms", "draw ms", "scripts", "held back by"]])
	for s in run.scenarios:
		var scripts := 0.0
		for part in s.profile.parts:
			if part != "Drawing" and part != "Test":
				scripts += s.profile.scale * s.profile.parts[part]
		out.append("%-34s %7.1f %8.2f %8.2f %8.2f %8.2f %8.2f  %s" % [s.id, s.frame.fps, s.frame.mean_ms, s.frame.p99_ms, s.counters.gpu_ms, s.counters.render_cpu_ms, scripts, s.limit])
	if not run.effects.is_empty():
		out.append_array(["", "%-34s %8s %8s" % ["what an effect costs", "ms", "+-"]])
		for e in run.effects:
			out.append("%-34s %8.2f %8.2f" % [e.name, e.ms, e.error_ms])
	for c in run.sen.get("calls", []):
		if not c.ms.is_empty():
			out.append("%-34s %8.2f ms, %.0f per second" % ["%s, %d at a time" % [c.what, c.together], c.ms.median, c.get("per_second", 0.0)])
	if before.has("run"):
		var changes := compare(run, before)
		out.append_array(["", "compared with %s %s: %d numbers changed" % [before.run.when, before.run.label, changes.size()]])
		for key in changes:
			var c: Dictionary = changes[key]
			out.append("  %-6s %-60s %9.2f -> %9.2f  %+.0f %%" % ["worse" if c.worse else "better", key, c.before, c.now, c.change])
	for p in run.problems:
		out.append("note: " + p)
	return "\n".join(out) + "\n"


## The timelines of the usual and the slowest frame of every scenario, in the Trace Event Format that ui.perfetto.dev and
## chrome://tracing open: a process per scenario, a thread per frame, and the steps of the graphics card in a third.
static func trace(run: Dictionary) -> Dictionary:
	var events := []
	for i in run.scenarios.size():
		var s: Dictionary = run.scenarios[i]
		events.append({"ph": "M", "name": "process_name", "pid": i + 1, "args": {"name": s.id}})
		var thread := 0
		for which: String in s.profile.get("timeline", {}):
			thread += 1
			events.append({"ph": "M", "name": "thread_name", "pid": i + 1, "tid": thread, "args": {"name": "main thread, %s frame" % which}})
			for span in s.profile.timeline[which].spans:
				events.append({"ph": "X", "name": span[0], "pid": i + 1, "tid": thread, "ts": span[2] * 1000.0, "dur": span[3] * 1000.0})
		events.append({"ph": "M", "name": "thread_name", "pid": i + 1, "tid": 9, "args": {"name": "graphics card, means, longest first"}})
		var at := 0.0
		for row in s.profile.gpu:
			events.append({"ph": "X", "name": row.path, "pid": i + 1, "tid": 9, "ts": at, "dur": row.ms * 1000.0})
			at += row.ms * 1000.0
	return {"traceEvents": events, "displayTimeUnit": "ms"}


## The page, with the run, the run before, the pictures, the style and the font in it: one file to open or to send.
static func html(run: Dictionary, before: Dictionary, folder: String) -> String:
	var page := FileAccess.get_file_as_string(FOLDER + "/report.html")
	var style := FileAccess.get_file_as_string(STYLE)
	if style.is_empty():
		push_warning("IrisPerformanceReport: no %s (run tools/link_addons.py): the report has no style" % STYLE)
	var font := load(FONT) as FontFile
	if font != null:
		style = style.replace("url(\"manrope.woff2\")", "url(\"data:font/woff2;base64,%s\")" % Marshalls.raw_to_base64(font.data))
	var pictures := {}
	for s in run.scenarios:
		if s.has("picture"):
			var image := Image.load_from_file(folder.path_join(s.picture))
			if image != null:
				image.resize(960, maxi(960 * image.get_height() / maxi(image.get_width(), 1), 1), Image.INTERPOLATE_LANCZOS)
				pictures[s.id] = "data:image/jpeg;base64," + Marshalls.raw_to_base64(image.save_jpg_to_buffer(0.8))
	for pair in [["/*STYLE*/", style], ["/*PAGE*/", FileAccess.get_file_as_string(FOLDER + "/report.css")],
			["/*SCRIPT*/", FileAccess.get_file_as_string(FOLDER + "/report.js")], ["/*PICTURES*/", _json(pictures)],
			["/*BEFORE*/", _json(before) if before.has("run") else "null"], ["/*RUN*/", _json(run)]]:
		page = page.replace(pair[0], pair[1])
	return page


## JSON that can stand in a <script>.
static func _json(value: Variant) -> String:
	return JSON.stringify(value).replace("</", "<\\/")
