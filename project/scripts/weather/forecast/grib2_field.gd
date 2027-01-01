class_name Grib2Field
extends RefCounted
## One field of a weather model from a GRIB2 message, as the American forecast (GFS) publishes them: a regular grid of latitudes
## and longitudes, packed simply (template 5.0) or by groups with or without spatial differences (5.2, 5.3), with or without a
## bit map. WMO Manual on Codes, volume I.2.

var columns := 0
var rows := 0
## Of the first point, and from one to the next (degrees): the rows go south, the columns east.
var north := 0.0
var west := 0.0
var step := Vector2.ZERO
## Row by row; NAN where the model tells nothing. Only as many rows as were asked for.
var values := PackedFloat32Array()
## What went wrong, or empty.
var error := ""

var _bytes: PackedByteArray
var _at := 0 # the bit reader: next byte
var _held := 0
var _bits := 0


## Reads a message. south: rows south of this latitude are left out, which saves most of the time.
static func read(message: PackedByteArray, south := -90.0) -> Grib2Field:
	var field := Grib2Field.new()
	field._bytes = message
	field._read(south)
	field._bytes = PackedByteArray()
	return field


## The value at a place, between the four points around it; NAN where one of them has none.
func at(latitude: float, longitude: float) -> float:
	var x := fposmod(longitude - west, 360.0) / step.x
	var y := (north - latitude) / step.y
	var column := floori(x)
	var row := clampi(floori(y), 0, rows - 2)
	var fx := x - column
	var fy := clampf(y - row, 0.0, 1.0)
	return lerpf(lerpf(point(column, row), point(column + 1, row), fx), lerpf(point(column, row + 1), point(column + 1, row + 1), fx), fy)


## The value of a point of the grid; the columns go around the Earth.
func point(column: int, row: int) -> float:
	var i := clampi(row, 0, rows - 1) * columns + posmod(column, columns)
	return values[i] if i < values.size() else NAN


func _u16(at_byte: int) -> int:
	return _bytes[at_byte] << 8 | _bytes[at_byte + 1]


func _u32(at_byte: int) -> int:
	return _u16(at_byte) << 16 | _u16(at_byte + 2)


## The sign is the first bit, not a complement.
func _signed(at_byte: int, size: int) -> int:
	var value := _bytes[at_byte] & 0x7f
	for i in range(1, size):
		value = value << 8 | _bytes[at_byte + i]
	return -value if _bytes[at_byte] & 0x80 else value


func _float(at_byte: int) -> float:
	var four := _bytes.slice(at_byte, at_byte + 4)
	four.reverse()
	return four.decode_float(0)


func _read(south: float) -> void:
	if _bytes.size() < 20 or _bytes.slice(0, 4).get_string_from_ascii() != "GRIB" or _bytes[7] != 2:
		error = "not a GRIB2 message"
		return
	var sections := {}
	var at_byte := 16
	while at_byte + 5 <= _bytes.size():
		if _bytes.slice(at_byte, at_byte + 4).get_string_from_ascii() == "7777":
			break
		var length := _u32(at_byte)
		if length < 5 or at_byte + length > _bytes.size():
			error = "cut off"
			return
		sections[_bytes[at_byte + 4]] = at_byte
		at_byte += length
	if not (sections.has(3) and sections.has(5) and sections.has(7)):
		error = "no grid or no data"
		return
	var grid: int = sections[3]
	if _u16(grid + 12) != 0:
		error = "a grid of another kind (template 3.%d)" % _u16(grid + 12)
		return
	columns = _u32(grid + 30)
	rows = _u32(grid + 34)
	north = _signed(grid + 46, 4) * 1e-6
	west = _signed(grid + 50, 4) * 1e-6
	step = Vector2(_u32(grid + 63), _u32(grid + 67)) * 1e-6
	if _bytes[grid + 71] != 0 or step.x <= 0.0 or step.y <= 0.0 or columns * rows > 4000000:
		error = "a grid in another order"
		return
	if south > -90.0:
		rows = clampi(ceili((north - south) / step.y) + 2, 2, rows)
	_read_values(sections[5], sections.get(6, -1), sections[7])


func _read_values(packing: int, map: int, data: int) -> void:
	var wanted := rows * columns
	var template := _u16(packing + 9)
	var reference := _float(packing + 11)
	var scale := pow(2.0, _signed(packing + 15, 2))
	var tens := pow(10.0, -_signed(packing + 17, 2))
	var width := _bytes[packing + 19]
	var points := _u32(packing + 5)
	# Which points have a value
	var mapped := map >= 0 and _bytes[map + 5] == 0
	var has_map_elsewhere := map >= 0 and _bytes[map + 5] != 0 and _bytes[map + 5] != 255
	if has_map_elsewhere:
		error = "a bit map that is not in the message"
		return
	var count := wanted
	if mapped:
		count = 0
		for i in wanted:
			if _bytes[map + 6 + (i >> 3)] & (0x80 >> (i & 7)):
				count += 1
	count = mini(count, points)
	var packed := PackedFloat32Array()
	match template:
		0: packed = _read_simple(data + 5, count, width)
		2, 3: packed = _read_groups(packing, data + 5, count, width, template == 3)
		_:
			error = "packed in another way (template 5.%d)" % template
			return
	if not error.is_empty():
		return
	for i in packed.size():
		packed[i] = (reference + packed[i] * scale) * tens
	if not mapped:
		values = packed
		return
	values.resize(wanted)
	var next := 0
	for i in wanted:
		if _bytes[map + 6 + (i >> 3)] & (0x80 >> (i & 7)) and next < count:
			values[i] = packed[next]
			next += 1
		else:
			values[i] = NAN


func _start(at_byte: int) -> void:
	_at = at_byte
	_held = 0
	_bits = 0


func _next(width: int) -> int:
	if width == 0:
		return 0
	while _bits < width:
		_held = (_held << 8 | (_bytes[_at] if _at < _bytes.size() else 0)) & 0xffffffffffff
		_at += 1
		_bits += 8
	_bits -= width
	return _held >> _bits & ((1 << width) - 1)


func _read_simple(at_byte: int, count: int, width: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(count)
	if width > 0:
		_start(at_byte)
		for i in count:
			out[i] = _next(width)
	return out


func _read_groups(packing: int, at_byte: int, count: int, width: int, differences: bool) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(count)
	var missing := _bytes[packing + 22]
	var groups := _u32(packing + 31)
	var least_width := _bytes[packing + 35]
	var width_bits := _bytes[packing + 36]
	var least_length := _u32(packing + 37)
	var length_step := _bytes[packing + 41]
	var last_length := _u32(packing + 42)
	var length_bits := _bytes[packing + 46]
	var order := _bytes[packing + 47] if differences else 0
	var size := _bytes[packing + 48] if differences else 0
	if order > 2 or groups > _bytes.size() * 8:
		error = "groups of another kind"
		return out
	# First the values that the differences start from, and what was taken off all of them
	var first := [0, 0]
	var least := 0
	if differences and size > 0:
		for i in order:
			first[i] = _signed(at_byte + i * size, size)
		least = _signed(at_byte + order * size, size)
		at_byte += (order + 1) * size
	var references := PackedInt64Array()
	var widths := PackedInt32Array()
	var lengths := PackedInt32Array()
	references.resize(groups)
	widths.resize(groups)
	lengths.resize(groups)
	_start(at_byte)
	for i in groups:
		references[i] = _next(width)
	_start(_at)
	for i in groups:
		widths[i] = _next(width_bits) + least_width
	_start(_at)
	for i in groups:
		lengths[i] = _next(length_bits) * length_step + least_length
	if groups > 0:
		lengths[groups - 1] = last_length
	_start(_at)
	var n := 0
	var seen := 0 # values that are not missing
	var before := 0 # the last value and the one before it
	var earlier := 0
	for g in groups:
		var base := references[g]
		var w := widths[g]
		var gap := -1 # the number that means "no value"
		if missing > 0:
			gap = (1 << w) - 1 if w > 0 else ((1 << width) - 1 if base >= (1 << width) - missing else -1)
		for k in lengths[g]:
			var v := 0
			if w > 0:
				while _bits < w:
					_held = (_held << 8 | (_bytes[_at] if _at < _bytes.size() else 0)) & 0xffffffffffff
					_at += 1
					_bits += 8
				_bits -= w
				v = _held >> _bits & ((1 << w) - 1)
			if gap >= 0 and (w == 0 or v >= gap - (missing - 1)):
				out[n] = NAN
			else:
				v += base
				if order > 0:
					if seen < order:
						v = first[seen]
					elif order == 1:
						v += least + before
					else:
						v += least + 2 * before - earlier
					earlier = before
					before = v
					seen += 1
				out[n] = v
			n += 1
			if n >= count:
				return out
	error = "fewer values than it says"
	return out
