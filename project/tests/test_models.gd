extends SceneTree
## Headless test of external models (README.md, "External models": descriptor, placement, articulations):
##   godot --headless --path project -s res://tests/test_models.gd
##
## Iris ships no models, so the test writes its own: a small aircraft built in code and exported to glTF
## (user://test_models/plane/plane.glb: a body, a rudder node, a skinned flap bone, a gear node with a "gear_extend"
## animation) with its model.yaml, then checks:
##   - the descriptor (enumerators by name, defaults, errors of a bad descriptor);
##   - the placement (forward +X / up +Y and origin into the body frame);
##   - each motion: node rotation (parent frame), bone rotation (local frame, mirrored), animation scrubbing,
##     clamping, defaults for pairs the data does not carry, rate metrics integrated, smoothing;
##   - through Sen: an rpr.Aircraft published with the plane's DIS type and an ArticulatedParametersArray is shown
##     by BaseEntityManager as the model, and its parts follow the attribute when it changes.
## If the configuration's models folder (IrisConfig.models_dir) has an `f18` model, the same is checked on it.

const TIMEOUT := 20.0
const DIR := "user://test_models"
const BUS := "test.models"
const PLANE_TYPE := {"entityKind": 1, "domain": 2, "countryCode": 999, "category": 1, "subcategory": 1, "specific": 1, "extra": 0}

const RUDDER := 1024
const LEFT_FLAP := 1056
const LANDING_GEAR := 3072
const POSITION := 1
const AZIMUTH := 11
const AZIMUTH_RATE := 12
const ELEVATION := 13

var _failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  ", "ok  " if ok else "FAIL", " ", what)
	if not ok:
		_failures += 1


func until(condition: Callable, timeout := TIMEOUT) -> bool:
	var start := Time.get_ticks_msec()
	while not condition.call():
		if Time.get_ticks_msec() - start > timeout * 1000.0:
			return false
		await process_frame
	return true


func run() -> void:
	var dir := ProjectSettings.globalize_path(DIR)
	_write_plane(dir.path_join("plane"))
	_write_bad(dir.path_join("bad"))

	print("== descriptors")
	var registry := IrisModelRegistry.new()
	registry.threaded = false
	registry.scan(dir)
	check(registry.has_model("plane"), "plane found (%s)" % [registry.get_model_names()])
	check(not registry.has_model("bad"), "a descriptor with errors is left out")
	var definition := registry.get_definition("plane")
	if definition == null:
		_finish()
		return
	check(definition.articulations.size() == 6, "6 articulations (%d)" % definition.articulations.size())
	var rudder: IrisModelDefinition.Articulation = definition.articulations[0]
	check(rudder.part == RUDDER and rudder.metric == AZIMUTH, "Rudder / Azimuth by name (%d, %d)" % [rudder.part, rudder.metric])
	check(rudder.motion == "rotate" and rudder.frame == "parent", "rotate in the parent frame by default")
	check(definition.articulations[3].metric == AZIMUTH, "a rate metric binds to its value metric (AzimuthRate -> Azimuth)")
	check(definition.articulations[2].motion == "animation" and definition.articulations[2].max_value == 1.0,
		"animation clamps to 0..1 by default")

	print("== placement")
	var placement := definition.placement()
	var nose := placement * Vector3(6.0, 0.0, 0.0) # 6 m along the model's +X, 1 m ahead of the origin [1, 0, 0]
	check(nose.is_equal_approx(Vector3(0, 0, -5)), "the nose (+X) is ahead (-Z) of the reference point (%s)" % nose)
	var top := placement * Vector3(1.0, 2.0, 0.0)
	check(top.is_equal_approx(Vector3(0, 2, 0)), "up stays up (%s)" % top)
	var right_wing := placement * Vector3(1.0, 0.0, 3.0)
	check(right_wing.is_equal_approx(Vector3(3, 0, 0)), "the right wing (+Z) is on the right (+X) (%s)" % right_wing)

	print("== articulations")
	_check_levels()
	check(registry.request("plane") and registry.is_loaded("plane"), "plane.glb loaded (%s)" % registry.get_error("plane"))
	var model := registry.instantiate("plane")
	if model == null:
		_finish()
		return
	root.add_child(model)
	var driver := IrisModelRegistry.get_driver(model)
	check(driver != null, "the instance has an ArticulationDriver")
	var scene := model.get_child(0) as Node3D
	var rudder_node := scene.find_child("rudder", true, false) as Node3D
	var gear_node := scene.find_child("gear", true, false) as Node3D
	var skeleton := scene.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D if \
		not scene.find_children("*", "Skeleton3D", true, false).is_empty() else null
	var flap := skeleton.find_bone("flap") if skeleton != null else -1
	check(rudder_node != null and gear_node != null and flap >= 0, "rudder and gear nodes, flap bone in the glTF")
	if rudder_node == null or gear_node == null or flap < 0:
		_finish()
		return
	var rudder_rest := rudder_node.quaternion
	var gear_rest := gear_node.position
	var flap_rest := skeleton.get_bone_pose_rotation(flap)

	driver.set_parameters([_part(RUDDER, AZIMUTH, 0.3), _part(LEFT_FLAP, ELEVATION, 0.2), _part(LANDING_GEAR, POSITION, 0.25)])
	driver.apply_pose()
	var rudder_turn := rudder_rest.inverse() * rudder_node.quaternion
	check(is_equal_approx(rudder_turn.get_angle(), 0.3) and rudder_turn.get_axis().is_equal_approx(Vector3.UP),
		"Rudder Azimuth 0.3 turns the rudder node 0.3 rad about +Y (%.3f about %s)" % [rudder_turn.get_angle(), rudder_turn.get_axis()])
	var flap_turn := flap_rest.inverse() * skeleton.get_bone_pose_rotation(flap)
	check(is_equal_approx(flap_turn.get_angle(), 0.2) and flap_turn.get_axis().is_equal_approx(Vector3(0, 0, -1)),
		"LeftFlap Elevation 0.2 turns the flap bone 0.2 rad about its -Z (scale -1, local frame) (%.3f about %s)" % [flap_turn.get_angle(), flap_turn.get_axis()])
	# gear: value = 1 - Position (clip time 0 = down); Position 0.25 -> 0.75 of the clip, which raises the gear 1 m
	check(is_equal_approx(gear_node.position.y - gear_rest.y, 0.75),
		"LandingGear Position 0.25 scrubs the gear animation to 0.75 (%.3f m)" % (gear_node.position.y - gear_rest.y))

	driver.set_parameters([_part(RUDDER, AZIMUTH, 2.0)])
	driver.apply_pose()
	var clamped := (rudder_rest.inverse() * rudder_node.quaternion).get_angle()
	check(is_equal_approx(clamped, 0.5), "Rudder clamps at max 0.5 (%.3f)" % clamped)
	check(skeleton.get_bone_pose_rotation(flap).is_equal_approx(flap_rest), "LeftFlap absent from the data: back to rest")
	check(gear_node.position.is_equal_approx(gear_rest), "LandingGear absent: its default (1, down: clip time 0)")

	# Azimuth 0 resets the integral, AzimuthRate 0.4 rad/s turns it from there
	driver.set_parameters([_part(RUDDER, AZIMUTH, 0.0), _part(RUDDER, AZIMUTH_RATE, 0.4)])
	var start := Time.get_ticks_msec()
	await until(func(): return Time.get_ticks_msec() - start > 500)
	var integrated := (rudder_rest.inverse() * rudder_node.quaternion).get_angle()
	check(integrated > 0.1 and integrated < 0.5, "AzimuthRate 0.4 rad/s turns the rudder over time (%.3f rad after 0.5 s)" % integrated)
	driver.set_parameters([])
	await process_frame
	await process_frame
	check(rudder_node.quaternion.is_equal_approx(rudder_rest), "no data: the rudder back at rest")
	model.queue_free()

	await _check_sen(registry)
	await _check_airliner()
	await _check_f18()
	_finish()


## An aircraft published on Sen with the plane's DIS type: shown as the model, parts follow the attribute.
func _check_sen(registry: IrisModelRegistry) -> void:
	print("== through Sen and BaseEntityManager")
	var sen := root.get_node_or_null(^"Sen") as SenClient
	if sen == null or not sen.is_running():
		check(false, "the Sen kernel is running")
		return
	var manager := BaseEntityManager.new()
	manager.model_registry = registry
	manager.bus = BUS
	manager.show_labels = false
	manager.verbose = false
	manager.entity_models = {BaseEntityManager.dis_code(PLANE_TYPE): "plane"}
	root.add_child(manager)
	var aircraft := SenRprPhysicalV20.AircraftBase.new("plane_1")
	check(aircraft.publish(BUS, {
		"entityType": PLANE_TYPE,
		"alternateEntityType": PLANE_TYPE,
		"entityIdentifier": {"federateIdentifier": {"siteID": 1, "applicationID": 1}, "entityNumber": 7},
		"articulatedParametersArray": [_part(RUDDER, AZIMUTH, 0.25)],
	}) == OK, "plane_1 published on %s" % BUS)
	check(await until(func(): return manager.find_entity("plane_1") != null), "plane_1 shown")
	var entity := manager.find_entity("plane_1")
	if entity == null:
		return
	check(entity.model == "plane" and entity.visual.get_meta(&"iris_model", "") == "plane",
		"its visual is the external model (%s)" % entity.visual.name)
	check(entity.articulations != null, "the entity has the model's ArticulationDriver")
	var rudder_node := entity.visual.find_child("rudder", true, false) as Node3D
	var angle := func() -> float: return rudder_node.quaternion.get_angle() if rudder_node != null else -1.0
	check(await until(func(): return is_equal_approx(angle.call(), 0.25)), "rudder at 0.25 rad from the published value (%.3f)" % angle.call())
	aircraft.articulatedParametersArray = [_part(RUDDER, AZIMUTH, -0.4)]
	check(await until(func(): return is_equal_approx(angle.call(), 0.4)), "the attribute changes: rudder at -0.4 rad (|%.3f|)" % angle.call())
	aircraft.unpublish()
	check(await until(func(): return manager.find_entity("plane_1") == null), "plane_1 removed")
	manager.queue_free()


## The configuration's f18, if the models folder has one (the model is external: not in the repository).
func _check_f18() -> void:
	var config := root.get_node_or_null(^"IrisConfig")
	var models_dir: String = config.models_dir if config != null else ""
	var registry := IrisModelRegistry.new()
	registry.threaded = false
	registry.verbose = false
	registry.scan(models_dir)
	if not registry.has_model("f18"):
		print("== f18: not in the models folder (%s): skipped" % models_dir)
		return
	print("== f18 (%s)" % models_dir)
	check(registry.request("f18"), "f18 loaded (%s)" % registry.get_error("f18"))
	var model := registry.instantiate("f18")
	if model == null:
		return
	root.add_child(model)
	var driver := IrisModelRegistry.get_driver(model)
	var skeleton := model.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var rest := {}
	for bone in skeleton.get_bone_count():
		rest[bone] = skeleton.get_bone_global_pose(bone)
	var moved := func() -> PackedStringArray:
		var names := PackedStringArray()
		for bone in skeleton.get_bone_count():
			if not skeleton.get_bone_global_pose(bone).is_equal_approx(rest[bone]):
				names.append(skeleton.get_bone_name(bone))
		return names
	check(moved.call().is_empty(), "no data: rest pose (gear down)")
	var cases := [
		[RUDDER, AZIMUTH, 0.3, ["lf_rudder_jnt", "rt_rudder_jnt"]],
		[LEFT_FLAP, ELEVATION, 0.3, ["lf_aileron_inner_jnt"]],
		[1088, ELEVATION, 0.3, ["rt_aileron_inner_jnt"]],
		[1120, ELEVATION, 0.3, ["lf_aileron_outer_jnt"]],
		[1152, ELEVATION, 0.3, ["rt_aileron_outer_jnt"]],
		[1408, ELEVATION, 0.2, ["lf_elevator_jnt"]],
		[1440, ELEVATION, 0.2, ["rt_elevator_jnt"]],
		[2144, POSITION, 1.0, ["lantern_jnt"]],
	]
	for c in cases:
		driver.set_parameters([_part(c[0], c[1], c[2])])
		driver.apply_pose()
		var names: PackedStringArray = moved.call()
		var ok := true
		for bone_name in c[3]:
			ok = ok and bone_name in names
		check(ok, "%s %s=%.1f moves %s (moved: %d bones)" % [IrisModelDefinition.part_name(c[0]),
			IrisModelDefinition.metric_name(c[1]), c[2], c[3], names.size()])
	# Same deflection on both sides moves the trailing edges the same way (as the Vigilante rig check)
	driver.set_parameters([_part(1120, ELEVATION, 0.3), _part(1152, ELEVATION, 0.3)])
	driver.apply_pose()
	var left := skeleton.get_bone_global_pose(skeleton.find_bone("lf_aileron_outer_jnt")).basis.get_rotation_quaternion()
	var right := skeleton.get_bone_global_pose(skeleton.find_bone("rt_aileron_outer_jnt")).basis.get_rotation_quaternion()
	var l_rest: Quaternion = (rest[skeleton.find_bone("lf_aileron_outer_jnt")] as Transform3D).basis.get_rotation_quaternion()
	var r_rest: Quaternion = (rest[skeleton.find_bone("rt_aileron_outer_jnt")] as Transform3D).basis.get_rotation_quaternion()
	var l_axis := (left * l_rest.inverse()).get_axis()
	var r_axis := (right * r_rest.inverse()).get_axis()
	check(l_axis.dot(r_axis) > 0.99, "ailerons at the same value turn the same way (axes %s, %s)" % [l_axis, r_axis])
	# Gear up: LandingGear Position 0 (retracted) after its smoothing
	driver.set_parameters([_part(LANDING_GEAR, POSITION, 0.0)])
	var wheel := skeleton.find_bone("lf_rear_wheel_jnt")
	var wheel_rest: Vector3 = (rest[wheel] as Transform3D).origin
	check(await until(func(): return skeleton.get_bone_global_pose(wheel).origin.y - wheel_rest.y > 0.9, 5.0),
		"LandingGear Position 0: the main wheels rise (%.2f m)" % (skeleton.get_bone_global_pose(wheel).origin.y - wheel_rest.y))
	model.queue_free()


## Iris' own airliner: everything its descriptor names is there and moves the right way; the gear takes its time.
func _check_airliner() -> void:
	print("== airliner")
	var registry := IrisModelRegistry.new()
	registry.threaded = false
	registry.verbose = false
	registry.scan("res://models")
	check(registry.request("airliner"), "airliner loaded (%s)" % registry.get_error("airliner"))
	var model := registry.instantiate("airliner")
	if model == null:
		return
	root.add_child(model)
	var driver := IrisModelRegistry.get_driver(model)
	var again := ArticulationDriver.new()
	var problems := again.setup(registry.get_definition("airliner"), driver.scene)
	again.free()
	check(problems.is_empty(), "every node and animation of the descriptor is in the model (%s)" % ", ".join(problems))
	var node := func(node_name: String) -> Node3D: return driver.scene.find_child(node_name, true, false) as Node3D
	var wheel: Node3D = node.call("Wheel_Main_L1")
	var ground := -3.72
	check(absf(wheel.global_position.y - 0.585 - ground) < 0.01, "the wheels stand 3.72 m below the reference point (%.3f)" % (wheel.global_position.y - 0.585))
	# Lamps and effects are on the aircraft, where EntityEffects puts them
	var airliner := registry.get_definition("airliner")
	var body := EntityVisuals.bounds(model, Transform3D.IDENTITY).grow(0.3)
	var off := PackedStringArray()
	for point in airliner.effects + airliner.lights:
		if not body.has_point(airliner.placement() * point.position):
			off.append(point.kind)
		if point.kind == "navigation_left":
			var lamp: Vector3 = airliner.placement() * point.position
			check(lamp.x < -16.0 and lamp.y > -1.0 and lamp.y < 1.5, "the red lamp is at the left wing tip (%.1v)" % lamp)
		if point.kind == "beacon":
			var lamp: Vector3 = airliner.placement() * point.position
			check(absf(absf(lamp.y) - 2.35) < 0.3, "a beacon on the skin, above or below (%.1f m)" % lamp.y)
	check(off.is_empty(), "every lamp and effect is on the aircraft (%s)" % ", ".join(off))
	# A point on the trailing edge of a surface, behind its hinge
	var edge := func(surface: String) -> Vector3:
		var n: Node3D = node.call(surface)
		var at: Vector3 = n.get_meta(&"edge") if n.has_meta(&"edge") else n.global_transform.affine_inverse() * (n.global_position + Vector3.BACK)
		n.set_meta(&"edge", at)
		return n.global_transform * at
	for c: Array in [["Aileron_L", 1120, ELEVATION, 0.3, Vector3.DOWN], ["Aileron_R", 1152, ELEVATION, 0.3, Vector3.DOWN],
			["Elevator_L", 1408, ELEVATION, 0.2, Vector3.DOWN], ["Elevator_R", 1440, ELEVATION, 0.2, Vector3.DOWN],
			["Rudder", RUDDER, AZIMUTH, 0.3, Vector3.RIGHT], ["Spoiler_L3", 3136, POSITION, 1.0, Vector3.UP], ["Spoiler_R3", 3136, POSITION, 1.0, Vector3.UP]]:
		driver.set_parameters([])
		await until(func(): return not driver.is_processing())
		var before: Vector3 = edge.call(c[0])
		driver.set_value(c[1], c[2], c[3])
		await until(func(): return not driver.is_processing())
		var moved: Vector3 = edge.call(c[0]) - before
		check(moved.dot(c[4]) > 0.15, "%s: its rear edge moves %s (%s)" % [c[0], c[4], moved])
	# Clips do not hold each other's parts: flaps, slats and gear at the same time
	var flap: Vector3 = node.call("Flap_Outer_R").position
	var slat: Vector3 = node.call("Slats_L").position
	driver.set_parameters([_part(1088, POSITION, 1.0), _part(1536, POSITION, 1.0)])
	driver._process(20.0)
	check(node.call("Flap_Outer_R").position.z - flap.z > 0.2 and slat.distance_to(node.call("Slats_L").position) > 0.05, "the right flaps and the left slats are out")
	driver.set_parameters([])
	driver._process(20.0)
	check(node.call("Flap_Outer_R").position.is_equal_approx(flap), "and in again")
	# Landing gear: 11 s at a steady speed, the doors closed at both ends
	var low := wheel.global_position
	driver.set_parameters([_part(LANDING_GEAR, POSITION, 0.0)])
	driver._process(3.3)
	check(absf(driver.get_values()[10] - 0.7) < 0.02, "after 3.3 s of 11 the gear is at 0.7 of its way (%.2f)" % driver.get_values()[10])
	driver._process(8.0)
	check(wheel.global_position.y - low.y > 1.2 and absf(wheel.global_position.x) < absf(low.x) - 1.5, "gear up: the main wheels are in the belly (%s)" % wheel.global_position)
	model.queue_free()


## A model read at run time gets simpler versions of its larger meshes, as imported ones have.
func _check_levels() -> void:
	var torus := TorusMesh.new()
	torus.rings = 96
	torus.ring_segments = 48
	var dense := ArrayMesh.new()
	dense.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, torus.get_mesh_arrays())
	var paint := StandardMaterial3D.new()
	dense.surface_set_material(0, paint)
	var box := ArrayMesh.new()
	box.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, BoxMesh.new().get_mesh_arrays())
	var scene := Node3D.new()
	for mesh: Mesh in [dense, dense, box]:
		var node := MeshInstance3D.new()
		node.mesh = mesh
		scene.add_child(node)
	IrisModelRegistry._simplify(scene)
	var simple: ArrayMesh = scene.get_child(0).mesh
	var levels := ImporterMesh.from_mesh(simple).get_surface_lod_count(0)
	check(levels >= 3, "a mesh of %d triangles has %d simpler versions" % [dense.surface_get_array_index_len(0) / 3, levels])
	check(simple.surface_get_material(0) == paint and simple.get_aabb().is_equal_approx(dense.get_aabb()), "  with its material and size")
	check(scene.get_child(1).mesh == simple and scene.get_child(2).mesh == box, "  shared where it was shared; a box stays as it is")
	scene.free()


func _finish() -> void:
	print("RESULT: ", "PASS" if _failures == 0 else "%d FAILED" % _failures)
	quit(0 if _failures == 0 else 1)


## One ArticulatedParameterStruct of an articulated part, as Sen carries it.
static func _part(part: int, metric: int, value: float) -> Dictionary:
	return {"articulatedParameterChange": 0, "partAttachedTo": 0,
		"parameterValue": {"key": 0, "value": {"classVal": part, "typeMetric": metric, "value": value}}}


## The test aircraft: nose on +X, up +Y, right wing +Z; a rudder node, a skinned flap bone, a gear node animated by
## "gear_extend" (0 -> 1 m up over 2 s), exported as plane.glb with its model.yaml.
func _write_plane(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	var plane := Node3D.new()
	plane.name = "plane"
	var body := MeshInstance3D.new()
	body.name = "body"
	var box := BoxMesh.new()
	box.size = Vector3(10, 1, 2)
	body.mesh = box
	plane.add_child(body)
	var rudder := Node3D.new()
	rudder.name = "rudder"
	rudder.position = Vector3(-4, 1, 0)
	plane.add_child(rudder)
	var fin := MeshInstance3D.new()
	fin.name = "fin"
	var fin_mesh := BoxMesh.new()
	fin_mesh.size = Vector3(1, 2, 0.1)
	fin.mesh = fin_mesh
	rudder.add_child(fin)
	var gear := Node3D.new()
	gear.name = "gear"
	gear.position = Vector3(0, -1, 0)
	plane.add_child(gear)
	var wheel := MeshInstance3D.new()
	wheel.name = "wheel"
	var wheel_mesh := BoxMesh.new()
	wheel_mesh.size = Vector3(0.5, 0.5, 0.2)
	wheel.mesh = wheel_mesh
	gear.add_child(wheel)
	# A skeleton with a skinned flap (the bone rotates the wing's trailing edge)
	var skeleton := Skeleton3D.new()
	skeleton.name = "Armature"
	plane.add_child(skeleton)
	skeleton.add_bone("root")
	skeleton.add_bone("flap")
	skeleton.set_bone_parent(1, 0)
	skeleton.set_bone_rest(1, Transform3D(Basis(), Vector3(-1, 0, -2)))
	skeleton.reset_bone_poses()
	var flap := MeshInstance3D.new()
	flap.name = "flap_mesh"
	var arrays := BoxMesh.new()
	arrays.size = Vector3(1, 0.1, 1)
	var surface := arrays.get_mesh_arrays()
	var count: int = surface[Mesh.ARRAY_VERTEX].size()
	var bones := PackedInt32Array()
	var weights := PackedFloat32Array()
	for v in count:
		bones.append_array([1, 0, 0, 0])
		weights.append_array([1.0, 0.0, 0.0, 0.0])
	for v in count:
		surface[Mesh.ARRAY_VERTEX][v] += Vector3(-1, 0, -2)
	surface[Mesh.ARRAY_BONES] = bones
	surface[Mesh.ARRAY_WEIGHTS] = weights
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, surface)
	flap.mesh = mesh
	var skin := Skin.new()
	skin.add_named_bind("root", Transform3D.IDENTITY)
	skin.add_named_bind("flap", Transform3D(Basis(), Vector3(-1, 0, -2)).affine_inverse())
	flap.skin = skin
	skeleton.add_child(flap)
	flap.skeleton = NodePath("..")
	var player := AnimationPlayer.new()
	player.name = "AnimationPlayer"
	plane.add_child(player)
	var animation := Animation.new()
	animation.length = 2.0
	var track := animation.add_track(Animation.TYPE_POSITION_3D)
	animation.track_set_path(track, NodePath("gear"))
	animation.position_track_insert_key(track, 0.0, Vector3(0, -1, 0))
	animation.position_track_insert_key(track, 2.0, Vector3(0, 0, 0))
	var library := AnimationLibrary.new()
	library.add_animation(&"gear_extend", animation)
	player.add_animation_library(&"", library)
	for node in [body, rudder, fin, gear, wheel, skeleton, flap, player]:
		node.owner = plane
	root.add_child(plane) # the exporter finds the animated nodes through the tree
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	var error := document.append_from_scene(plane, state)
	if error == OK:
		error = document.write_to_filesystem(state, dir.path_join("plane.glb"))
	check(error == OK, "plane.glb written (%s)" % error_string(error))
	plane.free()
	_write_text(dir.path_join("model.yaml"), """irisModel: 1
description: "Test aircraft"
file: plane.glb
transform:
  forward: +X
  up: +Y
  origin: [1.0, 0.0, 0.0]
articulations:
  - part: Rudder
    metric: Azimuth
    node: rudder
    axis: [0, 1, 0]
    min: -0.5
    max: 0.5
  - part: leftFlap
    metric: Elevation
    bone: flap
    frame: local
    axis: [0, 0, 1]
    scale: -1
  - part: LandingGear
    metric: Position
    animation: gear_extend
    scale: -1
    offset: 1
    default: 1
  - part: 4096
    metric: AzimuthRate
    node: gear
    axis: [0, 1, 0]
  - part: Rudder
    metric: Azimuth
    node: no_such_node
  - part: TailHook
    metric: Elevation
    node: rudder
    smoothing: 0.5
""")


func _write_bad(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	_write_text(dir.path_join("model.yaml"), """file: missing.glb
articulations:
  - part: NoSuchPart
    metric: Azimuth
    node: x
""")


static func _write_text(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()
