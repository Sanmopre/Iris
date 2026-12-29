class_name IrisStreaming
extends Node
## Live video of Iris' pictures: the glue to the optional godot_streaming module (res://addons/godot_streaming, a
## submodule: submodules/godot_streaming, see its README). Without the module this node does nothing: no Streaming
## page in the debug panel, no iris.VideoStream objects, `streaming` in the configuration is ignored.
##
## Sources, by name:
## - "window": what the screen shows (UI included). No extra render.
## - "free": the free-fly GeoCamera, rendered again for the stream at the stream's size and frame rate (no UI; the
##   camera's effects, the EO camera included, are copied).
## - a view's name: that IgView's picture (its SubViewport). No extra render.
## Each source has one stream, set up from sen_configuration.yaml (`streaming`, see there), from Sen (an
## iris.VideoStream object "stream_<source>" per source, project/types/stl/iris/streaming.stl, IrisStreamingSen) or
## from the debug panel. Every frame carries SEI metadata (JSON): unix time (ns), frame number, source, and the
## camera's latitude, longitude, height, heading, pitch and roll when it has them. In MPEG-TS (srt, udp, tcp, .ts) a
## KLV stream goes next to the video: a MISB ST 0601 packet per frame (IrisKlv).
## The module's classes are only reached through the Streamer singleton and ClassDB, so removing the addon leaves
## Iris working.

const WINDOW := "window"
const FREE_CAMERA := "free"
## Settings of a stream (the configuration's and iris.VideoStream's names) and their defaults.
const DEFAULTS := {
	"enabled": false,
	"url": "", # "": srt://0.0.0.0:<9000 + n>?mode=listener, n in the order sources are first set up
	"codec": 0, # automatic, h264, hevc, av1, mjpeg
	"quality": 0, # fastGood, ultraLowLatency, highQuality, lowBandwidth
	"width": 0, # 0: the source's size
	"height": 0,
	"fps": 30,
	"targetBitrateKbps": 0, # 0: from the size and frame rate
}
const CODECS := ["automatic", "h264", "hevc", "av1", "mjpeg"]
const QUALITIES := ["fastGood", "ultraLowLatency", "highQuality", "lowBandwidth"]
const DEFAULT_PORT := 9000

## A stream started, stopped or failed, or the list of sources changed.
signal streams_changed

@export var geo_camera: Camera3D
@export var verbose := true

var _config := {} # source -> settings (DEFAULTS' keys)
var _outputs := {} # source -> StreamOutput (running or starting)
var _errors := {} # source -> the last error
var _samples := {} # source -> IrisKlv.sample() of the frame that was drawn last
var _next_port := DEFAULT_PORT
var _views: WeakRef
var _terrain: HatHotService
var _sen: RefCounted # IrisStreamingSen


## True when the godot_streaming module is installed (and built).
static func available() -> bool:
	return Engine.has_singleton("Streamer")


static func find(tree: SceneTree) -> IrisStreaming:
	return tree.get_first_node_in_group(&"iris_streaming") as IrisStreaming if tree != null else null


func _ready() -> void:
	add_to_group(&"iris_streaming")
	# After the module took this frame's pictures (its node: 1 << 30), which show the previous frame
	process_priority = (1 << 30) + 1
	if not available():
		return
	if geo_camera == null:
		geo_camera = IrisEo._find_type(get_tree().root, "GeoCamera") as Camera3D
	var views := get_tree().get_first_node_in_group(&"ig_view_manager")
	if views == null:
		views = IrisEo._find_type(get_tree().root, "IgViewManager")
	if views != null:
		_views = weakref(views)
		views.connect(&"views_changed", _on_views_changed)
	_terrain = IrisEo._find_type(get_tree().root, "HatHotService") as HatHotService
	var config := get_node_or_null(^"/root/IrisConfig")
	var section = config.call(&"get_section", "streaming") if config != null else null
	if section is Array:
		for entry in section:
			if entry is Dictionary and entry.has("source"):
				configure(str(entry["source"]), entry, false)
	elif section != null:
		push_warning("IrisStreaming: sen_configuration.yaml: streaming must be a list")
	var sen := get_node_or_null(^"/root/Sen")
	if sen != null and sen.has_method(&"is_running") and sen.is_running():
		_sen = IrisStreamingSen.new(self)
	_apply_all.call_deferred()


func _exit_tree() -> void:
	for source in _outputs.keys():
		_stop(source)
	if _sen != null:
		_sen.call(&"close")
		_sen = null


func _process(delta: float) -> void:
	if _sen != null:
		_sen.call(&"update", delta)
	for source in _outputs:
		_samples[source] = _sample(source)


## The sources there are now: "window", "free" (with a free-fly camera) and the views' names.
func sources() -> PackedStringArray:
	var list := PackedStringArray([WINDOW])
	if geo_camera != null:
		list.append(FREE_CAMERA)
	var views = _views.get_ref() if _views != null else null
	if views != null:
		for view in views.call(&"get_views"):
			list.append(str(view.view_name))
	return list


## The settings of a source's stream (DEFAULTS' keys; the url filled in).
func get_config(source: String) -> Dictionary:
	if not _config.has(source):
		var values := DEFAULTS.duplicate()
		values["url"] = _default_url()
		_config[source] = values
	return _config[source].duplicate()


## Changes settings of a source's stream (any of DEFAULTS' keys; codec and quality by name or number, YAML strings
## converted). A running stream restarts, unless only the bitrate changed (then it changes in place). With `apply`
## false the stream is not started or stopped (setup).
func configure(source: String, values: Dictionary, apply := true) -> void:
	var old := get_config(source)
	var now := old.duplicate()
	for key in values:
		if DEFAULTS.has(str(key)):
			now[str(key)] = _convert(str(key), values[key])
	if str(now["url"]).strip_edges().is_empty():
		now["url"] = old["url"]
	_config[source] = now
	if not apply:
		return
	var running := _outputs.has(source)
	if not now["enabled"]:
		if running:
			_stop(source)
		return
	if not running:
		_start(source)
		return
	var restart := false
	for key in now:
		if key != "enabled" and key != "targetBitrateKbps" and now[key] != old[key]:
			restart = true
	if restart:
		_stop(source)
		_start(source)
	elif now["targetBitrateKbps"] != old["targetBitrateKbps"] and int(now["targetBitrateKbps"]) > 0:
		if not _outputs[source].call(&"set_bitrate", int(now["targetBitrateKbps"])):
			_stop(source)
			_start(source)


func set_enabled(source: String, on: bool) -> void:
	configure(source, {"enabled": on})


## True while a source's stream runs (also while it waits for a client or a server).
func is_streaming(source: String) -> bool:
	return _outputs.has(source) and bool(_outputs[source].call(&"is_running"))


## The stream's StreamOutput (null when not running).
func get_output(source: String) -> Object:
	return _outputs.get(source)


## StreamOutput.get_stats() of a source's stream ({} when not running), with `error` kept after it stopped.
func get_stats(source: String) -> Dictionary:
	var stats: Dictionary = _outputs[source].call(&"get_stats") if _outputs.has(source) else {}
	if str(stats.get("error", "")).is_empty() and _errors.has(source):
		stats["error"] = _errors[source]
	return stats


## One line about a source's stream, for the debug panel.
func describe(source: String) -> String:
	var c := get_config(source)
	if not is_streaming(source):
		var error := str(_errors.get(source, ""))
		if c["enabled"] and _resolve(source) == null:
			return "waiting for the source  %s" % c["url"]
		return ("off  %s" % c["url"]) + ("  (last error: %s)" % error if not error.is_empty() else "")
	var s := get_stats(source)
	return "%s  %dx%d %s%s  %.0f fps  %d kbit/s  %s  dropped %d  %s" % [
		"CONNECTED" if s.get("connected", false) else "waiting", int(s.get("width", 0)), int(s.get("height", 0)),
		s.get("encoder_name", ""), " (hw)" if s.get("hardware", false) else "", float(s.get("fps_encoded", 0.0)),
		roundi(float(s.get("bitrate_kbps_actual", 0.0))), "%.1f ms" % float(s.get("encode_ms_avg", 0.0)),
		int(s.get("dropped_frames", 0)), c["url"]]


func _default_url() -> String:
	var url := "srt://0.0.0.0:%d?mode=listener" % _next_port
	_next_port += 1
	return url


static func _convert(key: String, value: Variant) -> Variant:
	match key:
		"enabled":
			return value if value is bool else str(value).strip_edges().to_lower() in ["true", "1", "yes", "on"]
		"url":
			return str(value).strip_edges()
		"codec", "quality":
			var names: Array = CODECS if key == "codec" else QUALITIES
			var text := str(value).strip_edges()
			if text.is_valid_int():
				return clampi(text.to_int(), 0, names.size() - 1)
			for i in names.size():
				if names[i].to_lower() == text.to_lower():
					return i
			if key == "codec" and text.to_lower() == "auto":
				return 0
			push_warning("IrisStreaming: unknown %s '%s' (one of %s)" % [key, text, ", ".join(names)])
			return 0
		_:
			return maxi(int(str(value).to_int()) if not (value is int or value is float) else int(value), 0)


## The node a source name stands for (null if it is not there now).
func _resolve(source: String) -> Object:
	if source == WINDOW:
		return get_tree().root
	if source == FREE_CAMERA:
		return geo_camera
	var views = _views.get_ref() if _views != null else null
	if views == null:
		return null
	for view in views.call(&"get_views"):
		if str(view.view_name) == source:
			return view.viewport
	return null


## The host view a source shows (null: the free-fly camera, or none).
func _view_of(source: String) -> IgView:
	var views = _views.get_ref() if _views != null else null
	if views == null or source == FREE_CAMERA:
		return null
	if source == WINDOW:
		return views.call(&"get_main_view")
	for view in views.call(&"get_views"):
		if str(view.view_name) == source:
			return view
	return null


## The camera a source shows (for the metadata).
func _camera_of(source: String) -> Camera3D:
	var view := _view_of(source)
	if view != null:
		return view.camera
	if source == WINDOW:
		return get_viewport().get_camera_3d()
	return geo_camera if source == FREE_CAMERA else null


func _sample(source: String) -> Dictionary:
	var aspect := 0.0
	if source == FREE_CAMERA and _outputs.has(source): # drawn again at the stream's size
		var size: Vector2i = _outputs[source].call(&"get_output_size")
		aspect = float(size.x) / size.y if size.y > 0 else 0.0
	return IrisKlv.sample(_camera_of(source), _view_of(source), aspect)


func _start(source: String) -> void:
	var node := _resolve(source)
	if node == null:
		return # started when it appears (views_changed)
	var c := get_config(source)
	var settings: Resource = ClassDB.instantiate(&"StreamSettings")
	settings.set(&"url", c["url"])
	settings.set(&"codec", c["codec"])
	settings.set(&"quality_mode", c["quality"])
	settings.set(&"size", Vector2i(int(c["width"]) & ~1, int(c["height"]) & ~1))
	settings.set(&"fps", maxi(int(c["fps"]), 1))
	settings.set(&"bitrate_kbps", int(c["targetBitrateKbps"]))
	var output: Object = Engine.get_singleton("Streamer").call(&"create_stream", node, settings)
	if output == null:
		_failed(source, "cannot stream this source")
		return
	output.set(&"frame_metadata_provider", _metadata.bind(source))
	if &"frame_klv_provider" in output:
		output.set(&"frame_klv_provider", _klv.bind(source))
	output.connect(&"error", _on_error.bind(source))
	output.connect(&"warning", _on_warning.bind(source))
	output.connect(&"client_connected", _on_connection.bind(true, source))
	output.connect(&"client_disconnected", _on_connection.bind(false, source))
	output.connect(&"stopped", _on_stopped.bind(weakref(output), source))
	_outputs[source] = output
	_errors.erase(source)
	if int(output.call(&"start")) != OK:
		_outputs.erase(source)
		if not _errors.has(source):
			_failed(source, "cannot start")
		streams_changed.emit()
		return
	if verbose:
		print("IrisStreaming: %s -> %s (%s)" % [source, c["url"], output.call(&"get_encoder_name")])
	streams_changed.emit()


func _stop(source: String) -> void:
	var output: Object = _outputs.get(source)
	_outputs.erase(source)
	_samples.erase(source)
	if output != null:
		output.call(&"stop")
		if verbose:
			print("IrisStreaming: %s stopped" % source)
	streams_changed.emit()


func _failed(source: String, message: String) -> void:
	_errors[source] = message
	push_warning("IrisStreaming: %s: %s" % [source, message])


## Per-frame KLV: the camera as it was when the picture was drawn.
func _klv(_frame: int, source: String) -> PackedByteArray:
	var s: Dictionary = _samples.get(source, {})
	if s.is_empty():
		s = _sample(source)
	if s.is_empty():
		return PackedByteArray()
	return IrisKlv.encode(IrisKlv.describe(s, _terrain))


## Per-frame SEI metadata.
func _metadata(frame: int, source: String) -> Dictionary:
	var data := {"t": int(Time.get_unix_time_from_system() * 1e9), "frame": frame, "source": source}
	var camera := _camera_of(source)
	var s: Dictionary = _samples.get(source, {})
	if s.is_empty():
		s = _sample(source)
	if not s.is_empty():
		var attitude := IrisKlv.attitude(s)
		data.merge({"t": int(float(s.time) * 1e9), "latitude": s.lla[0], "longitude": s.lla[1], "height": s.lla[2],
				"heading": attitude.x, "pitch": attitude.y, "roll": attitude.z}, true)
	if camera != null:
		data["fov"] = camera.fov
	return data


func _apply_all() -> void:
	for source in _config:
		if _config[source]["enabled"] and not _outputs.has(source):
			_start(source)


func _on_views_changed() -> void:
	var present := sources()
	for source in _outputs.keys():
		if source not in present:
			_stop(source)
	_apply_all()
	streams_changed.emit()


func _on_error(message: String, source: String) -> void:
	_failed(source, message)


func _on_warning(message: String, source: String) -> void:
	if verbose:
		print("IrisStreaming: %s: %s" % [source, message])


func _on_connection(url: String, connected: bool, source: String) -> void:
	if verbose:
		print("IrisStreaming: %s: %s %s" % [source, "connected" if connected else "disconnected", url])
	streams_changed.emit()


## The stream stopped by itself (an error, or its source was freed).
func _on_stopped(output_ref: WeakRef, source: String) -> void:
	if _outputs.get(source) == output_ref.get_ref() and output_ref.get_ref() != null:
		_outputs.erase(source)
		streams_changed.emit()
