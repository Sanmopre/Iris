class_name Geoid
## Mean sea level: how far it is above the WGS84 ellipsoid at a place (the geoid's undulation, m).
##
##   height above mean sea level = height above the ellipsoid - Geoid.height(lat, lon)
##
## EGM2008 for the whole Earth, every 5 arc minutes: within 1 cm of the full model on average, 0.5 m at worst (high mountains).
## In Spain EGM08-REDNAP (IGN, CC BY 4.0), which Spanish maps and the tilesets are made with; over the last
## BLEND degrees before its edge it goes over into the other, half a metre away. tools/make_geoid.py makes the file and
## describes it.

const FILE := "res://assets/geoid/geoid.bin"
const MAGIC := "GEOID1\n"
const BLEND := 0.5
## Blocks kept (10 by 10 degrees of the world, 2 by 2 of Spain; 60 kB each).
const MAX_BLOCKS := 32

static var _file: FileAccess
static var _grids: Array = []
static var _start := 0
static var _blocks := {} # Vector2i(grid, block) -> PackedInt32Array (cm)
static var _failed := false


## Metres from the ellipsoid up to mean sea level at a place (degrees). 0 when the file is missing.
static func height(lat: float, lon: float) -> float:
	if not _open():
		return 0.0
	lat = clampf(lat, -90.0, 90.0)
	lon = wrapf(lon, -180.0, 180.0)
	var out := 0.0
	var left := 1.0
	for g in _grids.size():
		var grid: Dictionary = _grids[g]
		var x: float = (lon - grid.west) / grid.step
		var y: float = (grid.north - lat) / grid.step
		if x < 0.0 or y < 0.0 or x > grid.columns - 1 or y > grid.rows - 1:
			continue
		var share := 1.0
		if g < _grids.size() - 1:
			var edge: float = minf(minf(x, y), minf(grid.columns - 1 - x, grid.rows - 1 - y)) * grid.step
			share = smoothstep(0.0, BLEND, edge)
		out += left * share * _at(g, grid, x, y)
		left *= 1.0 - share
		if left <= 0.0:
			break
	return out


## A height above the ellipsoid, from one counted from `reference` (SenBasicTypes.HeightReference).
static func to_ellipsoid(lat: float, lon: float, metres: float, reference: int) -> float:
	return metres + height(lat, lon) if reference == SenBasicTypes.HeightReference.meanSeaLevel else metres


static func _open() -> bool:
	if _file != null or _failed:
		return not _failed
	var file := FileAccess.open(FILE, FileAccess.READ)
	if file == null or file.get_buffer(MAGIC.length()).get_string_from_ascii() != MAGIC:
		push_error("Geoid: cannot read %s: heights above mean sea level are those above the ellipsoid" % FILE)
		_failed = true
		return false
	var length := file.get_32()
	_grids = JSON.parse_string(file.get_buffer(length).get_string_from_utf8()).grids
	_start = file.get_position()
	_file = file
	return true


static func _at(g: int, grid: Dictionary, x: float, y: float) -> float:
	var column := mini(int(x), int(grid.columns) - 2)
	var row := mini(int(y), int(grid.rows) - 2)
	var size := int(grid.block)
	var across := ceili((grid.columns - 1) / float(size))
	var bx := column / size
	var by := row / size
	var nodes := _block(g, grid, by * across + bx, mini(size, int(grid.columns) - 1 - bx * size) + 1)
	var wide := mini(size, int(grid.columns) - 1 - bx * size) + 1
	var i := (row - by * size) * wide + column - bx * size
	var fx := x - column
	var fy := y - row
	return lerpf(lerpf(nodes[i], nodes[i + 1], fx), lerpf(nodes[i + wide], nodes[i + wide + 1], fx), fy) * 0.01


static func _block(g: int, grid: Dictionary, number: int, wide: int) -> PackedInt32Array:
	var key := Vector2i(g, number)
	if _blocks.has(key):
		return _blocks[key]
	if _blocks.size() >= MAX_BLOCKS:
		_blocks.erase(_blocks.keys()[0])
	var place: Array = grid.blocks[number]
	_file.seek(_start + int(place[0]))
	var size := int(grid.block)
	var by := number / ceili((grid.columns - 1) / float(size))
	var tall := mini(size, int(grid.rows) - 1 - by * size) + 1
	var raw := _file.get_buffer(int(place[1])).decompress(wide * tall * 2, FileAccess.COMPRESSION_DEFLATE)
	var nodes := PackedInt32Array()
	nodes.resize(raw.size() / 2)
	var value := 0
	for i in nodes.size():
		value = raw.decode_s16(i * 2) + (value if i % wide != 0 else 0)
		nodes[i] = value
	_blocks[key] = nodes
	return nodes
