class_name IrisEo
extends IrisSensorHost
## EO (electro-optical) cameras on Iris' cameras: the glue to the iris_eo module (res://addons/iris_eo, EOSensor; see its
## README). F7 switches the free-fly GeoCamera; the wheel then drives the focal length (wide end at zoom 1, long end at
## the camera's largest zoom).
##
## - Host views whose sensorObject is an iris.ElectroOpticSensor get an EO camera; IrisEoSen gives it the sensor object's
##   settings, and what the camera does goes back in iris.ViewFeedback (IrisViewFeedback). The view's fov, when set,
##   stays the host's.
## - Every EO camera gets Iris' scene inputs each frame: the Sun light (its colour and energy are in Iris'
##   pre-exposed units), the scene luminance scale from Atmosphere.exposure, the camera's height.

@export var sun_light: DirectionalLight3D
## For the pre-exposure (optional: found in the tree).
@export var atmosphere: Atmosphere
## Haze visibility of new EO cameras (km). 0 = no EO haze: Iris' own atmosphere (aerial perspective) already
## draws the air, and the EO haze on top of it would count it twice. The host adds haze with
## iris.ElectroOpticSensor visibilityKm (a hazy day: 5-20 km).
@export var default_visibility_km := 0.0
## Show the sensor's symbology (settings readout) on the free-fly camera: off, a clean drone-camera image.
@export var symbology := false
## Show it on host views too.
@export var symbology_on_views := false

## The GeoCamera's own zoom range and zoom while the lens has them: {max_zoom, zoom, last_zoom}.
var _geo_saved := {}


func _init() -> void:
	toggle_key = KEY_F7
	default_profile = "Drone gimbal camera (colour)"


static func find(tree: SceneTree) -> IrisEo:
	return tree.get_first_node_in_group(&"iris_eo") as IrisEo if tree != null else null


func _ready() -> void:
	super()
	add_to_group(&"iris_eo")
	if atmosphere == null:
		atmosphere = IrisNodes.atmosphere(get_tree())
	if sun_light == null and atmosphere != null and atmosphere.celestial_lights != null:
		sun_light = atmosphere.celestial_lights.sun_light


func _kind() -> String:
	return "EO"


func _make() -> SensorCamera:
	var s := EOSensor.new()
	s.sun_light = sun_light
	s.visibility_km = default_visibility_km # kept by the profiles (the host's scene, not the camera)
	return s


func _set_up(camera: Camera3D, sensor: SensorCamera) -> void:
	var s := sensor as EOSensor
	if camera == geo_camera:
		s.stage_symbology = symbology
		s.profile_changed.connect(func(_p: RefCounted) -> void: _geo_zoom_range(s, true))
	else:
		# A host view: the host sets the field of view (the focal length follows it)
		s.stage_geometry = false
		s.stage_symbology = symbology_on_views
	_update_inputs(camera, s)


func _before_on(camera: Camera3D, sensor: SensorCamera) -> void:
	_update_inputs(camera, sensor as EOSensor)


func _process(_delta: float) -> void:
	var sensors := _living()
	for camera in sensors:
		var s := sensors[camera] as EOSensor
		if not s.is_enabled():
			continue
		_update_inputs(camera, s)
		_follow(camera, s)
		if camera == geo_camera and not _geo_saved.is_empty():
			_geo_zoom_follow(s)


## Iris' scene: pre-exposed units (buffer = luminance x pi x exposure), the sun light, the camera's height.
func _update_inputs(camera: Camera3D, s: EOSensor) -> void:
	if is_instance_valid(atmosphere) and atmosphere.exposure > 0.0:
		s.scene_luminance_scale = 1.0 / (PI * atmosphere.exposure)
	if sun_light != null and s.sun_light != sun_light:
		s.sun_light = sun_light
	if camera is GeoViewCamera:
		var lla := (camera as GeoViewCamera).get_lla()
		if lla.size() > 2 and not is_nan(lla[2]):
			s.camera_height_m = maxf(lla[2], 0.0)
	elif camera is GeoCamera:
		s.camera_height_m = maxf((camera as GeoCamera).height, 0.0)


# --- Free-fly camera: wheel zoom = focal length -------------------------------------------------------------

func _free_camera_on(sensor: SensorCamera) -> void:
	var camera := geo_camera as GeoCamera
	if camera == null:
		return
	_geo_saved = {"max_zoom": camera.max_zoom, "zoom": camera.zoom}
	_geo_zoom_range(sensor as EOSensor, false)


## The GeoCamera's zoom range becomes the lens' (zoom 1 = shortest focal length).
func _geo_zoom_range(s: EOSensor, reset: bool) -> void:
	if _geo_saved.is_empty() or not s.is_enabled():
		return
	var camera := geo_camera as GeoCamera
	var r := s.focal_length_range()
	camera.max_zoom = maxf(r.y / maxf(r.x, 1e-3), 1.0)
	camera.set_zoom((r.x if reset else s.focal_length_mm) / r.x, true)
	_geo_saved.last_zoom = camera.zoom # not a wheel move: the focal length set next stays


func _geo_zoom_follow(s: EOSensor) -> void:
	var camera := geo_camera as GeoCamera
	var r := s.focal_length_range()
	var wanted := clampf(r.x * camera.zoom, r.x, r.y)
	if absf(camera.zoom - float(_geo_saved.get("last_zoom", INF))) > 1e-6:
		# The wheel moved the zoom: the lens follows
		s.focal_length_mm = wanted
	elif absf(s.focal_length_mm - wanted) > s.focal_length_mm * 1e-4:
		# Someone else (Sen, the debug panel) set the focal length: the zoom follows
		camera.set_zoom(s.focal_length_mm / r.x, true)
	_geo_saved.last_zoom = camera.zoom


func _free_camera_off(_sensor: SensorCamera) -> void:
	var saved := _geo_saved
	_geo_saved = {}
	if not saved.is_empty() and is_instance_valid(geo_camera):
		(geo_camera as GeoCamera).max_zoom = saved.max_zoom
		_restore_zoom.call_deferred(saved.zoom)


## After the sensor has restored the field of view: the GeoCamera applies its own zoom again.
func _restore_zoom(zoom: float) -> void:
	if is_instance_valid(geo_camera):
		(geo_camera as GeoCamera).set_zoom(zoom, true)
