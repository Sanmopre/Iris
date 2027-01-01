class_name TreeViews
extends Node
## Trees at middle distance, from about 150 m on: one card that turns to the camera and shows the tree from the side from which
## it is seen, out of 64 pictures (hemi-octahedral impostors), with the light of now.
##
## - The tileset has the pictures (tiler: trees, and the trees of detailed districts): the loader puts them on the material of the
##   crossed cards (metas "tree_views..."). Without this node, or in an older tileset, the crossed cards are drawn.
## - The pictures keep which way the leaves face and how far they stand out: sun, shade, snow and the seasons work as on the
##   near trees, and the card writes the depth of the tree (not in tiles seen from
##   400 m on, whose materials are called "..._distant": there it would only cost time).
## - Each tree gets a green of its own here, the near ones too, by the place where it stands: several computers agree.

const Shaders := preload("tree_views_shaders.gd")
const SurfaceShader := preload("res://addons/cesium_godot/atmosphere/surface_shader.gd")

@export var georeference: Node3D
## The tileset whose trees are drawn this way.
@export var tileset: Node3D
@export var enabled := true:
	set(value):
		enabled = value
		_count_on()
		if _tile_materials != null:
			_tile_materials.update()

var _tile_materials: TileMaterials
static var _on := {} # the nodes that are at work
static var _globals_added := false


func _ready() -> void:
	add_to_group(&"tree_views")
	process_priority = 128 # after GeoViews (50), as PlantWind
	register_globals()
	_count_on()
	_tile_materials = TileMaterials.share(self, tileset, -20) # before the seasons, which colour what it draws


func _exit_tree() -> void:
	_on.erase(get_instance_id())
	if is_instance_valid(_tile_materials):
		_tile_materials.leave(self)
	_tile_materials = null


func _count_on() -> void:
	if enabled:
		_on[get_instance_id()] = true
	else:
		_on.erase(get_instance_id())


static func register_globals() -> void:
	if _globals_added:
		return
	_globals_added = true
	GroundWeather.register_globals() # its noise
	RenderingServer.global_shader_parameter_add(&"tree_views_earth", Shaders.GLOBALS[&"tree_views_earth"], Projection.IDENTITY)
	RenderingServer.global_shader_parameter_add(&"tree_views_noise", Shaders.GLOBALS[&"tree_views_noise"], GroundWeather.noise_texture().get_rid())


## Whether a material's tree is drawn out of its pictures now (Seasons asks: its lines follow on ours).
static func draws(m: BaseMaterial3D) -> bool:
	return not _on.is_empty() and m.has_meta(&"tree_views")


func _process(_delta: float) -> void:
	if georeference == null or not enabled:
		return
	var turn: Basis = georeference.get_tx_ecef_to_engine().basis.orthonormalized()
	const WRAP := 1024.0
	RenderingServer.global_shader_parameter_set(&"tree_views_earth", Projection(Transform3D(turn.inverse(), Vector3(
			fposmod(georeference.get(&"ecefX"), WRAP), fposmod(georeference.get(&"ecefY"), WRAP), fposmod(georeference.get(&"ecefZ"), WRAP)))))


# --- Materials: what TileMaterials asks ----------------------------------------------------

func patches_materials() -> bool:
	return enabled


## "views|<pictures along a side>|distant or nothing", "leaves" (of a near tree) or "".
func material_key(m: BaseMaterial3D) -> String:
	if m.has_meta(&"tree_views"):
		return "views|%d|%s" % [int(m.get_meta(&"tree_views_grid", 8)), "distant" if str(m.get_meta(&"plant_name", "")).ends_with("_distant") else ""]
	return "leaves" if int(m.get_meta(&"plant", 0)) == 2 and str(m.get_meta(&"plant_name", "")).contains("foliage") else ""


func material_lines(kind: SurfaceShader.Kind, key: String) -> SurfaceShader.Lines:
	if key.begins_with("views"):
		return Shaders.views(int(key.get_slice("|", 1)), kind.is_lit(), key.ends_with("distant"))
	return Shaders.leaves() if key == "leaves" else null


func material_patched(m: BaseMaterial3D) -> void:
	if m.has_meta(&"tree_views"):
		RenderingServer.material_set_param(m.get_rid(), &"views_ball", m.get_meta(&"tree_views"))
		RenderingServer.material_set_param(m.get_rid(), &"views_colour", (m.get_meta(&"tree_views_colour") as Texture2D).get_rid())
		RenderingServer.material_set_param(m.get_rid(), &"views_normal", (m.get_meta(&"tree_views_normal") as Texture2D).get_rid())
