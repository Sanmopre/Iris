extends SceneTree
## Two infrared cameras with different bands at the same time (needs a window; a software renderer is enough):
##   godot --path project -s res://tests/test_ir_bands.gd
## What a camera shows does not change when another one with another band is switched on next to it, and is the band's own.

var _failures := 0


func check(ok: bool, what: String) -> void:
	print("  ", "ok  " if ok else "FAIL", " ", what)
	if not ok:
		_failures += 1


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	if DisplayServer.get_name() == "headless":
		print("needs a window")
		quit(1)
		return
	var wall := MeshInstance3D.new()
	wall.mesh = BoxMesh.new()
	wall.mesh.size = Vector3(3.0, 3.0, 0.5)
	wall.position = Vector3(0.0, 0.0, -6.0)
	root.add_child(wall)
	var hot := MeshInstance3D.new()
	hot.mesh = SphereMesh.new()
	hot.position = Vector3(0.0, 0.0, -4.0)
	hot.set_meta(&"ir_ignore", true)
	hot.layers = IRScene.TWIN_LAYER
	var material := ShaderMaterial.new()
	material.shader = IRTwinShader.emitter()
	material.set_shader_parameter(&"temperature", 320.0)
	hot.material_override = material
	root.add_child(hot)
	var narrow := _camera("lwir_uncooled_640")
	var alone := await _picture(narrow, true)
	var wide := _camera("lwir_legacy_320")
	var together := await _picture(narrow, false)
	var other := await _picture(wide, false)
	hot.visible = false
	var behind := await _picture(narrow, false)
	var change := absf(together - alone)
	print("  hot sphere: 8-12 um alone %.4f, next to 8-14 um %.4f; the 8-14 um camera %.4f" % [alone, together, other])
	check(alone > 0.02 and alone < 0.98, "the picture is neither black nor white")
	check(alone > behind + 0.02, "something hot is brighter than the wall behind it (%.4f)" % behind)
	check(change < 0.005, "the 8-12 um camera shows the same next to an 8-14 um one")
	check(narrow.sensor.camera.cull_mask != wide.sensor.camera.cull_mask, "each camera has its own band")
	print("%s: %d failure(s)" % ["PASSED" if _failures == 0 else "FAILED", _failures])
	quit(1 if _failures > 0 else 0)


func _camera(profile: String) -> Dictionary:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(160, 128)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var camera := Camera3D.new()
	viewport.add_child(camera)
	var sensor := IRSensor.new()
	sensor.camera = camera
	root.add_child(sensor)
	sensor.load_profile(profile)
	for stage in ["noise", "fixed_pattern", "drift", "column_noise", "defects", "agc", "dde", "nuc", "frame_rate", "lag"]:
		sensor.set_stage(stage, false)
	sensor.gain_mode = 1
	sensor.manual_gain = 2.0
	sensor.manual_level = 0.35
	sensor.enable()
	return {sensor = sensor, viewport = viewport}


## The mean brightness of the middle of the picture.
func _picture(c: Dictionary, first: bool) -> float:
	for i in 40 if first else 12:
		await process_frame
	var image: Image = c.viewport.get_texture().get_image()
	var centre := image.get_size() / 2
	var sum := 0.0
	for x in range(-4, 5):
		for y in range(-4, 5):
			sum += image.get_pixel(centre.x + x, centre.y + y).get_luminance()
	return sum / 81.0
