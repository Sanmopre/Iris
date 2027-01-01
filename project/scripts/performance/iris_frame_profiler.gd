class_name IrisFrameProfiler
extends Node
## Takes frames apart, for the performance test: which node, which zone of the code (IrisProfiler) and which step of the
## drawing the time went to. Between start() and stop() it records every frame; result() sums them up.
##
## Main thread. Nodes run their `_process` one after the other: by process_priority, then in tree order. A small mark
## (an internal child with the same priority) behind every processing node reads the clock, so the time since the mark
## before it is that node's, whatever the node is written in, and nothing in Iris has to know about it. Signals of the
## engine give the parts of the frame without nodes. All parts together are the whole frame, always.
##
## Graphics card. Godot stamps the time between the steps of its drawing with the engine option --gpu-profile
## (`Iris --gpu-profile -- --performance-test`), or with -d, which exported builds refuse since Godot 4.8. Without them there are only the stamps
## set here: before and after every CompositorEffect and at the stages of a picture. Work outside the pictures (waves,
## bounced light) is told apart by a stamp behind each node of the scene's first level.

const FIRST := -1000000
const LAST := 1000000
const MARKS := &"iris_performance_marks"
## Nodes with a stamp on the graphics card at most (Godot keeps a limited number of stamps per frame).
const MOST_GPU_MARKS := 48
## Which part of Iris a node counts for, by its class (or the name of its script).
const PARTS := {
	"SenClient": "Sen", "IrisSenControl": "Sen", "IgRequestManager": "Requests", "HatHotDebugDraw": "Requests",
	"BaseEntityManager": "Entities", "GroundVehicleDriver": "Entities", "VehicleLights": "Entities", "EntityEffects": "Entities", "SmokeTrail": "Entities", "ExhaustEffect": "Entities", "AircraftLights": "Entities",
	"IrisChannels": "Channels", "DetonationEffect": "Entities", "FlareEffect": "Entities", "ArticulationDriver": "Entities", "EntityViews": "Entities",
	"GeoViews": "Terrain", "Cesium3DTileset": "Terrain", "IrisBuildings": "Terrain", "IrisPlaceNames": "Terrain", "TileBuildings": "Terrain", "IgAirportManager": "Requests", "TerrainQueryLayer": "Requests",
	"GeoCamera": "Cameras", "GeoViewCamera": "Cameras", "IgViewManager": "Cameras", "IgView": "Cameras", "EntityOrbitCamera": "Cameras",
	"Atmosphere": "Sky and light", "CelestialLights": "Sky and light", "CelestialClock": "Sky and light", "IrisEnvironment": "Sky and light",
	"EyeAdaptation": "Sky and light", "BouncedLight": "Sky and light", "NightLights": "Sky and light",
	"VolumetricClouds": "Sky and light", "Precipitation": "Sky and light", "GroundWeather": "Sky and light", "PlantWind": "Sky and light", "TileMaterials": "Sky and light", "FacadeRooms": "Sky and light", "Seasons": "Sky and light", "GroundDetail": "Sky and light", "GroundCover": "Sky and light",
	"Ocean": "Water", "InlandWater": "Water", "WaveGenerator": "Water", "ShoreField": "Water", "WakeField": "Water", "ShipWaves": "Water",
	"IrisEo": "Sensors", "IrisIr": "Sensors", "EoSensor": "Sensors", "IrSensor": "Sensors",
	"IrScene": "Sensors", "EoSymbology": "Sensors", "IrisGimbal": "Sensors", "IrisStreaming": "Sensors",
	"DebugPanel": "Interface", "LoadingScreen": "Interface", "QuitDialog": "Interface",
	"PersonDriver": "Entities", "PersonGear": "Entities", "IrisEffectsDemo": "Test", "IrisPeopleDemo": "Test", "IrisPerformanceTest": "Test", "IrisPerformanceHost": "Test", "IrisFrameProfiler": "Test",
}
## Stages of a picture when the engine gives no names: what comes after the stamp of each CompositorEffect callback.
const STAGES := ["Shadows, SSAO, SSIL, solid objects", "Sky", "After the sky", "Transparent objects", "Upscaling, glow, tone, interface"]

var recording := false:
	set(on):
		recording = on
		if on != get_tree().node_added.is_connected(_on_node_added):
			if on:
				get_tree().node_added.connect(_on_node_added)
			else:
				get_tree().node_added.disconnect(_on_node_added)
## Whether the engine names the steps of its drawing (see above).
var engine_passes := false
## Whether the visual profiler of the engine's debugger (-d) gives them: it is switched on for the measurement only.
var _visual_profiler := false

var _root := IrisProfiler.Zone.new()
var _last := 0
var _frame_start := 0
var _frames: Array[Dictionary] = []  # {start, ms, cpu: {path: [ms, calls]}, spans}
var _gpu: Array[Dictionary] = []  # {frame, ms, passes: {path: [gpu ms, cpu ms]}}
var _gpu_seen := -1
var _keep_spans := false
var _tallies := {}  # label -> Tally
var _mark_usec := 0.0  # what one mark takes itself
var _names := {}  # viewport id -> name
var _rd: RenderingDevice
var _gpu_marks := 0
var _compositors := {}  # Compositor -> its own effects
var _new_nodes: Array[Node] = []
var _ready_at := 0


class Tally:
	var usec := 0  # in this frame
	var calls := 0


class Mark extends Node:
	var profiler: IrisFrameProfiler
	var label: StringName
	var tileset: Object  # GeoViews: whose statistics tell its time apart
	var gpu := false
	var tally: Tally  # shared by all nodes of this label

	func _process(_delta: float) -> void:
		# There can be thousands of these: the usual case is short
		var now := Time.get_ticks_usec()
		if now - profiler._last < 20 and tileset == null and not IrisProfiler._any_pending and profiler.recording:
			tally.usec += now - profiler._last
			tally.calls += 1
			profiler._last = now
		else:
			profiler.lap(label, tileset)
		if gpu:
			profiler.stamp("@node " + label)


class Stamp extends CompositorEffect:
	var label := ""

	func _init(stage: int, text: String) -> void:
		effect_callback_type = stage as EffectCallbackType
		label = text

	func _render_callback(_type: int, _data: RenderData) -> void:
		var rd := RenderingServer.get_rendering_device()
		if rd != null:
			rd.capture_timestamp(label)


func _ready() -> void:
	name = "IrisFrameProfiler"
	_rd = RenderingServer.get_rendering_device()
	_visual_profiler = _rd != null and EngineDebugger.has_profiler(&"visual")
	engine_passes = _visual_profiler or _has_engine_stamps()
	get_tree().process_frame.connect(_on_frame)
	RenderingServer.frame_pre_draw.connect(func() -> void: lap(&"Engine: after the scripts"))
	RenderingServer.frame_post_draw.connect(func() -> void: lap(&"Drawing: commands and waiting for the graphics card"))
	_mark(self, FIRST, &"Engine: signals before the scripts")
	_mark(self, LAST, &"Engine: end of the scripts")


## Whether the engine stamps its steps all the time (--gpu-profile): those that begin a group are named "> ...".
func _has_engine_stamps() -> bool:
	if _rd == null:
		return false
	for i in _rd.get_captured_timestamps_count():
		if _rd.get_captured_timestamp_name(i).begins_with("> "):
			return true
	return false


func _on_node_added(node: Node) -> void:
	_new_nodes.append(node)


func _exit_tree() -> void:
	recording = false
	_set_effects(false)


## Records from the next frame on. `spans`: keeps each frame's timeline too.
func start(spans := false) -> void:
	_frames.clear()
	_gpu.clear()
	_new_nodes.clear()
	_keep_spans = spans
	_mark_nodes(get_tree().root)
	_name_viewports()
	_set_effects(true)
	if _visual_profiler:
		EngineDebugger.profiler_enable(&"visual", true)
	get_tree().call_group(MARKS, &"set_process", true)
	IrisProfiler._open.clear()
	IrisProfiler._since.clear()
	IrisProfiler._spans.clear()
	IrisProfiler._pending = IrisProfiler.Zone.new()
	IrisProfiler._record_spans = spans
	_root = IrisProfiler.Zone.new()
	_frame_start = 0
	# the stamps read are a few frames old: those of before the start are not wanted
	_ready_at = (_rd.get_captured_timestamps_frame() if _rd != null else 0) + 4
	_gpu_seen = -1
	recording = true
	IrisProfiler.on = true


func stop() -> void:
	recording = false
	IrisProfiler.on = false
	if _visual_profiler:
		EngineDebugger.profiler_enable(&"visual", false)
	_set_effects(false)
	get_tree().call_group(MARKS, &"set_process", false)


func frame_count() -> int:
	return _frames.size()


## Frames of which the graphics card's times have come.
func gpu_frame_count() -> int:
	return _gpu.size()


# ------------------------------------------------------------------------------------------------- main thread

## The time since the last lap is `label`'s, and so are the zones recorded in it.
func lap(label: StringName, tileset: Object = null) -> void:
	if not recording or _frame_start == 0:
		return
	var now := Time.get_ticks_usec()
	var zone := _root.child(label)
	zone.usec += now - _last
	zone.calls += 1
	if _keep_spans and now - _last >= 20:
		IrisProfiler._spans.append([label, 0, _last, now])
	if tileset != null and is_instance_valid(tileset):
		var s: Dictionary = tileset.call(&"get_frame_stats")
		for part in [["view_ms", &"Terrain: choosing the tiles"], ["load_ms", &"Terrain: making loaded tiles ready"], ["nodes_ms", &"Terrain: showing and hiding tiles"]]:
			var c := zone.child(part[1])
			c.usec += int(float(s.get(part[0], 0.0)) * 1000.0)
			c.calls += 1
	if not IrisProfiler._pending.children.is_empty():
		_merge(zone, IrisProfiler._pending)
		IrisProfiler._pending = IrisProfiler.Zone.new()
	IrisProfiler._any_pending = false
	_last = Time.get_ticks_usec()
	_root.child(&"Test: the profiler").usec += _last - now


## The short laps of the frame, and out of every node's time what its mark itself took.
func _add_tallies() -> void:
	for label: StringName in _tallies:
		var t: Tally = _tallies[label]
		if t.calls == 0:
			continue
		var zone := _root.child(label)
		zone.usec += t.usec
		zone.calls += t.calls
		var own := mini(int(t.calls * _mark_usec), t.usec)
		zone.usec -= own
		_root.child(&"Test: the profiler").usec += own
		t.usec = 0
		t.calls = 0


## Finds out what a mark itself takes on this computer, so that it can be taken out of the nodes' times: with many marks
## in a row and nothing between them. Call it once, before start().
func calibrate() -> void:
	var holder := Node.new()
	var tally := Tally.new()
	for i in 2000:
		var m := Mark.new()
		m.profiler = self
		m.tally = tally
		holder.add_child(m)
	add_child(holder)
	recording = true
	for i in 5:
		await get_tree().process_frame
	recording = false
	holder.free()
	_mark_usec = float(tally.usec) / maxi(tally.calls, 1)


static func _merge(into: IrisProfiler.Zone, from: IrisProfiler.Zone) -> void:
	for key in from.children:
		var f: IrisProfiler.Zone = from.children[key]
		var t := into.child(key)
		t.usec += f.usec
		t.calls += f.calls
		_merge(t, f)


func stamp(label: String) -> void:
	if recording and _rd != null:
		_rd.capture_timestamp(label)


func _on_frame() -> void:
	if not recording:
		return
	var now := Time.get_ticks_usec()
	if _frame_start > 0:
		lap(&"Engine: between the frames (input, physics, sound)")
		_add_tallies()
		var cpu := {}
		_flatten(_root, "", cpu)
		var frame := {"start": _frame_start, "ms": (now - _frame_start) / 1000.0, "cpu": cpu}
		if _keep_spans:
			frame["spans"] = IrisProfiler._spans.duplicate()
		_frames.append(frame)
	IrisProfiler._any_pending = false
	IrisProfiler._pending = IrisProfiler.Zone.new()  # of the part of a frame before the first
	IrisProfiler._spans.clear()
	_root = IrisProfiler.Zone.new()
	_frame_start = now
	_last = now
	_read_stamps()
	if not _new_nodes.is_empty():
		for n in _new_nodes:
			if is_instance_valid(n) and n.is_inside_tree():
				_mark_one(n)
		_new_nodes.clear()
	lap(&"Test: the profiler")
	stamp("@node Other work before the frame")


static func _flatten(zone: IrisProfiler.Zone, path: String, out: Dictionary) -> void:
	for key in zone.children:
		var c: IrisProfiler.Zone = zone.children[key]
		var at: String = path + "/" + key if not path.is_empty() else String(key)
		out[at] = [c.usec / 1000.0, c.calls]
		_flatten(c, at, out)


func _mark(node: Node, priority: int, label: StringName) -> Mark:
	var m := Mark.new()
	m.profiler = self
	m.label = label
	if not _tallies.has(label):
		_tallies[label] = Tally.new()
	m.tally = _tallies[label]
	m.process_priority = priority
	m.add_to_group(MARKS)
	m.set_process(recording)
	node.add_child(m, false, Node.INTERNAL_MODE_FRONT)
	m.set_process(recording)
	return m


func _mark_nodes(node: Node) -> void:
	_mark_one(node)
	for c in node.get_children():
		_mark_nodes(c)


func _mark_one(node: Node) -> void:
	if node is Mark or node == self or not node.is_processing() or node.has_meta(&"_iris_marked"):
		return
	node.set_meta(&"_iris_marked", true)
	var label := label_of(node)
	var m := _mark(node, node.process_priority, StringName(label))
	if label.ends_with("GeoViews"):
		m.tileset = IrisNodes.find(get_tree(), &"Cesium3DTileset")
	# On the graphics card: what the nodes of the scene compute by themselves. Not each entity's effects.
	if _rd != null and _gpu_marks < MOST_GPU_MARKS and not label.begins_with("Entities") and not label.begins_with("Interface"):
		m.gpu = true
		_gpu_marks += 1


## "Part: Class" of a node.
static func label_of(node: Node) -> String:
	var type := node.get_class()
	var script: Script = node.get_script()
	if script != null and node.get_class() != "SenClient":
		type = String(script.get_global_name())
		if type.is_empty():
			type = script.resource_path.get_file().get_basename().to_pascal_case()
		if type.is_empty():
			type = String(node.name)
	return "%s: %s" % [PARTS.get(type, "Other"), type]


# ------------------------------------------------------------------------------------------------- graphics card

func _name_viewports() -> void:
	_names.clear()
	var all: Array = [get_tree().root]
	all.append_array(get_tree().root.find_children("*", "Viewport", true, false))
	for v: Viewport in all:
		var rid := v.get_viewport_rid()
		RenderingServer.viewport_set_measure_render_time(rid, true)
		var owner_name := String(v.name)
		var parent := v.get_parent()
		if v == get_tree().root:
			owner_name = "Window"
		elif parent != null and parent != get_tree().root:
			owner_name = "%s, %s" % [parent.name if not String(parent.name).begins_with("@") else StringName(parent.get_class()), v.name]
		_names[str(rid.get_id())] = "Picture: " + owner_name.replace("/", " ").replace("@", "")


## Stamps before and after every CompositorEffect, and at each stage of a picture (on) or as it was (off).
func _set_effects(on: bool) -> void:
	for c: Compositor in _compositors:
		# what was added meanwhile stays
		c.compositor_effects = c.compositor_effects.filter(func(e: CompositorEffect) -> bool: return not e is Stamp)
	_compositors.clear()
	if not on or _rd == null:
		return
	var found := {}
	for n in get_tree().root.find_children("*", "", true, false):
		if n is WorldEnvironment or n is Camera3D:
			if n.compositor != null:
				found[n.compositor] = true
	for c: Compositor in found:
		var out: Array[CompositorEffect] = []
		var own := c.compositor_effects
		for stage in STAGES.size():
			for e in own:
				if e != null and e.effect_callback_type == stage:
					var script: Script = e.get_script()
					var type := String(script.get_global_name()) if script != null else e.get_class()
					if type.is_empty():
						type = script.resource_path.get_file().get_basename().to_pascal_case()
					out.append(Stamp.new(stage, "@effect " + type))
					out.append(e)
			out.append(Stamp.new(stage, "@stage %d" % stage))
		c.compositor_effects = out
		_compositors[c] = own


## The stamps of the newest frame the graphics card has finished: the time from one to the next.
func _read_stamps() -> void:
	if _rd == null:
		return
	var number := _rd.get_captured_timestamps_frame()
	var n := _rd.get_captured_timestamps_count()
	if number == _gpu_seen or number < _ready_at or n < 2:
		return
	_gpu_seen = number
	var passes := {}
	var path: PackedStringArray = []
	var total := 0.0
	var in_picture := false
	var names: PackedStringArray = []
	names.resize(n)
	for i in n:
		names[i] = _rd.get_captured_timestamp_name(i)
	var gpu := _rd.get_captured_timestamp_gpu_time(0)
	var cpu := _rd.get_captured_timestamp_cpu_time(0)
	for i in n - 1:
		var label := names[i]
		var next_gpu := _rd.get_captured_timestamp_gpu_time(i + 1)
		var next_cpu := _rd.get_captured_timestamp_cpu_time(i + 1)
		var ms := maxf((next_gpu - gpu) / 1e6, 0.0)
		var cpu_ms := maxf((next_cpu - cpu) / 1e3, 0.0)
		gpu = next_gpu
		cpu = next_cpu
		if ms > 60000.0:  # a stamp of another frame
			ms = 0.0
		var at := ""
		if names[i + 1].begins_with("@node "):
			# the work up to a node's stamp is the node's (on the main thread it has its own time already)
			at = "Compute: " + names[i + 1].trim_prefix("@node ").get_slice(": ", 1 if ": " in names[i + 1] else 0)
			cpu_ms = 0.0
		elif label.begins_with("vp_begin_"):
			if not engine_passes:
				path = [_names.get(label.trim_prefix("vp_begin_"), "Picture: other")]
				at = path[0] + "/Sky light and depth"
			else:
				at = "/".join(path) + "/Other"
		elif label.begins_with("vp_end_"):
			if not engine_passes:
				path = []
			at = "/".join(path) + "/Other" if not path.is_empty() else "Between the pictures"
		elif label.begins_with("> "):
			var group := label.trim_prefix("> ")
			if group.begins_with("Render Viewport "):
				group = "Picture: other"
				for j in range(i + 1, mini(i + 4, n)):
					if names[j].begins_with("vp_begin_"):
						group = _names.get(names[j].trim_prefix("vp_begin_"), group)
			path.append(group.replace("/", ", "))
			at = "/".join(path) + "/Other"
		elif label.begins_with("< "):
			if not path.is_empty():
				path.remove_at(path.size() - 1)
			at = "/".join(path) + "/Other" if not path.is_empty() else "Between the pictures"
		else:
			if label.begins_with("@effect "):
				label = "Effect: " + label.trim_prefix("@effect ")
			elif label.begins_with("@stage "):
				label = STAGES[int(label)] if not engine_passes else "Other"
			elif label.begins_with("@node "):
				label = "Other"
			at = ("/".join(path) + "/" if not path.is_empty() else "") + label.replace("/", ", ")
		var row: Array = passes.get(at, [0.0, 0.0])
		row[0] += ms
		row[1] += cpu_ms
		passes[at] = row
		total += ms
	_gpu.append({"frame": number, "ms": total, "passes": passes})


# ------------------------------------------------------------------------------------------------- summing up

## What was recorded: {frames, frame_ms, gpu_ms, cpu: rows, gpu: rows, parts, slowest, timeline}. A row of cpu:
## {path, ms (mean per frame, what is inside included), self_ms, p95_ms, worst_ms, calls (per frame)}; of gpu:
## {path, ms, cpu_ms, p95_ms, worst_ms}. parts: milliseconds per frame and part of Iris, together the whole frame.
func result() -> Dictionary:
	var n := maxi(_frames.size(), 1)
	var out := {"frames": _frames.size(), "frame_ms": 0.0, "engine_passes": engine_passes}
	for f in _frames:
		out.frame_ms += f.ms / n
	out["cpu"] = _rows(_frames.map(func(f: Dictionary) -> Dictionary: return f.cpu), "calls")
	var parts := {}
	for row in out.cpu:
		var part := part_of(row.path)
		parts[part] = parts.get(part, 0.0) + row.self_ms
	out["parts"] = parts
	out["gpu"] = _rows(_gpu.map(func(g: Dictionary) -> Dictionary: return g.passes), "cpu_ms")
	out["gpu_ms"] = 0.0
	for g in _gpu:
		out.gpu_ms += g.ms / _gpu.size()
	var order := range(_frames.size())
	order.sort_custom(func(a: int, b: int) -> bool: return _frames[a].ms > _frames[b].ms)
	var slowest := []
	for i in order.slice(0, 3):
		var rows := []
		for path in _frames[i].cpu:
			rows.append({"path": path, "ms": _frames[i].cpu[path][0]})
		rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.ms > b.ms)
		slowest.append({"frame": i, "ms": _frames[i].ms, "rows": rows.slice(0, 12)})
	out["slowest"] = slowest
	if _keep_spans and not _frames.is_empty():
		# the slowest frame and one of the usual length, each with its timeline
		var picks := {"slowest": order[0], "usual": order[order.size() / 2]}
		var timeline := {}
		for which in picks:
			var f: Dictionary = _frames[picks[which]]
			timeline[which] = {"ms": f.ms, "spans": f.spans.map(func(s: Array) -> Array:
				return [String(s[0]), s[1], snappedf((s[2] - f.start) / 1000.0, 0.001), snappedf((s[3] - s[2]) / 1000.0, 0.001)])}
		out["timeline"] = timeline
	return out


## The part of Iris a path counts for: that of its innermost zone.
static func part_of(path: String) -> String:
	var last := path.substr(path.rfind("/") + 1)
	return last.get_slice(": ", 0) if ": " in last else "Other"


static func _rows(frames: Array, second: String) -> Array[Dictionary]:
	var values := {}
	for i in frames.size():
		var f: Dictionary = frames[i]
		for path in f:
			if not values.has(path):
				var v := PackedFloat32Array()
				v.resize(frames.size())
				values[path] = [v, 0.0]
			values[path][0][i] = f[path][0]
			values[path][1] += f[path][1]
	var out: Array[Dictionary] = []
	var by_path := {}
	for path: String in values:
		var v: PackedFloat32Array = values[path][0]
		var mean := 0.0
		for x in v:
			mean += x / v.size()
		v.sort()
		var row := {"path": path, "ms": mean, "self_ms": mean, "p95_ms": v[int(0.95 * (v.size() - 1))], "worst_ms": v[-1], second: values[path][1] / v.size()}
		by_path[path] = row
		out.append(row)
	for row in out:
		var cut: int = row.path.rfind("/")
		if cut > 0 and by_path.has(row.path.left(cut)):
			by_path[row.path.left(cut)].self_ms -= row.ms
	for row in out:
		row.self_ms = maxf(row.self_ms, 0.0)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.ms > b.ms)
	return out
