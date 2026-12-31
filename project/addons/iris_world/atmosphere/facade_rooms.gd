class_name FacadeRooms
extends Node
## Depth in the walls of the tiles' simple buildings, whose windows are part of a picture: openings are set back in the wall, and behind
## the glass there are rooms with furniture (offices with desks and ceiling lamps), seen in perspective.
##
## - The tileset says how the windows lie in a picture (material meta "facade", from extras.facade) and the picture's roughness map holds the depth in its
##   red part. Walls of older tilesets have neither, and stay as they are.
## - Only the look changes, and only near by: rays, shadows and the infrared picture know the flat wall.
## - The materials keep their StandardMaterial3D; the shader behind them gets the lines for it (TileMaterials).

const Shaders := preload("facade_rooms_shaders.gd")
const SurfaceShader := preload("res://addons/cesium_godot/atmosphere/surface_shader.gd")

## The tileset whose buildings get rooms; empty: the whole scene.
@export var tileset: Node3D
@export var enabled := true:
	set(value):
		enabled = value
		if _tile_materials != null:
			_tile_materials.update()
## Distance up to which windows are set back in the wall.
@export_range(0.0, 300.0, 1.0, "suffix:m") var relief_distance := 90.0:
	set(value):
		relief_distance = value
		_give()
## Distance up to which there are rooms behind the glass; farther away the picture's own dark glass shows.
@export_range(0.0, 1000.0, 1.0, "suffix:m") var room_distance := 260.0:
	set(value):
		room_distance = value
		_give()
## How bright the rooms are by day, compared with the wall outside.
@export_range(0.0, 1.0, 0.01) var room_brightness := 0.32:
	set(value):
		room_brightness = value
		_give()
## Steps in which the depth of a wall is followed: more is sharper and slower.
@export_range(4, 32, 1) var steps := 14:
	set(value):
		steps = value
		_give()

var _tile_materials: TileMaterials
static var _globals_added := false


func _ready() -> void:
	add_to_group(&"facade_rooms")
	register_globals()
	_give()
	_tile_materials = TileMaterials.share(self, tileset, -5)


func _exit_tree() -> void:
	if is_instance_valid(_tile_materials):
		_tile_materials.leave(self)
	_tile_materials = null


static func register_globals() -> void:
	if not _globals_added:
		_globals_added = true
		RenderingServer.global_shader_parameter_add(&"facade_rooms", RenderingServer.GLOBAL_VAR_TYPE_VEC4, Vector4.ZERO)


func _give() -> void:
	if _globals_added:
		RenderingServer.global_shader_parameter_set(&"facade_rooms", Vector4(relief_distance, room_distance, room_brightness, steps))


# --- Materials: what TileMaterials asks ----------------------------------------------------

func patches_materials() -> bool:
	return enabled


func material_key(m: BaseMaterial3D) -> String:
	return "facade" if layout(m).size() == 8 and m.normal_enabled and m is StandardMaterial3D and m.roughness_texture != null else ""


func material_lines(kind: SurfaceShader.Kind, key: String) -> SurfaceShader.Lines:
	return Shaders.lines(kind) if key != "" else null


func material_patched(m: BaseMaterial3D) -> void:
	var f := layout(m)
	if f.size() == 8:
		RenderingServer.material_set_param(m.get_rid(), &"facade_grid", Vector4(f[0], f[1], f[2], f[3]))
		RenderingServer.material_set_param(m.get_rid(), &"facade_size", Vector4(f[4], f[5], f[6], f[7]))


## Bays, storeys, sill, head, width, metres across, metres up, kind (0 homes, 1 offices, 2 halls) of a wall's picture; empty: not such a wall.
static func layout(m: Material) -> PackedFloat32Array:
	return m.get_meta(&"facade", PackedFloat32Array())
