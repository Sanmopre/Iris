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
## Where the automatic control puts the mean of the picture at least, and at most 1 minus it (0: wherever the span puts it)
var agc_middle := 0.0
var agc_detail_gain := 0.8
## Width of what the detail enhancement takes for background (sensor pixels): wide ones leave halos around hot and cold things.
var agc_detail_px := 2.5
## Share of the local contrast (every part of the picture has its own grey levels), and how steep it may get.
var agc_local_share := 0.0
var agc_local_limit := 3.0
## Time the detector collects light for a frame (ms): moving pictures smear. Bolometers have their time constant instead.
var integration_ms := 0.0
## Diameter of the lens (mm), for diffraction and turbulence; 0: focal length over f-number, at every zoom.
var aperture_mm := 0.0
## Horizontal fields of view (degrees) of a turret that has a few instead of a continuous zoom, the widest first.
var fields_deg := PackedFloat32Array()
## The cold detector's reflection in the lenses, in the middle of the picture (mK).
var narcissus_mk := 0.0
## Two fields, one line apart, as analogue video has them.
var interlaced := false
## What the encoder and the line make of the picture (SensorVideo.SETTINGS).
var video := {}
## "reticle" or "turret": what the symbology draws.
var symbols := "reticle"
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
			"dead_pixel_fraction", "nuc_interval_s", "nuc_duration_s", "integration_ms", "aperture_mm", "narcissus_mk"]:
		if d.has(key):
			p.set(key, float(d[key]))
	p.adc_bits = int(d.get("adc_bits", p.adc_bits))
	var sr: Array = d.get("scene_range_c", [p.scene_range_c.x, p.scene_range_c.y])
	p.scene_range_c = Vector2(float(sr[0]), float(sr[1]))
	var agc: Dictionary = d.get("agc", {})
	p.agc_plateau = float(agc.get("plateau", p.agc_plateau))
	p.agc_histogram_share = float(agc.get("histogram_share", p.agc_histogram_share))
	p.agc_damping = float(agc.get("damping", p.agc_damping))
	p.agc_middle = float(agc.get("middle", p.agc_middle))
	p.agc_detail_gain = float(agc.get("detail_gain", p.agc_detail_gain))
	p.agc_detail_px = float(agc.get("detail_px", p.agc_detail_px))
	p.agc_local_share = float(agc.get("local_share", p.agc_local_share))
	p.agc_local_limit = float(agc.get("local_limit", p.agc_local_limit))
	for field in d.get("fields_deg", []):
		p.fields_deg.append(float(field))
	p.interlaced = bool(d.get("interlaced", p.interlaced))
	p.video = d.get("video", {})
	p.symbols = str(d.get("symbols", p.symbols))
	p.palette = str(d.get("palette", p.palette))
	return p


func is_mwir() -> bool:
	return band_um.y < 6.0


## Largest zoom: to the narrowest field of a turret; else the field of view down to 1 degree.
func max_zoom() -> float:
	var narrowest := tan(deg_to_rad(0.5))
	if not fields_deg.is_empty():
		narrowest = tan(deg_to_rad(fields_deg[-1]) * 0.5) * resolution.y / resolution.x
	return maxf(tan(deg_to_rad(vertical_fov()) * 0.5) / narrowest, 1.0)


## Vertical field of view (degrees) at a zoom (1: the widest). A turret with fields has the one that is nearest.
func vertical_fov_at(zoom: float) -> float:
	var t := tan(deg_to_rad(vertical_fov()) * 0.5) / maxf(zoom, 1.0)
	if not fields_deg.is_empty():
		var best := INF
		var wanted := t
		for field in fields_deg:
			var t_field := tan(deg_to_rad(field) * 0.5) * resolution.y / resolution.x
			if absf(log(t_field / wanted)) < best:
				best = absf(log(t_field / wanted))
				t = t_field
	return rad_to_deg(2.0 * atan(t))


## Vertical field of view (degrees) of the focal plane behind the lens; of a turret with fields, the widest.
func vertical_fov() -> float:
	if not fields_deg.is_empty():
		return rad_to_deg(2.0 * atan(tan(deg_to_rad(fields_deg[0]) * 0.5) * resolution.y / resolution.x))
	return rad_to_deg(2.0 * atan(resolution.y * pixel_pitch_um * 1e-3 * 0.5 / focal_length_mm))


func horizontal_fov() -> float:
	if not fields_deg.is_empty():
		return fields_deg[0]
	return rad_to_deg(2.0 * atan(resolution.x * pixel_pitch_um * 1e-3 * 0.5 / focal_length_mm))


## Instantaneous field of view of a pixel, milliradians.
func ifov_mrad() -> float:
	return pixel_pitch_um / focal_length_mm


## Focal length (mm) that gives a vertical field of view (degrees).
func focal_for(vertical: float) -> float:
	return resolution.y * pixel_pitch_um * 1e-3 * 0.5 / tan(deg_to_rad(maxf(vertical, 1e-3)) * 0.5)


## Diameter of the entrance (m) at a focal length (mm).
func aperture_m(focal_mm: float) -> float:
	var open := focal_mm / maxf(f_number, 0.1)
	return 1e-3 * (minf(open, aperture_mm) if aperture_mm > 0.0 else open)


## Gaussian width (sensor pixels) of the optics at a vertical field of view (degrees; 0: the widest): diffraction (Airy core ~0.42
## lambda / aperture), aberrations, and the area of a pixel.
func psf_sigma_px(vertical := 0.0) -> float:
	var lam := 0.5 * (band_um.x + band_um.y)
	var focal := focal_for(vertical if vertical > 0.0 else vertical_fov())
	var diffraction := 0.42 * lam * (focal * 1e-3 / aperture_m(focal)) / pixel_pitch_um
	return sqrt(diffraction * diffraction + aberration_px * aberration_px + 0.083)
