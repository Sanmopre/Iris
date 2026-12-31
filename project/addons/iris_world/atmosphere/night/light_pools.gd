extends RefCounted
## The light on the ground under every lamp of NightLights: a map around the camera of what all lamps together throw on level
## ground (night_pools.gdshader), which the materials of the tiles add to their own look (TileMaterials, pool_shaders.gd). It costs
## one picture when the camera has moved on or lamps have come or gone, however many lamps there are. The lamps nearest the
## camera have real lights instead and are left out.
##
## The map is fixed to the Earth: its middle and axes are remembered in Earth-centred coordinates.

const Shaders := preload("pool_shaders.gd")
const SHADER := preload("../night_pools.gdshader")
const FAR_RECT := Rect2(-1e6, -1e6, 2e6, 2e6)

## For tests: how often the map was drawn.
var updates := 0

var _night: NightLights
var _viewport: SubViewport
var _quads: ArrayMesh
var _places := {} # the map in use, and the one being drawn: {ecef, axes}
var _next := {}
var _drawing := 0
var _items := {} # key of a batch -> MultiMeshInstance2D
var _seen := [] # what the map was drawn for
static var _globals_added := false
static var _nothing: ImageTexture


func _init(night: NightLights) -> void:
	_night = night


static func register_globals() -> void:
	if _globals_added:
		return
	_globals_added = true
	_nothing = ImageTexture.create_from_image(Image.create(1, 1, false, Image.FORMAT_RGBAH))
	RenderingServer.global_shader_parameter_add(&"night_pools", RenderingServer.GLOBAL_VAR_TYPE_VEC4, Vector4.ZERO)
	RenderingServer.global_shader_parameter_add(&"night_pools_frame", RenderingServer.GLOBAL_VAR_TYPE_MAT4, Projection.IDENTITY)
	RenderingServer.global_shader_parameter_add(&"night_pools_map", RenderingServer.GLOBAL_VAR_TYPE_SAMPLER2D, _nothing.get_rid())


func leave() -> void:
	if _globals_added:
		RenderingServer.global_shader_parameter_set(&"night_pools", Vector4.ZERO)
		RenderingServer.global_shader_parameter_set(&"night_pools_map", _nothing.get_rid())


## Every frame. energy: the light under a lamp (display units).
func update(energy: float) -> void:
	if not _globals_added:
		return
	if _drawing > 0: # the picture ordered in the last frame is there
		_drawing -= 1
		if _drawing == 0:
			_places = _next
			updates += 1
			RenderingServer.global_shader_parameter_set(&"night_pools_map", _viewport.get_texture().get_rid())
	var there := not _places.is_empty() and energy > 0.0 and _night.pool_map_size > 0
	RenderingServer.global_shader_parameter_set(&"night_pools", Vector4(energy if there else 0.0, _night.pool_map_size, 0.0, 0.0))
	if there:
		RenderingServer.global_shader_parameter_set(&"night_pools_frame", Projection(_in_engine(_places).affine_inverse()))


## A few times a second: draws the map again if it has to be. batches: [{key, mesh: MultiMesh, node: Node3D whose axes the lamps are
## in, color, brightness}], loose: [world position, height above the street, brightness 0..1] of single lamps, real: world
## positions of the lamps that have a light of their own.
func refresh(camera: Vector3, batches: Array, loose: Array, loose_color: Color, real: PackedVector3Array) -> void:
	if _night.pool_map_size <= 0 or not RenderingServer.render_loop_enabled or RenderingServer.get_rendering_device() == null or _drawing > 0:
		return
	var moved := INF if _places.is_empty() else (_in_engine(_places).affine_inverse() * camera * Vector3(1, 0.3, 1)).length()
	var now := [_night.areas.all(), _night.pool_map_size, real.size(), loose.size()]
	for b in batches:
		now.append([b.key, b.brightness, b.color])
	# Which lamps have real lights: their places in the map, as they do not change while the origin moves
	var back := Transform3D.IDENTITY if _places.is_empty() else _in_engine(_places).affine_inverse()
	for p in real:
		now.append(Vector3i((back * p).round()))
	if moved < Shaders.FIRST_HALF * 0.12 and now == _seen:
		return
	if batches.is_empty() and loose.is_empty() and _places.is_empty():
		return
	_make()
	_next = _place_at(camera)
	var frame := _in_engine(_next)
	var to_map := frame.affine_inverse()
	_seen = now if moved < Shaders.FIRST_HALF * 0.12 else []
	var lights := PackedVector4Array()
	for p in real.slice(0, 256):
		var q := to_map * p
		lights.append(Vector4(q.x, q.y, q.z, 0.0))
	lights.resize(256)
	var used := {}
	for b in batches:
		if b.brightness > 0.0:
			used[b.key] = true
			_draw(b.key, b.mesh, to_map * (b.node as Node3D).global_transform, frame, b.color, b.brightness, lights, mini(real.size(), 256))
	if not loose.is_empty():
		used["loose"] = true
		_draw("loose", _mesh_of(loose, to_map), Transform3D.IDENTITY, frame, loose_color, 1.0, lights, mini(real.size(), 256))
	for key in _items.keys():
		if not used.has(key):
			_items[key].queue_free()
			_items.erase(key)
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	_drawing = 2


func _draw(key: Variant, mesh: MultiMesh, to_map: Transform3D, frame: Transform3D, color: Color, brightness: float, real: PackedVector4Array, count: int) -> void:
	var item: MultiMeshInstance2D = _items.get(key)
	if item == null:
		item = MultiMeshInstance2D.new()
		item.material = ShaderMaterial.new()
		item.material.shader = SHADER
		_viewport.add_child(item)
		RenderingServer.canvas_item_set_custom_rect(item.get_canvas_item(), true, FAR_RECT)
		_items[key] = item
	item.multimesh = mesh
	var m: ShaderMaterial = item.material
	m.set_shader_parameter(&"to_map", Projection(to_map))
	m.set_shader_parameter(&"to_world", Projection(frame))
	m.set_shader_parameter(&"map_size", float(_night.pool_map_size))
	m.set_shader_parameter(&"first_half", Shaders.FIRST_HALF)
	m.set_shader_parameter(&"base", Shaders.BASE)
	m.set_shader_parameter(&"color", Vector3(color.r, color.g, color.b))
	m.set_shader_parameter(&"brightness", brightness)
	m.set_shader_parameter(&"real_count", count)
	m.set_shader_parameter(&"real_lamps", real)
	_night.areas.give_to(m)


## The lamps of a batch for the shader: places in the axes of their mesh, height above the street, brightness.
func batch(places: PackedVector3Array, height: float) -> MultiMesh:
	var mesh := _empty_mesh(places.size())
	var data := PackedFloat32Array()
	data.resize(places.size() * 12)
	for i in places.size():
		_write(data, i, places[i], height, 1.0)
	mesh.buffer = data
	return mesh


func _mesh_of(loose: Array, to_map: Transform3D) -> MultiMesh:
	var mesh := _empty_mesh(loose.size())
	var data := PackedFloat32Array()
	data.resize(loose.size() * 12)
	for i in loose.size():
		_write(data, i, to_map * (loose[i][0] as Vector3), loose[i][1], loose[i][2])
	mesh.buffer = data
	return mesh


static func _write(data: PackedFloat32Array, i: int, at: Vector3, height: float, brightness: float) -> void:
	var n := i * 12 # two rows of the transform, then the custom numbers
	data[n] = 1.0
	data[n + 5] = 1.0
	data[n + 8] = at.x
	data[n + 9] = at.y
	data[n + 10] = at.z
	data[n + 11] = clampf(height, 0.5, 60.0) + 64.0 * roundf(clampf(brightness, 0.0, 1.0) * 63.0)


func _empty_mesh(count: int) -> MultiMesh:
	if _quads == null:
		_quads = _make_quads()
	var mesh := MultiMesh.new()
	mesh.transform_format = MultiMesh.TRANSFORM_2D
	mesh.use_custom_data = true
	mesh.mesh = _quads
	mesh.instance_count = count
	return mesh


static func _make_quads() -> ArrayMesh:
	var points := PackedVector2Array()
	var indices := PackedInt32Array()
	for square in Shaders.LEVELS:
		var n := points.size()
		for corner in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
			points.append(corner + Vector2(square * 10.0, 0.0))
		indices.append_array([n, n + 1, n + 2, n, n + 2, n + 3])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _make() -> void:
	if _viewport == null:
		_viewport = SubViewport.new()
		_viewport.name = "LightPools"
		_viewport.disable_3d = true
		_viewport.transparent_bg = true
		_viewport.use_hdr_2d = true
		_viewport.gui_disable_input = true
		_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
		_viewport.set_meta(&"own_render_settings", true)
		_night.add_child(_viewport)
	_viewport.size = Vector2i(_night.pool_map_size, _night.pool_map_size)


## A map around the camera: level there, north up.
func _place_at(camera: Vector3) -> Dictionary:
	var here := _ecef()
	var back := _turn().inverse()
	var offset := back * camera
	return {"ecef": PackedFloat64Array([here[0] + offset.x, here[1] + offset.y, here[2] + offset.z]), "axes": back}


func _in_engine(map: Dictionary) -> Transform3D:
	var here := _ecef()
	var turn := _turn()
	var e: PackedFloat64Array = map.ecef
	return Transform3D((turn * (map.axes as Basis)).orthonormalized(), turn * Vector3(e[0] - here[0], e[1] - here[1], e[2] - here[2]))


func _georeference() -> Node3D:
	return _night.atmosphere.celestial_lights.georeference if _night.atmosphere != null and _night.atmosphere.celestial_lights != null else null


func _ecef() -> PackedFloat64Array:
	var g := _georeference()
	return PackedFloat64Array([g.get(&"ecefX"), g.get(&"ecefY"), g.get(&"ecefZ")]) if g != null else PackedFloat64Array([0.0, 0.0, 0.0])


func _turn() -> Basis:
	var g := _georeference()
	return g.get_tx_ecef_to_engine().basis.orthonormalized() if g != null else Basis.IDENTITY
