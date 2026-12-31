extends SceneTree
## Test of the water of rivers, lakes and dams (InlandWater):
##   godot --headless --path project -s res://tests/test_inland_water.gd
## What tiles say of piers and rocks in the current, the waves for a wind, and the falling water of a spillway.

class Column extends RefCounted:
	var rows: Array
	func get_value() -> Array:
		return rows


class Tile extends Node:
	var rows := []
	func get_table_count() -> int:
		return 1
	func get_structural_metadata() -> Dictionary:
		var column := Column.new()
		column.rows = rows
		return {"in_water": column}


var _failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  ", "ok  " if ok else "FAIL", " ", what)
	if not ok:
		_failures += 1


func run() -> void:
	print("== piers and rocks")
	var found := InlandWater.read("-4.03 39.86 494.8 1.5;-4.031 39.861 494.9 0.6;broken;1 2 3 0")
	check(found.size() == 2, "two things stand in the river, what is broken is left out: %d" % found.size())
	var at := CesiumGeoreference.lla_to_ecef(39.86, -4.03, 494.8)
	var p: PackedFloat64Array = found[0][0]
	check(Vector3(p[0] - at[0], p[1] - at[1], p[2] - at[2]).length() < 0.01 and found[0][1] == 1.5, "the first is where the tile says")
	var water := InlandWater.new()
	var tile := Tile.new()
	tile.rows = ["", null, "-4.03 39.86 494.8 1.5"]
	water._on_tile_shown(tile)
	check(water._tiles.size() == 1, "a tile brings them")
	water._on_tile_hidden(tile)
	check(water._tiles.is_empty(), "and takes them away")
	tile.free()

	print("== wind")
	var east := InlandWater.uniforms(Vector2(5, 0))
	check((east.crest_a as Vector2).is_equal_approx(Vector2(1, 0)) and east.crest_mix == 0.0, "the waves run with a wind to the east")
	var between := InlandWater.uniforms(Vector2.from_angle(TAU / 32.0) * 5.0)
	check(absf(between.crest_mix - 0.5) < 0.01, "between two of the sixteen directions both show")
	var last := InlandWater.uniforms(Vector2.from_angle(-0.0001) * 5.0)
	check((last.crest_b as Vector2).distance_to(Vector2(1, 0)) < 0.001 and last.crest_mix > 0.99, "round the circle nothing jumps")
	var air := Atmosphere.new()
	air.wind_speed = 8.0
	air.wind_direction = 270.0
	water.atmosphere = air
	check(water.wanted_wind().distance_to(Vector2(8, 0)) < 0.001, "a west wind blows to the east")
	air.wind_speed = 0.0
	check(absf(water.wanted_wind().length() - water.breeze) < 0.001, "in a calm a breeze is left")

	print("== a spillway")
	water._falling = ShaderMaterial.new()
	water._falling.shader = InlandWater.FALLING
	var node := MeshInstance3D.new()
	var mesh := ArrayMesh.new()
	for id in ["concrete", "falling_water"]:
		var m := StandardMaterial3D.new()
		m.set_meta(&"surface_material", id)
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, QuadMesh.new().get_mesh_arrays())
		mesh.surface_set_material(mesh.get_surface_count() - 1, m)
	node.mesh = mesh
	water._dress(node)
	check(mesh.surface_get_material(0) is StandardMaterial3D and mesh.surface_get_material(1) == water._falling, "the water runs, the concrete stays")
	water.dam_discharge = 0.8
	water._process(0.1)
	check(water._falling.get_shader_parameter(&"discharge") == 0.8, "as much of it as the setting says")
	check(SurfaceMaterials.CODES.has("falling_water"), "and is water for who asks for the surface")
	node.free()
	water.free()
	air.free()
	print("test_inland_water: ", "all passed" if _failures == 0 else "%d failed" % _failures)
	quit(1 if _failures else 0)
