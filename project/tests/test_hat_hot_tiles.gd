extends SceneTree
## HatHotService against the real tileset: runs main.tscn, waits for the tiles around the camera, then queries a
## grid of points around it (and measures the cost of a query).
##   godot --path project -s res://tests/test_hat_hot_tiles.gd --resolution 1280x720
## (not headless: the tileset only loads tiles for a real viewport).

const RT := SenTerrainRequests.HatHotRequestType

var failures := 0


func check(ok: bool, what: String) -> void:
	print("  %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	print("== HatHotService on the tileset")
	var main: Node = load("res://main.tscn").instantiate()
	root.add_child(main)
	var service: HatHotService = main.get_node("HatHotService")
	var tileset: Cesium3DTileset = main.get_node("CesiumGeoreference/LocalTileset")
	var camera := main.get_node("GeoCamera")
	check(tileset.create_physics_meshes, "tileset creates physics meshes")

	# loaded = no tile loading or created for 60 frames in a row (as tests/profile_triangles.gd waits)
	var t := Time.get_ticks_msec()
	var quiet := 0
	var st: Dictionary = {}
	while quiet <= 60 and Time.get_ticks_msec() - t < 120000:
		await process_frame
		st = tileset.get_frame_stats()
		quiet = quiet + 1 if int(st.get("load_queue", 0)) == 0 and int(st.get("tiles_created", 0)) == 0 else 0
	for i in 10:
		await physics_frame
	var bodies := tileset.find_children("*", "StaticBody3D", true, false).size()
	print("   tiles settled in %.1f s: %d tile nodes, %d tile colliders" % [(Time.get_ticks_msec() - t) / 1000.0,
			int(st.get("tile_nodes", 0)), bodies])
	check(bodies > 0, "tile colliders created (%d)" % bodies)

	var lat: float = camera.latitude
	var lon: float = camera.longitude
	var cam_h: float = camera.height
	var r := service.query_geodetic(lat, lon, cam_h, RT.extended)
	print("   under the camera (%.4f, %.4f, %.0f m): %s" % [lat, lon, cam_h, r])
	check(r.valid, "valid under the camera")
	if r.valid:
		check(r.hot > -100.0 and r.hot < 3500.0, "plausible HOT (%.2f m)" % r.hot)
		check(is_equal_approx(r.hat + r.hot, cam_h), "HAT + HOT = query height")
		check(r.normal_elevation > 30.0, "normal points up (elevation %.1f deg)" % r.normal_elevation)

	# A line of points along the camera heading (what is in view is loaded): 0.5 .. 8 km ahead
	var heading := deg_to_rad(float(camera.get("heading")) if camera.get("heading") != null else 0.0)
	var valid := 0
	var water := 0
	var total := 0
	var us := 0
	var line := []
	for i in 16:
		var d := 500.0 * (i + 1)
		var plat := lat + rad_to_deg(d * cos(heading) / 6378137.0)
		var plon := lon + rad_to_deg(d * sin(heading) / (6378137.0 * cos(deg_to_rad(lat))))
		var q0 := Time.get_ticks_usec()
		var q := service.query_geodetic(plat, plon, cam_h, RT.extended)
		us += Time.get_ticks_usec() - q0
		total += 1
		if q.valid:
			valid += 1
			water += int(q.material == SenBasicTypes.Material_.water)
			line.append("%.1fkm:%.1fm%s" % [d / 1000.0, q.hot, "(water)" if q.material == SenBasicTypes.Material_.water else ""])
		else:
			line.append("%.1fkm:-" % (d / 1000.0))
	print("   along the heading: ", " ".join(line))
	print("   %.1f us per extended query" % (float(us) / total))
	check(valid >= total * 3 / 4, "terrain found along the view (%d/%d)" % [valid, total])
	# behind the camera nothing may be loaded (frustum culling): informational
	var behind := service.query_geodetic(lat - rad_to_deg(3000.0 * cos(heading) / 6378137.0),
			lon - rad_to_deg(3000.0 * sin(heading) / (6378137.0 * cos(deg_to_rad(lat)))), cam_h)
	print("   3 km behind the camera: ", behind)

	main.queue_free()
	await process_frame
	print("== done, failures: ", failures)
	quit(failures)
