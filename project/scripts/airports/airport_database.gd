class_name AirportDatabase
extends RefCounted
## The airports of the world with their runways, from res://assets/airports/airports.json.gz (written by
## tools/airports/pack_airports.py from OurAirports) and, on top of it, from an `airports.json` of the user: airports
## that the data does not have, or has wrong. Both have the same format:
##
##   {"source": "...", "airports": [{
##     "code": "LEZL", "iata": "SVQ", "also": ["..."], "name": "...", "town": "...", "country": "ES", "size": 0 | 1 | 2,
##     "at": [lat, lon, height],
##     "runways": [[name, opposite name, lat, lon, height, lat, lon, height, width, displaced, opposite displaced,
##                  surface, paved, lighted], ...],         (the first name begins at the first position)
##     "radio": [["TWR", 118.1], ...]}]}
##
## Degrees, metres and heights above the WGS84 ellipsoid. An airport of the user replaces the one with its code.

const FILE := "res://assets/airports/airports.json.gz"

## Every airport, as in the file.
var airports: Array[Dictionary] = []
## Where the data comes from.
var source := ""

var _by_code := {}  # upper case code -> index
var _cells := {}  # whole degrees (Vector2i(lat, lon)) -> Array of indexes


## Reads the packed database, and `extra` (a JSON file) on top. What was wrong, or "".
func load_files(extra := "") -> String:
	var packed := FileAccess.get_file_as_bytes(FILE)
	if packed.is_empty():
		return "cannot read %s" % FILE
	var error := add_json(packed.decompress_dynamic(-1, FileAccess.COMPRESSION_GZIP).get_string_from_utf8())
	if not error.is_empty():
		return "%s: %s" % [FILE, error]
	if not extra.is_empty() and FileAccess.file_exists(extra):
		error = add_json(FileAccess.get_file_as_string(extra))
		if not error.is_empty():
			return "%s: %s" % [extra, error]
	return ""


## Adds the airports of a JSON text. What is wrong with it, or "" (nothing is added from a wrong one).
func add_json(text: String) -> String:
	var json := JSON.new()
	if json.parse(text) != OK:
		return "line %d: %s" % [json.get_error_line(), json.get_error_message()]
	var data: Variant = json.data
	if not data is Dictionary or not data.get("airports") is Array:
		return "no list of airports"
	for airport in data.airports:
		var wrong := _check(airport)
		if not wrong.is_empty():
			return wrong
	for airport in data.airports:
		_add(airport)
	var from := str(data.get("source", "")).strip_edges()
	if not from.is_empty():
		source = from if source.is_empty() else "%s; %s" % [source, from]
	return ""


## The index of the airport with this ICAO, local or IATA code, or -1.
func find(code: String) -> int:
	return _by_code.get(code.strip_edges().to_upper(), -1)


## The airports within `distance` metres of a point: [distance, index] each, the nearest first.
func around(lat: float, lon: float, distance: float) -> Array:
	var found := []
	var rows := ceili(distance / 111000.0)
	var columns := 180 if absf(lat) + rows > 85.0 else mini(180, ceili(distance / (111000.0 * cos(deg_to_rad(absf(lat) + rows)))))
	if (2 * rows + 1) * (2 * columns + 1) > _cells.size():
		for i in airports.size():
			_take(found, i, lat, lon, distance)
	else:
		var row := floori(lat)
		var column := floori(lon)
		for r in range(row - rows, row + rows + 1):
			for c in range(column - columns, column + columns + 1):
				for i in _cells.get(Vector2i(r, wrapi(c, -180, 180)), []):
					_take(found, i, lat, lon, distance)
	found.sort_custom(func(a, b): return a[0] < b[0])
	return found


## Metres between two points on the Earth, to some tenths of a percent.
static func distance_between(lat1: float, lon1: float, lat2: float, lon2: float) -> float:
	var a := sin(deg_to_rad(lat2 - lat1) / 2.0)
	var b := sin(deg_to_rad(lon2 - lon1) / 2.0)
	return 2.0 * 6371000.0 * asin(minf(1.0, sqrt(a * a + cos(deg_to_rad(lat1)) * cos(deg_to_rad(lat2)) * b * b)))


func _take(found: Array, i: int, lat: float, lon: float, distance: float) -> void:
	var at: Array = airports[i].at
	var d := distance_between(lat, lon, at[0], at[1])
	if d <= distance:
		found.append([d, i])


func _add(airport: Dictionary) -> void:
	var code := str(airport.code).to_upper()
	var i: int = _by_code.get(code, -1)
	if i >= 0 and str(airports[i].code).to_upper() == code:
		var old: Array = airports[i].at
		_cells[Vector2i(floori(old[0]), floori(old[1]))].erase(i)
		airports[i] = airport
	else:
		i = airports.size()
		airports.append(airport)
	var cell := Vector2i(floori(airport.at[0]), floori(airport.at[1]))
	if not _cells.has(cell):
		_cells[cell] = []
	_cells[cell].append(i)
	# An airport's own code counts more than another name of somebody else
	_by_code[code] = i
	for other in [airport.get("iata", "")] + airport.get("also", []):
		var name := str(other).to_upper()
		if not name.is_empty() and not _by_code.has(name):
			_by_code[name] = i


static func _check(airport: Variant) -> String:
	if not airport is Dictionary or str(airport.get("code", "")).is_empty():
		return "an airport without a code"
	var code := str(airport.code)
	if not _numbers(airport.get("at"), 0, 3) or not _on_earth(airport.at, 0):
		return "%s: \"at\" is not [latitude, longitude, height]" % code
	if not airport.get("runways") is Array or airport.runways.is_empty():
		return "%s: no runways" % code
	for r in airport.runways:
		if not r is Array or r.size() != 14 or not _numbers(r, 2, 11) or not _on_earth(r, 2) or not _on_earth(r, 5) \
				or (r[2] == r[5] and r[3] == r[6]):
			return "%s: a runway is not [name, name, lat, lon, height, lat, lon, height, width, displaced, displaced, surface, paved, lighted]" % code
	return ""


static func _on_earth(values: Array, first: int) -> bool:
	return absf(values[first]) <= 90.0 and absf(values[first + 1]) <= 180.0


static func _numbers(values: Variant, first: int, end: int) -> bool:
	if not values is Array or values.size() < end:
		return false
	for i in range(first, end):
		if not (values[i] is float or values[i] is int):
			return false
	return true
