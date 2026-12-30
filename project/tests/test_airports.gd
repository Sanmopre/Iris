extends SceneTree
## Headless checks of the airports: the database (codes, search, the user's own file) and the AirportManager's answers
## without terrain and on synthetic terrain (a flat field and a sloping one), then as a host over Sen.
##   godot --headless --path project -s res://tests/test_airports.gd

const LAT := 37.252
const LON := -6.934
const BUS := "local.airports_test"
## A made-up airport on the synthetic ground: 09/27, 1500 m, 50 m high; one may land on 09 after 200 m.
const FIELD := """{"source": "test", "airports": [{"code": "XTST", "iata": "XTS", "name": "Test Field", "size": 1, "country": "ES",
	"at": [37.252, -6.934, 48.0], "radio": [["TWR", 118.1]],
	"runways": [["09", "27", 37.252, -6.94245, 47.0, 37.252, -6.92555, 47.0, 45.0, 200.0, 0.0, "ASP", 1, 1],
		["18", "36", 37.256, -6.934, 47.0, 37.252, -6.934, 47.0, 20.0, 0.0, 0.0, "GRS", 0, 0]]}]}"""

var failures := 0


func check(ok: bool, what: String) -> void:
	print("  %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func near(a: Variant, b: float, tolerance: float) -> bool:
	return a != null and absf(float(a) - b) <= tolerance


func answer(call: SenCall) -> Variant:
	await call.completed
	return call.result if call.ok else "failed: " + call.error


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	print("== AirportDatabase")
	var began := Time.get_ticks_msec()
	var data := AirportDatabase.new()
	check(data.load_files() == "", "the database is read")
	print("  read in %d ms" % (Time.get_ticks_msec() - began))
	check(data.airports.size() > 10000 and data.source.contains("OurAirports"), "%d airports from %s" % [data.airports.size(), data.source])
	var seville := data.find("LEZL")
	check(seville >= 0 and data.find("svq") == seville and data.find(" lezl ") == seville, "Seville by ICAO and IATA code")
	check(data.find("NOPE!") == -1 and data.find("") == -1, "unknown codes")
	began = Time.get_ticks_usec()
	var found := data.around(37.4, -5.9, 100000.0)
	print("  100 km searched in %.2f ms" % ((Time.get_ticks_usec() - began) / 1000.0))
	check(found.size() > 3 and found[0][1] == seville and found[0][0] < 3000.0, "Seville is the nearest of %d" % found.size())
	var brute := 0
	for a in data.airports:
		brute += int(AirportDatabase.distance_between(37.4, -5.9, a.at[0], a.at[1]) <= 100000.0)
	check(brute == found.size(), "none within 100 km is missed (%d)" % brute)
	check(data.around(-17.0, 179.9, 400000.0).any(func(f): return data.airports[f[1]].at[1] < 0.0), "across the date line")
	check(data.around(80.0, 15.0, 3000000.0).size() > 100, "near the pole")

	var before := data.airports.size()
	check(data.add_json(FIELD) == "" and data.airports.size() == before + 1 and data.find("XTS") >= 0, "an airport of the user")
	check(data.add_json(FIELD.replace("Test Field", "Other")) == "" and data.airports.size() == before + 1
			and data.airports[data.find("XTST")].name == "Other", "replaced by its code")
	for wrong in ["{", "[]", '{"airports": [{}]}', FIELD.replace("[37.252, -6.934, 48.0]", "[91, 0, 0]"), FIELD.replace('"ASP", 1, 1]', '"ASP"]')]:
		var error := data.add_json(wrong)
		check(not error.is_empty(), "refused: %s" % error)
	check(data.airports.size() == before + 1, "nothing added from wrong files")

	print("== AirportManager")
	var world := Node3D.new()
	root.add_child(world)
	var georef := CesiumGeoreference.new()
	world.add_child(georef)
	georef.set_origin_lla(LAT, LON, 0.0)
	var service := HatHotService.new()
	service.georeference = georef
	world.add_child(service)
	var extra := "user://test_airports.json"
	var file := FileAccess.open(extra, FileAccess.WRITE)
	file.store_string(FIELD)
	file.close()
	var manager := IgAirportManager.new()
	manager.hat_hot_service = service
	manager.bus = BUS
	manager.extra_file = extra
	world.add_child(manager)
	for i in 600:
		if manager.get_object() != null and manager.get_object().is_published():
			break
		await process_frame
	check(manager.get_object() != null and manager.get_object().is_published(), "published")

	# without terrain: the published heights
	var field: Dictionary = manager.get_airport("xtst")
	check(field.runways[0].measured == false and field.runways[0].profile.is_empty(), "no terrain: not measured")
	check(near(field.runways[0].first.start.alt, 47.0, 0.001) and near(field.runways[0].first.heading, 90.0, 0.05)
			and near(field.runways[0].second.heading, 270.0, 0.05), "published height, headings")
	check(near(field.runways[0].length, 1500.0, 3.0), "length %.1f" % field.runways[0].length)
	check(manager.get_airport("NOPE!") == null, "an unknown airport is not set")

	# the ground below it: 50 m; the far end of 18/36 stays without
	_add_ground(world, georef, LAT, LON, 50.0, 2000.0, 300.0)
	await physics_frame
	await physics_frame
	field = manager.get_airport("XTST")
	check(field.runways[0].measured and field.runways[0].profile.size() == 15 and field.runways[0].profile.all(func(h): return near(h, 50.0, 0.2)),
			"measured along the runway: %s" % [field.runways[0].profile])
	check(near(field.runways[0].second.start.alt, 50.0, 0.2), "the start has the measured height")
	check(not field.runways[1].measured, "a runway only half on terrain is not measured")

	var start: Variant = manager.get_take_off_start("XTST", "RW27", 100.0)
	check(start.runway == "27" and near(start.situation.position.lon, -6.92555 - 100.0 / 88760.0, 1e-5) and near(start.situation.position.alt, 50.0, 0.2)
			and near(start.situation.orientation.yaw, -90.0, 0.05) and near(start.runwayLeft, 1400.0, 3.0) and start.measured, "take-off from 27: %s" % [start])
	check(manager.get_take_off_start("XTST", "", 0.0).runway == "09", "no runway named: the longest")
	check(manager.get_take_off_start("XTST", "13", 0.0) == null, "no such runway")
	start = manager.get_approach_start("XTST", "9", 10000.0, 3.0)
	check(near(start.situation.position.alt, 50.0 + 10000.0 * tan(deg_to_rad(3.0)), 0.3) and near(start.situation.orientation.pitch, -3.0, 0.001)
			and near(start.situation.position.lon, -6.94245 - 9800.0 / 88760.0, 1e-4) and near(start.situation.position.lat, LAT, 1e-4)
			and near(start.runwayLeft, 1300.0, 3.0), "approach to 09, displaced: %s" % [start])

	var list := manager.find_airports({"center": {"lat": LAT, "lon": LON, "alt": 0.0}, "range": 150000.0, "minimumRunway": 0.0, "pavedOnly": false, "maximum": 3})
	check(list.size() == 3 and list[0].code == "XTST" and list[0].distance < 1.0 and list[1].distance <= list[2].distance, "nearest first, at most 3")
	list = manager.find_airports({"center": {"lat": LAT, "lon": LON, "alt": 0.0}, "range": 90000.0, "minimumRunway": 3000.0, "pavedOnly": true, "maximum": 64})
	check(not list.is_empty() and list.all(func(a): return a.longestRunway >= 3000.0), "with a long paved runway: %s" % [list.map(func(a): return a.code)])

	# the list that follows the views: the terrain below a runway per frame, never all of them at once
	list = [[0.0, _index(manager, "XTST")], [9.0, _index(manager, "LEZL")]]
	manager._to_check.clear()
	manager._look_again(list)
	var rounds: int = manager._to_check.size()
	check(rounds == manager.database.airports[list[0][1]].runways.size() + manager.database.airports[list[1][1]].runways.size(),
			"%d runways to look at" % rounds)
	manager._check_next()
	check(manager._to_check.size() == rounds - 1 and not manager._on_terrain.has(list[0][1]), "  one per frame")
	while not manager._to_check.is_empty():
		manager._check_next()
	check(manager._on_terrain[list[0][1]] == false and manager._on_terrain[list[1][1]] == false, "  a runway half on terrain: its airport is not on it")
	_add_ground(world, georef, LAT, LON, 50.0, 2000.0, 2500.0)
	await physics_frame
	await physics_frame
	manager._look_again(list)
	check(manager._on_terrain[list[0][1]] == false, "  the old answer until the new one is there")
	while not manager._to_check.is_empty():
		manager._check_next()
	check(manager._on_terrain[list[0][1]] == true, "  all of its runways on terrain: it is")

	# the terrain is unloaded when nobody looks: the runway keeps what was measured
	for body in world.find_children("*", "StaticBody3D", true, false):
		body.free()
	await physics_frame
	await physics_frame
	field = manager.get_airport("XTST")
	check(field.runways[0].measured and near(field.runways[0].second.start.alt, 50.0, 0.2), "still known without the terrain")

	print("== over Sen")
	var sen: SenClient = root.get_node("Sen")
	var subscription := sen.open("SELECT ig_interface.AirportManager FROM %s" % BUS)
	var object: SenObject = null
	for i in 300:
		if not subscription.get_objects().is_empty():
			object = subscription.get_objects()[0]
			break
		await process_frame
	check(object != null, "a host finds the object")
	if object != null:
		check(int(object.get_property(&"airportCount")) == before + 1 and str(object.get_property(&"source")).contains("OurAirports"), "airportCount and source")
		var airport: Variant = await answer(object.call_method(&"getAirport", ["LEZL"]))
		check(str(airport).contains("Seville"), "getAirport over Sen")
		var none: Variant = await answer(object.call_method(&"getAirport", ["NOPE!"]))
		check(none == null, "getAirport of an unknown one: %s" % [none])
		var starts: Variant = await answer(object.call_method(&"getTakeOffStart", ["XTST", "09", 50.0]))
		check(str(starts).contains("runwayLeft"), "getTakeOffStart over Sen: %s" % [starts])
	subscription.close()

	DirAccess.remove_absolute(ProjectSettings.globalize_path(extra))
	world.queue_free()
	await process_frame
	print("%s" % ("ALL OK" if failures == 0 else "%d FAILED" % failures))
	quit(0 if failures == 0 else 1)


## A level rectangle, `east` metres to each side of a point and `north` metres to the other two.
func _index(manager: IgAirportManager, code: String) -> int:
	for i in manager.database.airports.size():
		if manager.database.airports[i].code == code:
			return i
	return -1


func _add_ground(world: Node3D, georef: CesiumGeoreference, lat: float, lon: float, height: float, east: float, north: float) -> void:
	var to_engine := georef.get_tx_ecef_to_engine().basis
	var corner := func(e: float, n: float) -> Vector3:
		var c := CesiumGeoreference.lla_to_ecef(lat + n / 110950.0, lon + e / 88760.0, height)
		return to_engine * Vector3(c[0] - georef.get_ecef_x(), c[1] - georef.get_ecef_y(), c[2] - georef.get_ecef_z())
	var faces := PackedVector3Array()
	const PARTS := 8  # or the Earth's curve shows
	for i in PARTS:
		var x := -east + 2.0 * east * i / PARTS
		var y := x + 2.0 * east / PARTS
		faces.append_array([corner.call(x, -north), corner.call(y, -north), corner.call(y, north),
				corner.call(x, -north), corner.call(y, north), corner.call(x, north)])
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(faces)
	var body := StaticBody3D.new()
	var collision := CollisionShape3D.new()
	collision.shape = shape
	body.add_child(collision)
	var mesh := MeshInstance3D.new()
	mesh.add_child(body)
	world.add_child(mesh)
