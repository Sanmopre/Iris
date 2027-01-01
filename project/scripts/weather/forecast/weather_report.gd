class_name WeatherReport
## Turns the numbers of a weather model over a place (GfsArchive.column) into what Iris shows: layers of clouds with their
## kinds, precipitation, fog, wind, the snow line. Only arithmetic, no nodes.

const Cloud := SenNetnMetoc.CloudTypeEnum32

## Cover (percent) from which a level belongs to a cloud.
const LEAST_COVER := 12.0
## Heights (m) between low, middle and high clouds.
const MIDDLE := 2200.0
const HIGH := 6500.0
## Rain (mm/h) that is worth showing.
const LEAST_RAIN := 0.05


## Height (m) of a pressure (hPa) in the standard atmosphere, with the day's pressure at sea level (hPa).
static func height_of(pressure: float, at_sea := 1013.25) -> float:
	return 44330.8 * (1.0 - pow(pressure / at_sea, 0.190263))


## Between two columns, 0..1.
static func blend(a: Dictionary, b: Dictionary, share: float) -> Dictionary:
	var out := {}
	for key in a:
		if key == "cover":
			var cover := PackedFloat32Array()
			for i in a.cover.size():
				cover.append(lerpf(a.cover[i], b.cover[i], share))
			out[key] = cover
		elif key == "around":
			var around := []
			for i in mini(a.around.size(), b.around.size()):
				around.append(a.around[i].lerp(b.around[i], share))
			out[key] = around
		elif is_nan(a[key]) or is_nan(b[key]):
			out[key] = a[key] if is_nan(b[key]) else b[key]
		else:
			out[key] = lerpf(a[key], b[key], share)
	return out


static func _or(value: float, otherwise: float) -> float:
	return otherwise if is_nan(value) else value


## Visibility of the air between drops and flakes, at least (m).
const THROUGH_RAIN := 3000.0


## Dictionary with wind and wind_aloft (Vector2, m/s to the east and north), temperature (Celsius), humidity (%), visibility (m), rain (mm/h),
## snows (bool), snow (m, lying), snow_line (m above the sea; -1: none), fog (m, its visibility; 0: none), sea_fog (bool), lens_clouds (0..1),
## clouds: Array of {type: CloudTypeEnum32, cover (%), base, top (m above the sea)}, the lowest first.
static func make(c: Dictionary) -> Dictionary:
	var ground := maxf(_or(c.ground, 0.0), 0.0)
	var out := {
		"wind": Vector2(_or(c.wind_east, 0.0), _or(c.wind_north, 0.0)),
		"wind_aloft": Vector2(_or(c.east_850, 0.0), _or(c.north_850, 0.0)),
		"temperature": _or(c.temperature, 288.15) - 273.15,
		"humidity": clampf(_or(c.humidity, 60.0), 1.0, 100.0),
		"visibility": _or(c.visibility, 24000.0),
		"rain": maxf(_or(c.rain, 0.0), 0.0) * 3600.0,
		"fog": 0.0, "sea_fog": false,
	}
	if out.rain < LEAST_RAIN:
		out.rain = 0.0
	out.clouds = _clouds(c, ground, out.rain)
	if out.visibility < 1000.0 and out.rain < 0.5:
		out.fog = clampf(out.visibility, 50.0, 1000.0)
		out.sea_fog = _or(c.land, 1.0) < 0.5
	if out.rain >= 0.5:
		# The model's value counts what falls, and Iris draws that by itself
		out.visibility = maxf(out.visibility, THROUGH_RAIN)
	# GFS does not see farther than 24 km: that is clear
	if out.visibility > 23000.0 or out.fog > 0.0:
		out.visibility = 0.0

	# Snow falls down to some 300 m below the height where it thaws
	var thaws := _or(c.freezing, 3000.0)
	var falls_to := maxf(thaws - 300.0, 0.0)
	out.snows = out.rain > 0.0 and (_or(c.is_snow, 0.0) >= 0.5 or falls_to <= ground)
	var deepest := 0.0
	var lowest := INF # ground of the model that is white
	var bare := -INF # and the highest one that is not
	for a in c.around:
		deepest = maxf(deepest, a.y)
		if a.y >= 0.02:
			lowest = minf(lowest, a.x)
		else:
			bare = maxf(bare, a.x)
	out.snow = maxf(_or(c.snow, 0.0), deepest * 0.6) if deepest >= 0.02 else 0.0
	out.snow_line = -1.0
	if out.snow > 0.0:
		if _or(c.snow, 0.0) < 0.02:
			# Here lies none: it begins above this ground. The model's mountains are low and smooth
			out.snow_line = maxf(ground + 250.0, lowest)
		elif bare > -INF:
			out.snow_line = maxf(minf(lowest, bare) - 100.0, 0.0)
	elif out.rain > 0.0 and not out.snows:
		out.snow_line = falls_to
	if out.rain > 0.0 and out.snow_line >= 0.0 and not out.snows:
		out.snow_line = maxf(out.snow_line, falls_to)
	if out.snows and out.snow_line < 0.0 and falls_to > 0.0 and falls_to < ground:
		out.snow_line = falls_to
	# Strong wind over the mountains, moist air here and there above them
	var aloft := Vector2(_or(c.east_500, 0.0), _or(c.north_500, 0.0)).length()
	var moist := 0.0
	for i in GfsArchive.LEVELS.size():
		if GfsArchive.LEVELS[i] >= 400 and GfsArchive.LEVELS[i] <= 700:
			moist = maxf(moist, c.cover[i])
	out.lens_clouds = clampf((aloft - 18.0) / 20.0, 0.0, 1.0) if moist > 8.0 and moist < 70.0 and out.rain == 0.0 else 0.0
	return out


static func _clouds(c: Dictionary, ground: float, rain: float) -> Array[Dictionary]:
	var at_sea := _or(c.pressure, 101325.0) / 100.0
	var found: Array[Dictionary] = []
	var open := {}
	for i in GfsArchive.LEVELS.size():
		var height := height_of(GfsArchive.LEVELS[i], at_sea)
		var cover: float = c.cover[i]
		if height < ground - 50.0:
			continue
		if cover < LEAST_COVER:
			open = {}
			continue
		var low := height_of(GfsArchive.LEVELS[i] + _half_to(i, -1), at_sea)
		var high := height_of(GfsArchive.LEVELS[i] - _half_to(i, 1), at_sea)
		# A layer ends where the clouds change much, unless they are all one rain cloud
		if not open.is_empty() and rain < 0.5 and (absf(cover - open.last) > 45.0 or _stage(open.base) != _stage(height) and open.top - open.base > 1500.0):
			open = {}
		if open.is_empty():
			open = {"base": maxf(low, ground + 120.0), "top": high, "cover": cover, "last": cover}
			found.append(open)
		open.top = maxf(high, open.base + 200.0)
		open.cover = maxf(open.cover, cover)
		open.last = cover
	# Iris draws three layers and a sheet: what covers most
	var sheets := found.filter(func(l): return _stage(l.base) == 2)
	var others := found.filter(func(l): return _stage(l.base) < 2)
	for list in [sheets, others]:
		list.sort_custom(func(a, b): return a.cover > b.cover)
	var out: Array[Dictionary] = []
	for l in others.slice(0, 3) + sheets.slice(0, 1):
		out.append({"type": _kind(l, ground, rain, _or(c.unstable, 0.0)), "cover": l.cover, "base": l.base, "top": l.top})
	# A storm cloud goes up as far as there are clouds: what else the model has there is part of it
	for storm in out.filter(func(l): return l.type == Cloud.cumulonimbus).slice(0, 1):
		storm.top = clampf(maxf(found.back().top, 9000.0), storm.base + 5000.0, 13000.0)
		storm.cover = clampf(maxf(storm.cover, rain * 12.0), 30.0, 90.0)
		out = out.filter(func(l): return l == storm or _stage(l.base) == 2)
	out.sort_custom(func(a, b): return a.base < b.base)
	return out


## Half of the way (hPa) from a level to the next one down (-1) or up (1).
static func _half_to(i: int, way: int) -> float:
	var next := clampi(i + way, 0, GfsArchive.LEVELS.size() - 1)
	return absf(GfsArchive.LEVELS[next] - GfsArchive.LEVELS[i]) * 0.5


static func _stage(height: float) -> int:
	return 0 if height < MIDDLE else (1 if height < HIGH else 2)


static func _kind(l: Dictionary, ground: float, rain: float, unstable: float) -> int:
	var thick: float = l.top - l.base
	match _stage(l.base):
		2:
			if l.cover >= 80.0:
				return Cloud.cirrostratus
			return Cloud.cirrocumulus if thick < 900.0 and l.cover >= 25.0 and l.cover < 60.0 else Cloud.cirrus
		1:
			if rain > 0.3 and l.cover >= 80.0:
				return Cloud.nimbostratus
			return Cloud.altostratus if l.cover >= 80.0 and thick > 800.0 else Cloud.altocumulus
	if rain > 0.5 and unstable > 500.0:
		return Cloud.cumulonimbus
	if rain > 0.3 and l.cover >= 70.0:
		return Cloud.nimbostratus
	if l.cover >= 85.0:
		return Cloud.stratus if l.base - ground < 600.0 else Cloud.stratocumulus
	return Cloud.stratocumulus if l.cover >= 55.0 else Cloud.cumulus
