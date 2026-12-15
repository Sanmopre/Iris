class_name IrisGimbalSen
extends RefCounted
## Sen side of the gimbals (IrisGimbal): one iris.Gimbal object (project/types/stl/iris/gimbal.stl) per camera, on the
## publish bus: "gimbal_free" for the free-fly camera and "gimbal_<view>" for every host view. The host calls its
## methods (lookAt, lookAtGround, track, lockPoint, setAngles, setAzimuthElevation, setRates, scan, stow, release)
## and writes profile and configuration; Iris writes back the configuration in use, the target and, while the gimbal
## is on, `status`. The gimbal module itself knows nothing of Sen: everything goes through Gimbal's methods.

## GimbalConfiguration field -> GimbalProfile property.
const CONFIG_FIELDS := {
	"panContinuous": "pan_continuous", "panMinDeg": "pan_min_deg", "panMaxDeg": "pan_max_deg",
	"tiltMinDeg": "tilt_min_deg", "tiltMaxDeg": "tilt_max_deg", "panRateMaxDegS": "pan_rate_max_deg_s",
	"tiltRateMaxDegS": "tilt_rate_max_deg_s", "accelerationDegS2": "acceleration_deg_s2",
	"bandwidthHz": "bandwidth_hz", "stabilized": "stabilized", "derotate": "derotate", "jitterUrad": "jitter_urad",
	"vibrationUrad": "vibration_urad", "trackNoiseUrad": "track_noise_urad", "trackLatencyS": "track_latency_s",
	"trackLead": "track_lead", "coastS": "coast_s", "onTargetDeg": "on_target_deg", "stowPanDeg": "stow_pan_deg",
	"stowTiltDeg": "stow_tilt_deg",
}
const STATUS_PERIOD := 0.1

var bus := ""
var _glue: WeakRef # IrisGimbal
var _objects := {} # camera name -> _Gimbal
var _status_wait := 0.0
var _views_ref: WeakRef


func _init(glue: IrisGimbal) -> void:
	_glue = weakref(glue)
	var config := glue.get_node_or_null(^"/root/IrisConfig")
	bus = config.get_publish_bus() if config != null else "ig.control"
	if glue.geo_camera != null:
		_add(IrisGimbal.FREE_CAMERA)
	var views := glue.view_manager
	if views != null:
		_views_ref = weakref(views)
		views.connect(&"views_changed", _on_views_changed)
		_on_views_changed()


func close() -> void:
	for camera_name in _objects:
		_objects[camera_name].unpublish()
	_objects.clear()


func _on_views_changed() -> void:
	var views = _views_ref.get_ref() if _views_ref != null else null
	var glue: IrisGimbal = _glue.get_ref()
	if views == null or glue == null:
		return
	var names := {}
	for view in views.call(&"get_views"):
		names[str(view.view_name)] = true
		if not _objects.has(str(view.view_name)):
			_add(str(view.view_name))
	for camera_name in _objects.keys():
		if camera_name != IrisGimbal.FREE_CAMERA and not names.has(camera_name):
			_objects[camera_name].unpublish()
			_objects.erase(camera_name)
	glue.prune()


func _add(camera_name: String) -> void:
	var object := _Gimbal.new("gimbal_" + camera_name)
	object.camera_name = camera_name
	object.adapter = weakref(self)
	_fill(object, true)
	# Bound by name: the object's own signals must not hold the object (a reference cycle)
	object.property_set_remotely.connect(_on_remote_set.bind(camera_name))
	object.publish_failed.connect(_on_publish_failed.bind("gimbal_" + camera_name))
	if object.publish(bus, {"camera": camera_name}) != OK:
		push_error("IrisGimbalSen: cannot publish %s on %s" % [object.get_object_name(), bus])
	_objects[camera_name] = object


## Called by IrisGimbal every frame: the objects follow their gimbals.
func update(delta: float) -> void:
	_status_wait -= delta
	var with_status := _status_wait <= 0.0
	if with_status:
		_status_wait = STATUS_PERIOD
	for camera_name in _objects:
		_fill(_objects[camera_name], with_status)


## The gimbal of an object's camera (made when `create`), or null.
func gimbal_of(object: _Gimbal, create: bool) -> RefCounted:
	var glue: IrisGimbal = _glue.get_ref()
	return glue.gimbal_for(object.camera_name, create) if glue != null else null


## Writes what the gimbal uses into the object (only values that changed, so nothing is sent otherwise).
func _fill(object: _Gimbal, with_status: bool) -> void:
	var glue: IrisGimbal = _glue.get_ref()
	if glue == null:
		return
	_put(object, &"availableProfiles", Array(glue.available_profiles()))
	var g := gimbal_of(object, false)
	if g == null:
		# No gimbal on this camera yet (made when the host first commands it): the default profile's values
		_put(object, &"profile", glue.default_profile)
		if not object.config_filled:
			var p := glue.load_profile(glue.default_profile)
			if p != null:
				_put(object, &"configuration", _config_of(p))
				object.config_filled = true
		return
	var p: RefCounted = g.get(&"profile")
	_put(object, &"profile", str(p.get(&"name")))
	_put(object, &"configuration", _config_of(p))
	_put(object, &"target", str(g.get(&"target_name")))
	if with_status:
		var st: Dictionary = g.call(&"get_status")
		var on := int(st.mode) != IrisGimbal.MODE_OFF
		if on or not object.off_sent:
			object.off_sent = not on
			_put(object, &"status", {
				"mode": int(st.mode), "trackState": int(st.track_state),
				"panDeg": float(st.pan), "tiltDeg": float(st.tilt),
				"panRateDegS": float(st.pan_rate), "tiltRateDegS": float(st.tilt_rate),
				"azimuthDeg": float(st.azimuth), "elevationDeg": float(st.elevation),
				"errorDeg": float(st.error_deg), "onTarget": bool(st.on_target), "atLimit": bool(st.at_limit),
				"pointValid": bool(st.point_valid), "pointLat": float(st.lat), "pointLon": float(st.lon),
				"pointAlt": float(st.alt), "slantRangeM": float(st.range),
			})


static func _config_of(p: RefCounted) -> Dictionary:
	var c := {}
	for field in CONFIG_FIELDS:
		c[field] = p.get(CONFIG_FIELDS[field])
	return c


static func _put(object: _Gimbal, property: StringName, value: Variant) -> void:
	var old = object.sen_local.get_property(property)
	if old is SenStruct:
		old = SenStruct._as_dict(old)
	if old != null and typeof(old) == typeof(value):
		if value is float and is_equal_approx(old, value):
			return
		if value is Dictionary and _same_dict(old, value):
			return
		if not value is float and not value is Dictionary and old == value:
			return
	elif value is float and (old is int or old is float) and is_equal_approx(float(old), value):
		return
	object.sen_local.set_property(property, value)


static func _same_dict(a: Dictionary, b: Dictionary) -> bool:
	for k in b:
		if not a.has(k):
			return false
		var x = a[k]
		var y = b[k]
		if (x is float or x is int) and (y is float or y is int):
			if not is_equal_approx(float(x), float(y)):
				return false
		elif x != y:
			return false
	return true


func _on_publish_failed(error: String, object_name: String) -> void:
	push_error("IrisGimbalSen: cannot publish %s on %s: %s" % [object_name, bus, error])


func _on_remote_set(property: StringName, value: Variant, camera_name: String) -> void:
	if _objects.has(camera_name):
		_on_set(property, value, _objects[camera_name])


## The host wrote a property: applied to the gimbal (made if needed); the object then shows what was applied.
func _on_set(property: StringName, value: Variant, object: _Gimbal) -> void:
	var glue: IrisGimbal = _glue.get_ref()
	var g := gimbal_of(object, true)
	if glue == null or g == null:
		return
	match property:
		&"profile":
			var p := glue.load_profile(str(value))
			if p != null:
				g.call(&"set_profile", p)
			else:
				push_warning("IrisGimbalSen: %s: no profile '%s'" % [object.get_object_name(), value])
		&"configuration":
			var c: Dictionary = SenStruct._as_dict(value)
			var p: RefCounted = g.get(&"profile")
			for field in CONFIG_FIELDS:
				if c.has(field):
					var current = p.get(CONFIG_FIELDS[field])
					p.set(CONFIG_FIELDS[field], bool(c[field]) if current is bool else float(c[field]))
			g.call(&"set_profile", p)
	_fill(object, true)


## A host command: runs `action` on the object's gimbal (made if needed). Returns null (done) or the error.
func command(object: _Gimbal, action: Callable) -> Variant:
	var g := gimbal_of(object, true)
	if g == null:
		var glue: IrisGimbal = _glue.get_ref()
		if glue == null:
			return "Iris is shutting down"
		if not IrisGimbal.available():
			return "the gimbal module is not installed"
		return "no camera '%s'" % object.camera_name
	var err = action.call(g)
	_fill(object, true)
	return err if err is String and not err.is_empty() else null


static func _valid_lat_lon(lat: float, lon: float) -> String:
	if is_nan(lat) or is_nan(lon) or absf(lat) > 90.0 or absf(lon) > 360.0:
		return "latitude must be within -90..90 and longitude within -180..180 (degrees)"
	return ""


static func _finite(values: Array) -> bool:
	for v in values:
		if is_nan(float(v)) or is_inf(float(v)):
			return false
	return true


## The Sen object: forwards the calls to the adapter (weak reference: no cycle).
class _Gimbal extends SenGimbal.GimbalBase:
	var camera_name := ""
	var adapter: WeakRef
	var config_filled := false
	var off_sent := false

	func _run(action: Callable) -> Variant:
		var a: IrisGimbalSen = adapter.get_ref() if adapter != null else null
		return a.command(self, action) if a != null else "Iris is shutting down"

	func _lookAt(latitude: float, longitude: float, altitude: float):
		var err := IrisGimbalSen._valid_lat_lon(latitude, longitude)
		if err.is_empty() and not IrisGimbalSen._finite([altitude]):
			err = "altitude is not a number"
		if not err.is_empty():
			return err
		return _run(func(g): g.call(&"look_at", latitude, longitude, altitude))

	func _lookAtGround(latitude: float, longitude: float):
		var err := IrisGimbalSen._valid_lat_lon(latitude, longitude)
		if not err.is_empty():
			return err
		return _run(func(g): g.call(&"look_at_ground", latitude, longitude))

	func _track(entity: String):
		return _run(func(g): return g.call(&"track", entity))

	func _lockPoint():
		return _run(func(g): return g.call(&"lock_point"))

	func _setAngles(panDeg: float, tiltDeg: float):
		if not IrisGimbalSen._finite([panDeg, tiltDeg]):
			return "angles are not numbers"
		return _run(func(g): g.call(&"set_angles", panDeg, tiltDeg))

	func _setAzimuthElevation(azimuthDeg: float, elevationDeg: float):
		if not IrisGimbalSen._finite([azimuthDeg, elevationDeg]) or absf(elevationDeg) > 90.0:
			return "elevation must be within -90..90 (degrees)"
		return _run(func(g): g.call(&"set_az_el", azimuthDeg, elevationDeg))

	func _setRates(panRateDegS: float, tiltRateDegS: float):
		if not IrisGimbalSen._finite([panRateDegS, tiltRateDegS]):
			return "rates are not numbers"
		return _run(func(g): g.call(&"set_rates", panRateDegS, tiltRateDegS))

	func _scan(centerAzimuthDeg: float, widthDeg: float, elevationDeg: float, bars: int, barSpacingDeg: float, rateDegS: float):
		if not IrisGimbalSen._finite([centerAzimuthDeg, widthDeg, elevationDeg, barSpacingDeg, rateDegS]):
			return "scan values are not numbers"
		return _run(func(g): return g.call(&"scan", centerAzimuthDeg, widthDeg, elevationDeg, bars, barSpacingDeg, rateDegS))

	func _stow():
		return _run(func(g): g.call(&"stow"))

	func _release():
		return _run(func(g): g.call(&"release"))
