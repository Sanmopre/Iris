extends SceneTree
## Windowed look at road traffic in the main scene (the configuration's `traffic` section must be enabled):
##   godot --path project -s res://tests/probe_traffic.gd --resolution 1600x900 [-- out_prefix]
## Waits for the network and the simulation, then puts the camera above a busy street and saves screenshots
## (<out_prefix>_street.png, <out_prefix>_wide.png; default user://traffic) and prints the status.

const TIMEOUT := 180.0


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var args := OS.get_cmdline_user_args()
	var prefix := args[0] if not args.is_empty() else ProjectSettings.globalize_path("user://traffic")
	var section = IrisConfigFind.config(root).get("traffic", {})
	if not section is Dictionary or section.is_empty():
		print("probe_traffic: no traffic section in the configuration")
		quit(1)
		return
	var lat := float(section.get("latitude", 0.0))
	var lon := float(section.get("longitude", 0.0))
	var main: Node = load("res://main.tscn").instantiate()
	var cam = main.get_node("GeoCamera")
	cam.latitude = lat
	cam.longitude = lon
	cam.height = 1500.0
	cam.pitch = -60.0
	main.get_node("DebugPanel").start_visible = false
	root.add_child(main)
	main.get_node("LoadingScreen").queue_free()
	var start := Time.get_ticks_msec()
	var traffic: Node = null
	while Time.get_ticks_msec() - start < TIMEOUT * 1000.0:
		await process_frame
		traffic = main.get_parent().find_child("Traffic", true, false) if traffic == null else traffic
		if traffic != null:
			var st: Dictionary = traffic.call(&"get_status")
			if st.get("state") == "failed":
				print("probe_traffic: ", st)
				quit(1)
				return
			if st.get("state") == "running" and st.get("cars", 0) >= st.get("target_cars", 1) * 0.9:
				break
	if traffic == null:
		print("probe_traffic: no Traffic node (module not installed, or traffic disabled)")
		quit(1)
		return
	var georef: Node = main.get_node("CesiumGeoreference")
	await settle(main, 4.0)
	_save(prefix + "_wide.png")

	# Above the car with the most cars around it (all of them drawn for a moment)
	var draw: float = traffic.get("draw_distance_cars")
	traffic.set("draw_distance_cars", 100000.0)
	await process_frame
	await process_frame
	var cars: Array = traffic.call(&"get_drawn_transforms", false)
	traffic.set("draw_distance_cars", draw)
	var best := Vector3.ZERO
	var best_n := -1
	for a in cars:
		var n := 0
		for b in cars:
			if a.origin.distance_to(b.origin) < 60.0:
				n += 1
		if n > best_n:
			best_n = n
			best = a.origin
	var inv: Basis = georef.get_tx_ecef_to_engine().basis.inverse()
	var e: Vector3 = inv * best
	var ecef := [float(e.x) + georef.get_ecef_x(), float(e.y) + georef.get_ecef_y(), float(e.z) + georef.get_ecef_z()]
	var lla: Vector3 = georef.ecef_to_lat_lon_alt_rad(Vector3(ecef[0], ecef[1], ecef[2]))
	cam.set_lla(rad_to_deg(lla.x) - 0.0004, rad_to_deg(lla.y), lla.z + 45.0)
	cam.set_view(0.0, -40.0)
	await settle(main, 5.0)
	_save(prefix + "_street.png")
	var st: Dictionary = traffic.call(&"get_status")
	print("probe_traffic: ", st)
	print("probe_traffic: street at %.6f, %.6f (%d cars within 60 m)" % [rad_to_deg(lla.x), rad_to_deg(lla.y), best_n])
	quit(0)


func settle(main: Node, seconds: float) -> void:
	var ts: Cesium3DTileset = main.get_node("CesiumGeoreference/LocalTileset")
	var end := Time.get_ticks_msec() + int(seconds * 1000.0)
	var quiet := 0
	while Time.get_ticks_msec() < end or (quiet < 60 and Time.get_ticks_msec() < end + 90000):
		await process_frame
		var st: Dictionary = ts.get_frame_stats()
		quiet = quiet + 1 if int(st.get("load_queue", 0)) == 0 and int(st.get("tiles_created", 0)) == 0 else 0


func _save(path: String) -> void:
	var img := root.get_texture().get_image()
	img.save_png(path)
	print("probe_traffic: saved ", path)


class IrisConfigFind:
	static func config(tree_root: Node) -> Dictionary:
		var c = tree_root.get_node_or_null("IrisConfig")
		return c.config if c != null else {}
