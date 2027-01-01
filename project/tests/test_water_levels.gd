extends SceneTree
## Test of water that is not always as high: the tides of SeaTides, the floods of FloodWater, and what HAT/HOT queries answer there.
##   godot --headless --path project -s res://tests/test_water_levels.gd

const LAT := 43.545
const LON := -5.665
## Of the flood maps written here: metres across, cells.
const SIZE := 2000.0
const CELLS := 40


## Terrain of a level sea (at the geoid) over a sea floor 3 m deep, west of LON; land 2 m high in the east.
class Terrain extends HatHotService:
	var land := 2.0
	var floor_depth := 3.0

	func _cast_still(origin: PackedFloat64Array, direction: PackedFloat64Array, start: float, end: float, _mask: int, _foliage: float) -> Dictionary:
		var length := Vector3(direction[0], direction[1], direction[2]).length()
		var at := CesiumGeoreference.ecef_to_lla(origin[0], origin[1], origin[2])
		var level := Geoid.height(at[0], at[1])
		var surfaces := [[level + land, 1]] if at[1] > LON else [[level, TerrainQueryLayer.MASK_WATER], [level - floor_depth, 1]]
		for s: Array in surfaces:
			var far: float = at[2] - s[0] # straight down
			if far >= start and far <= end:
				return _moved({"node": null, "surface": -1, "class": s[1], "surface_material": "sand", "normal": Vector3.UP}, far, origin, direction) \
						.merged({"length": length})
		return {}


var _failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  ", "ok  " if ok else "FAIL", " ", what)
	if not ok:
		_failures += 1


func run() -> void:
	tides()
	await floods_and_heights()
	print("test_water_levels: %s" % ("passed" if _failures == 0 else "%d failures" % _failures))
	quit(1 if _failures > 0 else 0)


func tides() -> void:
	print("tides")
	var day := Time.get_unix_time_from_datetime_string("2026-03-20T00:00:00") # the highest spring tides of the year
	var range_of := func(lat: float, lon: float) -> Vector2:
		var low := INF
		var high := -INF
		for i in 25 * 6:
			var h := SeaTides.height(lat, lon, day + i * 600.0)
			low = minf(low, h)
			high = maxf(high, h)
		return Vector2(low, high)
	var north: Vector2 = range_of.call(43.55, -5.66)
	check(north.y - north.x > 3.5 and north.y - north.x < 5.2, "spring tide at Gijón: %.2f to %.2f m" % [north.x, north.y])
	var east: Vector2 = range_of.call(38.17, -0.48)
	check(east.y - east.x < 0.35, "hardly any in the Mediterranean: %.2f to %.2f m" % [east.x, east.y])
	check(is_nan(SeaTides.height(0.0, -150.0, day)), "none known in the middle of the Pacific")


func floods_and_heights() -> void:
	print("floods")
	var folder := "user://test_flood"
	DirAccess.make_dir_recursive_absolute(folder.path_join("flood"))
	var level := Geoid.height(LAT, LON)
	var heights := PackedFloat32Array()
	for row in CELLS:
		for column in CELLS: # dry in the northern half
			for h: float in [2.5, 3.0, 4.0]:
				heights.append(level + (h if row >= CELLS / 2 else -4.0))
	var file := FileAccess.open(folder.path_join("flood/levels.bin"), FileAccess.WRITE)
	file.store_buffer(heights.to_byte_array().compress(FileAccess.COMPRESSION_DEFLATE))
	file.close()
	Image.create(CELLS, CELLS, false, Image.FORMAT_RGB8).save_png(folder.path_join("flood/flow.png"))
	file = FileAccess.open(folder.path_join("flood/flood.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify({"version": 1, "levels": "levels.bin", "size": [CELLS, CELLS], "flow": "flow.png", "fastest": 4.0,
			"middle": [LON, LAT], "size_m": [SIZE, SIZE]}))
	file.close()
	var georeference := CesiumGeoreference.new()
	root.add_child(georeference)
	var origin := CesiumGeoreference.lla_to_ecef(LAT, LON, 0.0)
	georeference.set_ecef_x(origin[0])
	georeference.set_ecef_y(origin[1])
	georeference.set_ecef_z(origin[2])
	var water := FloodWater.new()
	water.georeference = georeference
	root.add_child(water)
	water._read(folder.path_join("flood/flood.json"))
	check(water.is_known(), "the maps are read")
	var south := LAT - 0.004
	check(is_nan(water.level_at(south, LON)), "no flood, no level")
	for pair: Array in [[1.0, 2.5], [1.5, 2.75], [2.0, 3.0], [3.0, 4.0], [0.5, 0.5]]:
		water.flood = pair[0]
		check(absf(water.level_at(south, LON) - level - pair[1]) < 0.01, "flood %.1f: %.2f m high" % [pair[0], water.level_at(south, LON) - level])
	check(is_nan(water.level_at(LAT + 1.0, LON)), "none beyond the maps")

	print("heights")
	water.flood = 0.0
	var ocean := Ocean.new() # not in the tree: only its tide counts
	ocean.add_to_group(&"ocean")
	ocean.set_process(false)
	var service := Terrain.new()
	service.georeference = georeference
	root.add_child(service)
	await process_frame
	var hot := func(lat: float, lon: float) -> float: return service.query_geodetic(lat, lon, level + 50.0).hot - Geoid.height(lat, lon)
	var north := LAT + 0.004
	var west := LON - 0.002
	var east := LON + 0.002
	check(absf(hot.call(north, west)) < 0.02, "the sea at its mean height")
	root.add_child(ocean)
	ocean.set_process(false)
	ocean.tide_now = 1.5
	check(absf(hot.call(north, west) - 1.5) < 0.02, "high tide: %.2f m" % hot.call(north, west))
	check(service.query_geodetic(north, west, level + 50.0).material == HatHotService.MaterialCode.water, "it is water")
	check(absf(hot.call(north, east) - 2.0) < 0.02, "the land stays as high")
	ocean.tide_now = -1.5
	check(absf(hot.call(north, west) + 1.5) < 0.02, "low tide: %.2f m" % hot.call(north, west))
	service.floor_depth = 1.0
	check(absf(hot.call(north, west) + 1.0) < 0.02, "the floor that it bares: %.2f m" % hot.call(north, west))
	check(service.query_geodetic(north, west, level + 50.0).material != HatHotService.MaterialCode.water, "it is no water")
	ocean.tide_now = 0.0
	water.flood = 2.0
	check(absf(hot.call(south, east) - 3.0) < 0.02, "flooded land: %.2f m" % hot.call(south, east))
	var hit := service.cast_ray(CesiumGeoreference.lla_to_ecef(south, east, level + 50.0), HatHotService._down(south, east), 0.0, 100.0)
	check(service.surface_id_of(hit) == "water" and not service.is_sea(hit), "its water is not the sea's")
	check(absf(hot.call(north, east) - 2.0) < 0.02, "land that stays dry")
	water.flood = 0.2
	check(absf(hot.call(south, east) - 2.0) < 0.02, "a flood still under the land")
