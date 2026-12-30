extends "res://tests/test_hat_hot.gd"
## Headless checks of LineOfSightService (HatHotService.line_of_sight) against synthetic terrain with known answers
## (no tileset, no Sen): flat ground at 50 m, a tile with land and water, an entity with a 10 m box model.
## Vector and segment lines of sight, ranges, the material mask (terrain, water, entities), the source entity
## skipped, geodetic and entity coordinates, extended answers, errors, and the debug drawing's signal.
##   godot --headless --path project -s res://tests/test_line_of_sight.gd
## (The Sen side, requestSegmentLineOfSight / requestVectorLineOfSight and LineOfSight*Request objects, is in
## test_ig_interface.gd.)

const ALL := {"object": true, "building": true, "biomeTree": true, "biomeBush": true, "solidGround": true,
	"water": true, "particle": true, "dynamicObject": true, "streamedObject": true, "softGround": true}
const GEO := SenBasicTypes.CoordinateSystemType.geodetic
const BODY := SenBasicTypes.CoordinateSystemType.entity


func run() -> void:
	print("== LineOfSightService")
	var world := Node3D.new()
	root.add_child(world)
	georef = CesiumGeoreference.new()
	world.add_child(georef)
	georef.set_origin_lla(LAT, LON, 0.0)
	service = HatHotService.new()
	service.georeference = georef
	world.add_child(service)
	var los := service.line_of_sight
	var land := StandardMaterial3D.new()
	land.albedo_color = Color(0.6, 0.5, 0.3)
	add_ground(world, LAT, LON, 50.0, 0.0, land)
	var water := StandardMaterial3D.new()
	water.set_meta(&"hat_hot_water", true)
	add_two_surface_tile(world, LAT, LON + 0.33, land, water)

	# An entity 200 m above the flat ground, heading east, with a 10 m box as its model
	var manager := BaseEntityManager.new()
	var entity := SenEntity.new()
	entity.display_name = "plane1"
	entity.ecef = CesiumGeoreference.lla_to_ecef(LAT, LON + 0.002, 250.0)
	entity.has_spatial = true
	entity.orientation = heading_east_orientation(LAT, LON + 0.002)
	world.add_child(entity)
	entity.global_transform = Transform3D(local_basis(LAT, LON + 0.002, 0.0), engine_at(LAT, LON + 0.002, 250.0))
	entity.visual = Node3D.new()
	entity.add_child(entity.visual)
	var box := MeshInstance3D.new()
	var box_mesh := BoxMesh.new()
	box_mesh.size = Vector3(10, 10, 10)
	box.mesh = box_mesh
	entity.visual.add_child(box)
	manager._entities[1] = entity
	service.entity_manager = manager
	var drawn := []
	service.line_of_sight_queried.connect(func(key, source, end, hits): drawn.append([key, source, end, hits]))
	await physics_frame
	await physics_frame

	var above := _geo(LAT, LON, 1050.0)
	# Straight down onto the flat ground
	var a := los.vector(above, 0.0, -90.0, 0.0, 5000.0, ALL, GEO)
	var hit: Dictionary = a.response[0] if a.has("response") else {}
	check(a.response.size() == 1 and not hit.visible and near(hit.range, 1000.0, 0.1), "down from 1050 m: ground hit at 1000 m (%s)" % _short(a))
	check(hit.entityCollided == null and int(hit.intersection.key) == 0 and near(hit.intersection.value.position.alt, 50.0, 0.1),
			"  geodetic intersection at 50 m (%s)" % hit.get("intersection"))
	check(hit.color == null and hit.normal == null and hit.material == null, "  not extended: no colour, normal, material")
	a = los.vector(above, 0.0, -90.0, 0.0, 5000.0, ALL, GEO, true)
	hit = a.response[0]
	check(near(hit.normal.elevation, 90.0, 0.1) and hit.material == MAT.unknown and hit.color.red == int(land.albedo_color.r8),
			"  extended: normal up, material unknown, the land's colour (%s, %s, %s)" % [hit.normal, hit.material, hit.color])
	# Ranges
	a = los.vector(above, 0.0, -90.0, 0.0, 500.0, ALL, GEO)
	check(a.response.size() == 1 and a.response[0].visible and a.response[0].intersection == null, "maxRange 500 m: nothing hit, visible (%s)" % _short(a))
	a = los.vector(above, 0.0, -90.0, 1200.0, 5000.0, ALL, GEO)
	check(a.response[0].visible, "minRange 1200 m (past the ground): visible (%s)" % _short(a))
	# A slanted ray: 45 degrees down towards the north meets the ground 1000 m north, at 1414 m
	a = los.vector(above, 0.0, -45.0, 0.0, 5000.0, ALL, GEO)
	hit = a.response[0]
	check(not hit.visible and near(hit.range, 1414.2, 1.0) and hit.intersection.value.position.lat > LAT + 0.008,
			"45 degrees down to the north: hit at 1414 m, 1 km north (%s)" % _short(a))

	# Segments
	a = los.segment(above, _geo(LAT, LON + 0.001, 50.0), ALL, GEO)
	check(a.response.size() == 1 and a.response[0].visible, "segment to a point on the ground: visible (%s)" % _short(a))
	a = los.segment(above, _geo(LAT, LON + 0.001, 0.0), ALL, GEO)
	check(not a.response[0].visible and near(a.response[0].intersection.value.position.alt, 50.0, 0.2),
			"segment to a point under the ground: blocked at the ground (%s)" % _short(a))

	# Water: hit only with the mask's water
	var over_water := _geo(LAT, LON + 0.33 + 0.002, 500.0)
	var no_water := ALL.duplicate()
	no_water.water = false
	a = los.vector(over_water, 0.0, -90.0, 0.0, 1000.0, no_water, GEO, true)
	check(a.response[0].visible, "over water, mask without water: passes through it (%s)" % _short(a))
	a = los.vector(over_water, 0.0, -90.0, 0.0, 1000.0, ALL, GEO, true)
	check(not a.response[0].visible and near(a.response[0].range, 490.0, 0.1) and a.response[0].material == MAT.water,
			"over water, mask with water: hit at 490 m, material water (%s)" % _short(a))
	var ground_only := {"solidGround": true}
	a = los.vector(_geo(LAT, LON + 0.33 - 0.002, 500.0), 0.0, -90.0, 0.0, 1000.0, ground_only, GEO)
	check(near(a.response[0].range, 380.0, 0.1), "over land, solidGround only: hit at 380 m (%s)" % _short(a))

	# Entities: dynamicObject in the mask
	var west := _geo(LAT, LON + 0.002 - 0.005, 250.0)
	var w: PackedFloat64Array = los.resolve(west).ecef
	var distance := Vector3(entity.ecef[0] - w[0], entity.ecef[1] - w[1], entity.ecef[2] - w[2]).length()
	a = los.vector(west, 90.0, 0.0, 0.0, 1000.0, ALL, GEO)
	hit = a.response[0]
	check(hit.entityCollided == "plane1" and near(hit.range, distance - 5.0, 0.5),
			"east towards plane1 (%.0f m): hits its box at %.0f m (%s)" % [distance, distance - 5.0, _short(a)])
	var no_entities := ALL.duplicate()
	no_entities.dynamicObject = false
	a = los.vector(west, 90.0, 0.0, 0.0, 1000.0, no_entities, GEO)
	check(a.response[0].visible, "same without dynamicObject: visible (%s)" % _short(a))
	a = los.segment(west, _entity("plane1"), ALL, GEO)
	check(a.response.size() == 1 and a.response[0].visible, "segment to plane1: its own box does not hide it (%s)" % _short(a))

	# From the entity: its own box skipped; answers in its body axes
	a = los.vector(_entity("plane1"), 0.0, -90.0, 0.0, 1000.0, ALL, BODY)
	hit = a.response[0]
	check(hit.entityCollided == null and near(hit.range, 200.0, 0.1), "from plane1 straight down: ground at 200 m, own box skipped (%s)" % _short(a))
	check(int(hit.intersection.key) == 1 and hit.intersection.value.name == "plane1" and near(hit.intersection.value.offset.z, -200.0, 0.1)
			and near(hit.intersection.value.offset.x, 0.0, 0.1), "  in plane1's axes: z = -200 (%s)" % hit.intersection.value)
	a = los.vector(_entity("plane1", Vector3(0, 0, -100)), 0.0, -90.0, 0.0, 1000.0, ALL, GEO)
	check(near(a.response[0].range, 100.0, 0.1), "from 100 m under plane1 (offset z -100): ground at 100 m (%s)" % _short(a))
	a = los.vector(_entity("plane1"), 0.0, -45.0, 0.0, 1000.0, ALL, BODY)
	hit = a.response[0]
	check(near(hit.range, 282.8, 0.5) and near(hit.intersection.value.offset.x, 200.0, 0.5),
			"from plane1 45 degrees down from its forward axis (east): ground 200 m ahead, at 283 m (%s)" % _short(a))
	a = los.vector(_entity("nobody"), 0.0, -90.0, 0.0, 1000.0, ALL, GEO)
	check(a.get("error", "").contains("unknown entity"), "unknown entity: error (%s)" % a.get("error", ""))

	# The debug drawing hears every query
	var before := drawn.size()
	los.vector(above, 0.0, -90.0, 0.0, 5000.0, ALL, GEO, false, "drawn")
	check(drawn.size() == before + 1 and drawn[-1][0] == "drawn" and drawn[-1][3].size() == 1,
			"line_of_sight_queried: key, source, end and the hit")

	manager.free()
	print("== done, failures: ", failures)
	quit(failures)


static func _geo(lat: float, lon: float, alt: float) -> Dictionary:
	return {"key": 0, "value": {"position": {"lat": lat, "lon": lon, "alt": alt}, "orientation": {"yaw": 0.0, "pitch": 0.0, "roll": 0.0}}}


static func _entity(entity_name: String, offset := Vector3.ZERO) -> Dictionary:
	return {"key": 1, "value": {"name": entity_name, "offset": {"x": offset.x, "y": offset.y, "z": offset.z}}}


static func _short(a: Dictionary) -> String:
	if a.has("error"):
		return a.error
	return ", ".join(a.response.map(func(h): return "visible" if h.visible else "hit %s at %.1f m" % [
		h.entityCollided if h.entityCollided != null else "terrain", float(h.range)]))
