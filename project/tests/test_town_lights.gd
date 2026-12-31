extends SceneTree
## Headless test of the lights of towns: the map of what satellites see at night, the dome of light over towns, the points of light
## where no tiles are, and the lamps that tiles carry as points of light.
##
## Usage (exit code 0 = pass, 1 = fail):
##   godot --headless --path project --script res://tests/test_town_lights.gd

const TownMap := preload("res://addons/iris_world/atmosphere/night/town_map.gd")
const TownGlow := preload("res://addons/iris_world/atmosphere/night/town_glow.gd")
const FarTowns := preload("res://addons/iris_world/atmosphere/night/far_towns.gd")
const MADRID := Vector2(40.4168, -3.7038)
const FIELDS := Vector2(40.75, -4.95)

var _failures: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var map := TownMap.new()
	_check(map.open(), "the maps can be read")
	_the_map(map)
	_the_dome(map)
	_far_points(map)
	_points_of_tiles()
	print("[town lights] %s" % ("PASS" if _failures.is_empty() else "FAIL: " + ", ".join(_failures)))
	quit(0 if _failures.is_empty() else 1)


func _the_map(map: TownMap) -> void:
	var city := map.light_at(MADRID.x, MADRID.y)
	_check(city > 30.0 and city < 1000.0, "Madrid shines: %.0f" % city)
	_check(map.light_at(FIELDS.x, FIELDS.y) < 1.0, "fields do not: %.2f" % map.light_at(FIELDS.x, FIELDS.y))
	_check(map.light_at(40.71, -74.0) > 20.0, "New York, on the map of the world: %.0f" % map.light_at(40.71, -74.0))
	_check(map.light_at(0.0, -150.0) < 1.0 and map.light_at(-89.0, 0.0) == 0.0, "the sea and what is not on the map are dark")
	var height := map.height_of(map.pixel(MADRID.x, MADRID.y))
	_check(absf(height - 710.0) < 40.0, "height of Madrid above the ellipsoid: %.0f m" % height)
	var p := map.pixel(MADRID.x, MADRID.y)
	_check(map.pixel(TownMap.place_of(p).x, TownMap.place_of(p).y) == p, "a pixel's middle is in it")


func _the_dome(map: TownMap) -> void:
	var over_city := TownGlow.compute(map.light_at, MADRID.x, MADRID.y, 0.7, 0.05)
	_check(over_city[1] > 2e-3 and over_city[1] < 2e-2, "straight up over Madrid: %.2f mcd/m2 (measured there: about 5)" % (over_city[1] * 1000.0))
	# One town 30 km to the east of nothing
	var alone := func(lat: float, lon: float) -> float: return 100.0 if TownMap.distance_km(40.0, 0.0, lat, lon) < 4.0 else 0.0
	var beside := TownGlow.compute(alone, 40.0, -30.0 / (111.2 * cos(deg_to_rad(40.0))), 0.5, 0.05)
	var image: Image = beside[0]
	var low := 6
	var east := image.get_pixel(TownGlow.ACROSS / 4, low).r
	_check(east > image.get_pixel(TownGlow.ACROSS * 3 / 4, low).r * 3.0, "the dome stands over the town")
	_check(east > image.get_pixel(TownGlow.ACROSS / 4, TownGlow.UP - 4).r * 5.0, "and is brightest low above it")
	_check(beside[1] < over_city[1] * 0.1, "far from towns the sky is dark: %.3f mcd/m2" % (beside[1] * 1000.0))


func _far_points(map: TownMap) -> void:
	var origin := CesiumGeoreference.lla_to_ecef(MADRID.x, MADRID.y, 0.0)
	var all := FarTowns.scatter(map, MADRID.x, MADRID.y, {}, origin)
	_check(all.count > 20000 and all.count <= FarTowns.MOST, "%d points around Madrid" % all.count)
	_check(all.buffer.size() == all.count * 16, "16 numbers each")
	var south := 0
	var farthest := 0.0
	for i in all.count:
		var e := Vector3(all.buffer[i * 16 + 3], all.buffer[i * 16 + 7], all.buffer[i * 16 + 11])
		south += int(e.z < 0.0)
		farthest = maxf(farthest, e.length())
	_check(south > all.count / 5 and south < all.count * 4 / 5, "on all sides")
	_check(farthest < FarTowns.FAR * 1100.0, "not beyond %d km" % FarTowns.FAR)
	var own := {}
	var middle := map.pixel(MADRID.x, MADRID.y)
	for x in range(-10, 11):
		for y in range(-10, 11):
			own[middle + Vector2i(x, y)] = true
	var rest := FarTowns.scatter(map, MADRID.x, MADRID.y, own, origin)
	var nearest := INF
	for i in rest.count:
		nearest = minf(nearest, Vector3(rest.buffer[i * 16 + 3], rest.buffer[i * 16 + 7], 0.0).length())
	_check(nearest > 1500.0, "none where tiles have lamps: the nearest is %.0f m away" % nearest)
	_check(FarTowns.scatter(map, 10.0, 100.0, {}, origin).count == 0, "none outside of the detailed map")


func _points_of_tiles() -> void:
	var lights := NightLights.new()
	var node := MeshInstance3D.new()
	var mesh := ArrayMesh.new()
	_surface(mesh, "city/street_lamps", 9.0, [Vector3(0, 8, 0), Vector3(25, 8, 0), Vector3(500, 8, 0)])
	_surface(mesh, "city/shops", 0.8, [Vector3(5, 3, 0)])
	_surface(mesh, "airport/TST/apron", 1.0, [Vector3(9, 3, 0)])
	node.mesh = mesh
	root.add_child(node)
	lights.points.add(node)
	lights.points.add(node)
	_check(lights.points.count == 4 and lights.lamp_count == 4, "lamps and shops, each once: %d" % lights.points.count)
	_check(node.get_surface_override_material(0) != null and node.get_surface_override_material(2) == null, "other lights stay as they are")
	var near: Array = lights.points.near(Vector3(1, 0, 0), 100.0)
	_check(near.size() == 2, "the street lamps near a place: %d" % near.size())
	_check(near.size() == 2 and absf(near[0][6] - 8.0) < 0.01, "8 m high, from their intensity")
	lights.lit_fraction = 0.6
	_check(lights.points.open_share("city/shops") > 0.9, "shops are open in the evening")
	lights.lit_fraction = 0.1
	_check(lights.points.open_share("city/shops") < 0.1 and lights.points.open_share("city/shops/always") > 0.9, "and closed at night, but not all")
	root.remove_child(node)
	_check(lights.points.count == 0 and lights.points.is_empty(), "gone with their tile")
	node.free()
	lights.free()


## Light points as the loader makes them: four vertices for each lamp.
func _surface(mesh: ArrayMesh, group: String, intensity: float, lamps: Array) -> void:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var uv := PackedVector2Array()
	var indices := PackedInt32Array()
	for lamp: Vector3 in lamps:
		for k in [0, 1, 2, 0, 2, 3]:
			indices.append(points.size() + k)
		for i in 4:
			points.append(lamp)
			normals.append(Vector3.UP)
			uv.append(Vector2(i & 1, i >> 1))
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_INDEX] = indices
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var material := ShaderMaterial.new()
	material.shader = Shader.new()
	material.set_shader_parameter("intensity", intensity)
	material.set_shader_parameter("color", Vector3(1, 0.5, 0.1))
	material.set_meta("emissive_strength", 4.0)
	material.set_meta("light_group", group)
	mesh.surface_set_material(mesh.get_surface_count() - 1, material)


func _check(ok: bool, what: String) -> void:
	print("[town lights] %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_failures.append(what)
