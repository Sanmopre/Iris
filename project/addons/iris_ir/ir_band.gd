class_name IRBand
extends RefCounted
## Radiometry of a spectral band (CPU side; the shaders carry the same functions): Planck in-band radiance, its
## derivative (to turn NETD into radiance), the solar irradiance in the band, the sky's zenith emissivity and the
## extinction of the air (water vapour continuum and lines, CO2, aerosols after Kim et al., rain).

const C1 := 1.191042e8 # W um^4 / (m2 sr): 2 h c^2
const C2 := 14387.77   # um K: h c / k
const STEPS := 24

## Band edges, micrometres.
var lo_um := 8.0
var hi_um := 12.0


func _init(lo := 8.0, hi := 12.0) -> void:
	lo_um = lo
	hi_um = hi


func is_mwir() -> bool:
	return hi_um < 6.0


func centre_um() -> float:
	return 0.5 * (lo_um + hi_um)


## In-band radiance of a black body at t (K), W/(m2 sr).
func radiance(t: float) -> float:
	var sum := 0.0
	var dl := (hi_um - lo_um) / STEPS
	for i in STEPS:
		var l := lo_um + (i + 0.5) * dl
		var x := C2 / (l * maxf(t, 1.0))
		if x < 80.0:
			sum += C1 / (pow(l, 5.0) * (exp(x) - 1.0))
	return sum * dl


## d(radiance)/dT at t, W/(m2 sr K).
func slope(t: float) -> float:
	return (radiance(t + 0.5) - radiance(t - 0.5))


## Temperature of a black body with this in-band radiance (K), by Newton steps.
func temperature(l: float) -> float:
	var t := 300.0
	for _i in 12:
		var f := radiance(t) - l
		t -= f / maxf(slope(t), 1e-9)
		t = clampf(t, 50.0, 4000.0)
	return t


## Fraction of the sun's spectrum (a 5778 K black body) in the band.
func solar_fraction() -> float:
	return radiance(5778.0) * PI / (5.670374e-8 * pow(5778.0, 4.0))


## Solar irradiance in the band at the ground for a broadband direct normal irradiance (W/m2): the infrared
## part of the beam is attenuated less than the visible one, which DNI's broadband attenuation is mostly about.
func solar_band_irradiance(dni: float) -> float:
	var top := solar_fraction() * 1361.0
	return top * clampf(dni / 1000.0, 0.0, 1.2) * (0.85 if is_mwir() else 0.9)


## Emissivity of the clear sky at the zenith in the band, from the precipitable water (mm).
func zenith_emissivity(pw_mm: float) -> float:
	if is_mwir():
		# CO2 at 4.2-4.4 um is opaque (about 15 % of the band), water lines above 4.7 um
		return clampf(0.24 + 0.22 * (1.0 - exp(-0.06 * pw_mm)), 0.0, 1.0)
	# The 8-12 um window: the water vapour continuum (grows with humidity), ozone at 9.6 um
	return clampf(0.04 + 1.0 - exp(-0.017 * pw_mm), 0.0, 1.0)


## Absorption by the lines of carbon dioxide and water (per square root of a km).
func line_absorption() -> float:
	return 0.1 if is_mwir() else 0.02


## Extinction of the air (1/m) near the ground: the gases (k_gas per g/m3 of water vapour), aerosols from the
## visibility (Kim et al. 2001; fog, under 0.5 km, is grey), rain (R mm/h).
func extinction(visibility_km: float, abs_humidity: float, rain_mm_h: float) -> Vector2:
	var v := maxf(visibility_km, 0.02)
	var q: float
	if v > 50.0:
		q = 1.6
	elif v > 6.0:
		q = 1.3
	elif v > 1.0:
		q = 0.16 * v + 0.34
	elif v > 0.5:
		q = v - 0.5
	else:
		q = 0.0
	var aerosol := 3.912 / v * pow(centre_um() / 0.55, -q) # 1/km
	var rain := 0.365 * pow(maxf(rain_mm_h, 0.0), 0.63) # 1/km
	var gas := (0.016 if not is_mwir() else 0.022) * abs_humidity # 1/km, water vapour
	return Vector2((aerosol + rain) / 1000.0, gas / 1000.0)
