extends SceneTree
## Windowed test of the airport lights (glTF KHR_materials_emissive_strength, Cesium3DTileset.light_emission_scale
## and light_sprites):
##   godot --path project -s res://tests/test_airport_lights.gd --resolution 1280x720 [-- <screenshot dir> [lat lon height [heading [utc [pitch]]]]]
## Loads main.tscn over Madrid-Barajas at night, waits for the tiles, then checks that the airport lights have
## light materials with their emissive strength (> 1, so they reach the glow), that their group switches them, and that light_emission_scale rescales
## the materials already loaded, the lamps' and their sprites'. With a directory, saves the view at scale 1 and 3.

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
	cam.latitude = 40.496
	cam.longitude = -3.5612
	cam.height = 700.0  # ellipsoidal: ~60 m above the runway (~640 m)
	cam.heading = 0.0
	cam.pitch = -8.0
	var clock = main.get_node("CelestialClock")
	clock.start_utc = "2026-12-04T19:30:00Z"  # night in Madrid
	clock.paused = true
	main.get_node("DebugPanel").start_visible = false
	var args := OS.get_cmdline_user_args()
	if args.size() >= 4:
		cam.latitude = float(args[1])
		cam.longitude = float(args[2])
		cam.height = float(args[3])
	if args.size() >= 5:
		cam.heading = float(args[4])
	if args.size() >= 6:
		clock.start_utc = args[5]
	if args.size() >= 7:
		cam.pitch = float(args[6])
	root.add_child(main)
	var ts: Cesium3DTileset = main.get_node("CesiumGeoreference/LocalTileset")
	var start := Time.get_ticks_msec()
	var quiet := 0
	while quiet <= 60 and Time.get_ticks_msec() - start < 180000:
		await process_frame
		var st: Dictionary = ts.get_frame_stats()
		quiet = quiet + 1 if int(st.get("load_queue", 0)) == 0 and int(st.get("tiles_created", 0)) == 0 else 0
	var ls := main.get_node_or_null("LoadingScreen")
	if ls:
		ls.visible = false
	for i in 30:
		await process_frame

	print("== airport lights")
	var lights := _light_materials(ts)
	var sprites := lights.filter(func(m): return m is ShaderMaterial)
	check(lights.size() > sprites.size(), "lamp materials loaded (%d)" % (lights.size() - sprites.size()))
	check(sprites.size() > 0, "light sprite materials loaded (%d)" % sprites.size())
	print("  sprites loaded: %d (lamp surfaces: %d triangles)" % _sprite_counts(ts))
	var strengths := {}
	for m in lights:
		strengths[snappedf(m.get_meta("emissive_strength"), 0.01)] = true
	check(lights.all(func(m): return float(m.get_meta("emissive_strength")) > 1.0),
			"emissive strength from the tiles, above 1 (%s)" % [strengths.keys()])
	# The clock is at night: lamps for the day (white flashes of wind turbines) are off
	lights = lights.filter(func(m): return int(m.get_meta("light_hours", 0)) != 2)
	check(lights.all(func(m): return is_equal_approx(_energy(m), float(m.get_meta("emissive_strength")) * ts.light_emission_scale)),
			"energy = strength x light_emission_scale (%.1f)" % ts.light_emission_scale)
	ts.set_light_group_level("airport", 0.0)
	var runway := lights.filter(func(m): return str(m.get_meta("light_group", "")).begins_with("airport/"))
	check(runway.size() > 0 and runway.all(func(m): return _energy(m) == 0.0), "the group airport switches %d materials off" % runway.size())
	ts.clear_light_group_levels()
	if args.size() > 0:
		root.get_texture().get_image().save_png(args[0].path_join("lights_x1.png"))
	ts.light_emission_scale = 3.0
	check(lights.all(func(m): return is_equal_approx(_energy(m), float(m.get_meta("emissive_strength")) * 3.0)),
			"light_emission_scale = 3 rescales the loaded lights")
	if args.size() > 0:
		for i in 5:
			await process_frame
		root.get_texture().get_image().save_png(args[0].path_join("lights_x3.png"))
		print("saved ", args[0])
	print("== done, failures: ", _failures)
	quit(1 if _failures > 0 else 0)


func _sprite_counts(ts: Node) -> Array:
	var quads := 0
	var lampTris := 0
	for mi in ts.find_children("*", "MeshInstance3D", true, false):
		var mesh: Mesh = mi.mesh
		if mesh == null or not mi.is_visible_in_tree():
			continue
		for s in mesh.get_surface_count():
			var m := mesh.surface_get_material(s)
			if m and m.has_meta("emissive_strength"):
				var n: int = mesh.surface_get_arrays(s)[Mesh.ARRAY_INDEX].size()
				if m is ShaderMaterial:
					quads += n / 6
				else:
					lampTris += n / 3
	return [quads, lampTris]


func _energy(m: Material) -> float:
	return m.emission_energy_multiplier if m is StandardMaterial3D else float(m.get_shader_parameter("energy"))


## The light materials: the lamps' (StandardMaterial3D) and their sprites' (ShaderMaterial).
func _light_materials(ts: Node) -> Array[Material]:
	var out: Array[Material] = []
	var seen := {}
	for mi in ts.find_children("*", "MeshInstance3D", true, false):
		var mesh: Mesh = mi.mesh
		if mesh == null:
			continue
		for s in mesh.get_surface_count():
			var m := mesh.surface_get_material(s)
			if m and m.has_meta("emissive_strength") and not seen.has(m):
				seen[m] = true
				out.append(m)
	return out
