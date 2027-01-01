extends SceneTree
## Test of the calm water behind moles (ShoreField): a mole 600 m long in the open sea, as a tile names it (`solid_outline`), waves from
## the west. A software renderer is enough:
##   godot --path project -s res://tests/test_sea_lee.gd
## Without a graphics driver it does nothing.

const HERE := [36.55, -4.5]

class Column extends RefCounted:
	var rows: Array
	func get_value() -> Array:
		return rows


class Tile extends Node:
	var outline := ""
	func get_table_count() -> int:
		return 1
	func get_structural_metadata() -> Dictionary:
		var column := Column.new()
		column.rows = [outline]
		return {"solid_outline": column}


var _failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  ", "ok  " if ok else "FAIL", " ", what)
	if not ok:
		_failures += 1


func run() -> void:
	if RenderingServer.get_rendering_device() == null:
		print("test_sea_lee: no graphics driver, nothing tested")
		quit()
		return
	var georeference := CesiumGeoreference.new()
	root.add_child(georeference)
	var origin := CesiumGeoreference.lla_to_ecef(HERE[0], HERE[1], 0.0)
	georeference.set_ecef_x(origin[0])
	georeference.set_ecef_y(origin[1])
	georeference.set_ecef_z(origin[2])
	await process_frame
	var frame := ShoreField._enu_at(origin)
	var basis: Basis = georeference.get_tx_ecef_to_engine().basis
	# a square of sea, 8 km wide; its tiles end 700 m west of here, and the sea goes on
	var sea := MeshInstance3D.new()
	var corners := PackedVector3Array()
	for c: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		corners.append(basis * (frame[0] * maxf(c.x * 4000.0, -700.0) + frame[1] * c.y * 4000.0))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = corners
	sea.mesh = ArrayMesh.new()
	(sea.mesh as ArrayMesh).add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	root.add_child(sea)
	var field := ShoreField.new()
	field.georeference = georeference
	field.material = ShaderMaterial.new()
	field.size = 1024
	field.extent = 4096.0
	field.sea_tiles = [sea]
	field.wind_from = 270.0
	field.swell_from = 90.0
	root.add_child(field)
	await _until_built(field)
	var east := func(e: float, n: float) -> PackedFloat64Array:
		var d := frame[0] * e + frame[1] * n
		return PackedFloat64Array([origin[0] + d.x, origin[1] + d.y, origin[2] + d.z])
	check(field.lee_at_ecef(east.call(150.0, 0.0)) > 0.95, "open sea: all the waves (%.2f)" % field.lee_at_ecef(east.call(150.0, 0.0)))
	var tile := Tile.new()
	for north: float in [0.0, -1500.0]: # two of them: the loader joins the texts of a tile's features
		var words := PackedStringArray()
		for c: Vector2 in [Vector2(-10, -300), Vector2(10, -300), Vector2(10, 300), Vector2(-10, 300)]:
			var lla: PackedFloat64Array = GeoViewCamera.ecef_to_lla.callv(Array(east.call(c.x, c.y + north)))
			words.append("%.7f %.7f" % [lla[1], lla[0]])
		tile.outline += " ".join(words) + ";"
	field._on_tile_shown(tile)
	await _until_built(field)
	print("== a mole, waves from the west")
	var behind: float = field.lee_at_ecef(east.call(100.0, 0.0))
	var before: float = field.lee_at_ecef(east.call(-100.0, 0.0))
	var beside: float = field.lee_at_ecef(east.call(100.0, 900.0))
	check(field.lee_at_ecef(east.call(100.0, -1500.0)) < 0.3, "and behind the second one")
	var far: float = field.lee_at_ecef(east.call(1700.0, 0.0))
	check(behind < 0.3, "behind it the sea is calm (%.2f)" % behind)
	check(before > 0.9 and beside > 0.8, "before and beside it the waves are as they were (%.2f, %.2f)" % [before, beside])
	check(far > behind + 0.25, "far behind it they come back (%.2f)" % far)
	check(field.distance_at_ecef(east.call(0.0, 0.0)) < 0.0 and absf(field.distance_at_ecef(east.call(60.0, 0.0)) - 50.0) < 6.0, "it is land in the field of the coast")
	check(field.swell_at_ecef(east.call(100.0, 0.0)) > 0.9 and field.swell_at_ecef(east.call(-100.0, 0.0)) < 0.3, "the swell from the east is stopped on the other side")
	field.wind_from = 90.0
	for i in 4:
		await process_frame
	field._read_back.clear()
	check(field.lee_at_ecef(east.call(100.0, 0.0)) > 0.9 and field.lee_at_ecef(east.call(-100.0, 0.0)) < 0.3, "when the wind turns, so does the lee")
	field._on_tile_hidden(tile)
	await _until_built(field)
	check(field.lee_at_ecef(east.call(-100.0, 0.0)) > 0.95, "without the mole the waves are back")
	tile.free()
	print("test_sea_lee: ", "all passed" if _failures == 0 else "%d failed" % _failures)
	quit(1 if _failures else 0)


func _until_built(field: ShoreField) -> void:
	for i in 60:
		await process_frame
		OS.delay_msec(15)
	field._read_back.clear()
