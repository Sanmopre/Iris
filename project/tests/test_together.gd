extends "res://tests/test_hat_hot.gd"
## Headless checks of things that work alone and used to fail together: infrared and line of sight while the floating origin
## moves (every 2 km a host's view travels), models that load late, infrared switched off and on, time that runs slower,
## a bridge over a road.
##   godot --headless --path project -s res://tests/test_together.gd


## What IrisIr asks of the IR module's scene, written down.
class SceneStub extends IRScene:
	var offsets := {}

	func _init() -> void:
		add_to_group(&"iris_ir_scene")

	func _ready() -> void:
		pass

	func _process(_delta: float) -> void:
		pass

	func set_temperature_offset(node: Node, kelvin: float) -> void:
		offsets[node] = kelvin

	func refresh(_node: Node) -> void:
		pass


func run() -> void:
	print("== features together")
	var world := Node3D.new()
	root.add_child(world)
	georef = CesiumGeoreference.new()
	world.add_child(georef)
	georef.set_origin_lla(LAT, LON, 0.0)
	service = HatHotService.new()
	service.georeference = georef
	world.add_child(service)
	await _infrared(world)
	_boxes(world)
	await _infrared_off(world)
	await _bridge(world)
	await _slow_time()
	_names()
	world.free()
	print("== done, failures: ", failures)
	quit(failures)


func _infrared(world: Node3D) -> void:
	var scene := SceneStub.new()
	world.add_child(scene)
	var manager := BaseEntityManager.new()
	var ir := IrisIr.new()
	ir.entity_manager = manager
	ir.georeference = georef
	ir.geo_camera = Camera3D.new()
	ir.verbose = false
	world.add_child(ir.geo_camera)
	world.add_child(ir)
	ir.set_process(false)
	var jet := _entity(world, 1, "jet", Vector3.ONE * 40.0)
	jet.lineage = PackedStringArray(["rpr.Aircraft"])
	ir.add_signature(jet)
	ir._update_heating()
	var warm: float = ir.signatures["rpr.Aircraft"].warm
	await _pass(0.2)
	ir._update_heating()
	check(near(scene.offsets[jet.visual], warm, 0.01), "parked aircraft: only the engines warm it (%.1f K)" % scene.offsets[jet.visual])
	await _pass(0.2)
	georef.set_origin_lla(LAT + 0.018, LON, 0.0) # 2 km
	ir._update_heating()
	check(near(scene.offsets[jet.visual], warm, 0.01), "  the same after the origin moved 2 km (%.1f K)" % scene.offsets[jet.visual])
	# 300 m/s: 0.85 v^2 / (2 cp) = 38 K
	var from := IrisTime.steady()
	ir._speed[jet][1] = from
	await _pass(0.2)
	jet.ecef = CesiumGeoreference.lla_to_ecef(LAT, LON, 650.0 + 300.0 * (IrisTime.steady() - from))
	ir._update_heating()
	check(near(scene.offsets[jet.visual], warm + 38.0, 2.0), "  at 300 m/s: 38 K more (%.1f K)" % scene.offsets[jet.visual])
	var at := scene.offsets[jet.visual] as float
	await _pass(0.2)
	jet.ecef = CesiumGeoreference.lla_to_ecef(LAT + 1.0, LON, 650.0)
	ir._update_heating()
	check(scene.offsets[jet.visual] == at, "  put 111 km away by the host: no speed")

	# Hot parts on the model, once it has loaded
	var nozzle: Node3D = jet.get_node("IRHeat").get_child(0)
	check(near(nozzle.position.z, 18.0, 0.01), "nozzle of a cube of 40 m at 18 m (%.2f)" % nozzle.position.z)
	_give_model(jet, Vector3(12, 5, 17))
	ir._renew_signature(jet)
	nozzle = jet.get_node("IRHeat").get_child(0)
	check(near(nozzle.position.z, 17.0 * 0.45, 0.01), "  of the model of 17 m at 7.65 m (%.2f)" % nozzle.position.z)
	check(near(manager.get_entity_size(jet), 17.0, 0.01), "  whose size is 17 m")

	# Explosions stay where they were
	var ecef := CesiumGeoreference.lla_to_ecef(LAT + 0.018, LON, 60.0)
	ir._on_detonation(ecef, 10.0, DetonationEffect.Kind.GROUND)
	var ball: MeshInstance3D = ir._fireballs[0].node
	check(ball.global_position.distance_to(_engine(ecef)) < 0.1, "fireball where it went off")
	georef.set_origin_lla(LAT, LON, 0.0)
	ir._process(0.0)
	check(ball.global_position.distance_to(_engine(ecef)) < 0.1, "  and still there after the origin moved 2 km (off by %.1f m)"
			% ball.global_position.distance_to(_engine(ecef)))
	ir._fireballs[0].born -= IrisIr.FIREBALL_SECONDS
	ir._process(0.0)
	check(near(ball.material_override.get_shader_parameter(&"temperature"), 650.0, 5.0), "  a second later: hot ground, 650 K")
	ir._fireballs[0].born -= IrisIr.RESIDUE_SECONDS
	ir._process(0.0)
	check(ir._fireballs.is_empty() and ball.is_queued_for_deletion(), "  a minute later: nothing")
	ir.free()
	scene.free()
	jet.free()
	manager.free()


func _boxes(world: Node3D) -> void:
	var jet := _entity(world, 1, "jet", Vector3.ONE * 40.0)
	var los := service.line_of_sight
	check(los._box(jet).size.is_equal_approx(Vector3.ONE * 40.0), "line of sight: the cube before the model has loaded")
	_give_model(jet, Vector3(12, 5, 17))
	check(los._box(jet).size.is_equal_approx(Vector3(12, 5, 17)), "  the model's own box after it (%s)" % los._box(jet).size)
	jet.free()
	check(los._cast({"ecef": CesiumGeoreference.lla_to_ecef(LAT, LON, 100.0), "entity": null}, Vector3.UP, 0.0, 10.0, 10.0, {}, 0, false, [], "",
			LineOfSightService.Options.new())
			.response[0].visible, "  a mask of nothing: visible")


func _infrared_off(world: Node3D) -> void:
	var camera := Camera3D.new()
	world.add_child(camera)
	var scene := IRScene.new()
	scene.verbose = false
	world.add_child(scene)
	var wall := MeshInstance3D.new()
	wall.mesh = BoxMesh.new()
	world.add_child(wall)
	scene.acquire()
	await _until(func(): return wall.get_child_count(true) == 1)
	var twin: Node3D = wall.get_child(0, true) if wall.get_child_count(true) == 1 else null
	check(twin != null and twin.visible, "infrared on: the wall has its thermal twin")
	scene.release()
	for i in 30:
		world.add_child(MeshInstance3D.new())
	var late := MeshInstance3D.new()
	late.mesh = BoxMesh.new()
	world.add_child(late)
	await process_frame
	check(scene.get_status().queued == 0, "  off: nothing waits for a twin (%d)" % scene.get_status().queued)
	check(twin != null and not twin.visible, "  and the twins are not drawn")
	scene.acquire()
	await _until(func(): return late.get_child_count(true) == 1)
	check(twin.visible and wall.get_child_count(true) == 1 and late.get_child_count(true) == 1, "  on again: one twin each, new meshes too")
	scene.release()
	scene.free()
	camera.free()


## A road at 50 m under a bridge at 60 m.
func _bridge(world: Node3D) -> void:
	var land := StandardMaterial3D.new()
	add_ground(world, LAT, LON, 50.0, 0.0, land)
	add_ground(world, LAT, LON, 60.0, 0.0, land)
	await physics_frame
	await physics_frame
	for c in [[50.0, 50.0, "a car on the road under a bridge"], [49.9, 50.0, "  its wheels a little in the road"], [60.0, 60.0, "  one on the bridge"],
			[500.0, 60.0, "  an aircraft above"], [0.0, 60.0, "  a place without a height"]]:
		var r := service.query_geodetic(LAT, LON, c[0], RT.hot)
		check(near(r.hot, c[1], 0.05), "%s: ground at %.0f m (%s)" % [c[2], c[1], r.hot])


func _slow_time() -> void:
	var t := IrisTime.own()
	Engine.time_scale = 0.25
	var wall := Time.get_ticks_usec()
	while Time.get_ticks_usec() - wall < 400000:
		await process_frame
	var passed := (Time.get_ticks_usec() - wall) * 1e-6
	var own := IrisTime.own() - t
	Engine.time_scale = 1.0
	check(near(own, passed * 0.25, 0.05), "time dilation 0.25: entities and effects live %.2f s in %.2f s" % [own, passed])


## What two callers find under one name.
func _names() -> void:
	var manager := BaseEntityManager.new()
	var a := SenEntity.new()
	a.display_name = "alpha"
	manager._entities[1] = a
	service.entity_manager = manager
	check(manager.find_entity("alpha") == a and service.find_entity("alpha") == a, "one way to find an entity")
	check(service.find_entity("beta") == null, "  an unknown one: none")
	service.entity_manager = null
	a.free()
	manager.free()


func _entity(world: Node3D, id: int, entity_name: String, size: Vector3) -> SenEntity:
	var entity := SenEntity.new()
	entity.name = "%s_%d" % [entity_name, id]
	entity.display_name = entity_name
	entity.model = entity_name
	entity.ecef = CesiumGeoreference.lla_to_ecef(LAT, LON, 650.0)
	entity.has_spatial = true
	world.add_child(entity)
	_give_model(entity, size)
	return entity


## Another visual, as BaseEntityManager gives an entity when its model has loaded.
func _give_model(entity: SenEntity, size: Vector3) -> void:
	if entity.visual != null:
		entity.visual.free()
	entity.visual = Node3D.new()
	entity.add_child(entity.visual)
	var part := MeshInstance3D.new()
	part.mesh = BoxMesh.new()
	(part.mesh as BoxMesh).size = size
	entity.visual.add_child(part)


func _engine(e: PackedFloat64Array) -> Vector3:
	return georef.get_tx_ecef_to_engine().basis * Vector3(e[0] - georef.get_ecef_x(), e[1] - georef.get_ecef_y(), e[2] - georef.get_ecef_z())


## (a timer counts frames' times, and the first ones of a run are made up)
func _pass(seconds: float) -> void:
	var from := Time.get_ticks_usec()
	while Time.get_ticks_usec() - from < seconds * 1e6:
		await process_frame


func _until(done: Callable) -> void:
	for i in 300:
		if done.call():
			return
		await process_frame
