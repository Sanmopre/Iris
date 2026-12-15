class_name IrisEo
extends Node
## EO (electro-optical) camera simulation on Iris' cameras: the glue to the optional iris_eo module
## (res://addons/iris_eo, EOSensor; see its README). Without the module this node does nothing: no EO page in the
## debug panel, SensorViews of type eo keep the simple sensor shader, no iris.EoCamera objects.
##
## - `toggle_key` (F7) switches the free-fly GeoCamera between its plain image and the EO camera. The mouse wheel
##   zoom then drives the focal length (wide end at zoom 1, long end at the GeoCamera's largest zoom).
## - IgView SensorViews with sensorType eo get an EO camera (attach_view); gain and bright of the SensorView
##   become an exposure compensation, the field of view stays the host's.
## - Every EO camera gets Iris' scene inputs each frame: the Sun light (its colour and energy are in Iris'
##   pre-exposed units), the scene luminance scale from Atmosphere.exposure, the camera's height.
## - Sen: IrisEoSen publishes an iris.EoCamera object per camera (project/types/stl/iris/eo.stl).
## - Profiles: the module's (addons/iris_eo/profiles) and the configuration folder's eo_profiles/*.json.
## Thermal (IrisIr, Infrared) and EO exclude each other on a camera: switching one on switches the other off.
## The module's classes are only reached through `load` and duck typing, so deleting addons/iris_eo leaves Iris
## working.

const MODULE := "res://addons/iris_eo/eo_sensor.gd"
## Name of the free-fly camera's EO camera (Sen object "eo_free").
const FREE_CAMERA := "free"

signal sensors_changed

@export var geo_camera: Camera3D
@export var sun_light: DirectionalLight3D
## For the pre-exposure (optional: found in the tree).
@export var atmosphere: Node
@export var toggle_key := KEY_F7
## Profile of new EO cameras ("" = the module's first one). Iris: the drone gimbal look.
@export var default_profile := "Drone gimbal camera (colour)"
## Haze visibility of new EO cameras (km). 0 = no EO haze: Iris' own atmosphere (aerial perspective) already
## draws the air, and the EO haze on top of it would count it twice. The host adds haze with iris.EoCamera
## visibilityKm (a hazy day: 5-20 km).
@export var default_visibility_km := 0.0
## Show the sensor's symbology (settings readout) on the free-fly camera: off, a clean drone-camera image.
@export var symbology := false
## Show it on host views too.
@export var symbology_on_views := false
@export var verbose := true

var _sensors := {} # Camera3D -> EOSensor
var _names := {} # Camera3D -> name (FREE_CAMERA or the view's)
var _geo_saved := {}
var _sen: RefCounted


## True when the iris_eo module is installed.
static func available() -> bool:
	return ResourceLoader.exists(MODULE)


static func find(tree: SceneTree) -> IrisEo:
	return tree.get_first_node_in_group(&"iris_eo") as IrisEo if tree != null else null


func _ready() -> void:
	add_to_group(&"iris_eo")
	process_priority = 900 # before the sensors (1000)
	if not available():
		return
	if geo_camera == null:
		geo_camera = _find_type(get_tree().root, "GeoCamera") as Camera3D
	if atmosphere == null:
		atmosphere = _find_type(get_tree().root, "Atmosphere")
	if sun_light == null and atmosphere != null:
		var lights = atmosphere.get(&"celestial_lights")
		if lights is Node and lights.get(&"sun_light") is DirectionalLight3D:
			sun_light = lights.sun_light
	var sen := get_node_or_null(^"/root/Sen")
	if sen != null and sen.has_method(&"is_running") and sen.is_running():
		if geo_camera != null:
			sensor_for(geo_camera) # off; its values for "eo_free"
		_sen = IrisEoSen.new(self)


## The EO camera driving `camera` (made, off, when `create`), or null (or without the module).
func sensor_for(camera: Camera3D, create := true, sensor_name := "") -> Node:
	if camera == null:
		return null
	var s: Node = _sensors.get(camera)
	if s != null and is_instance_valid(s):
		return s
	if not create or not available():
		return null
	s = (load(MODULE) as GDScript).new()
	sensor_name = sensor_name if not sensor_name.is_empty() else (FREE_CAMERA if camera == geo_camera else str(camera.name))
	s.name = ("EO_" + sensor_name).validate_node_name()
	s.set(&"camera", camera)
	s.set(&"sun_light", sun_light)
	s.set(&"visibility_km", default_visibility_km) # kept by the profiles (the host's scene, not the camera)
	var config := get_node_or_null(^"/root/IrisConfig")
	if config != null and not str(config.get(&"config_dir")).is_empty():
		# Iris' own profiles: <configuration folder>/eo_profiles/*.json, next to the module's
		var dir := str(config.get(&"config_dir")).path_join("eo_profiles")
		if DirAccess.dir_exists_absolute(dir):
			s.set(&"profile_dirs", PackedStringArray([dir]))
	add_child(s)
	if not default_profile.is_empty():
		s.call(&"load_profile", default_profile)
	if camera != geo_camera:
		# A host view: the host sets the field of view (the focal length follows it)
		s.set(&"stage_geometry", false)
		s.set(&"stage_symbology", symbology_on_views)
	else:
		s.set(&"stage_symbology", symbology)
	_sensors[camera] = s
	_names[camera] = sensor_name
	_update_inputs(camera, s)
	if not camera.tree_exiting.is_connected(remove_sensor):
		camera.tree_exiting.connect(remove_sensor.bind(camera), CONNECT_ONE_SHOT)
	if camera == geo_camera:
		s.connect(&"profile_changed", func(_p): _geo_zoom_range(s, true))
	sensors_changed.emit()
	return s


## Switches the EO camera of `camera` off and frees it.
func remove_sensor(camera: Camera3D) -> void:
	var s: Node = _sensors.get(camera)
	_sensors.erase(camera)
	_names.erase(camera)
	if s != null and is_instance_valid(s):
		if camera == geo_camera:
			_geo_zoom_end(s)
		s.call(&"disable")
		s.queue_free()
	sensors_changed.emit()


## Cameras with an EO camera, and their names: [[camera, name, sensor], ...].
func get_sensors() -> Array:
	var list := []
	for camera in _sensors:
		if is_instance_valid(camera) and is_instance_valid(_sensors[camera]):
			list.append([camera, _names[camera], _sensors[camera]])
	return list


func is_eo(camera: Camera3D) -> bool:
	var s := sensor_for(camera, false)
	return s != null and s.call(&"is_enabled")


## Switches the EO camera of `camera` on or off. Returns its sensor (null without the module).
func set_eo(camera: Camera3D, on: bool) -> Node:
	if camera == null:
		return null
	var s := sensor_for(camera, on)
	if s == null:
		return null
	if on == bool(s.call(&"is_enabled")):
		return s
	if on:
		var infrared := Infrared.find(get_tree())
		if infrared != null and infrared.is_thermal(camera):
			infrared.restore(camera)
		var ir := IrisIr.find(get_tree())
		if ir != null:
			ir.set_ir(camera, false)
		_update_inputs(camera, s)
		s.call(&"enable")
		if camera == geo_camera:
			_geo_zoom_begin(s)
	else:
		if camera == geo_camera:
			_geo_zoom_end(s)
		s.call(&"disable")
	if verbose:
		print("[IrisEo] %s: EO %s" % [_names.get(camera, camera.name), "on" if on else "off"])
	return s


## An IgView's SensorView asks for an EO image (sensorType eo): gain multiplies the exposure (1 = the automatic
## one), bright adds up to +-2 EV.
func attach_view(camera: Camera3D, view_name: String, gain: float, bright: float) -> Node:
	var s := sensor_for(camera, true, view_name)
	if s == null:
		return null
	var ev := (log(gain) / log(2.0) if gain > 0.0 else 0.0) + 2.0 * clampf(bright, -1.0, 1.0)
	s.set(&"exposure_compensation_ev", clampf(ev, -6.0, 6.0))
	set_eo(camera, true)
	return s


func detach_view(camera: Camera3D) -> void:
	if _sensors.has(camera):
		set_eo(camera, false)


func _process(delta: float) -> void:
	if _sen != null:
		_sen.call(&"update", delta)
	for camera in _sensors.keys():
		var s: Node = _sensors[camera]
		if not is_instance_valid(camera) or not is_instance_valid(s):
			_sensors.erase(camera)
			_names.erase(camera)
			continue
		if not s.call(&"is_enabled"):
			continue
		_update_inputs(camera, s)
		if camera == geo_camera and not _geo_saved.is_empty():
			_geo_zoom_follow(s)


## Iris' scene: pre-exposed units (buffer = luminance x pi x exposure), the sun light, the camera's height.
func _update_inputs(camera: Camera3D, s: Node) -> void:
	if atmosphere != null and is_instance_valid(atmosphere):
		var exposure := float(atmosphere.get(&"exposure"))
		if exposure > 0.0:
			s.set(&"scene_luminance_scale", 1.0 / (PI * exposure))
	if sun_light != null and s.get(&"sun_light") != sun_light:
		s.set(&"sun_light", sun_light)
	var h := NAN
	if camera.has_method(&"get_lla"):
		var lla: PackedFloat64Array = camera.call(&"get_lla")
		h = lla[2] if lla.size() > 2 else NAN
	elif &"height" in camera:
		h = float(camera.get(&"height"))
	if not is_nan(h):
		s.set(&"camera_height_m", maxf(h, 0.0))


# --- Free-fly camera: wheel zoom = focal length -------------------------------------------------------------

func _geo_zoom_begin(s: Node) -> void:
	if not &"max_zoom" in geo_camera:
		return
	_geo_saved = {"max_zoom": geo_camera.get(&"max_zoom"), "zoom": geo_camera.get(&"zoom")}
	_geo_zoom_range(s, false)


## The GeoCamera's zoom range becomes the lens' (zoom 1 = shortest focal length).
func _geo_zoom_range(s: Node, reset: bool) -> void:
	if _geo_saved.is_empty() or not s.call(&"is_enabled"):
		return
	var r: Vector2 = s.call(&"focal_length_range")
	geo_camera.set(&"max_zoom", maxf(r.y / maxf(r.x, 1e-3), 1.0))
	var f: float = r.x if reset else float(s.get(&"focal_length_mm"))
	geo_camera.call(&"set_zoom", f / r.x, true)
	_geo_saved["last_zoom"] = float(geo_camera.get(&"zoom")) # not a wheel move: the focal length set next stays


func _geo_zoom_follow(s: Node) -> void:
	var r: Vector2 = s.call(&"focal_length_range")
	var zoom := float(geo_camera.get(&"zoom"))
	var f := float(s.get(&"focal_length_mm"))
	var wanted := clampf(r.x * zoom, r.x, r.y)
	if not _geo_saved.has("last_zoom") or absf(zoom - float(_geo_saved.last_zoom)) > 1e-6:
		# The wheel moved the zoom: the lens follows
		s.set(&"focal_length_mm", wanted)
	elif absf(f - wanted) > f * 1e-4:
		# Someone else (Sen, the debug panel) set the focal length: the zoom follows
		geo_camera.call(&"set_zoom", f / r.x, true)
		zoom = float(geo_camera.get(&"zoom"))
	_geo_saved["last_zoom"] = zoom


func _geo_zoom_end(_s: Node) -> void:
	if _geo_saved.is_empty() or not is_instance_valid(geo_camera):
		_geo_saved = {}
		return
	var saved := _geo_saved
	_geo_saved = {}
	geo_camera.set(&"max_zoom", saved.max_zoom)
	# After the sensor has restored the field of view: the GeoCamera applies its own zoom again
	(func() -> void:
		if is_instance_valid(geo_camera):
			geo_camera.call(&"set_zoom", saved.zoom, true)).call_deferred()


func _unhandled_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo or event.keycode != toggle_key:
		return
	if geo_camera == null:
		return
	if not available():
		push_warning("IrisEo: the EO module is not installed (addons/iris_eo)")
		return
	set_eo(geo_camera, not is_eo(geo_camera))
	get_viewport().set_input_as_handled()


func _exit_tree() -> void:
	if _sen != null:
		_sen.call(&"close")
		_sen = null


static func _find_type(node: Node, type_name: String) -> Node:
	for child in node.find_children("*", "", true, false):
		var script := child.get_script() as Script
		if script != null and script.get_global_name() == type_name:
			return child
	return null
