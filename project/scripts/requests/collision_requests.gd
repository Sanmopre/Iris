class_name CollisionRequests
extends Node
## Answers the ig_interface.CollisionDetectionRequest objects of hosts: what CollisionService finds for each goes out as a
## CollisionDetectionResponse "<request>_response", its lists when they change and its events as the request wants them.
## Made by IgRequestManager as its child, which hands it the objects. Works after the entities have been placed.

const REQUEST_CLASS := "ig_interface.CollisionDetectionRequest"
const Reporting := SenCollisionRequests.CollisionReporting
const Phase := SenCollisionRequests.CollisionPhase


class Standing:
	var source: SenObject
	var request := CollisionService.Request.new()
	var reporting := Reporting.everyFrame
	var response: SenCollisionRequests.CollisionDetectionResponseBase
	var changed := false
	var error := ""


var service: CollisionService
## Bus of the responses.
var bus := ""
var verbose := true

## The collisions of this frame are known (CollisionDebugDraw).
signal stepped

var _standing: Dictionary[int, Standing] = {} # Sen object id


func _init() -> void:
	process_priority = IrisOrder.ON_ENTITIES


func _ready() -> void:
	var draw := CollisionDebugDraw.new()
	draw.name = "DebugDraw"
	draw.requests = self
	add_child(draw)


func _exit_tree() -> void:
	for id in _standing.keys():
		remove(id)


func add(obj: SenObject) -> void:
	var id := obj.get_id()
	if _standing.has(id):
		return
	var s := Standing.new()
	s.source = obj
	s.request.name = obj.get_name() if not obj.get_name().is_empty() else obj.get_local_name()
	_read(s)
	var response_name := s.request.name + IgRequestManager.RESPONSE_SUFFIX
	s.response = SenCollisionRequests.CollisionDetectionResponseBase.new(response_name)
	var err := s.response.publish(bus, {"requestName": s.request.name})
	if err != OK:
		push_error("CollisionRequests: cannot publish %s on %s (error %d)" % [response_name, bus, err])
		return
	_standing[id] = s
	service.requests.append(s.request)
	obj.property_changed.connect(_on_changed.bind(id))
	if verbose:
		print("[CollisionRequests] %s: %d segments, %d volumes, answered by %s on %s" % [s.request.name, s.request.segments.size(),
			s.request.volumes.size(), response_name, bus])


func remove(id: int) -> void:
	var s: Standing = _standing.get(id)
	if s == null:
		return
	_standing.erase(id)
	service.requests.erase(s.request)
	if is_instance_valid(s.source) and s.source.property_changed.is_connected(_on_changed):
		s.source.property_changed.disconnect(_on_changed)
	s.response.unpublish()
	if verbose:
		print("[CollisionRequests] %s removed" % s.request.name)


## Names of the requests answered now.
func get_requests() -> PackedStringArray:
	return PackedStringArray(_standing.values().map(func(s): return s.request.name))


func _on_changed(_property: StringName, _value: Variant, id: int) -> void:
	if _standing.has(id):
		_standing[id].changed = true


static func _read(s: Standing) -> void:
	s.changed = false
	s.reporting = int(s.source.get_property(&"reporting")) as SenCollisionRequests.CollisionReporting
	s.request.read(IgRequestManager.plain(s.source.get_property(&"owner")), bool(s.source.get_property(&"enabled")),
		IgRequestManager.plain(s.source.get_property(&"segments")), IgRequestManager.plain(s.source.get_property(&"volumes")))


func _process(_delta: float) -> void:
	if _standing.is_empty():
		return
	IrisProfiler.begin(&"Requests: collisions")
	for id in _standing:
		if _standing[id].changed:
			_read(_standing[id])
	service.step()
	for id in _standing:
		_answer(_standing[id])
	IrisProfiler.end()
	stepped.emit()


func _answer(s: Standing) -> void:
	var r := s.request
	if r.error != s.error:
		s.error = r.error
		if verbose and not r.error.is_empty():
			print("[CollisionRequests] %s: %s" % [r.name, r.error])
	var out := s.response.sen_local
	if bool(out.get_property(&"ownerFound")) != r.found:
		out.set_property(&"ownerFound", r.found)
	_answer_kind(s, &"segmentCollisions", r.segment_collisions, r.ended_segments,
		func(c): s.response.emit_segmentCollision(SenCollisionRequests.SegmentCollision.from_dict(c)))
	_answer_kind(s, &"volumeCollisions", r.volume_collisions, r.ended_volumes,
		func(c): s.response.emit_volumeCollision(SenCollisionRequests.VolumeCollision.from_dict(c)))


func _answer_kind(s: Standing, property: StringName, now: Dictionary, ended: Array[Dictionary], emit: Callable) -> void:
	if now.is_empty() and ended.is_empty():
		return
	var list := now.values()
	if not ended.is_empty() or list != s.response.get_meta(property, []):
		s.response.set_meta(property, list)
		s.response.sen_local.set_property(property, list)
	for c in ended:
		emit.call(c)
	for c: Dictionary in list:
		if s.reporting == Reporting.everyFrame or c.phase == Phase.began:
			emit.call(c)
