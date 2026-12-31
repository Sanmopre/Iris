extends SceneTree
## Test of Seasons: the calendar, which plants follow it, and the monthly pictures beside a tileset.
##
## Usage (exit code 0 = pass, 1 = fail):
##   godot --headless --path project --script res://tests/test_seasons.gd

const Kind := preload("res://addons/cesium_godot/atmosphere/surface_shader.gd").Kind

var _failures: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_calendar()
	_test_names()
	_test_fields()
	print("[seasons] %s" % ("PASS" if _failures.is_empty() else "FAIL: " + ", ".join(_failures)))
	quit(0 if _failures.is_empty() else 1)


func _test_calendar() -> void:
	var april := Seasons.calendar(110, 40.4)
	var august := Seasons.calendar(225, 40.4)
	var january := Seasons.calendar(15, 40.4)
	_check(april.grass_green > 0.9 and august.grass_green < 0.1, "meadows are green in April and straw in August")
	_check(january.leaves < 0.05 and august.leaves == 1.0, "trees are bare in January")
	_check(april.fresh > 0.9 and august.fresh == 0.0, "fresh leaves in spring")
	_check(Seasons.calendar(225, 43.5).grass_green > 0.8, "the north is green in August")
	_check(absf(Seasons.calendar(110 + 182.6, -40.4).grass_green - april.grass_green) < 0.05, "the south has it half a year later")
	var last := Seasons.calendar(1, 50.0)
	var worst := 0.0
	for day in range(2, 368):
		var next := Seasons.calendar(day, 50.0)
		for key in next:
			worst = maxf(worst, absf(next[key] - last[key]))
		last = next
	_check(worst < 0.05, "no jump from one day to the next (%.3f), nor at new year" % worst)


func _test_names() -> void:
	for plant in ["foliage_oak", "foliage_birch_inner", "foliage_far_deciduous", "crop_leaf_vine", "crop_far_fruit"]:
		_check(not Seasons.deciduous(plant).is_empty(), plant + " loses its leaves")
	for plant in ["foliage_holm", "foliage_pine", "foliage_far", "crop_leaf_olive", "holm_oak", "crop_far"]:
		_check(Seasons.deciduous(plant).is_empty(), plant + " stays green")
	var seasons := Seasons.new()
	for entry in [["foliage_oak", "tree"], ["bark_oak", ""], ["foliage_far_deciduous", "far"], ["crop_field_wheat", "field"], ["crop_soil", ""], ["", ""]]:
		var m := StandardMaterial3D.new()
		m.set_meta(&"plant_name", entry[0])
		_check(seasons.material_key(m) == entry[1], "%s is '%s'" % entry)
	seasons.free()


func _test_fields() -> void:
	var folder := ProjectSettings.globalize_path("user://seasons_test/seasons")
	DirAccess.make_dir_recursive_absolute(folder)
	var names := []
	for month in 12:
		names.append("%02d.png" % (month + 1))
		var image := Image.create(4, 4, false, Image.FORMAT_L8)
		image.fill(Color.WHITE * (month / 11.0))
		image.save_png(folder.path_join(names[-1]))
	var said := {"version": 1, "months": names, "middle": [-3.88, 40.73], "size_m": [40, 40]}
	FileAccess.open(folder.path_join("seasons.json"), FileAccess.WRITE).store_string(JSON.stringify(said))
	Seasons.register_globals()
	var seasons := Seasons.new()
	var tileset := _Tileset.new()
	tileset.url = folder.get_base_dir().path_join("tileset.json")
	seasons.tileset = tileset
	seasons._look_for_fields()
	_check(seasons._fields != null and seasons._fields.get_layers() == 12, "twelve pictures are read")
	tileset.url = "https://example.com/tileset.json"
	seasons._look_for_fields()
	_check(seasons._fields == null, "a tileset over the web goes by the calendar")
	var axes := Seasons._axes(40.73, -3.88)
	_check(axes.is_conformal() and is_equal_approx(axes.determinant(), 1.0), "east, up and south stand square")
	seasons.free()
	tileset.free()


class _Tileset extends Node3D:
	var url := ""


func _check(ok: bool, what: String) -> void:
	print("  %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_failures.append(what)
