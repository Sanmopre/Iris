extends SceneTree
## Profiles the water tiles around Huelva: GPU time with the water material as it is, and with
## its reflection / refraction switched off, an opaque material instead, and the water hidden.
##   godot --path project -s res://tests/profile_water.gd --resolution 1920x1080
## (not headless: it needs the GPU). Prints a table; the window shows what is measured.

const FRAMES := 240
const VIEWS := [
	# name, lat, lon, height, heading, pitch
	["start (NW, estuary)", 37.252, -6.934, 380.0, 310.0, -20.0],
	["coast, looking out to sea", 37.20, -6.93, 300.0, 200.0, -15.0],
	["high, over the coast", 37.24, -6.93, 3000.0, 200.0, -30.0],
	["inland, sea behind", 37.30, -6.90, 380.0, 30.0, -20.0],
]

var main: Node
var camera: Node
var tileset: Node
var water: ShaderMaterial
var opaque := StandardMaterial3D.new()
var _shot := 0


func _initialize() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	opaque.albedo_color = Color(0.05, 0.17, 0.21)
	opaque.roughness = 0.1
	main = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	camera = main.get_node("GeoCamera")
	tileset = main.get_node("CesiumGeoreference/LocalTileset")
	water = tileset.water_material
	camera.fly_controls = false
	main.get_node("CelestialClock").set_utc("2026-12-03T12:30:00Z")
	var panel := main.get_node_or_null("DebugPanel")
	if panel:
		panel.queue_free()
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
	_run.call_deferred()


func _run() -> void:
	print("== water profile, %s, %s" % [str(root.size), RenderingServer.get_video_adapter_name()])
	print("water material: ssr_type %d (%d steps, %.0f m), refraction_type %d" % [water.get_shader_parameter("ssr_type"),
			water.get_shader_parameter("traced_ssr_steps"), water.get_shader_parameter("traced_ssr_far_clip"),
			water.get_shader_parameter("refraction_type")])
	for v in VIEWS:
		camera.set_lla(v[1], v[2], v[3])
		camera.set_view(v[4], v[5])
		await _settle()
		var info := _water_info()
		root.get_texture().get_image().save_png("C:/Users/molin/AppData/Local/Temp/claude/e058e6cf00d7b41d/1a92e778-509b-481f-a62f-9ea0a4e53f67/scratchpad/view_%d.png" % VIEWS.find(v))
		print("\n-- %s  (water: %d meshes, %d triangles, %.0f%% of the screen)" % [v[0], info.meshes, info.triangles,
				await _water_coverage() * 100.0])
		print("   %-34s %8s %8s %8s %7s %9s %6s" % ["case", "GPU ms", "frame ms", "p95 ms", "draws", "prims", "objs"])
		await _case("water material as is")
		water.set_shader_parameter("ssr_type", 0)
		await _case("no reflection (ssr_type None)")
		water.set_shader_parameter("refraction_type", 0)
		await _case("no reflection, no refraction")
		water.set_shader_parameter("ssr_type", 2)
		water.set_shader_parameter("refraction_type", 1)
		_override(opaque)
		await _case("opaque StandardMaterial3D")
		_override(null)
		_set_water_visible(false)
		await _case("water hidden")
		_set_water_visible(true)
		var effects: Array = main.get_node("WorldEnvironment").environment.compositor.compositor_effects
		var clouds = main.get_node("VolumetricClouds")._effect
		clouds.active = false
		await _case("(clouds off)")
		for e in effects:
			e.active = false
		await _case("(all compositor effects off)")
		for e in effects:
			e.active = true
	quit()


## Waits until the tileset has loaded everything for the view.
func _settle() -> void:
	var quiet := 0
	for i in 3000:
		await process_frame
		var st: Dictionary = tileset.get_frame_stats()
		quiet = quiet + 1 if int(st.get("load_queue", 0)) == 0 and int(st.get("tiles_created", 0)) == 0 else 0
		if quiet > 60:
			break
	for i in 30:
		await process_frame


func _case(name: String) -> void:
	for i in 20:
		await process_frame
	var gpu := 0.0
	var frames: Array[float] = []
	var last := Time.get_ticks_usec()
	for i in FRAMES:
		await process_frame
		var now := Time.get_ticks_usec()
		frames.append((now - last) / 1000.0)
		last = now
		gpu += RenderingServer.viewport_get_measured_render_time_gpu(root.get_viewport_rid())
	frames.sort()
	var avg := 0.0
	for f in frames:
		avg += f
	print("   %-34s %8.2f %8.2f %8.2f %7d %9d %6d" % [name, gpu / FRAMES, avg / frames.size(), frames[int(frames.size() * 0.95)],
			Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
			Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
			Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)])


func _water_meshes() -> Array:
	var out := []
	for node in tileset.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.mesh == null:
			continue
		for s in mi.mesh.get_surface_count():
			if mi.mesh.surface_get_material(s) == water:
				out.append([mi, s])
	return out


func _water_info() -> Dictionary:
	var meshes := {}
	var triangles := 0
	for e in _water_meshes():
		var mi: MeshInstance3D = e[0]
		if not mi.is_visible_in_tree():
			continue
		meshes[mi] = true
		var arrays := mi.mesh.surface_get_arrays(e[1])
		var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		triangles += (idx.size() if idx.size() > 0 else (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()) / 3
	return {"meshes": meshes.size(), "triangles": triangles}


## Fraction of the screen covered by water: renders it once flat red over a black scene.
func _water_coverage() -> float:
	var red := StandardMaterial3D.new()
	red.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	red.albedo_color = Color(1, 0, 0)
	_override(red)
	await process_frame
	await process_frame
	var img := root.get_texture().get_image()
	img.save_png("C:/Users/molin/AppData/Local/Temp/claude/e058e6cf00d7b41d/1a92e778-509b-481f-a62f-9ea0a4e53f67/scratchpad/red_%d.png" % _shot)
	_shot += 1
	_override(null)
	img.resize(img.get_width() / 8, img.get_height() / 8, Image.INTERPOLATE_NEAREST)
	var n := 0
	for y in img.get_height():
		for x in img.get_width():
			var c := img.get_pixel(x, y)
			if c.r > 0.6 and c.g < 0.25 and c.b < 0.25:
				n += 1
	return float(n) / (img.get_width() * img.get_height())


func _override(material: Material) -> void:
	for e in _water_meshes():
		(e[0] as MeshInstance3D).set_surface_override_material(e[1], material)


func _set_water_visible(on: bool) -> void:
	for e in _water_meshes():
		var mi: MeshInstance3D = e[0]
		if mi.mesh.get_surface_count() == 1:
			mi.set_layer_mask_value(1, on)
		else:
			mi.set_surface_override_material(e[1], null if on else _invisible())


var _invisible_material: StandardMaterial3D
func _invisible() -> StandardMaterial3D:
	if _invisible_material == null:
		_invisible_material = StandardMaterial3D.new()
		_invisible_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_invisible_material.albedo_color = Color(0, 0, 0, 0)
	return _invisible_material
