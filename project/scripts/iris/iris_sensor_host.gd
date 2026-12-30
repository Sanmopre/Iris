class_name IrisSensorHost
extends Node
## Puts one kind of sensor (SensorCamera) on Iris' cameras. IrisEo is the host of the EO cameras, IrisIr of the infrared ones.
##
## - `toggle_key` switches the free-fly GeoCamera between its plain picture and the sensor; the mouse wheel is then the
##   sensor's zoom.
## - Views whose sensorObject names a sensor of this kind get one with attach_view().
## - One sensor at a time drives a camera: set_on() switches off what another host has on it, and in_use() says which
##   sensor that is. Nothing else enables or disables them.
## - Profiles: the module's, and the configuration folder's `<eo|ir>_profiles/*.json`.

const GROUP := &"iris_sensor_host"
## Name of the free-fly camera's sensor.
const FREE_CAMERA := "free"

signal sensors_changed

@export var geo_camera: Camera3D
@export var toggle_key := KEY_NONE
## Profile of new sensors ("" = the module's first one).
@export var default_profile := ""
@export var verbose := true

var _sensors: Dictionary[Camera3D, SensorCamera] = {}
var _names := {} # Camera3D -> name (FREE_CAMERA or the view's)


## The sensor that drives `camera` now, of any kind, or null: its plain picture.
static func in_use(tree: SceneTree, camera: Camera3D) -> SensorCamera:
	for host: IrisSensorHost in tree.get_nodes_in_group(GROUP):
		if host.is_on(camera):
			return host.sensor_for(camera, false)
	return null


func _ready() -> void:
	add_to_group(GROUP)
	process_priority = IrisOrder.SENSOR_SETTINGS
	if geo_camera == null:
		geo_camera = IrisNodes.find(get_tree(), &"GeoCamera") as Camera3D


# --- What each kind does its own way ------------------------------------------------------------------------

## "EO" or "IR".
func _kind() -> String:
	return ""


func _make() -> SensorCamera:
	return null


## A new sensor is in the tree with its profile: give it Iris' settings.
func _set_up(_camera: Camera3D, _sensor: SensorCamera) -> void:
	pass


## A sensor is about to be switched on, or has just been (free-fly camera: the wheel becomes its zoom).
func _before_on(_camera: Camera3D, _sensor: SensorCamera) -> void:
	pass


func _free_camera_on(_sensor: SensorCamera) -> void:
	pass


## The free-fly camera's sensor is about to be switched off.
func _free_camera_off(_sensor: SensorCamera) -> void:
	pass


# --- Sensors ------------------------------------------------------------------------------------------------

## The sensor of `camera` (made, off, when `create`), or null.
func sensor_for(camera: Camera3D, create := true, sensor_name := "") -> SensorCamera:
	if camera == null:
		return null
	if is_instance_valid(_sensors.get(camera)):
		return _sensors[camera]
	if not create:
		return null
	var s := _make()
	if sensor_name.is_empty():
		sensor_name = FREE_CAMERA if camera == geo_camera else str(camera.name)
	s.name = ("%s_%s" % [_kind(), sensor_name]).validate_node_name()
	s.camera = camera
	var config := get_node_or_null(^"/root/IrisConfig")
	if config != null and not config.config_dir.is_empty():
		var dir: String = config.config_dir.path_join(_kind().to_lower() + "_profiles")
		if DirAccess.dir_exists_absolute(dir):
			s.profile_dirs = PackedStringArray([dir])
	add_child(s)
	if not default_profile.is_empty():
		s.load_profile(default_profile)
	_sensors[camera] = s
	_names[camera] = sensor_name
	_set_up(camera, s)
	if not camera.tree_exiting.is_connected(remove_sensor):
		camera.tree_exiting.connect(remove_sensor.bind(camera), CONNECT_ONE_SHOT)
	sensors_changed.emit()
	return s


## Switches the sensor of `camera` off and frees it.
func remove_sensor(camera: Camera3D) -> void:
	set_on(camera, false)
	var s: SensorCamera = _sensors.get(camera)
	_sensors.erase(camera)
	_names.erase(camera)
	if is_instance_valid(s):
		s.queue_free()
	sensors_changed.emit()


func is_on(camera: Camera3D) -> bool:
	var s := sensor_for(camera, false)
	return s != null and s.is_enabled()


## Switches the sensor of `camera` on (and any other kind's off) or off. Returns it, or null if there is none.
func set_on(camera: Camera3D, on: bool) -> SensorCamera:
	var s := sensor_for(camera, on)
	if s == null or on == s.is_enabled():
		return s
	if on:
		for other: IrisSensorHost in get_tree().get_nodes_in_group(GROUP):
			if other != self:
				other.set_on(camera, false)
		_before_on(camera, s)
		s.enable()
		if camera == geo_camera:
			_free_camera_on(s)
	else:
		if camera == geo_camera:
			_free_camera_off(s)
		s.disable()
	if verbose:
		print("[%s] %s: %s %s" % [name, _names.get(camera, camera.name), _kind(), "on" if on else "off"])
	return s


## A view asks for this kind of picture (IgView, for its sensorObject): the sensor, on.
func attach_view(camera: Camera3D, view_name: String) -> SensorCamera:
	sensor_for(camera, true, view_name)
	return set_on(camera, true)


func detach_view(camera: Camera3D) -> void:
	set_on(camera, false)


## The sensors of the cameras that are still there: {Camera3D: SensorCamera}.
func _living() -> Dictionary[Camera3D, SensorCamera]:
	for camera in _sensors.keys():
		if not is_instance_valid(camera) or not is_instance_valid(_sensors[camera]):
			_sensors.erase(camera)
			_names.erase(camera)
	return _sensors


func _unhandled_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo or event.keycode != toggle_key or geo_camera == null:
		return
	_key_pressed(event)
	get_viewport().set_input_as_handled()


func _key_pressed(_event: InputEventKey) -> void:
	set_on(geo_camera, not is_on(geo_camera))
