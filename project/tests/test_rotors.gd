extends SceneTree
## Test of rotors and propellers (docs/features/rotors.md: IrisModelDefinition.Rotor, RotorBlades, RotorDriver, RotorWash):
##   godot --headless --path project -s res://tests/test_rotors.gd
##
## Iris ships no model with a rotor, so the test writes its own (user://test_rotors/heli/heli.glb: a body, a main rotor of two
## blades that is a node, a tail rotor that is a bone, a propeller) and publishes a helicopter with it over a synthetic ground:
##   - what a descriptor may say, and what it may not;
##   - which triangles are blades, and the size of the rotor;
##   - turning: powerPlantOn, spinning up and down, published rates and angles, in flight, destroyed, as another computer turns;
##   - what is raised from sand, grass, water, wet ground and snow, near the ground and high above it, hovering and in flight.

const TIMEOUT := 10.0
const DIR := "user://test_rotors"
const BUS := "test.rotors"
const TYPE := {"entityKind": 1, "domain": 2, "countryCode": 999, "category": 21, "subcategory": 1, "specific": 1, "extra": 0}
const ORIGIN := Vector3(40.41, -3.71, 650.0) # latitude, longitude, height
const MAIN := 1184
const TAIL := 1216
const PROPELLER := 1280
const AZIMUTH := 11
const RATE := 12

class Ground extends HatHotService:
	var what := "sand"
	func surface_id_of(_hit: Dictionary) -> String:
		return what

var _failures := 0
var _time := 0.0
var _manager: BaseEntityManager
var _at := PackedFloat64Array()
var _up := Vector3.UP
var _north := Vector3.ZERO
var _east := Vector3.ZERO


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


## Iris' clock goes on by `seconds`: 60 frames a second, long waits in steps of 0.1 s.
func pass_time(seconds: float) -> void:
	var rate := 60.0 if seconds <= 3.0 else 10.0
	for i in roundi(seconds * rate):
		_time += 1.0 / rate
		IrisTime.hold(_time)
		await process_frame


## The same until something is so, 10 s at most: what is shown follows the host in Iris' time.
func settle(condition: Callable) -> void:
	for i in 600:
		if condition.call():
			return
		await pass_time(1.0 / 60.0)


func run() -> void:
	var dir := ProjectSettings.globalize_path(DIR)
	_write_model(dir.path_join("heli"))
	_check_descriptor()
	_check_surfaces()
	_check_air()
	_check_blades(dir)
	await _check_sen(dir)
	print("== %s" % ("PASS" if _failures == 0 else "%d FAILURES" % _failures))
	quit(1 if _failures > 0 else 0)


func _check_descriptor() -> void:
	print("== rotors in a descriptor")
	var d := IrisModelDefinition.new()
	d.parse({"irisModel": 1, "file": "x.glb", "transform": {"forward": "-X", "up": "+Y"}, "rotors": [
		{"kind": "main_rotor", "node": "mast", "rpm": 395},
		{"kind": "tail_rotor", "bone": "tail", "pivot": [1, 2, 3], "axis": [0, 0, -2]},
		{"kind": "propeller", "nodes": ["a", "b"], "pivot": "center"},
		{"kind": "propeller", "node": "c", "spin_up": 1.5, "part": "propellerNumber4", "blur": false},
		{"kind": "windmill", "node": "d"},
		{"kind": "propeller"},
	]})
	check(d.rotors.size() == 4, "4 rotors; an unknown kind and one without a node are left out (%d: %s)" % [d.rotors.size(), d.warnings])
	if d.rotors.size() != 4:
		return
	check(d.rotors[0].axis.is_equal_approx(Vector3.UP) and d.rotors[0].rpm == 395.0 and d.rotors[0].part == MAIN, "a main rotor turns about up")
	check(d.rotors[1].axis.is_equal_approx(Vector3(0, 0, -1)) and d.rotors[1].has_pivot and d.rotors[1].pivot == Vector3(1, 2, 3)
			and d.rotors[1].part == TAIL, "an axis and a pivot")
	check(d.rotors[2].axis.is_equal_approx(Vector3(-1, 0, 0)) and d.rotors[2].centred and d.rotors[2].targets.size() == 2, "a propeller turns about forward")
	check(d.rotors[2].part == PROPELLER and d.rotors[3].part == PROPELLER + 96 and not d.rotors[3].blur and d.rotors[3].spin_up == 1.5,
			"propellers are counted, or say their number (%d, %d)" % [d.rotors[2].part, d.rotors[3].part])


func _check_surfaces() -> void:
	print("== what the ground gives")
	var sand := RotorWash.look_of("sand")
	var grass := RotorWash.look_of("grass")
	var road := RotorWash.look_of("asphalt")
	check(sand.kind == RotorWash.Kind.DUST and sand.amount > 3.0 * grass.amount and grass.amount > 2.0 * road.amount, "sand, then grass, then asphalt")
	check(RotorWash.look_of("water").kind == RotorWash.Kind.SPRAY and RotorWash.look_of("water").water, "water: spray, and marks on it")
	check(RotorWash.look_of("sand", Vector3(1, 0, 0)).kind == RotorWash.Kind.SPRAY, "wet sand gives no dust")
	check(RotorWash.look_of("asphalt", Vector3(1, 1, 0)).amount > road.amount, "a wet road gives spray")
	check(RotorWash.look_of("grass", Vector3(0, 0, 0.1)).kind == RotorWash.Kind.SNOW, "snow lies over all")
	check(RotorWash.look_of("grass", Vector3(1, 0, 0.1)).amount < 0.5 * RotorWash.look_of("grass", Vector3(0, 0, 0.1)).amount, "wet snow stays")
	check(RotorWash.look_of("roof_tile").amount < 0.1, "a roof gives next to nothing")


func _check_air() -> void:
	print("== the air of a rotor on the ground")
	var hover := RotorWash.on_ground(5.0, 5.0, Vector3.DOWN, 24.0, Vector3.ZERO, Vector3.UP)
	check((hover.at as Vector3).is_equal_approx(Vector3(0, -5, 0)) and hover.wind > 20.0 and hover.share < 0.01, "hovering: straight down, %.0f m/s" % hover.wind)
	var high := RotorWash.on_ground(30.0, 5.0, Vector3.DOWN, 24.0, Vector3.ZERO, Vector3.UP)
	check(high.wind < 0.5 * hover.wind and RotorWash.on_ground(60.0, 5.0, Vector3.DOWN, 24.0, Vector3.ZERO, Vector3.UP).wind == 0.0,
			"higher: less (%.0f m/s from 30 m), then nothing" % high.wind)
	var forward := RotorWash.on_ground(5.0, 5.0, Vector3.DOWN, 24.0, Vector3(0, 0, -15), Vector3.UP)
	check(forward.at.z > 2.0 and forward.wind < hover.wind, "moving forwards: behind it, and less (%s, %.0f m/s)" % [forward.at, forward.wind])
	check(RotorWash.on_ground(8.0, 5.0, Vector3.DOWN, 24.0, Vector3(0, 0, -60), Vector3.UP).wind < 6.0, "in fast flight nothing")
	var propeller := RotorWash.on_ground(1.8, 1.5, Vector3.BACK, 35.0, Vector3.ZERO, Vector3.UP)
	check(propeller.at.z > 2.0 and is_equal_approx(propeller.at.y, -1.8) and propeller.wind > 8.0, "a propeller blows behind it")


func _check_blades(dir: String) -> void:
	print("== blades")
	var registry := IrisModelRegistry.new()
	registry.threaded = false
	registry.verbose = false
	registry.scan(dir)
	check(registry.request("heli") and registry.is_loaded("heli"), "heli.glb loaded (%s)" % registry.get_error("heli"))
	var model := registry.instantiate("heli")
	if model == null:
		return
	var measured: Array = model.get_meta(IrisModelRegistry.ROTORS, [])
	check(measured.size() == 3 and measured.all(func(m): return m != null), "three rotors measured")
	if measured.size() == 3 and measured[0] != null:
		var main: RotorBlades.Measured = measured[0]
		check(absf(main.radius - 5.0) < 0.05, "main rotor %.2f m of 5" % main.radius)
		check(main.pivot.is_equal_approx(Vector3(0, 2, 0)), "about the origin of its node (%s)" % main.pivot)
		check(main.profile != null and main.profile.get_width() > 256, "its shape for the blur")
		check(absf(measured[1].radius - 0.8) < 0.03 and absf(measured[2].radius - 1.0) < 0.03, "tail rotor %.2f m, propeller %.2f m" % [measured[1].radius, measured[2].radius])
	var cut := model.find_children("*_blades", "MeshInstance3D", true, false)
	check(cut.size() == 3, "blades apart from the hubs (%d)" % cut.size())
	var hub := model.find_child("mast", true, false) as MeshInstance3D
	check(hub != null and hub.mesh != null and hub.mesh.get_aabb().size.x < 2.0, "the hub stays")
	model.free()


# ------------------------------------------------------------------------------------------------ through Sen

func _spatial(height: float, north := 0.0, speed := 0.0) -> Dictionary:
	var o := SenDeadReckoner.euler_from_quat(Basis(_north, _east, -_up).get_rotation_quaternion())
	return {"key": SenDeadReckoner.Algorithm.RVW, "type": "", "value": {"isFrozen": false,
		"worldLocation": {"x": _at[0] + _up.x * height + _north.x * north, "y": _at[1] + _up.y * height + _north.y * north, "z": _at[2] + _up.z * height + _north.z * north},
		"orientation": {"psi": o.x, "theta": o.y, "phi": o.z},
		"velocityVector": {"xVelocity": _north.x * speed, "yVelocity": _north.y * speed, "zVelocity": _north.z * speed},
		"accelerationVector": {"xAcceleration": 0.0, "yAcceleration": 0.0, "zAcceleration": 0.0},
		"angularVelocity": {"xAngularVelocity": 0.0, "yAngularVelocity": 0.0, "zAngularVelocity": 0.0}}}


static func _part(part: int, metric: int, value: float) -> Dictionary:
	return {"articulatedParameterChange": 0, "partAttachedTo": 0, "parameterValue": {"key": 0, "type": "", "value":
			{"classVal": part, "typeMetric": metric, "value": value}}}


func _check_sen(dir: String) -> void:
	print("== a helicopter over Sen")
	var sen := root.get_node_or_null(^"Sen") as SenClient
	if sen == null or not sen.is_running():
		check(false, "the Sen kernel is running")
		return
	var georeference := CesiumGeoreference.new()
	root.add_child(georeference)
	_at = CesiumGeoreference.lla_to_ecef(ORIGIN.x, ORIGIN.y, ORIGIN.z)
	georeference.set_ecef_x(_at[0])
	georeference.set_ecef_y(_at[1])
	georeference.set_ecef_z(_at[2])
	var lat := deg_to_rad(ORIGIN.x)
	var lon := deg_to_rad(ORIGIN.y)
	_up = Vector3(cos(lat) * cos(lon), cos(lat) * sin(lon), sin(lat))
	_north = Vector3(-sin(lat) * cos(lon), -sin(lat) * sin(lon), cos(lat))
	_east = Vector3(-sin(lon), cos(lon), 0.0)
	var to_engine := georeference.get_tx_ecef_to_engine().basis
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(4000, 2, 4000)
	shape.shape = box
	shape.position.y = -1.0
	body.add_child(shape)
	body.transform = Transform3D(Basis(to_engine * _east, to_engine * _up, to_engine * -_north), Vector3.ZERO)
	root.add_child(body)
	var ground := Ground.new()
	ground.georeference = georeference
	root.add_child(ground)
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.make_current()
	_manager = BaseEntityManager.new()
	_manager.georeference = georeference
	_manager.model_registry = IrisModelRegistry.new()
	_manager.model_registry.verbose = false
	_manager.model_registry.threaded = false
	_manager.model_registry.add_dir(dir)
	_manager.entity_models = {"1:2:0:0:0:0:0": "heli"} as Dictionary[String, String]
	_manager.bus = BUS
	_manager.verbose = false
	root.add_child(_manager)
	var heli := SenRprPhysicalV20.AircraftBase.new("heli")
	heli.publish(BUS, {"entityType": TYPE, "alternateEntityType": TYPE, "spatial": _spatial(1.0),
		"entityIdentifier": {"federateIdentifier": {"siteID": 1, "applicationID": 1}, "entityNumber": 1}})
	check(await until(func(): return _manager.find_entity("heli") != null), "the helicopter is shown")
	var entity := _manager.find_entity("heli")
	if entity == null:
		return
	var driver := entity.behaviour as RotorDriver
	check(driver != null and await until(func(): return driver.get_rotors().size() == 3), "with three rotors")
	if driver == null or driver.get_rotors().size() != 3:
		return
	_time = IrisTime.now()
	await pass_time(0.5)
	var mast := entity.visual.find_child("mast", true, false) as Node3D
	var skeleton := entity.visual.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var rest := mast.transform
	check(absf(driver.height) < 0.1, "it stands on the ground (%.2f m)" % driver.height)
	check(driver.get_rotors().all(func(r): return r.level == 0.0 and not r.disc.visible), "engine off: the rotors stand")
	check(driver.get_wash() == null, "and nothing is raised")

	heli.powerPlantOn = true
	await until(func(): return driver._power)
	await pass_time(1.0)
	var early: float = driver.get_rotors()[0].level
	check(early > 0.02 and early < 0.2, "powerPlantOn: the main rotor starts to turn (%.2f of full speed after 1 s)" % early)
	check(not mast.transform.is_equal_approx(rest) and mast.position.is_equal_approx(rest.origin), "its node turns in its place")
	check(mast.transform.basis.y.is_equal_approx(rest.basis.y), "about its axis")
	check(not skeleton.get_bone_pose_rotation(1).is_equal_approx(skeleton.get_bone_rest(1).basis.get_rotation_quaternion()), "the tail rotor's bone turns")
	await pass_time(20.0)
	var full: Dictionary = driver.get_rotors()[0]
	await pass_time(0.5)
	full = driver.get_rotors()[0]
	check(full.level == 1.0 and is_equal_approx(full.turns_per_second, 5.0), "20 s later at full speed (%.1f turns a second)" % full.turns_per_second)
	check(full.disc.visible and full.blurred == 1.0 and full.blades.all(func(b): return b.transparency == 1.0), "its blades are blurred")
	var angle: float = full.angle
	await pass_time(0.05)
	check(absf(fposmod(driver.get_rotors()[0].angle - angle, 1.0) - 0.25) < 0.01, "a quarter of a turn in 0.05 s")

	print("== published rates and angles")
	heli.articulatedParametersArray = [_part(MAIN, RATE, PI), _part(TAIL, AZIMUTH, 1.0)]
	await until(func(): return driver._rotors[0].rate >= 0.0)
	await pass_time(2.5)
	var slow: Dictionary = driver.get_rotors()[0]
	check(is_equal_approx(slow.turns_per_second, 0.5) and slow.blurred == 0.0 and not slow.disc.visible, "pi rad/s: half a turn a second, sharp blades (%.2f)" % slow.turns_per_second)
	var still := skeleton.get_bone_pose_rotation(1)
	await pass_time(0.1)
	check(skeleton.get_bone_pose_rotation(1).is_equal_approx(still), "a published angle holds the tail rotor")
	check(is_equal_approx((skeleton.get_bone_rest(1).basis.get_rotation_quaternion().inverse() * still).get_angle(), 1.0), "at that angle")
	heli.articulatedParametersArray = []
	await until(func(): return driver._rotors[0].rate < 0.0)

	print("== dust")
	await pass_time(20.0)
	heli.spatial = _spatial(4.0)
	await settle(func(): return _far(entity) > 3.9)
	await pass_time(3.0)
	var wash := driver.get_wash()
	check(wash != null and wash.kind == RotorWash.Kind.DUST and wash.amount > 0.9, "3 m above sand: a lot of dust (%.2f)" % (wash.amount if wash != null else -1.0))
	if wash == null:
		return
	check(wash.raised > 100 and wash.visible and wash.get_parent() == _manager, "%d puffs" % wash.raised)
	var before := wash.raised
	await pass_time(1.0)
	var in_second := wash.raised - before
	ground.what = "grass"
	await pass_time(1.0)
	check(wash.amount > 0.05 and wash.amount < 0.4, "above grass: a little (%.2f)" % wash.amount)
	ground.what = "water"
	await pass_time(1.0)
	check(wash.kind == RotorWash.Kind.SPRAY and WaterWash.count() == 1, "above water: spray, and a mark on the water")
	ground.what = "sand"
	await pass_time(1.0)
	check(WaterWash.count() == 0, "the mark goes with it")
	before = wash.raised
	_manager.rotor_wash = 0.0
	await pass_time(0.5)
	check(wash.raised == before and wash.amount == 0.0, "rotor_wash 0: none")
	_manager.rotor_wash = 1.0
	heli.spatial = _spatial(80.0)
	await settle(func(): return _far(entity) > 79.0)
	await pass_time(1.0)
	before = wash.raised
	await pass_time(1.0)
	check(wash.raised == before and driver.height > 70.0, "80 m high: none (%.0f m, %d puffs a second below)" % [driver.height, in_second])

	print("== in flight without an engine state, and shot down")
	heli.powerPlantOn = false
	await until(func(): return not driver._power)
	await pass_time(3.0)
	check(driver.get_rotors()[0].level == 1.0, "in the air the rotors turn whatever powerPlantOn says")
	_manager.rotors_turn_in_flight = false
	await pass_time(3.0)
	check(driver.get_rotors()[0].level < 1.0, "unless rotors_turn_in_flight is off")
	_manager.rotors_turn_in_flight = true
	heli.damageState = SenRprEnumerationsV20.DamageStatusEnum32.destroyed
	heli.spatial = _spatial(1.0)
	await settle(func(): return _far(entity) < 1.1)
	await pass_time(40.0)
	check(driver.get_rotors().all(func(r): return r.level == 0.0), "a wreck on the ground: they stand")

	print("== wheels on a wet runway")
	heli.damageState = SenRprEnumerationsV20.DamageStatusEnum32.noDamage
	var weather := GroundWeather.new()
	weather.fixed_wetness = 1.0
	weather.fixed_puddles = 0.5
	root.add_child(weather)
	ground.what = "asphalt"
	var spray := func() -> bool: return entity.effects.get_state().get("wheel_spray", false)
	check(await _roll(heli, 25.0, 8.0, spray), "at 25 m/s: spray behind them")
	check(entity.effects.get_trails("wheel_spray")[0].emitting, "its trail emits")
	check(await _roll(heli, 3.0, 8.0, func(): return not spray.call()), "taxiing: none")
	weather.fixed_wetness = 0.0
	weather.fixed_puddles = 0.0
	check(not await _roll(heli, 25.0, 3.0, spray), "a dry runway: none")
	weather.queue_free()
	heli.spatial = _spatial(1.0)
	await settle(func(): return _far(entity) < 1.1)

	print("== several computers, and the end")
	heli.powerPlantOn = true
	await until(func(): return driver._power and not driver._destroyed)
	await pass_time(25.0)
	driver.follow_motion(100.05)
	await pass_time(0.02)
	check(is_equal_approx(driver.shared_motion(), 100.05) and absf(driver.get_rotors()[0].angle - 0.25) < 0.001, "it stands as on the main computer")
	heli.spatial = _spatial(4.0)
	await settle(func(): return _far(entity) > 3.9)
	await pass_time(2.0)
	heli.unpublish()
	check(await until(func(): return _manager.find_entity("heli") == null), "the helicopter goes")
	check(is_instance_valid(wash) and wash.is_inside_tree(), "its dust stays")
	await pass_time(13.0)
	check(not is_instance_valid(wash), "and is gone when it has settled")
	IrisTime.release()
	_manager.queue_free()
	await process_frame


## The helicopter runs along the ground until something is so; false: it was not within `seconds`.
func _roll(heli: Object, speed: float, seconds: float, condition: Callable) -> bool:
	for i in roundi(seconds / 0.05):
		heli.spatial = _spatial(1.0, speed * i * 0.05, speed)
		await pass_time(0.05)
		if condition.call():
			return true
	return false


## How high the entity is shown above the origin (m).
func _far(entity: SenEntity) -> float:
	return Vector3(entity.ecef[0] - _at[0], entity.ecef[1] - _at[1], entity.ecef[2] - _at[2]).length()


# ------------------------------------------------------------------------------------------------ the model

## A box from `from` to `to`, cut into 12 along its longest side.
static func _box(to: SurfaceTool, from: Vector3, until_: Vector3, bone := -1) -> void:
	var size := until_ - from
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.subdivide_width = 12 if size.x > 1.0 else 0
	mesh.subdivide_depth = 12 if size.z > 1.0 else 0
	mesh.subdivide_height = 12 if size.y > 1.0 else 0
	var arrays := mesh.get_mesh_arrays()
	for i in arrays[Mesh.ARRAY_INDEX]:
		to.set_normal(arrays[Mesh.ARRAY_NORMAL][i])
		if bone >= 0:
			to.set_bones(PackedInt32Array([bone, 0, 0, 0]))
			to.set_weights(PackedFloat32Array([1, 0, 0, 0]))
		to.add_vertex(arrays[Mesh.ARRAY_VERTEX][i] + (from + until_) * 0.5)


## Nose on -Z, up +Y; it stands on y = -1.
func _write_model(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	var heli := Node3D.new()
	heli.name = "heli"
	var parts: Array[Node] = []
	var add := func(node: Node3D, node_name: String, at: Vector3, tool: SurfaceTool) -> void:
		node.name = node_name
		node.position = at
		(node as MeshInstance3D).mesh = tool.commit()
		heli.add_child(node)
		parts.append(node)
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	_box(tool, Vector3(-0.8, -1, -3), Vector3(0.8, 1, 3))
	add.call(MeshInstance3D.new(), "body", Vector3.ZERO, tool)
	tool = SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	_box(tool, Vector3(-0.3, -0.2, -0.3), Vector3(0.3, 0.1, 0.3))
	_box(tool, Vector3(0.3, 0, -0.15), Vector3(5, 0.05, 0.15))
	_box(tool, Vector3(-5, 0, -0.15), Vector3(-0.3, 0.05, 0.15))
	add.call(MeshInstance3D.new(), "mast", Vector3(0, 2, 0), tool)
	tool = SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	_box(tool, Vector3(-0.08, -0.08, -0.1), Vector3(0.08, 0.08, 0.1))
	_box(tool, Vector3(-0.08, -1, -0.02), Vector3(0.08, 1, 0.02))
	add.call(MeshInstance3D.new(), "screw", Vector3(0, 0, -3.2), tool)
	var skeleton := Skeleton3D.new()
	skeleton.name = "Armature"
	heli.add_child(skeleton)
	skeleton.add_bone("root")
	skeleton.add_bone("tail")
	skeleton.set_bone_parent(1, 0)
	skeleton.set_bone_rest(1, Transform3D(Basis(), Vector3(0.9, 0.5, 2.8)))
	skeleton.reset_bone_poses()
	tool = SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	_box(tool, Vector3(0.85, 0.42, 2.72), Vector3(0.95, 0.58, 2.88), 1)
	_box(tool, Vector3(0.88, -0.3, 2.74), Vector3(0.92, 1.3, 2.86), 1)
	var tail := MeshInstance3D.new()
	tail.name = "tail_mesh"
	tail.mesh = tool.commit()
	var skin := Skin.new()
	skin.add_named_bind("root", Transform3D.IDENTITY)
	skin.add_named_bind("tail", Transform3D(Basis(), Vector3(0.9, 0.5, 2.8)).affine_inverse())
	tail.skin = skin
	skeleton.add_child(tail)
	tail.skeleton = NodePath("..")
	for node in parts + [skeleton, tail]:
		node.owner = heli
	root.add_child(heli)
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	var error := document.append_from_scene(heli, state)
	if error == OK:
		error = document.write_to_filesystem(state, dir.path_join("heli.glb"))
	check(error == OK, "heli.glb written (%s)" % error_string(error))
	heli.free()
	var f := FileAccess.open(dir.path_join("model.yaml"), FileAccess.WRITE)
	f.store_string("""irisModel: 1
description: "Test helicopter"
file: heli.glb
transform:
  forward: -Z
  up: +Y
rotors:
  - {kind: main_rotor, node: mast, rpm: 300}
  - {kind: tail_rotor, bone: tail}
  - {kind: propeller, node: screw}
""")
	f.close()
