class_name PlaceDirectory
extends RefCounted
## The names a tileset brings (its folder names/, contract/names.md of the tileset generator): what the place at a point is called,
## and what can be written over the picture. The files come from IrisPlaceNames; nothing here waits for them.

const FORMAT := "place-names"
const VERSION := 1
## How far a street, a house and a postcode may be from the point (m).
const STREET_REACH := 100.0
const HOUSE_REACH := 60.0
const POSTCODE_REACH := 120.0
## Nearer than this to the middle of a street one stands in it; farther away the nearest door says which street it is (m).
const IN_THE_STREET := 9.0
const METRES := 111320.0 # of a degree of latitude
## A street is written at least once in each of its lines longer than the first, and again every second (m).
const LABEL_LINE := 45.0
const LABEL_EVERY := 260.0
const AREA_KINDS: PackedStringArray = ["neighbourhood", "district", "town", "region", "country"]

## Something to write on the map.
class Anchor:
	var text := ""
	var kind := ""       ## "street", one of AREA_KINDS, or a place's kind
	var latitude := 0.0
	var longitude := 0.0
	var bearing := NAN   ## of a street there (degrees from north), else NAN
	var size := 0.0      ## how long the street's line is, or how wide the place (m)
	var height := NAN    ## ellipsoid height, once it is known (IrisPlaceNames)

var attribution := ""
var cell_size := 0.01
var areas: Array[Dictionary] = []   # {kind, name, rings: [[PackedVector2Array: outline, holes...]], size}
var _files := {} # Vector2i: the cells that have a file
var _cells := {} # Vector2i -> Dictionary


## Takes index.json; returns "" or what is wrong with it.
func read_index(doc: Variant) -> String:
	if not doc is Dictionary or doc.get("format") != FORMAT:
		return "it is no directory of names"
	if int(doc.get("version", 0)) != VERSION:
		return "its version is %s and this Iris reads %d" % [doc.get("version"), VERSION]
	cell_size = float(doc.cell)
	attribution = "\n".join(PackedStringArray(doc.get("attribution", [])))
	for c in doc.cells:
		_files[Vector2i(int(c[0]), int(c[1]))] = true
	for a in doc.areas:
		var rings := _polygons(a.rings)
		var size := 0.0
		for polygon in rings:
			size += _area(polygon[0])
		areas.append({"kind": str(a.kind), "name": str(a.name), "rings": rings, "size": size})
	areas.sort_custom(func(a, b): return a.size < b.size)
	return ""


func is_empty() -> bool:
	return _files.is_empty() and areas.is_empty()


func cell_of(latitude: float, longitude: float) -> Vector2i:
	return Vector2i(floori(longitude / cell_size), floori(latitude / cell_size))


## The cell's file has still to be read.
func wants(cell: Vector2i) -> bool:
	return _files.has(cell) and not _cells.has(cell)


static func file_of(cell: Vector2i) -> String:
	return "%d_%d.json" % [cell.x, cell.y]


func read_cell(cell: Vector2i, doc: Variant) -> void:
	var streets: Array[Dictionary] = []
	var places: Array[Dictionary] = []
	var houses: Array = []
	if doc is Dictionary:
		for s in doc.streets:
			streets.append({"name": str(s.name), "lines": s.lines.map(_line)})
		houses = doc.addresses
		for p in doc.places:
			places.append({"name": str(p.name), "kind": str(p.kind), "at": Vector2(p.at[0] - cell.x * cell_size, p.at[1] - cell.y * cell_size), "area": float(p.area_m2),
				"rings": _polygons(p.rings, _corner(cell))})
	_cells[cell] = {"streets": streets, "houses": houses, "places": places, "anchors": null}
	# single precision is fine near the corner of the cell, not for whole degrees
	for s in streets:
		s.lines = s.lines.map(func(line): return _moved(line, _corner(cell)))


## What a point is called: {place, place_kind, street, street_distance, house_number, postcode, neighbourhood, district, town, region,
## country}; texts are "" where nothing is known. Its cell has to be read before (wants()).
func at(latitude: float, longitude: float) -> Dictionary:
	var out := {"place": "", "place_kind": "", "street": "", "street_distance": 0.0, "house_number": "", "postcode": "",
		"neighbourhood": "", "district": "", "town": "", "region": "", "country": ""}
	for a in areas: # the smallest first
		if out[a.kind] == "" and _inside(a.rings, Vector2(longitude, latitude)):
			out[a.kind] = a.name
	var cell := cell_of(latitude, longitude)
	var known: Dictionary = _cells.get(cell, {})
	if known.is_empty():
		return out
	var corner := _corner(cell)
	var point := Vector2(longitude - corner[0], latitude - corner[1])
	var smallest := INF
	for p in known.places:
		if p.area < smallest and _inside(p.rings, point):
			smallest = p.area
			out.place = p.name
			out.place_kind = p.kind
	var scale := Vector2(METRES * cos(deg_to_rad(latitude)), METRES)
	var distances := PackedFloat64Array()
	distances.resize(known.streets.size())
	var street := -1
	var here := point * scale
	for i in known.streets.size():
		distances[i] = INF
		for line: PackedVector2Array in known.streets[i].lines:
			for k in line.size() - 1:
				distances[i] = minf(distances[i], here.distance_to(Geometry2D.get_closest_point_to_segment(here, line[k] * scale, line[k + 1] * scale)))
		if distances[i] <= STREET_REACH and (street < 0 or distances[i] < distances[street]):
			street = i
	var door := _nearest_house(known.houses, corner, here, scale, -1, POSTCODE_REACH)
	if not door.is_empty():
		out.postcode = door.postcode
		if door.distance <= HOUSE_REACH and (street < 0 or distances[street] > IN_THE_STREET):
			street = door.street
	if street >= 0:
		out.street = known.streets[street].name
		out.street_distance = distances[street] if is_finite(distances[street]) else door.distance
		var house := _nearest_house(known.houses, corner, here, scale, street, HOUSE_REACH)
		if not house.is_empty():
			out.house_number = house.number
			out.postcode = house.postcode
	return out


## All of at() in one line, as one writes an address.
static func describe(place: Dictionary) -> String:
	var parts := PackedStringArray()
	if place.place != "":
		parts.append(place.place)
	if place.street != "" and place.street != place.place:
		parts.append(("%s %s" % [place.street, place.house_number]).strip_edges())
	elif place.house_number != "":
		parts.append(place.house_number)
	var town := ("%s %s" % [place.postcode, place.town]).strip_edges()
	if town != "":
		parts.append(town)
	var within := PackedStringArray()
	for kind in ["neighbourhood", "district"]:
		if place[kind] != "" and not place[kind] in within:
			within.append(place[kind])
	var text := ", ".join(parts)
	return text if within.is_empty() else ("%s (%s)" % [text, ", ".join(within)]).strip_edges()


## What can be written on the map in a cell; each name belongs to one cell only.
func anchors_of(cell: Vector2i) -> Array:
	var known: Dictionary = _cells.get(cell, {})
	if known.is_empty():
		return []
	if known.anchors == null:
		known.anchors = _make_anchors(cell, known)
	return known.anchors


## The names of towns and their parts, in the middle of what the tileset shows of them.
func area_anchors() -> Array[Anchor]:
	var out: Array[Anchor] = []
	for a in areas:
		if a.kind in ["region", "country"] or a.rings.is_empty():
			continue
		var largest: PackedVector2Array = a.rings[0][0]
		for polygon in a.rings:
			if _area(polygon[0]) > _area(largest):
				largest = polygon[0]
		var middle := Vector2.ZERO
		var sum := 0.0
		for i in largest.size(): # the centre of gravity
			var p := largest[i] - largest[0]
			var q := largest[(i + 1) % largest.size()] - largest[0]
			middle += (p + q) * p.cross(q)
			sum += p.cross(q)
		middle = largest[0] + (middle / (3.0 * sum) if absf(sum) > 1e-12 else Vector2.ZERO)
		var anchor := Anchor.new()
		anchor.text = a.name
		anchor.kind = a.kind
		anchor.longitude = middle.x
		anchor.latitude = middle.y
		anchor.size = sqrt(_area(largest) * cos(deg_to_rad(middle.y))) * METRES
		out.append(anchor)
	return out


func _make_anchors(cell: Vector2i, known: Dictionary) -> Array:
	var out := []
	var corner := _corner(cell)
	var own := Rect2(0.0, 0.0, cell_size, cell_size)
	var scale := Vector2(METRES * cos(deg_to_rad(corner[1])), METRES)
	for p in known.places:
		if own.has_point(p.at):
			out.append(_anchor(p.name, p.kind, corner, p.at, NAN, sqrt(p.area)))
	for s in known.streets:
		for line: PackedVector2Array in s.lines:
			var length := 0.0
			for k in line.size() - 1:
				length += ((line[k + 1] - line[k]) * scale).length()
			if length < LABEL_LINE:
				continue
			var times := maxi(1, roundi(length / LABEL_EVERY))
			var along := 0.0
			var n := 0
			for k in line.size() - 1:
				var step := (line[k + 1] - line[k]) * scale
				while n < times and step.length() > 0.0 and along + step.length() >= length * (n + 0.5) / times:
					var at_point := line[k].lerp(line[k + 1], (length * (n + 0.5) / times - along) / step.length())
					if own.has_point(at_point):
						out.append(_anchor(s.name, "street", corner, at_point, rad_to_deg(atan2(step.x, step.y)), length))
					n += 1
				along += step.length()
	return out


static func _anchor(text: String, kind: String, corner: PackedFloat64Array, at_point: Vector2, bearing: float, size: float) -> Anchor:
	var a := Anchor.new()
	a.text = text
	a.kind = kind
	a.longitude = corner[0] + at_point.x
	a.latitude = corner[1] + at_point.y
	a.bearing = bearing
	a.size = size
	return a


## The nearest house (of a street, or of any with -1): {distance, street, number, postcode} or {}.
static func _nearest_house(houses: Array, corner: PackedFloat64Array, here: Vector2, scale: Vector2, street: int, reach: float) -> Dictionary:
	var best := reach
	var found: Array = []
	for h: Array in houses:
		if street >= 0 and int(h[2]) != street:
			continue
		var d := here.distance_to(Vector2(h[0] - corner[0], h[1] - corner[1]) * scale)
		if d <= best:
			best = d
			found = h
	return {} if found.is_empty() else {"distance": best, "street": int(found[2]), "number": str(found[3]), "postcode": str(found[4])}


func _corner(cell: Vector2i) -> PackedFloat64Array:
	return PackedFloat64Array([cell.x * cell_size, cell.y * cell_size])


static func _line(points: Array) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	for p in points:
		out.append_array([p[0], p[1]])
	return out


static func _moved(line: PackedFloat64Array, corner: PackedFloat64Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in range(0, line.size(), 2):
		out.append(Vector2(line[i] - corner[0], line[i + 1] - corner[1]))
	return out


static func _polygons(list: Array, corner := PackedFloat64Array([0.0, 0.0])) -> Array:
	return list.map(func(rings): return rings.map(func(ring): return _moved(_line(ring), corner)))


static func _area(ring: PackedVector2Array) -> float:
	var sum := 0.0
	for i in ring.size():
		sum += (ring[i] - ring[0]).cross(ring[(i + 1) % ring.size()] - ring[0])
	return absf(sum) * 0.5


static func _inside(polygons: Array, point: Vector2) -> bool:
	for rings: Array in polygons:
		if Geometry2D.is_point_in_polygon(point, rings[0]):
			var in_hole := false
			for i in range(1, rings.size()):
				in_hole = in_hole or Geometry2D.is_point_in_polygon(point, rings[i])
			if not in_hole:
				return true
	return false
