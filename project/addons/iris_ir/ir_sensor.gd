class_name IRSensor
extends Node
## A thermal infrared camera: turns `camera` into an IR sensor (LWIR or MWIR, by its profile) while enabled.
##
## The image is physical: the thermal twins of the scene (IRScene: what every surface is made of, its temperature
## from a heat-conduction model of the day's sun, air, sky and wind, the real shadows) give the radiance leaving
## each surface in the band; IRCompositorEffect carries it through the air to the aperture, the optics, the
## detector (lag, noise, fixed pattern, drift, defects, ADC) and the processing (AGC, detail enhancement,
## palette). enable() saves the camera's state (cull mask, environment, attributes, compositor, field of view, the
## viewport's scaling) and disable() puts it back; nothing else of the scene changes but the sun light's
## `layers` (IRScene.TWIN_LAYER added while an IR camera is on).

signal enabled_changed(enabled: bool)
signal profile_changed(profile: IRProfile)

enum GainMode { AUTO, MANUAL }
enum View { SENSOR, TEMPERATURE, EMISSIVITY }

## GPU stages (IRShaders order), then the ones done here (nuc: shutter events; frame_rate: held frames).
const STAGES := ["atmosphere", "clouds", "optics", "lag", "noise", "fixed_pattern", "drift", "column_noise",
		"defects", "quantization", "agc", "dde", "symbology", "nuc", "frame_rate"]
const GPU_STAGES := 13
const PROFILES_DIR := "res://addons/iris_ir/profiles"

@export var camera: Camera3D
@export var enabled := false:
	set(v):
		if v:
			enable()
		else:
			disable()
	get:
		return _on
@export var profile_name := "lwir_uncooled_640"
## More folders of profile JSON files.
@export var profile_dirs := PackedStringArray()
@export var toggle_key := KEY_NONE

@export_group("Image")
@export var gain_mode := GainMode.AUTO
@export var manual_gain := 4.0
@export_range(0.0, 1.0) var manual_level := 0.35
@export var black_hot := false
## Palette name (IRProfile.PALETTES); empty: the profile's.
@export var palette := ""
@export var view := View.SENSOR
## Temperature view: the colour scale (Celsius).
@export var temperature_view_range := Vector2(-10.0, 60.0)

@export_group("Optics")
## The profile's field of view on the camera (else the camera keeps its own: views with a set frustum).
@export var use_profile_fov := true
## Zoom: field of view divided by this.
@export_range(1.0, 30.0) var zoom := 1.0
## Renders at the focal plane's resolution (the image is made at the sensor's pixels, then scaled to the screen).
@export var render_at_sensor_resolution := true

@export_group("Atmosphere")
## Meteorological visibility, km (NAN: the scene's).
@export var visibility_km := NAN

@export_group("Stages")
@export var stage_atmosphere := true
@export var stage_clouds := true
@export var stage_optics := true
@export var stage_lag := true
@export var stage_noise := true
@export var stage_fixed_pattern := true
@export var stage_drift := true
@export var stage_column_noise := true
@export var stage_defects := true
@export var stage_quantization := true
@export var stage_agc := true
@export var stage_dde := true
@export var stage_symbology := false
@export var stage_nuc := true
@export var stage_frame_rate := true

var profile: IRProfile
var effect := IRCompositorEffect.new()
var scene: IRScene

var _on := false
var _saved := {}
var _environment: Environment
var _attributes := CameraAttributesPractical.new()
var _compositor := Compositor.new()
var _band := IRBand.new()
var _seed := 1
var _since_nuc := 0.0
var _nuc_left := 0.0
var _nuc_count := 0
var _frame_wait := 0.0
var _clock := 0.0
## Seconds the clouds have drifted for, given from outside (NAN: counted here from the start). Several computers that show one scene
## need the same.
var shared_clock := NAN


func _init() -> void:
	process_priority = 1000 # after whoever drives it (zoom, inputs) this frame
	_compositor.compositor_effects = [effect]
	_attributes.auto_exposure_enabled = false
	_attributes.exposure_multiplier = 1.0
	_environment = Environment.new()
	_environment.background_mode = Environment.BG_COLOR
	_environment.background_color = Color(0, 0, 0)
	_environment.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED
	_environment.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	_environment.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	_environment.tonemap_exposure = 1.0
	_seed = absi(hash(str(name))) % 100000 + 1 # each camera has its own faults, and the same ones every time


func _ready() -> void:
	if profile == null:
		load_profile(profile_name)


func _exit_tree() -> void:
	if enabled:
		disable()


func _unhandled_key_input(event: InputEvent) -> void:
	if toggle_key != KEY_NONE and event is InputEventKey and event.pressed and not event.echo \
			and event.keycode == toggle_key:
		toggle()
		get_viewport().set_input_as_handled()


# --- Profiles ---------------------------------------------------------------------------------------------

func profile_folders() -> PackedStringArray:
	var out := PackedStringArray([PROFILES_DIR])
	out.append_array(profile_dirs)
	return out


func available_profiles() -> PackedStringArray:
	var out := PackedStringArray()
	for dir in profile_folders():
		for f in DirAccess.get_files_at(dir):
			if f.ends_with(".json") and not f.get_basename() in out:
				out.append(f.get_basename())
	return out


## By file name (without .json) in the profile folders, or a path.
func load_profile(name_or_path: String) -> bool:
	var file := name_or_path
	if not file.ends_with(".json"):
		file = ""
		for dir in profile_folders():
			var f := dir.path_join(name_or_path + ".json")
			if FileAccess.file_exists(f):
				file = f
				break
	if file == "" or not FileAccess.file_exists(file):
		push_warning("IRSensor: no profile '%s'" % name_or_path)
		return false
	var p := IRProfile.from_file(file)
	if p == null:
		return false
	profile_name = file.get_file().get_basename()
	set_profile(p)
	return true


func set_profile(p: IRProfile) -> void:
	profile = p
	_band = IRBand.new(p.band_um.x, p.band_um.y)
	effect.reset_state()
	_since_nuc = 0.0
	if enabled:
		_apply_camera_state()
	profile_changed.emit(p)


# --- Enable / disable -------------------------------------------------------------------------------------

func is_enabled() -> bool:
	return enabled


func toggle() -> void:
	if enabled:
		disable()
	else:
		enable()


func enable() -> void:
	if _on:
		return
	if not is_inside_tree():
		_on_ready_enable.call_deferred()
		return
	if camera == null or not is_instance_valid(camera):
		var vp := get_viewport()
		camera = vp.get_camera_3d() if vp else null
		if camera == null:
			push_warning("IRSensor: no camera")
			return
	if profile == null and not load_profile(profile_name):
		profile = IRProfile.new()
		_band = IRBand.new(profile.band_um.x, profile.band_um.y)
	scene = IRScene.ensure(get_tree())
	scene.acquire()
	_saved = {
		"camera": camera, "cull_mask": camera.cull_mask, "environment": camera.environment,
		"attributes": camera.attributes, "compositor": camera.compositor, "fov": camera.fov,
		"keep_aspect": camera.keep_aspect,
	}
	var vp := camera.get_viewport()
	if vp != null:
		_saved.viewport = vp
		_saved.scaling_3d_mode = vp.scaling_3d_mode
		_saved.scaling_3d_scale = vp.scaling_3d_scale
		_saved.use_taa = vp.use_taa
	_on = true
	effect.reset_state()
	effect.enabled = true
	_since_nuc = 0.0
	_nuc_left = 0.0
	_apply_camera_state()
	enabled_changed.emit(true)


func _on_ready_enable() -> void:
	if is_inside_tree():
		enable()


func disable() -> void:
	if not _on:
		return
	_on = false
	effect.enabled = false
	var cam_ref: Variant = _saved.get("camera") # may be freed: not read into a typed variable before the check
	if is_instance_valid(cam_ref):
		var cam: Camera3D = cam_ref
		cam.cull_mask = _saved.cull_mask
		cam.environment = _saved.environment
		cam.attributes = _saved.attributes
		cam.compositor = _saved.compositor
		if use_profile_fov:
			cam.fov = _saved.fov
			cam.keep_aspect = _saved.keep_aspect
	var vp_ref: Variant = _saved.get("viewport")
	if is_instance_valid(vp_ref):
		var vp: Viewport = vp_ref
		vp.scaling_3d_mode = _saved.scaling_3d_mode
		vp.scaling_3d_scale = _saved.scaling_3d_scale
		vp.use_taa = _saved.use_taa
	_saved = {}
	if scene != null and is_instance_valid(scene):
		scene.free_band(self)
		scene.release()
	enabled_changed.emit(false)


## A non-uniformity correction now (the shutter closes for the profile's duration).
func trigger_nuc() -> void:
	if profile != null:
		_nuc_left = maxf(profile.nuc_duration_s, 0.2)


# --- Stages -----------------------------------------------------------------------------------------------

func set_stage(stage: String, on: bool) -> bool:
	if not stage in STAGES:
		push_warning("IRSensor: unknown stage '%s'" % stage)
		return false
	set("stage_" + stage, on)
	return true


func get_stage(stage: String) -> bool:
	return bool(get("stage_" + stage)) if stage in STAGES else false


func get_stages() -> Dictionary:
	var out := {}
	for s in STAGES:
		out[s] = get_stage(s)
	return out


func set_stages(stages: Dictionary) -> void:
	for s in stages:
		set_stage(str(s), bool(stages[s]))


func get_status() -> Dictionary:
	var s := effect.get_status()
	s.enabled = enabled
	s.profile = profile.name if profile else ""
	s.band_um = profile.band_um if profile else Vector2.ZERO
	s.nuc = _nuc_left > 0.0
	s.nuc_count = _nuc_count
	s.since_nuc_s = _since_nuc
	if scene != null and is_instance_valid(scene):
		s.merge(scene.get_status())
	if profile != null and s.has("agc_lo_counts"):
		var full := pow(2.0, profile.adc_bits) - 1.0
		var lo_l := _band.radiance(profile.scene_range_c.x + 273.15)
		var hi_l := _band.radiance(profile.scene_range_c.y + 273.15)
		s.agc_span_c = Vector2(
			_band.temperature(lerpf(lo_l, hi_l, float(s.agc_lo_counts) / full)) - 273.15,
			_band.temperature(lerpf(lo_l, hi_l, float(s.agc_hi_counts) / full)) - 273.15)
	return s


# --- Per frame --------------------------------------------------------------------------------------------

func _process(delta: float) -> void:
	if not enabled or camera == null or not is_instance_valid(camera) or profile == null:
		return
	_clock = shared_clock if not is_nan(shared_clock) else _clock + delta
	_apply_camera_state()
	var hold := false
	# Shutter (non-uniformity correction): the image freezes, the offsets' drift is corrected
	if stage_nuc and profile.nuc_interval_s > 0.0:
		_since_nuc += delta
		if _nuc_left <= 0.0 and _since_nuc >= profile.nuc_interval_s:
			_nuc_left = profile.nuc_duration_s
	else:
		_since_nuc += delta
	if _nuc_left > 0.0:
		_nuc_left -= delta
		hold = true
		if _nuc_left <= 0.0:
			_since_nuc = 0.0
			_nuc_count += 1
	# Slow sensors: frames held between the sensor's frames
	if stage_frame_rate and profile.frame_rate_hz > 0.0 and not hold:
		_frame_wait -= delta
		if _frame_wait > 0.0:
			hold = true
		else:
			_frame_wait += 1.0 / profile.frame_rate_hz
			if _frame_wait < 0.0:
				_frame_wait = 0.0
	effect.set_frame(_stage_bits(), _palette_index(), int(view), hold, _seed, _values(delta))


func _stage_bits() -> int:
	var bits := 0
	for i in GPU_STAGES:
		if get_stage(STAGES[i]):
			bits |= 1 << i
	return bits


func _palette_index() -> int:
	var name := palette if palette != "" else profile.palette
	return maxi(IRProfile.PALETTES.find(name), 0)


func _apply_camera_state() -> void:
	var mask := scene.camera_layers(self, _band)
	if camera.cull_mask != mask:
		camera.cull_mask = mask
	if camera.environment != _environment:
		camera.environment = _environment
	if camera.attributes != _attributes:
		camera.attributes = _attributes
	if camera.compositor != _compositor:
		camera.compositor = _compositor
	if use_profile_fov:
		var fov := clampf(rad_to_deg(2.0 * atan(tan(deg_to_rad(profile.vertical_fov()) * 0.5) / maxf(zoom, 1.0))),
				1.0, 179.0) # Camera3D's limits
		if absf(camera.fov - fov) > 1e-4:
			camera.fov = fov
			camera.keep_aspect = Camera3D.KEEP_HEIGHT
	var vp_ref: Variant = _saved.get("viewport")
	if is_instance_valid(vp_ref):
		var vp: Viewport = vp_ref
		var mode := Viewport.SCALING_3D_MODE_BILINEAR # temporal upscalers would smear the noise
		var scale: float = _saved.scaling_3d_scale
		if render_at_sensor_resolution:
			var h := vp.get_visible_rect().size.y
			if h > 0.0:
				scale = clampf(float(profile.resolution.y) / h, 0.1, 1.0)
		if vp.scaling_3d_mode != mode:
			vp.scaling_3d_mode = mode
		if absf(vp.scaling_3d_scale - scale) > 1e-4:
			vp.scaling_3d_scale = scale
		if vp.use_taa:
			vp.use_taa = false


## Params from `band` on (IRShaders.COMMON).
func _values(delta: float) -> PackedFloat32Array:
	var env := scene.env if scene != null and is_instance_valid(scene) else IREnvironment.new()
	var utc := env.utc_unix
	var t_air := env.air_k(utc)
	var t_cloud := env.cloud_base_k(utc)
	var pw := env.precipitable_water_mm(utc)
	var up := scene.frame().y if scene != null and is_instance_valid(scene) else Vector3.UP
	var cam_h := maxf(camera.global_position.dot(up), 1.0)
	var vis := visibility_km if not is_nan(visibility_km) else env.visibility_km
	var ext := _band.extinction(vis, env.absolute_humidity(utc), env.rain_mm_h)
	var slope := _band.slope(300.0)
	var vp := camera.get_viewport()
	var render_h := float(vp.get_visible_rect().size.y) * vp.scaling_3d_scale if vp else float(profile.resolution.y)
	var px_ratio := maxf(render_h / float(profile.resolution.y), 0.01) # render pixels per sensor pixel
	var lag := 1.0 - exp(-maxf(delta, 1e-3) / maxf(profile.time_constant_ms * 1e-3, 1e-5)) \
			if profile.time_constant_ms > 0.0 else 1.0
	var drift := profile.drift_mk_per_min * 1e-3 * (_since_nuc / 60.0) * slope
	var wind_dir := deg_to_rad(270.0)
	var cloud_drift := Vector2(sin(wind_dir), cos(wind_dir)) * env.wind_ms * 3.0 * _clock
	var full_gain := manual_gain
	return PackedFloat32Array([
		_band.lo_um, _band.hi_um, _band.radiance(t_air), t_air,
		_band.radiance(t_cloud), _band.zenith_emissivity(pw), env.cloud_cover, env.cloud_base_m,
		up.x, up.y, up.z, cam_h,
		ext.x, ext.y, 0.1 if profile.is_mwir() else 0.02, 0.0,
		1200.0, 2000.0, 0.0, 0.0,
		profile.psf_sigma_px() * px_ratio, lag, profile.netd_mk * 1e-3 * slope, profile.fpn_offset_mk * 1e-3 * slope,
		profile.fpn_gain, drift, profile.column_noise_mk * 1e-3 * slope, profile.dead_pixel_fraction,
		_band.radiance(profile.scene_range_c.x + 273.15), _band.radiance(profile.scene_range_c.y + 273.15),
		float(profile.adc_bits), 0.0,
		profile.agc_plateau, profile.agc_histogram_share, profile.agc_damping, profile.agc_detail_gain,
		1.0 if gain_mode == GainMode.MANUAL else 0.0, full_gain, manual_level, 1.0 if black_hot else 0.0,
		temperature_view_range.x + 273.15, temperature_view_range.y + 273.15, cloud_drift.x, cloud_drift.y,
		maxf(render_h * 0.04, 6.0), maxf(px_ratio * 0.6, 0.6), float(_nuc_count), 0.0,
	])
