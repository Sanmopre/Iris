@tool
class_name EOProfile
extends Resource
## A real (or generic) EO camera: sensor, lens, glare, electronics and video output. Loaded from a JSON file
## (`EOProfile.load_file("x.json")`) or saved as a resource (.tres). JSON keys are the property names below; they
## may be grouped in sections ({"sensor": {...}, "optics": {...}}): sections are only for reading, any key that
## names a property sets it, wherever it is. Unknown keys are reported as warnings.
##
## Units: lengths of the image in SENSOR pixels (the effect scales them when it renders at another resolution),
## the field of view from the focal length and the sensor size, light in electrons. Values that change with the
## zoom have a wide (shortest focal length) and a tele value; in between they follow log(focal length).

## Name shown to users and used to choose the profile (EOSensor.profile_name).
@export var profile_name := "Generic EO"
@export_multiline var description := ""

@export_group("Sensor")
@export var sensor_width_px := 1920
@export var sensor_height_px := 1080
## Pixel size (micrometres): with the resolution it gives the sensor size, hence the field of view.
@export var pixel_pitch_um := 2.9
## Monochrome sensor: one value per pixel from `spectral_weights`.
@export var mono := false
## Relative response to the scene's R, G, B (mono sensors; normalised to sum 1). A VIS-NIR sensor weighs red more.
@export var spectral_weights := Vector3(0.2126, 0.7152, 0.0722)
## Colour sensors: a Bayer mosaic (RGGB) demosaiced again by the ISP (slight false colour on fine detail).
@export var bayer := true
@export_range(8, 16) var adc_bits := 12
@export_range(0.05, 1.0) var quantum_efficiency := 0.6
## Full-well capacity (electrons): the signal clips here.
@export var full_well_e := 10500.0
@export var read_noise_e := 2.5
## Dark current (electrons per second) at the operating temperature.
@export var dark_current_e_s := 8.0
## Photo-response non-uniformity: static gain variation between pixels (fraction, 1 sigma).
@export var prnu := 0.006
## Dark-signal non-uniformity: static offset variation between pixels (electrons, 1 sigma).
@export var dsnu_e := 1.0
## Static column offsets (electrons, 1 sigma): the vertical stripes of CMOS sensors.
@export var column_fpn_e := 0.6
@export var dead_pixel_fraction := 0.00002
@export var hot_pixel_fraction := 0.00005
## Dark current of a hot pixel (electrons per second).
@export var hot_pixel_dark_e_s := 20000.0
## Seed of the fixed pattern and the defective pixels (static for a camera).
@export var defect_seed := 1
## CCD vertical smear: the column's light leaking into the transfer registers, relative to the image at a 1/50 s
## exposure (interline CCDs: 1e-5 to 1e-3; 0 = none, CMOS). Bright lights draw a vertical streak.
@export var smear := 0.0
## Blooming: how far charge from saturated pixels spills into their neighbours (0 = none).
@export_range(0.0, 2.0) var blooming := 0.3
## 1 = spills only along the columns (CCD), 0 = in every direction (CMOS anti-blooming drains).
@export_range(0.0, 1.0) var blooming_vertical := 0.3

@export_group("Optics")
@export var focal_length_min_mm := 4.4
@export var focal_length_max_mm := 132.0
@export var f_number_wide := 1.6
@export var f_number_tele := 4.7
@export_range(0.1, 1.0) var lens_transmission := 0.85
## Aperture blades: an even count gives that many diffraction spikes, an odd count twice as many.
@export_range(0, 18) var aperture_blades := 7
@export var blade_rotation_deg := 0.0
## Gaussian blur standing in for the lens PSF / MTF (sensor pixels, 1 sigma).
@export var psf_sigma_wide_px := 0.55
@export var psf_sigma_tele_px := 0.9
## Brown-Conrady radial distortion (radius normalised to the half diagonal): k1 < 0 barrel, > 0 pincushion.
@export var distortion_k1_wide := -0.06
@export var distortion_k1_tele := 0.01
@export var distortion_k2 := 0.01
## Light lost in the corners (fraction).
@export_range(0.0, 1.0) var vignetting_wide := 0.35
@export_range(0.0, 1.0) var vignetting_tele := 0.15
## Lateral chromatic aberration: red / blue offset in the corners (sensor pixels). Colour sensors only.
@export var chromatic_aberration_px := 0.8

@export_group("Glare")
## Veiling glare (stray light): fraction of the sun's irradiance added as a veil when the sun is on the axis.
@export var veiling_glare := 0.05
## Angle from the axis (degrees) at which the veil has halved.
@export var veil_angle_deg := 10.0
## The lens hood: no stray light from further off the axis (degrees).
@export var hood_angle_deg := 40.0
## How much stronger the veil is on the sun's side of the image (0 = uniform).
@export_range(0.0, 1.0) var veil_gradient := 0.6
## Fraction of all light spread into the wide wings of the PSF (energy-conserving bloom of every bright area).
@export_range(0.0, 0.5) var bloom := 0.03
## Fraction of the sun's light in the halo around it, and the halo's radius (sensor pixels).
@export var halo := 0.001
@export var halo_radius_px := 40.0
## Diffraction spikes: strength (fraction of the sun's light per pixel of spike), length and width (sensor pixels).
@export var starburst := 3.0e-7
@export var starburst_length_px := 300.0
@export var starburst_width_px := 1.2
## Lens-flare ghosts along the line from the sun through the centre: position (-1 = mirrored through the
## centre, 1 = on the sun), size (fraction of the image height), intensity (fraction of the sun's light), tint.
@export var ghosts: Array[Dictionary] = [
	{"position": -0.35, "size": 0.035, "intensity": 6.0e-5, "tint": [0.6, 0.9, 1.0]},
	{"position": -0.7, "size": 0.08, "intensity": 1.2e-4, "tint": [1.0, 0.85, 0.5]},
	{"position": -1.15, "size": 0.05, "intensity": 8.0e-5, "tint": [0.7, 1.0, 0.7]},
	{"position": 0.45, "size": 0.02, "intensity": 3.0e-5, "tint": [1.0, 0.6, 0.9]},
	{"position": -1.6, "size": 0.14, "intensity": 2.0e-4, "tint": [0.8, 0.8, 1.0]},
]
## Starburst, ghosts and blooming of other very bright areas of the image (glints on water, glass, metal),
## relative to the sun's.
@export_range(0.0, 1.0) var other_sources := 0.3
## Level (fraction of full scale) above which other bright areas flare.
@export var bright_threshold := 0.95
## Weight of the sun's own disk drawn by the effect where the sky is visible (0 = only the scene's sun).
@export_range(0.0, 1.0) var sun_disk := 1.0

@export_group("Exposure and electronics")
## 0 auto (shutter, then gain, follow the scene: AGC), 1 manual.
@export_enum("Auto", "Manual") var gain_mode := 0
@export var shutter_min_s := 0.00001
@export var shutter_max_s := 0.0333
@export var gain_max_db := 36.0
## Auto iris: the AGC closes the iris down to this f-number when the shortest exposure is still too bright
## (0 = fixed iris).
@export var auto_iris_max_f_number := 0.0
@export var manual_shutter_s := 0.002
@export var manual_gain_db := 0.0
## Mean video level (0..1) the AGC aims for.
@export_range(0.05, 0.9) var agc_target := 0.38
## Time (s) the AGC takes to follow a change of brightness (63 %).
@export var agc_response_s := 0.7

@export_group("Video")
## Output gamma (BT.709 is about 0.45).
@export var gamma := 0.45
## Highlight knee: above this linear level the slope drops to `knee_slope`.
@export var knee_point := 0.85
@export var knee_slope := 0.25
## Pedestal: video level of black.
@export var black_level := 0.03
@export var saturation := 1.0
## Contrast S-curve on the video (about mid-grey; 0 = none, 0.3 punchy, 0.6 hard): the camera's "picture style".
@export_range(0.0, 1.0) var contrast := 0.0
## Unsharp masking (amount, radius in sensor pixels): real cameras sharpen, with halos at edges.
@export var sharpening := 0.6
@export var sharpening_radius_px := 1.2
## Noise in the colours (of full scale, 1 sigma), in blots a few pixels wide.
@export var chroma_noise := 0.0
## Quality of the encoder when it has no bitrate: 0 none, 1 coarse blocks.
@export_range(0.0, 1.0) var compression := 0.15
## Bitrate of the encoder (Mbit/s); 0: a fixed quality (`compression`).
@export var bitrate_mbps := 0.0
## Frames from one complete one to the next.
@export var gop := 15
## 0: blocks show (MPEG-2), 1: their edges are smoothed (H.264).
@export_range(0.0, 1.0) var deblocking := 1.0
## An analogue line: its bandwidth as a blur along it (pixels, 1 sigma; 0: none), echo after edges, lines that start late (pixels), noise.
@export var line_blur_px := 0.0
@export var line_ringing := 0.0
@export var line_jitter_px := 0.0
@export var line_noise := 0.0
@export var interlaced := false
@export_range(6, 12) var output_bits := 8
## "readout": the camera's settings; "turret": what a crew sees (SensorTurretSymbols).
@export var symbols := "readout"

@export_group("Atmosphere")
## Meteorological visibility (km): extinction beta = 3.912 / visibility.
@export var visibility_km := 30.0
## Brightness of the haze (path radiance) relative to the sunlight.
@export var haze_brightness := 1.0
## Haze scale height (m): denser near the ground, thinner up high. 0 = uniform.
@export var haze_scale_height_m := 1500.0
@export var haze_tint := Color(0.82, 0.9, 1.0)
## Turbulence (heat shimmer) strength: 0 none, 1 a hot day over land.
@export_range(0.0, 3.0) var turbulence := 0.3

const _MAX_GHOSTS := 8


## Sensor size (mm).
func sensor_size_mm() -> Vector2:
	return Vector2(sensor_width_px, sensor_height_px) * pixel_pitch_um * 0.001


## 0 at the shortest focal length, 1 at the longest (log scale).
func zoom_fraction(focal_mm: float) -> float:
	if focal_length_max_mm <= focal_length_min_mm:
		return 0.0
	return clampf(log(focal_mm / focal_length_min_mm) / log(focal_length_max_mm / focal_length_min_mm), 0.0, 1.0)


func f_number_at(focal_mm: float) -> float:
	return lerpf(f_number_wide, f_number_tele, zoom_fraction(focal_mm))


## Field of view (degrees) across the sensor's width (x) and height (y) at a focal length.
func fov_deg(focal_mm: float) -> Vector2:
	var s := sensor_size_mm()
	return Vector2(rad_to_deg(2.0 * atan(s.x / (2.0 * focal_mm))), rad_to_deg(2.0 * atan(s.y / (2.0 * focal_mm))))


## Focal length (mm) for a horizontal field of view (degrees).
func focal_for_hfov(hfov_deg: float) -> float:
	return sensor_size_mm().x / (2.0 * tan(deg_to_rad(clampf(hfov_deg, 0.01, 179.0)) * 0.5))


## What SensorVideo makes of the picture.
func out() -> Dictionary:
	return {
		"bitrate_mbps": bitrate_mbps, "quantiser": 2.0 + 30.0 * compression if compression > 0.0 else 0.0, "gop": gop, "deblocking": deblocking,
		"line_blur_px": line_blur_px, "line_ringing": line_ringing, "line_jitter_px": line_jitter_px, "line_noise": line_noise,
	}


func to_dict() -> Dictionary:
	var out := {}
	for p in get_property_list():
		if p.usage & PROPERTY_USAGE_SCRIPT_VARIABLE and p.usage & PROPERTY_USAGE_STORAGE:
			var v = get(p.name)
			if v is Vector3:
				v = [v.x, v.y, v.z]
			elif v is Color:
				v = [v.r, v.g, v.b]
			elif v is Array:
				v = v.duplicate(true)
			out[p.name] = v
	return out


## Sets the properties named in `data` (nested sections allowed). Returns the warnings (unknown keys, bad values).
func apply_dict(data: Dictionary) -> PackedStringArray:
	var warnings := PackedStringArray()
	var types := {}
	for p in get_property_list():
		if p.usage & PROPERTY_USAGE_SCRIPT_VARIABLE:
			types[p.name] = p.type
	_apply(data, types, warnings)
	if ghosts.size() > _MAX_GHOSTS:
		warnings.append("only the first %d ghosts are used" % _MAX_GHOSTS)
	return warnings


func _apply(data: Dictionary, types: Dictionary, warnings: PackedStringArray) -> void:
	for key in data:
		var value = data[key]
		var k := str(key)
		if k == "name":
			k = "profile_name"
		if not types.has(k):
			if value is Dictionary:
				_apply(value, types, warnings) # a section
			else:
				warnings.append("unknown key '%s'" % k)
			continue
		match types[k]:
			TYPE_VECTOR3:
				if value is Array and value.size() >= 3:
					set(k, Vector3(float(value[0]), float(value[1]), float(value[2])))
				else:
					warnings.append("'%s' needs [x, y, z]" % k)
			TYPE_COLOR:
				if value is Array and value.size() >= 3:
					set(k, Color(float(value[0]), float(value[1]), float(value[2])))
				elif value is String:
					set(k, Color(value))
				else:
					warnings.append("'%s' needs [r, g, b]" % k)
			TYPE_ARRAY:
				if value is Array:
					var list: Array[Dictionary] = []
					for g in value:
						if g is Dictionary:
							list.append(g)
					set(k, list)
				else:
					warnings.append("'%s' needs a list" % k)
			TYPE_INT:
				if k == "gain_mode" and value is String:
					set(k, 1 if value.to_lower() == "manual" else 0)
				else:
					set(k, int(value))
			TYPE_FLOAT:
				set(k, float(value))
			TYPE_BOOL:
				set(k, bool(value))
			_:
				set(k, value)


## Loads a profile from a .json, .tres or .res file. Null (with an error) if it cannot be read.
static func load_file(path: String) -> EOProfile:
	if path.get_extension().to_lower() == "json":
		var text := FileAccess.get_file_as_string(path)
		if text.is_empty():
			push_error("EOProfile: cannot read %s" % path)
			return null
		var json := JSON.new()
		if json.parse(text) != OK or not json.data is Dictionary:
			push_error("EOProfile: %s is not a JSON object (line %d: %s)" % [path, json.get_error_line(), json.get_error_message()])
			return null
		var profile := EOProfile.new()
		profile.resource_path = "" # not cached under the json path
		for w in profile.apply_dict(json.data):
			push_warning("EOProfile %s: %s" % [path.get_file(), w])
		return profile
	var res := ResourceLoader.load(path)
	if not res is EOProfile:
		push_error("EOProfile: %s is not an EOProfile" % path)
		return null
	return res


func save_json(path: String) -> Error:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(JSON.stringify(to_dict(), "  "))
	return OK


## Profiles in folders: {name: path}, json and tres/res files, the first of each name kept.
static func scan(dirs: PackedStringArray) -> Dictionary:
	var out := {}
	for dir in dirs:
		var d := DirAccess.open(dir)
		if d == null:
			continue
		var files := d.get_files()
		files.sort()
		for f in files:
			var ext := f.get_extension().to_lower()
			if ext.ends_with(".remap"):
				ext = f.get_basename().get_extension().to_lower()
				f = f.get_basename()
			if not ext in ["json", "tres", "res"]:
				continue
			var path := dir.path_join(f)
			var p := load_file(path)
			if p != null and not out.has(p.profile_name):
				out[p.profile_name] = path
	return out
