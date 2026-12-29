extends SceneTree
## Headless test of the buildings of a tileset (IrisBuildings, iris.BuildingManager) and of what surfaces are made of
## (SurfaceMaterials), with this script acting as a host on the Sen bus:
##   godot --headless --path project -s res://tests/test_buildings.gd
##
## The tileset is written by the test: a list of two buildings and, as the state "damaged" and "collapsed" of the first, tilesets without
## tiles. How buildings change on screen and what rays meet is cesium_godot's test_tile_buildings.gd.

const TIMEOUT := 20.0
const FOLDER := "user://test_buildings"
const LAT := 40.4100
const LON := -3.7100
const M := 1.0 / 111320.0 # about a metre, in degrees of latitude
const State := SenBuildings.BuildingState
const MAT := SenBasicTypes.Material_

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


func answer(call: SenCall) -> Variant:
	await call.completed
	return call.result if call.ok else "call failed: " + call.error


func run() -> void:
	_surfaces()
	_blasts()
	_write_tileset()
	root.get_node("IrisConfig").tileset_url = ProjectSettings.globalize_path(FOLDER + "/tileset.json")
	var main: Node = load("res://main.tscn").instantiate()
	main.get_node("DebugPanel").start_visible = false
	root.add_child(main)
	var node: IrisBuildings = main.get_node("IrisBuildings")
	node.buildings.longest_wait = 0.3
	var sen := root.get_node("Sen") as SenClient

	print("== over Sen")
	var sub := sen.open("SELECT iris.BuildingManager FROM %s" % main.get_node("IrisSenControl").publish_bus)
	check(await until(func(): return sub.find_by_name("buildings") != null), "buildings is on the publish bus")
	if _failures > 0:
		return _finish()
	var manager := SenBuildings.BuildingManager.new(sub.find_by_name("buildings"))
	check(await until(func(): return manager.buildingCount == 2), "it knows the 2 buildings of the tileset (%d)" % manager.buildingCount)
	var events := []
	manager.buildingChanged.connect(func(ref, state, previous): events.append([ref, state, previous]))
	var house = await answer(manager.getBuilding("w1"))
	check(house is SenBuildings.BuildingInfo and house.name == "Casa Ñ" and is_equal_approx(house.height, 18.0) and house.levels == 5 and house.yearBuilt == 1890,
			"getBuilding: name, height, floors, year (%s)" % [house.to_dict() if house is SenStruct else house])
	check(house.state == State.intact and house.availableStates.size() == 3 and absf(house.position.lat - LAT) < M and is_equal_approx(house.position.alt, 650.0),
			"  intact, with its place and three states")
	check(await answer(manager.getBuilding("nothing")) == null, "getBuilding of an unknown key: not set")
	house = await answer(manager.getBuildingAt(_at(0.0)))
	check(house != null and house.ref == "w1", "getBuildingAt a point on it")
	check(await answer(manager.getBuildingAt(_at(15.0))) == null, "getBuildingAt the street: not set")
	var near = await answer(manager.getBuildingsNear(_at(12.0), 25.0))
	check(near.size() == 2 and near[0].ref == "w1" and near[1].ref == "w2", "getBuildingsNear: nearest first")

	print("== states")
	check(await answer(manager.setBuildingState("w1", State.damaged)) == null, "setBuildingState: damaged")
	check(await until(func(): return not manager.changedBuildings.is_empty() and not events.is_empty()), "changedBuildings and buildingChanged follow")
	check(manager.changedBuildings[0].ref == "w1" and manager.changedBuildings[0].state == State.damaged, "  w1 is damaged")
	check(events[0] == ["w1", State.damaged, State.intact], "  the event says what it was (%s)" % [events[0]])
	var service: HatHotService = main.get_node("HatHotService")
	check(await until(func(): return service.tilesets.size() == 2), "heights and lines of sight get the tileset of the ruin")
	var companion: Cesium3DTileset = service.tilesets[1] if service.tilesets.size() > 1 else null
	check(companion != null and companion.url.ends_with("states/w1_damaged.json"), "  its url is left alone (%s)" % (companion.url.get_file() if companion else ""))
	check("nothing" in str(await answer(manager.setBuildingState("nothing", State.damaged))), "an unknown building is an error")
	check("no other states" in str(await answer(manager.setBuildingState("w2", State.collapsed))), "a building without other states too")

	print("== explosions")
	var entities: BaseEntityManager = main.get_node("BaseEntityManager")
	var facade := GeoViewCamera.lla_to_ecef(LAT + 8.0 * M, LON, 655.0)
	entities.spawn_detonation(facade, 2.0)
	check(node.buildings.get_state("w1") == "damaged", "a small one changes nothing")
	manager.detonationDamage = false
	check(await until(func(): return not node.detonation_damage), "a host switches the damage off")
	entities.spawn_detonation(facade, 6.0)
	check(node.buildings.get_state("w1") == "damaged", "  then none counts")
	manager.detonationDamage = true
	await until(func(): return node.detonation_damage)
	entities.spawn_detonation(facade, 6.0)
	check(node.buildings.get_state("w1") == "collapsed", "a missile on the damaged building brings it down")
	manager.resetBuildings()
	check(await until(func(): return manager.changedBuildings.is_empty() and service.tilesets.size() == 1), "resetBuildings: all intact, the ruins gone")
	_finish()


func _finish() -> void:
	print("== done, failures: ", _failures)
	quit(_failures)


func _surfaces() -> void:
	print("== surfaces")
	check(SurfaceMaterials.code_of("asphalt") == MAT.asphalt and SurfaceMaterials.code_of("roof_tile") == MAT.clay \
			and SurfaceMaterials.code_of("generic") == null, "ids to ig_interface.Material")
	var service := HatHotService.new()
	check(service._material_of({"surface_material": "brick"}) == MAT.brick, "a wall of brick")
	check(service._material_of({"surface_material": "generic"}) == MAT.unknown, "something the tileset cannot name: unknown")
	var classes := Image.create(4, 2, false, Image.FORMAT_L8)
	classes.set_pixel(1, 0, Color8(8, 8, 8))
	classes.set_pixel(2, 1, Color8(5, 5, 5))
	var ground := StandardMaterial3D.new()
	ground.set_meta(&"landcover_class_texture", ImageTexture.create_from_image(classes))
	ground.set_meta(&"surface_material", "terrain")
	var mesh := BoxMesh.new()
	mesh.material = ground
	var tile := MeshInstance3D.new()
	tile.mesh = mesh
	var at := func(uv: Vector2) -> int: return service._material_of({"node": tile, "surface": 0, "uv": uv, "surface_material": "terrain"})
	check(at.call(Vector2(0.3, 0.2)) == MAT.asphalt and at.call(Vector2(0.6, 0.9)) == MAT.grass, "ground by its land-cover class: a road, grass")
	check(at.call(Vector2(0.9, 0.1)) == MAT.soil, "ground without a class: soil")
	tile.free()
	service.free()


func _blasts() -> void:
	print("== what an explosion does")
	check(IrisBuildings.damage_of(2.0, 0.0, "intact") == "intact", "a grenade: nothing")
	check(IrisBuildings.damage_of(6.0, 3.0, "intact") == "damaged" and IrisBuildings.damage_of(6.0, 7.0, "intact") == "intact", "a missile damages what it reaches")
	check(IrisBuildings.damage_of(14.0, 2.0, "intact") == "collapsed" and IrisBuildings.damage_of(14.0, 12.0, "intact") == "damaged", "a large bomb: down when close, damaged further off")
	check(IrisBuildings.damage_of(6.0, 1.0, "damaged") == "collapsed", "a second hit brings it down")


func _at(north: float) -> SenCommon.GeodeticPosition:
	return SenCommon.GeodeticPosition.from_dict({"lat": LAT + north * M, "lon": LON, "alt": 0.0})


func _write_tileset() -> void:
	DirAccess.make_dir_recursive_absolute(FOLDER + "/district/states")
	var empty := {"asset": {"version": "1.1"}, "geometricError": 0.0, "root": {"geometricError": 0.0, "refine": "ADD",
			"boundingVolume": {"region": [deg_to_rad(LON - 0.001), deg_to_rad(LAT - 0.001), deg_to_rad(LON + 0.001), deg_to_rad(LAT + 0.001), 600.0, 700.0]}}}
	var top := empty.duplicate(true)
	top.asset["extras"] = {"digital_twin": {"buildings": ["district/buildings.json"]}}
	_write("tileset.json", top)
	_write("district/states/w1_damaged.json", empty)
	_write("district/states/w1_collapsed.json", empty)
	var first := _building("w1", 0.0)
	first.merge({"name": "Casa Ñ", "height": 18.0, "levels": 5, "year_built": 1890, "states": {"damaged": "states/w1_damaged.json", "collapsed": "states/w1_collapsed.json"}})
	_write("district/buildings.json", {"buildings": [first, _building("w2", 30.0)]})


## A square of 16 m, `north` metres off.
func _building(ref: String, north: float) -> Dictionary:
	var s := LAT + (north - 8.0) * M
	var n := LAT + (north + 8.0) * M
	var w := LON - 10.0 * M
	var e := LON + 10.0 * M
	return {"ref": ref, "district": "test", "ground": 650.0, "top": 668.0, "box": [deg_to_rad(w), deg_to_rad(s), deg_to_rad(e), deg_to_rad(n)],
		"outlines": [[[w, s], [e, s], [e, n], [w, n]]]}


func _write(file: String, content: Dictionary) -> void:
	FileAccess.open(FOLDER.path_join(file), FileAccess.WRITE).store_string(JSON.stringify(content))
