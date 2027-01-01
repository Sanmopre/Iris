class_name IrisIrSen
extends RefCounted
## Sen side of the IR cameras (IrisIr): the host publishes an iris.InfraredSensor (project/types/stl/iris/sensors/
## ir.stl) and names it in a view's sensorObject. IgView puts an IR camera (IRSensor) on that view and apply() gives it
## the sensor object's settings: gain, level, palette, polarity, display, visibility, stages. What the camera then does
## goes back to the host in the view's iris.ViewFeedback (feedback(), IrisViewFeedback). The IR module
## itself knows nothing of Sen: everything goes through IRSensor's properties and methods.

## IRSensor stage name -> IrStages field.
const STAGE_FIELDS := {
	"atmosphere": "atmosphere", "clouds": "clouds", "optics": "optics", "lag": "lag", "noise": "noise",
	"fixed_pattern": "fixedPattern", "drift": "drift", "column_noise": "columnNoise", "defects": "defects",
	"quantization": "quantization", "agc": "agc", "dde": "dde", "symbology": "symbology", "nuc": "nuc",
	"frame_rate": "frameRate", "exchange": "exchange", "turbulence": "turbulence", "motion_blur": "motionBlur",
	"local_contrast": "localContrast", "analogue": "analogue", "compression": "compression",
}
## IrPalette -> IRProfile.PALETTES name.
const PALETTES := ["white_hot", "ironbow", "rainbow", "green"]
## Manual gain when the host leaves it at 0.
const DEFAULT_GAIN := 4.0
## Temperature display range when the host leaves both ends at 0 (Celsius).
const DEFAULT_TEMPERATURE_RANGE := Vector2(-10.0, 60.0)


## Gives the IR camera `s` the settings of the sensor object `obj`. view_has_fov: the view sets its field of view (else
## the sensor's optics do).
static func apply(s: IRSensor, obj: Object, view_has_fov: bool) -> void:
	IrisEoSen._choose(s, str(IrisEoSen._value(obj, &"profile", "")))
	var hfov := float(IrisEoSen._value(obj, &"horizontalFovDeg", 0.0))
	IrisEoSen._assign(s, &"zoom", tan(deg_to_rad(s.profile.horizontal_fov()) * 0.5) / tan(deg_to_rad(clampf(hfov, 0.01, 170.0)) * 0.5)
			if hfov > 0.0 and s.profile != null else 1.0)
	IrisEoSen._assign(s, &"turbulence", float(IrisEoSen._value(obj, &"turbulence", 0.0)))
	var stages: Variant = IrisEoSen._value(obj, &"stages")
	for stage in STAGE_FIELDS:
		var on: bool = stage != "symbology"
		if stages is Dictionary and stages.has(STAGE_FIELDS[stage]):
			on = bool(stages[STAGE_FIELDS[stage]])
		if bool(s.get_stage(stage)) != on:
			s.set_stage(stage, on)
	IrisEoSen._assign(s, &"use_profile_fov", not view_has_fov)
	IrisEoSen._assign(s, &"gain_mode", clampi(int(IrisEoSen._value(obj, &"gainMode", 0)), 0, 1))
	var gain := float(IrisEoSen._value(obj, &"manualGain", 0.0))
	IrisEoSen._assign(s, &"manual_gain", gain if gain > 0.0 else DEFAULT_GAIN)
	IrisEoSen._assign(s, &"manual_level", clampf(float(IrisEoSen._value(obj, &"manualLevel", 0.0)), 0.0, 1.0))
	IrisEoSen._assign(s, &"palette", PALETTES[clampi(int(IrisEoSen._value(obj, &"palette", 0)), 0, PALETTES.size() - 1)])
	IrisEoSen._assign(s, &"black_hot", bool(IrisEoSen._value(obj, &"blackHot", false)))
	IrisEoSen._assign(s, &"view", clampi(int(IrisEoSen._value(obj, &"display", 0)), 0, 2))
	var range_c := Vector2(float(IrisEoSen._value(obj, &"temperatureMinC", 0.0)),
			float(IrisEoSen._value(obj, &"temperatureMaxC", 0.0)))
	if range_c == Vector2.ZERO or range_c.y <= range_c.x:
		range_c = DEFAULT_TEMPERATURE_RANGE
	if s.temperature_view_range != range_c:
		s.temperature_view_range = range_c
	var visibility := float(IrisEoSen._value(obj, &"visibilityKm", 0.0))
	var old_visibility := float(s.visibility_km)
	if visibility > 0.0 and not is_equal_approx(old_visibility, visibility):
		s.visibility_km = visibility
	elif visibility <= 0.0 and not is_nan(old_visibility):
		s.visibility_km = NAN # the scene's


## iris.InfraredFeedback of the IR camera `s` on `camera` (a Dictionary for ViewFeedback.infrared).
static func feedback(s: IRSensor, camera: Camera3D) -> Dictionary:
	var st: Dictionary = s.get_status() if s.is_enabled() else {}
	var fov := s.field_of_view() if s.camera == camera else Vector2.ZERO
	var span: Vector2 = st.get("agc_span_c", Vector2.ZERO)
	# Within the ranges of ir.stl's quantities (Sen reports a value out of its range as an error)
	return {
		"status": {
			"horizontalFovDeg": clampf(fov.x, 0.0, 180.0),
			"verticalFovDeg": clampf(fov.y, 0.0, 180.0),
			"spanMinC": maxf(float(span.x), -273.15),
			"spanMaxC": maxf(float(span.y), -273.15),
			"airC": maxf(float(st.get("air_c", 0.0)), -273.15),
			"nuc": bool(st.get("nuc", false)),
			"nucCount": int(st.get("nuc_count", 0)),
			"gpuMs": maxf(float(st.get("gpu_ms", 0.0)), 0.0),
		},
	}
