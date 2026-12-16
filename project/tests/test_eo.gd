extends SceneTree
## Test of the EO camera simulation (addons/iris_eo: EOSensor, EOCompositorEffect, EOProfile) and its Iris glue
## (IrisEo, IrisEoSen):
##   godot --headless --path project -s res://tests/test_eo.gd                    (CI: API, no GPU)
##   godot --path project -s res://tests/test_eo.gd --resolution 1920x1080 -- [shots=<dir>] [iris [utc=<time>]]   (GPU)
## Headless: profiles (files, JSON round trip, unknown keys), optics (FOV = 2 atan(s / 2f), zoom limits, very narrow
## fields of view), stages, enable / disable restoring every camera and viewport setting, 1000 toggles without
## leaking objects, several cameras with their own sensor, IrisEo on main.tscn (F7, thermal / EO exclusion,
## wheel zoom = focal length, a host's iris.ElectroOpticSensor applied by IrisEoSen).
## Windowed, with a GPU: the image with EO off is the image of a camera that never had it; EO changes it; 1000
## toggles (one per frame) without leaking objects or video memory; sun glare (visibility in view, behind the tower,
## AGC darker with the sun in view); narrow zoom keeps detail; GPU time at the window's resolution for each profile
## (vsync off); with `iris`, the same on Iris' own scene (main.tscn with its tileset).

const SensorScript := preload("res://addons/iris_eo/eo_sensor.gd")
const ProfileScript := preload("res://addons/iris_eo/eo_profile.gd")

var _failures := 0
var _shots := ""
var _options := {}


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  ", "ok  " if ok else "FAIL", " ", what)
	if not ok:
		_failures += 1


func frames(n: int) -> void:
	for i in n:
		await process_frame


## At least `t` seconds and 3 frames (the AGC and the sun visibility smoothing are timed in seconds).
func seconds(t: float) -> void:
	var end := Time.get_ticks_msec() + int(t * 1000.0)
	var n := 0
	while Time.get_ticks_msec() < end or n < 3:
		await process_frame
		n += 1


func run() -> void:
	for arg in OS.get_cmdline_user_args():
		var parts := arg.split("=", true, 1)
		_options[parts[0]] = parts[1] if parts.size() > 1 else ""
	_shots = _options.get("shots", "")
	if _shots != "":
		DirAccess.make_dir_recursive_absolute(_shots)
	var gpu := RenderingServer.get_rendering_device() != null

	if not _options.has("skip_profiles"):
		await test_profiles()
	if not _options.has("skip_api"):
		await test_api()
	if not _options.has("skip_iris"):
		await test_iris()
	if gpu:
		await test_images()
		if _options.has("iris"):
			await test_iris_images()
	else:
		print("== no GPU (headless): image tests skipped")

	print("== %s" % ("all passed" if _failures == 0 else "%d failures" % _failures))
	quit(1 if _failures > 0 else 0)


# --- Profiles ---------------------------------------------------------------------------------------------

func test_profiles() -> void:
	print("== profiles")
	var found: Dictionary = ProfileScript.scan(PackedStringArray(["res://addons/iris_eo/profiles"]))
	check(found.has("Generic HD daylight EO (colour)"), "HD daylight colour profile found")
	check(found.has("Generic long-range EO (mono, narrow FOV)"), "long-range mono profile found")
	for profile_name in found:
		var p = ProfileScript.load_file(found[profile_name])
		check(p != null and p.profile_name == profile_name, "%s loads" % profile_name)
	var hd = ProfileScript.load_file(found["Generic HD daylight EO (colour)"])
	var lr = ProfileScript.load_file(found["Generic long-range EO (mono, narrow FOV)"])
	check(not hd.mono and hd.bayer, "HD: colour with a Bayer filter")
	check(lr.mono and lr.focal_length_max_mm >= 1000.0, "long range: mono, long lens")

	# JSON round trip
	var path := OS.get_user_data_dir().path_join("eo_test_profile.json")
	hd.description = "round trip"
	var ghosts: Array[Dictionary] = [{"position": -0.5, "size": 0.1, "intensity": 0.001, "tint": [1.0, 0.5, 0.2]}]
	hd.ghosts = ghosts
	check(hd.save_json(path) == OK, "profile saved as JSON")
	var back = ProfileScript.load_file(path)
	check(back != null and back.to_dict() == hd.to_dict(), "JSON round trip keeps every value")
	DirAccess.remove_absolute(path)

	# Unknown keys are reported, nested sections accepted
	var p = ProfileScript.new()
	var warnings: PackedStringArray = p.apply_dict({"name": "x", "sensor": {"sensor_width_px": 640}, "no_such_key": 1})
	check(p.profile_name == "x" and p.sensor_width_px == 640, "nested sections and 'name' applied")
	check(warnings.size() == 1 and warnings[0].contains("no_such_key"), "unknown key reported")

	# Optics: FOV = 2 atan(s / 2f)
	var s: Vector2 = lr.sensor_size_mm()
	var f := 500.0
	var fov: Vector2 = lr.fov_deg(f)
	check(is_equal_approx(fov.x, rad_to_deg(2.0 * atan(s.x / (2.0 * f)))), "horizontal FOV = 2 atan(w / 2f)")
	check(is_equal_approx(fov.y, rad_to_deg(2.0 * atan(s.y / (2.0 * f)))), "vertical FOV = 2 atan(h / 2f)")
	check(absf(lr.focal_for_hfov(fov.x) - f) < 1e-3, "focal length from a horizontal FOV")


# --- API (no GPU needed) ----------------------------------------------------------------------------------

func _scene() -> Node3D:
	var scene: Node3D = load("res://tests/eo_test_scene.gd").new()
	root.add_child(scene)
	return scene


func test_api() -> void:
	print("== sensor API")
	var scene := await _make_scene()
	var cam: Camera3D = scene.camera
	var vp := cam.get_viewport()
	var env_before := cam.environment
	var attrs_before := cam.attributes
	var comp_before := cam.compositor
	var fov_before := cam.fov
	var aspect_before := cam.keep_aspect
	var proj_before := cam.projection
	var mode_before := vp.scaling_3d_mode
	var scale_before := vp.scaling_3d_scale
	var taa_before := vp.use_taa

	var s = SensorScript.new()
	s.camera = cam
	scene.add_child(s)
	await frames(2)
	check(not s.is_enabled(), "off when added")
	check(not s.effect.enabled, "effect disabled when off")
	check(s.profile != null, "a profile is loaded by default")
	check(s.available_profiles().size() >= 2, "profiles listed: %s" % ", ".join(s.available_profiles()))

	s.enabled = true
	await frames(2)
	check(s.is_enabled() and s.effect.enabled, "enabled")
	check(cam.compositor != comp_before and cam.compositor.compositor_effects.has(s.effect), "EO effect on the camera's compositor")
	check(cam.environment != null and cam.environment.tonemap_mode == Environment.TONE_MAPPER_LINEAR, "linear tonemap while on")
	check(not cam.environment.glow_enabled, "Godot's glow off while on (the EO bloom replaces it)")
	check(cam.attributes is CameraAttributesPractical and not cam.attributes.auto_exposure_enabled, "no engine auto exposure while on")
	var v: float = s.profile.fov_deg(s.focal_length_mm).y
	var proj := cam.get_camera_projection()
	check(absf(rad_to_deg(2.0 * atan(1.0 / proj.y.y)) - v) < 1e-3, "vertical FOV from the focal length (%.3f deg)" % v)
	check(not vp.use_taa and vp.scaling_3d_mode != Viewport.SCALING_3D_MODE_FSR2, "no temporal upscaling while on")

	# Zoom limits and very narrow fields of view
	var r: Vector2 = s.focal_length_range()
	s.focal_length_mm = r.y * 10.0
	check(is_equal_approx(s.focal_length_mm, r.y), "focal length clamped to the longest")
	s.focal_length_mm = 0.0
	check(is_equal_approx(s.focal_length_mm, r.x), "focal length clamped to the shortest")
	s.load_profile("Generic long-range EO (mono, narrow FOV)")
	s.focal_length_mm = s.focal_length_range().y
	await frames(2)
	proj = cam.get_camera_projection()
	var narrow := rad_to_deg(2.0 * atan(1.0 / proj.y.y))
	check(narrow < 0.3 and absf(narrow - s.get_fov_deg().y) < 1e-3, "%.3f degree field of view (below Camera3D.fov's 1 degree)" % narrow)
	s.set_horizontal_fov_deg(2.0)
	check(absf(s.get_fov_deg().x - 2.0) < 1e-3, "horizontal FOV set directly")

	# Profiles switched at run time
	check(s.load_profile("Generic HD daylight EO (colour)") and s.profile.profile_name == "Generic HD daylight EO (colour)", "profile switched by name")
	check(not s.load_profile("no such profile"), "unknown profile refused")
	check(s.profile.profile_name == "Generic HD daylight EO (colour)", "profile kept after a refused one")

	# Stages
	check(s.get_stages().size() == SensorScript.STAGES.size(), "%d stages" % SensorScript.STAGES.size())
	var all: int = s.stage_bits()
	s.set_stage("bloom", false)
	check(s.stage_bits() == all & ~(1 << SensorScript.STAGES.find("bloom")), "one stage off clears its bit only")
	s.set_all_stages(false)
	check(s.stage_bits() == 0, "every stage off")
	s.set_all_stages(true)
	check(not s.set_stage("no_such_stage", true), "unknown stage refused")
	s.load_profile("Generic long-range EO (mono, narrow FOV)")
	check(s.stage_bits() & (1 << SensorScript.STAGES.find("bayer")) == 0, "no Bayer stage on a mono profile")
	s.load_profile("Generic HD daylight EO (colour)")

	# Disable restores everything
	s.enabled = false
	await frames(1)
	check(not s.effect.enabled, "effect disabled")
	check(cam.environment == env_before, "environment restored")
	check(cam.attributes == attrs_before, "camera attributes restored")
	check(cam.compositor == comp_before, "compositor restored")
	check(is_equal_approx(cam.fov, fov_before) and cam.keep_aspect == aspect_before and cam.projection == proj_before, "FOV and projection restored")
	check(vp.scaling_3d_mode == mode_before and is_equal_approx(vp.scaling_3d_scale, scale_before) and vp.use_taa == taa_before, "viewport scaling restored")

	# 1000 toggles: no objects or resources left behind (after a warm-up: caches fill on the first toggles)
	for i in 100:
		s.toggle()
		await process_frame
	# Two rounds of 1000: whatever the engine keeps from the first (caches), the second must not add to it
	# Rounds of 1000 toggles (20 frames each) until one adds no objects or resources (with a GPU, Godot's
	# RenderingDevice grows a small pool of staging buffers for the status readbacks during the first rounds)
	var deltas := []
	var per := 0.0
	var steady := false
	while deltas.size() < 6 and not steady:
		await frames(2)
		var objects := Performance.get_monitor(Performance.OBJECT_COUNT)
		var resources := Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT)
		var t0 := Time.get_ticks_usec()
		for i in 1000:
			s.toggle()
			if i % 50 == 0:
				await process_frame
		per = (Time.get_ticks_usec() - t0) / 1000.0
		await frames(2)
		var d := Vector2i(Performance.get_monitor(Performance.OBJECT_COUNT) - objects,
				Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT) - resources)
		deltas.append("%+d/%+d" % [d.x, d.y])
		steady = d.x <= 0 and d.y <= 0
	check(not s.is_enabled(), "off after an even number of toggles")
	check(steady, "%d000 toggles: objects/resources per round of 1000 %s, then none" % [deltas.size(), deltas])
	check(per < 2000.0, "a toggle takes %.0f us" % per)
	check(cam.environment == env_before and cam.compositor == comp_before and is_equal_approx(cam.fov, fov_before), "settings restored after the toggles")

	# A second camera with its own sensor
	var cam2 := Camera3D.new()
	cam2.fov = 30.0
	scene.add_child(cam2)
	var s2 = SensorScript.new()
	cam2.add_child(s2) # the parent camera is used
	s2.load_profile("Generic long-range EO (mono, narrow FOV)")
	s.enabled = true
	s2.enabled = true
	await frames(2)
	check(s2.camera == cam2 and s2.is_enabled() and cam2.compositor.compositor_effects.has(s2.effect), "second camera: own sensor")
	check(s.effect != s2.effect and s.profile.profile_name != s2.profile.profile_name, "two sensors, two effects, two profiles")
	s2.enabled = false
	check(s.is_enabled() and is_equal_approx(cam2.fov, 30.0), "turning one off leaves the other")
	# Freed while on: the camera gets its settings back
	s.queue_free()
	await frames(2)
	check(cam.compositor == comp_before and cam.environment == env_before, "freed while on: camera restored")
	scene.queue_free()
	await frames(2)


func _make_scene() -> Node3D:
	var scene := _scene()
	await frames(2)
	return scene


# --- Iris glue ----------------------------------------------------------------------------------------------

func test_iris() -> void:
	print("== Iris (main.tscn: IrisEo)")
	check(IrisEo.available(), "module found")
	var main: Node = load("res://main.tscn").instantiate()
	main.get_node("DebugPanel").start_visible = false
	root.add_child(main)
	await frames(5)
	var eo := IrisEo.find(self)
	check(eo != null, "IrisEo in main.tscn")
	if eo == null:
		main.queue_free()
		return
	var cam: Camera3D = main.get_node("GeoCamera")
	var fov_before := cam.fov
	var zoom_before: float = cam.zoom
	var max_zoom_before: float = cam.max_zoom
	_press(eo.toggle_key)
	await frames(3)
	check(eo.is_eo(cam), "F7: EO on the free-fly camera")
	var s: Node = eo.sensor_for(cam, false)
	var exposure: float = main.get_node("Atmosphere").exposure
	check(absf(s.scene_luminance_scale - 1.0 / (PI * exposure)) < 1e-3 * s.scene_luminance_scale, "scene luminance scale from Iris' pre-exposure")
	check(s.sun_light == main.get_node("Sun"), "Iris' sun light")
	check(is_equal_approx(s.visibility_km, eo.default_visibility_km), "Iris' default visibility kept over the profile's (%.0f km)" % s.visibility_km)
	var r: Vector2 = s.focal_length_range()
	check(is_equal_approx(cam.max_zoom, r.y / r.x), "wheel zoom range = the lens' (%.1fx)" % (r.y / r.x))
	cam.set_zoom(4.0, true)
	await frames(2)
	check(absf(s.focal_length_mm - 4.0 * r.x) < 1e-3, "wheel zoom 4x -> focal length %.1f mm" % s.focal_length_mm)
	s.focal_length_mm = 2.0 * r.x
	await frames(2)
	check(absf(cam.zoom - 2.0) < 1e-3, "focal length set elsewhere -> the zoom follows")
	s.load_profile("Generic long-range EO (mono, narrow FOV)")
	s.focal_length_mm = 3.0 * s.focal_length_range().x # in the same frame as the profile change
	await frames(2)
	check(absf(s.focal_length_mm - 3.0 * s.focal_length_range().x) < 1e-3 and absf(cam.zoom - 3.0) < 1e-3,
			"profile and focal length set in the same frame: both kept (zoom %.2f)" % cam.zoom)
	s.load_profile("Generic HD daylight EO (colour)")

	# Thermal and EO exclude each other
	var infrared: Infrared = main.get_node("Infrared")
	infrared.make_thermal(cam)
	await frames(2)
	check(infrared.is_thermal(cam) and not eo.is_eo(cam), "thermal on: EO off")
	eo.set_eo(cam, true)
	await frames(2)
	check(eo.is_eo(cam) and not infrared.is_thermal(cam), "EO on: thermal off")

	# Sen: a host's iris.ElectroOpticSensor applied to the camera (IrisEoSen), and its feedback
	s.load_profile("Generic long-range EO (mono, narrow FOV)") # a lens that reaches 1 degree
	var host := _SensorStub.new()
	host.values = {"focalLengthMm": 0.0, "horizontalFovDeg": 1.0, "stages": {"bloom": false, "noise": false},
			"gainMode": 1, "manualGainDb": 12.0}
	IrisEoSen.apply(s, host, false)
	check(absf(s.get_fov_deg().x - 1.0) < 1e-3, "host sets the horizontal FOV")
	check(not s.stage_bloom and not s.stage_noise and s.stage_haze and s.stage_geometry, "host sets stages (the others on)")
	check(s.gain_mode == 1 and is_equal_approx(s.manual_gain_db, 12.0), "host sets manual gain")
	host.values.focalLengthMm = 1.0e6
	IrisEoSen.apply(s, host, true)
	check(is_equal_approx(s.focal_length_mm, s.focal_length_range().y) and not s.stage_geometry,
			"focal length clamped to the lens; the view's fov set: geometry stage off")
	host.values = {}
	IrisEoSen.apply(s, host, false)
	check(is_equal_approx(s.focal_length_mm, s.focal_length_range().x) and s.stage_bloom and s.gain_mode == 0,
			"nothing set: shortest focal length, every stage, automatic gain")
	await frames(40)
	var fb := IrisEoSen.feedback(s)
	check(fb.focalLengthMaxMm > fb.focalLengthMinMm and fb.status.has("gainDb"), "feedback: lens range and status")

	_press(eo.toggle_key)
	await frames(3)
	check(not eo.is_eo(cam), "F7 again: plain camera")
	check(is_equal_approx(cam.max_zoom, max_zoom_before), "GeoCamera zoom range restored")
	check(absf(cam.zoom - zoom_before) < 1e-3 and absf(cam.fov - fov_before) < 1e-3, "GeoCamera zoom and FOV restored")
	main.queue_free()
	await frames(3)


func _press(keycode: int) -> void:
	var event := InputEventKey.new()
	event.keycode = keycode as Key
	event.physical_keycode = keycode as Key
	event.pressed = true
	Input.parse_input_event(event)
	var release := event.duplicate() as InputEventKey
	release.pressed = false
	Input.parse_input_event(release)


# --- Images (GPU) ---------------------------------------------------------------------------------------------

func _grab() -> Image:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	img.convert(Image.FORMAT_RGB8)
	return img


func _save(img: Image, shot_name: String) -> void:
	if _shots != "":
		img.save_png(_shots.path_join(shot_name + ".png"))


## Mean absolute difference (0..255) and largest one over the channels.
static func _diff(a: Image, b: Image) -> Vector2:
	var da := a.get_data()
	var db := b.get_data()
	if da.size() != db.size():
		return Vector2(255, 255)
	var total := 0
	var biggest := 0
	for i in range(0, da.size(), 7): # a sample of the bytes is enough
		var d := absi(da[i] - db[i])
		total += d
		biggest = maxi(biggest, d)
	return Vector2(float(total) / (da.size() / 7.0), biggest)


## Standard deviation of the luminance (0..255) of the centre of the image.
static func _contrast(img: Image) -> float:
	var w := img.get_width()
	var h := img.get_height()
	var sum := 0.0
	var sum2 := 0.0
	var n := 0
	for y in range(h / 4, h * 3 / 4, 4):
		for x in range(w / 4, w * 3 / 4, 4):
			var l := img.get_pixel(x, y).get_luminance() * 255.0
			sum += l
			sum2 += l * l
			n += 1
	var mean := sum / n
	return sqrt(maxf(sum2 / n - mean * mean, 0.0))


func test_images() -> void:
	print("== images (%s)" % root.get_visible_rect().size)
	# GPU at full clock for the timings: no vsync and no frame cap (main.tscn's configuration sets one)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	var scene: Node3D = _scene()
	scene.set_sun(40.0, 20.0)
	scene.look(0.0, 2.0)
	# Deterministic image for the comparison: no temporal upscaler or anti-aliasing
	var vp := root.get_viewport()
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	vp.scaling_3d_scale = 1.0
	vp.use_taa = false
	await frames(30)
	var never := await _grab()
	_save(never, "off_never")

	var s = SensorScript.new()
	s.camera = scene.camera
	scene.add_child(s)
	s.enabled = true
	await frames(60)
	var on := await _grab()
	_save(on, "on")
	var d := _diff(never, on)
	check(d.x > 5.0, "EO changes the image (mean difference %.1f)" % d.x)
	s.enabled = false
	await frames(10)
	var off := await _grab()
	_save(off, "off_after")
	d = _diff(never, off)
	check(d.y == 0.0, "EO off: same image as a camera that never had it (mean %.3f, max %d)" % [d.x, d.y])

	# Toggles, one per frame, in rounds of 1000: the object count must stop growing (Godot's RenderingDevice keeps a
	# small pool of staging buffers for the status readbacks: it grows during the first rounds, then stays), and
	# video memory must not change (the images are made once).
	var vram := Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) + Performance.get_monitor(Performance.RENDER_BUFFER_MEM_USED)
	var worst := 0.0
	var deltas := []
	var steady := false
	while deltas.size() < 6 and not steady:
		var objects := Performance.get_monitor(Performance.OBJECT_COUNT)
		var last := Time.get_ticks_usec()
		for i in 1000:
			s.toggle()
			await process_frame
			var now := Time.get_ticks_usec()
			if i > 10:
				worst = maxf(worst, (now - last) / 1000.0)
			last = now
		await frames(5)
		deltas.append(int(Performance.get_monitor(Performance.OBJECT_COUNT) - objects))
		steady = deltas.back() <= 0
	var d_vram := Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) + Performance.get_monitor(Performance.RENDER_BUFFER_MEM_USED) - vram
	var idle := Performance.get_monitor(Performance.OBJECT_COUNT)
	await frames(1000)
	var d_idle := int(Performance.get_monitor(Performance.OBJECT_COUNT) - idle)
	check(steady, "%d000 toggles (one per frame): objects per round of 1000 %s, then none (1000 idle frames %+d)" % [
			deltas.size(), deltas, d_idle])
	check(absf(d_vram) < 1024 * 1024, "%d000 toggles: %+.1f MB video memory" % [deltas.size(), d_vram / 1048576.0])
	check(worst < 100.0, "slowest frame while toggling: %.1f ms" % worst)
	off = await _grab()
	check(_diff(never, off).y == 0.0, "after the toggles: same image as never")

	# Sun glare
	s.enabled = true
	scene.set_sun(0.0, 6.0)
	scene.look(0.0, 3.0)
	await seconds(3.0)
	var st: Dictionary = s.get_status()
	var level_sun: float = st.exposure_time_s * pow(10.0, st.gain_db / 20.0)
	check(st.sun_visibility > 0.9, "sun in view: visibility %.2f" % st.sun_visibility)
	_save(await _grab(), "sun_in")
	scene.look(180.0, 3.0)
	await seconds(3.0)
	st = s.get_status()
	var level_away: float = st.exposure_time_s * pow(10.0, st.gain_db / 20.0)
	check(level_sun < level_away * 0.8, "AGC: less exposure with the sun in view (x%.2f)" % (level_sun / maxf(level_away, 1e-9)))
	var tower: Vector3 = scene.tower.global_position
	var to_tower: Vector3 = tower - scene.camera.global_position
	var az := rad_to_deg(atan2(to_tower.x, -to_tower.z))
	scene.set_sun(az, 4.0)
	scene.look(az, 4.0)
	await seconds(1.5)
	st = s.get_status()
	check(st.sun_visibility < 0.1, "sun behind the tower: visibility %.2f" % st.sun_visibility)
	_save(await _grab(), "sun_behind_tower")

	# Narrow zoom on the target 3 km away
	scene.set_sun(40.0, 30.0)
	s.load_profile("Generic long-range EO (mono, narrow FOV)")
	s.focal_length_mm = s.focal_length_range().y
	scene.look_at_point(scene.target.global_position + Vector3(0, 2, 0))
	await seconds(2.0)
	var zoomed := await _grab()
	_save(zoomed, "zoom_max")
	check(_contrast(zoomed) > 3.0, "%.2f deg FOV: the target is seen (contrast %.1f)" % [s.get_fov_deg().y, _contrast(zoomed)])

	# GPU time per profile at this resolution
	scene.set_sun(20.0, 8.0)
	scene.look(0.0, 3.0)
	for profile_name in s.available_profiles():
		s.load_profile(profile_name)
		await seconds(1.0)
		var total := 0.0
		for i in 120:
			await process_frame
			total += float(s.get_status().gpu_ms)
		var ms := total / 120.0
		print("  GPU time %-42s %.2f ms" % [profile_name, ms])
		check(ms > 0.0 and ms < 3.0, "%s: %.2f ms per frame (budget 3)" % [profile_name, ms])
	s.enabled = false
	scene.queue_free()
	await frames(3)


func test_iris_images() -> void:
	print("== Iris scene (main.tscn)")
	var main: Node = load("res://main.tscn").instantiate()
	main.get_node("DebugPanel").start_visible = false
	var clock = main.get_node("CelestialClock")
	clock.start_utc = _options.get("utc", "2026-06-15T09:00:00Z") # morning in Spain, the sun to the east
	clock.paused = true
	root.add_child(main)
	var ts: Node = main.get_node("CesiumGeoreference/LocalTileset")
	var start := Time.get_ticks_msec()
	var quiet := 0
	while quiet <= 60 and Time.get_ticks_msec() - start < 120000:
		await process_frame
		var stats: Dictionary = ts.call(&"get_frame_stats")
		quiet = quiet + 1 if int(stats.get("load_queue", 0)) == 0 and int(stats.get("tiles_created", 0)) == 0 else 0
	var ls := main.get_node_or_null("LoadingScreen")
	if ls:
		ls.visible = false
	await frames(30)
	var eo := IrisEo.find(self)
	var cam: Camera3D = main.get_node("GeoCamera")
	var before := await _grab()
	_save(before, "iris_off")
	eo.set_eo(cam, true)
	await seconds(3.0)
	var on := await _grab()
	_save(on, "iris_eo")
	var s: Node = eo.sensor_for(cam, false)
	var st: Dictionary = s.get_status()
	check(_diff(before, on).x > 3.0, "Iris: EO changes the image")
	check(float(st.gpu_ms) > 0.0, "Iris: EO runs (%.2f ms, level %.2f, 1/%d s %+.1f dB)" % [st.gpu_ms, st.mean_level,
			roundi(1.0 / maxf(st.exposure_time_s, 1e-6)), st.gain_db])
	check(float(st.mean_level) > 0.15 and float(st.mean_level) < 0.7, "Iris: AGC finds a usable level (%.2f)" % st.mean_level)
	eo.set_eo(cam, false)
	await frames(10)
	_save(await _grab(), "iris_off_after")
	main.queue_free()
	await frames(3)


## A host's iris.ElectroOpticSensor as IrisEoSen reads it (get_property).
class _SensorStub extends RefCounted:
	var values := {}

	func get_property(property: StringName) -> Variant:
		return values.get(String(property))
