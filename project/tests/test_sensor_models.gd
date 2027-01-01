extends SceneTree
## The models behind the sensor pictures (docs/features/sensor-models.md): lenses and fields of view, air, what a long lens does to distances,
## the settings of every profile; with a graphics card also the video codec:
##   godot --headless --path project -s res://tests/test_sensor_models.gd
##   xvfb-run -a godot --path project -s res://tests/test_sensor_models.gd      (with the codec)

const PAGE := "../docs/features/sensor-models.md"

var failures := 0


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	print("== lenses")
	_lenses()
	print("== profiles")
	_profiles()
	print("== long lenses and entities")
	_apparent()
	if RenderingServer.get_rendering_device() != null:
		print("== codec")
		await _codec()
	print("== done, failures: ", failures)
	quit(failures)


func _lenses() -> void:
	var turret := IRProfile.from_file("res://addons/iris_ir/profiles/turret_mwir_hd.json")
	check(absf(turret.horizontal_fov() - 26.67) < 0.01, "the widest field is the first of the list (%.2f deg)" % turret.horizontal_fov())
	var narrowest := turret.vertical_fov_at(turret.max_zoom())
	check(absf(narrowest - 0.3626 * 9.0 / 16.0) < 0.002, "the largest zoom is the narrowest field (%.3f deg high)" % narrowest)
	var between := turret.vertical_fov_at(20.0)
	check(absf(between - 1.0849 * 9.0 / 16.0) < 0.005, "a zoom between two fields takes the nearest (%.3f deg high)" % between)
	check(turret.psf_sigma_px(narrowest) > 1.25 * turret.psf_sigma_px(turret.vertical_fov()),
			"diffraction softens the narrowest field: %.2f px, %.2f px in the widest" % [turret.psf_sigma_px(narrowest), turret.psf_sigma_px()])
	var drone := IRProfile.from_file("res://addons/iris_ir/profiles/lwir_uncooled_640.json")
	check(drone.vertical_fov_at(3.0) < drone.vertical_fov_at(2.0), "a profile without fields zooms continuously")


## Every key of a profile is one that something reads, and the page explains the new ones.
func _profiles() -> void:
	var page := FileAccess.get_file_as_string(ProjectSettings.globalize_path("res://").path_join(PAGE))
	var unknown := PackedStringArray()
	var names := 0
	for file in DirAccess.get_files_at("res://addons/iris_ir/profiles"):
		if file.get_extension() != "json":
			continue
		names += 1
		var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://addons/iris_ir/profiles/" + file))
		for key: String in d.get("video", {}):
			if not SensorVideo.SETTINGS.has(key):
				unknown.append("%s: video.%s" % [file, key])
		if d.has("video") and not "`%s`" % file.get_basename() in page:
			unknown.append("%s is not in %s" % [file, PAGE])
	check(unknown.is_empty(), "%d infrared profiles, their video settings are known %s" % [names, ", ".join(unknown)])
	var missing := PackedStringArray()
	for key: String in SensorVideo.SETTINGS:
		if not key in page:
			missing.append(key)
	# The shaders are read as text: an exported Iris has only those that its filter names
	var exports := FileAccess.get_file_as_string("res://export_presets.cfg")
	if exports != "":
		for module in ["iris_eo", "iris_ir", "iris_sensor"]:
			check(exports.count("addons/%s/shaders/*.comp" % module) == exports.count("include_filter="), "the shaders of %s are exported" % module)
	check(missing.is_empty(), "the page explains every setting of the video %s" % ", ".join(missing))


func _apparent() -> void:
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.make_current()
	camera.fov = 75.0
	EntityBehaviour.begin_frame(camera, 1.0, Basis.IDENTITY)
	var at := Vector3(0, 0, -2000)
	check(absf(EntityBehaviour.apparent_distance(at) - 2000.0) < 5.0, "through a usual lens things look as far as they are")
	camera.set_frustum(0.05 * 2.0 * tan(deg_to_rad(0.3)), Vector2.ZERO, 0.05, 4000.0)
	EntityBehaviour.begin_frame(camera, 1.1, Basis.IDENTITY)
	var seen := EntityBehaviour.apparent_distance(at)
	check(seen < 20.0 and seen > 8.0, "  with 0.6 degrees a car at 2 km looks as from %.0f m" % seen)
	check(absf(EntityBehaviour.nearest_viewer(at) - 2000.0) < 0.1, "  and is still 2 km away")
	camera.free()


## A picture that moves goes through the encoder at two rates.
func _codec() -> void:
	var size := Vector2i(256, 192)
	var fine := await _encode(size, 8.0)
	var coarse := await _encode(size, 0.15)
	check(fine.psnr > 34.0, "8 Mbit/s: close to what was put in (%.1f dB)" % fine.psnr)
	check(coarse.psnr < fine.psnr - 4.0 and coarse.psnr > 18.0, "0.15 Mbit/s: visibly worse (%.1f dB)" % coarse.psnr)
	check(coarse.quantiser > 2.0 * fine.quantiser, "  by a coarser quantiser (%.0f, %.0f)" % [coarse.quantiser, fine.quantiser])
	check(coarse.mbps < 0.25, "  and keeps the rate (%.2f Mbit/s)" % coarse.mbps)
	check(coarse.grid > fine.grid, "  the blocks show (%.2f, %.2f)" % [coarse.grid, fine.grid])


func _encode(size: Vector2i, mbps: float) -> Dictionary:
	var fx := IRCompositorEffect.new()
	fx._ensure_pipeline()
	var video := fx.video
	video.ensure(size)
	var format := RDTextureFormat.new()
	format.format = SensorVideo.HALF
	format.width = size.x
	format.height = size.y
	format.usage_bits = RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT
	var out := fx._own(fx._rd.texture_create(format, RDTextureView.new()))
	var noise := FastNoiseLite.new()
	noise.frequency = 0.12
	noise.fractal_octaves = 5
	var wide := noise.get_image(size.x + 64, size.y, false, false, true)
	wide.convert(Image.FORMAT_RGBAH)
	var bits := 0.0
	var frame := Image.new()
	const FRAMES := 25 # (the last one is complete)
	for i in FRAMES:
		frame = wide.get_region(Rect2i(Vector2i(i * 2, 0), size))
		fx._rd.texture_update(video.picture, 0, frame.get_data())
		var plan := video.prepare({"bitrate_mbps": mbps, "gop": 12.0}, false, true, false, 30.0, 1)
		fx._begin_passes()
		video.run(plan, out)
		fx._rd.compute_list_end()
		await process_frame
		if i >= FRAMES / 2:
			bits += fx._rd.buffer_get_data(video._state, 0, 16).decode_float(12)
	var back := Image.create_from_data(size.x, size.y, false, Image.FORMAT_RGBAH, fx._rd.texture_get_data(out, 0))
	var wrong := 0.0
	var at_edge := 0.0
	var inside := 0.0
	for y in range(0, size.y, 3):
		for x in size.x - 1:
			var got := back.get_pixel(x, y).linear_to_srgb().g
			wrong += pow(got - frame.get_pixel(x, y).g, 2.0)
			var step := absf(got - back.get_pixel(x + 1, y).linear_to_srgb().g)
			if x % 8 == 7:
				at_edge += step * 7.0
			else:
				inside += step
	wrong /= (size.x - 1) * (size.y / 3)
	return {"psnr": -10.0 * log(maxf(wrong, 1e-9)) / log(10.0), "mbps": bits / (FRAMES / 2) * 30.0 * 1e-6,
			"quantiser": fx._rd.buffer_get_data(video._state, 0, 4).decode_float(0), "grid": at_edge / maxf(inside, 1e-6)}
