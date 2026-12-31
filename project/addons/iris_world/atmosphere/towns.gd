class_name IrisTowns
extends RefCounted
## The larger towns around the camera, with their middle, size and height, from the map of the lights that satellites see
## (night/town_map.gd): for what hangs over towns by day too, the brown air (Atmosphere.town_haze). Worked out on a thread
## of its own, again when the camera has moved far. NightLights uses the same map.

const TownMap := preload("night/town_map.gd")

## Light of a pixel (about 400 m) that belongs to a town (nW/cm2/sr): villages and roads have less.
const LIT := 12.0
## Smallest town (km2).
const SMALLEST := 3.0
## Towns are looked for this far (km) from the camera, and again after half of the difference to what is drawn (near).
const REACH_KM := 130.0
const AGAIN_KM := 25.0

## Dictionaries, the largest first: latitude, longitude, height (of the ground, m above the ellipsoid), half_size (Vector2, m, to
## the east and north), area (km2).
var towns: Array[Dictionary] = []
## The map, null until its pictures are read.
var map: TownMap

var _opening: TownMap
var _found: Array[Dictionary] = []
var _task := -1
var _looks := false # the task looks for towns (else it reads the map)
var _around := Vector2(1000.0, 1000.0) # latitude, longitude that `towns` is for
var _areas := {} # index in towns -> WeatherArea, for near()


## The map, or null while its pictures are being read: ask again in a later frame.
func get_map() -> TownMap:
	_collect()
	if map == null and _task < 0:
		_opening = TownMap.new()
		_looks = false
		_task = WorkerThreadPool.add_task(func() -> void: _opening.open(), false, "Map of the lights of towns")
	return map


## Looks for the towns around a place when the last ones were for another. True when `towns` is for here.
func look_around(latitude: float, longitude: float) -> bool:
	if get_map() == null:
		return false
	if TownMap.distance_km(latitude, longitude, _around.x, _around.y) < AGAIN_KM:
		return _task < 0
	if _task < 0:
		_around = Vector2(latitude, longitude)
		_looks = true
		_task = WorkerThreadPool.add_task(_look.bind(latitude, longitude), false, "Towns of the map of lights")
	return false


func _collect() -> void:
	if _task < 0 or not WorkerThreadPool.is_task_completed(_task):
		return
	WorkerThreadPool.wait_for_task_completion(_task)
	_task = -1
	if _looks:
		towns = _found
		_areas.clear()
	else:
		map = _opening


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)


## The towns whose air is worth drawing from here, nearest first, at most `most`: dictionaries with area (WeatherArea, round
## around the town) and strength (0..1, more over large towns).
func near(georeference: CesiumGeoreference, from: Vector3, most: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for i in towns.size():
		if not _areas.has(i):
			var t := towns[i]
			var area := WeatherArea.new()
			area.latitude = t.latitude
			area.longitude = t.longitude
			area.half_size = t.half_size * 1.9 + Vector2(2500.0, 2500.0)
			area.edge = minf(area.half_size.x, area.half_size.y)
			area.fog_base = t.height - 200.0
			area.fog_top = t.height + clampf(sqrt(t.area) * 130.0, 350.0, 1500.0)
			_areas[i] = area
		var a: WeatherArea = _areas[i]
		var strength := clampf(sqrt(towns[i].area / 60.0), 0.15, 1.0)
		var far := a.centre_in_engine(georeference).distance_to(from)
		if far < 20000.0 + 80000.0 * strength:
			out.append({"area": a, "strength": strength, "far": far / strength})
	out.sort_custom(func(a, b): return a.far < b.far)
	return out.slice(0, most)


# --- On the thread ----------------------------------------------------------------------------

func _look(latitude: float, longitude: float) -> void:
	var out: Array[Dictionary] = []
	_found = out
	var middle := map.pixel(latitude, longitude)
	if middle.x < 0:
		return # only the detailed map is fine enough
	var high := ceili(REACH_KM / 111.2 * TownMap.DETAILED_STEP)
	var wide := ceili(high / maxf(cos(deg_to_rad(latitude)), 0.1))
	var lit := {} # pixel -> true: not in a town yet
	for y in range(middle.y - high, middle.y + high + 1):
		for x in range(middle.x - wide, middle.x + wide + 1):
			if map.light_of(Vector2i(x, y)) >= LIT:
				lit[Vector2i(x, y)] = true
	for start: Vector2i in lit.keys():
		if not lit.erase(start):
			continue
		var group: Array[Vector2i] = [start]
		var i := 0
		while i < group.size():
			for step in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
				if lit.erase(group[i] + step):
					group.append(group[i] + step)
			i += 1
		var town := _town_of(group)
		if town.area >= SMALLEST:
			out.append(town)
	out.sort_custom(func(a, b): return a.area > b.area)


func _town_of(group: Array[Vector2i]) -> Dictionary:
	var sum := Vector2.ZERO
	var height := 0.0
	for p in group:
		sum += Vector2(p)
		height += map.height_of(p)
	var middle := sum / group.size()
	var spread := Vector2.ZERO
	for p in group:
		spread += (Vector2(p) - middle) * (Vector2(p) - middle)
	spread = spread / group.size() + Vector2(0.1, 0.1)
	var latitude := TownMap.DETAILED_CORNER.y - (middle.y + 0.5) / TownMap.DETAILED_STEP
	var metres := Vector2(cos(deg_to_rad(latitude)), 1.0) * 111320.0 / TownMap.DETAILED_STEP
	return {"latitude": latitude, "longitude": TownMap.DETAILED_CORNER.x + (middle.x + 0.5) / TownMap.DETAILED_STEP,
			"height": height / group.size(), "half_size": Vector2(sqrt(spread.x), sqrt(spread.y)) * 2.0 * metres,
			"area": group.size() * metres.x * metres.y * 1e-6}
