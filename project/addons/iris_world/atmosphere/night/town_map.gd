extends RefCounted
## Where towns shine at night, as satellites see it: the light that goes up from the ground (nW/cm2/sr, a mean of clear nights
## of VIIRS), and how high the ground is there. Iberia and its surroundings at 15 seconds of arc, the rest of the world at 4 minutes.
## Made by tools/make_night_sky_data.py; data/CREDITS.md says from what. Any thread, once open() is done.

const DETAILED := "res://addons/iris_world/atmosphere/data/town_lights.png"
const WORLD := "res://addons/iris_world/atmosphere/data/world_lights.png"
## Pixels per degree, and the corner (west, north).
const DETAILED_STEP := 240.0
const DETAILED_CORNER := Vector2(-19.0, 48.0)
const WORLD_STEP := 15.0
const WORLD_CORNER := Vector2(-180.0, 75.0)
const HEIGHT_STEP := 16.0 # m

var _detailed: PackedByteArray
var _detailed_size := Vector2i.ZERO
var _world: PackedByteArray
var _world_size := Vector2i.ZERO
var _light := PackedFloat32Array() # of the 256 steps


func _init() -> void:
	for i in 256:
		_light.append((pow(1.0 + 4.0 * 2000.0, i / 255.0) - 1.0) / 4.0)


## Reads the pictures (about a third of a second). False when they are not there.
func open() -> bool:
	var image := _read(DETAILED, Image.FORMAT_LA8)
	if image != null:
		_detailed = image.get_data()
		_detailed_size = image.get_size()
	image = _read(WORLD, Image.FORMAT_L8)
	if image != null:
		_world = image.get_data()
		_world_size = image.get_size()
	return not _world.is_empty()


static func _read(path: String, format: Image.Format) -> Image:
	var image := Image.new()
	if not FileAccess.file_exists(path) or image.load_png_from_buffer(FileAccess.get_file_as_bytes(path)) != OK:
		return null
	image.convert(format)
	return image


## The pixel of the detailed map at a place, or (-1, -1) outside of it.
func pixel(latitude: float, longitude: float) -> Vector2i:
	var p := Vector2i(floori((longitude - DETAILED_CORNER.x) * DETAILED_STEP), floori((DETAILED_CORNER.y - latitude) * DETAILED_STEP))
	return p if Rect2i(Vector2i.ZERO, _detailed_size).has_point(p) else Vector2i(-1, -1)


## Its middle: latitude, longitude.
static func place_of(p: Vector2i) -> Vector2:
	return Vector2(DETAILED_CORNER.y - (p.y + 0.5) / DETAILED_STEP, DETAILED_CORNER.x + (p.x + 0.5) / DETAILED_STEP)


## Kilometres between two places.
static func distance_km(lat0: float, lon0: float, lat1: float, lon1: float) -> float:
	return Vector2(lat1 - lat0, (lon1 - lon0) * cos(deg_to_rad(lat0))).length() * 111.2


## Light (nW/cm2/sr) and height (m above the ellipsoid) of a pixel of the detailed map.
func light_of(p: Vector2i) -> float:
	return _light[_detailed[(p.y * _detailed_size.x + p.x) * 2]] if Rect2i(Vector2i.ZERO, _detailed_size).has_point(p) else 0.0


func height_of(p: Vector2i) -> float:
	return _detailed[(p.y * _detailed_size.x + p.x) * 2 + 1] * HEIGHT_STEP


## Light at a place anywhere.
func light_at(latitude: float, longitude: float) -> float:
	var p := pixel(latitude, longitude)
	if p.x >= 0:
		return light_of(p)
	var x := posmod(floori((longitude - WORLD_CORNER.x) * WORLD_STEP), maxi(_world_size.x, 1))
	var y := floori((WORLD_CORNER.y - latitude) * WORLD_STEP)
	return _light[_world[y * _world_size.x + x]] if y >= 0 and y < _world_size.y else 0.0
