class_name IrisEoSen
extends RefCounted
## Sen side of the EO cameras (IrisEo): the host publishes an iris.ElectroOpticSensor (project/types/stl/iris/sensors/
## eo.stl) and names it in a view's sensorObject. IgView puts an EO camera (EOSensor) on that view and apply() gives it
## the sensor object's settings: zoom (focal length, else horizontal field of view), focus, gain, exposure, visibility,
## turbulence, stages. What the camera then does goes back to the host in the view's iris.ViewFeedback (feedback(),
## IrisViewFeedback). The EO module itself knows nothing of Sen: everything goes through EOSensor's properties and
## methods.

## EOSensor stage name -> EoStages field.
const STAGE_FIELDS := {
	"geometry": "geometry", "exposure": "exposure", "haze": "haze", "turbulence": "turbulence", "blur": "blur",
	"depth_of_field": "depthOfField", "distortion": "distortion", "vignetting": "vignetting",
	"chromatic_aberration": "chromaticAberration", "veiling_glare": "veilingGlare", "bloom": "bloom",
	"starburst": "starburst", "ghosts": "ghosts", "blooming": "blooming", "smear": "smear", "spectral": "spectral",
	"bayer": "bayer", "noise": "noise", "fixed_pattern": "fixedPattern", "defects": "defects", "agc": "agc",
	"response": "response", "quantization": "quantization", "sharpening": "sharpening",
	"compression": "compression", "interlacing": "interlacing", "symbology": "symbology",
	"motion_blur": "motionBlur", "analogue": "analogue",
}
## Exposure time of the manual mode when the host leaves it at 0 (s).
const DEFAULT_EXPOSURE_S := 0.002


## Gives the EO camera `s` the settings of the sensor object `obj`. view_has_fov: the view sets its field of view (the
## geometry stage is then off: the focal length does not change the image).
static func apply(s: EOSensor, obj: Object, view_has_fov: bool) -> void:
	_choose(s, str(_value(obj, &"profile", "")))
	var stages: Variant = _value(obj, &"stages")
	var eo := s.get_parent() as IrisEo
	var symbology_default: bool = eo.symbology_on_views if eo != null else false
	for stage in STAGE_FIELDS:
		var on: bool = symbology_default if stage == "symbology" else true
		if stages is Dictionary and stages.has(STAGE_FIELDS[stage]):
			on = bool(stages[STAGE_FIELDS[stage]])
		if stage == "geometry":
			on = on and not view_has_fov
		if bool(s.get_stage(stage)) != on:
			s.set_stage(stage, on)
	var r: Vector2 = s.focal_length_range()
	var focal := float(_value(obj, &"focalLengthMm", 0.0))
	var hfov := float(_value(obj, &"horizontalFovDeg", 0.0))
	if focal > 0.0:
		_assign(s, &"focal_length_mm", clampf(focal, r.x, r.y))
	elif hfov > 0.0:
		s.set_horizontal_fov_deg(hfov)
	else:
		_assign(s, &"focal_length_mm", r.x)
	_assign(s, &"focus_distance_m", maxf(float(_value(obj, &"focusDistanceM", 0.0)), 0.0))
	_assign(s, &"gain_mode", clampi(int(_value(obj, &"gainMode", 0)), 0, 1))
	_assign(s, &"manual_gain_db", float(_value(obj, &"manualGainDb", 0.0)))
	var exposure := float(_value(obj, &"exposureTimeS", 0.0))
	_assign(s, &"exposure_time_s", exposure if exposure > 0.0 else DEFAULT_EXPOSURE_S)
	_assign(s, &"exposure_compensation_ev", float(_value(obj, &"exposureCompensationEv", 0.0)))
	_assign(s, &"visibility_km", maxf(float(_value(obj, &"visibilityKm", 0.0)), 0.0))
	_assign(s, &"turbulence", maxf(float(_value(obj, &"turbulence", 0.0)), 0.0))


## iris.ElectroOpticFeedback of the EO camera `s` (a Dictionary for ViewFeedback.electroOptic).
static func feedback(s: EOSensor) -> Dictionary:
	var r: Vector2 = s.focal_length_range()
	var fov: Vector2 = s.get_fov_deg()
	var st: Dictionary = s.get_status() if s.is_enabled() else {}
	var fov_now: Vector2 = st.get("fov_deg", fov)
	# Within the ranges of eo.stl's quantities (Sen reports a value out of its range as an error)
	return {
		"focalLengthMinMm": maxf(float(r.x), 0.0),
		"focalLengthMaxMm": maxf(float(r.y), 0.0),
		"status": {
			"gainDb": float(st.get("gain_db", 0.0)),
			"exposureTimeS": maxf(float(st.get("exposure_time_s", 0.0)), 0.0),
			"fNumber": maxf(float(st.get("f_number", 0.0)), 0.0),
			"horizontalFovDeg": clampf(float(fov_now.x), 0.0, 180.0),
			"verticalFovDeg": clampf(float(fov_now.y), 0.0, 180.0),
			"sunVisibility": clampf(float(st.get("sun_visibility", 0.0)), 0.0, 1.0),
			"meanLevel": clampf(float(st.get("mean_level", 0.0)), 0.0, 1.0),
			"focusDistanceM": maxf(float(st.get("focus_m", 0.0)), 0.0),
			"gpuMs": maxf(float(st.get("gpu_ms", 0.0)), 0.0),
		},
	}


## Loads the profile that a host names, once: one that is not there is asked for only the first time.
static func _choose(s: SensorCamera, wanted: String) -> void:
	if wanted.is_empty() or str(s.get_meta(&"asked_for", "")) == wanted:
		return
	s.set_meta(&"asked_for", wanted)
	s.load_profile(wanted)


## A property of a Sen object as plain data (structs as Dictionaries), or `default` when it has none.
static func _value(obj: Object, property: StringName, default: Variant = null) -> Variant:
	var v: Variant = obj.get_property(property)
	if v is SenStruct:
		v = SenStruct._as_dict(v)
	return default if v == null else v


## Sets a property only when it changes.
static func _assign(s: Object, property: StringName, value: Variant) -> void:
	var old: Variant = s.get(property)
	if value is float and (old is float or old is int):
		if is_equal_approx(float(old), value):
			return
	elif old == value:
		return
	s.set(property, value)
