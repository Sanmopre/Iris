class_name GroundCover
extends Node3D
## What grows and lies on the ground around the camera: grass, wild flowers, thistles, weeds and low bushes, fallen leaves,
## twigs, stones, boulders, and ledges of rock on steep slopes with their rubble below.
##
## - Two cameras look down on the terrain (Shaders.NEAR and Shaders.FAR metres wide) when the camera has moved or tiles have
##   come: GroundDetail then draws the ground's colour and its land-cover class, and the maps say how high it is and how steep.
##   Where something else is on top - a road, a roof, water - nothing grows.
## - Each kind (KINDS) has candidates in the cells of a lattice that is fixed to the Earth. When the camera has moved a little,
##   the graphics card goes through those around it, keeps what the maps and the distance allow (Shaders.PLACE) and writes
##   them into a MultiMesh for each level of detail, drawn indirectly. The processor never sees a single plant, and every
##   computer that shows the place has the same ones there.
## - The aerial photo decides: grass stands where it is green or straw, bushes where it is dark, boulders where it is pale,
##   and all of them take their colour from it.
## - Grass follows the season (Seasons), bends in the wind (PlantWind) and is laid flat below helicopters (RotorWash).
##
## Only the surroundings of one camera are covered: `camera`, or the one of the viewport.

const Shaders := preload("ground_cover_shaders.gd")
const Meshes := preload("ground_cover_meshes.gd")
const MapEffect := preload("ground_cover_map.gd")
const Detail := preload("ground_detail_shaders.gd")
const MODELS := "res://addons/iris_world/ground/models/"

## Below every blade of grass the small shadows of the screen (Godot's contact shadows) leave a black dot unless things count as
## this thin; without grass around, the project's own value counts.
const CONTACT_THICKNESS := "rendering/lights_and_shadows/contact_shadow/surface_thickness"
const THIN := 0.001
## So many tufts between 9 and 22 m away are enough grass for that.
const MEADOW := 250.0
## A level is made when the first plants or stones want to stand there, with room for at least so many. The pipelines of
## all of them take 1.5 GB of memory with a software renderer, the places of a meadow up to half a gigabyte.
const LEAST_ROOM := 256
## A new level stays hidden so long (ms): Godot builds its pipelines in the background meanwhile, no picture waits.
const PREPARING := 400
const MOST_LEVELS := 64

const GRASSY := {5: 1.0, 2: 1.0, 4: 0.75, 3: 0.4, 6: 0.12, 7: 0.55, 9: 0.35, 12: 0.4, 13: 0.15, 14: 0.55, 0: 0.4}

## name -> levels: [mesh, how far it goes (m)], nearest first; cell: side of a cell of the lattice (m); each: candidates in it;
## share: of them that stand on a land-cover class; fall: from there on (m) they get fewer. The rest are values of the shaders.
## quality: below this value of `detail` it is left out.
var KINDS := {
	"grass": {
		"levels": [["tuft_a", 9.0], ["tuft_b", 22.0], ["tuft_c", 56.0], ["tuft_d", 150.0]], "cell": 8.0, "each": 7200,
		"share": GRASSY, "defines": {"GRASS": "", "BENDS": "-1.0", "LEAFY": "0.0", "SNOWY": "0.55"},
		"likes": Vector4(0, 0, -0.9, 0), "groups": Vector4(4, 0.4, 0, 0.45), "slopes": Vector4(-2, -1, 0.75, 1.0),
		"fall": 11.0, "size": Vector4(0.34, 0.62, 0.5, 0.02), "tall": 1.0, "quality": 0.2},
	"oats": {
		"levels": [["oats", 70.0]], "cell": 16.0, "each": 420,
		"share": {5: 1.0, 2: 0.5, 4: 0.8, 3: 0.15, 7: 0.3, 9: 0.3, 14: 0.4, 12: 0.3, 0: 0.3}, "picture": "cards",
		"defines": {"PICTURE": "vec3(0.86, 0.96, 0.8)", "BENDS": "-1.0", "LEAFY": "0.3", "SEASONAL": "smoothstep(0.35, 0.8, season_grass.w > 0.0 ? season_grass.y : 0.8)"},
		"likes": Vector4(0, 0, -1, 0.7), "groups": Vector4(8, 0.85, 0, 0.12), "slopes": Vector4(-2, -1, 0.7, 0.9),
		"fall": 28.0, "size": Vector4(1.0, 2.0, 0.5, 0.02), "tall": 0.42, "quality": 0.4},
	"poppy": _flower("poppy", 16.0, 420, 11.0),
	"daisy": _flower("daisy", 4.0, 900, 23.0),
	"crown": _flower("crown", 8.0, 420, 37.0),
	"spike": _flower("spike", 16.0, 320, 53.0),
	"thistle": {
		"levels": [["thistle", 36.0]], "cell": 16.0, "each": 26,
		"share": {5: 1.0, 4: 0.8, 2: 0.3, 7: 0.4, 6: 0.15, 14: 0.4, 0: 0.4, 9: 0.2},
		"defines": {"PAINTED": "mix(tint, vec3(0.27, 0.20, 0.115) * (0.55 + tint.r + tint.b), smoothstep(0.65, 0.15, season_grass.w > 0.0 ? season_grass.x : 0.2))",
			"BENDS": "1.0", "LEAFY": "0.2", "SEASONAL": "smoothstep(0.28, 0.75, season_grass.w > 0.0 ? season_grass.y : 0.8)"},
		"likes": Vector4(0, 0, -1, 0), "groups": Vector4(16, 0.95, 0, 0.05), "slopes": Vector4(-2, -1, 0.6, 0.8),
		"fall": 45.0, "size": Vector4(0.6, 1.4, 0.3, 0.02), "tall": 1.0, "quality": 0.4, "seed": 71.0, "needs": "grass_height", "needs_over": 0.28},
	"weeds": {
		"levels": [["weed_a", 28.0]], "cell": 16.0, "each": 45, "picture": "weed_plant_02",
		"share": {5: 0.7, 3: 0.4, 7: 1.0, 2: 0.8, 4: 0.3, 14: 0.8, 6: 0.2, 0: 0.4},
		"defines": {"PICTURE": "vec3(1.1, 1.1, 0.95)", "BENDS": "-1.0", "LEAFY": "0.2", "SEASONAL": "smoothstep(0.05, 0.35, season_grass.w > 0.0 ? season_crops.w : 0.5)"},
		"likes": Vector4(0, 0, -1, 0), "groups": Vector4(8, 0.9, 0, 0.1), "fall": 28.0, "size": Vector4(0.4, 1.2, 0.3, 0.0), "tall": 0.12, "quality": 0.4, "seed": 83.0},
	"fern": {
		"levels": [["fern_a", 36.0]], "cell": 16.0, "each": 40, "picture": "fern_02",
		"share": {3: 0.8, 2: 0.6}, "defines": {"PICTURE": "vec3(1.0)", "BENDS": "-1.0", "LEAFY": "0.4", "SEASONAL": "smoothstep(0.0, 0.5, season_grass.w > 0.0 ? season_leaves.x : 1.0)"},
		"likes": Vector4(0, 0.5, -1, 0), "groups": Vector4(16, 1.0, 0, 0.0), "fall": 45.0, "size": Vector4(0.6, 1.3, 0.3, 0.02), "tall": 0.43, "quality": 0.4, "seed": 97.0},
	"bush": _bush("bush_a", 0, 1.45, "searsia_lucida", 107.0, 1.0),
	"bush_low": _bush("bush_b", 1, 0.753, "searsia_lucida", 127.0, 1.1),
	"scrub": _bush("scrub_a", 2, 0.552, "wild_rooibos_bush", 149.0, 1.9),
	"litter": {
		"levels": [["litter", 22.0]], "cell": 8.0, "each": 520, "share": {3: 1.0, 7: 0.25, 14: 0.5, 2: 0.3, 4: 0.12},
		"defines": {"LEAF_LITTER": "", "LIES": "", "SEASONAL": "step(own.z * 0.9 + 0.05, season_grass.w > 0.0 ? season_leaves.w : 0.3)"},
		"likes": Vector4(0, 0, -0.5, 0), "groups": Vector4(4, 0.6, 0, 0.3), "fall": 10.0, "size": Vector4(0.8, 1.3, 0.0, 0.0), "tall": 0.03, "quality": 0.4, "seed": 163.0},
	"twigs": {
		"levels": [["twig_a", 26.0]], "cell": 16.0, "each": 70, "picture": "dry_branches_medium_01", "share": {3: 1.0, 4: 0.35, 14: 0.2, 2: 0.3},
		"defines": {"PICTURE": "vec3(0.9)", "LIES": ""}, "groups": Vector4(8, 0.7, 0, 0.2), "fall": 26.0, "size": Vector4(0.5, 1.4, 0.0, 0.05), "tall": 0.34, "quality": 0.4, "seed": 173.0},
	"stones": _rock([["stone_a_0", 14.0], ["stone_a_1", 60.0]], "namaqualand_rocks_01", 8.0, 150, {9: 1.0, 4: 0.5, 5: 0.12, 3: 0.2, 8: 0.0, 0: 0.4, 10: 0.2, 1: 0.6, 12: 0.2, 13: 0.25},
			Vector4(0, 0, 0.5, 0), Vector4(4, 0.7, 1.0, 0.25), 22.0, Vector4(0.35, 2.6, 0.4, 0.15), 0.14, 0.3, 181.0),
	"cobbles": _rock([["stone_d_0", 24.0], ["stone_d_1", 110.0]], "namaqualand_rocks_01", 16.0, 120, {9: 1.0, 4: 0.45, 5: 0.1, 3: 0.15, 0: 0.3, 1: 0.5},
			Vector4(0, 0, 0.6, 0), Vector4(8, 0.85, 1.0, 0.12), 45.0, Vector4(1.6, 5.0, 0.4, 0.15), 0.12, 0.3, 191.0),
	"boulder_a": _rock([["boulder_a_0", 50.0], ["boulder_a_1", 420.0]], "namaqualand_boulder_03", 64.0, 26, {9: 1.0, 4: 0.5, 5: 0.12, 3: 0.3, 0: 0.2},
			Vector4(0, 0, 0.75, 0), Vector4(32, 0.7, 0.8, 0.2), 160.0, Vector4(0.35, 1.5, 0.4, 0.05), 1.46, 0.2, 199.0),
	"boulder_b": _rock([["boulder_b_0", 50.0], ["boulder_b_1", 420.0]], "namaqualand_boulder_04", 64.0, 26, {9: 1.0, 4: 0.5, 5: 0.12, 3: 0.3, 0: 0.2},
			Vector4(0, 0, 0.75, 0), Vector4(32, 0.7, 0.8, 0.2), 160.0, Vector4(0.3, 1.2, 0.4, 0.05), 1.87, 0.2, 211.0),
	"boulder_c": _rock([["boulder_c_0", 40.0], ["boulder_c_1", 300.0]], "boulder_01", 64.0, 34, {9: 1.0, 4: 0.5, 5: 0.1, 3: 0.3, 0: 0.2},
			Vector4(0, 0, 0.6, 0), Vector4(16, 0.8, 1.0, 0.1), 110.0, Vector4(0.4, 1.3, 0.4, 0.05), 1.0, 0.2, 223.0),
	"ledge_a": _rock([["ledge_a_0", 80.0], ["ledge_a_1", 560.0]], "namaqualand_cliff_01", 64.0, 12, {9: 1.0, 4: 0.6, 5: 0.35, 3: 0.4, 0: 0.4},
			Vector4(0, 0, 0.6, 0), Vector4(32, 0.4, 0.0, 0.4), 260.0, Vector4(0.55, 1.5, 0.4, 0.22), 4.9, 0.2, 227.0, Vector4(0.55, 0.85, 20.0, 30.0)),
	"ledge_c": _rock([["ledge_c_0", 80.0], ["ledge_c_1", 560.0]], "rock_face_01", 64.0, 14, {9: 1.0, 4: 0.6, 5: 0.35, 3: 0.4, 0: 0.4},
			Vector4(0, 0, 0.5, 0), Vector4(32, 0.4, 0.0, 0.4), 260.0, Vector4(0.6, 1.8, 0.4, 0.2), 3.6, 0.2, 229.0, Vector4(0.5, 0.8, 20.0, 30.0)),
}

@export var georeference: Node3D
@export var tileset: Node3D
## Whose surroundings are covered; null: the viewport's.
@export var camera: Camera3D
@export var enabled := true
## How much there is and how far it reaches (0..1): foliageQuality of the configuration. 0: nothing.
@export_range(0.0, 1.0) var detail := 1.0
## Whether bushes, boulders and ledges cast shadows.
@export var shadows := true:
	set(value):
		shadows = value
		_built_with = -1.0

## Pictures from above so far.
var map_updates := 0

class _Level:
	var multimesh := RID()
	var instance := RID()
	var name := "" # of the mesh
	var kind := {} # of KINDS
	var mesh: Mesh
	var material: ShaderMaterial
	var from := 0.0
	var reach := 0.0
	var each := 0 # candidates in a cell
	var wide := 0 # cells each way
	var room := 0 # for instances; 0: not made, nothing wanted to stand there yet; grows with what wants to
	var most := 0 # that can ever stand there
	var shadow := false
	var gone := false
	var first := true # the nearest of its kind
	var buffer := RID() # render thread: the kind's values
	var visible := false # wanted
	var shown := false # by the renderer
	var ready := 0 # ticks (ms) from which on it may be shown

class _Map:
	var metres := 0.0
	var viewport: SubViewport
	var eye: Camera3D
	var effect: CompositorEffect
	var textures: Array[RID] = [] # colour and shape, twice
	var wrappers: Array[Texture2DRD] = []
	var places: Array[Dictionary] = [{}, {}]
	var shown := 0
	var wanted := true
	var drawing := false
	var since := 0.0

var _kinds := {} # name -> Array of its _Levels
var _maps: Array[_Map] = []
var _seasons: Node
var _built_with := -1.0
var _tiles := -1
var _quiet := 0.0
var _laid := {} # where the camera was when all was laid out last, as in _Map.places
var _laid_maps := -1
var _on := false
var _tufts := 0.0 # near the camera, read back from the graphics card
var _thin := 0.0 # 0: the project's thickness, 1: THIN
static var _thickness := -1.0 # the project's
# Render thread
var _pipeline := RID()
var _shader := RID()
var _sampler := RID()
var _asked := RID() # how many want to stand in each level that was laid out
var _spare: Array[RID] = [] # stand in for the buffers of a level that is not made
var _scenes := {} # name -> mesh
var _shaders := {} # code -> shader
var _said := [] # what the graphics card answered, for the next frame
static var _globals_added := false


static func _flower(name: String, group: float, count: int, seed: float) -> Dictionary:
	var tall: float = {"poppy": 0.42, "daisy": 0.16, "crown": 0.45, "spike": 0.55}[name]
	return {"levels": [[name, 32.0]], "cell": 16.0, "each": count, "share": {5: 1.0, 2: 0.7, 4: 0.6, 3: 0.12, 6: 0.18, 7: 0.35, 12: 0.8, 13: 0.4, 14: 0.8, 0: 0.4, 9: 0.15},
		"defines": {"PAINTED": "tint * mix(0.85, 1.15, own.z)", "BENDS": "-1.0", "LEAFY": "0.3",
			"SEASONAL": "step(own.z * 0.95 + 0.04, season_grass.w > 0.0 ? season_grass.z : 0.15)"},
		"likes": Vector4(0, 0, -1, 0), "groups": Vector4(group, 0.93, 0, 0.1), "fall": 18.0, "size": Vector4(0.8, 1.3, 0.4, 0.0), "tall": tall, "quality": 0.4, "seed": seed, "needs": "flowers"}


static func _bush(mesh: String, card: int, wide: float, picture: String, seed: float, size: float) -> Dictionary:
	return {"levels": [[mesh, 24.0], ["card_%d" % card, 260.0]], "cell": 16.0, "each": 22, "picture": picture, "far_picture": "cards",
		"share": {4: 1.0, 3: 0.5, 9: 0.55, 5: 0.28, 2: 0.4, 7: 0.12, 0: 0.4},
		"defines": {"PICTURE": "vec3(0.62, 0.72, 0.55)", "BENDS": "1.0", "LEAFY": "0.5"},
		"likes": Vector4(1, 0.55, -1, 0), "groups": Vector4(8, 0.6, 0, 0.25), "slopes": Vector4(-2, -1, 1.0, 1.5), "fall": 110.0,
		"size": Vector4(0.6 * size, 1.5 * size, 0.4, 0.03), "tall": wide * 0.97, "quality": 0.3, "seed": seed, "shadow": true}


static func _rock(levels: Array, picture: String, cell: float, each: int, share: Dictionary, likes: Vector4, groups: Vector4, fall: float, size: Vector4,
		tall: float, quality: float, seed: float, slopes := Vector4(-2, -1, 0.9, 1.3)) -> Dictionary:
	return {"levels": levels, "cell": cell, "each": each, "picture": picture, "relief": picture, "share": share, "likes": likes, "groups": groups, "fall": fall, "size": size,
		"tall": tall, "quality": quality, "seed": seed, "slopes": slopes, "shadow": tall > 0.5, "one_side": true,
		"defines": {"ROCK": "", "SNOWY": "0.95"}.merged({"LEDGE": ""} if slopes.x > 0.0 else ({"LIES": ""} if tall < 0.5 else {}))}


func _ready() -> void:
	add_to_group(&"ground_cover")
	process_priority = 129 # after the camera has moved, and GroundDetail's frame is told
	if RenderingServer.get_rendering_device() == null:
		set_process(false)
		return
	register_globals()
	for metres in [Shaders.NEAR, Shaders.FAR]:
		_maps.append(_make_map(metres))
	RenderingServer.call_on_render_thread(_create_gpu_resources)
	TileNodes.follow(self, tileset, _show_from_above)
	_seasons = get_tree().get_first_node_in_group(&"seasons")


func _exit_tree() -> void:
	_tufts = 0.0
	_thin = 0.0
	if _thickness > 0.0:
		ProjectSettings.set_setting(CONTACT_THICKNESS, _thickness)
	_drop_kinds()
	var maps := _maps
	_maps = []
	RenderingServer.call_on_render_thread(func():
		var rd := RenderingServer.get_rendering_device()
		for map in maps:
			for w in map.wrappers:
				w.texture_rd_rid = RID()
			for t in map.textures:
				rd.free_rid(t)
		for rid in [_pipeline, _shader, _sampler, _asked] + _spare:
			if rid.is_valid():
				rd.free_rid(rid))


static func register_globals() -> void:
	if _globals_added:
		return
	_globals_added = true
	GroundDetail.register_globals()
	PlantWind.register_globals()
	GroundWeather.register_globals()
	WildfireShaders.register_globals()
	var nothing := Projection(Vector4.ZERO, Vector4.ZERO, Vector4.ZERO, Vector4.ZERO)
	for key in Shaders.GLOBALS:
		RenderingServer.global_shader_parameter_add(key, Shaders.GLOBALS[key], nothing)


# --- What there is ------------------------------------------------------------------------------

func _build() -> void:
	_built_with = detail
	_drop_kinds()
	_laid = {}
	var farther := lerpf(0.55, 1.0, detail)
	for name in KINDS:
		var k: Dictionary = KINDS[name]
		if detail <= 0.0 or detail < k.quality:
			continue
		var levels: Array[_Level] = []
		var before := 0.0
		for level: Array in k.levels:
			var l := _Level.new()
			l.name = level[0]
			l.kind = k
			l.first = levels.is_empty()
			l.from = before
			l.reach = level[1] * farther
			l.each = mini(ceili(k.each * minf(1.0, k.fall / maxf(before, 0.1))), k.each)
			l.wide = ceili(l.reach * 2.0 / k.cell) + 1
			# Each ring of 1 m has as many up to `fall` as its area, and the same number from there on
			var whole := clampf(k.fall, before, l.reach)
			l.most = int(PI * (whole * whole - before * before + 2.0 * k.fall * (l.reach - whole)) * k.each / (k.cell * k.cell) * 1.1) + 64
			l.shadow = k.get("shadow", false) and (levels.is_empty() or k.tall > 1.4)
			before = l.reach
			levels.append(l)
		_kinds[name] = levels


## What a level looks like: its mesh, shader and pictures.
func _make_look(l: _Level) -> void:
	if _scenes.is_empty():
		for file in ["rocks", "plants"]:
			var scene: Node = (load(MODELS + file + ".glb") as PackedScene).instantiate()
			for node in scene.find_children("*", "MeshInstance3D", true, false):
				_scenes[str(node.name)] = node.mesh
			scene.free()
	var k := l.kind
	var code := Shaders.code(k.defines, not k.get("one_side", false))
	if not _shaders.has(code):
		var shader := Shader.new()
		shader.code = code
		_shaders[code] = shader
	l.material = ShaderMaterial.new()
	l.material.shader = _shaders[code]
	l.material.set_shader_parameter(&"gc_size", k.size)
	l.material.set_shader_parameter(&"gc_tall", k.tall)
	l.material.set_shader_parameter(&"ir_rows", Vector2i(IRMaterials.row_of("rock" if k.defines.has("ROCK") else "soil" if k.defines.has("LIES") else "vegetation"), IRMaterials.row_of("snow")))
	if k.has("picture"):
		var cards: bool = k.picture == "cards" or (not l.first and k.has("far_picture"))
		l.material.set_shader_parameter(&"gc_picture", load(MODELS + ("cards.webp" if cards else k.picture + "_c.webp")))
	if k.has("relief"):
		l.material.set_shader_parameter(&"gc_relief", load(MODELS + k.relief + "_n.webp"))
	l.mesh = _mesh(l.name, _scenes)
	l.ready = Time.get_ticks_msec() + PREPARING


## The MultiMesh and its instance, made in the server: what is in them is known to the graphics card alone.
func _make_instances(l: _Level) -> void:
	l.multimesh = RenderingServer.multimesh_create()
	RenderingServer.multimesh_allocate_data(l.multimesh, l.room, RenderingServer.MULTIMESH_TRANSFORM_3D, true, true, true)
	RenderingServer.multimesh_set_mesh(l.multimesh, l.mesh.get_rid())
	l.instance = RenderingServer.instance_create2(l.multimesh, get_world_3d().scenario)
	RenderingServer.instance_geometry_set_material_override(l.instance, l.material.get_rid())
	RenderingServer.instance_geometry_set_cast_shadows_setting(l.instance,
			RenderingServer.SHADOW_CASTING_SETTING_ON if l.shadow and shadows else RenderingServer.SHADOW_CASTING_SETTING_OFF)
	var half := Vector3(l.reach + 10.0, l.reach + 10.0, l.reach + 10.0)
	RenderingServer.instance_set_layer_mask(l.instance, 1 | IRScene.TWIN_LAYER) # (its shader knows infrared cameras)
	RenderingServer.instance_set_custom_aabb(l.instance, AABB(-half, half * 2.0))
	RenderingServer.instance_set_visible(l.instance, false)
	l.shown = false


func _drop_kinds() -> void:
	for kind in _kinds:
		for l: _Level in _kinds[kind]:
			if l.instance.is_valid():
				RenderingServer.free_rid(l.instance)
				RenderingServer.free_rid(l.multimesh)
			l.gone = true
			RenderingServer.call_on_render_thread(func():
				if l.buffer.is_valid():
					RenderingServer.get_rendering_device().free_rid(l.buffer))
	_kinds.clear()


func _mesh(name: String, scenes: Dictionary) -> Mesh:
	match name:
		"tuft_a": return Meshes.tuft(9, 3, 0.26, 0.013, 0.6)
		"tuft_b": return Meshes.tuft(7, 2, 0.28, 0.014, 0.55)
		"tuft_c": return Meshes.tuft(5, 1, 0.32, 0.016, 0.45)
		"tuft_d": return Meshes.tuft(3, 1, 0.34, 0.024, 0.4)
		"oats": return Meshes.cards(5, 0.411, 3)
		"poppy": return Meshes.flower(0, 3)
		"daisy": return Meshes.flower(1, 5)
		"crown": return Meshes.flower(2, 4)
		"spike": return Meshes.flower(3, 3)
		"thistle": return Meshes.thistle()
		"litter": return Meshes.litter(9)
	if name.begins_with("card_"):
		var cell := int(name.trim_prefix("card_"))
		return Meshes.cards(cell, [1.452, 0.753, 0.552][cell], 3)
	return scenes[name]


# --- Around the camera --------------------------------------------------------------------------

func _process(delta: float) -> void:
	var eye := _camera()
	_on = enabled and detail > 0.0 and eye != null and RenderingServer.render_loop_enabled and is_visible_in_tree()
	var deep := 0.0
	if _on:
		# High above the ground there is nothing to see of it
		var ground := _ground_below(eye)
		deep = INF if is_nan(ground) else maxf(eye.global_position.y - ground, 0.0)
		_on = deep < 700.0
	if not _on:
		for kind in _kinds:
			_show(kind, false, deep)
		_tufts = 0.0
		_thin_shadows(delta)
		return
	_thin_shadows(delta)
	if _built_with != detail:
		_build()
	_update_maps(eye, delta)
	_tell(eye)
	if _maps[0].wrappers.is_empty() or _maps[0].places[_maps[0].shown].is_empty():
		return
	var now: Dictionary = _seasons.now if is_instance_valid(_seasons) and _seasons.enabled else {}
	var again: bool = _laid.is_empty() or _laid_maps != map_updates
	if not _said.is_empty():
		again = _make_room.callv(_said) or again
		_said = []
	for kind in _kinds:
		var there: bool = now.is_empty() or now.get(KINDS[kind].get("needs", ""), 1.0) > KINDS[kind].get("needs_over", 0.02)
		again = _show(kind, there, deep) or again
	if not again:
		again = (_place_in_engine(_laid).affine_inverse() * eye.global_position).length() > 0.5
	if again:
		_lay_out(eye)
	var place := _place_in_engine(_laid)
	for kind in _kinds:
		for l: _Level in _kinds[kind]:
			if l.visible and l.instance.is_valid():
				RenderingServer.instance_set_transform(l.instance, place)
				if not l.shown and Time.get_ticks_msec() >= l.ready:
					l.shown = true
					RenderingServer.instance_set_visible(l.instance, true)


## True when something is shown that was not laid out.
func _show(kind: String, there: bool, deep: float) -> bool:
	var new := false
	for l: _Level in _kinds[kind]:
		var visible_now := there and l.reach > deep
		if visible_now != l.visible:
			l.visible = visible_now
			if l.shown:
				l.shown = false
				RenderingServer.instance_set_visible(l.instance, false)
			new = new or visible_now
	return new


## The renderer reads the setting in every frame. It changes within a second, so that nobody sees it.
func _thin_shadows(delta: float) -> void:
	if _thickness < 0.0:
		_thickness = float(ProjectSettings.get_setting(CONTACT_THICKNESS, 0.005))
	var want := clampf(_tufts / MEADOW, 0.0, 1.0)
	if want == _thin:
		return
	_thin = move_toward(_thin, want, delta * 3.0)
	ProjectSettings.set_setting(CONTACT_THICKNESS, lerpf(_thickness, minf(THIN, _thickness), _thin))


## The height of the ground under the camera (engine), NAN: not known.
func _ground_below(eye: Camera3D) -> float:
	if eye.has_method(&"terrain_height_now") and &"height" in eye:
		var h: Variant = eye.call(&"terrain_height_now")
		if h != null and not is_nan(h):
			return eye.global_position.y - (float(eye.get(&"height")) - float(h))
	return eye.global_position.y if georeference == null else NAN


## Orders all levels that are shown to be laid out around the camera. Their instances are relative to it.
func _lay_out(eye: Camera3D) -> void:
	_laid = _place_of(eye.global_position)
	_laid_maps = map_updates
	var from := Transform3D(Basis.IDENTITY, eye.global_position) # laid-out place -> engine: the axes are the engine's now
	var lattice := GroundDetail.frame(georeference) * from
	var frames: Array[Projection] = [Projection(lattice)]
	for map in _maps:
		var place := _place_in_engine(map.places[map.shown])
		var scale := Transform3D(Basis.from_scale(Vector3(1.0 / map.metres, 1.0, 1.0 / map.metres)), Vector3(0.5, 0.0, 0.5))
		frames.append(Projection(scale * place.affine_inverse() * from))
	for map in _maps:
		frames.append(Projection(from.affine_inverse() * _place_in_engine(map.places[map.shown])))
	var head := PackedFloat32Array()
	for m in frames:
		for c in 4:
			head.append_array([m[c].x, m[c].y, m[c].z, m[c].w])
	head.append_array([0.0, 0.0, 0.0, lerpf(0.35, 1.0, detail)])
	var here := Vector2(lattice.origin.x, lattice.origin.z)
	var work := []
	for kind in _kinds:
		var k: Dictionary = KINDS[kind]
		var share := PackedFloat32Array()
		share.resize(16)
		for id in k.share:
			share[id] = k.share[id]
		var ends: float = _kinds[kind][-1].reach
		for l: _Level in _kinds[kind]:
			if not l.visible:
				continue
			var first: Vector2 = ((here - Vector2.ONE * l.reach) / float(k.cell)).floor()
			var values := head.duplicate()
			values.append_array(share)
			for v: Vector4 in [k.get("likes", Vector4.ZERO), k.get("groups", Vector4(8, 0, 0, 0)), k.get("slopes", Vector4(-2, -1, 0.7, 0.9)), k.size,
					Vector4(ends, k.fall, l.from, l.reach), Vector4(first.x, first.y, l.wide, k.cell), Vector4(l.each, k.each, k.get("seed", 0.0), k.tall)]:
				values.append_array([v.x, v.y, v.z, v.w])
			var bytes := values.to_byte_array()
			bytes.append_array(PackedInt32Array([2 if k.defines.has("LEDGE") else (1 if k.defines.has("LIES") else 0), l.room, work.size(), 0]).to_byte_array())
			work.append([l, bytes])
	var textures: Array[RID] = []
	for map in _maps:
		textures.append_array([map.textures[map.shown * 2], map.textures[map.shown * 2 + 1]])
	RenderingServer.call_on_render_thread(_place_all.bind(work, textures, _kinds.grass[1] if _kinds.has("grass") and _kinds.grass[1].visible else null))


## Render thread.
func _place_all(work: Array, textures: Array[RID], meadow: _Level) -> void:
	var rd := RenderingServer.get_rendering_device()
	if not _shader.is_valid():
		var source := RDShaderSource.new()
		source.source_compute = Shaders.place_code()
		var spirv := rd.shader_compile_spirv_from_source(source)
		if spirv.compile_error_compute != "":
			push_error("GroundCover: the shader that lays it out failed to compile:\n" + spirv.compile_error_compute)
			return
		_shader = rd.shader_create_from_spirv(spirv, "ground_cover_place")
		_pipeline = rd.compute_pipeline_create(_shader)
		var linear := RDSamplerState.new()
		linear.min_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
		linear.mag_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
		_sampler = rd.sampler_create(linear)
	if work.is_empty():
		return
	var none := PackedByteArray()
	none.resize(MOST_LEVELS * 4)
	if not _asked.is_valid():
		_spare = [rd.storage_buffer_create(80), rd.storage_buffer_create(20)]
		_asked = rd.storage_buffer_create(none.size(), none)
	else:
		rd.buffer_update(_asked, 0, none.size(), none)
	var levels: Array[_Level] = []
	for w in work:
		var l: _Level = w[0]
		levels.append(l)
		var bytes: PackedByteArray = w[1]
		if not l.buffer.is_valid():
			l.buffer = rd.uniform_buffer_create(bytes.size(), bytes)
		else:
			rd.buffer_update(l.buffer, 0, bytes.size(), bytes)
		var made := l.multimesh.is_valid() # else it only counts
		var instances := RenderingServer.multimesh_get_buffer_rd_rid(l.multimesh) if made else _spare[0]
		var commands := RenderingServer.multimesh_get_command_buffer_rd_rid(l.multimesh) if made else _spare[1]
		if not instances.is_valid() or not commands.is_valid():
			continue
		rd.buffer_update(commands, 4, 4, PackedInt32Array([0]).to_byte_array())
		var uniforms: Array[RDUniform] = []
		for i in 8:
			var u := RDUniform.new()
			u.binding = i
			if i < 4:
				u.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
				u.add_id(_sampler)
				u.add_id(textures[i])
			else:
				u.uniform_type = RenderingDevice.UNIFORM_TYPE_UNIFORM_BUFFER if i == 6 else RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
				u.add_id([instances, commands, l.buffer, _asked][i - 4])
			uniforms.append(u)
		var set := UniformSetCacheRD.get_cache(_shader, 0, uniforms)
		var list := rd.compute_list_begin()
		rd.compute_list_bind_compute_pipeline(list, _pipeline)
		rd.compute_list_bind_uniform_set(list, set, 0)
		rd.compute_list_dispatch(list, ceili(l.each * l.wide * l.wide / 64.0), 1, 1)
		rd.compute_list_end()
	rd.buffer_get_data_async(_asked, func(said: PackedByteArray): _hear.call_deferred([levels, said.to_int32_array(), meadow]))


func _hear(answer: Array) -> void:
	_said = answer


## Gives more room to the levels in which more wanted to stand than fit, or nearly so. Right before they are laid out again, so that
## no frame is without them. True when one did.
func _make_room(levels: Array[_Level], asked: PackedInt32Array, meadow: _Level) -> bool:
	var new := false
	for i in mini(levels.size(), asked.size()):
		var l := levels[i]
		if l == meadow:
			_tufts = asked[i]
		if l.gone or asked[i] <= l.room * 0.85 or l.room >= l.most:
			continue
		l.room = clampi(int(asked[i] * 1.5), mini(LEAST_ROOM, l.most), l.most)
		if l.instance.is_valid():
			RenderingServer.free_rid(l.instance)
			RenderingServer.free_rid(l.multimesh)
		else:
			_make_look(l)
		_make_instances(l)
		new = true
	return new


func _camera() -> Camera3D:
	if camera != null and is_instance_valid(camera) and camera.is_inside_tree():
		return camera
	return get_viewport().get_camera_3d()


# --- The maps -----------------------------------------------------------------------------------

## Plants would hide the ground they stand on.
func _show_from_above(node: GeometryInstance3D) -> void:
	if node.layers & 1 and not _is_plant(node):
		node.layers |= Detail.MAP_LAYER


static func _is_plant(node: GeometryInstance3D) -> bool:
	var mesh: Mesh = null
	if node is MultiMeshInstance3D and node.multimesh != null:
		mesh = node.multimesh.mesh
	elif node is MeshInstance3D:
		mesh = node.mesh
	if mesh == null:
		return false
	for s in mesh.get_surface_count():
		var m := mesh.surface_get_material(s)
		if m != null and (m.has_meta(&"plant") or m.has_meta(&"plant_name")):
			return true
	return false


func _make_map(metres: float) -> _Map:
	var map := _Map.new()
	map.metres = metres
	map.viewport = SubViewport.new()
	map.viewport.name = "FromAbove%d" % metres
	map.viewport.size = Vector2i(Shaders.MAP_SIZE, Shaders.MAP_SIZE)
	map.viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	map.viewport.positional_shadow_atlas_size = 0
	map.viewport.gui_disable_input = true
	map.viewport.debug_draw = Viewport.DEBUG_DRAW_UNSHADED
	map.viewport.set_meta(&"own_render_settings", true)
	map.effect = MapEffect.new()
	map.eye = Camera3D.new()
	map.eye.compositor = Compositor.new()
	map.eye.compositor.compositor_effects = [map.effect]
	map.eye.environment = Environment.new()
	map.eye.projection = Camera3D.PROJECTION_ORTHOGONAL
	map.eye.size = metres
	map.eye.near = 1.0
	map.eye.far = 4000.0
	map.eye.cull_mask = Detail.MAP_LAYER
	map.viewport.add_child(map.eye)
	add_child(map.viewport)
	map.eye.current = true
	return map


## Takes the pictures from above again, though nothing seems to have changed.
func refresh() -> void:
	for map in _maps:
		map.wanted = true
		map.since = 1e9


func _update_maps(eye: Camera3D, delta: float) -> void:
	var tiles := int(tileset.get_frame_stats().get("tiles_rendered", 0)) if tileset != null and tileset.has_method(&"get_frame_stats") else 0
	_quiet = _quiet + minf(delta, 0.1) if tiles == _tiles else 0.0 # (a slow frame says little: a few of them, not one)
	if tiles != _tiles:
		_tiles = tiles
		for map in _maps:
			map.wanted = true
	for map in _maps:
		map.since += minf(delta, 0.1)
		if map.drawing: # the picture ordered in the last frame is there
			map.drawing = false
			map.shown = 1 - map.shown
			map_updates += 1
		if map.wrappers.is_empty():
			continue
		var place := map.places[map.shown]
		var moved := INF if place.is_empty() else ((_place_in_engine(place).affine_inverse() * eye.global_position) * Vector3(1, 0.1, 1)).length()
		if moved > map.metres * 0.12 or (map.wanted and (_quiet > 0.45 or map.since > 3.0)) or map.since > 1e8:
			_draw_map(map, eye.global_position)


func _draw_map(map: _Map, at: Vector3) -> void:
	map.wanted = false
	map.since = 0.0
	map.drawing = true
	var next := 1 - map.shown
	map.places[next] = _place_of(at)
	const ABOVE := 1500.0
	map.eye.global_transform = Transform3D(Basis(Vector3.RIGHT, Vector3.FORWARD, Vector3.UP), at + Vector3.UP * ABOVE)
	RenderingServer.call_on_render_thread(map.effect.set_target.bind(map.textures[next * 2], map.textures[next * 2 + 1], ABOVE, map.metres / Shaders.MAP_SIZE))
	map.viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


## A place of the engine and its axes, kept on the Earth: the origin moves.
func _place_of(at: Vector3) -> Dictionary:
	var here := _ecef()
	var to_earth := _turn().inverse()
	var offset := to_earth * at
	return {"ecef": PackedFloat64Array([here[0] + offset.x, here[1] + offset.y, here[2] + offset.z]), "axes": to_earth}


## The same in the engine now.
func _place_in_engine(place: Dictionary) -> Transform3D:
	var here := _ecef()
	var turn := _turn()
	var e: PackedFloat64Array = place.ecef
	return Transform3D((turn * (place.axes as Basis)).orthonormalized(), turn * Vector3(e[0] - here[0], e[1] - here[1], e[2] - here[2]))


func _ecef() -> PackedFloat64Array:
	if georeference == null:
		return PackedFloat64Array([0.0, 0.0, 0.0])
	return PackedFloat64Array([georeference.get(&"ecefX"), georeference.get(&"ecefY"), georeference.get(&"ecefZ")])


func _turn() -> Basis:
	return georeference.get_tx_ecef_to_engine().basis.orthonormalized() if georeference != null else Basis.IDENTITY


func _tell(eye: Camera3D) -> void:
	var p := eye.global_position
	var places := Projection(Vector4.ZERO, Vector4.ZERO, Vector4.ZERO, Vector4.ZERO)
	var winds := places
	var found: Array[Dictionary] = []
	for wash in get_tree().get_nodes_in_group(&"rotor_wash"):
		var w: Dictionary = wash.ground_wind()
		if not w.is_empty():
			found.append(w)
	found.sort_custom(func(a, b): return a.at.distance_squared_to(p) < b.at.distance_squared_to(p))
	for i in mini(found.size(), 4):
		var w := found[i]
		places[i] = Vector4(w.at.x, w.at.y, w.at.z, w.radius)
		winds[i] = Vector4(w.speed, w.time, 0, 0)
	RenderingServer.global_shader_parameter_set(&"ground_cover_rotors", places)
	RenderingServer.global_shader_parameter_set(&"ground_cover_winds", winds)


# --- Render thread ------------------------------------------------------------------------

func _create_gpu_resources() -> void:
	var rd := RenderingServer.get_rendering_device()
	for map in _maps:
		var wrappers: Array[Texture2DRD] = []
		for i in 4:
			var f := RDTextureFormat.new()
			f.format = RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT if i % 2 == 0 else RenderingDevice.DATA_FORMAT_R32G32B32A32_SFLOAT
			f.width = Shaders.MAP_SIZE
			f.height = Shaders.MAP_SIZE
			f.usage_bits = RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_STORAGE_BIT \
					| RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_TO_BIT
			var t := rd.texture_create(f, RDTextureView.new())
			rd.texture_clear(t, Color(0, 0, 0, -1) if i % 2 == 0 else Color(Shaders.NOTHING, 0, 0, 0), 0, 1, 0, 1)
			map.textures.append(t)
			var wrapper := Texture2DRD.new()
			wrapper.texture_rd_rid = t
			wrappers.append(wrapper)
		map.wrappers = wrappers
