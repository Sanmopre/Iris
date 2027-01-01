class_name WildfireSpread
extends RefCounted
## When a wildfire reaches each place around where it started: a square of CELLS x CELLS, worked out at once for the whole fire (on
## a worker). Everything that is drawn of the fire follows from it and the time, so it can be shown from any moment on, and it is the same
## on every computer that shows the scene.
##
## The front goes from cell to cell (the quickest way first, 16 directions). How fast depends on what grows there, on the wind (with it
## the fire runs, as a long ellipse) and on the slope (twice as fast for each 10 degrees uphill). Water, roads, rock and buildings do
## not burn; a strong front jumps what is one cell wide.

const CELLS := 128
const NEVER := 1.0e9

## By land-cover class: speed without wind on level ground (m/s), what there is to burn (kg/m2), height of the flames (m), seconds a
## place burns. What is not named here does not burn.
const FUELS := {
	2: [0.02, 0.5, 1.0, 30.0], # wetland
	3: [0.09, 2.2, 9.0, 110.0], # forest
	4: [0.13, 1.3, 5.5, 70.0], # shrub
	5: [0.20, 0.4, 2.2, 28.0], # grass
	6: [0.11, 0.3, 1.8, 25.0], # crops
	7: [0.015, 0.2, 0.9, 25.0], # gardens and yards between buildings
	12: [0.06, 0.5, 2.2, 45.0], 13: [0.06, 0.5, 1.8, 40.0], 14: [0.07, 0.6, 2.5, 50.0], # olive groves, vineyards, orchards
}
## What grows where no tileset can be asked.
static var plain := 5
const GROUND := 1 | 2 | 4 # TerrainQueryLayer.MASK_GROUND, _WATER, _BUILDING
const TREES := 16
const DIRECTIONS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(0, -1), Vector2i(1, 1), Vector2i(-1, 1),
	Vector2i(-1, -1), Vector2i(1, -1), Vector2i(2, 1), Vector2i(1, 2), Vector2i(-1, 2), Vector2i(-2, 1), Vector2i(-2, -1), Vector2i(-1, -2),
	Vector2i(1, -2), Vector2i(2, -1)]

## Side of the square (m) and of a cell.
var size := 2400.0
var cell := 2400.0 / CELLS
## By cell (row by row from the north-west): seconds after the start, NEVER where it does not burn.
var arrival := PackedFloat32Array()
var load := PackedFloat32Array()
var flames := PackedFloat32Array()
var lasts := PackedFloat32Array()
## Height of the ground over the middle's (m).
var ground := PackedFloat32Array()
## The cells that burn, in the order in which the fire reaches them.
var order := PackedInt32Array()
## What burnt (kg) when the fire has reached so many cells of `order`, and when it gets to each of them.
var burnt_mass := PackedFloat32Array()
var times := PackedFloat32Array()
## Times as fast as its fuel and the wind say.
var pace := 1.0
## The height of the middle (ellipsoid), where level 0 of `ground` is.
var base := 0.0
var _speed := PackedFloat32Array()


## What lies and grows there. `layer`: the tileset's query layer; null: level grass. `latitude`, `longitude`: the middle.
func look(layer: TerrainQueryLayer, latitude: float, longitude: float, side: float, seed: int) -> void:
	_take_size(side)
	var per_latitude := 1.0 / 111320.0
	var per_longitude := per_latitude / maxf(cos(deg_to_rad(latitude)), 0.01)
	var heights := PackedFloat64Array()
	heights.resize(CELLS * CELLS)
	heights.fill(NAN)
	var middle := NAN
	for y in CELLS:
		for x in CELLS:
			var i := y * CELLS + x
			var at := place_of(i)
			var fuel: Array = FUELS[plain] if layer == null else []
			if layer != null:
				var lat := latitude - at.y * per_latitude
				var lon := longitude + at.x * per_longitude
				var hit := layer.height(lat, lon, 9000.0, GROUND)
				if not hit.is_empty():
					heights[i] = hit.height
					var kind := int(hit.get("landcover", -1))
					if FUELS.has(kind) and int(hit.get("class", 0)) == 1:
						fuel = FUELS[kind]
						var tree := layer.height(lat, lon, 9000.0, TREES)
						if not tree.is_empty() and float(tree.height) - float(hit.height) > 3.0:
							fuel = [minf(fuel[0], FUELS[3][0]), maxf(fuel[1], FUELS[3][1] * 0.8), clampf((float(tree.height) - float(hit.height)) * 1.1, 5.0, 16.0), FUELS[3][3]]
						if at.length() < cell * 2.0 and is_nan(middle):
							middle = hit.height
			_put(i, fuel, at, seed)
	if is_nan(middle):
		middle = heights[CELLS * CELLS / 2 + CELLS / 2]
	if is_nan(middle):
		middle = base # as the caller knows it
	base = middle
	for i in heights.size():
		# (the Earth falls away from the level plane through the middle)
		ground[i] = 0.0 if is_nan(heights[i]) else heights[i] - middle - place_of(i).length_squared() / 12742000.0


## The same land as `other` has looked at.
func copy_land(other: WildfireSpread) -> void:
	_take_size(other.size)
	base = other.base
	load = other.load.duplicate()
	flames = other.flames.duplicate()
	lasts = other.lasts.duplicate()
	ground = other.ground.duplicate()
	_speed = other._speed.duplicate()


func _take_size(side: float) -> void:
	size = side
	cell = side / CELLS
	for list: PackedFloat32Array in [arrival, load, flames, lasts, ground, _speed]:
		list.resize(0)
	arrival.resize(CELLS * CELLS)
	load.resize(CELLS * CELLS)
	flames.resize(CELLS * CELLS)
	lasts.resize(CELLS * CELLS)
	ground.resize(CELLS * CELLS)
	_speed.resize(CELLS * CELLS)
	arrival.fill(NEVER)


func _put(i: int, fuel: Array, at: Vector2, seed: int) -> void:
	if fuel.is_empty():
		_speed[i] = 0.0
		return
	# It never grows evenly: in patches of some 70 m
	var patch := 0.55 + 0.9 * noise(at / 70.0, seed)
	_speed[i] = fuel[0] * patch
	load[i] = fuel[1] * lerpf(0.7, 1.3, noise(at / 45.0, seed + 7))
	flames[i] = fuel[2] * lerpf(0.75, 1.3, noise(at / 30.0, seed + 13))
	lasts[i] = fuel[3]


## The middle of a cell, metres east and south of the middle of the square.
func place_of(i: int) -> Vector2:
	return Vector2(i % CELLS + 0.5, i / CELLS + 0.5) * cell - Vector2.ONE * size * 0.5


## The cell of a place (metres east and south of the middle), -1 outside.
func cell_of(at: Vector2) -> int:
	var c := ((at + Vector2.ONE * size * 0.5) / cell).floor()
	return -1 if c.x < 0.0 or c.y < 0.0 or c.x >= CELLS or c.y >= CELLS else int(c.y) * CELLS + int(c.x)


## The fire starts in the middle, or burns along the whole `line` (places as above) at once. winds: [[second from which on, way it blows
## to (degrees, clockwise from north), speed (m/s)], ...], the first from second 0.
func spread(winds: Array, line := PackedVector2Array()) -> void:
	arrival.fill(NEVER)
	var starts := PackedInt32Array()
	for at: Vector2 in (line if not line.is_empty() else PackedVector2Array([Vector2.ZERO])):
		var c := _near_fuel(at)
		if c >= 0 and not starts.has(c):
			starts.append(c)
	var heap := _Heap.new()
	for c in starts:
		arrival[c] = 0.0
		heap.push(0.0, c)
	for k in winds.size():
		if k > 0:
			# What burnt before the wind changed stays; the rest is worked out anew from there
			var turn: float = winds[k][0]
			heap = _Heap.new()
			for i in arrival.size():
				if arrival[i] <= turn:
					heap.push(arrival[i], i)
				else:
					arrival[i] = NEVER
		_run(heap, winds[k], winds[k][0])
	_sort()


func _near_fuel(at: Vector2) -> int:
	for ring in 6:
		for d in DIRECTIONS.slice(0, 8):
			var c := cell_of(at + Vector2(d) * ring * cell)
			if c >= 0 and _speed[c] > 0.0:
				return c
	return -1


func _run(heap: _Heap, wind: Array, since: float) -> void:
	var to := deg_to_rad(float(wind[1]))
	var toward := Vector2(sin(to), -cos(to))
	var blows := maxf(float(wind[2]), 0.0)
	# The ellipse of Anderson (1983) for the wind at the height of the flames, and how much the wind drives the head of the fire
	var low := blows * 0.4
	var ratio := 0.936 * exp(0.2566 * low) + 0.461 * exp(-0.1548 * low) - 0.397
	var off := sqrt(maxf(1.0 - 1.0 / (ratio * ratio), 0.0))
	var head := 1.0 + 0.32 * blows
	var ways := []
	for d in DIRECTIONS:
		var long := Vector2(d).length()
		ways.append([d.x, d.y, long * cell, head * (1.0 - off) / (1.0 - off * (Vector2(d) / long).dot(toward))])
	while not heap.is_empty():
		var i := heap.pop()
		var t := heap.last
		if t > arrival[i]:
			continue
		var x := i % CELLS
		var y := i / CELLS
		for w: Array in ways:
			var nx: int = x + int(w[0])
			var ny: int = y + w[1]
			if nx < 0 or ny < 0 or nx >= CELLS or ny >= CELLS:
				continue
			var n := ny * CELLS + nx
			if _speed[n] <= 0.0 or arrival[n] <= t:
				continue
			var tilt := clampf(rad_to_deg(atan2(ground[n] - ground[i], w[2])), -10.0, 30.0)
			var rate: float = 0.5 * (_speed[n] + maxf(_speed[i], 0.01)) * w[3] * exp(0.069 * tilt) * pace
			var reached: float = maxf(t, since) + float(w[2]) / maxf(rate, 0.001)
			if reached < arrival[n]:
				arrival[n] = reached
				heap.push(reached, n)


func _sort() -> void:
	var burning := []
	for i in arrival.size():
		if arrival[i] < NEVER:
			burning.append([arrival[i], i])
	burning.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0] or (a[0] == b[0] and a[1] < b[1]))
	order.resize(burning.size())
	times.resize(burning.size())
	burnt_mass.resize(burning.size() + 1)
	burnt_mass[0] = 0.0
	for k in burning.size():
		order[k] = burning[k][1]
		times[k] = burning[k][0]
		burnt_mass[k + 1] = burnt_mass[k] + load[order[k]] * cell * cell


## The land inside `outline` (places as above) burnt at second 0, all of it.
func burn(outline: PackedVector2Array) -> void:
	arrival.fill(NEVER)
	for i in arrival.size():
		if _speed[i] > 0.0 and Geometry2D.is_point_in_polygon(place_of(i), outline):
			arrival[i] = 0.0
	_sort()


## Seconds after the start at any place, between the cells.
func arrival_at(at: Vector2) -> float:
	var p := (at + Vector2.ONE * size * 0.5) / cell - Vector2.ONE * 0.5
	var x := clampi(floori(p.x), 0, CELLS - 2)
	var y := clampi(floori(p.y), 0, CELLS - 2)
	var f := (p - Vector2(x, y)).clamp(Vector2.ZERO, Vector2.ONE)
	var i := y * CELLS + x
	var sum := 0.0
	var weight := 0.0
	for c in [[i, (1.0 - f.x) * (1.0 - f.y)], [i + 1, f.x * (1.0 - f.y)], [i + CELLS, (1.0 - f.x) * f.y], [i + CELLS + 1, f.x * f.y]]:
		if arrival[c[0]] < NEVER:
			sum += arrival[c[0]] * c[1]
			weight += c[1]
	return sum / weight if weight > 0.0 else NEVER


func ground_at(at: Vector2) -> float:
	var p := ((at + Vector2.ONE * size * 0.5) / cell - Vector2.ONE * 0.5).clamp(Vector2.ZERO, Vector2.ONE * (CELLS - 1.001))
	var x := floori(p.x)
	var y := floori(p.y)
	var f := p - Vector2(x, y)
	var i := y * CELLS + x
	return lerpf(lerpf(ground[i], ground[i + 1], f.x), lerpf(ground[i + CELLS], ground[i + CELLS + 1], f.x), f.y)


## For the shaders: red the seconds, green whether it burns (0 or 1). Where nothing burns stand the seconds of the cells next to
## it, so that the picture can be read between its points.
func map() -> Image:
	var filled := arrival.duplicate()
	var edge := order.duplicate()
	while not edge.is_empty():
		var next := PackedInt32Array()
		for i in edge:
			var x := i % CELLS
			var y := i / CELLS
			for d in DIRECTIONS.slice(0, 4):
				var nx: int = x + d.x
				var ny: int = y + d.y
				if nx >= 0 and ny >= 0 and nx < CELLS and ny < CELLS and filled[ny * CELLS + nx] >= NEVER:
					filled[ny * CELLS + nx] = filled[i]
					next.append(ny * CELLS + nx)
		edge = next
	var data := PackedFloat32Array()
	data.resize(CELLS * CELLS * 2)
	for i in filled.size():
		data[i * 2] = minf(filled[i], 1.0e7)
		data[i * 2 + 1] = 1.0 if arrival[i] < NEVER else 0.0
	return Image.create_from_data(CELLS, CELLS, false, Image.FORMAT_RGF, data.to_byte_array())


## Smooth noise, 0 to 1, one cell for each unit.
static func noise(p: Vector2, seed: int) -> float:
	var i := p.floor()
	var f := p - i
	f = f * f * (Vector2.ONE * 3.0 - 2.0 * f)
	return lerpf(lerpf(_number(i, seed), _number(i + Vector2(1, 0), seed), f.x),
			lerpf(_number(i + Vector2(0, 1), seed), _number(i + Vector2(1, 1), seed), f.x), f.y)


static func _number(i: Vector2, seed: int) -> float:
	return float(hash(Vector3i(int(i.x), int(i.y), seed)) & 0xffff) / 65535.0


## The cell with the earliest time first.
class _Heap:
	var times := PackedFloat32Array()
	var cells := PackedInt32Array()
	var last := 0.0 # time of the cell taken last

	func is_empty() -> bool:
		return cells.is_empty()

	func push(time: float, c: int) -> void:
		var i := cells.size()
		times.append(time)
		cells.append(c)
		while i > 0:
			var up := (i - 1) >> 1
			if times[up] <= time:
				break
			times[i] = times[up]
			cells[i] = cells[up]
			i = up
		times[i] = time
		cells[i] = c

	func pop() -> int:
		var first := cells[0]
		last = times[0]
		var n := cells.size() - 1
		var time := times[n]
		var c := cells[n]
		times.resize(n)
		cells.resize(n)
		var i := 0
		while true:
			var down := 2 * i + 1
			if down >= n:
				break
			if down + 1 < n and times[down + 1] < times[down]:
				down += 1
			if times[down] >= time:
				break
			times[i] = times[down]
			cells[i] = cells[down]
			i = down
		if n > 0:
			times[i] = time
			cells[i] = c
		return first
