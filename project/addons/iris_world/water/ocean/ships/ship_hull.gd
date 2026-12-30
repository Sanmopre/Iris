class_name ShipHull
extends RefCounted
## The part of a ship that matters to the water, measured from its model: how low its underside is at every place (a map of the hull
## seen from below), how high its sides are, and the columns of water that carry it (ShipMotion).
##
## Frame: x to starboard, y to the bow, z up from the waterline (the entity's x, -z and y less `waterline`), metres. What a model
## does not say (a hull that ends at the waterline, a stand-in without a model) is taken from its size; `hull` in its model.yaml
## says it better (docs/features/ships.md).

## Cells of the map across and along the hull.
const ACROSS := 64
const ALONG := 256
## Columns of water that carry it, across and along.
const COLUMNS_ACROSS := 3
const COLUMNS_ALONG := 9
const COLUMNS := COLUMNS_ACROSS * COLUMNS_ALONG
## Nothing of the ship is in a cell with this height.
const NOTHING := 1000.0
## Parts higher than this share of the beam over the waterline are looked at only for the height of the sides.
const FREEBOARD := 0.8

var length := 10.0 # of the waterline (m)
var beam := 3.0
var draft := 0.5
## The waterline's height in the entity's frame (m).
var waterline := 0.0
## What the map covers: x and y of its corner, and its size (m).
var area := Rect2(-1.5, -5.0, 3.0, 10.0)
## Underside and side height of each cell (m over the waterline; NOTHING: none), rows from stern to bow.
var map := PackedFloat32Array()
## Each column's middle (x, y), its underside, how much of it is ship (m2), and how high it goes (m over the underside).
var column_at := PackedVector2Array()
var column_bottom := PackedFloat32Array()
var column_area := PackedFloat32Array()
var column_height := PackedFloat32Array()
## Volume of water it displaces at rest (m3).
var displaced := 1.0
## Height of the metacentre over its centre of gravity (m): small rolls slowly and far, large quickly.
var metacentric_height := 0.3
## Its deepest place; middle of the waterline in the entity's frame, for the wake.
var middle := Vector2.ZERO


## The hull of a visual: `meshes`: [Mesh, its Transform3D in the entity's frame] each; `block` the model's `hull` (may be empty). Slow for a large model (up to a
## second): call it on a worker thread.
static func measure(meshes: Array, block: Dictionary) -> ShipHull:
	var hull := ShipHull.new()
	var triangles := PackedVector3Array()
	for entry in meshes:
		var mesh: Mesh = entry[0]
		var place: Transform3D = entry[1]
		for surface in mesh.get_surface_count():
			var arrays := mesh.surface_get_arrays(surface)
			if arrays.is_empty() or arrays[Mesh.ARRAY_VERTEX] == null:
				continue
			if mesh is ArrayMesh and (mesh as ArrayMesh).surface_get_primitive_type(surface) != Mesh.PRIMITIVE_TRIANGLES:
				continue
			var points: PackedVector3Array = place * (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array)
			var indices = arrays[Mesh.ARRAY_INDEX]
			if indices == null or (indices as PackedInt32Array).is_empty():
				triangles.append_array(points)
			else:
				for i in (indices as PackedInt32Array):
					triangles.append(points[i])
	hull._build(triangles, block)
	return hull


## A plain box, for tests and stand-ins.
static func box(box_length: float, box_beam: float, box_draft: float, freeboard := 1.0) -> ShipHull:
	var mesh := BoxMesh.new()
	mesh.size = Vector3(box_beam, box_draft + freeboard, box_length)
	return measure([[mesh, Transform3D(Basis.IDENTITY, Vector3(0, (freeboard - box_draft) * 0.5, 0))]], {"waterline": 0.0})


func _to_string() -> String:
	return "%.1f m long, %.1f m wide, %.2f m deep, %.0f m3, metacentre %.2f m" % [length, beam, draft, displaced, metacentric_height]


func _build(triangles: PackedVector3Array, block: Dictionary) -> void:
	var low := Vector3(INF, INF, INF)
	var high := -low
	for p in triangles:
		low = low.min(p)
		high = high.max(p)
	if triangles.is_empty():
		low = Vector3(-1.5, -0.5, -5.0)
		high = Vector3(1.5, 1.0, 5.0)
	var size := high - low
	# where the water comes to: the model's origin when a part of it is below, else as deep as such a ship lies
	if block.has("waterline"):
		waterline = float(block.waterline)
	elif low.y < -0.004 * size.z:
		waterline = 0.0
	else:
		waterline = low.y + float(block.get("draft", minf(0.3 * size.x, 0.35 * size.y)))
	draft = float(block.get("draft", maxf(waterline - low.y, 0.0)))
	var cut_off := low.y > waterline - 0.05 # the model ends at the water: its shape there goes on down
	if draft < 0.05:
		draft = maxf(minf(0.06 * size.z, 0.35 * size.x), 0.1)
	area = Rect2(low.x, -high.z, maxf(size.x, 0.1), maxf(size.z, 0.1))
	var bottom := PackedFloat32Array()
	var top := PackedFloat32Array()
	bottom.resize(ACROSS * ALONG)
	top.resize(ACROSS * ALONG)
	bottom.fill(NOTHING)
	top.fill(-NOTHING)
	var reach := FREEBOARD * size.x
	var ends := waterline + (0.15 * minf(size.y, size.x) if cut_off else 0.0)
	for i in range(0, triangles.size() - 2, 3):
		_draw(triangles[i], triangles[i + 1], triangles[i + 2], reach, bottom, top)
	if cut_off:
		for i in bottom.size():
			bottom[i] = -draft if bottom[i] < ends - waterline + 0.3 else NOTHING
	# each row's sides are as high as what stands on its outline
	map.resize(ACROSS * ALONG * 2)
	var under := 0.0
	var first := ALONG
	var last := -1
	var widest := 0.0
	for row in ALONG:
		var from := -1
		var to := -1
		for x in ACROSS:
			if bottom[row * ACROSS + x] < 0.0:
				to = x
				if from < 0:
					from = x
		var side := 0.0
		if from >= 0:
			first = mini(first, row)
			last = row
			widest = maxf(widest, (to - from + 1) * area.size.x / ACROSS)
			for x in range(maxi(from - 1, 0), mini(from + 2, ACROSS)):
				side = maxf(side, top[row * ACROSS + x])
			for x in range(maxi(to - 1, 0), mini(to + 2, ACROSS)):
				side = maxf(side, top[row * ACROSS + x])
		for x in ACROSS:
			var i := row * ACROSS + x
			map[i * 2] = bottom[i]
			map[i * 2 + 1] = side
			if bottom[i] < 0.0:
				under = minf(under, bottom[i])
	if last < 0: # nothing under the water: a box
		first = 0
		last = ALONG - 1
		widest = area.size.x
		for i in ACROSS * ALONG:
			map[i * 2] = -draft
			map[i * 2 + 1] = maxf(high.y - waterline, 0.3)
		under = -draft
	draft = float(block.get("draft", -under))
	length = float(block.get("length", (last - first + 1) * area.size.y / ALONG))
	beam = float(block.get("beam", widest))
	middle = Vector2(area.position.x + area.size.x * 0.5, area.position.y + (first + last + 1) * 0.5 * area.size.y / ALONG)
	metacentric_height = float(block.get("metacentric_height", clampf(0.075 * beam, 0.3, 3.0)))
	_make_columns()


## One triangle into the map: the lowest and highest height over each cell.
func _draw(a: Vector3, b: Vector3, c: Vector3, reach: float, bottom: PackedFloat32Array, top: PackedFloat32Array) -> void:
	var low := minf(a.y, minf(b.y, c.y)) - waterline
	if low > reach:
		return
	var kx := ACROSS / area.size.x
	var ky := ALONG / area.size.y
	var p := Vector2((a.x - area.position.x) * kx - 0.5, (-a.z - area.position.y) * ky - 0.5)
	var q := Vector2((b.x - area.position.x) * kx - 0.5, (-b.z - area.position.y) * ky - 0.5)
	var r := Vector2((c.x - area.position.x) * kx - 0.5, (-c.z - area.position.y) * ky - 0.5)
	var x0 := maxi(ceili(minf(p.x, minf(q.x, r.x)) - 0.001), 0)
	var x1 := mini(floori(maxf(p.x, maxf(q.x, r.x)) + 0.001), ACROSS - 1)
	var y0 := maxi(ceili(minf(p.y, minf(q.y, r.y)) - 0.001), 0)
	var y1 := mini(floori(maxf(p.y, maxf(q.y, r.y)) + 0.001), ALONG - 1)
	if x0 > x1 or y0 > y1:
		return
	var u := q - p
	var v := r - p
	var det := u.x * v.y - u.y * v.x
	if absf(det) < 1e-6:
		return
	var za := a.y - waterline
	var zb := b.y - a.y
	var zc := c.y - a.y
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			var dx := x - p.x
			var dy := y - p.y
			var s := (dx * v.y - dy * v.x) / det
			var t := (u.x * dy - u.y * dx) / det
			if s < -0.001 or t < -0.001 or s + t > 1.001:
				continue
			var z := za + zb * s + zc * t
			var i := y * ACROSS + x
			if z < bottom[i]:
				bottom[i] = z
			if z > top[i]:
				top[i] = z


func _make_columns() -> void:
	var cell := area.size.x / ACROSS * area.size.y / ALONG
	var from := area.position
	var pitch := Vector2(area.size.x / COLUMNS_ACROSS, area.size.y / COLUMNS_ALONG)
	displaced = 0.0
	column_at.resize(COLUMNS)
	column_bottom.resize(COLUMNS)
	column_area.resize(COLUMNS)
	column_height.resize(COLUMNS)
	for row in COLUMNS_ALONG:
		for col in COLUMNS_ACROSS:
			var n := 0
			var depth := 0.0
			var at := Vector2.ZERO
			var side := 0.0
			for y in range(row * ALONG / COLUMNS_ALONG, (row + 1) * ALONG / COLUMNS_ALONG):
				for x in range(col * ACROSS / COLUMNS_ACROSS, (col + 1) * ACROSS / COLUMNS_ACROSS):
					var i := (y * ACROSS + x) * 2
					if map[i] < 0.0:
						n += 1
						depth -= map[i]
						at += Vector2(x + 0.5, y + 0.5)
						side += map[i + 1]
			var k := row * COLUMNS_ACROSS + col
			column_area[k] = n * cell
			if n > 0:
				column_at[k] = from + at / n * Vector2(area.size.x / ACROSS, area.size.y / ALONG)
				column_bottom[k] = -depth / n
				column_height[k] = depth / n + maxf(side / n, 0.1)
				displaced += depth * cell
			else:
				column_at[k] = from + pitch * Vector2(col + 0.5, row + 0.5)
	displaced = maxf(displaced, 0.01)


## The map as a picture for the shaders (red: underside, green: height of the sides).
func image() -> Image:
	return Image.create_from_data(ACROSS, ALONG, false, Image.FORMAT_RGF, map.to_byte_array())
