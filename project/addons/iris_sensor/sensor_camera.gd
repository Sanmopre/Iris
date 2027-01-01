class_name SensorCamera
extends Node
## A Camera3D made to show what a real sensor would: what the EO and the infrared camera (EOSensor, IRSensor) have in common.
##
## - Enabling saves the camera's state (cull mask, projection, environment, attributes, compositor, the viewport's 3D
##   scaling) and applies the sensor's; disabling puts it back exactly. The effect does no work while disabled.
## - Every stage of the image chain has its own switch: a property `stage_<name>` for each of get_stage_names().
## - Profiles are files in the module's `profiles` folder and in `profile_dirs`.
## Two sensors must not be enabled on one camera at a time (in Iris, IrisSensorHost sees to it).

signal enabled_changed(enabled: bool)
## The new profile: an EOProfile or an IRProfile.
signal profile_changed(profile: RefCounted)

@export_group("Sensor")
## The camera this sensor drives (default: the parent, if it is a Camera3D).
@export var camera: Camera3D:
	set(value):
		if value == camera:
			return
		var was := enabled
		if was:
			disable()
		camera = value
		if was and camera != null:
			enable()
@export var enabled := false:
	get:
		return is_enabled() or _pending_enable
	set(value):
		if value:
			enable()
		else:
			disable()
## More folders of profiles, besides the module's own `profiles`.
@export var profile_dirs := PackedStringArray()
## Optional key that toggles this sensor (KEY_NONE: none).
@export var toggle_key := KEY_NONE

var _saved := {} # the camera's state; empty while disabled
var _pending_enable := false
var _missing_camera_warned := false
## Where the camera was a frame before, in the coordinates of now (a host whose origin moves along gives it every frame); null: what its
## transform was.
var previous_pose: Variant = null
var _pose: Variant = null
## Where the camera is and what it looks at, for the turret's symbols (a host gives it): time (unix, UTC), latitude, longitude, height (m),
## heading, azimuth, relative_azimuth, depression (degrees), range (m), target_latitude, target_longitude, target_height.
var place := {}
var _symbols_layer: CanvasLayer
var _symbols: Control
var _framed := false # the camera's projection is this sensor's (_set_field_of_view)
var _attributes := CameraAttributesPractical.new()
var _compositor := Compositor.new()


func _init() -> void:
	process_priority = 1000 # after whoever drives the camera this frame
	_attributes.auto_exposure_enabled = false
	_attributes.exposure_multiplier = 1.0


func _ready() -> void:
	if camera == null:
		camera = _find_camera()
	_ensure_profile()
	if _pending_enable and not is_enabled():
		enable()


func _exit_tree() -> void:
	disable()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and is_enabled():
		_restore()


func _unhandled_key_input(event: InputEvent) -> void:
	if toggle_key != KEY_NONE and event is InputEventKey and event.pressed and not event.echo \
			and event.keycode == toggle_key:
		toggle()
		get_viewport().set_input_as_handled()


# --- What each sensor does its own way ----------------------------------------------------------------------

## The image chain.
func get_effect() -> SensorEffect:
	return null


func get_stage_names() -> PackedStringArray:
	return PackedStringArray()


## Names load_profile() takes.
func available_profiles() -> PackedStringArray:
	return PackedStringArray()


## By name or path; false if there is none.
func load_profile(_name_or_path: String) -> bool:
	return false


## What the turret's symbols say about the camera itself: channel, focal_mm, auto, polarity.
func get_symbol_data() -> Dictionary:
	return {}


## Distance (m) to what is in the middle of the picture, 0 while unknown.
func range_m() -> float:
	return float(get_effect().get_status().get("range", 0.0))


## A drawing over the image for as long as `shown`: `make` returns the Control when it is first needed.
func _show_symbols(shown: bool, make: Callable) -> void:
	if shown and _symbols == null and is_inside_tree():
		_symbols_layer = CanvasLayer.new()
		_symbols_layer.name = "Symbols"
		_symbols_layer.layer = 10
		_symbols = make.call()
		_symbols.sensor = self
		_symbols_layer.add_child(_symbols)
		add_child(_symbols_layer, false, Node.INTERNAL_MODE_BACK)
	if _symbols_layer != null:
		if shown and camera != null and camera.get_viewport() != get_viewport():
			_symbols_layer.custom_viewport = camera.get_viewport()
		_symbols_layer.visible = shown


## Another kind of symbols with the next profile.
func _forget_symbols() -> void:
	if _symbols_layer != null:
		_symbols_layer.queue_free()
	_symbols_layer = null
	_symbols = null


## What the camera is doing.
func get_status() -> Dictionary:
	return {}


## Loads a profile if there is none yet.
func _ensure_profile() -> void:
	pass


## The camera's state is saved: apply the sensor's.
func _switch_on() -> void:
	pass


## Puts back what the sensor changed besides the state that is always saved. `cam` is null if it is gone.
func _switch_off(_cam: Camera3D) -> void:
	pass


func _find_camera() -> Camera3D:
	return get_parent() as Camera3D


# --- Enable / disable ---------------------------------------------------------------------------------------

func is_enabled() -> bool:
	return not _saved.is_empty()


func toggle() -> void:
	enabled = not is_enabled()


## Saves the camera's state and applies the sensor's. Safe to call when already enabled; before the sensor is in the tree
## it is done once it is.
func enable() -> void:
	if is_enabled():
		return
	if not is_inside_tree():
		_pending_enable = true
		return
	_pending_enable = false
	if not is_instance_valid(camera):
		camera = _find_camera()
	if camera == null:
		if not _missing_camera_warned:
			push_warning("%s: no camera to drive" % name)
			_missing_camera_warned = true
		return
	_ensure_profile()
	var vp := camera.get_viewport()
	_saved = {
		"camera": camera, "cull_mask": camera.cull_mask, "environment": camera.environment,
		"attributes": camera.attributes, "compositor": camera.compositor, "projection": camera.projection,
		"fov": camera.fov, "size": camera.size, "frustum_offset": camera.frustum_offset, "keep_aspect": camera.keep_aspect,
	}
	if vp != null:
		_saved.viewport = vp
		_saved.scaling_3d_mode = vp.scaling_3d_mode
		_saved.scaling_3d_scale = vp.scaling_3d_scale
		_saved.use_taa = vp.use_taa
	get_effect().reset_state()
	get_effect().enabled = true
	_switch_on()
	enabled_changed.emit(true)


## Turns the effect off and puts back everything enable() changed.
func disable() -> void:
	_pending_enable = false
	if not is_enabled():
		return
	_restore()
	enabled_changed.emit(false)


func _restore() -> void:
	get_effect().enabled = false
	var cam_ref: Variant = _saved.camera # may be freed: not read into a typed variable before the check
	var cam: Camera3D = cam_ref if is_instance_valid(cam_ref) else null
	if cam != null:
		cam.cull_mask = _saved.cull_mask
		cam.environment = _saved.environment
		cam.attributes = _saved.attributes
		cam.compositor = _saved.compositor
		_restore_projection(cam)
	_framed = false
	_switch_off(cam)
	_pose = null
	var vp := _viewport()
	if vp != null:
		vp.scaling_3d_mode = _saved.scaling_3d_mode
		vp.scaling_3d_scale = _saved.scaling_3d_scale
		vp.use_taa = _saved.use_taa
	_saved = {}


## The viewport whose scaling was saved, if it is still there.
func _viewport() -> Viewport:
	var vp_ref: Variant = _saved.get("viewport")
	return vp_ref if is_instance_valid(vp_ref) else null


## The viewport renders at this scale, without temporal antialiasing: it would average the noise away.
func _set_render_scale(mode: Viewport.Scaling3DMode, scale: float) -> void:
	var vp := _viewport()
	if vp == null:
		return
	if vp.scaling_3d_mode != mode:
		vp.scaling_3d_mode = mode
	if absf(vp.scaling_3d_scale - scale) > 1e-4:
		vp.scaling_3d_scale = scale
	if vp.use_taa:
		vp.use_taa = false


# --- Field of view and movement ------------------------------------------------------------------------------

## The camera's vertical field of view (degrees), as a frustum: Camera3D.fov stops at 1 degree, and turrets look through a third of one.
func _set_field_of_view(vertical: float) -> void:
	var h := 2.0 * camera.near * tan(deg_to_rad(vertical) * 0.5)
	if camera.projection != Camera3D.PROJECTION_FRUSTUM or absf(camera.size - h) > h * 1e-6 \
			or camera.keep_aspect != Camera3D.KEEP_HEIGHT or camera.frustum_offset != Vector2.ZERO:
		camera.keep_aspect = Camera3D.KEEP_HEIGHT
		camera.set_frustum(h, Vector2.ZERO, camera.near, camera.far)
	_framed = true


## Gives back the projection that the camera had, if the sensor has set its own.
func _restore_projection(cam: Camera3D = camera) -> void:
	if not _framed:
		return # (its owner kept setting it: left as it is now)
	_framed = false
	cam.projection = _saved.projection
	cam.fov = _saved.fov
	cam.size = _saved.size
	cam.frustum_offset = _saved.frustum_offset
	cam.keep_aspect = _saved.keep_aspect


## Degrees across and down, whatever projection the camera has.
func field_of_view() -> Vector2:
	if not is_instance_valid(camera) or not camera.is_inside_tree():
		return Vector2.ZERO
	var p := camera.get_camera_projection()
	return Vector2(rad_to_deg(2.0 * atan(1.0 / maxf(p.x.x, 1e-9))), rad_to_deg(2.0 * atan(1.0 / maxf(p.y.y, 1e-9))))


## From the camera's view space now to its view space a frame (of the sensor) before.
func _movement() -> Transform3D:
	var now := camera.get_camera_transform()
	var before: Transform3D = previous_pose if previous_pose is Transform3D else (_pose if _pose is Transform3D else now)
	_pose = now
	return before.affine_inverse() * now


# --- Profiles -----------------------------------------------------------------------------------------------

## Folders searched for profiles.
func profile_folders() -> PackedStringArray:
	var dirs := PackedStringArray([(get_script() as Script).resource_path.get_base_dir().path_join("profiles")])
	dirs.append_array(profile_dirs)
	return dirs


# --- Stages -------------------------------------------------------------------------------------------------

func set_stage(stage: String, on: bool) -> bool:
	if not stage in get_stage_names():
		push_warning("%s: unknown stage '%s'" % [name, stage])
		return false
	set("stage_" + stage, on)
	return true


func get_stage(stage: String) -> bool:
	return bool(get("stage_" + stage)) if stage in get_stage_names() else false


## {stage name: on}
func get_stages() -> Dictionary:
	var out := {}
	for s in get_stage_names():
		out[s] = get_stage(s)
	return out


func set_stages(stages: Dictionary) -> void:
	for s in stages:
		set_stage(str(s), bool(stages[s]))


func set_all_stages(on: bool) -> void:
	for s in get_stage_names():
		set("stage_" + s, on)
