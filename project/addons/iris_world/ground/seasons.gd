class_name Seasons
extends Node
## The time of the year, taken from the date of the CelestialClock: meadows are green in spring and straw in summer, fields
## are sown, ripen and are ploughed, broad-leaved trees turn yellow, lose their leaves and get new ones.
##
## - The calendar (CALENDAR) is that of inner Spain. Latitude moves it, the Atlantic north keeps its summer green, and south of
##   the equator it runs half a year later.
## - Where a tileset has measured greenness (seasons/seasons.json: twelve months of Sentinel-2, spain_tileset_generator), the
##   ground follows it field by field instead: irrigated land stays green in August, fallow land stays bare in April.
## - GroundDetail tints the terrain's photo with it, GroundCover grows its grass by it. The leaves of the tileset's trees and
##   crops get their lines here (TileMaterials), by the names of their materials (meta "plant_name" of the loader).
## - Everything follows from the date and the place, so several computers that show one scene agree.

const Shaders := preload("seasons_shaders.gd")
const SurfaceShader := preload("res://addons/cesium_godot/atmosphere/surface_shader.gd")

## Values at the middle of each month, January first.
const CALENDAR := {
	&"grass_green": [0.72, 0.80, 0.92, 1.0, 0.88, 0.38, 0.08, 0.04, 0.07, 0.35, 0.62, 0.70],
	&"grass_height": [0.18, 0.22, 0.38, 0.72, 1.0, 0.95, 0.78, 0.62, 0.5, 0.32, 0.2, 0.17],
	&"flowers": [0.0, 0.06, 0.3, 0.8, 1.0, 0.4, 0.05, 0.02, 0.03, 0.05, 0.02, 0.0],
	&"crop_green": [0.42, 0.62, 0.95, 1.0, 0.78, 0.15, 0.03, 0.02, 0.02, 0.04, 0.14, 0.3],
	&"crop_gold": [0.0, 0.0, 0.0, 0.0, 0.25, 0.95, 1.0, 0.9, 0.6, 0.2, 0.05, 0.0],
	&"crop_bare": [0.45, 0.25, 0.05, 0.0, 0.0, 0.0, 0.05, 0.1, 0.35, 0.85, 0.8, 0.6],
	&"crop_height": [0.12, 0.2, 0.4, 0.75, 1.0, 1.0, 0.22, 0.16, 0.1, 0.0, 0.04, 0.08],
	&"summer_crop": [0.0, 0.0, 0.0, 0.08, 0.35, 0.75, 1.0, 1.0, 0.85, 0.3, 0.0, 0.0],
	&"under_trees": [0.55, 0.68, 0.82, 0.78, 0.45, 0.15, 0.05, 0.04, 0.06, 0.18, 0.4, 0.5],
	&"leaves": [0.0, 0.0, 0.1, 0.7, 1.0, 1.0, 1.0, 1.0, 1.0, 0.95, 0.5, 0.05],
	&"autumn": [1.0, 1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.03, 0.12, 0.55, 1.0, 1.0],
	&"fresh": [0.0, 0.0, 1.0, 1.0, 0.55, 0.15, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0],
	&"blossom": [0.0, 0.45, 1.0, 0.15, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0],
	&"fallen": [0.65, 0.55, 0.45, 0.32, 0.22, 0.16, 0.12, 0.12, 0.18, 0.45, 0.95, 0.85],
}

## Broad-leaved trees and shrubs that lose their leaves: part of the material's name -> their autumn colour, the share of dry
## leaves that stays on through the winter.
const DECIDUOUS := {
	"oak": [Color(0.62, 0.36, 0.13), 0.22], "birch": [Color(0.86, 0.62, 0.12), 0.0], "lime": [Color(0.82, 0.62, 0.14), 0.0],
	"hackberry": [Color(0.78, 0.58, 0.16), 0.0], "poplar": [Color(0.90, 0.66, 0.10), 0.0], "plane": [Color(0.68, 0.46, 0.18), 0.06],
	"elm": [Color(0.80, 0.58, 0.14), 0.0], "ash": [Color(0.80, 0.60, 0.18), 0.0], "maple": [Color(0.80, 0.32, 0.10), 0.0],
	"chestnut": [Color(0.72, 0.44, 0.14), 0.05], "beech": [Color(0.74, 0.38, 0.12), 0.15], "willow": [Color(0.80, 0.68, 0.24), 0.0],
	"alder": [Color(0.52, 0.42, 0.16), 0.0], "cherry": [Color(0.78, 0.34, 0.14), 0.0], "plum": [Color(0.62, 0.24, 0.16), 0.0],
	"almond": [Color(0.72, 0.50, 0.20), 0.0], "fruit": [Color(0.74, 0.48, 0.18), 0.0], "vine": [Color(0.70, 0.26, 0.10), 0.0],
	"mulberry": [Color(0.84, 0.70, 0.16), 0.0], "acacia": [Color(0.84, 0.70, 0.20), 0.0], "robinia": [Color(0.84, 0.70, 0.20), 0.0],
	"sophora": [Color(0.82, 0.68, 0.20), 0.0], "walnut": [Color(0.70, 0.54, 0.18), 0.0], "fig": [Color(0.78, 0.66, 0.20), 0.0],
	"judas": [Color(0.80, 0.62, 0.18), 0.0], "melia": [Color(0.84, 0.70, 0.18), 0.0], "deciduous": [Color(0.74, 0.50, 0.16), 0.04],
}
## Names with one of these stay green, whatever else is in them ("holm_oak").
const EVERGREEN := ["holm", "cork", "kermes", "pine", "fir", "cypress", "olive", "privet", "orange", "citrus", "palm", "juniper",
	"cedar", "eucalypt", "magnolia", "laurel", "rockrose", "ivy", "hedge"]
const BLOSSOM := ["fruit", "almond", "cherry", "plum"]
## Crops: part of the name -> kind of growth (GROWTH).
const FIELDS := {"wheat": 1, "barley": 1, "stubble": 2, "maize": 3, "sunflower": 3, "dry_grass": 4, "weed": 4}
enum Growth { NONE, CEREAL, STUBBLE, SUMMER, WILD }

## A tileset's own measurements of the year: this file beside its tileset.json.
const FILE := "seasons/seasons.json"

@export var clock: CelestialClock
@export var georeference: Node3D
@export var tileset: Node3D
@export var enabled := true:
	set(value):
		enabled = value
		if _tile_materials != null:
			_tile_materials.update()
## How strongly the colour of the photo follows the season (0 = the photo as it was taken).
@export_range(0.0, 1.0) var strength := 1.0
## Day of the year (1..366) to show whatever the date is; 0: the clock's.
@export_range(0, 366) var fixed_day := 0

## What the calendar says now, by the names of CALENDAR.
var now := {}

var _tile_materials: TileMaterials
var _told := {}
var _fields: Texture2DArray
var _fields_place := {} # {ecef, axes, size}: the picture's middle and its side lengths (m)
var _fields_url := ""
static var _globals_added := false
static var _none: Texture2DArray


func _ready() -> void:
	add_to_group(&"seasons")
	process_priority = 126 # before GroundDetail and GroundCover
	if clock == null:
		clock = get_tree().get_first_node_in_group(&"celestial_clock") as CelestialClock
	now = calendar(_day(), _latitude())
	if RenderingServer.get_rendering_device() == null:
		return
	register_globals()
	_tile_materials = TileMaterials.share(self, tileset, -12) # before the wind moves the leaves


func _exit_tree() -> void:
	if is_instance_valid(_tile_materials):
		_tile_materials.leave(self)
		RenderingServer.global_shader_parameter_set(&"season_grass", Vector4.ZERO)
	_tile_materials = null


static func register_globals() -> void:
	if _globals_added:
		return
	_globals_added = true
	_none = Texture2DArray.new()
	_none.create_from_images([Image.create(1, 1, false, Image.FORMAT_L8)])
	for key in Shaders.GLOBALS:
		var value: Variant = Vector4.ZERO
		match Shaders.GLOBALS[key]:
			RenderingServer.GLOBAL_VAR_TYPE_MAT4: value = Projection.IDENTITY
			RenderingServer.GLOBAL_VAR_TYPE_SAMPLER2DARRAY: value = _none.get_rid()
		RenderingServer.global_shader_parameter_add(key, Shaders.GLOBALS[key], value)


## The values of CALENDAR on a day of the year at a latitude.
static func calendar(day: float, latitude: float) -> Dictionary:
	if latitude < 0.0:
		day += 182.6
		latitude = -latitude
	# Spring comes about 3 days later with every degree away from the equator, autumn as much sooner
	var late := clampf((latitude - 40.4) * 3.0, -30.0, 40.0)
	var out := {}
	for key in CALENDAR:
		# (the year's two halves are pushed apart: nothing moves at the turn of the year and at midsummer)
		var moved := day - late * sin(day / 365.25 * TAU)
		var month := fposmod(moved / 30.4375 - 0.5, 12.0)
		var i := int(month)
		out[key] = lerpf(CALENDAR[key][i], CALENDAR[key][(i + 1) % 12], month - i)
	# The Atlantic north has rain in summer, too
	var rainy := smoothstep(42.7, 43.3, latitude)
	out.grass_green = lerpf(out.grass_green, maxf(out.grass_green, 0.85), rainy)
	out.under_trees = lerpf(out.under_trees, maxf(out.under_trees, 0.8), rainy)
	return out


func _day() -> float:
	if fixed_day > 0:
		return fixed_day
	var t := clock.unix_time if clock != null else Time.get_unix_time_from_system()
	var year := int(Time.get_date_dict_from_unix_time(int(t)).year)
	return (t - Time.get_unix_time_from_datetime_string("%04d-01-01T00:00:00" % year)) / 86400.0 + 1.0


func _latitude() -> float:
	if georeference == null:
		return 40.4
	return GeoViewCamera.ecef_to_lla(georeference.get(&"ecefX"), georeference.get(&"ecefY"), georeference.get(&"ecefZ"))[0]


func _process(_delta: float) -> void:
	now = calendar(_day(), _latitude())
	if _tile_materials == null:
		return
	_look_for_fields()
	var on := strength if enabled else 0.0
	_tell(&"season_grass", Vector4(now.grass_green, now.grass_height, now.flowers, on))
	_tell(&"season_crops", Vector4(now.crop_green, now.crop_gold, now.crop_bare, now.under_trees))
	_tell(&"season_leaves", Vector4(now.leaves, now.autumn, now.fresh, now.fallen))
	_tell(&"season_growing", Vector4(now.crop_height, now.summer_crop, now.blossom, 0.0))
	if _fields != null and georeference != null:
		var turn: Basis = georeference.get_tx_ecef_to_engine().basis.orthonormalized()
		var e: PackedFloat64Array = _fields_place.ecef
		var middle := turn * Vector3(e[0] - georeference.get(&"ecefX"), e[1] - georeference.get(&"ecefY"), e[2] - georeference.get(&"ecefZ"))
		var place := Transform3D((turn * (_fields_place.axes as Basis)).orthonormalized(), middle)
		var size: Vector2 = _fields_place.size
		RenderingServer.global_shader_parameter_set(&"season_fields_frame", Projection(
				Transform3D(Basis.from_scale(Vector3(1.0 / size.x, 1.0, 1.0 / size.y)), Vector3(0.5, 0.0, 0.5)) * place.affine_inverse()))
		var month := fposmod(_day() / 30.4375 - 0.5, 12.0)
		_tell(&"season_fields_when", Vector4(int(month), (int(month) + 1) % 12, month - int(month), 1.0 if enabled else 0.0))


func _tell(what: StringName, value: Vector4) -> void:
	if _told.get(what) != value:
		_told[what] = value
		RenderingServer.global_shader_parameter_set(what, value)


# --- Measured greenness -------------------------------------------------------------------------

## The pictures beside the tileset (a folder; over the web the calendar alone counts).
func _look_for_fields() -> void:
	var url := str(tileset.get(&"url")) if tileset != null and &"url" in tileset else ""
	if url == _fields_url:
		return
	_fields_url = url
	_fields = null
	_tell(&"season_fields_when", Vector4.ZERO)
	var folder := url.get_base_dir()
	if url == "" or url.begins_with("http") or not FileAccess.file_exists(folder.path_join(FILE)):
		return
	var said: Variant = JSON.parse_string(FileAccess.get_file_as_string(folder.path_join(FILE)))
	if not said is Dictionary or int(said.get("version", 0)) != 1 or said.get("months", []).size() != 12:
		push_warning("Seasons: %s is not of version 1" % folder.path_join(FILE))
		return
	var images: Array[Image] = []
	for file in said.months:
		var image := Image.load_from_file(folder.path_join(FILE).get_base_dir().path_join(str(file)))
		if image == null or (not images.is_empty() and image.get_size() != images[0].get_size()):
			push_warning("Seasons: cannot read %s" % file)
			return
		image.convert(Image.FORMAT_L8)
		images.append(image)
	_fields = Texture2DArray.new()
	_fields.create_from_images(images)
	var lat := float(said.middle[1])
	var lon := float(said.middle[0])
	_fields_place = {"ecef": CesiumGeoreference.lla_to_ecef(lat, lon, 0.0), "axes": _axes(lat, lon), "size": Vector2(said.size_m[0], said.size_m[1])}
	RenderingServer.global_shader_parameter_set(&"season_fields", _fields.get_rid())


## East, up and south at a place, in Earth-centred coordinates.
static func _axes(lat: float, lon: float) -> Basis:
	var f := deg_to_rad(lat)
	var l := deg_to_rad(lon)
	var east := Vector3(-sin(l), cos(l), 0.0)
	var up := Vector3(cos(f) * cos(l), cos(f) * sin(l), sin(f))
	return Basis(east, up, east.cross(up))


# --- Materials: what TileMaterials asks ----------------------------------------------------

func patches_materials() -> bool:
	return enabled


## "" (nothing to do), "tree", "far" (pictures of trees), "views" (pictures that TreeViews draws) or "field".
func material_key(m: BaseMaterial3D) -> String:
	var key := key_of(str(m.get_meta(&"plant_name", "")))
	return "views" if key == "far" and TreeViews.draws(m) else key


## "tree", "far" (a tree far away), "field", or "" for what stays as it is.
static func key_of(plant: String) -> String:
	if plant == "" or plant.contains("bark"):
		return ""
	if _growth(plant) != Growth.NONE:
		return "field"
	if deciduous(plant).is_empty():
		return ""
	return "far" if plant.contains("_far") or plant.contains("billboard") else "tree"


## [autumn colour, share of leaves that stays] of a plant's material, or [] when it is evergreen or not known.
static func deciduous(plant: String) -> Array:
	if EVERGREEN.any(func(e): return plant.contains(e)):
		return []
	for kind in DECIDUOUS:
		if plant.contains(kind):
			return DECIDUOUS[kind]
	return []


static func blooms(plant: String) -> bool:
	return BLOSSOM.any(func(b): return plant.contains(b))


static func _growth(plant: String) -> Growth:
	if plant.contains("crop_"):
		for kind in FIELDS:
			if plant.contains(kind):
				return FIELDS[kind]
	return Growth.NONE


func material_lines(kind: SurfaceShader.Kind, key: String) -> SurfaceShader.Lines:
	return Shaders.plants(key, kind) if key != "" else null


func material_patched(m: BaseMaterial3D) -> void:
	var plant := str(m.get_meta(&"plant_name", ""))
	var kind := deciduous(plant)
	if not kind.is_empty():
		var c: Color = (kind[0] as Color).srgb_to_linear()
		RenderingServer.material_set_param(m.get_rid(), &"season_autumn", Vector4(c.r, c.g, c.b, kind[1]))
		RenderingServer.material_set_param(m.get_rid(), &"season_blossoms", blooms(plant))
	RenderingServer.material_set_param(m.get_rid(), &"season_growth", _growth(plant))
