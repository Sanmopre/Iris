extends SceneTree
## Test of the flares of refineries (GasFlares) and of burning gas in the infrared model:
##   godot --headless --path project -s res://tests/test_gas_flares.gd
## A tile with two flares and other steel, as the tile loader makes it: the flames get the moving material and a light each, the
## host's light groups switch them, the infrared model keeps them at the temperature of a flame.

var _failures := 0


class Tiles extends Node3D:
	var level := 1.0

	func get_light_group_level(_group: String) -> float:
		return level


class Air extends Node:
	var exposure := 1.0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  ", "ok  " if ok else "FAIL", " ", what)
	if not ok:
		_failures += 1


func run() -> void:
	var tiles := Tiles.new()
	var air := Air.new()
	root.add_child(tiles)
	root.add_child(air)
	var flares := GasFlares.new()
	flares.tileset = tiles
	flares.atmosphere = air
	root.add_child(flares)
	var node := MeshInstance3D.new()
	var mesh := ArrayMesh.new()
	_surface(mesh, "steel", [[Vector3(5, 0, 5), 0]])
	_surface(mesh, "flame", [[Vector3(0, 90, 0), 3], [Vector3(32, 85, 0), 17]])
	node.mesh = mesh
	tiles.add_child(node)
	await process_frame
	await process_frame
	print("== flames")
	var m := mesh.surface_get_material(1)
	check(not mesh.surface_get_material(0) is ShaderMaterial and node.get_surface_override_material(1) == null, "steel stays as it is")
	check(m is ShaderMaterial and str(m.get_meta(&"surface_material", "")) == "flame", "the flame moves, and is still a flame for the infrared camera")
	var lights := node.find_children("*", "OmniLight3D", true, false)
	check(lights.size() == 2, "a light for each flare: %d" % lights.size())
	if lights.size() == 2:
		check(lights[0].position.distance_to(Vector3(0, 95, 0)) < 0.3 and lights[1].position.distance_to(Vector3(32, 90, 0)) < 0.3, "in the flames")
		check(lights[0].get_meta(&"seed") == 3.0 and lights[1].get_meta(&"seed") == 17.0, "each flickers in its own time")
		check(lights[0].visible and lights[0].light_energy <= flares.pool_max_display * 900.0 * 1.3, "lit, never glaring")
		air.exposure = 1.0e-9
		await process_frame
		await process_frame
		check(not lights[0].visible, "by day the light is not worth drawing")
		check(m.get_shader_parameter(&"brightness") == flares.min_display, "the flame itself still shows")
		air.exposure = 1.0
		tiles.level = 0.0
		await process_frame
		await process_frame
		check(not lights[0].visible and m.get_shader_parameter(&"level") == 0.0, "the host switches them off")
	check(GasFlares.flicker(12.5, 3.0) == GasFlares.flicker(12.5, 3.0) and GasFlares.flicker(12.5, 3.0) != GasFlares.flicker(12.5, 4.0), "the same flicker on every computer")
	print("== a tile that comes in softly")
	# The loader draws it with copies of its materials for a moment, then takes them away
	var late := MeshInstance3D.new()
	var its := ArrayMesh.new()
	_surface(its, "flame", [[Vector3(0, 60, 0), 5]])
	late.mesh = its
	late.set_surface_override_material(0, its.surface_get_material(0).duplicate())
	tiles.add_child(late)
	await process_frame
	await process_frame
	late.set_surface_override_material(0, null)
	check(late.get_active_material(0) is ShaderMaterial and late.find_children("*", "OmniLight3D", true, false).size() == 1, "it burns too")
	tiles.remove_child(late)
	await process_frame
	tiles.add_child(late)
	await process_frame
	await process_frame
	check(late.find_children("*", "OmniLight3D", true, false).size() == 1, "one light, also after it was away")
	print("== infrared")
	var model := IRThermalModel.new()
	var env := IREnvironment.new()
	model._run(env, env.utc_unix, true, env.climate_key())
	var row := model.materials.row("flame")
	check(row != model.materials.row("generic"), "burning gas is a material")
	var kelvin := model._temps[model.column(row, 0, 0) * IRThermalModel.LAYERS]
	check(absf(kelvin - IRThermalModel.FLAME_K) < 1.0, "a flame has %.0f K" % kelvin)
	var steel := model._temps[model.column(model.materials.row("steel"), 0, 0) * IRThermalModel.LAYERS]
	check(steel > 230.0 and steel < 360.0, "the steel beside it %.0f K" % steel)
	print("== %s" % ("PASS" if _failures == 0 else "%d FAILURES" % _failures))
	quit(1 if _failures > 0 else 0)


## Cones as the tiler writes flames: UV once round and from foot to tip, the number of the flare in the red.
func _surface(mesh: ArrayMesh, material: String, at: Array) -> void:
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	for f in at:
		for ring in 3:
			for k in 9:
				var a := TAU * k / 8.0
				var i := points.size()
				points.append(f[0] + Vector3(cos(a), ring * 4.0, sin(a)))
				normals.append(Vector3(cos(a), 0, sin(a)))
				colors.append(Color(1.0 - f[1] / 255.0, 0.5, 0.1))
				uvs.append(Vector2(k / 8.0, ring / 2.0))
				if ring < 2 and k < 8:
					indices.append_array([i, i + 1, i + 10, i, i + 10, i + 9])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var m := StandardMaterial3D.new()
	m.set_meta(&"surface_material", material)
	m.set_meta(&"light_group", "industry/flares" if material == "flame" else "")
	mesh.surface_set_material(mesh.get_surface_count() - 1, m)
