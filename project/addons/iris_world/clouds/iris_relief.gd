class_name IrisRelief
extends RefCounted
## Where mountains and the sea are, anywhere on Earth: for clouds that belong to a place, the lens clouds over mountains and the
## fog over the sea (VolumetricClouds). Two small maps that come with Iris (data/, made by tools/make_relief_data.py): Iberia and its
## surroundings at 900 m, the rest at 14 km. They are the same on every computer, whatever tiles it has loaded.
##
## The maps are read, and the windows for the shaders cut out of them, on a thread.

const DETAILED := "res://addons/iris_world/clouds/data/relief.png"
const WORLD := "res://addons/iris_world/clouds/data/world_relief.png"
const METRES_PER_DEGREE := 111320.0
## Of each map: pixels per degree, corner (west, north), metres of a step of the heights and of the distance to the coast.
const MAPS := [
	{"path": DETAILED, "step": 120.0, "corner": Vector2(-19.0, 48.0), "height": 16.0, "coast": 250.0},
	{"path": WORLD, "step": 8.0, "corner": Vector2(-180.0, 75.0), "height": 32.0, "coast": 4000.0},
]
## Side of the window of distances to the coast around the camera (pixels; of the detailed map 380 km from north to south).
const WINDOW := 412
## The camera has to move so far (share of the window) for the next one.
const AGAIN := 0.12

## Mountains are looked for so far from the camera (km), one in each square of this size, and stand so high over the land around.
const PEAK_REACH := 130.0
const PEAK_SQUARE := 16.0
const PEAK_LEAST := 220.0

var _images: Array[Image] = [null, null]
var _ready := false
var _task := -1
var _wanted := Vector2(INF, INF) # latitude, longitude of the window being cut out
# The window in use: its texture, the place of its middle, pixels per degree, metres of a step
var window: ImageTexture
var window_place := Vector2(INF, INF)
var window_corner := Vector2.ZERO # latitude, longitude of its upper left corner
var window_step := 120.0
var window_metres := 250.0
var _cut: Image
var _cut_map: Dictionary
var _cut_corner := Vector2.ZERO
var _peaks := {} # square of the camera -> Array of peaks
var _found := {} # the same, from the thread


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)


## Starts to read the maps, or takes what a thread has finished. True when heights and coasts can be asked for.
func prepare() -> bool:
	if _task >= 0 and WorkerThreadPool.is_task_completed(_task):
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		_ready = _images[0] != null and _images[1] != null
		if _cut != null:
			window = ImageTexture.create_from_image(_cut)
			window_step = _cut_map.step
			window_metres = _cut_map.coast
			window_place = _wanted
			window_corner = _cut_corner
			_cut = null
		if not _found.is_empty():
			if _peaks.size() > 8:
				_peaks.clear()
			_peaks.merge(_found)
			_found = {}
	elif _task < 0 and not _ready and FileAccess.file_exists(DETAILED):
		_task = WorkerThreadPool.add_task(_open, false, "Map of mountains and coasts")
	return _ready


## Reads the maps now (tests).
func open_now() -> bool:
	_open()
	_ready = _images[0] != null and _images[1] != null
	return _ready


func _open() -> void:
	for i in 2:
		if _images[i] != null:
			continue
		var image := Image.new()
		if image.load_png_from_buffer(FileAccess.get_file_as_bytes(MAPS[i].path)) == OK:
			image.convert(Image.FORMAT_LA8)
			_images[i] = image


func _pixel(map: int, latitude: float, longitude: float) -> Vector2i:
	var m: Dictionary = MAPS[map]
	return Vector2i(floori(wrapf(longitude - m.corner.x, 0.0, 360.0) * m.step), floori((m.corner.y - latitude) * m.step))


## The finest map that knows a place.
func _map_of(latitude: float, longitude: float) -> int:
	var p := _pixel(0, latitude, longitude)
	return 0 if Rect2i(Vector2i.ZERO, _images[0].get_size()).has_point(p) else 1


func _value(map: int, p: Vector2i) -> Color:
	var image := _images[map]
	if p.y < 0 or p.y >= image.get_height():
		return Color(0.0, 0.0, 0.0, 128.0 / 255.0)
	if map == 1:
		p.x = posmod(p.x, image.get_width())
	return image.get_pixelv(p.clamp(Vector2i.ZERO, image.get_size() - Vector2i.ONE))


## Height of the land (m above the sea; 0 at sea).
func height_at(latitude: float, longitude: float) -> float:
	if not _ready:
		return 0.0
	var map := _map_of(latitude, longitude)
	return roundf(_value(map, _pixel(map, latitude, longitude)).r * 255.0) * float(MAPS[map].height)


## Metres to the coast: above 0 on land, below 0 at sea.
func coast_at(latitude: float, longitude: float) -> float:
	if not _ready:
		return 0.0
	var map := _map_of(latitude, longitude)
	return (roundf(_value(map, _pixel(map, latitude, longitude)).a * 255.0) - 128.0) * float(MAPS[map].coast)


## Cuts out the window around a place when the last one was for another. Its texture is `window`, null until the first is there.
func look_around(latitude: float, longitude: float) -> void:
	if not prepare() or _task >= 0:
		return
	var map := _map_of(latitude, longitude)
	var away := Vector2(latitude - window_place.x, wrapf(longitude - window_place.y, -180.0, 180.0) * cos(deg_to_rad(latitude)))
	if window != null and MAPS[map].step == window_step and away.length() * window_step < WINDOW * AGAIN:
		return
	_wanted = Vector2(latitude, longitude)
	_task = WorkerThreadPool.add_task(_cut_out.bind(map), false, "Coasts around the camera")


## Distances to the coast as they are, in a square that is WINDOW pixels high and wide.
func _cut_out(map: int) -> void:
	var image := _images[map]
	var size := image.get_size()
	var from := _pixel(map, _wanted.x, _wanted.y) - Vector2i(WINDOW / 2, WINDOW / 2)
	# In the east-west direction a degree is shorter: the window takes what it covers, the shader knows the latitude
	var out := Image.create_empty(WINDOW, WINDOW, false, Image.FORMAT_LA8)
	out.fill(Color(0.0, 0.0, 0.0, 128.0 / 255.0 if map == 1 else 0.0))
	out.blit_rect(image, Rect2i(from, Vector2i(WINDOW, WINDOW)), Vector2i.ZERO)
	if map == 1: # across the 180th meridian
		out.blit_rect(image, Rect2i(from + Vector2i(size.x, 0), Vector2i(WINDOW, WINDOW)), Vector2i.ZERO)
		out.blit_rect(image, Rect2i(from - Vector2i(size.x, 0), Vector2i(WINDOW, WINDOW)), Vector2i.ZERO)
	_cut_map = MAPS[map]
	_cut_corner = Vector2(_cut_map.corner.y - from.y / _cut_map.step, _cut_map.corner.x + from.x / _cut_map.step)
	out.convert(Image.FORMAT_RGBA8)
	_cut = out


## The mountains around a place that make the wind rise, the most prominent first: dictionaries with latitude, longitude,
## height (m above the sea) and over (m above the land around). The same for all places of one square of half a degree. Empty
## while a thread looks for them.
func peaks_around(latitude: float, longitude: float) -> Array[Dictionary]:
	var none: Array[Dictionary] = []
	var ready := prepare()
	var square := Vector2i(floori(latitude * 2.0), floori(longitude * 2.0))
	if _peaks.has(square):
		return _peaks[square]
	if ready and _task < 0:
		_task = WorkerThreadPool.add_task(func() -> void: _found = {square: _find_peaks((square.x + 0.5) * 0.5, (square.y + 0.5) * 0.5)},
				false, "Mountains around the camera")
	return none


func _find_peaks(latitude: float, longitude: float) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	var high := PEAK_SQUARE / 111.32
	var wide := high / maxf(cos(deg_to_rad(latitude)), 0.1)
	# On a grid of the Earth, so that neighbours find the same mountains
	var n := ceili(PEAK_REACH / PEAK_SQUARE)
	var middle := Vector2i(floori(latitude / high), floori(longitude / wide))
	for y in range(middle.x - n, middle.x + n + 1):
		for x in range(middle.y - n, middle.y + n + 1):
			var map := _map_of((y + 0.5) * high, (x + 0.5) * wide)
			var from := _pixel(map, (y + 1) * high, x * wide)
			var to := _pixel(map, y * high, (x + 1) * wide)
			var best := Vector2i(-1, -1)
			var top := 0.0
			for py in range(from.y, maxi(to.y, from.y + 1)):
				for px in range(from.x, maxi(to.x, from.x + 1)):
					var h := _value(map, Vector2i(px, py)).r
					if h > top:
						top = h
						best = Vector2i(px, py)
			if best.x < 0:
				continue
			var m: Dictionary = MAPS[map]
			var at := Vector2(m.corner.y - (best.y + 0.5) / m.step, m.corner.x + (best.x + 0.5) / m.step)
			# The land around it, 12 km away
			var around := 0.0
			for i in 12:
				var way := Vector2.from_angle(TAU * i / 12.0) * 12.0 / 111.32
				around += _value(map, _pixel(map, at.x + way.y, at.y + way.x * wide / high)).r / 12.0
			var over := (top - around) * 255.0 * float(m.height)
			if over >= PEAK_LEAST:
				found.append({"latitude": at.x, "longitude": at.y, "height": top * 255.0 * float(m.height), "over": over})
	found.sort_custom(func(a, b): return a.over > b.over)
	# One cloud for a mountain that two squares share
	var out: Array[Dictionary] = []
	for p in found:
		if out.all(func(o): return Vector2(o.latitude - p.latitude, (o.longitude - p.longitude) * high / wide).length() * 111.32 > PEAK_SQUARE):
			out.append(p)
	return out
