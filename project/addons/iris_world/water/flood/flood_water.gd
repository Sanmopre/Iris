class_name FloodWater
extends Node
## Rivers over their banks: brown water as high as in the official flood maps of an area (flood/ beside its tileset.json, made by
## spain_tileset_generator from the maps of the 10, 100 and 500 year floods). `flood` says how large the flood is, and may change while
## it is looked at: the water rises and falls.
##
## - The maps give the height of the water on a 20 m grid; where it is dry the surface lies under the ground, so the ground itself draws
##   the shore. What the map calls dry (behind a dyke) stays dry.
## - It is drawn like the sea near the camera: nested square rings around it, finest in the middle, that the shader lifts to the water.
## - The current follows the map's slope of the water: foam and eddies run with it. Ships float on it and make waves (Ocean).
## - level_at() says how high it is: height of terrain, lines of sight and ships ask it.

const FILE := "flood/flood.json"
const SHADER := preload("flood_water.gdshader")
## Under 1 the water comes up from so far (m) below its height in the 10 year flood.
const RISE := 4.0
## Quads from the middle of a ring to its edge, and the number of rings.
## Ordinary cameras, and infrared ones.
const IR_LAYERS := 1 | IRScene.TWIN_LAYER
const RING := 64
const RINGS := 8
const SPACING := 1.0
const EARTH_RADIUS := 6371000.0

@export var tileset: Cesium3DTileset
@export var georeference: CesiumGeoreference
@export var atmosphere: Atmosphere
## 0: none; 1: the flood that comes once in 10 years, 2: in 100, 3: in 500; between them the water is between them.
@export_range(0.0, 3.0, 0.01) var flood := 0.0
## Strength of the current, compared with what the slope of the water gives.
@export_range(0.0, 2.0, 0.05) var current := 1.0

## Seconds on a clock that several computers share. NAN: the engine's.
var shared_time := NAN
var material := ShaderMaterial.new()

var _url := ""
var _heights := PackedFloat32Array() # three for each cell, row by row from the north
var _cells := Vector2i.ZERO
var _size := Vector2.ONE
var _ecef := PackedFloat64Array()
var _axes: Basis # columns east, up, south (ECEF)
var _mesh: MeshInstance3D
var _mesh_task := -1
var _mesh_job := {}


func _ready() -> void:
	add_to_group(&"flood_water")
	process_priority = 128 # after the Atmosphere
	material.shader = SHADER
	material.set_meta(&"water", true)
	material.set_meta(&"surface_material", "water")
	material.set_shader_parameter(&"ripples", preload("res://addons/iris_world/water/realistic_water_material.tres").get_shader_parameter(&"normal1tex"))
	material.set_shader_parameter(&"foam_texture", preload("res://addons/iris_world/water/ocean/foam.png"))
	if atmosphere == null:
		atmosphere = get_tree().get_first_node_in_group(&"atmosphere") as Atmosphere
	RenderingServer.frame_pre_draw.connect(_place)


func _exit_tree() -> void:
	if RenderingServer.frame_pre_draw.is_connected(_place):
		RenderingServer.frame_pre_draw.disconnect(_place)
	if _mesh_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_mesh_task)
		_mesh_task = -1


## Whether the tileset has flood maps.
func is_known() -> bool:
	return not _heights.is_empty()


func _process(_delta: float) -> void:
	look_for()
	if flood <= 0.0 or not is_known():
		return
	if _mesh == null and _mesh_task < 0:
		_mesh_job = {m = RING, levels = RINGS, spacing = SPACING}
		_mesh_task = WorkerThreadPool.add_task(Ocean._ring_job.bind(_mesh_job), false, "Flood mesh")
	elif _mesh_task >= 0 and WorkerThreadPool.is_task_completed(_mesh_task):
		WorkerThreadPool.wait_for_task_completion(_mesh_task)
		_mesh_task = -1
		_mesh = Ocean.ring_mesh(_mesh_job, material)
		_mesh.name = "FloodMesh"
		_mesh.layers = IR_LAYERS # only its own shader knows where it is: infrared cameras see it as it says, without a twin
		_mesh.set_meta(&"ir_ignore", true)
		material.set_shader_parameter(&"ir_row", IRMaterials.row_of("water"))
		_mesh_job = {}
		add_child(_mesh)
	var ocean := get_tree().get_first_node_in_group(&"ocean") as Ocean
	if ocean != null:
		ocean.add_water(material)
	var wind := atmosphere.wind_speed if atmosphere != null else 0.0
	var from := deg_to_rad(atmosphere.wind_direction if atmosphere != null else 0.0)
	material.set_shader_parameter(&"wind", -Vector2(sin(from), cos(from)) * maxf(wind, 2.0))
	material.set_shader_parameter(&"flood", flood)
	material.set_shader_parameter(&"current", current)
	material.set_shader_parameter(&"shared_time", Ocean.shader_time(shared_time))


## Takes the flood maps of the tileset that is shown (a folder: not over the web).
func look_for() -> void:
	var url := str(tileset.get(&"url")) if tileset != null and &"url" in tileset else ""
	if url == _url:
		return
	_url = url
	_heights = PackedFloat32Array()
	var file := url.trim_prefix("file://").get_base_dir().path_join(FILE)
	if url != "" and not url.begins_with("http") and FileAccess.file_exists(file):
		_read(file)


func _read(file: String) -> void:
	var said: Variant = JSON.parse_string(FileAccess.get_file_as_string(file))
	if not said is Dictionary or int(said.get("version", 0)) != 1:
		push_warning("FloodWater: %s is not of version 1" % file)
		return
	_cells = Vector2i(int(said.size[0]), int(said.size[1]))
	var bytes := FileAccess.get_file_as_bytes(file.get_base_dir().path_join(str(said.levels))) \
			.decompress(_cells.x * _cells.y * 12, FileAccess.COMPRESSION_DEFLATE)
	if bytes.size() != _cells.x * _cells.y * 12:
		push_warning("FloodWater: cannot read the heights of %s" % file)
		return
	_heights = bytes.to_float32_array()
	_size = Vector2(said.size_m[0], said.size_m[1])
	_ecef = GeoViewCamera.lla_to_ecef(said.middle[1], said.middle[0], 0.0)
	_axes = Seasons._axes(said.middle[1], said.middle[0])
	material.set_shader_parameter(&"levels", ImageTexture.create_from_image(
			Image.create_from_data(_cells.x, _cells.y, false, Image.FORMAT_RGBF, bytes)))
	var flow := Image.load_from_file(file.get_base_dir().path_join(str(said.get("flow", "flow.png"))))
	material.set_shader_parameter(&"flow_map", ImageTexture.create_from_image(flow) if flow != null else null)
	material.set_shader_parameter(&"fastest", float(said.get("fastest", 4.0)))


## Ellipsoid height (m) of the flood's surface at a place, NAN without a flood there. It may lie under the ground: then it is dry.
func level_at(latitude: float, longitude: float) -> float:
	if flood <= 0.0 or not is_known():
		return NAN
	var p := GeoViewCamera.lla_to_ecef(latitude, longitude, 0.0)
	var d := Vector3(p[0] - _ecef[0], p[1] - _ecef[1], p[2] - _ecef[2])
	var at := Vector2(d.dot(_axes.x) / _size.x + 0.5, d.dot(_axes.z) / _size.y + 0.5)
	if at.x <= 0.0 or at.y <= 0.0 or at.x >= 1.0 or at.y >= 1.0:
		return NAN
	return _height(at)


func _height(at: Vector2) -> float:
	var q := at * Vector2(_cells) - Vector2(0.5, 0.5)
	var c := Vector2i(q.floor())
	var f := q - q.floor()
	return lerpf(lerpf(_cell(c), _cell(c + Vector2i(1, 0)), f.x), lerpf(_cell(c + Vector2i(0, 1)), _cell(c + Vector2i(1, 1)), f.x), f.y)


func _cell(c: Vector2i) -> float:
	c = c.clamp(Vector2i.ZERO, _cells - Vector2i.ONE)
	var i := (c.y * _cells.x + c.x) * 3
	return mix_floods(Vector3(_heights[i], _heights[i + 1], _heights[i + 2]), flood)


## The height for a flood of 0..3 from those of the three maps (the shader has the same).
static func mix_floods(levels: Vector3, flood_now: float) -> float:
	return lerpf(lerpf(levels.x, levels.y, clampf(flood_now - 1.0, 0.0, 1.0)), levels.z, clampf(flood_now - 2.0, 0.0, 1.0)) \
			- RISE * clampf(1.0 - flood_now, 0.0, 1.0)


## Before drawing, after every node has moved: the mesh around the camera.
func _place() -> void:
	if _mesh == null:
		return
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	_mesh.visible = cam != null and flood > 0.0 and is_known() and georeference != null
	if not _mesh.visible:
		return
	var turn := georeference.get_tx_ecef_to_engine().basis.orthonormalized()
	var o := Vector3(georeference.get_ecef_x() - _ecef[0], georeference.get_ecef_y() - _ecef[1], georeference.get_ecef_z() - _ecef[2])
	var off := turn.inverse() * cam.global_position
	var eye := GeoViewCamera.ecef_to_lla(georeference.get_ecef_x() + off.x, georeference.get_ecef_y() + off.y, georeference.get_ecef_z() + off.z)
	var level := level_at(eye[0], eye[1])
	if is_nan(level):
		level = eye[2] - 100.0
	# the point of the mesh's middle, at the height that the shader counts from
	var c := GeoViewCamera.lla_to_ecef(eye[0], eye[1], level)
	var middle := turn * Vector3(c[0] - georeference.get_ecef_x(), c[1] - georeference.get_ecef_y(), c[2] - georeference.get_ecef_z())
	var d := Vector3(c[0] - _ecef[0], c[1] - _ecef[1], c[2] - _ecef[2])
	var here := Vector2(d.dot(_axes.x), d.dot(_axes.z)) # metres east and south of the map's middle
	var step := SPACING * pow(2.0, RINGS + 1)
	var axes := turn * _axes
	material.set_shader_parameter(&"mesh_center", middle)
	material.set_shader_parameter(&"mesh_height", level)
	material.set_shader_parameter(&"mesh_up", turn * Vector3(cos(deg_to_rad(eye[0])) * cos(deg_to_rad(eye[1])), cos(deg_to_rad(eye[0])) * sin(deg_to_rad(eye[1])), sin(deg_to_rad(eye[0]))))
	material.set_shader_parameter(&"map_east", axes.x)
	material.set_shader_parameter(&"map_south", axes.z)
	material.set_shader_parameter(&"map_here", here)
	material.set_shader_parameter(&"map_size", _size)
	material.set_shader_parameter(&"mesh_phase", Vector2(fposmod(here.x, step), fposmod(here.y, step)))
	material.set_shader_parameter(&"mesh_spacing", SPACING)
