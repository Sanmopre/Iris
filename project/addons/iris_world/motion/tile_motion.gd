class_name TileMotion
extends Node
## What moves by itself in the tiles: wind turbines turn and look into the wind, flags and windsocks fly, power lines, wires over
## the streets, bunting and washing swing, the water of fountains falls, traffic lights change, and boats at their berths rise with the tide.
##
## - The tileset says what moves and how (extras.motion of its materials, meta "motion" of the loader's; the kinds are in
##   tile_motion_shaders.gd). A tileset without them stands still, as before.
## - The materials keep their StandardMaterial3D; the shader behind them gets the lines that move the vertices (TileMaterials), so
##   shadows and depth follow, and so do the infrared twins of Iris.
## - Everything is a function of the time and the wind of an Atmosphere, with the gusts of PlantWind: all computers that show a
##   scene draw the same. How far the rotors have turned and where they look is sent (IrisChannels).
## - Rays, line of sight and the collision shapes know the things at rest.
## Smoke and steam are drawn by ChimneySmoke.

const Shaders := preload("tile_motion_shaders.gd")
const SurfaceShader := preload("res://addons/cesium_godot/atmosphere/surface_shader.gd")
## Metres that a thing may move out of the box of its tile, by its motion.
const REACH := {"rotor": 70.0, "yaw": 12.0, "hang": 8.0, "on_wire": 8.0, "flag": 2.5, "windsock": 5.0, "afloat": 5.0}

@export var atmosphere: Atmosphere
## The tileset whose things move.
@export var tileset: Node3D
@export var enabled := true:
	set(value):
		enabled = value
		if _tile_materials != null:
			_tile_materials.update()
## Wind (m/s) when the Atmosphere has less: air is seldom quite still.
@export_range(0.0, 10.0, 0.1, "suffix:m/s") var breeze := 2.0
## Seconds in which flags and wires follow a change of the wind, and turbines its direction.
@export_range(0.0, 30.0, 0.1, "suffix:s") var easing := 3.0
@export_range(0.0, 600.0, 1.0, "suffix:s") var turbine_easing := 60.0
## Revolutions a minute of a rotor of 90 m at full power; smaller ones turn faster.
@export_range(0.0, 30.0, 0.5) var turbine_speed := 16.0
@export var traffic_lights := true
## Light of a traffic light's lamp (cd/m2), and how bright it is drawn at least and at most (display units, 1 = white).
@export var lamp_luminance := 12000.0
@export var lamp_min_display := 0.9
@export var lamp_max_display := 3.0

## Seconds on a clock that several computers share, set every frame before this node's _process. NAN: a clock of its own.
var shared_time := NAN
## How far a rotor of 90 m has turned (rad; it starts again after 8 pi) and where the turbines look (heading, rad). Sent to the
## other computers of a wall.
var turned := 0.0
var facing := NAN

var _tile_materials: TileMaterials
var _time := 0.0
var _wind := Vector2.INF
static var _globals_added := false


func _ready() -> void:
	add_to_group(&"tile_motion")
	process_priority = 127 # after the Atmosphere (110), before PlantWind (128)
	if atmosphere == null:
		atmosphere = get_tree().get_first_node_in_group(&"atmosphere") as Atmosphere
	register_globals()
	_tile_materials = TileMaterials.share(self, tileset, -11)
	TileNodes.follow(self, tileset, _make_room)


func _exit_tree() -> void:
	if is_instance_valid(_tile_materials):
		_tile_materials.leave(self)
	_tile_materials = null


## The global uniforms, for every shader that draws these things (also without this node: nothing moves).
static func register_globals() -> void:
	PlantWind.register_globals() # its gusts, its noise
	if _globals_added:
		return
	_globals_added = true
	for key in Shaders.GLOBALS:
		RenderingServer.global_shader_parameter_add(key, Shaders.GLOBALS[key], Vector4(1.0, 0.0, 0.0, 0.0) if key == &"tile_motion_wind" else Vector4.ZERO)


## The wind that everything is to follow, towards east (x) and north (y), m/s.
func wanted_wind() -> Vector2:
	var speed := atmosphere.wind_speed if atmosphere != null else 0.0
	var from := deg_to_rad(atmosphere.wind_direction if atmosphere != null else 0.0)
	return -Vector2(sin(from), cos(from)) * maxf(speed, breeze)


## How fast a rotor of 90 m turns (rad/s) in a wind measured at 10 m: from 3 m/s at the hub on, at full speed at 11, stopped in a
## storm of more than 25.
func rotor_speed(wind: float) -> float:
	var hub := wind * 1.35
	return turbine_speed * TAU / 60.0 * clampf(hub / 11.0, 0.35, 1.0) * smoothstep(2.0, 3.0, hub) * (1.0 - smoothstep(24.0, 27.0, hub))


func _process(delta: float) -> void:
	if not is_nan(shared_time):
		delta = clampf(shared_time - _time, 0.0, 1.0)
		_time = shared_time
	else:
		_time += delta
	var wanted := wanted_wind()
	_wind = wanted if not _wind.is_finite() or easing <= 0.0 else wanted + (_wind - wanted) * exp(-3.0 * delta / easing)
	var speed := _wind.length()
	var to := _wind / speed if speed > 0.01 else Vector2(0.0, -1.0)
	var against := (-wanted).angle_to(Vector2(0.0, 1.0)) if wanted.length() > 0.01 else 0.0 # heading, from the north clockwise
	facing = against if is_nan(facing) or turbine_easing <= 0.0 else facing + angle_difference(facing, against) * (1.0 - exp(-3.0 * delta / turbine_easing))
	turned = fposmod(turned + rotor_speed(speed) * delta, 4.0 * TAU)
	var exposure := atmosphere.exposure if atmosphere != null else 0.85e-5
	# Falling water repeats after 32 s, the traffic lights after a round; both without a jump
	RenderingServer.global_shader_parameter_set(&"tile_motion_wind", Vector4(to.x, 0.0, -to.y, speed))
	RenderingServer.global_shader_parameter_set(&"tile_motion_turn", Vector4(sin(facing), 0.0, -cos(facing), turned))
	RenderingServer.global_shader_parameter_set(&"tile_motion_lamps", Vector4(fposmod(_time, Shaders.ROUND),
			clampf(lamp_luminance * exposure, lamp_min_display, lamp_max_display), fposmod(_time, 32.0), 0.0))
	var ocean := get_tree().get_first_node_in_group(&"ocean") as Ocean if is_inside_tree() else null
	RenderingServer.global_shader_parameter_set(&"tile_motion_sea", Vector4(ocean.tide_now if ocean != null else 0.0,
			0.05 * clampf(speed / 8.0, 0.15, 1.5), fposmod(_time, 32.0), 0.0))


## What moves leaves the box around its tile, and would vanish with it at the edge of the view.
func _make_room(node: GeometryInstance3D) -> void:
	var mesh: Mesh = null
	if node is MultiMeshInstance3D and (node as MultiMeshInstance3D).multimesh != null:
		mesh = (node as MultiMeshInstance3D).multimesh.mesh
	elif node is MeshInstance3D:
		mesh = (node as MeshInstance3D).mesh
	if mesh == null:
		return
	for s in mesh.get_surface_count():
		var m := mesh.surface_get_material(s)
		if m != null and m.has_meta(&"motion"):
			node.extra_cull_margin = maxf(node.extra_cull_margin, REACH.get(m.get_meta(&"motion"), 0.0))


# --- Materials: what TileMaterials asks ----------------------------------------------------

func patches_materials() -> bool:
	return enabled


func material_key(m: BaseMaterial3D) -> String:
	var kind := str(m.get_meta(&"motion", ""))
	return "" if kind == "signal" and not traffic_lights else kind


func material_lines(_kind: SurfaceShader.Kind, key: String) -> SurfaceShader.Lines:
	return Shaders.lines(key) if key != "" else null


func material_patched(m: BaseMaterial3D) -> void:
	if m.has_meta(&"motion"):
		RenderingServer.material_set_param(m.get_rid(), &"motion_values", m.get_meta(&"motion_values", Vector4.ZERO))
