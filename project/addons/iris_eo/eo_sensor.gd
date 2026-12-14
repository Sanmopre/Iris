class_name EOSensor
extends Node
## An EO (electro-optical) camera simulation on any Camera3D: the rendered image made to look and behave like a
## real EO turret / gimbal camera (sensor, lens, glare, electronics and video), in one CompositorEffect working on
## the camera's linear HDR colour and depth. See README.md in this folder.
##
## - Point `camera` at a Camera3D (or make the sensor its child), choose a profile, set `enabled`.
## - Enabling saves the camera's state (fov, keep_aspect, environment, attributes, compositor, the viewport's 3D
##   scaling) and applies the EO one; disabling restores it exactly. Resources are made once and reused, so it is
##   safe to toggle every frame; while disabled the effect does no work.
## - Every pipeline stage has its own switch (`stage_*`, set_stage()).
## - Needs only generic inputs: the colour and depth buffers, the camera, and the sun (a DirectionalLight3D, found
##   in the scene if not given, or pushed in with `sun_override`). Nothing of the scene's models or materials.
##
## Several cameras can each have their own EOSensor.

signal enabled_changed(enabled: bool)
signal profile_changed(profile: EOProfile)

## Stage names, in the order of the effect's stage bits; `symbology` is the overlay (not a GPU stage).
const STAGES: PackedStringArray = ["geometry", "exposure", "haze", "turbulence", "blur", "depth_of_field",
	"distortion", "vignetting", "chromatic_aberration", "veiling_glare", "bloom", "starburst", "ghosts",
	"blooming", "smear", "spectral", "bayer", "noise", "fixed_pattern", "defects", "agc", "response",
	"quantization", "sharpening", "compression", "interlacing", "symbology"]
const SUN_ANGULAR_RADIUS := 0.004654 # rad
## Photons per lumen-second at 555 nm.
const PHOTONS_PER_LM_S := 4.09e15
const MAX_GHOSTS := 8

enum GainMode { AUTO, MANUAL }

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
## Name of a profile from available_profiles() (see `profile_dirs`).
@export var profile_name := "":
	get:
		return _profile_name
	set(value):
		if value == _profile_name and _profile != null:
			return
		load_profile(value)
## Extra folders with profiles (.json, .tres), besides the module's own `profiles`.
@export var profile_dirs := PackedStringArray()

@export_group("Optics")
## Focal length (mm), clamped to the profile's zoom range. The field of view follows from the sensor size.
@export var focal_length_mm := 50.0:
	set(value):
		focal_length_mm = clampf(value, profile.focal_length_min_mm, profile.focal_length_max_mm) if profile != null else maxf(value, 0.1)
## Focus distance (m); 0 = autofocus on the centre of the image.
@export var focus_distance_m := 0.0

@export_group("Exposure")
@export var gain_mode := GainMode.AUTO
## Manual mode: gain (dB) and exposure time (s).
@export_range(0.0, 48.0) var manual_gain_db := 0.0
@export var exposure_time_s := 0.002
## Auto mode: brighter (+) or darker (-) than the profile's AGC target, in stops.
@export_range(-3.0, 3.0) var exposure_compensation_ev := 0.0

@export_group("Atmosphere")
## Meteorological visibility (km); extinction = 3.912 / visibility.
@export var visibility_km := 30.0:
	set(value):
		visibility_km = value
		_atmosphere_set = _atmosphere_set or not _applying_profile
## Heat shimmer: 0 none, 1 a hot day over land, more for heavy shimmer.
@export_range(0.0, 3.0) var turbulence := 0.3:
	set(value):
		turbulence = value
		_atmosphere_set = _atmosphere_set or not _applying_profile

@export_group("Stages")
@export var stage_geometry := true
@export var stage_exposure := true
@export var stage_haze := true
@export var stage_turbulence := true
@export var stage_blur := true
@export var stage_depth_of_field := true
@export var stage_distortion := true
@export var stage_vignetting := true
@export var stage_chromatic_aberration := true
@export var stage_veiling_glare := true
@export var stage_bloom := true
@export var stage_starburst := true
@export var stage_ghosts := true
@export var stage_blooming := true
@export var stage_smear := true
@export var stage_spectral := true
@export var stage_bayer := true
@export var stage_noise := true
@export var stage_fixed_pattern := true
@export var stage_defects := true
@export var stage_agc := true
@export var stage_response := true
@export var stage_quantization := true
@export var stage_sharpening := true
@export var stage_compression := true
@export var stage_interlacing := true
@export var stage_symbology := true:
	set(value):
		stage_symbology = value
		_update_symbology()

@export_group("Scene inputs")
## The sun. Null: the first DirectionalLight3D of the scene (`find_sun`).
@export var sun_light: DirectionalLight3D
@export var find_sun := true
## Use sun_direction / sun_irradiance instead of a light (a host pushing its own sun).
@export var sun_override := false
## Direction to the sun (world space).
@export var sun_direction := Vector3(0, 1, 0)
## Sun irradiance in the colour buffer's units: the value of a white surface facing the sun.
@export var sun_irradiance := Color(1, 1, 1)
## Luminance (cd/m2) of 1.0 in the colour buffer: ties the scene to the sensor's electrons. The host sets it when
## its scene is exposed (Iris: from the atmosphere's exposure); 30000 is a white surface in sunlight = 1.0.
@export var scene_luminance_scale := 30000.0
## The local vertical (world space), for the haze's height.
@export var up_vector := Vector3.UP
## Camera height above the ground (m), for the haze's density.
@export var camera_height_m := 0.0

@export_group("Rendering")
## Render the 3D at the sensor's resolution (the viewport's 3D scale), the image enlarged to the screen as it is.
## Temporal upscalers and TAA are switched to bilinear while EO is on anyway: they would average the noise away.
@export var render_at_sensor_resolution := true
## Largest 3D scale (above 1: rendered above the screen's resolution and downsampled).
@export_range(0.25, 2.0) var max_render_scale := 1.0
## Godot's fog off while the haze stage is on (the EO haze replaces it).
@export var replace_scene_fog := true
## Optional key that toggles this sensor (KEY_NONE: none).
@export var toggle_key := KEY_NONE

## The pipeline (created once, kept).
var effect: EOCompositorEffect

var _profiles := {} # name -> path
var _profiles_scanned := false
var _saved := {}
var _eo_environment: Environment
var _env_source: Environment
var _env_sync_wait := 0.0
var _compositor: Compositor
var _chain_base: Array = []
var _world_compositor: Compositor
var _attributes: CameraAttributesPractical
var _symbology_layer: CanvasLayer
var _symbology: Control
var _first_profile := true
var _pending_enable := false
var _profile: EOProfile
var _profile_name := ""
var _missing_camera_warned := false
var _projection_set := false # the camera's projection is the EO one (to restore)
var _atmosphere_set := false # visibility or turbulence set by the user: profiles do not change them
var _applying_profile := false


func _init() -> void:
	process_priority = 1000 # after the camera controllers: the EO field of view wins
	effect = EOCompositorEffect.new()
	_compositor = Compositor.new()
	_attributes = CameraAttributesPractical.new()
	_attributes.auto_exposure_enabled = false
	_attributes.dof_blur_far_enabled = false
	_attributes.dof_blur_near_enabled = false
	_attributes.exposure_multiplier = 1.0


func _ready() -> void:
	if camera == null and get_parent() is Camera3D:
		camera = get_parent()
	_ensure_profile()
	if _pending_enable and not is_enabled():
		enable()


func _ensure_profile() -> void:
	if profile == null:
		var names := available_profiles()
		if profile_name != "" and names.has(profile_name):
			load_profile(profile_name)
		elif not names.is_empty():
			load_profile(names[0])
		else:
			set_profile(EOProfile.new())


func _exit_tree() -> void:
	disable()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and is_enabled():
		_restore()


# --- Profiles -------------------------------------------------------------------------------------------

## The sensor's current profile (set_profile / load_profile).
var profile: EOProfile:
	get:
		return _profile
	set(value):
		set_profile(value)


## Folders searched for profiles.
func profile_folders() -> PackedStringArray:
	var dirs := PackedStringArray([(get_script() as Script).resource_path.get_base_dir().path_join("profiles")])
	dirs.append_array(profile_dirs)
	return dirs


## Names of the profiles found in profile_folders().
func available_profiles() -> PackedStringArray:
	if not _profiles_scanned:
		refresh_profiles()
	return PackedStringArray(_profiles.keys())


func refresh_profiles() -> void:
	_profiles = EOProfile.scan(profile_folders())
	_profiles_scanned = true
	notify_property_list_changed()


## Loads a profile by name (available_profiles()) or path (.json / .tres). Returns false if not found.
func load_profile(name_or_path: String) -> bool:
	if name_or_path.is_empty():
		return false
	var path := name_or_path
	if not (path.begins_with("res://") or path.begins_with("user://") or path.is_absolute_path()):
		if not _profiles_scanned:
			refresh_profiles()
		if not _profiles.has(name_or_path):
			push_warning("EOSensor: no profile named '%s' (have: %s)" % [name_or_path, ", ".join(_profiles.keys())])
			return false
		path = _profiles[name_or_path]
	var p := EOProfile.load_file(path)
	if p == null:
		return false
	set_profile(p)
	return true


## Uses a profile: sensor, lens and electronics; the zoom goes to the wide end and focus to auto. The first
## profile also gives the atmosphere (visibility, turbulence), unless they were set before; later ones keep the
## scene's.
func set_profile(p: EOProfile) -> void:
	if p == null:
		return
	_profile = p
	_profile_name = p.profile_name
	focal_length_mm = p.focal_length_min_mm
	focus_distance_m = 0.0
	gain_mode = GainMode.MANUAL if p.gain_mode == 1 else GainMode.AUTO
	manual_gain_db = p.manual_gain_db
	exposure_time_s = p.manual_shutter_s
	if _first_profile and not _atmosphere_set:
		_applying_profile = true
		visibility_km = p.visibility_km
		turbulence = p.turbulence
		_applying_profile = false
	_first_profile = false
	if effect != null:
		effect.reset_state()
	profile_changed.emit(p)


func _validate_property(property: Dictionary) -> void:
	if property.name == "profile_name" and _profiles_scanned and not _profiles.is_empty():
		property.hint = PROPERTY_HINT_ENUM
		property.hint_string = ",".join(_profiles.keys())


# --- Enable / disable ------------------------------------------------------------------------------------

func is_enabled() -> bool:
	return not _saved.is_empty()


func toggle() -> void:
	enabled = not is_enabled()


## Saves the camera's state and applies the EO one. Safe to call when already enabled.
func enable() -> void:
	if is_enabled():
		return
	if not is_inside_tree():
		_pending_enable = true # applied on _ready
		return
	_pending_enable = false
	if camera == null and get_parent() is Camera3D:
		camera = get_parent()
	if camera == null or not is_instance_valid(camera):
		if not _missing_camera_warned:
			push_warning("EOSensor: no camera to drive")
			_missing_camera_warned = true
		return
	_ensure_profile()
	var vp := camera.get_viewport()
	_saved = {
		"camera": camera,
		"fov": camera.fov,
		"keep_aspect": camera.keep_aspect,
		"projection": camera.projection,
		"size": camera.size,
		"frustum_offset": camera.frustum_offset,
		"environment": camera.environment,
		"attributes": camera.attributes,
		"compositor": camera.compositor,
		"viewport": vp,
	}
	if vp != null:
		_saved["scaling_3d_mode"] = vp.scaling_3d_mode
		_saved["scaling_3d_scale"] = vp.scaling_3d_scale
		_saved["use_taa"] = vp.use_taa
	_chain_base = []
	_env_sync_wait = 0.0
	effect.reset_state()
	_apply_camera_state(true)
	effect.enabled = true
	_update_symbology()
	enabled_changed.emit(true)


## Turns the effect off and restores everything enable() changed.
func disable() -> void:
	_pending_enable = false
	if not is_enabled():
		return
	_restore()
	_update_symbology()
	enabled_changed.emit(false)


func _restore() -> void:
	effect.enabled = false
	var cam: Camera3D = _saved.get("camera")
	if cam != null and is_instance_valid(cam):
		if _projection_set: # else the camera's owner kept setting its projection: left as it is now
			cam.projection = _saved.projection
			cam.fov = _saved.fov
			cam.size = _saved.size
			cam.frustum_offset = _saved.frustum_offset
			cam.keep_aspect = _saved.keep_aspect
		_projection_set = false
		cam.environment = _saved.environment
		cam.attributes = _saved.attributes
		cam.compositor = _saved.compositor
	var vp: Viewport = _saved.get("viewport")
	if vp != null and is_instance_valid(vp) and _saved.has("scaling_3d_mode"):
		vp.scaling_3d_mode = _saved.scaling_3d_mode
		vp.scaling_3d_scale = _saved.scaling_3d_scale
		vp.use_taa = _saved.use_taa
	_saved = {}


# --- Stages ---------------------------------------------------------------------------------------------

func set_stage(stage: String, on: bool) -> bool:
	if not stage in STAGES:
		push_warning("EOSensor: unknown stage '%s'" % stage)
		return false
	set("stage_" + stage, on)
	return true


func get_stage(stage: String) -> bool:
	return bool(get("stage_" + stage)) if stage in STAGES else false


## {stage name: on}
func get_stages() -> Dictionary:
	var out := {}
	for s in STAGES:
		out[s] = get_stage(s)
	return out


func set_stages(stages: Dictionary) -> void:
	for s in stages:
		set_stage(str(s), bool(stages[s]))


func set_all_stages(on: bool) -> void:
	for s in STAGES:
		set("stage_" + s, on)


## The stage bits the GPU runs: the switches, less what the profile does not have.
func stage_bits() -> int:
	var bits := 0
	for i in STAGES.size() - 1:
		if get("stage_" + STAGES[i]):
			bits |= 1 << i
	if profile != null:
		var mono := profile.mono
		if mono or not profile.bayer:
			bits &= ~(1 << STAGES.find("bayer"))
		if mono:
			bits &= ~(1 << STAGES.find("chromatic_aberration"))
		if not profile.interlaced:
			bits &= ~(1 << STAGES.find("interlacing"))
		if profile.smear <= 0.0:
			bits &= ~(1 << STAGES.find("smear"))
		if profile.compression <= 0.0:
			bits &= ~(1 << STAGES.find("compression"))
	if visibility_km <= 0.0:
		bits &= ~(1 << STAGES.find("haze"))
	if turbulence <= 0.0:
		bits &= ~(1 << STAGES.find("turbulence"))
	return bits


# --- Zoom -----------------------------------------------------------------------------------------------

## [shortest, longest] focal length (mm) of the profile.
func focal_length_range() -> Vector2:
	return Vector2(profile.focal_length_min_mm, profile.focal_length_max_mm) if profile != null else Vector2(focal_length_mm, focal_length_mm)


## Magnification relative to the wide end.
func get_zoom() -> float:
	return focal_length_mm / profile.focal_length_min_mm if profile != null else 1.0


func set_zoom(zoom: float) -> void:
	if profile != null:
		focal_length_mm = profile.focal_length_min_mm * zoom


## Field of view (degrees) across the sensor: x horizontal, y vertical.
func get_fov_deg() -> Vector2:
	return profile.fov_deg(focal_length_mm) if profile != null else Vector2.ZERO


## Sets the zoom from a horizontal field of view (degrees), within the profile's range.
func set_horizontal_fov_deg(hfov: float) -> void:
	if profile != null:
		focal_length_mm = profile.focal_for_hfov(hfov)


# --- Status ---------------------------------------------------------------------------------------------

## What the camera is doing (updated a few times a second): gain_db, exposure_time_s, sun_visibility, mean_level,
## focus_m, gpu_ms, f_number, fov_deg (Vector2), focal_length_mm, profile.
func get_status() -> Dictionary:
	var s := effect.get_status() if effect != null else {}
	var out := {
		"enabled": is_enabled(),
		"profile": profile_name,
		"focal_length_mm": focal_length_mm,
		"fov_deg": get_fov_deg(),
		"f_number": (profile.f_number_at(focal_length_mm) if profile != null else 0.0) / sqrt(clampf(float(s.get("iris", 1.0)), 1e-4, 1.0)),
		"gain_db": 20.0 * log(maxf(float(s.get("gain", 1.0)), 1e-6)) / log(10.0),
		"exposure_time_s": float(s.get("shutter", 0.0)),
		"sun_visibility": float(s.get("sun_visibility", 1.0)),
		"mean_level": float(s.get("mean_level", 0.0)),
		"focus_m": focus_distance_m if focus_distance_m > 0.0 else float(s.get("focus", 0.0)),
		"gpu_ms": float(s.get("gpu_ms", 0.0)),
	}
	return out


# --- Every frame ----------------------------------------------------------------------------------------

func _process(delta: float) -> void:
	if not is_enabled():
		return
	if camera == null or not is_instance_valid(camera) or _saved.get("camera") != camera:
		disable()
		return
	_env_sync_wait -= delta
	_apply_camera_state(false)
	_send_frame()


func _apply_camera_state(first: bool) -> void:
	# Environment: a copy of the camera's (or the world's) with a linear tonemap and no glow / adjustments
	var synced := false
	var source: Environment = _saved.environment
	if source == null and camera.get_world_3d() != null:
		source = camera.get_world_3d().environment
		if source == null:
			source = camera.get_world_3d().fallback_environment
	if source != null:
		if source != _env_source or _eo_environment == null:
			_env_source = source
			_eo_environment = source.duplicate() as Environment
			_env_sync_wait = 0.0
		if _env_sync_wait <= 0.0:
			_env_sync_wait = 0.5
			_sync_environment(source)
			synced = true
		if camera.environment != _eo_environment:
			camera.environment = _eo_environment
	elif camera.environment != null:
		camera.environment = null
	if camera.attributes != _attributes:
		camera.attributes = _attributes
	# Compositor: the scene's effects first (whatever the camera or the world had), the EO pipeline last
	var base: Compositor = _saved.compositor
	if base == null:
		if first or synced: # looked up again with each sync of the environment (twice a second)
			_world_compositor = _find_world_compositor()
		base = _world_compositor
	var base_effects: Array = base.compositor_effects if base != null else []
	if first or base_effects != _chain_base:
		_chain_base = base_effects.duplicate()
		var chain: Array[CompositorEffect] = []
		for e in base_effects:
			if e != null and e != effect:
				chain.append(e)
		chain.append(effect)
		_compositor.compositor_effects = chain
	if camera.compositor != _compositor:
		camera.compositor = _compositor
	# Field of view from the focal length and the sensor height. A frustum (its height at the near plane), as
	# Camera3D.fov stops at 1 degree; cameras that are not plain perspective ones (orthogonal, off-axis
	# frustums set by their owner) keep their projection.
	if stage_geometry and profile != null and _saved.projection == Camera3D.PROJECTION_PERSPECTIVE:
		var v := deg_to_rad(profile.fov_deg(focal_length_mm).y)
		var h := 2.0 * camera.near * tan(v * 0.5)
		if camera.projection != Camera3D.PROJECTION_FRUSTUM or absf(camera.size - h) > h * 1e-6 \
				or camera.keep_aspect != Camera3D.KEEP_HEIGHT or camera.frustum_offset != Vector2.ZERO:
			camera.keep_aspect = Camera3D.KEEP_HEIGHT
			camera.set_frustum(h, Vector2.ZERO, camera.near, camera.far)
		_projection_set = true
	elif not stage_geometry and profile != null and camera.projection != Camera3D.PROJECTION_ORTHOGONAL:
		# The camera's owner sets the field of view: the focal length (f-number, blur, distortion) follows it
		_restore_projection()
		var proj := camera.get_camera_projection()
		if proj.y.y > 0.0:
			var r := focal_length_range()
			var f := profile.sensor_size_mm().y * 0.5 * proj.y.y
			focal_length_mm = clampf(f, r.x, r.y)
	else:
		_restore_projection()
	# Render resolution: the sensor's, never a temporal upscaler (it would average the noise away)
	var vp: Viewport = _saved.get("viewport")
	if vp != null and is_instance_valid(vp) and _saved.has("scaling_3d_mode"):
		var mode: int = _saved.scaling_3d_mode
		var scale: float = _saved.scaling_3d_scale
		var temporal: bool = mode == Viewport.SCALING_3D_MODE_FSR2 or mode == Viewport.SCALING_3D_MODE_METALFX_TEMPORAL
		if render_at_sensor_resolution and stage_geometry and profile != null:
			var h := vp.get_visible_rect().size.y
			if h > 0.0:
				scale = clampf(float(profile.sensor_height_px) / h, 0.25, max_render_scale)
			mode = Viewport.SCALING_3D_MODE_BILINEAR
		elif temporal:
			mode = Viewport.SCALING_3D_MODE_BILINEAR
		if vp.scaling_3d_mode != mode:
			vp.scaling_3d_mode = mode
		if absf(vp.scaling_3d_scale - scale) > 1e-4:
			vp.scaling_3d_scale = scale
		if vp.use_taa:
			vp.use_taa = false


## The compositor of the WorldEnvironment of the camera's world (World3D does not expose it): a camera's own
## compositor replaces the world's, so its effects (clouds, aerial perspective...) must go in the EO chain too.
func _find_world_compositor() -> Compositor:
	var world := camera.get_world_3d()
	if world == null or not camera.is_inside_tree():
		return null
	for node in camera.get_tree().root.find_children("*", "WorldEnvironment", true, false):
		var we := node as WorldEnvironment
		if we.compositor != null and we.is_inside_tree() and we.get_viewport().find_world_3d() == world:
			return we.compositor
	return null


func _restore_projection() -> void:
	if _projection_set:
		_projection_set = false
		camera.projection = _saved.projection
		camera.fov = _saved.fov
		camera.size = _saved.size
		camera.frustum_offset = _saved.frustum_offset
		camera.keep_aspect = _saved.keep_aspect


const _ENV_OVERRIDES := {
	"tonemap_mode": Environment.TONE_MAPPER_LINEAR, "tonemap_exposure": 1.0, "tonemap_white": 1.0,
	"glow_enabled": false, "adjustment_enabled": false,
}


func _sync_environment(source: Environment) -> void:
	for p in source.get_property_list():
		if not p.usage & PROPERTY_USAGE_STORAGE or p.name in ["resource_local_to_scene", "resource_name", "resource_path", "script"]:
			continue
		var value = source.get(p.name)
		if _eo_environment.get(p.name) != value:
			_eo_environment.set(p.name, value)
	for key in _ENV_OVERRIDES:
		if _eo_environment.get(key) != _ENV_OVERRIDES[key]:
			_eo_environment.set(key, _ENV_OVERRIDES[key])
	if replace_scene_fog and stage_haze:
		_eo_environment.fog_enabled = false
		_eo_environment.volumetric_fog_enabled = false


## The sun: [direction to the sun (world), irradiance (linear rgb, buffer units)]
func _sun() -> Array:
	if sun_override:
		var c := sun_irradiance
		return [sun_direction.normalized(), Vector3(c.r, c.g, c.b)]
	if (sun_light == null or not is_instance_valid(sun_light)) and find_sun:
		var found := get_tree().root.find_children("*", "DirectionalLight3D", true, false)
		sun_light = found[0] if not found.is_empty() else null
	if sun_light == null or not is_instance_valid(sun_light) or not sun_light.is_visible_in_tree():
		return [Vector3.UP, Vector3.ZERO]
	var c := sun_light.light_color.srgb_to_linear() * sun_light.light_energy
	return [sun_light.global_transform.basis.z.normalized(), Vector3(c.r, c.g, c.b)]


func _send_frame() -> void:
	var p := profile
	var f := focal_length_mm
	var zf := p.zoom_fraction(f)
	var n := p.f_number_at(f)
	var view_basis := camera.global_transform.basis.orthonormalized().transposed() # world -> view
	var sun := _sun()
	var sun_dir: Vector3 = sun[0]
	var sun_e: Vector3 = sun[1]
	var sun_view := view_basis * sun_dir
	var in_front := sun_view.z < 0.0 and sun_e.length_squared() > 0.0
	var sun_uv := Vector2(-1, -1)
	if in_front:
		var vp_size := camera.get_viewport().get_visible_rect().size
		if vp_size.x > 0 and vp_size.y > 0:
			sun_uv = camera.unproject_position(camera.global_position + sun_dir * 10000.0) / vp_size
	var angle := acos(clampf(-sun_view.z, -1.0, 1.0))
	var up := view_basis * up_vector.normalized()
	var k1 := lerpf(p.distortion_k1_wide, p.distortion_k1_tele, zf)
	var edge := k1 + p.distortion_k2
	var pitch_m := p.pixel_pitch_um * 1e-6
	var electrons := scene_luminance_scale * PI * p.lens_transmission / (4.0 * n * n) * pitch_m * pitch_m \
			* PHOTONS_PER_LM_S * p.quantum_efficiency
	var w := p.spectral_weights
	var wsum := maxf(w.x + w.y + w.z, 1e-6)
	var tint := p.haze_tint
	var v := PackedFloat32Array([
		sun_view.x, sun_view.y, sun_view.z, SUN_ANGULAR_RADIUS,
		sun_uv.x, sun_uv.y, 1.0 if in_front else 0.0, angle,
		sun_e.x, sun_e.y, sun_e.z, 0.0,
		up.x, up.y, up.z, camera_height_m,
		3.912 / (visibility_km * 1000.0) if visibility_km > 0.0 else 0.0, p.haze_scale_height_m, p.haze_brightness, 0.65,
		tint.r, tint.g, tint.b, 0.8,
		turbulence, 12e-6, 60e-6, 0.0,
		lerpf(p.psf_sigma_wide_px, p.psf_sigma_tele_px, zf), k1, p.distortion_k2, 1.0 / (1.0 + edge) if edge > 0.0 else 1.0,
		lerpf(p.vignetting_wide, p.vignetting_tele, zf), 0.0, p.chromatic_aberration_px, float(p.aperture_blades),
		f * 0.001 / n, f * 0.001, pitch_m, focus_distance_m,
		p.veiling_glare, deg_to_rad(p.veil_angle_deg), deg_to_rad(p.hood_angle_deg), p.veil_gradient,
		p.bloom, p.halo, p.halo_radius_px, p.starburst,
		p.starburst_length_px, p.starburst_width_px, deg_to_rad(p.blade_rotation_deg), p.other_sources,
		p.bright_threshold, p.blooming, p.blooming_vertical, p.sun_disk,
		electrons, p.full_well_e, p.read_noise_e, p.dark_current_e_s,
		p.prnu, p.dsnu_e, p.column_fpn_e, p.hot_pixel_dark_e_s,
		p.dead_pixel_fraction, p.hot_pixel_fraction, pow(2.0, p.adc_bits) - 1.0, p.smear,
		w.x / wsum, w.y / wsum, w.z / wsum, 1.0 if p.mono else 0.0,
		1.0 if gain_mode == GainMode.MANUAL else 0.0, exposure_time_s, pow(10.0, manual_gain_db / 20.0), p.agc_target,
		p.shutter_min_s, p.shutter_max_s, pow(10.0, p.gain_max_db / 20.0), p.agc_response_s,
		p.gamma, p.knee_point, p.knee_slope, p.black_level,
		p.sharpening, p.sharpening_radius_px, p.compression, pow(2.0, p.output_bits) - 1.0,
		float(Engine.get_frames_drawn() % 2), p.saturation,
		pow(n / p.auto_iris_max_f_number, 2.0) if p.auto_iris_max_f_number > n else 1.0, exposure_compensation_ev,
		p.contrast, 0.0, 0.0, 0.0,
	])
	var count := mini(p.ghosts.size(), MAX_GHOSTS)
	var tints := PackedFloat32Array()
	for i in MAX_GHOSTS:
		if i < count:
			var g: Dictionary = p.ghosts[i]
			v.append_array([float(g.get("position", -0.5)), float(g.get("size", 0.05)), float(g.get("intensity", 1e-4)), 0.0])
			var t = g.get("tint", [1, 1, 1])
			var tc := Color(t) if t is String else (Color(float(t[0]), float(t[1]), float(t[2])) if t is Array and t.size() >= 3 else Color.WHITE)
			tints.append_array([tc.r, tc.g, tc.b, 1.0])
		else:
			v.append_array([0.0, 0.0, 0.0, 0.0])
			tints.append_array([0.0, 0.0, 0.0, 0.0])
	v.append_array(tints)
	v.append(float(p.sensor_height_px))
	effect.set_frame(stage_bits(), p.defect_seed, count, v)


# --- Symbology overlay ----------------------------------------------------------------------------------

func _update_symbology() -> void:
	var show := is_enabled() and stage_symbology
	if show and _symbology == null and is_inside_tree():
		_symbology_layer = CanvasLayer.new()
		_symbology_layer.name = "EOSymbology"
		_symbology_layer.layer = 10
		_symbology = EOSymbology.new()
		_symbology.sensor = self
		_symbology_layer.add_child(_symbology)
		add_child(_symbology_layer, false, Node.INTERNAL_MODE_BACK)
	if _symbology_layer != null:
		if show and camera != null and camera.get_viewport() != get_viewport():
			_symbology_layer.custom_viewport = camera.get_viewport()
		_symbology_layer.visible = show


## The overlay (an EOSymbology Control) while it exists: swap its drawing or hide it with stage_symbology.
func get_symbology() -> Control:
	return _symbology


func _unhandled_input(event: InputEvent) -> void:
	if toggle_key == KEY_NONE or not event is InputEventKey or not event.pressed or event.echo:
		return
	if event.keycode == toggle_key:
		toggle()
		get_viewport().set_input_as_handled()
