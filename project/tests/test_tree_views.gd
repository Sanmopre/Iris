extends SceneTree
## Test of TreeViews: which materials it draws, and that one card shows a "tree" of three coloured balls from every side as
## it is: each ball where it stands, its sunny side to the sun, its depth in front of or behind what else is there.
##
## Needs a RenderingDevice (a window or xvfb) for the pictures; headless, only the other parts are tested.
##
## Usage (exit code 0 = pass, 1 = fail):
##   godot --path project --resolution 320x320 --script res://tests/test_tree_views.gd

const Shaders := preload("res://addons/iris_world/ground/tree_views_shaders.gd")
const SurfaceShader := preload("res://addons/cesium_godot/atmosphere/surface_shader.gd")
const GRID := 8
const PIXELS := 32
const CENTRE := Vector3(0.3, 5.0, -0.2)
const RADIUS := 5.0
const BALL := 1.2
## Where the balls are, from the centre
const BALLS := [[Vector3(3, 0, 0), Color(1, 0, 0)], [Vector3(0, 3, 0), Color(0, 1, 0)], [Vector3(0, -1, 3), Color(0, 0, 1)]]

var _failures: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	Engine.max_fps = 60
	await _test_keys()
	if RenderingServer.get_rendering_device() != null:
		await _test_pictures()
	else:
		print("[views] no RenderingDevice: no pictures")
	print("[views] %s" % ("PASS" if _failures.is_empty() else "FAIL: " + ", ".join(_failures)))
	quit(0 if _failures.is_empty() else 1)


func _test_keys() -> void:
	var views := TreeViews.new()
	var seasons := Seasons.new()
	var far := StandardMaterial3D.new()
	far.set_meta(&"plant_name", "foliage_far_deciduous_oak_oak_a")
	var near := StandardMaterial3D.new()
	near.set_meta(&"plant_name", "foliage_oak")
	near.set_meta(&"plant", 2)
	_check(views.material_key(far) == "" and seasons.material_key(far) == "far", "a card without pictures from all sides stays as it is")
	_give_views(far, null, null)
	_check(views.material_key(far) == "views|8|", "one with them turns to the camera")
	_check(views.material_key(near) == "leaves", "near leaves have the green of their tree")
	_check(seasons.material_key(far) == "far", "without the node the seasons colour the crossed cards")
	root.add_child(views)
	_check(seasons.material_key(far) == "views", "with it, what the node draws")
	views.enabled = false
	_check(seasons.material_key(far) == "far" and not views.patches_materials(), "switched off: the crossed cards")
	views.queue_free()
	seasons.free()
	await process_frame
	_check(Shaders.views(8, true, false).fragment.contains("LIGHT_VERTEX") and not Shaders.views(8, false, false).fragment.contains("LIGHT"), "unlit materials have no light")
	_check(WildfireShaders.looks("views", true).fragment.contains("views_at") and not WildfireShaders.looks("views", true).fragment.contains("fire_leaf"),
			"a wildfire burns the tree's leaves, not the card's")
	_check(not Shaders.views(8, true, true).fragment.contains("DEPTH ="), "no exact depth in tiles that are only seen from afar")


func _give_views(m: Material, colour: Texture2D, normal: Texture2D) -> void:
	m.set_meta(&"tree_views", Vector4(CENTRE.x, CENTRE.y, CENTRE.z, RADIUS))
	m.set_meta(&"tree_views_grid", GRID)
	m.set_meta(&"tree_views_colour", colour)
	m.set_meta(&"tree_views_normal", normal)


# --- Pictures -------------------------------------------------------------------------------

## The layout of the pictures, as in scripts/tree_views.py of the Blender generator.
func _axes(i: int, j: int) -> Basis:
	var a := Vector2(i, j) / (GRID - 1.0) * 2.0 - Vector2.ONE
	var x := (a.x + a.y) * 0.5
	var z := (a.x - a.y) * 0.5
	return _axes_to(Vector3(x, maxf(1.0 - absf(x) - absf(z), 0.0), z).normalized())


func _axes_to(d: Vector3) -> Basis:
	var right := Vector3(d.z, 0, -d.x).normalized() if d.y < 0.999 else Vector3.RIGHT
	return Basis(right, d.cross(right), d)


func _pictures() -> Array:
	var side := GRID * PIXELS
	var colour := Image.create(side, side, false, Image.FORMAT_RGBA8)
	var normal := Image.create(side, side, false, Image.FORMAT_RGBA8)
	normal.fill(Color(0.5, 1.0, 0.5, 0.5))
	for j in GRID:
		for i in GRID:
			var axes := _axes(i, j)
			for entry: Array in BALLS:
				var p: Vector3 = entry[0] * axes # in the axes of the picture
				var middle := Vector2(p.x, -p.y) / RADIUS
				for v in PIXELS:
					for u in PIXELS:
						var k := (Vector2(u, v) + Vector2(0.5, 0.5)) / PIXELS * 2.0 - Vector2.ONE
						var off := (k - middle) * RADIUS
						if off.length() >= BALL:
							continue
						var up := sqrt(BALL * BALL - off.length_squared())
						var at := Vector2i(i * PIXELS + u, j * PIXELS + v)
						var high := (p.z + up) / RADIUS * 0.5 + 0.5
						if colour.get_pixelv(at).a > 0.5 and normal.get_pixelv(at).a > high:
							continue
						var n := axes * (Vector3(off.x, -off.y, up) / BALL) * 0.5 + Vector3.ONE * 0.5
						colour.set_pixelv(at, entry[1])
						normal.set_pixelv(at, Color(n.x, n.y, n.z, high))
	return [ImageTexture.create_from_image(colour), ImageTexture.create_from_image(normal)]


func _card() -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(-5, 0, 0), Vector3(5, 0, 0), Vector3(5, 10, 0), Vector3(-5, 10, 0)])
	arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP])
	arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])
	arrays[Mesh.ARRAY_TEX_UV2] = PackedVector2Array([Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)])
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 2, 1, 0, 3, 2])
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _test_pictures() -> void:
	var scene := Node3D.new()
	root.add_child(scene)
	var world := WorldEnvironment.new()
	world.environment = Environment.new()
	world.environment.background_mode = Environment.BG_COLOR
	world.environment.background_color = Color.BLACK
	world.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	world.environment.ambient_light_color = Color.WHITE
	world.environment.ambient_light_energy = 0.5
	scene.add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-10, 90, 0) # low, from +X
	scene.add_child(sun)
	var camera := Camera3D.new()
	camera.fov = 30.0
	scene.add_child(camera)
	var tiles := Node3D.new()
	scene.add_child(tiles)
	var mesh := _card()
	var material := StandardMaterial3D.new()
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	material.set_meta(&"plant_name", "foliage_far_holm_test")
	var pictures := _pictures()
	_give_views(material, pictures[0], pictures[1])
	mesh.surface_set_material(0, material)
	var tree := MeshInstance3D.new()
	tree.mesh = mesh
	tree.custom_aabb = AABB(Vector3(-6, -1, -6), Vector3(12, 12, 12))
	tree.transform = Transform3D(Basis(Vector3.UP, 0.7).scaled_local(Vector3(1.1, 0.9, 1.1)), Vector3(4, 1, -3)) # (turned and stretched)
	tiles.add_child(tree)
	var views := TreeViews.new()
	views.tileset = tiles
	scene.add_child(views)
	var middle := tree.transform * CENTRE
	for i in 8:
		await process_frame
	var far_off := 0.0
	for way: Vector3 in [Vector3(1, 0.1, 0.2), Vector3(-0.4, 0.3, 1), Vector3(0.5, 1, 0.6), Vector3(0.7, 0.5, -0.6), Vector3(0.1, 2.5, 0.3)]:
		camera.position = middle + way.normalized() * 30.0
		camera.look_at(middle)
		for i in 3:
			await process_frame
		var picture := root.get_texture().get_image()
		for entry: Array in BALLS:
			var at: Vector3 = tree.transform * (CENTRE + entry[0])
			if _hidden(at, camera.position, tree.transform, entry[0]):
				continue
			var found := _middle_of(picture, entry[1])
			far_off = maxf(far_off, found.distance_to(camera.unproject_position(at) * picture.get_width() / root.get_visible_rect().size.x) / picture.get_height() * 16.0)
	_check(far_off < 0.45, "each ball is where it stands, from every side (%.2f m off at most)" % far_off)
	# the red ball from the side: brighter towards the sun (+X is on the left from behind)
	camera.position = middle + Vector3(0, 0, 30)
	camera.look_at(middle)
	for i in 3:
		await process_frame
	var lit := root.get_texture().get_image()
	var spot := camera.unproject_position(tree.transform * (CENTRE + BALLS[1][0])) * lit.get_width() / root.get_visible_rect().size.x
	var step := 0.8 / 16.0 * lit.get_height()
	var sunny := lit.get_pixelv(Vector2i(spot + Vector2(step, 0))).g
	var shady := lit.get_pixelv(Vector2i(spot - Vector2(step, 0))).g
	_check(sunny > shady * 1.15, "the side to the sun is brighter (%.2f, %.2f)" % [sunny, shady])
	# a wall through the middle of the tree hides what is behind it and nothing else
	var wall := MeshInstance3D.new()
	wall.mesh = QuadMesh.new()
	wall.mesh.size = Vector2(40, 40)
	wall.position = middle
	scene.add_child(wall)
	var axis: Vector3 = (tree.transform.basis * Vector3(0, 0, 1)).normalized() # the blue ball is in front, seen from there
	wall.rotation.y = atan2(axis.x, axis.z)
	camera.position = middle + axis * 30.0
	camera.look_at(middle)
	for i in 3:
		await process_frame
	_check(_middle_of(root.get_texture().get_image(), Color(0, 0, 1)).is_finite(), "what stands before a wall is seen")
	camera.position = middle + Vector3(-axis.x, 0, -axis.z) * 30.0
	camera.look_at(middle)
	wall.rotation.y += PI
	for i in 3:
		await process_frame
	_check(not _middle_of(root.get_texture().get_image(), Color(0, 0, 1)).is_finite(), "what stands behind it is not")
	scene.queue_free()
	await process_frame


func _hidden(at: Vector3, eye: Vector3, place: Transform3D, own: Vector3) -> bool:
	for entry: Array in BALLS:
		if entry[0] != own:
			var other: Vector3 = place * (CENTRE + entry[0])
			if Geometry3D.get_closest_point_to_segment(other, eye, at).distance_to(other) < BALL * 2.4:
				return true
	return false


## The middle of what has this colour (pixels), infinite when there is nothing.
func _middle_of(picture: Image, colour: Color) -> Vector2:
	var sum := Vector2.ZERO
	var count := 0
	for y in range(0, picture.get_height(), 2):
		for x in range(0, picture.get_width(), 2):
			var c := picture.get_pixel(x, y)
			var own := c.r * colour.r + c.g * colour.g + c.b * colour.b
			if own > 0.15 and own > 1.8 * (c.r + c.g + c.b - own):
				sum += Vector2(x, y)
				count += 1
	return sum / count if count > 3 else Vector2.INF


func _check(ok: bool, what: String) -> void:
	print("[views] %s: %s" % ["ok" if ok else "FAILED", what])
	if not ok:
		_failures.append(what)
