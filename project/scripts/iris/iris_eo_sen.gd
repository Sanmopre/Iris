class_name IrisEoSen
extends RefCounted
## Sen side of the EO cameras (IrisEo): one iris.EoCamera object (project/types/stl/iris/eo.stl) per camera, on the
## publish bus: "eo_free" for the free-fly camera and "eo_<view>" for every host view. The host writes the
## settings (enabled, profile, zoom, focus, gain, exposure, visibility, turbulence, stages); Iris writes back
## what the camera really uses (clamped values, the profile's focal length range) and, while enabled, `status`.
## The EO module itself knows nothing of Sen: everything goes through EOSensor's properties and methods.

## EOSensor stage name -> EoStages field.
const STAGE_FIELDS := {
	"geometry": "geometry", "exposure": "exposure", "haze": "haze", "turbulence": "turbulence", "blur": "blur",
	"depth_of_field": "depthOfField", "distortion": "distortion", "vignetting": "vignetting",
	"chromatic_aberration": "chromaticAberration", "veiling_glare": "veilingGlare", "bloom": "bloom",
	"starburst": "starburst", "ghosts": "ghosts", "blooming": "blooming", "smear": "smear", "spectral": "spectral",
	"bayer": "bayer", "noise": "noise", "fixed_pattern": "fixedPattern", "defects": "defects", "agc": "agc",
	"response": "response", "quantization": "quantization", "sharpening": "sharpening",
	"compression": "compression", "interlacing": "interlacing", "symbology": "symbology",
}
const STATUS_PERIOD := 0.5

var bus := ""
var _eo: WeakRef # IrisEo
var _objects := {} # camera name -> _EoCamera
var _status_wait := 0.0


func _init(eo: IrisEo) -> void:
	_eo = weakref(eo)
	var config := eo.get_node_or_null(^"/root/IrisConfig")
	bus = config.get_publish_bus() if config != null else "ig.control"
	_add(IrisEo.FREE_CAMERA)
	var views := eo.get_tree().get_first_node_in_group(&"ig_view_manager")
	if views == null:
		views = IrisEo._find_type(eo.get_tree().root, "IgViewManager")
	if views != null:
		views.connect(&"views_changed", _on_views_changed.bind(weakref(views)))
		_on_views_changed(weakref(views))


func close() -> void:
	for camera_name in _objects:
		_objects[camera_name].unpublish()
	_objects.clear()


func _on_views_changed(views_ref: WeakRef) -> void:
	var views = views_ref.get_ref()
	if views == null:
		return
	var names := {}
	for view in views.call(&"get_views"):
		names[str(view.view_name)] = true
		if not _objects.has(str(view.view_name)):
			_add(str(view.view_name))
	for camera_name in _objects.keys():
		if camera_name != IrisEo.FREE_CAMERA and not names.has(camera_name):
			_objects[camera_name].unpublish()
			_objects.erase(camera_name)


func _add(camera_name: String) -> void:
	var object := _EoCamera.new("eo_" + camera_name)
	object.camera_name = camera_name
	_fill(object, true)
	# Bound by name: the object's own signals must not hold the object (a reference cycle)
	object.property_set_remotely.connect(_on_remote_set.bind(camera_name))
	object.publish_failed.connect(_on_publish_failed.bind("eo_" + camera_name))
	if object.publish(bus, {"camera": camera_name}) != OK:
		push_error("IrisEoSen: cannot publish %s on %s" % [object.get_object_name(), bus])
	_objects[camera_name] = object


## The camera a name stands for.
func camera_of(camera_name: String) -> Camera3D:
	var eo: IrisEo = _eo.get_ref()
	if eo == null:
		return null
	if camera_name == IrisEo.FREE_CAMERA:
		return eo.geo_camera
	var views := IrisEo._find_type(eo.get_tree().root, "IgViewManager")
	var view: Node = views.call(&"get_view", camera_name) if views != null else null
	if view == null:
		for v in (views.call(&"get_views") if views != null else []):
			if str(v.view_name) == camera_name:
				view = v
	return view.get(&"camera") if view != null else null


## Called by IrisEo every frame: the objects follow their sensors.
func update(delta: float) -> void:
	_status_wait -= delta
	var with_status := _status_wait <= 0.0
	if with_status:
		_status_wait = STATUS_PERIOD
	for camera_name in _objects:
		_fill(_objects[camera_name], with_status)


func _sensor(object: _EoCamera, create: bool) -> Node:
	var eo: IrisEo = _eo.get_ref()
	var camera := camera_of(object.camera_name)
	if eo == null or camera == null:
		return null
	return eo.sensor_for(camera, create, object.camera_name)


## Writes what the sensor uses into the object (only values that changed, so nothing is sent otherwise).
func _fill(object: _EoCamera, with_status: bool) -> void:
	var s := _sensor(object, false)
	if s == null:
		# No EO camera on this view yet (made when the host first writes to it): off, with the free-fly camera's
		# list of profiles
		_put(object, &"enabled", false)
		var eo: IrisEo = _eo.get_ref()
		var free := eo.sensor_for(eo.geo_camera, false) if eo != null else null
		if free != null:
			_put(object, &"availableProfiles", Array(free.call(&"available_profiles")))
		return
	var enabled := bool(s.call(&"is_enabled"))
	_put(object, &"enabled", enabled)
	_put(object, &"profile", str(s.get(&"profile_name")))
	_put(object, &"availableProfiles", Array(s.call(&"available_profiles")))
	var r: Vector2 = s.call(&"focal_length_range")
	_put(object, &"focalLengthMinMm", float(r.x))
	_put(object, &"focalLengthMaxMm", float(r.y))
	_put(object, &"focalLengthMm", float(s.get(&"focal_length_mm")))
	var fov: Vector2 = s.call(&"get_fov_deg")
	_put(object, &"horizontalFovDeg", float(fov.x))
	_put(object, &"focusDistanceM", float(s.get(&"focus_distance_m")))
	_put(object, &"gainMode", int(s.get(&"gain_mode")))
	_put(object, &"manualGainDb", float(s.get(&"manual_gain_db")))
	_put(object, &"exposureTimeS", float(s.get(&"exposure_time_s")))
	_put(object, &"exposureCompensationEv", float(s.get(&"exposure_compensation_ev")))
	_put(object, &"visibilityKm", float(s.get(&"visibility_km")))
	_put(object, &"turbulence", float(s.get(&"turbulence")))
	var stages := {}
	for stage in STAGE_FIELDS:
		stages[STAGE_FIELDS[stage]] = bool(s.call(&"get_stage", stage))
	_put(object, &"stages", stages)
	if with_status and enabled:
		var st: Dictionary = s.call(&"get_status")
		var fov_now: Vector2 = st.get("fov_deg", fov)
		_put(object, &"status", {
			"gainDb": float(st.get("gain_db", 0.0)),
			"exposureTimeS": float(st.get("exposure_time_s", 0.0)),
			"fNumber": float(st.get("f_number", 0.0)),
			"horizontalFovDeg": float(fov_now.x),
			"verticalFovDeg": float(fov_now.y),
			"sunVisibility": float(st.get("sun_visibility", 0.0)),
			"meanLevel": float(st.get("mean_level", 0.0)),
			"focusDistanceM": float(st.get("focus_m", 0.0)),
			"gpuMs": float(st.get("gpu_ms", 0.0)),
		})


static func _put(object: _EoCamera, property: StringName, value: Variant) -> void:
	var old = object.sen_local.get_property(property)
	if old != null and typeof(old) == typeof(value):
		if value is float and is_equal_approx(old, value):
			return
		if not value is float and old == value:
			return
	elif value is float and (old is int or old is float) and is_equal_approx(float(old), value):
		return
	object.sen_local.set_property(property, value)


func _on_publish_failed(error: String, object_name: String) -> void:
	push_error("IrisEoSen: cannot publish %s on %s: %s" % [object_name, bus, error])


func _on_remote_set(property: StringName, value: Variant, camera_name: String) -> void:
	if _objects.has(camera_name):
		_on_set(property, value, _objects[camera_name])


## The host wrote a property: applied to the sensor (made if needed); the object then shows what was applied.
func _on_set(property: StringName, value: Variant, object: _EoCamera) -> void:
	var eo: IrisEo = _eo.get_ref()
	var camera := camera_of(object.camera_name)
	if eo == null or camera == null:
		return
	if property == &"enabled":
		eo.set_eo(camera, bool(value))
		_fill(object, true)
		return
	var s := eo.sensor_for(camera, true, object.camera_name)
	if s == null:
		return
	match property:
		&"profile":
			if not s.call(&"load_profile", str(value)):
				push_warning("IrisEoSen: %s: no profile '%s'" % [object.get_object_name(), value])
		&"focalLengthMm":
			s.set(&"focal_length_mm", float(value))
		&"horizontalFovDeg":
			s.call(&"set_horizontal_fov_deg", float(value))
		&"focusDistanceM":
			s.set(&"focus_distance_m", maxf(float(value), 0.0))
		&"gainMode":
			s.set(&"gain_mode", clampi(int(value), 0, 1))
		&"manualGainDb":
			s.set(&"manual_gain_db", float(value))
		&"exposureTimeS":
			s.set(&"exposure_time_s", maxf(float(value), 1e-6))
		&"exposureCompensationEv":
			s.set(&"exposure_compensation_ev", float(value))
		&"visibilityKm":
			s.set(&"visibility_km", maxf(float(value), 0.0))
		&"turbulence":
			s.set(&"turbulence", maxf(float(value), 0.0))
		&"stages":
			var stages: Dictionary = SenStruct._as_dict(value)
			for stage in STAGE_FIELDS:
				if stages.has(STAGE_FIELDS[stage]):
					s.call(&"set_stage", stage, bool(stages[STAGE_FIELDS[stage]]))
	_fill(object, false)


class _EoCamera extends SenEo.EoCameraBase:
	var camera_name := ""
