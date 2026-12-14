class_name IrisStreamingSen
extends RefCounted
## Sen side of the video streams (IrisStreaming): one iris.VideoStream object (project/types/stl/iris/streaming.stl)
## per source, on the publish bus: "stream_window", "stream_free" and "stream_<view>" for every view. The host writes
## the settings (enabled, url, codec, quality, size, fps, bitrate); Iris writes back what is used and, while
## enabled, `status` once a second.

const STATUS_PERIOD := 1.0
const FIELDS := ["enabled", "url", "codec", "quality", "width", "height", "fps", "targetBitrateKbps"]

var bus := ""
var _streaming: WeakRef # IrisStreaming
var _objects := {} # source -> _VideoStream
var _status_wait := 0.0


func _init(streaming: IrisStreaming) -> void:
	_streaming = weakref(streaming)
	var config := streaming.get_node_or_null(^"/root/IrisConfig")
	bus = config.get_publish_bus() if config != null else "ig.control"
	streaming.streams_changed.connect(_sync_sources)
	_sync_sources()


func close() -> void:
	for source in _objects:
		_objects[source].unpublish()
	_objects.clear()


## Objects for the sources there are; the ones of views that are gone are withdrawn.
func _sync_sources() -> void:
	var streaming: IrisStreaming = _streaming.get_ref()
	if streaming == null:
		return
	var present := streaming.sources()
	for source in present:
		if not _objects.has(source):
			_add(source)
	for source in _objects.keys():
		if source not in present:
			_objects[source].unpublish()
			_objects.erase(source)
	for source in _objects:
		_fill(_objects[source], false)


func _add(source: String) -> void:
	var object := _VideoStream.new("stream_" + source)
	object.source_name = source
	_fill(object, true)
	object.property_set_remotely.connect(_on_remote_set.bind(source))
	object.publish_failed.connect(_on_publish_failed.bind("stream_" + source))
	if object.publish(bus, {"source": source}) != OK:
		push_error("IrisStreamingSen: cannot publish %s on %s" % [object.get_object_name(), bus])
	_objects[source] = object


## Called by IrisStreaming every frame.
func update(delta: float) -> void:
	_status_wait -= delta
	if _status_wait > 0.0:
		return
	_status_wait = STATUS_PERIOD
	for source in _objects:
		_fill(_objects[source], true)


func _fill(object: _VideoStream, with_status: bool) -> void:
	var streaming: IrisStreaming = _streaming.get_ref()
	if streaming == null:
		return
	var c := streaming.get_config(object.source_name)
	for field in FIELDS:
		_put(object, StringName(field), c[field])
	if not with_status:
		return
	var s := streaming.get_stats(object.source_name)
	_put(object, &"status", {
		"running": streaming.is_streaming(object.source_name),
		"connected": bool(s.get("connected", false)),
		"encoder": str(s.get("encoder_name", "")),
		"hardware": bool(s.get("hardware", false)),
		"width": int(s.get("width", 0)),
		"height": int(s.get("height", 0)),
		"fpsEncoded": float(s.get("fps_encoded", 0.0)),
		"bitrateKbps": float(s.get("bitrate_kbps_actual", 0.0)),
		"droppedFrames": int(s.get("dropped_frames", 0)),
		"reconnects": int(s.get("reconnects", 0)),
		"encodeMs": float(s.get("encode_ms_avg", 0.0)),
		"error": str(s.get("error", "")),
	})


static func _put(object: _VideoStream, property: StringName, value: Variant) -> void:
	var old = object.sen_local.get_property(property)
	if old is Dictionary and value is Dictionary:
		if old.hash() == value.hash():
			return
	elif old != null and typeof(old) == typeof(value):
		if value is float and is_equal_approx(old, value):
			return
		if not value is float and old == value:
			return
	object.sen_local.set_property(property, value)


func _on_publish_failed(error: String, object_name: String) -> void:
	push_error("IrisStreamingSen: cannot publish %s on %s: %s" % [object_name, bus, error])


## The host wrote a setting: applied (a running stream restarts, or changes its bitrate in place).
func _on_remote_set(property: StringName, value: Variant, source: String) -> void:
	var streaming: IrisStreaming = _streaming.get_ref()
	if streaming == null or not _objects.has(source) or str(property) not in FIELDS:
		return
	streaming.configure(source, {str(property): value})
	_fill(_objects[source], true)


class _VideoStream extends SenStreaming.VideoStream_Base:
	var source_name := ""
