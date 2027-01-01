class_name IREnvironment
extends RefCounted
## The weather and the place the thermal model runs in, and the radiation physics that follows from them.
##
## Inputs (set by the host; NAN = from the climatology of the place and the date):
##   utc_unix, latitude, longitude, ground_height_m   when and where (height of the ground above sea level)
##   air_min_c, air_max_c       today's air temperature range at 2 m (the diurnal curve follows Parton and Logan)
##   dew_point_c                humidity (constant through the day)
##   wind_ms                    wind at 2 m
##   cloud_cover                0 clear .. 1 overcast; cloud_base_m above the ground
##   visibility_km              meteorological visibility (aerosols, fog)
##   rain_mm_h                  rain rate: wet surfaces (evaporation 1), rain extinction, cooled to the wet bulb
##   wetness                    water left on the surfaces after rain (0 dry .. 1 wet): they evaporate and stay cool
##   water_c, deep_ground_c     open water bulk temperature; ground temperature at 1 m (about the annual mean)
##   indoor_c                   room temperature behind walls and windows
##
## Physics (all SI, temperatures in K): solar position (NOAA), extraterrestrial irradiance, clear-sky direct and
## diffuse irradiance (Meinel; Liu and Jordan), cloud attenuation (Kasten and Czeplak), downwelling long-wave
## (Brutsaert clear sky, Bolz cloud factor), saturation humidity (Magnus), climatology of the Iberian Peninsula.

const SIGMA := 5.670374e-8
const SOLAR_CONSTANT := 1361.0

var utc_unix := 0.0
var latitude := 37.25
var longitude := -6.93
var ground_height_m := 0.0
## Of the camera (the engine's origin), over the ground.
var height_over_ground_m := 0.0
var air_min_c := NAN
var air_max_c := NAN
## Added to that range (K), for a day that is colder or warmer than usual.
var air_shift_c := 0.0
var dew_point_c := NAN
var wind_ms := 3.0
var cloud_cover := 0.0
var cloud_base_m := 1500.0
var visibility_km := 23.0
var rain_mm_h := 0.0
var wetness := 0.0
var water_c := NAN
var deep_ground_c := NAN
var indoor_c := 21.0


func duplicate_env() -> IREnvironment:
	var e := IREnvironment.new()
	for p in ["utc_unix", "latitude", "longitude", "ground_height_m", "height_over_ground_m", "air_min_c", "air_max_c", "air_shift_c", "dew_point_c", "wind_ms",
			"cloud_cover", "cloud_base_m", "visibility_km", "rain_mm_h", "wetness", "water_c", "deep_ground_c", "indoor_c"]:
		e.set(p, get(p))
	return e


## A digest of everything but the time: when it changes, the model's history no longer holds (spin up again).
## The place counts by 10 km: within that the climate is the same, and a fast aircraft would start the model anew all the time.
func climate_key() -> String:
	return "%.1f|%.1f|%.0f|%s|%s|%.1f|%s|%.1f|%.2f|%.0f|%.1f|%.1f|%.2f|%s|%s|%.1f" % [latitude, longitude, ground_height_m,
			air_min_c, air_max_c, air_shift_c, dew_point_c, wind_ms, cloud_cover, cloud_base_m, visibility_km, rain_mm_h, wetness, water_c,
			deep_ground_c, indoor_c]


# --- Time and sun ---------------------------------------------------------------------------------------------

static func day_of_year(utc: float) -> float:
	var d := Time.get_datetime_dict_from_unix_time(int(floor(utc)))
	var start := Time.get_unix_time_from_datetime_dict({"year": d.year, "month": 1, "day": 1, "hour": 0, "minute": 0, "second": 0})
	return (utc - start) / 86400.0 + 1.0


## Sun elevation and azimuth (radians; azimuth from north, clockwise) and the equation of time (minutes), NOAA.
func sun_at(utc: float) -> Vector3:
	var jd := utc / 86400.0 + 2440587.5
	var jc := (jd - 2451545.0) / 36525.0
	var l0 := fposmod(280.46646 + jc * (36000.76983 + jc * 0.0003032), 360.0)
	var m := 357.52911 + jc * (35999.05029 - 0.0001537 * jc)
	var e := 0.016708634 - jc * (0.000042037 + 0.0000001267 * jc)
	var mr := deg_to_rad(m)
	var c := sin(mr) * (1.914602 - jc * (0.004817 + 0.000014 * jc)) + sin(2 * mr) * (0.019993 - 0.000101 * jc) + sin(3 * mr) * 0.000289
	var true_long := l0 + c
	var omega := 125.04 - 1934.136 * jc
	var app_long := true_long - 0.00569 - 0.00478 * sin(deg_to_rad(omega))
	var obliq0 := 23.0 + (26.0 + ((21.448 - jc * (46.815 + jc * (0.00059 - jc * 0.001813)))) / 60.0) / 60.0
	var obliq := obliq0 + 0.00256 * cos(deg_to_rad(omega))
	var decl := asin(sin(deg_to_rad(obliq)) * sin(deg_to_rad(app_long)))
	var y := pow(tan(deg_to_rad(obliq / 2.0)), 2)
	var l0r := deg_to_rad(l0)
	var eot := 4.0 * rad_to_deg(y * sin(2 * l0r) - 2 * e * sin(mr) + 4 * e * y * sin(mr) * cos(2 * l0r)
			- 0.5 * y * y * sin(4 * l0r) - 1.25 * e * e * sin(2 * mr))
	var minutes := fposmod(utc, 86400.0) / 60.0
	var tst := fposmod(minutes + eot + 4.0 * longitude, 1440.0)
	var ha := deg_to_rad(tst / 4.0 - 180.0)
	var lat := deg_to_rad(latitude)
	var cos_zen := clampf(sin(lat) * sin(decl) + cos(lat) * cos(decl) * cos(ha), -1.0, 1.0)
	var zen := acos(cos_zen)
	var az := 0.0
	if sin(zen) > 1e-6:
		var cos_az := clampf((sin(lat) * cos_zen - sin(decl)) / (cos(lat) * sin(zen)), -1.0, 1.0)
		az = acos(cos_az)
		az = fposmod(PI + az, TAU) if ha > 0.0 else fposmod(PI - az, TAU)
	var el := PI / 2.0 - zen
	# Atmospheric refraction near the horizon (Saemundsson), small: degrees
	var el_deg := rad_to_deg(el)
	if el_deg > -1.0:
		el += deg_to_rad(1.02 / tan(deg_to_rad(el_deg + 10.3 / (el_deg + 5.11))) / 60.0)
	return Vector3(el, az, eot)


## Unit vector to the sun in a local East-North-Up frame.
func sun_enu(utc: float) -> Vector3:
	var s := sun_at(utc)
	return Vector3(cos(s.x) * sin(s.y), cos(s.x) * cos(s.y), sin(s.x))


## Local solar time of sunrise and sunset (hours) for the day of `utc`.
func day_hours(utc: float) -> Vector2:
	var doy := day_of_year(utc)
	var decl := deg_to_rad(23.44) * sin(TAU * (284.0 + doy) / 365.0)
	var lat := deg_to_rad(latitude)
	var x := clampf(-tan(lat) * tan(decl), -1.0, 1.0)
	var half := rad_to_deg(acos(x)) / 15.0
	return Vector2(12.0 - half, 12.0 + half)


func solar_hour(utc: float) -> float:
	var s := sun_at(utc)
	return fposmod(fposmod(utc, 86400.0) / 3600.0 + (s.z + 4.0 * longitude) / 60.0, 24.0)


# --- Climatology (Iberian Peninsula, from the station normals of AEMET, fitted on latitude and height) -----------

func _annual_mean_c() -> float:
	return 18.2 - 0.95 * (latitude - 37.3) - 6.0 * ground_height_m / 1000.0


func _seasonal(doy: float, lag_days: float) -> float:
	# -1 in mid-January (+ lag), +1 in mid-July
	return -cos(TAU * (doy - 15.0 - lag_days) / 365.0)


func _climate(utc: float) -> Dictionary:
	var doy := day_of_year(utc)
	var mean := _annual_mean_c()
	var amplitude := 7.5 + 0.35 * maxf(latitude - 37.3, 0.0) + 2.5 * ground_height_m / 1000.0
	var day_mean := mean + amplitude * _seasonal(doy, 12.0)
	var dtr := (9.5 + 3.5 * (_seasonal(doy, 12.0) + 1.0) * 0.5 + 2.0 * ground_height_m / 1000.0) * (1.0 - 0.6 * cloud_cover)
	var sea := 18.0 - 0.6 * (latitude - 37.3) + 3.5 * _seasonal(doy, 40.0)
	return {
		"min": day_mean - dtr * 0.5, "max": day_mean + dtr * 0.5, "dew": day_mean - dtr * 0.5 - 2.0,
		"sea": sea, "deep": mean,
	}


func air_range_c(utc: float) -> Vector2:
	var c := _climate(utc)
	return Vector2(c["min"] if is_nan(air_min_c) else air_min_c, c["max"] if is_nan(air_max_c) else air_max_c) + Vector2.ONE * air_shift_c


func dew_point_at_c(utc: float) -> float:
	if not is_nan(dew_point_c):
		return dew_point_c
	var r := air_range_c(utc)
	return minf(_climate(utc)["dew"] + air_shift_c, r.x - 0.5)


func water_bulk_k(utc: float) -> float:
	return (_climate(utc)["sea"] if is_nan(water_c) else water_c) + 273.15


func deep_ground_k(utc: float) -> float:
	return (_climate(utc)["deep"] if is_nan(deep_ground_c) else deep_ground_c) + 273.15


## Air temperature at 2 m (K): Parton and Logan (1981) diurnal curve between the day's minimum (at sunrise) and
## maximum (a = 1.86 h after the solar noon midpoint), exponential decay through the night (b = 2.2).
func air_k(utc: float) -> float:
	var r := air_range_c(utc)
	var hours := day_hours(utc)
	var h := solar_hour(utc)
	var y := hours.y - hours.x
	var a := 1.86
	var b := 2.2
	var t_set := r.x + (r.y - r.x) * sin(PI * y / (y + 2.0 * a))
	var t: float
	if h >= hours.x and h <= hours.y:
		t = r.x + (r.y - r.x) * sin(PI * (h - hours.x) / (y + 2.0 * a))
	else:
		var n := fposmod(h - hours.y, 24.0)
		var z := 24.0 - y
		t = r.x + (t_set - r.x) * exp(-b * n / z)
		t = r.x + (t - r.x) - (t_set - r.x) * exp(-b) * n / z # meets the minimum at sunrise
	if rain_mm_h > 0.0:
		t = lerpf(t, wet_bulb_k(utc, t + 273.15) - 273.15, clampf(rain_mm_h / 4.0, 0.0, 0.7))
	return t + 273.15


## Water vapour pressure (Pa) from the dew point.
func vapour_pressure_pa(utc: float) -> float:
	return saturation_pa(dew_point_at_c(utc) + 273.15)


static func saturation_pa(t_k: float) -> float:
	var t := t_k - 273.15
	return 610.94 * exp(17.625 * t / (t + 243.04))


## d(e_sat)/dT, Pa/K.
static func saturation_slope(t_k: float) -> float:
	var t := t_k - 273.15
	return saturation_pa(t_k) * 17.625 * 243.04 / pow(t + 243.04, 2)


## Specific humidity (kg/kg) of air at vapour pressure e (Pa), sea-level pressure.
static func specific_humidity(e_pa: float, p_pa := 101325.0) -> float:
	return 0.622 * e_pa / (p_pa - 0.378 * e_pa)


func relative_humidity(utc: float) -> float:
	return clampf(vapour_pressure_pa(utc) / saturation_pa(air_k(utc)), 0.0, 1.0)


## Absolute humidity at the ground, g/m3.
func absolute_humidity(utc: float) -> float:
	return vapour_pressure_pa(utc) / (461.5 * air_k(utc)) * 1000.0


## Precipitable water, mm (water vapour scale height ~2 km).
func precipitable_water_mm(utc: float) -> float:
	return absolute_humidity(utc) * 2.0


func wet_bulb_k(utc: float, t_k: float) -> float:
	var rh := clampf(vapour_pressure_pa(utc) / saturation_pa(t_k), 0.01, 1.0) * 100.0
	var t := t_k - 273.15
	# Stull (2011)
	var tw := t * atan(0.151977 * sqrt(rh + 8.313659)) + atan(t + rh) - atan(rh - 1.676331) \
			+ 0.00391838 * pow(rh, 1.5) * atan(0.023101 * rh) - 4.686035
	return tw + 273.15


# --- Radiation --------------------------------------------------------------------------------------------------

## Direct normal and diffuse horizontal irradiance (W/m2) and the sun elevation: Vector3(dni, dhi, elevation).
func irradiance(utc: float) -> Vector3:
	var s := sun_at(utc)
	var el := s.x
	if el <= 0.0:
		return Vector3(0.0, 0.0, el)
	var doy := day_of_year(utc)
	var g0 := SOLAR_CONSTANT * (1.0 + 0.033 * cos(TAU * doy / 365.0))
	var el_deg := rad_to_deg(el)
	var air_mass := 1.0 / (sin(el) + 0.50572 * pow(el_deg + 6.07995, -1.6364))
	air_mass *= exp(-ground_height_m / 8434.0)
	var dni := g0 * pow(0.7, pow(air_mass, 0.678))
	# Aerosols beyond a clear day's (visibility under ~23 km)
	var extra := maxf(3.912 / maxf(visibility_km, 0.05) - 0.17, 0.0)
	dni *= exp(-0.25 * extra * air_mass)
	var kb := dni / g0
	var dhi := g0 * sin(el) * maxf(0.271 - 0.294 * kb, 0.02)
	# Clouds: global horizontal (Kasten and Czeplak), the beam goes first
	var c := clampf(cloud_cover, 0.0, 1.0)
	var ghi_clear := dni * sin(el) + dhi
	var ghi := ghi_clear * (1.0 - 0.75 * pow(c, 3.4))
	dni *= pow(1.0 - c, 1.6)
	dhi = maxf(ghi - dni * sin(el), 0.0)
	return Vector3(dni, dhi, el)


## Downwelling long-wave irradiance on a horizontal surface (W/m2): Brutsaert clear sky with Bolz's cloud factor.
func sky_longwave(utc: float) -> float:
	var t := air_k(utc)
	var e_hpa := vapour_pressure_pa(utc) / 100.0
	var eps := 1.24 * pow(e_hpa / t, 1.0 / 7.0)
	eps = minf(eps * (1.0 + 0.22 * pow(cloud_cover, 2.0)), 1.0)
	if rain_mm_h > 0.0:
		eps = maxf(eps, 0.97)
	return eps * SIGMA * pow(t, 4.0)


## Cloud base temperature (K): the air cooled with the moist lapse rate up to the base.
func cloud_base_k(utc: float) -> float:
	return air_k(utc) - 0.0065 * cloud_base_m


## Everything the thermal model needs at one instant, as a packed array (see IRThermalModel.FORCING).
func forcing(utc: float) -> PackedFloat64Array:
	var irr := irradiance(utc)
	var s := sun_at(utc)
	var t_air := air_k(utc)
	var e := vapour_pressure_pa(utc)
	return PackedFloat64Array([
		irr.x, irr.y, s.x, s.y, t_air, sky_longwave(utc), specific_humidity(e), wind_ms, rain_mm_h,
		indoor_c + 273.15, deep_ground_k(utc), water_bulk_k(utc), wet_bulb_k(utc, t_air), wetness,
	])
