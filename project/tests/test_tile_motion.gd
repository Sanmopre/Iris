extends SceneTree
## Test of TileMotion: how fast turbines turn, what several computers share, the code for the materials, and pictures of a flag,
## a rotor and a traffic light that a test makes as the loader does: they move with the wind, and the same instant is the same
## picture.
##
## Needs a RenderingDevice (a window or xvfb) for the pictures; headless, only the first part is tested.
##
## Usage (exit code 0 = pass, 1 = fail):
##   godot --path project --resolution 320x320 --script res://tests/test_tile_motion.gd

const Shaders := preload("res://addons/iris_world/motion/tile_motion_shaders.gd")
const KINDS := ["rotor", "yaw", "hang", "on_wire", "flag", "windsock", "jet", "ripples", "signal", "afloat"]

var _failures: Array[String] = []


## Only the sea's height, nothing drawn.
class Sea extends Ocean:
	func _ready() -> void:
		set_process(false)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_course()
	if RenderingServer.get_rendering_device() != null:
		await _test_pictures()
	else:
		print("[motion] no RenderingDevice: no pictures")
	print("[motion] %s" % ("PASS" if _failures.is_empty() else "FAIL: " + ", ".join(_failures)))
	quit(0 if _failures.is_empty() else 1)


func _test_course() -> void:
	var a := TileMotion.new()
	_check(a.rotor_speed(1.0) == 0.0 and a.rotor_speed(25.0) == 0.0, "turbines stand still in calm air and in a storm")
	_check(is_equal_approx(a.rotor_speed(12.0), 16.0 * TAU / 60.0) and a.rotor_speed(4.0) < a.rotor_speed(7.0), "between them the wind sets their speed")
	var b := TileMotion.new()
	var air := Atmosphere.new()
	air.wind_speed = 9.0
	air.wind_direction = 270.0
	for node: TileMotion in [a, b]:
		node.atmosphere = air
	TileMotion.register_globals()
	a._process(1.0)
	_check(absf(angle_difference(a.facing, deg_to_rad(270.0))) < 1e-4, "turbines look into the wind")
	air.wind_direction = 0.0
	a._process(1.0)
	_check(absf(angle_difference(a.facing, deg_to_rad(270.0))) < 0.2, "they follow it slowly")
	for i in 300:
		a._process(1.0)
	_check(absf(angle_difference(a.facing, 0.0)) < 1e-3, "but they do")
	# In one step or many: the same way
	a.turned = 0.0
	b.turned = 0.0
	b._process(0.0)
	for i in 50:
		a._process(0.02)
	b._process(1.0)
	_check(absf(a.turned - b.turned) < 1e-3 and a.turned > 0.5, "at any frame rate they turn as far")
	a.free()
	b.free()
	air.free()
	for kind: String in KINDS:
		_check(Shaders.lines(kind) != null, "there is code for " + kind)
	_check(Shaders.lines("smoke") == null and Shaders.lines("dance") == null, "smoke is drawn elsewhere, unknown words stand still")


## From the south: a flag at x = -5, a rotor in the middle, a red and a green lamp on the right.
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
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 16.0
	camera.position = Vector3(0, 0, 40)
	scene.add_child(camera)
	var tiles := Node3D.new()
	scene.add_child(tiles)
	_thing(tiles, Vector3(-5, 0, 0), Vector3(1.7, 1.1, 0.02), Vector3(0.85, 0, 0), "flag", Vector4(1.7, 0, 0, 0))
	_thing(tiles, Vector3(0, 0, 0), Vector3(0.4, 5.0, 0.2), Vector3(0, 2.5, 0), "rotor", Vector4(0, 16, 0, 0))
	_thing(tiles, Vector3(7, 0, 0), Vector3(1, 1, 1), Vector3(0, 2, 0), "signal", Vector4(0, 0, 0, 0), Color(0.3, 0, 0))
	_thing(tiles, Vector3(7, 0, 0), Vector3(1, 1, 1), Vector3(0, -2, 0), "signal", Vector4(2, 0, 0, 0), Color(0, 0.3, 0))
	_thing(tiles, Vector3(-5.5, 4.5, 0), Vector3(3, 0.4, 1), Vector3.ZERO, "afloat", Vector4.ZERO)
	var air := Atmosphere.new() # (only its wind; it is not in the scene)
	air.wind_speed = 9.0
	air.wind_direction = 270.0 # from the west: to the right
	var motion := TileMotion.new()
	motion.atmosphere = air
	motion.tileset = tiles
	motion.easing = 0.0
	motion.turbine_easing = 0.0
	motion.shared_time = 100.0
	scene.add_child(motion)
	await _picture(10)
	var flag := Rect2(-8, -2, 6, 4)
	var blade := Rect2(-6 + 3.2, -6, 5.6, 12)
	var first := await _picture()
	_check(_middle(first, flag).x > -4.8 and _middle(first, flag).x < -3.2, "the flag flies downwind (%.2f)" % _middle(first, flag).x)
	air.wind_direction = 90.0
	var other := await _picture()
	_check(_middle(other, flag).x < -5.2, "and to the other side when the wind turns (%.2f)" % _middle(other, flag).x)
	air.wind_direction = 180.0 # from the south, towards which the rotor then looks
	motion.turned = 0.0
	var still := await _picture()
	motion.turned = PI / 2.0 # a rotor of 90 m; smaller ones turn faster, so not by a right angle
	var turned := await _picture()
	_check(_middle(still, blade).distance_to(_middle(turned, blade)) > 0.8, "the rotor has turned (%s, %s)" % [_middle(still, blade), _middle(turned, blade)])
	var again := await _picture()
	_check(_middle(again, blade).distance_to(_middle(turned, blade)) < 0.02, "the same instant is the same picture")
	# A round of the traffic lights: each is lit for a while, never both
	var lit := [0, 0, 0]
	for i in 12:
		motion.shared_time = 100.0 + i * Shaders.ROUND / 12.0
		var now := await _picture(12) # (the last pictures shine through for a while)
		var red := _brightest(now, Rect2(6, 1, 2, 2)) > 0.6
		var green := _brightest(now, Rect2(6, -3, 2, 2)) > 0.6
		lit[0] += int(red)
		lit[1] += int(green)
		lit[2] += int(red and green)
	_check(lit[0] >= 3 and lit[1] >= 3 and lit[2] == 0, "red and green take turns (%s of 12)" % [lit])
	# a jetty on the tide
	var sea := Sea.new()
	sea.add_to_group(&"ocean")
	scene.add_child(sea)
	var low := _middle(await _picture(5), Rect2(-8, 3, 5, 5))
	sea.tide_now = 1.5
	var high := _middle(await _picture(5), Rect2(-8, 3, 5, 5))
	_check(absf(high.y - low.y - 1.5) < 0.1, "a jetty rises with the tide (%.2f m)" % (high.y - low.y))
	motion.enabled = false
	var off := await _picture(5)
	_check(absf(_middle(off, flag).x + 4.15) < 0.1, "switched off: as it was made (%.2f)" % _middle(off, flag).x)
	scene.queue_free()
	air.free()
	await process_frame


func _thing(parent: Node3D, at: Vector3, size: Vector3, middle: Vector3, motion: String, values: Vector4, color := Color.WHITE) -> void:
	var node := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	box.subdivide_width = 12
	box.subdivide_height = 12
	var arrays := box.get_mesh_arrays()
	for i in arrays[Mesh.ARRAY_VERTEX].size():
		arrays[Mesh.ARRAY_VERTEX][i] += middle
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.set_meta(&"motion", motion)
	material.set_meta(&"motion_values", values)
	mesh.surface_set_material(0, material)
	node.mesh = mesh
	node.position = at
	parent.add_child(node)


func _picture(frames := 3) -> Image:
	for i in frames:
		await process_frame
	return root.get_texture().get_image()


## Part of the picture (m, y up).
func _part(picture: Image, part: Rect2) -> Rect2i:
	var scale := picture.get_height() / 16.0
	var middle := Vector2(picture.get_size()) * 0.5
	return Rect2i(Rect2(middle.x + part.position.x * scale, middle.y - part.end.y * scale, part.size.x * scale, part.size.y * scale)) \
			.intersection(Rect2i(Vector2i.ZERO, picture.get_size()))


## The middle of what is drawn in a part of the picture (m).
func _middle(picture: Image, part: Rect2) -> Vector2:
	var pixels := _part(picture, part)
	var sum := Vector2.ZERO
	var weight := 0.0
	for y in range(pixels.position.y, pixels.end.y):
		for x in range(pixels.position.x, pixels.end.x):
			var w := picture.get_pixel(x, y).get_luminance()
			if w > 0.1:
				sum += Vector2(x + 0.5, y + 0.5)
				weight += 1.0
	var scale := picture.get_height() / 16.0
	var at := (sum / maxf(weight, 1.0) - Vector2(picture.get_size()) * 0.5) / scale
	return Vector2(at.x, -at.y)


func _brightest(picture: Image, part: Rect2) -> float:
	var pixels := _part(picture, part)
	var most := 0.0
	for y in range(pixels.position.y, pixels.end.y):
		for x in range(pixels.position.x, pixels.end.x):
			var c := picture.get_pixel(x, y)
			most = maxf(most, maxf(c.r, maxf(c.g, c.b)))
	return most


func _check(ok: bool, what: String) -> void:
	print("[motion] %s: %s" % ["ok" if ok else "FAILED", what])
	if not ok:
		_failures.append(what)
