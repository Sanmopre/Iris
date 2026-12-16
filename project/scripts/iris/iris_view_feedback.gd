class_name IrisViewFeedback
extends RefCounted
## What Iris makes of the host's views, back to the host: one iris.ViewFeedback object (project/types/stl/iris/
## feedback.stl) per view IgViewManager renders, published on Iris' publish bus as "<view>_feedback" and removed with
## the view. The view objects and their sensor objects are the host's (they only carry settings); this carries what
## Iris computes from them:
## - status: why the view does not render ("" when it does);
## - electroOptic: the EO camera's lens range and status (IrisEoSen.feedback), twice a second;
## - infrared: the IR camera's status (IrisIrSen.feedback), twice a second;
## - gimbal: a GimbalView's configuration in use, target, error and status (IrisGimbal.feedback), ten times a second.
## Values are only written when they change, so nothing is sent otherwise.

const GIMBAL_PERIOD := 0.1
const SENSOR_PERIOD := 0.5

var bus := ""
var _views: WeakRef # IgViewManager
var _objects := {} # view name -> _Feedback
var _gimbal_wait := 0.0
var _sensor_wait := 0.0


func _init(views: IgViewManager) -> void:
	_views = weakref(views)
	var config := views.get_node_or_null(^"/root/IrisConfig")
	bus = config.get_publish_bus() if config != null else "iris.control"
	views.views_changed.connect(_on_views_changed)
	_on_views_changed()


func close() -> void:
	for view_name in _objects:
		_objects[view_name].unpublish()
	_objects.clear()


func _on_views_changed() -> void:
	var views: IgViewManager = _views.get_ref()
	if views == null:
		return
	var names := {}
	for view in views.get_views():
		names[view.view_name] = true
		if not _objects.has(view.view_name):
			_add(view.view_name)
	for view_name in _objects.keys():
		if not names.has(view_name):
			_objects[view_name].unpublish()
			_objects.erase(view_name)


func _add(view_name: String) -> void:
	var object := _Feedback.new(view_name + "_feedback")
	object.publish_failed.connect(_on_publish_failed.bind(view_name + "_feedback"))
	if object.publish(bus, {"view": view_name}) != OK:
		push_error("IrisViewFeedback: cannot publish %s on %s" % [object.get_object_name(), bus])
	_objects[view_name] = object


func _on_publish_failed(error: String, object_name: String) -> void:
	push_error("IrisViewFeedback: cannot publish %s on %s: %s" % [object_name, bus, error])


## Called by IgViewManager every frame.
func update(delta: float) -> void:
	var views: IgViewManager = _views.get_ref()
	if views == null:
		return
	_gimbal_wait -= delta
	_sensor_wait -= delta
	var with_gimbal := _gimbal_wait <= 0.0
	var with_sensor := _sensor_wait <= 0.0
	if with_gimbal:
		_gimbal_wait = GIMBAL_PERIOD
	if with_sensor:
		_sensor_wait = SENSOR_PERIOD
	var glue := IrisGimbal.find(views.get_tree())
	for view in views.get_views():
		var object: _Feedback = _objects.get(view.view_name)
		if object == null:
			continue
		_put(object, &"status", view.status)
		if with_sensor:
			var s := view.get_sensor()
			var eo: Variant = IrisEoSen.feedback(s) if s != null and view.sensor_kind == IgView.Sensor.EO else null
			var ir: Variant = IrisIrSen.feedback(s, view.camera) if s != null and view.sensor_kind == IgView.Sensor.IR else null
			_put(object, &"electroOptic", eo)
			_put(object, &"infrared", ir)
		if with_gimbal:
			var g: Variant = null
			if view.kind == IgView.Kind.GIMBAL and glue != null:
				var f := glue.feedback(view.view_name)
				g = f if not f.is_empty() else null
			_put(object, &"gimbal", g)


static func _put(object: _Feedback, property: StringName, value: Variant) -> void:
	var old: Variant = object.sen_local.get_property(property)
	if old is SenStruct:
		old = SenStruct._as_dict(old)
	if IrisGimbalSen._same(old, value):
		return
	object.sen_local.set_property(property, value)


class _Feedback extends SenFeedback.ViewFeedbackBase:
	pass
