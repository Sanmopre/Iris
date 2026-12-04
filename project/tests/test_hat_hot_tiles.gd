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
	var service: HatHotService = main.get_node("HatHotService")
	var tileset: Cesium3DTileset = main.get_node("CesiumGeoreference/LocalTileset")
	var camera := main.get_node("GeoCamera")
	check(tileset.build_ray_data, "tileset builds ray data (HAT/HOT without physics)")
	# Colliders too, only here: to check that the ray data gives the same hits as physics
	tileset.create_physics_meshes = true
	root.add_child(main)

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

	# Tileset.raycast vs physics, on rays down through the view
	var space := tileset.get_world_3d().direct_space_state
	var cam3d := camera as Camera3D
	var compared := 0
	var agree := 0
	var worst := 0.0
	for i in 64:
		var px := Vector2(fmod(i * 0.618, 1.0), 0.45 + 0.5 * fmod(i * 0.382, 1.0)) * Vector2(root.size)
		var from := cam3d.project_ray_origin(px)
		var to := from + cam3d.project_ray_normal(px) * 20000.0
		var q := PhysicsRayQueryParameters3D.create(from, to)
		q.hit_back_faces = true
		var ph := space.intersect_ray(q)
		var rh: Dictionary = tileset.raycast(from, to)
		if ph.is_empty() and rh.is_empty():
			continue
		compared += 1
		if not ph.is_empty() and not rh.is_empty():
			var d: float = (ph.position as Vector3).distance_to(rh.position)
			worst = maxf(worst, d)
			if d < 0.05 + from.distance_to(ph.position) * 1e-5:
				agree += 1
	print("   raycast vs physics: %d/%d rays agree, worst %.3f m" % [agree, compared, worst])
	check(compared >= 32 and agree == compared, "raycast hits = physics hits (%d/%d)" % [agree, compared])
	var t_ray := Time.get_ticks_usec()
	for i in 1000:
		tileset.raycast(Vector3(0, 1000, 0), Vector3(0, -1000, 0))
	print("   raycast: %.3f ms per ray (%d tiles)" % [(Time.get_ticks_usec() - t_ray) / 1000000.0, tileset.get_child_count()])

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
