extends RefCounted
## The dome of light over towns: what the air above scatters of the light that goes up from them, near and as far as 250 km, for the
## sky's shader. Rings of ground around the camera with the light of night/town_map.gd shine through air and haze that thin out with
## height (single scattering, after Garstang 1986). Worked out on a worker thread, again when the camera has moved on.

const TownMap := preload("town_map.gd")

## The picture: azimuth from north, square root of the elevation (0 .. 90 degrees).
const ACROSS := 48
const UP := 24
const RINGS := 22
const NEAREST_KM := 0.35
const FARTHEST_KM := 250.0
## Luminance (cd/m2) of ground that shines 1 nW/cm2/sr in the satellite's band, for the light of street lamps.
const CD_PER_UNIT := 3.0e-3
const RAYLEIGH := 0.0116 # 1/km at 550 nm, on the ground
const RAYLEIGH_HEIGHT := 8.0
const HAZE_HEIGHT := 1.4
const EARTH := 6371.0
const STEPS := [0.15, 0.45, 0.9, 1.6, 2.6, 4.0, 6.0, 9.0, 13.0, 19.0, 28.0, 42.0, 65.0, 100.0, 150.0]

var texture: ImageTexture
## Luminance where the sky is brightest, straight up (cd/m2), and that of the ground around the camera (nW/cm2/sr): for tests and for the light on clouds and fog.
var brightest := 0.0
var zenith := 0.0
var here := 0.0

var _map: TownMap
var _task := -1
var _result := []
var _for := [] # latitude, longitude, height (km), haze it was worked out for


## Every frame. True when there is something to show.
func update(map: TownMap, latitude: float, longitude: float, height_km: float, haze: float) -> bool:
	if _task >= 0 and WorkerThreadPool.is_task_completed(_task):
		finish()
	var h := clampf(height_km, 0.0, 30.0)
	var fog := clampf(haze, 0.02, 0.4)
	var moved := _for.is_empty() or TownMap.distance_km(_for[0], _for[1], latitude, longitude) > 1.5 + h * 0.2 or absf(_for[2] - h) > 0.1 + h * 0.15 or absf(log(_for[3] / fog)) > 0.15
	if moved and _task < 0:
		_for = [latitude, longitude, h, fog]
		_map = map
		_task = WorkerThreadPool.add_task(_work.bind(latitude, longitude, h, fog), false, "Light of towns in the sky")
	return texture != null


## Waits for the work at hand.
func finish() -> void:
	if _task < 0:
		return
	WorkerThreadPool.wait_for_task_completion(_task)
	_task = -1
	var image: Image = _result[0]
	zenith = _result[1]
	here = _result[2]
	brightest = _result[3]
	if texture == null:
		texture = ImageTexture.create_from_image(image)
	else:
		texture.update(image)


func _work(latitude: float, longitude: float, height: float, haze: float) -> void:
	_result = compute(_map.light_at, latitude, longitude, height, haze)


## [Image (RF: cd/m2), straight up, light of the ground here, brightest]. light: Callable(latitude, longitude) -> nW/cm2/sr. height: km.
static func compute(light: Callable, latitude: float, longitude: float, height: float, haze: float) -> Array:
	var ratio := pow(FARTHEST_KM / NEAREST_KM, 1.0 / (RINGS - 1))
	# Light that leaves each piece of a ring: cd / 1e6 (km2 of it, cd/m2)
	var sources := []
	var radii := PackedFloat64Array()
	var around := 0.0
	for r in RINGS:
		var from := 0.0 if r == 0 else NEAREST_KM * pow(ratio, r - 1)
		var to := NEAREST_KM * pow(ratio, r)
		var area := PI * (to * to - from * from) / ACROSS
		radii.append(sqrt(0.5 * (from * from + to * to)))
		var ring := PackedFloat64Array()
		for a in ACROSS:
			var sum := 0.0
			for i in 4:
				for j in 4:
					var angle := (a + (i + 0.5) / 4.0 - 0.5) * TAU / ACROSS
					var d := lerpf(from, to, (j + 0.5) / 4.0)
					sum += light.call(latitude + cos(angle) * d / 111.2, longitude + sin(angle) * d / (111.2 * maxf(cos(deg_to_rad(latitude)), 0.05)))
			ring.append(sum / 16.0 * area * CD_PER_UNIT)
			if to < 2.0:
				around = maxf(around, sum / 16.0)
		sources.append(ring)
	var out := PackedFloat32Array()
	out.resize(ACROSS * UP)
	for v in UP:
		var up := pow((v + 0.5) / UP, 2.0) * PI * 0.5
		var su := sin(up)
		var cu := cos(up)
		# What one source at (ring, angle from the view) gives this direction: the same for every azimuth
		for r in RINGS:
			var strength: PackedFloat64Array = sources[r]
			if strength.count(0.0) == ACROSS:
				continue
			var kernel := PackedFloat64Array()
			for a in ACROSS / 2 + 1:
				kernel.append(_seen(radii[r], a * TAU / ACROSS, su, cu, height, haze))
			for a in ACROSS:
				if strength[a] <= 0.0:
					continue
				for view in ACROSS:
					var turn := absi(view - a)
					out[v * ACROSS + view] += strength[a] * kernel[mini(turn, ACROSS - turn)]
	var top := 0.0
	for view in ACROSS:
		top += out[(UP - 1) * ACROSS + view] / ACROSS
	var most := 0.0
	for value in out:
		most = maxf(most, value)
	return [Image.create_from_data(ACROSS, UP, false, Image.FORMAT_RF, out.to_byte_array()), top, around, most]


## Luminance (cd/m2 per 1e6 cd of a source) that the air along a view shows. The source is `distance` km away on the ground, `turn` beside the view.
static func _seen(distance: float, turn: float, su: float, cu: float, height: float, haze: float) -> float:
	var sx := distance * cos(turn)
	var sy := distance * sin(turn)
	var sz := -distance * distance / (2.0 * EARTH)
	var sum := 0.0
	var before := 0.0
	var depth := 0.0 # optical depth from the eye
	for s: float in STEPS:
		var ds := (s - before) * 1.25
		before = s
		var x := cu * s
		var z := height + su * s
		var h := z + x * x / (2.0 * EARTH)
		if h > 40.0:
			break
		var scatter_r := RAYLEIGH * exp(-h / RAYLEIGH_HEIGHT)
		var scatter_m := haze * exp(-h / HAZE_HEIGHT)
		depth += (scatter_r + scatter_m) * ds
		var dx := x - sx
		var dz := z - sz
		var flat2 := dx * dx + sy * sy
		var d2 := flat2 + dz * dz + 0.02
		var d := sqrt(d2)
		# Elevation at the source, whose ground is tilted against the eye's
		var rise := (dz - flat2 / (2.0 * EARTH) - (x * sx - sx * sx - sy * sy) / EARTH) / d
		if rise <= 0.0:
			continue
		# Light mostly goes up; low above the ground buildings are in its way
		var towards := (0.25 + 0.75 * rise) * smoothstep(0.0, 0.10, rise)
		var low := maxf(h, 0.05)
		var path := d * (RAYLEIGH * RAYLEIGH_HEIGHT * (1.0 - exp(-low / RAYLEIGH_HEIGHT)) + haze * HAZE_HEIGHT * (1.0 - exp(-low / HAZE_HEIGHT))) / low
		var c := (dx * cu + dz * su) / d # from the source to the air, against the view: 1 = away from the eye
		var back := -c
		var phase_r := 0.0596831 * (1.0 + back * back)
		var phase_m := 0.0795775 * 0.51 / pow(1.49 - 1.4 * back, 1.5)
		sum += (scatter_r * phase_r + scatter_m * phase_m) * ds * towards / d2 * exp(-path - depth)
	return sum
