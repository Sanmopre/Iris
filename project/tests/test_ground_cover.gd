extends SceneTree
## Test of GroundCover and GroundDetail: what stands on a small meadow with a road through it, that nothing stands on the road,
## that it is all at the same places when the camera moves and comes back, and that `detail` and the season change it.
##
## Needs a RenderingDevice (a window or xvfb); headless, only the shader code is tested.
##
## Usage (exit code 0 = pass, 1 = fail):
##   godot --path project --resolution 320x180 --script res://tests/test_ground_cover.gd

const Shaders := preload("res://addons/iris_world/ground/ground_cover_shaders.gd")
const SIDE := 240.0 # of the ground (m); its east half is a road

var _failures: Array[String] = []
var _cover: GroundCover
var _camera: Camera3D
var _read := {}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_check(Shaders.code({"GRASS": ""}).contains("#define GRASS") and not Shaders.code({}).contains("SEASON_HEAD"), "the shader of a kind")
	if RenderingServer.get_rendering_device() != null:
		await _test_places()
	else:
		print("[cover] no RenderingDevice: no plants")
	print("[cover] %s" % ("PASS" if _failures.is_empty() else "FAIL: " + ", ".join(_failures)))
	quit(0 if _failures.is_empty() else 1)


func _test_places() -> void:
	var scene := Node3D.new()
	root.add_child(scene)
	_camera = Camera3D.new()
	scene.add_child(_camera)
	_camera.position = Vector3(0, 1.7, 0)
	var tiles := Node3D.new()
	scene.add_child(tiles)
	tiles.add_child(_ground())
	var seasons := Seasons.new()
	seasons.tileset = tiles
	seasons.fixed_day = 120
	scene.add_child(seasons)
	var detail := GroundDetail.new()
	detail.tileset = tiles
	scene.add_child(detail)
	_cover = GroundCover.new()
	_cover.tileset = tiles
	_cover.camera = _camera
	_cover.detail = 0.6
	scene.add_child(_cover)

	var grass := await _places("grass", 1)
	_check(grass.size() > 200, "grass stands on the meadow (%d tufts from 5 to 12 m)" % grass.size())
	_check(grass.keys().all(func(p: Vector2) -> bool: return p.x < 1.5), "none on the road" + " (its edge is frayed)")
	var worst := 0.0
	for p in grass:
		worst = maxf(worst, absf(grass[p]))
	_check(worst < 0.15, "its foot is on the ground (%.3f m)" % worst)
	_check(not (await _places("poppy", 0)).is_empty(), "poppies in April")

	_camera.position.z = 3.0
	await _places("grass", 1)
	_camera.position.z = 0.0
	var again := await _places("grass", 1)
	# (a few fall to the other side of a rounded centimetre)
	var same := grass.keys().filter(func(p: Vector2) -> bool: return again.has(p)).size()
	_check(same > grass.size() * 0.97, "all of it is there again after a walk (%d of %d)" % [same, grass.size()])

	_check(ProjectSettings.get_setting(GroundCover.CONTACT_THICKNESS) <= 0.005, "thin shadows in a meadow")
	seasons.fixed_day = 15
	for i in 3:
		await process_frame
	_check(not _cover._kinds.poppy[0].visible, "no poppies in January")
	_cover.detail = 0.0
	for i in 2:
		await process_frame
	_check(not _cover._kinds.grass[0].visible, "nothing at detail 0")
	scene.free()


## The places (x and z, to the centimetre) of a level of a kind around the camera -> their height.
func _places(kind: String, level: int) -> Dictionary:
	_cover.refresh()
	for i in 10:
		await process_frame
	_read = {}
	if not _cover._kinds.has(kind):
		return {}
	var l = _cover._kinds[kind][level]
	if not l.multimesh.is_valid():
		return {} # nothing ever wanted to stand there
	var offset := _camera.position
	RenderingServer.call_on_render_thread(func():
		var rd := RenderingServer.get_rendering_device()
		var command := rd.buffer_get_data(RenderingServer.multimesh_get_command_buffer_rd_rid(l.multimesh), 0, 20)
		var count := command.decode_u32(4)
		if count > 0:
			_read = {"count": count, "data": rd.buffer_get_data(RenderingServer.multimesh_get_buffer_rd_rid(l.multimesh), 0, count * 80).to_float32_array()})
	for i in 2:
		await process_frame
	var out := {}
	for i in _read.get("count", 0):
		var at := Vector3(_read.data[i * 20 + 3], _read.data[i * 20 + 7], _read.data[i * 20 + 11]) + offset
		var here := Vector2(at.x, at.z)
		if here.distance_to(Vector2(offset.x, offset.z)) > 5.5 and here.distance_to(Vector2(offset.x, offset.z)) < 10.0:
			out[here.snapped(Vector2.ONE * 0.02)] = at.y
		elif level == 0:
			out[here.snapped(Vector2.ONE * 0.02)] = at.y
	return out


## A flat meadow, the road on its east side.
func _ground() -> MeshInstance3D:
	var plane := PlaneMesh.new()
	plane.size = Vector2(SIDE, SIDE)
	var classes := Image.create(240, 240, false, Image.FORMAT_L8)
	classes.fill(Color8(5, 5, 5))
	classes.fill_rect(Rect2i(120, 0, 120, 240), Color8(8, 8, 8))
	var photo := Image.create(4, 4, false, Image.FORMAT_RGB8)
	photo.fill(Color(0.55, 0.50, 0.33))
	var material := StandardMaterial3D.new()
	material.albedo_texture = ImageTexture.create_from_image(photo)
	material.set_meta(&"landcover_class_texture", ImageTexture.create_from_image(classes))
	var ground := MeshInstance3D.new()
	ground.mesh = plane
	ground.mesh.surface_set_material(0, material)
	return ground


func _check(ok: bool, what: String) -> void:
	print("  %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_failures.append(what)
