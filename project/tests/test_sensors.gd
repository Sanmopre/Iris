extends SceneTree
## What the EO and the infrared cameras share (SensorCamera, SensorEffect, IrisSensorHost), without a window:
##   godot --headless --path project -s res://tests/test_sensors.gd

var failures := 0


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	print("== sensors")
	_shaders(EOCompositorEffect.new(), 20)
	_shaders(IRCompositorEffect.new(), 20)
	_hosts()
	_small_views()
	await process_frame
	print("== done, failures: ", failures)
	quit(failures)


## Every pass has its source: the version, the shared part, its own #defines and its own main().
func _shaders(effect: SensorEffect, count: int) -> void:
	var sources := effect.get_sources()
	check(sources.size() == count, "%s: %d passes" % [effect.get_script().get_global_name(), sources.size()])
	var bad := PackedStringArray()
	for name: String in sources:
		var code: String = sources[name]
		if not code.begins_with("#version 450\n") or code.count("void main()") != 1 or code.count("local_size_x") != 1 \
				or not "buffer Params" in code:
			bad.append(name)
	check(bad.is_empty(), "  each with one main(), one work group size and the shared buffers %s" % ", ".join(bad))
	check("#define DIR ivec2(1, 0)" in sources.blur_h and "#define DIR ivec2(0, 1)" in sources.blur_v, "  blur across and down")


func _hosts() -> void:
	var world := Node3D.new()
	root.add_child(world)
	var camera := Camera3D.new()
	camera.fov = 41.0
	camera.cull_mask = 7
	world.add_child(camera)
	var other := Camera3D.new()
	world.add_child(other)
	var eo := IrisEo.new()
	var ir := IrisIr.new()
	for host: IrisSensorHost in [eo, ir]:
		host.geo_camera = other
		host.verbose = false
		world.add_child(host)
	check(IrisSensorHost.in_use(self, camera) == null, "no sensor on a new camera")
	var tv := eo.set_on(camera, true)
	check(tv is EOSensor and IrisSensorHost.in_use(self, camera) == tv, "EO on: it drives the camera")
	check(camera.compositor != null, "  with its image chain")
	var thermal := ir.set_on(camera, true)
	check(IrisSensorHost.in_use(self, camera) == thermal and not tv.is_enabled(), "infrared on: EO off, by itself")
	check(IrisSensorHost.in_use(self, other) == null, "  the other camera has none")
	eo.set_on(camera, true)
	check(IrisSensorHost.in_use(self, camera) == tv and not thermal.is_enabled(), "EO on again: infrared off")
	eo.set_on(camera, false)
	check(IrisSensorHost.in_use(self, camera) == null, "off: the plain picture")
	check(camera.compositor == null and camera.environment == null and camera.attributes == null and camera.cull_mask == 7
			and is_equal_approx(camera.fov, 41.0), "  the camera as it was")

	for s: SensorCamera in [tv, thermal]:
		var stage := s.get_stage_names()[2]
		s.set_stage(stage, false)
		check(not s.get_stage(stage) and not s.get_stages()[stage], "%s: stage %s off" % [s.name, stage])
		s.set_all_stages(true)
		check(not false in s.get_stages().values(), "  all stages on")
		check(s.available_profiles().size() > 1, "  %d profiles" % s.available_profiles().size())

	# A sensor made before it is in the tree is enabled once it is
	var early := EOSensor.new()
	early.camera = camera
	early.enable()
	check(early.enabled and not early.is_enabled(), "enabled outside the tree: waits")
	world.add_child(early)
	check(early.is_enabled(), "  on once inside")
	early.free()
	check(camera.compositor == null, "  freed while on: the camera as it was")

	# The camera goes away with its sensor on
	ir.set_on(camera, true)
	camera.free()
	check(ir._sensors.is_empty() and IrisSensorHost.in_use(self, other) == null, "camera freed with its sensor on: nothing left")
	world.free()


## Small views draw simpler meshes, those through a sensor do not.
func _small_views() -> void:
	var manager := IgViewManager.new()
	manager.verbose = false
	root.add_child(manager)
	var view := IgView.new()
	view.setup_channel("inset", manager, Vector3.ZERO, {})
	manager.add_child(view)
	var window := root.get_visible_rect().size
	var full := root.mesh_lod_threshold
	view.set_slot(Rect2(Vector2.ZERO, window), true)
	check(is_equal_approx(view.viewport.mesh_lod_threshold, full), "a view that fills the window: full detail")
	view.set_slot(Rect2(Vector2.ZERO, window * 0.24), false)
	check(is_equal_approx(view.viewport.mesh_lod_threshold, full * manager.small_view_coarseness), "  as an inset: coarser meshes")
	view.sensor_kind = IgView.Sensor.EO
	view.set_slot(Rect2(Vector2.ZERO, window * 0.24), false)
	check(is_equal_approx(view.viewport.mesh_lod_threshold, full), "  through a sensor: full detail")
	view.sensor_kind = IgView.Sensor.NONE
	manager.free()
