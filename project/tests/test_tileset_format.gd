extends SceneTree
## Checks of what Iris reads from a tileset beyond 3D Tiles (IrisTilesetFormat, SurfaceMaterials.load_tileset).
##   godot --headless --path project -s res://tests/test_tileset_format.gd
## With IRIS_SURFACE_CONTRACT=<spain_tileset_generator>/contract/surface_materials.json it also checks that Iris has a code for
## every material the generator can write (the build fetches that file from the generator's main version).

var failures := 0


func check(ok: bool, what: String) -> void:
	print("  %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func write(path: String, doc: Variant) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(doc))
	f.close()


func _initialize() -> void:
	print("== tileset format")
	var folder := OS.get_cache_dir().path_join("iris_test_tileset_format")
	DirAccess.make_dir_recursive_absolute(folder)
	for f in ["tileset.json", "materials.json", "landcover_classes.json"]:
		DirAccess.remove_absolute(folder.path_join(f))
	var url := folder.path_join("tileset.json")

	# 1. A tileset from before the number: no warning, built-in classes
	write(url, {"asset": {"version": "1.1", "generator": "tiler 0.1.0"}, "root": {}})
	var said := IrisTilesetFormat.look_at(url)
	check(said.format == 0 and said.warnings.is_empty(), "a tileset without a number is taken as it is")
	check(SurfaceMaterials.classes == SurfaceMaterials.CLASSES, "  with the built-in land-cover classes")

	# 2. The format of today
	write(url, {"asset": {"version": "1.1", "generator": "spain_tileset_generator tiler 0.2.0",
			"extras": {"digital_twin": {"format": IrisTilesetFormat.KNOWN}}}, "root": {}})
	said = IrisTilesetFormat.look_at(url)
	check(said.format == IrisTilesetFormat.KNOWN and said.warnings.is_empty(), "format %d is known: no warning" % IrisTilesetFormat.KNOWN)
	check(str(said.generator).contains("0.2.0"), "  the tiler's version is read (%s)" % said.generator)

	# 3. A newer tileset: shown, with a warning
	write(url, {"asset": {"version": "1.1", "generator": "tiler 9", "extras": {"digital_twin": {"format": IrisTilesetFormat.KNOWN + 1}}}})
	said = IrisTilesetFormat.look_at(url)
	check(said.warnings.size() == 1 and said.warnings[0].contains("format %d" % (IrisTilesetFormat.KNOWN + 1)),
			"a newer format gives a warning (%s)" % (said.warnings[0] if said.warnings.size() else ""))
	check(IrisTilesetFormat.look_at("file://" + url).format == IrisTilesetFormat.KNOWN + 1, "  also when given as file://")
	check(IrisTilesetFormat.look_at("https://example.org/tileset.json").warnings.is_empty(), "a web address is not read for it")

	# 4. The tileset's own classes and materials
	write(url, {"asset": {"version": "1.1", "extras": {"digital_twin": {"format": 1}}}})
	write(folder.path_join("landcover_classes.json"), {"classes": [{"id": 0, "material": "terrain"}, {"id": 1, "material": "sand"},
			{"id": 12, "material": "asphalt"}, {"id": 13, "material": "moon_dust"}]})
	write(folder.path_join("materials.json"), {"materials": {"asphalt": {}, "flame": {}, "generic": {}, "plasma": {}}})
	said = IrisTilesetFormat.look_at(url)
	check(SurfaceMaterials.classes.get(1) == "sand" and SurfaceMaterials.classes.get(12) == "asphalt",
			"the classes of the tileset replace the built-in ones (1: %s, 12: %s)" % [SurfaceMaterials.classes.get(1), SurfaceMaterials.classes.get(12)])
	check(not SurfaceMaterials.classes.has(0), "  class 0 stays 'nothing known'")
	var unknown: PackedStringArray = said.materials
	check(unknown.size() == 2 and "moon_dust" in unknown and "plasma" in unknown, "materials without a code are named (%s)" % ", ".join(unknown))
	check(said.warnings.size() == 1, "  with one warning")
	check(SurfaceMaterials.CODES.has("flame") and SurfaceMaterials.code_of("generic") == null, "flame has a code, generic is 'not named'")
	for f in ["materials.json", "landcover_classes.json"]:
		DirAccess.remove_absolute(folder.path_join(f))
	IrisTilesetFormat.look_at(url)
	check(SurfaceMaterials.classes == SurfaceMaterials.CLASSES, "a tileset without the files gives the built-in classes back")

	# 5. Every material the generator can write
	var contract := OS.get_environment("IRIS_SURFACE_CONTRACT").replace("\\", "/")
	if contract.is_empty() or not FileAccess.file_exists(contract):
		print("  (IRIS_SURFACE_CONTRACT not given or not there: the generator's list is not compared)")
	else:
		var doc: Variant = JSON.parse_string(FileAccess.get_file_as_string(contract))
		check(doc is Dictionary and doc.get("materials") is Array and doc.materials.size() > 20, "the generator's list is read (%s)" % contract)
		if doc is Dictionary:
			var missing := SurfaceMaterials.missing_in(doc)
			check(missing.is_empty(), "Iris has a code for each of its %d materials%s" % [doc.get("materials", []).size(),
					"" if missing.is_empty() else ": missing " + ", ".join(missing)])
			var known := SurfaceMaterials.CLASSES.values()
			var same := true
			for cls in doc.get("landcover", {}):
				same = same and (str(doc.landcover[cls]) == "terrain" or str(doc.landcover[cls]) in known)
			check(same and SurfaceMaterials.CLASSES.size() == doc.get("landcover", {}).size() - 1,
					"the built-in land-cover classes cover the generator's %d" % doc.get("landcover", {}).size())
	print("PASS" if failures == 0 else "FAILED: %d" % failures)
	quit(1 if failures else 0)
