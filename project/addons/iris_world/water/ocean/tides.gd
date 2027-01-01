class_name SeaTides
extends RefCounted
## The height of the tide at a place and a time, from the harmonic constituents of the ports around (tides.json). Astronomical tide
## only: no storm surge, no air pressure. Good to about a decimetre at the ports; between them it is interpolated.

const FILE := "tides.json"
## Ports farther away than this (km) say nothing.
const REACH_KM := 400.0
const J2000 := 946728000.0 # unix time of 2000-01-01 12:00 UTC

## Doodson numbers (T, s, h, p, N, p1) and quarter turns; then which nodal correction applies.
const CONSTITUENTS := {
	"SA": [0, 0, 1, 0, 0, 0, 0, ""],
	"M2": [2, -2, 2, 0, 0, 0, 0, "M2"], "S2": [2, 0, 0, 0, 0, 0, 0, ""], "N2": [2, -3, 2, 1, 0, 0, 0, "M2"],
	"K2": [2, 0, 2, 0, 0, 0, 0, "K2"], "NU2": [2, -3, 4, -1, 0, 0, 0, "M2"], "MU2": [2, -4, 4, 0, 0, 0, 0, "M2"],
	"2N2": [2, -4, 2, 2, 0, 0, 0, "M2"], "L2": [2, -1, 2, -1, 0, 0, 2, "M2"], "T2": [2, 0, -1, 0, 0, 1, 0, ""],
	"K1": [1, 0, 1, 0, 0, 0, -1, "K1"], "O1": [1, -2, 1, 0, 0, 0, 1, "O1"], "P1": [1, 0, -1, 0, 0, 0, 1, ""],
	"Q1": [1, -3, 1, 1, 0, 0, 1, "O1"],
	"M4": [4, -4, 4, 0, 0, 0, 0, "M4"], "MS4": [4, -2, 2, 0, 0, 0, 0, "M2"], "MN4": [4, -5, 4, 1, 0, 0, 0, "M4"],
}

static var _stations := []


## Height (m) over mean sea level; NAN far from every port that is known.
static func height(latitude: float, longitude: float, unix_time: float) -> float:
	var sum := 0.0
	var weights := 0.0
	var turns := {}
	for near in _nearest(latitude, longitude):
		if turns.is_empty():
			turns = _turns(unix_time)
		sum += near[1] * _at_station(near[0], turns)
		weights += near[1]
	return sum / weights if weights > 0.0 else NAN


## [station, weight] of the ports that count at a place: the three nearest, by the square of their distance.
static func _nearest(latitude: float, longitude: float) -> Array:
	if _stations.is_empty():
		var here: String = (SeaTides as Script).resource_path.get_base_dir()
		var said: Variant = JSON.parse_string(FileAccess.get_file_as_string(here.path_join(FILE)))
		_stations = said.stations if said is Dictionary else []
	var found := []
	for station in _stations:
		var north := (float(station.at[1]) - latitude) * 111.2
		var east := angle_difference(deg_to_rad(longitude), deg_to_rad(float(station.at[0]))) * 6371.0 * cos(deg_to_rad(latitude))
		var far := sqrt(north * north + east * east)
		if far < REACH_KM:
			found.append([far, station])
	found.sort_custom(func(a, b): return a[0] < b[0])
	return found.slice(0, 3).map(func(f): return [f[1], 1.0 / (f[0] * f[0] + 4.0) * (1.0 - smoothstep(0.7 * REACH_KM, REACH_KM, f[0]))]).filter(
			func(f): return f[1] > 0.0)


static func _at_station(station: Dictionary, turns: Dictionary) -> float:
	var sum := 0.0
	for key in station.c:
		if turns.has(key):
			sum += float(station.c[key][0]) * turns[key][0] * cos(turns[key][1] - deg_to_rad(float(station.c[key][1])))
	return sum


## For each constituent: its nodal factor, and how far it has turned (rad) at Greenwich (Schureman 1958; Meeus for the mean longitudes).
static func _turns(unix_time: float) -> Dictionary:
	var days := (unix_time - J2000) / 86400.0
	var c := days / 36525.0
	var s := 218.3164477 + 481267.88123421 * c # the Moon's mean longitude
	var h := 280.46646 + 36000.76983 * c # the Sun's
	var p := 83.3532465 + 4069.0137287 * c # of the Moon's perigee
	var n := 125.04452 - 1934.136261 * c # of its ascending node
	var p1 := 282.93735 + 1.71946 * c # of the Sun's perigee
	var t := fposmod(unix_time, 86400.0) / 86400.0 * 360.0 + 180.0 # hour angle of the mean Sun
	var node := deg_to_rad(n)
	var nodal := {
		"": Vector2(1.0, 0.0),
		"M2": Vector2(1.0 - 0.037 * cos(node), deg_to_rad(-2.1) * sin(node)),
		"K2": Vector2(1.024 + 0.286 * cos(node), deg_to_rad(-17.7) * sin(node)),
		"K1": Vector2(1.006 + 0.115 * cos(node), deg_to_rad(-8.9) * sin(node)),
		"O1": Vector2(1.009 + 0.187 * cos(node), deg_to_rad(10.8) * sin(node)),
	}
	nodal["M4"] = Vector2(nodal["M2"].x * nodal["M2"].x, 2.0 * nodal["M2"].y)
	var out := {}
	for key in CONSTITUENTS:
		var d: Array = CONSTITUENTS[key]
		var f: Vector2 = nodal[d[7]]
		var turned: float = d[0] * t + d[1] * s + d[2] * h + d[3] * p + d[4] * n + d[5] * p1 + d[6] * 90.0
		out[key] = Vector2(f.x, deg_to_rad(fposmod(turned, 360.0)) + f.y)
	return out
