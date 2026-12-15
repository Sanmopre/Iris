class_name IRProfile
extends RefCounted
## A thermal camera: band, focal plane, optics, detector and processing (a JSON file of profiles/; see
## lwir_uncooled_640.json for every key).

const PALETTES := ["white_hot", "ironbow", "rainbow", "green"]

var name := "default"
var description := ""
var path := ""
var band_um := Vector2(8.0, 12.0)
var resolution := Vector2i(640, 512)
var pixel_pitch_um := 12.0
var focal_length_mm := 25.0
var f_number := 1.0
var aberration_px := 0.25
var netd_mk := 40.0
var time_constant_ms := 10.0
var frame_rate_hz := 30.0
var fpn_offset_mk := 60.0
var fpn_gain := 0.008
var drift_mk_per_min := 40.0
var column_noise_mk := 12.0
var dead_pixel_fraction := 0.00002
var nuc_interval_s := 180.0
var nuc_duration_s := 0.5
var adc_bits := 14
var scene_range_c := Vector2(-40.0, 150.0)
var agc_plateau := 0.006
var agc_histogram_share := 0.5
var agc_damping := 0.08
var agc_detail_gain := 0.8
var palette := "white_hot"


static func from_file(file: String) -> IRProfile:
	var text := FileAccess.get_file_as_string(file)
	var d = JSON.parse_string(text)
	if not d is Dictionary:
		push_warning("IRProfile: %s is not a JSON object" % file)
		return null
	var p := from_dict(d)
	p.path = file
	if p.name == "default":
		p.name = file.get_file().get_basename()
	return p


static func from_dict(d: Dictionary) -> IRProfile:
	var p := IRProfile.new()
	p.name = str(d.get("name", p.name))
	p.description = str(d.get("description", ""))
	var b: Array = d.get("band_um", [p.band_um.x, p.band_um.y])
	p.band_um = Vector2(float(b[0]), float(b[1]))
	var r: Array = d.get("resolution", [p.resolution.x, p.resolution.y])
	p.resolution = Vector2i(int(r[0]), int(r[1]))
	for key in ["pixel_pitch_um", "focal_length_mm", "f_number", "aberration_px", "netd_mk", "time_constant_ms",
			"frame_rate_hz", "fpn_offset_mk", "fpn_gain", "drift_mk_per_min", "column_noise_mk",
			"dead_pixel_fraction", "nuc_interval_s", "nuc_duration_s"]:
		if d.has(key):
			p.set(key, float(d[key]))
	p.adc_bits = int(d.get("adc_bits", p.adc_bits))
	var sr: Array = d.get("scene_range_c", [p.scene_range_c.x, p.scene_range_c.y])
	p.scene_range_c = Vector2(float(sr[0]), float(sr[1]))
	var agc: Dictionary = d.get("agc", {})
	p.agc_plateau = float(agc.get("plateau", p.agc_plateau))
	p.agc_histogram_share = float(agc.get("histogram_share", p.agc_histogram_share))
	p.agc_damping = float(agc.get("damping", p.agc_damping))
	p.agc_detail_gain = float(agc.get("detail_gain", p.agc_detail_gain))
	p.palette = str(d.get("palette", p.palette))
	return p


func is_mwir() -> bool:
	return band_um.y < 6.0


## Largest zoom: the field of view down to 1 degree (Camera3D's smallest).
func max_zoom() -> float:
	return maxf(tan(deg_to_rad(vertical_fov()) * 0.5) / tan(deg_to_rad(0.5)), 1.0)


## Vertical field of view (degrees) of the focal plane behind the lens.
func vertical_fov() -> float:
	return rad_to_deg(2.0 * atan(resolution.y * pixel_pitch_um * 1e-3 * 0.5 / focal_length_mm))


func horizontal_fov() -> float:
	return rad_to_deg(2.0 * atan(resolution.x * pixel_pitch_um * 1e-3 * 0.5 / focal_length_mm))


## Instantaneous field of view of a pixel, milliradians.
func ifov_mrad() -> float:
	return pixel_pitch_um / focal_length_mm


## Gaussian width (sensor pixels) of the optics: diffraction (Airy core ~0.42 lambda N) and aberrations.
func psf_sigma_px() -> float:
	var lam := 0.5 * (band_um.x + band_um.y)
	var diffraction := 0.42 * lam * f_number / pixel_pitch_um
	return sqrt(diffraction * diffraction + aberration_px * aberration_px)
