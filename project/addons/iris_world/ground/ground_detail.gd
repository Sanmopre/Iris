class_name GroundDetail
extends Node
## Sharp ground up close: scanned grass, soil, grit, stones, leaves, sand and rock over the terrain's aerial photo, whose
## pixels are half a metre wide.
##
## - The land-cover map of each terrain tile (meta "landcover_class_texture" of the loader) says what is there; the photo says
##   the rest: green or dry, bare rock between bushes. Steep ground becomes rock, projected from the sides, so that it is not
##   the stretched photo of a slope.
## - The scans carry no colour of their own, only what is lighter and darker, rougher and smoother than the mean: from far away
##   the ground is exactly the photo, and there is no ring around the camera where one goes over into the other.
## - The pattern is fixed to the Earth: it stays while the origin moves, and is the same on every computer that shows the place.
## - The tint of the season (Seasons) goes over the photo here, at every distance.
##
## The materials of the tiles keep their StandardMaterial3D; the shader behind them gets the lines (TileMaterials).

const Shaders := preload("ground_detail_shaders.gd")
const SurfaceShader := preload("res://addons/cesium_godot/atmosphere/surface_shader.gd")
const COLOUR := "res://addons/iris_world/ground/textures/ground_colour.webp"
const SHAPE := "res://addons/iris_world/ground/textures/ground_shape.webp"
const CLASSES := &"landcover_class_texture"

@export var georeference: Node3D
## The tileset whose terrain gets the detail.
@export var tileset: Node3D
@export var enabled := true:
	set(value):
		enabled = value
		if _tile_materials != null:
			_tile_materials.update()
## How much of the scans shows (0 = the photo alone).
@export_range(0.0, 1.0) var strength := 1.0
## How deep the relief is lit.
@export_range(0.0, 2.0) var relief := 0.9
## Rock instead of the stretched photo on steep ground.
@export_range(0.0, 1.0) var rock := 1.0

## Snow on the ground (m): it covers the relief. Set by whoever knows (GroundWeather's depth).
var snow_depth := 0.0

var _tile_materials: TileMaterials
var _later: Array[Node] = []
static var _globals_added := false
static var _pictures: Array[TextureLayered] = []


## Code that runs later: the relief after the weather, the map for GroundCover after everything.
class _Later:
	extends Node
	var lines: Callable

	func _init(from: Callable) -> void:
		lines = from

	func patches_materials() -> bool:
		return get_parent().enabled

	func material_key(m: BaseMaterial3D) -> String:
		return get_parent().material_key(m)

	func material_lines(_kind: SurfaceShader.Kind, key: String) -> SurfaceShader.Lines:
		return lines.call() if key != "" else null

	func material_patched(_m: BaseMaterial3D) -> void:
		pass


func _ready() -> void:
	add_to_group(&"ground_detail")
	process_priority = 127 # after GeoViews (50) and the Atmosphere (110), before GroundWeather (128)
	if RenderingServer.get_rendering_device() == null:
		return
	register_globals()
	_tile_materials = TileMaterials.share(self, tileset, -6)
	for part in [[Shaders.relief, 6], [Shaders.map, 100]]:
		var later := _Later.new(part[0])
		add_child(later)
		_later.append(later)
		_tile_materials.join(later, part[1])


func _exit_tree() -> void:
	if is_instance_valid(_tile_materials):
		for later in _later:
			_tile_materials.leave(later)
		_tile_materials.leave(self)
	_tile_materials = null


static func register_globals() -> void:
	if _globals_added:
		return
	_globals_added = true
	Seasons.register_globals()
	_pictures = [load(COLOUR), load(SHAPE)]
	RenderingServer.global_shader_parameter_add(&"ground_detail", RenderingServer.GLOBAL_VAR_TYPE_VEC4, Vector4(1, 1, 1, 1))
	RenderingServer.global_shader_parameter_add(&"ground_detail_frame", RenderingServer.GLOBAL_VAR_TYPE_MAT4, Projection.IDENTITY)
	RenderingServer.global_shader_parameter_add(&"ground_detail_colour", RenderingServer.GLOBAL_VAR_TYPE_SAMPLER2DARRAY, _pictures[0].get_rid())
	RenderingServer.global_shader_parameter_add(&"ground_detail_shape", RenderingServer.GLOBAL_VAR_TYPE_SAMPLER2DARRAY, _pictures[1].get_rid())


func _process(_delta: float) -> void:
	if _tile_materials == null:
		return
	var weather := get_tree().get_first_node_in_group(&"ground_weather") as GroundWeather
	if weather != null:
		snow_depth = weather.snow_depth_here() if weather.enabled else 0.0
	RenderingServer.global_shader_parameter_set(&"ground_detail",
			Vector4(strength, relief, rock, 1.0 - 0.85 * smoothstep(0.0, 0.06, snow_depth)))
	RenderingServer.global_shader_parameter_set(&"ground_detail_frame", Projection(frame(georeference)))


## From the engine's axes to metres east (x), up (y) and north (z) on the Earth, wrapped after Shaders.WRAP. The metres of a
## degree east belong to the nearest tenth of a degree of latitude: moving north, the pattern changes once in 11 km.
static func frame(reference: Node3D) -> Transform3D:
	if reference == null:
		return Transform3D(Basis(Vector3.RIGHT, Vector3.UP, Vector3.FORWARD), Vector3.ZERO)
	var lla := GeoViewCamera.ecef_to_lla(reference.get(&"ecefX"), reference.get(&"ecefY"), reference.get(&"ecefZ"))
	const A := 6378137.0
	const E2 := 0.00669437999014
	var row := deg_to_rad(roundf(lla[0] * 10.0) / 10.0)
	var lat := deg_to_rad(lla[0])
	var bend := 1.0 - E2 * sin(row) * sin(row)
	var east := A / sqrt(bend) * cos(row) # metres of a radian
	var north := A * (1.0 - E2) / (bend * sqrt(bend))
	var stretch := east / (A / sqrt(1.0 - E2 * sin(lat) * sin(lat)) * cos(lat))
	return Transform3D(Basis(Vector3(stretch, 0, 0), Vector3.UP, Vector3(0, 0, -1)), Vector3(
			fposmod(deg_to_rad(lla[1]) * east, Shaders.WRAP), fposmod(lla[2], Shaders.WRAP), fposmod(lat * north, Shaders.WRAP)))


# --- Materials: what TileMaterials asks ----------------------------------------------------

func patches_materials() -> bool:
	return enabled


func material_key(m: BaseMaterial3D) -> String:
	return "ground" if m.has_meta(CLASSES) else ""


func material_lines(kind: SurfaceShader.Kind, key: String) -> SurfaceShader.Lines:
	return Shaders.detail() if key != "" and kind.is_lit() else null


func material_patched(m: BaseMaterial3D) -> void:
	if m.has_meta(CLASSES):
		RenderingServer.material_set_param(m.get_rid(), &"ground_classes", (m.get_meta(CLASSES) as Texture2D).get_rid())
