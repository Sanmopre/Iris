extends SceneTree
## Headless test of the lamps of road tunnels (NightLights.tunnels): panels of the material "tunnel_lamp" in the mesh of a tile get a
## real light each, by day too, the nearest ones first, one for a place, and the group "tunnel/lamps" switches them.
##
## Usage (exit code 0 = pass, 1 = fail):
##   godot --headless --path project --script res://tests/test_tunnel_lights.gd

var _failures: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var scene := Node3D.new()
	root.add_child(scene)
	var tileset := Cesium3DTileset.new()
	scene.add_child(tileset)
	var night := NightLights.new()
	night.tileset = tileset
	scene.add_child(night)
	var camera := Camera3D.new()
	scene.add_child(camera)
	await process_frame
	var tunnels: RefCounted = night.tunnels
	# 60 lamps in a row, 9 m apart, 5 m up; the same lamps again in a finer version of the tile
	var tiles: Array[MeshInstance3D] = []
	for i in 2:
		tiles.append(_tile(scene, 60, "tunnel_lamp"))
		tunnels.add(tiles[i])
	tunnels.add(_tile(scene, 5, "concrete"))
	_check(tunnels.count == 120, "120 panels found (%d)" % tunnels.count)
	_check("tunnel/lamps" in night.light_groups(), "the group is listed")
	tunnels.update(1.0 / 10000.0, camera) # the exposure of a sunny day
	var on := _lit(night)
	_check(on.size() == 15, "the lamps within 130 m are lit, one light for a place (%d)" % on.size())
	_check(on.all(func(l: SpotLight3D) -> bool: return l.position.y < 5.0 and l.position.y > 4.0), "  just under their panels")
	_check(on.all(func(l: SpotLight3D) -> bool: return (-l.global_basis.z).dot(Vector3.DOWN) > 0.99 and l.spot_angle < 90.0), "  they shine down: nothing over the tunnel is lit")
	_check(on.all(func(l: SpotLight3D) -> bool: return (l.get_child(0) as OmniLight3D).light_cull_mask == tunnels.LAYER), "  and the light at the ceiling sees the tunnel only")
	_check(is_equal_approx(_strongest(on) / 25.0, night.tunnel_min_display), "  by day at the least brightness (%.3f)" % (_strongest(on) / 25.0))
	tunnels.update(50.0, camera)
	_check(is_equal_approx(_strongest(_lit(night)) / 25.0, night.tunnel_max_display), "  at night at the most")
	# The loader takes a tile that is out of view out of the tree and keeps it
	for tile in tiles:
		scene.remove_child(tile)
	tunnels._next = 0.0 # the lamps are chosen a few times a second
	tunnels.update(50.0, camera)
	_check(_lit(night).is_empty(), "no light where a tile out of view would be at the origin")
	for tile in tiles:
		scene.add_child(tile)
	tunnels._next = 0.0
	tunnels.update(50.0, camera)
	_check(_lit(night).size() == 15, "  and they are back with the tile")
	night.set_light_group("tunnel/lamps", 0.0)
	tunnels.update(1.0, camera)
	_check(_lit(night).is_empty(), "switched off")
	print("[tunnel lights] %s" % ("PASS" if _failures.is_empty() else "FAIL: " + ", ".join(_failures)))
	quit(0 if _failures.is_empty() else 1)


func _lit(night: NightLights) -> Array:
	return night.get_children().filter(func(n: Node) -> bool: return n is SpotLight3D and n.has_meta(&"share") and n.visible)


func _strongest(lights: Array) -> float:
	return lights.reduce(func(most: float, l: SpotLight3D) -> float: return maxf(most, l.light_energy), 0.0)


func _tile(scene: Node3D, lamps: int, material: String) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in lamps:
		var at := Vector3(i * 9.0, 5.0, 0.0)
		for p: Vector3 in [Vector3(-0.6, 0, -0.15), Vector3(0.6, 0, -0.15), Vector3(0.6, 0, 0.15), Vector3(-0.6, 0, -0.15), Vector3(0.6, 0, 0.15), Vector3(-0.6, 0, 0.15)]:
			st.set_normal(Vector3.DOWN)
			st.add_vertex(at + p)
	st.index()
	var mat := StandardMaterial3D.new()
	mat.resource_name = material
	st.set_material(mat)
	var node := MeshInstance3D.new()
	node.mesh = st.commit()
	scene.add_child(node)
	return node


func _check(ok: bool, what: String) -> void:
	print("[tunnel lights] %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_failures.append(what)
