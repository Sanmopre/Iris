class_name BirdSurvey
extends RefCounted
## What is around a place, for the birds that fly there: how high the ground, roofs and trees are on a grid of points, and what is there.
## The points are looked at a few at a time (Birds gives all surveys one budget per frame), so a survey takes some frames.

const ABOVE := 250.0
const BELOW := 250.0

var size := 0          # points along one side
var step := 0.0        # metres between them
var done := false
var found := 0         # points where there is ground
var tops := PackedFloat32Array() # above the middle (m), NAN where nothing is known
var surfaces: PackedStringArray = [] # SurfaceMaterials ids
var built := 0.0       # share of points on something built: roofs, streets, squares
var water := 0.0
var _group: BirdGroup
var _next := 0


func _init(group: BirdGroup, points: int, spacing: float) -> void:
	_group = group
	size = points
	step = spacing
	tops.resize(points * points)
	surfaces.resize(points * points)


## Looks at the next points until the time (Time.get_ticks_usec) is over. True when all are done.
func work(until: int) -> bool:
	while _next < size * size:
		if Time.get_ticks_usec() > until:
			return false
		var hit := look(_group, at(_next))
		tops[_next] = hit.y
		surfaces[_next] = hit.surface
		_next += 1
	var town := 0
	var wet := 0
	found = 0
	for i in size * size:
		if is_nan(tops[i]):
			continue
		found += 1
		if surfaces[i] in BUILT:
			town += 1
		elif surfaces[i] == "water":
			wet += 1
	built = float(town) / maxi(found, 1)
	water = float(wet) / maxi(found, 1)
	done = true
	return true

const BUILT: PackedStringArray = ["asphalt", "brick", "concrete", "glass", "metal_sheet", "plaster", "roof_tile", "stone", "stone_paving", "road_paint", "solar_panel"]


func at(i: int) -> Vector2:
	return (Vector2(i % size, i / size) - Vector2.ONE * (size - 1) * 0.5) * step


## Start again (the terrain was not loaded).
func again() -> void:
	_next = 0
	done = false


## The highest thing at a place of the group: {"y": m or NAN, "surface": id}.
static func look(group: BirdGroup, p: Vector2) -> Dictionary:
	var service := group.birds.hat_hot_service
	if service == null:
		return {"y": NAN, "surface": ""}
	var from := group.frame * Vector3(p.x, ABOVE, p.y)
	var down := -group.frame.y
	var hit := service.cast_ray(PackedFloat64Array([group.ecef[0] + from.x, group.ecef[1] + from.y, group.ecef[2] + from.z]),
			PackedFloat64Array([down.x, down.y, down.z]), 0.0, ABOVE + BELOW)
	return {"y": NAN, "surface": ""} if hit.is_empty() else {"y": ABOVE - float(hit.range), "surface": service.surface_id_of(hit)}


## Height of what stands at a place, between the points; outside: as at the edge.
func top(x: float, z: float) -> float:
	var u := clampf(x / step + (size - 1) * 0.5, 0.0, size - 1.001)
	var v := clampf(z / step + (size - 1) * 0.5, 0.0, size - 1.001)
	var i := int(u)
	var j := int(v)
	var k := j * size + i
	return lerpf(lerpf(_known(k), _known(k + 1), u - i), lerpf(_known(k + size), _known(k + size + 1), u - i), v - j)


func _known(k: int) -> float:
	return 0.0 if is_nan(tops[k]) else tops[k]


## The height that most of the area is above: the streets of a town.
func lowest() -> float:
	var known: Array[float] = []
	for y in tops:
		if not is_nan(y):
			known.append(y)
	known.sort()
	return known[known.size() / 5] if not known.is_empty() else 0.0


## The highest point of all (m above the middle).
func highest() -> float:
	var best := -INF
	for y in tops:
		best = maxf(best, y) if not is_nan(y) else best
	return best if best > -INF else 0.0
