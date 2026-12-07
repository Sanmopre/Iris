extends SceneTree
## What draws the triangles at the Huelva start view: groups the tileset's meshes in the camera's
## frustum by kind and material, counts their triangles, and measures the GPU time with each
## group hidden. Logs every frame that blocks the main thread for more than STALL_MS.
##   godot --path project -s res://tests/profile_triangles.gd --resolution 1920x1080

const FRAMES := 120
const STALL_MS := 500.0
const VIEW := [37.252, -6.934, 380.0, 310.0, -20.0] # lat, lon, height, heading, pitch

var main: Node
var camera: Camera3D
var tileset: Node
var phase := "startup"
var _last_frame := 0
var _worst_stall := 0.0


func _initialize() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var t := Time.get_ticks_msec()
	var scene := load("res://main.tscn") as PackedScene
	var t_load := Time.get_ticks_msec()
	main = scene.instantiate()
	var t_inst := Time.get_ticks_msec()
	if "--no-clouds" in OS.get_cmdline_user_args():
		main.get_node("VolumetricClouds").free()
		print("   (clouds node removed)")
	root.add_child(main) # runs every _ready
	print("   startup: load %d ms, instantiate %d ms, add_child (_ready) %d ms" % [t_load - t, t_inst - t_load,
			Time.get_ticks_msec() - t_inst])
	camera = main.get_node("GeoCamera")
	tileset = main.get_node("CesiumGeoreference/LocalTileset")
	camera.fly_controls = false
	main.get_node("CelestialClock").set_utc("2026-12-03T12:30:00Z")
	main.get_node("DebugPanel").queue_free()
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
	process_frame.connect(_watch)
	_run.call_deferred()


## Stall detector: time between frames on the main thread.
func _watch() -> void:
	var now := Time.get_ticks_usec()
	if _last_frame == 0:
		print("   first frame after %d ms (since process start)" % (now / 1000))
	if _last_frame > 0:
		var ms := (now - _last_frame) / 1000.0
		_worst_stall = maxf(_worst_stall, ms)
		if ms > STALL_MS:
			var st: Dictionary = tileset.get_frame_stats()
			print("   STALL %.0f ms during '%s' (load %.1f ms, created %d, queue %d, tile nodes %d)" % [ms, phase,
					st.get("load_ms", 0.0), st.get("tiles_created", 0), st.get("load_queue", 0), st.get("tile_nodes", 0)])
	_last_frame = now


func _run() -> void:
	print("== triangles at the start view, %s" % str(root.size))
	camera.set_lla(VIEW[0], VIEW[1], VIEW[2])
	camera.set_view(VIEW[3], VIEW[4])
	phase = "loading tiles"
	var t0 := Time.get_ticks_msec()
	await _settle()
	print("   loaded in %.1f s, worst stall %.0f ms" % [(Time.get_ticks_msec() - t0) / 1000.0, _worst_stall])

	phase = "counting"
	var groups := _groups()
	var total := 0
	for k in groups:
		total += groups[k].triangles
	var keys := groups.keys()
	keys.sort_custom(func(a, b): return groups[a].triangles > groups[b].triangles)
	print("\n   %-46s %7s %12s %7s" % ["group (node kind / material)", "nodes", "triangles", "share"])
	for k in keys:
		var g: Dictionary = groups[k]
		print("   %-46s %7d %12d %6.1f%%" % [k, g.nodes.size(), g.triangles, 100.0 * g.triangles / maxi(total, 1)])
	print("   %-46s %7s %12d" % ["total in the frustum", "", total])

	_multimesh_breakdown()
	phase = "measuring"
	print("\n   %-46s %8s %10s %6s" % ["case", "GPU ms", "prims", "draws"])
	await _case("everything")
	for k in keys.slice(0, 1):
		for n in groups[k].nodes:
			n.visible = false
		await _case("without " + k)
		for n in groups[k].nodes:
			n.visible = true
	# Instanced models beyond a distance hidden (as a visibility range would)
	var mmis := tileset.find_children("*", "MultiMeshInstance3D", true, false)
	var cam := camera.global_position
	for limit: float in [10000.0, 5000.0, 3000.0, 2000.0]:
		var shown := 0
		for node in mmis:
			var mmi := node as MultiMeshInstance3D
			var box := mmi.global_transform * mmi.get_aabb()
			mmi.visible = box.get_center().distance_to(cam) - box.size.length() * 0.5 < limit
			shown += int(mmi.visible)
		await _case("instanced models within %.0f km (%d nodes)" % [limit / 1000.0, shown])
	for node in mmis:
		node.visible = true
	print("\n   worst main-thread stall overall: %.0f ms" % _worst_stall)
	quit()


func _settle() -> void:
	var quiet := 0
	for i in 3000:
		await process_frame
		var st: Dictionary = tileset.get_frame_stats()
		quiet = quiet + 1 if int(st.get("load_queue", 0)) == 0 and int(st.get("tiles_created", 0)) == 0 else 0
		if quiet > 60:
			break


func _case(name: String) -> void:
	for i in 10:
		await process_frame
	var gpu := 0.0
	for i in FRAMES:
		await process_frame
		gpu += RenderingServer.viewport_get_measured_render_time_gpu(root.get_viewport_rid())
	print("   %-46s %8.2f %10d %6d" % [name, gpu / FRAMES, Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
			Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)])


## Visible geometry in the frustum, grouped by node kind and material name.
func _groups() -> Dictionary:
	var planes := camera.get_frustum()
	var groups := {}
	for node in tileset.find_children("*", "GeometryInstance3D", true, false):
		var gi := node as GeometryInstance3D
		if not gi.is_visible_in_tree():
			continue
		var aabb := gi.global_transform * gi.get_aabb()
		if not _in_frustum(aabb, planes):
			continue
		var mesh: Mesh
		var instances := 1
		var kind := gi.get_class()
		if gi is MeshInstance3D:
			mesh = (gi as MeshInstance3D).mesh
		elif gi is MultiMeshInstance3D:
			var mm := (gi as MultiMeshInstance3D).multimesh
			if mm == null:
				continue
			mesh = mm.mesh
			instances = mm.visible_instance_count if mm.visible_instance_count >= 0 else mm.instance_count
		if mesh == null:
			continue
		for s in mesh.get_surface_count():
			var mat := mesh.surface_get_material(s)
			var mat_name := "(none)" if mat == null else (mat.resource_name if mat.resource_name != "" else mat.get_class())
			var key := "%s / %s" % [kind, mat_name]
			if not groups.has(key):
				groups[key] = {"nodes": {}, "triangles": 0}
			groups[key].nodes[gi] = true
			var n: int = (mesh as ArrayMesh).surface_get_array_index_len(s) if mesh is ArrayMesh else 0
			if n <= 0:
				n = (mesh as ArrayMesh).surface_get_array_len(s) if mesh is ArrayMesh else 0
			groups[key].triangles += n / 3 * instances
	for k in groups:
		groups[k].nodes = groups[k].nodes.keys()
	return groups


func _in_frustum(aabb: AABB, planes: Array[Plane]) -> bool:
	for p in planes:
		if p.distance_to(aabb.get_support(-p.normal)) > 0.0:
			return false
	return true


## The instanced models: per model, the triangles per instance, instances and distance.
func _multimesh_breakdown() -> void:
	var planes := camera.get_frustum()
	var cam := camera.global_position
	var models := {}
	for node in tileset.find_children("*", "MultiMeshInstance3D", true, false):
		var mmi := node as MultiMeshInstance3D
		if not mmi.is_visible_in_tree() or mmi.multimesh == null or mmi.multimesh.mesh == null:
			continue
		if not _in_frustum(mmi.global_transform * mmi.get_aabb(), planes):
			continue
		var mm := mmi.multimesh
		var mesh := mm.mesh as ArrayMesh
		var tris := 0
		for s in mesh.get_surface_count():
			var n := mesh.surface_get_array_index_len(s)
			tris += (n if n > 0 else mesh.surface_get_array_len(s)) / 3
		var key := "%s %d tris/inst" % [mesh.resource_name if mesh.resource_name != "" else str(mesh.get_rid().get_id() % 100000), tris]
		if not models.has(key):
			models[key] = {"tris": tris, "instances": 0, "nodes": 0, "near": 1e9, "far": 0.0, "dist_sum": 0.0}
		var m: Dictionary = models[key]
		var count := mm.visible_instance_count if mm.visible_instance_count >= 0 else mm.instance_count
		m.nodes += 1
		m.instances += count
		var step := maxi(1, count / 50)
		for i in range(0, count, step):
			var d := cam.distance_to(mmi.global_transform * mm.get_instance_transform(i).origin)
			m.near = minf(m.near, d)
			m.far = maxf(m.far, d)
			m.dist_sum += d * step
	var keys := models.keys()
	keys.sort_custom(func(a, b): return models[a].tris * models[a].instances > models[b].tris * models[b].instances)
	print("
   %-34s %8s %10s %12s %8s %8s %8s" % ["model", "nodes", "instances", "triangles", "near m", "mean m", "far m"])
	for k in keys.slice(0, 15):
		var m: Dictionary = models[k]
		print("   %-34s %8d %10d %12d %8.0f %8.0f %8.0f" % [k, m.nodes, m.instances, m.tris * m.instances, m.near,
				m.dist_sum / maxi(m.instances, 1), m.far])
