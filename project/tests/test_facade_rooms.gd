extends SceneTree
## Test of FacadeRooms: which materials get rooms, and what a wall with one kind of window looks like: rooms near by, the picture's own glass
## far away and without the node, and windows that are set back in the wall.
##
## Needs a RenderingDevice (a window or xvfb) for the pictures; headless, only the other parts are tested.
##
## Usage (exit code 0 = pass, 1 = fail):
##   godot --path project --resolution 320x320 --script res://tests/test_facade_rooms.gd

## Two bays of 3 m, two storeys of 3 m; windows in the middle of their cell, half as wide and as high.
const LAYOUT := [2.0, 2.0, 0.25, 0.75, 0.5, 6.0, 6.0, 0.0]
const WALL := Color(0.8, 0.2, 0.2)
const GLASS := Color(0.02, 0.02, 0.2)

var _failures: Array[String] = []
var _camera: Camera3D


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	Engine.max_fps = 60
	_test_materials()
	if RenderingServer.get_rendering_device() != null:
		await _test_pictures()
	else:
		print("[rooms] no RenderingDevice: no pictures")
	print("[rooms] %s" % ("PASS" if _failures.is_empty() else "FAIL: " + ", ".join(_failures)))
	quit(0 if _failures.is_empty() else 1)


func _test_materials() -> void:
	var rooms := FacadeRooms.new()
	var m := _wall()
	_check(rooms.material_key(m) != "", "a wall with a layout gets rooms")
	m.normal_enabled = false
	_check(rooms.material_key(m) == "", "a wall without a normal map does not (it has no tangents)")
	m = _wall()
	m.remove_meta(&"facade")
	_check(rooms.material_key(m) == "" and FacadeRooms.layout(m).is_empty(), "nor does any other surface")
	rooms.enabled = false
	_check(not rooms.patches_materials(), "switched off: no surface")
	rooms.free()


func _test_pictures() -> void:
	var scene := Node3D.new()
	root.add_child(scene)
	var world := WorldEnvironment.new()
	world.environment = Environment.new()
	world.environment.background_mode = Environment.BG_COLOR
	world.environment.background_color = Color.BLACK
	world.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	world.environment.ambient_light_color = Color.WHITE
	scene.add_child(world)
	_camera = Camera3D.new()
	scene.add_child(_camera)
	var tiles := Node3D.new()
	scene.add_child(tiles)
	var quad := QuadMesh.new()
	quad.size = Vector2(24, 24)
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, quad.get_mesh_arrays())
	var material := _wall()
	material.uv1_scale = Vector3(4, 4, 1)
	mesh.surface_set_material(0, material)
	var node := MeshInstance3D.new()
	node.mesh = mesh
	tiles.add_child(node)
	var rooms := FacadeRooms.new()
	rooms.tileset = tiles
	rooms.room_brightness = 1.0
	scene.add_child(rooms)

	# Straight at the window whose middle is at (1.5, 1.5)
	_look(Vector3(1.5, 1.5, 6), Vector3(1.5, 1.5, 0))
	var near := await _picture(12)
	var glass := near.get_pixel(near.get_width() / 2, near.get_height() / 2)
	_check(glass.b < glass.r + 0.08, "a room is seen instead of the painted glass %s" % glass)
	_check(_is_wall(near, Vector3(1.5, 2.8, 0)), "the wall stays as it is")
	rooms.enabled = false
	var off := await _picture(12)
	glass = off.get_pixel(off.get_width() / 2, off.get_height() / 2)
	_check(glass.b > glass.r + 0.1, "switched off: the painted glass %s" % glass)
	rooms.enabled = true
	rooms.room_distance = 4.0
	rooms.relief_distance = 4.0
	var far := await _picture(12)
	glass = far.get_pixel(far.get_width() / 2, far.get_height() / 2)
	_check(glass.b > glass.r + 0.1, "farther away than room_distance: the painted glass %s" % glass)

	# From the right along the wall: at the far edge of the opening its side is seen, not the glass
	_look(Vector3(7.5, 1.5, 3.5), Vector3(1.5, 1.5, 0))
	var flat := await _picture(6)
	rooms.relief_distance = 60.0
	var deep := await _picture(6)
	var beside := Vector3(0.85, 1.5, 0) # in the opening, 10 cm from its far edge
	_check(not _is_wall(flat, beside), "a flat window reaches its edge")
	_check(_is_wall(deep, beside), "a window that is set back shows the side of its opening")
	_check(_is_wall(deep, Vector3(3.0, 1.5, 0)), "between two windows there is wall")
	scene.queue_free()
	await process_frame


func _look(from: Vector3, at: Vector3) -> void:
	_camera.position = from
	_camera.look_at(at)


func _picture(frames: int) -> Image:
	for i in frames:
		await process_frame
	await RenderingServer.frame_post_draw
	return root.get_texture().get_image()


func _is_wall(picture: Image, place: Vector3) -> bool:
	var at := _camera.unproject_position(place) * picture.get_height() / root.get_visible_rect().size.y
	var c := picture.get_pixel(clampi(int(at.x), 0, picture.get_width() - 1), clampi(int(at.y), 0, picture.get_height() - 1))
	return c.r > c.b * 1.6 and c.r > c.g * 1.6


## A wall whose windows are 0.5 m deep openings with blue glass.
func _wall() -> StandardMaterial3D:
	var color := Image.create(128, 128, false, Image.FORMAT_RGB8)
	var depth := Image.create(128, 128, false, Image.FORMAT_RGB8)
	for y in 128:
		for x in 128:
			var inside := absf(fmod(x + 0.5, 64.0) - 32.0) < 16.0 and absf(fmod(y + 0.5, 64.0) - 32.0) < 16.0
			color.set_pixel(x, y, GLASS if inside else WALL)
			depth.set_pixel(x, y, Color(0.0 if inside else 1.0, 0.8, 0.0))
	var flat := Image.create(4, 4, false, Image.FORMAT_RGB8)
	flat.fill(Color(0.5, 0.5, 1.0))
	var m := StandardMaterial3D.new()
	m.albedo_texture = ImageTexture.create_from_image(color)
	m.roughness_texture = ImageTexture.create_from_image(depth)
	m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	m.normal_enabled = true
	m.normal_texture = ImageTexture.create_from_image(flat)
	m.set_meta(&"facade", PackedFloat32Array(LAYOUT))
	return m


func _check(ok: bool, what: String) -> void:
	print("[rooms] %s: %s" % ["ok" if ok else "FAILED", what])
	if not ok:
		_failures.append(what)
