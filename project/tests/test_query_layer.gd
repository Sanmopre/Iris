extends "res://tests/test_hat_hot.gd"
## Headless checks of terrain queries from a query layer (TerrainQueryLayer, HatHotService, LineOfSightService): a
## tileset with no tiles at all, only a small query/ folder made here with known answers: ground at 50 m, water, a
## building, a tree, a bush and a fence. Heights, materials, lines of sight by the material mask, leaves and trunks, a
## building that lost its top, and which source answers (AUTO, TILES, LAYER).
##   godot --headless --path project -s res://tests/test_query_layer.gd

const LEVEL := 15
const LAYER := "user://test_query_layer"
const ALL := {"object": true, "building": true, "biomeTree": true, "biomeBush": true, "solidGround": true,
	"water": true, "particle": true, "dynamicObject": true, "streamedObject": true, "softGround": true}
const GEO := SenBasicTypes.CoordinateSystemType.geodetic

var _lat := 0.0 # of the middle of the tile (Vector2 would round them to half a metre)
var _lon := 0.0


func run() -> void:
	print("== Query layer")
	_write_layer()
	var world := Node3D.new()
	root.add_child(world)
	georef = CesiumGeoreference.new()
	world.add_child(georef)
	georef.set_origin_lla(LAT + 3.0, LON, 0.0) # 300 km away: nothing depends on where the origin is
	var tileset := Cesium3DTileset.new()
	tileset.build_ray_data = true
	tileset.visible = false
	georef.add_child(tileset)
	service = HatHotService.new()
	service.georeference = georef
	var list: Array[Cesium3DTileset] = [tileset]
	world.add_child(service)
	await process_frame # (IrisConfig gives a tileset its own url, and takes those without one from the lists)
	tileset.url = ProjectSettings.globalize_path(LAYER).path_join("tileset.json")
	service.tilesets = list
	var los := service.line_of_sight
	var layer := service.query_layer(tileset)
	check(layer != null and layer.is_open(), "the folder query/ next to the tileset is opened")
	if layer == null:
		quit(1)
		return
	check(layer.covers(_lat, _lon) and not layer.covers(_lat + 1.0, _lon), "covers its tile, not a point a degree away")

	# Heights, with no tile loaded
	var p := _at(-100, -100)
	var r := service.query_geodetic(p[0], p[1], 1050.0)
	check(r.valid and near(r.hot, 50.0, 0.02) and near(r.hat, 1000.0, 0.02), "ground: HOT 50, HAT 1000 (%s)" % r)
	check(near(r.normal_elevation, 90.0, 0.1) and r.material == MAT.soil, "  normal up, material soil (%s, %s)" % [r.normal_elevation, r.material])
	p = _at(-150, 100)
	r = service.query_geodetic(p[0], p[1], 1050.0)
	check(near(r.hot, 49.0, 0.02) and r.material == MAT.water, "water: HOT 49, material water (%s, %s)" % [r.hot, r.material])
	p = _at(0, 0)
	r = service.query_geodetic(p[0], p[1], 1050.0)
	check(near(r.hot, 70.0, 0.02), "building: HOT on its roof, 70 (%s)" % r.hot)
	p = _at(100, 0)
	r = service.query_geodetic(p[0], p[1], 1050.0)
	check(near(r.hot, 50.0, 0.02), "under a tree: HOT on the ground, 50 (%s)" % r.hot)
	r = service.query_geodetic(_lat + 1.0, _lon, 500.0)
	check(not r.valid, "outside the layer: not valid (%s)" % r.error)
	service.source = HatHotService.Source.TILES
	r = service.query_geodetic(p[0], p[1], 1050.0)
	check(not r.valid and r.error == "no terrain loaded under the point", "source TILES: nothing loaded (%s)" % r.error)
	service.source = HatHotService.Source.LAYER
	check(service.query_geodetic(p[0], p[1], 1050.0).valid, "source LAYER: answered")
	service.source = HatHotService.Source.AUTO

	# What the hit knows
	var hit := service.raycast_terrain(engine_at(_at(0, 0)[0], _at(0, 0)[1], 200.0), engine_at(_at(0, 0)[0], _at(0, 0)[1], 0.0))
	check(hit.get("name") == "house 7" and hit.get("surface_material") == "roof_tile" and hit.get("class") == TerrainQueryLayer.MASK_BUILDING,
			"a hit names the building, its material and its class (%s, %s, %s)" % [hit.get("name"), hit.get("surface_material"), hit.get("class")])

	check(TileBuildings.ref_of_hit(hit) == "house 7" and service.surface_id_of(hit) == "roof_tile" and service._material_code(hit) == MAT.clay,
			"  as hits of the tiles do (%s, %s, %s)" % [TileBuildings.ref_of_hit(hit), service.surface_id_of(hit), service._material_code(hit)])
	check(service._material_code({"class": TerrainQueryLayer.MASK_GROUND, "surface_material": "terrain", "landcover": 5}) == MAT.grass, "  ground of a land-cover class: grass")

	# Lines of sight. West to east at 60 m through the building
	_los(los, _p(-50, 0, 60), _p(50, 0, 60), ALL, 40.0, "through the building")
	_los(los, _p(-50, 0, 60), _p(50, 0, 60), {"solidGround": true, "water": true}, -1.0, "the same, mask without building")
	_los(los, _p(-50, 0, 60), _p(50, 0, 60), {"building": true}, 40.0, "the same, only building")
	_los(los, _p(-50, 0, 75), _p(50, 0, 75), ALL, -1.0, "over the roof")
	_los(los, _p(-50, 0, 75), _p(-50, 60, 45), {"building": true}, -1.0, "into the ground, only building")
	# The crown: radius 4 m, from 54 to 62 m, at x = 100
	_los(los, _p(50, 0, 58), _p(150, 0, 58), ALL, 47.5, "through the middle of a crown: 1.5 m of leaves")
	_los(los, _p(50, 3.95, 58), _p(150, 3.95, 58), ALL, -1.0, "through the edge of the crown, 1.3 m of leaves")
	_los(los, _p(50, 0, 58), _p(150, 0, 58), {"building": true, "solidGround": true}, -1.0, "mask without biomeTree")
	_los(los, _p(50, 0, 52), _p(150, 0, 52), ALL, 49.8, "under the crown: the trunk")
	_los(los, _p(50, 1, 52), _p(150, 1, 52), ALL, -1.0, "under the crown, beside the trunk")
	service.foliage_depth = 0.0
	_los(los, _p(50, 0, 58), _p(150, 0, 58), ALL, 46.0, "foliage_depth 0: the first leaf")
	service.foliage_depth = 20.0
	_los(los, _p(50, 0, 60.5), _p(150, 0, 60.5), ALL, -1.0, "foliage_depth 20 m: seen through")
	service.foliage_depth = 1.5
	# A bush (a column of 2 m, 1.5 m high) and a fence at 50.8 m
	_los(los, _p(50, 50, 51), _p(150, 50, 51), ALL, 50.5, "a bush")
	_los(los, _p(50, 50, 51), _p(150, 50, 51), {"biomeTree": true}, -1.0, "a bush, mask with trees only")
	_los(los, _p(0, -80, 51), _p(0, -20, 51), ALL, 30.0, "a fence")
	_los(los, _p(0, -80, 51), _p(0, -20, 51), {"building": true, "solidGround": true}, -1.0, "a fence, mask without object")
	# Extended: the surface's own colour
	var a := los.segment(_p(-50, 0, 60), _p(50, 0, 60), ALL, GEO, true)
	var c: Dictionary = a.response[0].color
	check(int(c.red) > int(c.blue) and near(a.response[0].normal.azimuth, 270.0, 0.1), "extended: the wall's colour, facing west (%s, %s)" % [c, a.response[0].normal])

	# A building that lost its upper part
	service.set_building_top("house 7", 58.0)
	_los(los, _p(-50, 0, 60), _p(50, 0, 60), ALL, -1.0, "building cut at 58 m, sight at 60 m")
	_los(los, _p(-50, 0, 55), _p(50, 0, 55), ALL, 40.0, "building cut at 58 m, sight at 55 m")
	service.clear_building_top("house 7")
	_los(los, _p(-50, 0, 60), _p(50, 0, 60), ALL, 40.0, "whole again")

	# Speed, and a damaged file
	var t := Time.get_ticks_usec()
	for i in 2000:
		service.query_geodetic(p[0], p[1], 1050.0)
	print("   %.1f us per height query" % ((Time.get_ticks_usec() - t) / 2000.0))
	var f := FileAccess.open(_file(), FileAccess.WRITE)
	f.store_string("IRQ1 not a file")
	f.close()
	var broken := TerrainQueryLayer.new()
	check(broken.open(LAYER.path_join("query")) and broken.height(p[0], p[1]).is_empty() and broken.get_missing_files().size() == 1,
			"a damaged file: no answer, listed as missing")

	print("== done, failures: ", failures)
	quit(failures)


## A line of sight that must stop after `expected` metres (-1: not at all).
func _los(los: LineOfSightService, from: Dictionary, to: Dictionary, mask: Dictionary, expected: float, what: String) -> void:
	var a := los.segment(from, to, mask, GEO)
	var h: Dictionary = a.response[0]
	var ok: bool = h.visible if expected < 0.0 else not h.visible and near(h.range, expected, 0.1)
	check(ok, "sight: %s: %s" % [what, "visible" if h.visible else "stopped at %.2f m" % h.range])


## Latitude, longitude of a point `east` and `north` metres from the middle of the tile.
func _at(east: float, north: float) -> Array[float]:
	var la := deg_to_rad(_lat)
	var e2 := 0.00669437999014
	var w := sqrt(1.0 - e2 * sin(la) * sin(la))
	return [_lat + rad_to_deg(north / (6378137.0 * (1.0 - e2) / (w * w * w))), _lon + rad_to_deg(east / (6378137.0 / w * cos(la)))]


func _p(east: float, north: float, height: float) -> Dictionary:
	var q := _at(east, north)
	return {"key": 0, "value": {"position": {"lat": q[0], "lon": q[1], "alt": height}, "orientation": {"yaw": 0.0, "pitch": 0.0, "roll": 0.0}}}


# -------------------------------------------------------------------------------------------------
# The layer: one file, in the format of contract/query.md of spain_tileset_generator

func _tile() -> Vector2i:
	var size := 180.0 / (1 << LEVEL)
	return Vector2i(floori((LON + 180.0) / size), floori((LAT + 90.0) / size))


func _file() -> String:
	return LAYER.path_join("query/%d/%d/%d.bin" % [LEVEL, _tile().x, _tile().y])


func _write_layer() -> void:
	var size := 180.0 / (1 << LEVEL)
	_lon = -180.0 + (_tile().x + 0.5) * size
	_lat = -90.0 + (_tile().y + 0.5) * size
	# the frame lies at 40 m: up = height - 40; steps of 1 cm
	var lo := Vector3(-300, -300, 0)
	var step := 0.01
	var vertices := []
	var surfaces := []
	var objects := []
	var quad := func(a: Vector3, b: Vector3, c: Vector3, d: Vector3, surface: int, object := 65535) -> void:
		for v in [a, b, c, a, c, d]:
			vertices.append(v)
		surfaces.append_array([surface, surface])
		objects.append_array([object, object])
	quad.call(Vector3(-100.5, -250, 10), Vector3(250, -250, 10), Vector3(250, 250, 10), Vector3(-100.5, 250, 10), 0)
	quad.call(Vector3(-250, -250, 9), Vector3(-100.5, -250, 9), Vector3(-100.5, 250, 9), Vector3(-250, 250, 9), 1)
	var w := 10.0
	quad.call(Vector3(-w, -w, 10), Vector3(-w, w, 10), Vector3(-w, w, 30), Vector3(-w, -w, 30), 2, 0)
	quad.call(Vector3(w, -w, 10), Vector3(w, w, 10), Vector3(w, w, 30), Vector3(w, -w, 30), 2, 0)
	quad.call(Vector3(-w, -w, 10), Vector3(w, -w, 10), Vector3(w, -w, 30), Vector3(-w, -w, 30), 2, 0)
	quad.call(Vector3(-w, -w, 30), Vector3(w, -w, 30), Vector3(w, w, 30), Vector3(-w, w, 30), 3, 0)
	quad.call(Vector3(-20, -50, 10), Vector3(20, -50, 10), Vector3(20, -50, 12), Vector3(-20, -50, 12), 4)

	var b := StreamPeerBuffer.new()
	var pad := func() -> void:
		while b.get_size() % 8 != 0:
			b.put_u8(0)
	var box := func(x0: float, y0: float, z0: float, x1: float, y1: float, z1: float, link: int) -> void:
		for v in [x0 - lo.x, y0 - lo.y, z0 - lo.z, x1 - lo.x, y1 - lo.y, z1 - lo.z]:
			b.put_u16(roundi(v / step))
		b.put_u32(link)
	for v in [1, vertices.size(), surfaces.size(), 1, 2, 1, 1, 0, 2, 0]:
		b.put_u32(v)
	pad.call()
	for v in [_lon, _lat, 40.0]:
		b.put_double(v)
	for v in [lo.x, lo.y, lo.z, step, step, step]:
		b.put_float(v)
	pad.call()
	for v in vertices:
		for k in 3:
			b.put_u16(roundi((v[k] - lo[k]) / step))
	pad.call()
	for i in vertices.size():
		b.put_u16(i)
	pad.call()
	for s in surfaces:
		b.put_u8(s)
	pad.call()
	for o in objects:
		b.put_u16(o)
	pad.call()
	box.call(-250, -250, 9, 250, 250, 30, surfaces.size())
	# a tree at x = 100 and a bush at (100, 50): x, y, foot, bottom, top, radius, trunk, shape
	for f in [[100.0, 0.0, 10.0, 14.0, 22.0, 4.0, 0.2, 0], [100.0, 50.0, 10.0, 10.0, 11.5, 1.0, 0.0, 18]]:
		for k in 7:
			b.put_float(f[k])
		b.put_u32(f[7])
	box.call(96, -4, 10, 104, 51, 22, 2)
	b.put_data("house 7".to_utf8_buffer())
	b.put_u8(0)
	pad.call()

	DirAccess.make_dir_recursive_absolute(_file().get_base_dir())
	var file := FileAccess.open(_file(), FileAccess.WRITE)
	file.store_string("IRQ1")
	file.store_32(b.get_size())
	file.store_buffer(b.data_array.compress(FileAccess.COMPRESSION_DEFLATE))
	file.close()
	var surface := func(material: String, cls: int, color: Array) -> Dictionary:
		return {"material": material, "class": cls, "color": color}
	file = FileAccess.open(LAYER.path_join("query/index.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify({"format": "terrain-query", "version": 1, "level": LEVEL,
		"surfaces": [surface.call("terrain", 0, [0.3, 0.25, 0.1]), surface.call("water", 1, [0.0, 0.1, 0.2]),
			surface.call("brick", 2, [0.5, 0.1, 0.05]), surface.call("roof_tile", 2, [0.4, 0.1, 0.05]), surface.call("steel", 3, [0.5, 0.5, 0.5])],
		"tiles": [[_tile().x, _tile().y, 40.0, -250, -250, 9, 250, 250, 30, 0]]}))
	file.close()
