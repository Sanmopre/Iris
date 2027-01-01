extends SceneTree
## Headless test of the names of a tileset: PlaceDirectory on a directory written here, iris.PlaceNames over Sen with this script as
## the host, and which names PlaceLabels writes:
##   godot --headless --path project -s res://tests/test_place_names.gd

const TIMEOUT := 20.0
const FOLDER := "user://test_place_names"
const LAT := 40.4150 # in the cell -371, 4041
const LON := -3.7055
const M := 1.0 / 111320.0

var _failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  ", "ok  " if ok else "FAIL", " ", what)
	if not ok:
		_failures += 1


func until(condition: Callable) -> bool:
	var start := Time.get_ticks_msec()
	while not condition.call():
		if Time.get_ticks_msec() - start > TIMEOUT * 1000.0:
			return false
		await process_frame
	return true


## A point so many metres east and north of the middle of the test: [longitude, latitude].
func at(east: float, north: float) -> Array:
	return [LON + east * M / cos(deg_to_rad(LAT)), LAT + north * M]


func box(west: float, south: float, east: float, north: float) -> Array:
	return [[[at(west, south), at(east, south), at(east, north), at(west, north), at(west, south)]]]


func write(file: String, data: Variant) -> void:
	var f := FileAccess.open(FOLDER.path_join(file), FileAccess.WRITE)
	f.store_string(JSON.stringify(data, "", false, true))


func run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(FOLDER + "/names"))
	write("tileset.json", {"asset": {"version": "1.1"}, "geometricError": 0, "root": {"boundingVolume": {"region": [-0.0648, 0.7053, -0.0646, 0.7054, 600, 700]}, "geometricError": 0, "refine": "ADD"}})
	write("names/index.json", {"format": "place-names", "version": 1, "cell": 0.01, "cells": [[-371, 4041]], "attribution": ["The register"],
		"areas": [{"kind": "town", "name": "Madrid", "rings": box(-9000, -9000, 9000, 9000)}, {"kind": "region", "name": "Comunidad de Madrid", "rings": box(-20000, -20000, 20000, 20000)},
			{"kind": "district", "name": "Centro", "rings": box(-2000, -2000, 2000, 2000)}, {"kind": "neighbourhood", "name": "Palacio", "rings": box(-900, -900, 0, 900)}]})
	write("names/-371_4041.json", {"streets": [{"name": "Calle de Toledo", "lines": [[at(0, -300), at(0, 300)]]}, {"name": "Calle Ñ", "lines": [[at(-200, 200), at(200, 200)]]}],
		"addresses": [at(12, 0) + [0, "82", "28005"], at(12, 40) + [0, "84", "28005"], at(30, 190) + [1, "3", "28012"]],
		"places": [{"name": "Plaza Mayor", "kind": "square", "at": at(-100, 0), "area_m2": 10000, "rings": box(-150, -50, -50, 50)},
			{"name": "Casa de la Panadería", "kind": "building", "at": at(-100, 40), "area_m2": 400, "rings": box(-110, 30, -90, 50)}]})

	print("== the directory")
	var d := PlaceDirectory.new()
	check(d.read_index({"format": "place-names", "version": 2}) != "", "a newer version is refused")
	check(d.read_index(JSON.parse_string(FileAccess.get_file_as_string(FOLDER + "/names/index.json"))) == "", "the index is read")
	var cell := d.cell_of(LAT, LON)
	check(cell == Vector2i(-371, 4041) and d.wants(cell) and PlaceDirectory.file_of(cell) == "-371_4041.json", "its cell is known and not read yet")
	d.read_cell(cell, JSON.parse_string(FileAccess.get_file_as_string(FOLDER + "/names/-371_4041.json")))
	var ask := func(east: float, north: float) -> Dictionary:
		var p := at(east, north)
		return d.at(p[1], p[0])
	var p: Dictionary = ask.call(14, 5)
	check(p.street == "Calle de Toledo" and p.house_number == "82" and p.postcode == "28005" and absf(p.street_distance - 14.0) < 0.2, "a house: street, number, postcode, distance (%s)" % [p])
	check(p.town == "Madrid" and p.district == "Centro" and p.neighbourhood == "" and p.region == "Comunidad de Madrid", "  its town, district and region")
	check(PlaceDirectory.describe(p) == "Calle de Toledo 82, 28005 Madrid (Centro)", "  in one line: %s" % PlaceDirectory.describe(p))
	p = ask.call(-2, 198)
	check(p.street == "Calle de Toledo" or p.street == "Calle Ñ", "a corner has one of its streets")
	p = ask.call(33, 178)
	check(p.street == "Calle Ñ" and p.house_number == "3" and p.postcode == "28012", "the nearest door says which street a house is in")
	p = ask.call(-100, 40)
	check(p.place == "Casa de la Panadería" and p.place_kind == "building" and p.neighbourhood == "Palacio", "the smallest place that covers the point")
	check(PlaceDirectory.describe(ask.call(-100, 0)).begins_with("Plaza Mayor, ") or ask.call(-100, 0).place == "Plaza Mayor", "a square")
	p = ask.call(-4000, 0)
	check(p.street == "" and p.district == "" and p.town == "Madrid", "outside the cells only the town is known")
	var anchors := d.anchors_of(cell)
	check(anchors.filter(func(a): return a.text == "Calle de Toledo").size() == 2 and anchors.filter(func(a): return a.kind == "square").size() == 1, "names to write: a long street twice, a square once")

	print("== in Iris")
	root.get_node("IrisConfig").tileset_url = ProjectSettings.globalize_path(FOLDER + "/tileset.json")
	var main: Node = load("res://main.tscn").instantiate()
	main.get_node("DebugPanel").start_visible = false
	root.add_child(main)
	var node: IrisPlaceNames = main.get_node("PlaceNames")
	var sen := root.get_node("Sen") as SenClient
	var sub := sen.open("SELECT iris.PlaceNames FROM %s" % main.get_node("IrisSenControl").publish_bus)
	check(await until(func(): return sub.find_by_name("places") != null), "places is on the publish bus")
	if _failures > 0:
		return _finish()
	var names := SenPlaces.PlaceNames.new(sub.find_by_name("places"))
	check(await until(func(): return names.available and names.attribution == "The register"), "it has names, and says whose")
	var position := SenCommon.GeodeticPosition.new()
	position.lat = at(14, 5)[1]
	position.lon = at(14, 5)[0]
	var call: SenCall = names.getPlaceAt(position)
	await call.completed
	var got: Variant = call.result if call.ok else null
	check(got is SenPlaces.PlaceInfo and got.description == "Calle de Toledo 82, 28005 Madrid (Centro)" and got.houseNumber == "82" and got.placeKind == null,
			"getPlaceAt answers the host (%s)" % [got.to_dict() if got is SenStruct else call.error])
	position.lat = at(-100, 40)[1]
	position.lon = at(-100, 40)[0]
	call = names.getPlaceAt(position)
	await call.completed
	check(call.ok and call.result.place == "Casa de la Panadería" and call.result.placeKind == SenPlaces.PlaceKind.building, "  with the building that stands there")
	check(not node.show_labels and node._labels.is_empty(), "no names are written over the picture")
	names.showLabels = true
	check(await until(func(): return node.show_labels), "the host switches them on")
	check(await until(func(): return not node._labels.is_empty()), "  and the view has them")
	node.show_labels = false
	check(await until(func(): return not names.showLabels) and node._labels.is_empty(), "switched off in Iris, the host sees it")
	_finish()


func _finish() -> void:
	print("== done, failures: ", _failures)
	quit(_failures)
