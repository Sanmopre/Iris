extends SceneTree
## The query layer against the tiles themselves, in Iris: loads the tiles around a point at full detail, then asks the
## same questions to both (HatHotService.source): heights on random points, and lines of sight between random points
## above the ground. Then questions far outside what is loaded, and what a query costs.
##   godot --path project -s res://tests/compare_query_layer.gd --resolution 640x360 -- [lat=] [lon=] [radius=<m>] [n=] [sse=] [height=] [wait=<s>] [out=<json file>]
## (not headless: the tileset only loads tiles for a real viewport).

const RT := SenTerrainRequests.HatHotRequestType
const SURFACES := {"solidGround": true, "softGround": true, "building": true, "object": true, "water": true}


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var o := {"lat": "40.41262", "lon": "-3.70885", "radius": "90", "n": "2000", "sse": "2", "height": "500", "wait": "300", "out": ""}
	for x in OS.get_cmdline_user_args():
		o[x.get_slice("=", 0)] = x.substr(x.find("=") + 1)
	var lat := float(o.lat)
	var lon := float(o.lon)
	var radius := float(o.radius)
	var main: Node = load("res://main.tscn").instantiate()
	var service: HatHotService = main.get_node("HatHotService")
	var tileset: Cesium3DTileset = main.get_node("CesiumGeoreference/LocalTileset")
	var camera := main.get_node("GeoCamera")
	camera.fly_controls = false
	for name in ["VolumetricClouds", "Ocean"]:
		if main.has_node(name):
			main.get_node(name).free()
	tileset.maximum_screen_space_error = float(o.sse)
	camera.latitude = lat
	camera.longitude = lon
	camera.height = 1000.0
	camera.pitch = -89.0
	root.add_child(main)
	await process_frame
	var layer := service.query_layer(tileset)
	if layer == null:
		print("no query layer")
		quit(1)
		return

	# Before anything is loaded: only the layer answers
	service.source = HatHotService.Source.TILES
	var early_tiles := service.query_geodetic(lat, lon, 1000.0)
	service.source = HatHotService.Source.LAYER
	var ground := service.query_geodetic(lat, lon, 1000.0)
	print("first frame, nothing loaded: tiles: %s; layer: %s" % [early_tiles, ground])
	camera.height = float(ground.hot) + float(o.height)
	camera.apply_now()

	var t := Time.get_ticks_msec()
	var quiet := 0
	var next := t
	RenderingServer.viewport_set_active(root.get_viewport_rid(), false) # (nothing drawn while tiles load: minutes faster without a graphics card)
	while quiet <= 10 and Time.get_ticks_msec() - t < float(o.wait) * 1000.0:
		await process_frame
		var st: Dictionary = tileset.get_frame_stats()
		quiet = quiet + 1 if int(st.get("load_queue", 0)) == 0 and int(st.get("tiles_created", 0)) == 0 else 0
		if Time.get_ticks_msec() > next:
			next += 10000
			print("  loading: %s to go, %s nodes" % [st.get("load_queue"), st.get("tile_nodes")])
	var stats: Dictionary = tileset.get_frame_stats()
	print("tiles settled (%s) in %.0f s: %s nodes" % [quiet > 10, (Time.get_ticks_msec() - t) / 1000.0, stats.get("tile_nodes")])

	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var n := int(o.n)
	var points := []
	var k := cos(deg_to_rad(lat)) * 111320.0
	for i in n:
		points.append([lat + rng.randf_range(-radius, radius) / 111132.0, lon + rng.randf_range(-radius, radius) / k])

	# Heights
	var heights := {}
	var cost := {}
	for source in [HatHotService.Source.TILES, HatHotService.Source.LAYER]:
		service.source = source
		var list := []
		var begin := Time.get_ticks_usec()
		for p in points:
			list.append(service.query_geodetic(p[0], p[1], 1500.0, RT.extended))
		cost[source] = (Time.get_ticks_usec() - begin) / float(n)
		heights[source] = list
	var differences := []
	var far := []
	var only := [0, 0]
	for i in n:
		var a: HatHotResult = heights[HatHotService.Source.TILES][i]
		var b: HatHotResult = heights[HatHotService.Source.LAYER][i]
		if a.valid and b.valid:
			differences.append(absf(a.hot - b.hot))
			if differences[-1] > 0.5:
				far.append([points[i][0], points[i][1], a.hot, b.hot, str(a.hit_node.get_path()).right(60) if a.hit_node else ""])
		elif a.valid or b.valid:
			only[0 if a.valid else 1] += 1
	differences.sort()
	print("HEIGHTS %d points: both answered %d, only tiles %d, only layer %d" % [n, differences.size(), only[0], only[1]])
	if not differences.is_empty():
		var within := func(d: float) -> float: return 100.0 * differences.filter(func(x): return x <= d).size() / differences.size()
		print("  difference: median %.3f m, 90%% %.3f m, 99%% %.3f m; within 5 cm %.1f%%, 10 cm %.1f%%, 25 cm %.1f%%, 50 cm %.1f%%" % [
			differences[differences.size() / 2], differences[differences.size() * 9 / 10], differences[differences.size() * 99 / 100],
			within.call(0.05), within.call(0.1), within.call(0.25), within.call(0.5)])
	for f in far.slice(0, 25):
		print("  far: ", f)
	print("  cost per question: tiles %.1f us, layer %.1f us" % [cost[HatHotService.Source.TILES], cost[HatHotService.Source.LAYER]])

	# Lines of sight between points 2 to 25 m above the ground, without the trees (the tiles do not have them)
	var los := service.line_of_sight
	var agree := 0
	var asked := 0
	var both := []
	var differ := []
	var spent := {HatHotService.Source.TILES: 0, HatHotService.Source.LAYER: 0}
	for i in range(0, n - 1, 2):
		var a: HatHotResult = heights[HatHotService.Source.LAYER][i]
		var b: HatHotResult = heights[HatHotService.Source.LAYER][i + 1]
		if not a.valid or not b.valid:
			continue
		var from := _p(points[i], a.hot + rng.randf_range(2.0, 25.0))
		var to := _p(points[i + 1], b.hot + rng.randf_range(2.0, 25.0))
		var ranges := []
		for source in [HatHotService.Source.TILES, HatHotService.Source.LAYER]:
			service.source = source
			var begin := Time.get_ticks_usec()
			var r: Dictionary = los.segment(from, to, SURFACES, SenBasicTypes.CoordinateSystemType.geodetic).response[0]
			spent[source] += Time.get_ticks_usec() - begin
			ranges.append(-1.0 if r.visible else float(r.range))
		asked += 1
		if (ranges[0] < 0.0) == (ranges[1] < 0.0):
			agree += 1
			if ranges[0] >= 0.0:
				both.append(absf(ranges[0] - ranges[1]))
		else:
			differ.append(ranges)
	both.sort()
	print("SIGHT %d pairs: same answer %d (%.1f%%); blocked in both %d, stop differs by median %.3f m, 90%% %.3f m" % [asked, agree,
		100.0 * agree / maxi(asked, 1), both.size(), both[both.size() / 2] if both else 0.0, both[both.size() * 9 / 10] if both else 0.0])
	print("  different (tiles, layer): ", differ.slice(0, 20))
	print("  cost per question: tiles %.1f us, layer %.1f us" % [spent[HatHotService.Source.TILES] / float(asked), spent[HatHotService.Source.LAYER] / float(asked)])

	# Everywhere in the layer, most of it never seen by the camera
	var wide := {}
	for source in [HatHotService.Source.TILES, HatHotService.Source.LAYER]:
		service.source = source
		rng.seed = 11
		var valid := 0
		var begin := Time.get_ticks_usec()
		for i in 1000:
			if service.query_geodetic(lat + rng.randf_range(-0.0065, 0.0065), lon + rng.randf_range(-0.0085, 0.0085), 1500.0).valid:
				valid += 1
		wide[source] = valid
		print("WIDE 1000 points within 720 m, %s: %d answered, %.1f us each" % ["tiles" if source == HatHotService.Source.TILES else "layer", valid, (Time.get_ticks_usec() - begin) / 1000.0])
	print("LAYER ", layer.get_stats())
	if not str(o.out).is_empty():
		var f := FileAccess.open(o.out, FileAccess.WRITE)
		f.store_string(JSON.stringify({"differences": differences, "far": far, "same_sight": agree, "sight": asked, "wide": wide}))
	quit()


static func _p(point: Array, height: float) -> Dictionary:
	return {"key": 0, "value": {"position": {"lat": point[0], "lon": point[1], "alt": height}, "orientation": {"yaw": 0.0, "pitch": 0.0, "roll": 0.0}}}
