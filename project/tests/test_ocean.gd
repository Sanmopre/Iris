extends SceneTree
## Windowed test of the sea (needs a real viewport for the tiles and the GPU wave generator):
##   godot --path project -s res://tests/test_ocean.gd --resolution 1280x720 [-- out.png]
## Loads main.tscn at the Punta Umbria beach (Huelva), waits for the tiles, then checks that the sea tiles carry the
## ocean material and no other tile does, that the waves are generated, that the shore field gives ~0 m on the beach and
## hundreds of metres offshore (the coastline found by terrain probes, positive on the sea), that it carries the sea
## tiles' surface height (the wave mesh sits on it), that the wave mesh is up at the sea's height, and that HAT/HOT sees the sea as water. Optionally saves a screenshot.

var _failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  ", "ok  " if ok else "FAIL", " ", what)
	if not ok:
		_failures += 1


func run() -> void:
	var main: Node = load("res://main.tscn").instantiate()
	var cam = main.get_node("GeoCamera")
	cam.latitude = 37.1745
	cam.longitude = -6.962
	cam.height = 62.0  # ellipsoidal: ~10 m above the sea (geoid ~51 m)
	cam.heading = 200.0
	cam.pitch = -18.0
	main.get_node("DebugPanel").start_visible = false
	root.add_child(main)
	var ts: Cesium3DTileset = main.get_node("CesiumGeoreference/LocalTileset")
	var start := Time.get_ticks_msec()
	var quiet := 0
	while quiet <= 60 and Time.get_ticks_msec() - start < 120000:
		await process_frame
		var st: Dictionary = ts.get_frame_stats()
		quiet = quiet + 1 if int(st.get("load_queue", 0)) == 0 and int(st.get("tiles_created", 0)) == 0 else 0
	var t_coast := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t_coast < 5000:  # coastline probes run within a per-frame budget
		await process_frame
	for i in 30:
		await process_frame

	var ocean: Ocean = main.get_node("Ocean")
	print("== ocean")
	var sea := ocean.get_sea_tiles()
	check(sea.size() > 0, "sea tiles found (%d)" % sea.size())
	check(sea.all(func(t): return t.material_override == ocean.material), "sea tiles use the ocean material")
	var leaked := 0
	for tile in ts.get_children():
		if tile is MeshInstance3D and not Ocean.is_sea_tile(tile) and tile.material_override == ocean.material:
			leaked += 1
	check(leaked == 0, "no other tile (rivers, lakes, land) has the ocean material")
	check(ocean.generator != null and ocean.cascades.size() == 5, "wave generator running with 4 cascades and the swell's")
	check(ocean.material.get_shader_parameter(&"num_cascades") in [4, 5], "material has the cascades that run")

	print("== shore field")
	check(ocean.shore != null and ocean.shore.is_ready(), "shore field built")
	var beach := CesiumGeoreference.lla_to_ecef(37.1745, -6.962, 60.0)
	var offshore := CesiumGeoreference.lla_to_ecef(37.160, -6.955, 60.0)
	var d_beach := ocean.shore.distance_at_ecef(beach)
	var d_off := ocean.shore.distance_at_ecef(offshore)
	check(ocean.shore.coast_segment_count() > 0, "coastline found (%d segments, %d edges waiting for terrain)" % [ocean.shore.coast_segment_count(), ocean.shore.pending_edge_count()])
	check(absf(d_beach) < 80.0, "beach is next to the coastline (%.1f m)" % d_beach)
	check(d_off > 300.0, "offshore point is far from the coast (%.1f m)" % d_off)

	print("== surf")
	check(ocean.shore.beach_segment_count() > 0, "beaches found (%d segments)" % ocean.shore.beach_segment_count())
	var s_beach := ocean.shore.surf_at_ecef(beach)
	var s_off := ocean.shore.surf_at_ecef(offshore)
	check(absf(s_beach.x) < 80.0 and s_beach.y > 0.5, "the open sea's waves arrive at the beach (%.1f m, share %.2f)" % [s_beach.x, s_beach.y])
	check(s_off.y < 0.01, "no surf offshore (share %.2f)" % s_off.y)

	print("== wave mesh")
	var wave_mesh: MeshInstance3D = ocean.get_node_or_null("WaveMesh")
	check(wave_mesh != null and wave_mesh.visible, "wave mesh shown near the sea")
	check(absf(ocean.shore.sea_height_near(beach) - 51.5) < 3.0, "sea height from the sea tiles (%.1f m)" % ocean.shore.sea_height_near(beach))
	var h_off := ocean.shore.field_height_at_ecef(offshore)
	var h_beach := ocean.shore.field_height_at_ecef(beach)
	check(absf(h_off - ocean.shore.sea_height_near(offshore)) < 1.0, "field carries the tiles' sea height offshore (%.2f m, tile %.2f m)" % [h_off, ocean.shore.sea_height_near(offshore)])
	check(absf(h_beach - h_off) < 2.0, "and the nearest sea's height on the beach (%.2f m)" % h_beach)
	check(ocean.material.get_shader_parameter(&"mesh_active") == true, "tiles leave the waves near the camera to the mesh")

	print("== HAT/HOT")
	var hh = main.get_node("HatHotService")
	var r = hh.query_geodetic(37.160, -6.955, 300.0)
	check(r.valid and r.material == HatHotService.MaterialCode.water, "query over the sea gives water (material %s)" % r.material)
	check(r.valid and absf(r.hot - 51.5) < 3.0, "sea surface at ~51.5 m ellipsoidal")

	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		root.get_texture().get_image().save_png(args[0])
		print("saved ", args[0])
	print("== done, failures: ", _failures)
	quit(1 if _failures > 0 else 0)
