extends SceneTree
## Test of ChimneySmoke, headless: the mouths of chimneys in a surface, which chimneys of homes smoke, how a plume rises, and the
## nodes that follow the tiles.
##   godot --headless --path project --script res://tests/test_chimney_smoke.gd

var _failures: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var two := _disc(Vector3(0, 30, 0), 1.5) + _disc(Vector3(10, 20, 0), 0.5)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array(two)
	var found := ChimneySmoke.mouths(arrays, 0.0)
	_check(found.size() == 2, "two discs are two mouths (%d)" % found.size())
	if found.size() == 2:
		_check(found[0].at.distance_to(Vector3(0, 30, 0)) < 0.2 and absf(found[0].radius - 1.5) < 0.1 and absf(found[1].radius - 0.5) < 0.1, "as wide as the discs")
	_check(ChimneySmoke.mouths(arrays, 0.8).all(func(m): return is_equal_approx(m.radius, 0.8)), "or as the material says")
	var uvs := PackedVector2Array()
	for i in two.size():
		uvs.append(Vector2(28.0, 105.0))
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	found = ChimneySmoke.mouths(arrays, 0.0)
	_check(found[0].radius == 28.0 and found[0].above == 105.0, "or as its vertices say: a cooling tower steams from its mouth")

	var smoke := ChimneySmoke.new()
	_check(smoke.share_of_homes(25.0) == 0.0 and smoke.share_of_homes(0.0) > smoke.share_of_homes(10.0), "homes are heated when it is cold")
	_check(ChimneySmoke.rise(2.0, 10.0, 0.5, 2.0) > ChimneySmoke.rise(2.0, 10.0, 0.5, 12.0), "wind keeps a plume low")
	_check(ChimneySmoke.rise(30.0, 4.0, 0.05, 5.0) > ChimneySmoke.rise(1.0, 4.0, 0.05, 5.0), "a wide one rises higher")

	# A tile with a chimney that comes and goes
	var scene := Node3D.new()
	root.add_child(scene)
	var camera := Camera3D.new()
	scene.add_child(camera)
	var tiles := Node3D.new()
	scene.add_child(tiles)
	var air := Atmosphere.new() # (it is not in the scene)
	air.wind_speed = 5.0
	smoke.atmosphere = air
	smoke.tileset = tiles
	scene.add_child(smoke)
	var node := MeshInstance3D.new()
	var mesh := ArrayMesh.new()
	arrays[Mesh.ARRAY_TEX_UV] = null
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var material := StandardMaterial3D.new()
	material.set_meta(&"motion", "smoke")
	mesh.surface_set_material(0, material)
	node.mesh = mesh
	tiles.add_child(node)
	await _frames(25)
	_check(_plumes(smoke) == 2, "each mouth has its plume (%d)" % _plumes(smoke))
	node.hide()
	await _frames(2)
	_check(_plumes(smoke) == 0, "a hidden tile has none")
	node.show()
	smoke.enabled = false
	await _frames(25)
	_check(_plumes(smoke) == 0, "switched off: none")
	smoke.enabled = true
	await _frames(25)
	_check(_plumes(smoke) == 2, "and on again")
	tiles.remove_child(node)
	await _frames(2)
	_check(_plumes(smoke) == 0, "a tile that left has none")
	node.free()
	await _frames(25)
	scene.queue_free()
	air.free()
	await process_frame
	print("[smoke] %s" % ("PASS" if _failures.is_empty() else "FAIL: " + ", ".join(_failures)))
	quit(0 if _failures.is_empty() else 1)


func _plumes(smoke: ChimneySmoke) -> int:
	return smoke.get_children().filter(func(n: Node) -> bool: return n is MeshInstance3D and n.visible).size()


func _frames(count: int) -> void:
	for i in count:
		await process_frame


## A disc of eight corners as triangles.
func _disc(middle: Vector3, radius: float) -> Array:
	var out := []
	for i in 8:
		out.append_array([middle, middle + Vector3(cos(i * TAU / 8), 0, sin(i * TAU / 8)) * radius,
				middle + Vector3(cos((i + 1) * TAU / 8), 0, sin((i + 1) * TAU / 8)) * radius])
	return out


func _check(ok: bool, what: String) -> void:
	print("[smoke] %s: %s" % ["ok" if ok else "FAILED", what])
	if not ok:
		_failures.append(what)
