extends SceneTree
## Screenshots of the EO camera in the procedural test scene (EOTestScene), for looking at and tuning profiles:
##   godot --path project -s res://tests/probe_eo.gd --resolution 1920x1080 -- <dir> [shot ...] [profile=<name>]
## Shots: off, eo, sun_in, sun_behind_tower, sun_near, zoom, glint, night, stages (every stage alone). Without
## names: all of them.

var _scene: EOTestScene
var _sensor: EOSensor
var _dir := ""
var _profile_passes := false


func _initialize() -> void:
	run.call_deferred()


func frames(n: int) -> void:
	for i in n:
		await process_frame


func shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	img.save_png(_dir.path_join(name + ".png"))
	var s := _sensor.get_status()
	print("%-22s gain %5.1f dB  shutter 1/%-6d sun %.2f  level %.2f  gpu %.2f ms" % [name, s.gain_db,
		roundi(1.0 / maxf(s.exposure_time_s, 1e-6)), s.sun_visibility, s.mean_level, s.gpu_ms])
	var passes: Dictionary = _sensor.effect.get_status().get("passes", {})
	if not passes.is_empty():
		var parts := []
		for k in passes:
			parts.append("%s %.3f" % [k, passes[k]])
		print("    passes: ", ", ".join(parts))


func run() -> void:
	var args := OS.get_cmdline_user_args()
	_dir = args[0] if not args.is_empty() else "user://probe_eo"
	DirAccess.make_dir_recursive_absolute(_dir)
	var wanted := []
	var profile := ""
	for a in args.slice(1):
		if a.begins_with("profile="):
			profile = a.substr(8)
		elif a == "passes":
			_profile_passes = true
		else:
			wanted.append(a)
	_scene = EOTestScene.new()
	root.add_child(_scene)
	_sensor = EOSensor.new()
	_sensor.camera = _scene.camera
	_scene.add_child(_sensor)
	_sensor.effect.profile_passes = _profile_passes
	if profile != "":
		_sensor.load_profile(profile)
	print("profiles: ", _sensor.available_profiles(), "  using ", _sensor.profile_name)
	await frames(30)
	var all := wanted.is_empty()

	if all or "off" in wanted:
		_scene.look(0, 0)
		await frames(10)
		await shot("off")
	if all or "eo" in wanted:
		_sensor.enable()
		_scene.set_sun(150, 35)
		_scene.look(0, 0)
		await frames(90)
		await shot("eo")
	_sensor.enable()
	if all or "sun_near" in wanted:
		_scene.set_sun(40, 12)
		_scene.look(0, 2)
		await frames(90)
		await shot("sun_near")
	if all or "sun_in" in wanted:
		_scene.set_sun(12, 10)
		_scene.look(0, 4)
		await frames(90)
		await shot("sun_in")
	if all or "sun_behind_tower" in wanted:
		var to_tower := (_scene.tower.global_position + Vector3(0, 120, 0) - _scene.camera.global_position).normalized()
		var az := rad_to_deg(atan2(to_tower.x, -to_tower.z))
		var el := rad_to_deg(asin(to_tower.y))
		_scene.set_sun(az, el)
		_scene.look(az + 6, el - 2)
		await frames(90)
		await shot("sun_behind_tower")
	if all or "glint" in wanted:
		_scene.set_sun(15, 8)
		_scene.look(10, -2.5)
		_sensor.set_zoom(4.0)
		await frames(90)
		await shot("glint")
		_sensor.set_zoom(1.0)
	if all or "zoom" in wanted:
		_scene.set_sun(150, 35)
		_scene.look_at_point(_scene.target.global_position + Vector3(0, 2, 0))
		var r := _sensor.focal_length_range()
		_sensor.focal_length_mm = r.y
		await frames(90)
		await shot("zoom")
		_sensor.set_all_stages(false)
		_sensor.set_stage("geometry", true)
		await frames(30)
		await shot("zoom_geometry_only")
		_sensor.set_all_stages(true)
		_sensor.focal_length_mm = r.x
	if all or "night" in wanted:
		_scene.set_sun(150, -2)
		_scene.sun.light_energy = 0.02
		_scene.look(0, 0)
		await frames(120)
		await shot("night")
		_scene.sun.light_energy = 1.0
	if all or "stages" in wanted:
		_scene.set_sun(25, 12)
		_scene.look(0, 3)
		for s in EOSensor.STAGES:
			_sensor.set_all_stages(false)
			_sensor.set_stage("exposure", true)
			_sensor.set_stage("geometry", true)
			_sensor.set_stage(s, true)
			await frames(40)
			await shot("stage_" + s)
		_sensor.set_all_stages(true)
	print("done")
	quit()
