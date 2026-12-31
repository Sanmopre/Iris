extends SceneTree
## Test of the people (PersonDriver, PersonAnimator, PersonGear) of rpr.Lifeform and rpr.Human objects:
##   godot --headless --path project -s res://tests/test_people.gd
## publishes people on a test bus over a floor with a step and checks which model each DIS type shows, what a person does for every
## attribute (speed, stanceCode, damageState, weapon states, complianceState, flashLightsOn), that its feet do not slide and stand on
## the ground, and that another computer that follows shows the same step.

const Stance := SenRprEnumerationsV20.StanceCodeEnum32
const Weapon := SenRprEnumerationsV20.WeaponStateEnum32
const Damage := SenRprEnumerationsV20.DamageStatusEnum32
const Compliance := SenRprEnumerationsV20.ComplianceStateEnum32
const TIMEOUT := 20.0
const BUS := "test.people"
const LLA := [40.41, -3.71, 700.0]
const RATE := 20.0

var _failures := 0
var _georeference: CesiumGeoreference
var _manager: BaseEntityManager
var _camera: Camera3D
var _origin := PackedFloat64Array()
var _east := Vector3.ZERO
var _north := Vector3.ZERO
var _up := Vector3.ZERO
var _people := {} # name -> {object, at (Vector3 east north up), velocity, heading}
var _published_at := 0.0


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
		_publish()
		await process_frame
	return true


func seconds(time: float) -> void:
	await until(func(): return false, time)


func run() -> void:
	_check_models()
	_build_world()
	await _check_acts()
	await _check_steps()
	await _check_ground()
	await _check_out_of_view()
	await _check_following()
	for person in _people.values():
		person.object.unpublish()
	_manager.queue_free()
	print("== %s" % ("PASS" if _failures == 0 else "%d FAILURES" % _failures))
	quit(1 if _failures > 0 else 0)


# ------------------------------------------------------------------------------------------- which model

func _check_models() -> void:
	print("== models of DIS types")
	_manager = BaseEntityManager.new()
	_manager.verbose = false
	var models: Dictionary[String, String] = {}
	var registry := IrisModelRegistry.shared()
	var missing := []
	for mapping in IrisModelDefinition.read_yaml("res://config/entity_mappings.yaml").entityMappings:
		for code in mapping.disCodeList:
			models[code] = mapping.model
			if str(code).begins_with("3:") and not registry.has_model(mapping.model) and not registry.get_sets().has(mapping.model):
				missing.append(mapping.model)
	_manager.entity_models = models
	check(missing.is_empty(), "every person of entity_mappings.yaml is a model or a set (missing: %s)" % [missing])
	var expected := {"3:1:198:11:0:0:0": "people_soldier", "3:1:198:11:5:0:0": "people_soldier", "3:1:225:73:0:0:0": "people_police", "3:1:71:50:0:0:0": "people_police",
		"3:1:198:132:0:0:0": "people_firefighter", "3:1:198:131:0:0:0": "people_paramedic", "3:1:198:130:0:0:0": "people", "3:1:198:130:0:0:160": "people_woman",
		"3:1:198:130:0:0:130": "people_girl", "3:1:0:130:0:0:30": "people_boy", "1:2:225:1:3:9:9": "f16", "3:1:198:200:0:0:0": ""}
	for code in expected:
		check(_manager.model_for_dis(code) == expected[code], "%s: %s" % [code, _manager.model_for_dis(code)])
	var unfit := []
	for set_name in registry.get_sets():
		for model in registry.get_sets()[set_name]:
			var definition := registry.get_definition(model)
			if definition.raw.has("person") and not definition.raw.person.has("hips"):
				unfit.append(model)
	check(unfit.is_empty() and registry.get_sets().people.size() > 30, "%d people in the street" % registry.get_sets().people.size())


# ------------------------------------------------------------------------------------------- a floor and Sen

func _build_world() -> void:
	_origin = CesiumGeoreference.lla_to_ecef(LLA[0], LLA[1], LLA[2])
	var lat := deg_to_rad(LLA[0])
	var lon := deg_to_rad(LLA[1])
	_east = Vector3(-sin(lon), cos(lon), 0.0)
	_north = Vector3(-sin(lat) * cos(lon), -sin(lat) * sin(lon), cos(lat))
	_up = Vector3(cos(lat) * cos(lon), cos(lat) * sin(lon), sin(lat))
	_georeference = CesiumGeoreference.new()
	_georeference.set_ecef_x(_origin[0])
	_georeference.set_ecef_y(_origin[1])
	_georeference.set_ecef_z(_origin[2])
	root.add_child(_georeference)
	_box(Vector3(200, 1, 200), Vector3(0, 0, -0.5))
	_box(Vector3(4, 20, 0.3), Vector3(50, 0, 0.15)) # a pavement 0.3 m high
	var heights := HatHotService.new()
	heights.georeference = _georeference
	root.add_child(heights)
	_camera = Camera3D.new()
	root.add_child(_camera)
	_camera.current = true
	_manager.georeference = _georeference
	root.add_child(_manager)


## A box of `size` (east, north, up) around a point.
func _box(size: Vector3, at: Vector3) -> void:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(size.x, size.z, size.y)
	body.add_child(shape)
	root.add_child(body)
	var turn := _georeference.get_tx_ecef_to_engine().basis
	body.global_transform = Transform3D(Basis(turn * _east, turn * _up, -(turn * _north)), turn * _axis(at))


func _axis(local: Vector3) -> Vector3:
	return _east * local.x + _north * local.y + _up * local.z


func _person(person_name: String, at: Vector3, velocity := Vector3.ZERO, attributes := {}, type := [3, 1, 198, 130]) -> PersonDriver:
	var object := SenRprPhysicalV20.HumanBase.new(person_name)
	_people[person_name] = {"object": object, "at": at, "velocity": velocity, "heading": Vector3(0, 1, 0), "since": Time.get_ticks_usec()}
	var values := {
		"entityType": {"entityKind": type[0], "domain": type[1], "countryCode": type[2], "category": type[3], "subcategory": 0,
				"specific": 0, "extra": 0},
		"entityIdentifier": {"federateIdentifier": {"siteID": 1, "applicationID": 1}, "entityNumber": _people.size()},
		"spatial": _spatial(_people[person_name])}
	values.alternateEntityType = values.entityType
	values.merge(attributes)
	object.publish(BUS, values)
	await until(func(): return _driver(person_name) != null and _driver(person_name).animator != null)
	return _driver(person_name)


func _driver(person_name: String) -> PersonDriver:
	var entity := _manager.find_entity(person_name)
	return entity.behaviour as PersonDriver if entity != null else null


func _publish() -> void:
	var time := Time.get_ticks_usec() * 1e-6
	if time - _published_at < 1.0 / RATE:
		return
	_published_at = time
	for person in _people.values():
		person.object.spatial = _spatial(person)


func _spatial(person: Dictionary) -> Dictionary:
	var at := _axis(person.at + person.velocity * (Time.get_ticks_usec() - person.since) * 1e-6)
	var velocity := _axis(person.velocity)
	var heading: Vector3 = person.heading
	var orientation := IrisEffectsDemo._orientation(_axis(heading), _axis(Vector3(heading.y, -heading.x, 0)), -_up)
	return {"key": 1, "type": "", "value": {"isFrozen": false,
		"worldLocation": {"x": _origin[0] + at.x, "y": _origin[1] + at.y, "z": _origin[2] + at.z}, "orientation": orientation,
		"velocityVector": {"xVelocity": velocity.x, "yVelocity": velocity.y, "zVelocity": velocity.z}}}


## The person goes on from where it is with another velocity.
func _go(person_name: String, velocity: Vector3) -> void:
	var person: Dictionary = _people[person_name]
	person.at += person.velocity * (Time.get_ticks_usec() - person.since) * 1e-6
	person.since = Time.get_ticks_usec()
	person.velocity = velocity


# ------------------------------------------------------------------------------------------- what it does

func _check_acts() -> void:
	print("== acts")
	if not await until(func(): return root.get_node_or_null(^"Sen") != null and root.get_node(^"Sen").is_running()):
		check(false, "the Sen kernel runs")
		return
	var subscription: SenSubscription = root.get_node(^"Sen").open("SELECT * FROM %s" % BUS)
	subscription.object_added.connect(_manager.add_object)
	subscription.object_removed.connect(_manager.remove_object)
	var person := await _person("actor", Vector3.ZERO)
	check(person != null, "a person of rpr.Human is shown by a PersonDriver")
	if person == null:
		return
	var object = _people.actor.object
	await seconds(0.3)
	check(person.get_state().act == "WALK" and person.get_state().speed == 0.0, "stands")
	for step in [[1.3, "WALK"], [3.5, "RUN"], [0.0, "WALK"]]:
		_go("actor", Vector3(0, step[0], 0))
		check(await until(func(): return person.get_state().act == step[1] and absf(person.get_state().speed - step[0]) < 0.25, 5.0),
				"%.1f m/s: %s" % [step[0], person.get_state()])
	_go("actor", Vector3(0, -1.0, 0))
	check(await until(func(): return person.get_state().backwards, 5.0), "steps back")
	_go("actor", Vector3.ZERO)
	var stances := {Stance.kneeling: "KNEEL", Stance.prone: "PRONE", Stance.crawling: "PRONE", Stance.squatting: "SQUAT",
		Stance.crouching: "CROUCH", Stance.sitting: "SIT", Stance.swimming: "SWIM", Stance.jumping: "JUMP", Stance.parachuting: "PARACHUTE",
		Stance.uprightStandingStill: "LAND", Stance.uprightWalking: "WALK"}
	for stance in stances:
		object.stanceCode = stance
		check(await until(func(): return person.get_state().act == stances[stance], 3.0), "stanceCode %s: %s" % [
				Stance.find_key(stance), person.get_state().act])
	var arms := [["primaryWeaponState", Weapon.firingPosition, "rifle_aim"], ["primaryWeaponState", Weapon.deployed, "rifle_low"],
		["primaryWeaponState", Weapon.noWeapon, ""], ["secondaryWeaponState", Weapon.firingPosition, "pistol_aim"],
		["secondaryWeaponState", Weapon.noWeapon, ""], ["complianceState", Compliance.surrender, "arms_up"],
		["complianceState", Compliance.detained, "arms_back"], ["complianceState", 0, ""], ["flashLightsOn", true, "lamp"],
		["flashLightsOn", false, ""]]
	for arm in arms:
		object.set(arm[0], arm[1])
		check(await until(func(): return person.get_state().arms == arm[2], 3.0), "%s %s: arms '%s'" % [arm[0], arm[1], person.get_state().arms])
	object.primaryWeaponState = Weapon.firingPosition
	await seconds(0.8)
	var rifle: Node3D = person.gear.get_node("Rifle") if person.gear.has_node("Rifle") else null
	check(rifle != null and rifle.visible, "a rifle in the hands")
	if rifle != null:
		var ahead := -person.entity.global_basis.z
		check(rifle.global_basis.z.normalized().angle_to(ahead) < 0.05, "it points ahead (%.3f rad)" % rifle.global_basis.z.angle_to(ahead))
		for side in ["L", "R"]:
			var palm: Vector3 = rifle.global_transform.affine_inverse() * (person.animator.skeleton.global_transform * person.animator.palm(side))
			check(palm.distance_to(Vector3(0, 0.044, 0.25) if side == "L" else Vector3(-0.018, 0.005, -0.012)) < 0.05, "%s hand on it (%s)" % [side, palm])
	object.primaryWeaponState = Weapon.noWeapon
	object.damageState = Damage.moderateDamage
	check(await until(func(): return person.get_state().act == "HURT", 3.0), "moderateDamage: limps")
	object.damageState = Damage.destroyed
	check(await until(func(): return person.get_state().act == "DEAD", 3.0), "destroyed: falls")
	check(not person.entity.effects.get_state().get("fire", false), "and does not burn")
	await seconds(3.0)
	var head := person.animator.skeleton.global_transform * person.animator.pose("Head").origin
	check((head - person.entity.global_position).dot(_engine_up()) < 0.45, "lies on the ground")


func _engine_up() -> Vector3:
	return (_georeference.get_tx_ecef_to_engine().basis * _up).normalized()


# ------------------------------------------------------------------------------------------- the feet

## The foot that carries the weight stays where it is on the ground.
func _check_steps() -> void:
	print("== steps")
	for speed in [1.0, 1.5, 3.5]:
		var id := "walker%d" % int(speed * 10)
		var person := await _person(id, Vector3(-10 - speed, -20, 0), Vector3(0, speed, 0))
		if person == null:
			check(false, "%s shown" % id)
			continue
		await seconds(1.0)
		var slide := 0.0
		var time := 0.0
		var last := {}
		var last_at := Time.get_ticks_usec()
		var lowest := INF
		var start := Time.get_ticks_msec()
		while Time.get_ticks_msec() - start < 3000:
			_look_at(person)
			_publish()
			await process_frame
			var now := Time.get_ticks_usec()
			var feet := {}
			for side in ["L", "R"]:
				var toe := person.animator.skeleton.global_transform * person.animator.pose(side + " Toe0").origin
				feet[side] = toe
			var up := _engine_up()
			var side := "L" if feet.L.dot(up) < feet.R.dot(up) else "R"
			lowest = minf(lowest, (feet[side] - person.entity.global_position).dot(up))
			# On the ground: the lower foot, near the lowest it gets
			if last.has(side) and (feet[side] - person.entity.global_position).dot(up) < lowest + 0.015:
				var moved: Vector3 = feet[side] - last[side]
				slide += (moved - up * moved.dot(up)).dot(-person.entity.global_basis.z)
				time += (now - last_at) * 1e-6
			last = feet
			last_at = now
		var share: float = absf(slide / maxf(time, 1e-3)) / speed
		check(time > 0.5 and share < 0.15, "%.1f m/s: the standing foot slides at %.0f %% of the speed (%.1f s on the ground)" % [speed, share * 100.0, time])


## The camera 6 m from a person, turned to them or away.
func _look_at(person: PersonDriver, away := false) -> void:
	var up := _engine_up()
	var at := person.entity.global_position
	var from := at + up.cross(Vector3.RIGHT).normalized() * 6.0 + up * 1.5
	_camera.look_at_from_position(from, from * 2.0 - at if away else at, up)


## Whom no camera sees gets few poses, but walks on and has the right one as soon as they are seen again.
func _check_out_of_view() -> void:
	print("== out of view")
	var person := await _person("passer", Vector3(-30, -20, 0), Vector3(0, 1.4, 0))
	if person == null:
		check(false, "passer shown")
		return
	var poses := []
	var phases := []
	for away in [false, true, false]:
		var frames := 0
		var before := 0
		var start := Time.get_ticks_msec()
		while Time.get_ticks_msec() - start < 1500:
			_look_at(person, away)
			_camera.global_position += -_camera.global_basis.z * (20.0 if away else 0.0)
			_publish()
			await process_frame
			if frames == 0:
				before = person.get_state().poses - (0 if away else 1)
			frames += 1
		poses.append([person.get_state().poses - before, frames])
		phases.append(person.get_state().phase)
	check(poses[0][0] >= poses[0][1] - 1 and poses[2][0] >= poses[2][1] - 1, "seen: a pose in every frame (%s)" % [poses])
	check(poses[1][0] >= 8 and poses[1][0] <= 16, "not seen: 8 a second (%d in 1.5 s)" % poses[1][0])
	check(phases[0] != phases[1], "and the steps go on")


func _check_ground() -> void:
	print("== ground")
	var person := await _person("climber", Vector3(50, 0, 0.9)) # the host is wrong by 0.6 m
	check(await until(func(): return person.get_state().on_ground and absf(person.get_state().lift + 0.6) < 0.03, 5.0),
			"stands on the pavement, 0.6 m under the host's height (%s)" % person.get_state().lift)
	var roof := await _person("roof", Vector3(30, 0, 8.0))
	await seconds(0.5)
	check(roof.get_state().lift == 0.0 and not roof.get_state().on_ground, "8 m above the ground: left there")


func _check_following() -> void:
	print("== several computers")
	var walker := _driver("walker15")
	var situations := _manager.get_situations()
	check(situations.has("motions") and situations.motions.size() == situations.ids.size(), "the step goes with the situations")
	var i: int = situations.ids.find(_manager.find_entity("walker15").sen_object.get_id())
	check(i >= 0 and is_equal_approx(situations.motions[i], walker.shared_motion()), "that of each person")
	check(situations.has("grounds") and situations.grounds.size() == situations.ids.size()
			and is_equal_approx(situations.grounds[i].x, walker.get_state().lift), "and the ground found under each (lift %.3f m)" % situations.grounds[i].x)
	situations.motions[i] = 0.321
	situations.grounds[i] = Vector3(0.137, 1.0, 0.0)
	_manager.follow(situations)
	await seconds(0.3)
	check(absf(walker.get_state().phase - 0.321) < 1e-3, "a computer that follows shows the step it is given")
	check(absf(walker.get_state().lift - 0.137) < 1e-4 and walker.get_state().on_ground,
			"and stands at the height the main computer found (%.3f m)" % walker.get_state().lift)
	_manager.stop_following()
