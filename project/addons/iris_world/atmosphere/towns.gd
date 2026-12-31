class_name IrisTowns
extends RefCounted
## Where the towns are, from the land cover in the query layer of the tileset (query/, contract/query.md of
## spain_tileset_generator): built-up places of some square kilometres, with their middle, size and height. Read once on
## a thread of its own; `towns` fills when it is done. For what hangs over towns: brown air (Atmosphere.town_haze).

## Share of built-up land from which a tile of about 500 m belongs to a town.
const BUILT := 0.3
## Smallest town (km2).
const SMALLEST := 2.0
## Tiles read at most: of larger tilesets every second, third... one in both directions.
const MOST_TILES := 16000

## Dictionaries, the largest first: latitude, longitude, height (of the ground, m above the ellipsoid), half_size (Vector2, m, to
## the east and north), area (km2), built (share, 0..1).
var towns: Array[Dictionary] = []
var loaded := false

var _task := -1
var _areas := {} # town index -> WeatherArea, for near()


## Starts reading the query layer of the tileset at this url (a tileset.json on this computer). False when it has none.
func load_from(url: String) -> bool:
	var folder := url.trim_prefix("file:///") if url.length() > 9 and url[9] == ":" else url.trim_prefix("file://")
	folder = ProjectSettings.globalize_path(folder).get_base_dir().path_join("query")
	if not FileAccess.file_exists(folder.path_join("index.json")):
		loaded = true
		return false
	finish()
	loaded = false
	_task = WorkerThreadPool.add_task(_read.bind(folder), false, "towns of the land cover")
	return true


## Waits for the thread (also before this object goes).
func finish() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)


## The towns whose air is worth drawing from here, nearest first, at most `most`: dictionaries with area (WeatherArea, round
## around the town) and strength (0..1, more over large towns).
func near(georeference: CesiumGeoreference, from: Vector3, most: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not loaded:
		return out
	for i in towns.size():
		if not _areas.has(i):
			var t := towns[i]
			var area := WeatherArea.new()
			area.latitude = t.latitude
			area.longitude = t.longitude
			area.half_size = t.half_size * 1.5 + Vector2(1500.0, 1500.0)
			area.edge = minf(area.half_size.x, area.half_size.y) * 0.8
			area.fog_base = t.height - 200.0
			area.fog_top = t.height + clampf(sqrt(t.area) * 130.0, 350.0, 1500.0)
			_areas[i] = area
		var a: WeatherArea = _areas[i]
		var strength := clampf(sqrt(towns[i].area / 60.0), 0.15, 1.0)
		var far := a.centre_in_engine(georeference).distance_to(from)
		if far < 20000.0 + 90000.0 * strength:
			out.append({"area": a, "strength": strength, "far": far / strength})
	out.sort_custom(func(a, b): return a.far < b.far)
	return out.slice(0, most)


# --- On the thread ----------------------------------------------------------------------------

func _read(folder: String) -> void:
	var files: Array[Dictionary] = [] # path, x, y, height, built (the classes that are)
	var level := [15]
	_read_index(folder, files, level)
	var step := ceili(sqrt(maxf(files.size() / float(MOST_TILES), 1.0)))
	var cells := {} # (x, y) of a tile -> [built share, height]
	for f in files:
		if f.x % step == 0 and f.y % step == 0:
			cells[Vector2i(f.x, f.y) / step] = [_built_share(f.path, f.built), f.height]
	_done.call_deferred(_towns_of(cells, level[0], step))


func _done(found: Array[Dictionary]) -> void:
	towns = found
	_areas.clear()
	loaded = true
	finish()


func _read_index(folder: String, files: Array[Dictionary], level: Array) -> void:
	var index: Variant = JSON.parse_string(FileAccess.get_file_as_string(folder.path_join("index.json")))
	if not index is Dictionary:
		return
	for other in index.get("areas", []):
		_read_index(folder.path_join(str(other)).simplify_path().get_base_dir(), files, level)
	if not index.has("tiles"):
		return
	level[0] = int(index.level)
	var built := {}
	for c in index.get("landcover", []):
		if str(c.name).to_lower() in ["built_up", "road"]:
			built[int(c.id)] = true
	for t in index.tiles:
		files.append({"path": folder.path_join("%d/%d/%d.bin" % [level[0], t[0], t[1]]), "x": int(t[0]), "y": int(t[1]),
				"height": float(t[2]), "built": built})


## Share of built-up land in the class grid of a tile.
static func _built_share(path: String, built: Dictionary) -> float:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() < 12 or file.get_buffer(4).get_string_from_ascii() != "IRQ1":
		return 0.0
	var size := file.get_32()
	var data := file.get_buffer(file.get_length() - 8).decompress(size, FileAccess.COMPRESSION_DEFLATE)
	if data.size() < 40:
		return 0.0
	var h := PackedInt64Array()
	for i in 10:
		h.append(data.decode_u32(i * 4))
	var grid := h[7]
	if grid == 0:
		return 0.0
	var at := 40
	for block in [24, 24, 6 * h[1], 3 * h[2] * h[8], h[2], 2 * h[2], 16 * h[3], 32 * h[4], 16 * h[5]]:
		at = (at + 7) / 8 * 8 + block
	at = (at + 7) / 8 * 8
	if at + grid * grid > data.size():
		return 0.0
	var n := 0
	for i in range(0, grid * grid, 3):
		n += 1 if built.has(data[at + i]) else 0
	return n / ceilf(grid * grid / 3.0)


## Joins neighbouring built-up tiles to towns.
static func _towns_of(cells: Dictionary, level: int, step: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var side := 180.0 / pow(2.0, level) * step # degrees
	var seen := {}
	for start in cells:
		if seen.has(start) or cells[start][0] < BUILT:
			continue
		var group: Array[Vector2i] = [start]
		seen[start] = true
		var i := 0
		while i < group.size():
			for y in range(-1, 2):
				for x in range(-1, 2):
					var next := group[i] + Vector2i(x, y)
					if cells.has(next) and not seen.has(next) and cells[next][0] >= BUILT:
						seen[next] = true
						group.append(next)
			i += 1
		var sum := Vector4.ZERO # x, y, height, share
		for c in group:
			sum += Vector4(c.x, c.y, cells[c][1], 1.0) * cells[c][0]
		var middle := Vector2(sum.x, sum.y) / sum.w
		var spread := Vector2.ZERO
		for c in group:
			spread += (Vector2(c) - middle) * (Vector2(c) - middle) * cells[c][0]
		var latitude := (middle.y + 0.5) * side - 90.0
		var metres := Vector2(cos(deg_to_rad(latitude)), 1.0) * side * 111320.0
		var area := group.size() * metres.x * metres.y * 1e-6
		if area < SMALLEST:
			continue
		var half := (spread / sum.w + Vector2(0.1, 0.1))
		out.append({"latitude": latitude, "longitude": (middle.x + 0.5) * side - 180.0, "height": sum.z / sum.w,
				"half_size": Vector2(sqrt(half.x), sqrt(half.y)) * 2.0 * metres, "area": area, "built": sum.w / group.size()})
	out.sort_custom(func(a, b): return a.area > b.area)
	return out
