extends SceneTree
## Test of ships on the water (docs/features/ships.md: ShipHull, ShipMotion, ShipDriver, WakeField's tracks):
##   godot --headless --path project -s res://tests/test_ships.gd
##
## No graphics card is needed: the test gives the height of the water itself (ShipDriver.water_for_tests). It checks
##   - the hulls measured from the ship models that come with Iris;
##   - that the waves it makes keep up with it at any frame rate;
##   - how a hull moves: level and still in calm water, up and down with a long swell, hardly on short waves, rolling at its own pace;
##   - over Sen, for each setting (host, waves, both): that position and heading are always the host's, and whose height, roll and
##     pitch are shown; buoyancy 0; on land; a jump;
##   - that the entity's position follows, which labels, cameras and other computers use.
## The waves themselves (compute shaders) and the trails need a window: test_ship_waves, test_wake.

const TIMEOUT := 10.0
const BUS := "test.ships"
const TYPE := {"entityKind": 1, "domain": 3, "countryCode": 0, "category": 87, "subcategory": 0, "specific": 0, "extra": 0}
const ORIGIN := Vector3(36.58, -4.51, 0.0) # latitude, longitude, height of the water
const HOST_HEIGHT := 1.5
const HOST_ROLL := 5.0
const HOST_PITCH := 2.0
const HEADING := 30.0
const FLEET := ["container_ship", "tanker", "bulk_carrier", "cargo_ship", "ferry", "cruise_ship", "fast_ferry", "tug", "trawler",
	"yacht", "motorboat", "open_boat", "cvn-68"]
const WAVES := BaseEntityManager.ShipControl.WAVES
const HOST := BaseEntityManager.ShipControl.HOST
const BOTH := BaseEntityManager.ShipControl.HOST_AND_WAVES

class Water extends HatHotService:
	var what := "water"
	func surface_id_of(_hit: Dictionary) -> String:
		return what

var _failures := 0
var _time := 0.0
var _manager: BaseEntityManager
var _sea := func(_at: Vector2) -> float: return 0.0 # the water's height at (starboard, bow) of the ship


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


func pass_time(seconds: float) -> void:
	for i in roundi(seconds * 30.0):
		_time += 1.0 / 30.0
		IrisTime.hold(_time)
		await process_frame


func run() -> void:
	_check_hulls()
	_check_wave_steps()
	_check_motion()
	await _check_sen()
	print("== done, failures: %d" % _failures)
	quit(1 if _failures > 0 else 0)


## The waves that a ship makes must keep up with it at any frame rate: if they ran slower, they would stand too high.
func _check_wave_steps() -> void:
	for rate: float in [12.0, 20.0, 24.0, 30.0, 40.0, 50.0, 60.0, 61.0, 144.0]:
		var waited := 0.0
		var waves := 0.0
		var frames := roundi(rate * 10.0)
		var longest := 0.0
		for i in frames:
			waited += 1.0 / rate
			var steps := ShipWaves.steps_for(waited)
			if steps.x > 0:
				waited = 0.0
				waves += steps.x * steps.y
				longest = maxf(longest, steps.y)
		check(absf(waves + waited - frames / rate) < 0.001 and longest <= 1.5 * ShipWaves.STEP + 1e-6,
				"%.0f frames a second: ship waves go on by %.2f s in 10 s, steps of at most %.3f s" % [rate, waves + waited, longest])


func _check_hulls() -> void:
	print("== hulls")
	var box := ShipHull.box(40.0, 8.0, 2.0)
	check(absf(box.length - 40.0) < 1.0 and absf(box.beam - 8.0) < 0.5 and absf(box.draft - 2.0) < 0.05, "a box has its own size: %s" % box)
	check(absf(box.displaced - 640.0) < 40.0, "and pushes 640 m3 of water away (%.0f)" % box.displaced)
	var registry := IrisModelRegistry.new()
	registry.verbose = false
	registry.add_dir("res://models")
	for ship in FLEET:
		var definition := registry.get_definition(ship)
		if definition == null:
			check(false, "%s comes with Iris" % ship)
			continue
		var scene := (load("res://models/%s/%s.glb" % [ship, ship]) as PackedScene).instantiate()
		var hull := ShipHull.measure(ShipDriver._meshes(scene), definition.raw.get("hull", {}))
		scene.free()
		var block := hull.displaced / (hull.length * hull.beam * hull.draft) # how full its shape is
		check(hull.length > 4.0 and hull.beam > 0.08 * hull.length and hull.beam < 0.5 * hull.length and hull.draft > 0.1 and block > 0.25
				and block < 0.95 and hull.metacentric_height > 0.2, "%s: %s, block coefficient %.2f" % [ship, hull, block])


## The motion of a hull on given water for some seconds, 30 steps a second: [highest heave, highest roll, highest pitch] of the last half.
func _sail(motion: ShipMotion, seconds: float, water: Callable) -> Vector3:
	var most := Vector3.ZERO
	var heights := PackedFloat32Array()
	heights.resize(ShipHull.COLUMNS)
	for step in int(seconds * 30.0):
		for i in ShipHull.COLUMNS:
			heights[i] = water.call(motion.hull.column_at[i], step / 30.0)
		motion.advance(heights, 1.0 / 30.0, 0.0, 0.0)
		if step > seconds * 15.0:
			most = most.max(Vector3(absf(motion.heave), absf(motion.roll), absf(motion.pitch)))
	return most


func _check_motion() -> void:
	print("== motion")
	var hull := ShipHull.box(60.0, 12.0, 3.0)
	var calm := _sail(ShipMotion.new(hull), 20.0, func(_p, _t): return 0.0)
	check(calm.length() < 0.01, "in calm water it lies still (%s)" % calm)
	var higher := ShipMotion.new(hull)
	_sail(higher, 30.0, func(_p, _t): return 0.8)
	check(absf(higher.heave - 0.8) < 0.02, "it floats up with the water (%.2f of 0.80 m)" % higher.heave)
	var wave := func(length: float, along: bool) -> Callable:
		var k := TAU / length
		var omega := sqrt(9.81 * k)
		return func(p: Vector2, t: float): return sin((p.y if along else p.x) * k - omega * t)
	var swell := _sail(ShipMotion.new(hull), 90.0, wave.call(600.0, true))
	check(swell.x > 0.8 and swell.x < 1.25, "a long swell of 1 m lifts it as much (%.2f m)" % swell.x)
	check(swell.z > 0.004 and swell.z < 0.03, "and tips it with its slope (%.2f degrees)" % rad_to_deg(swell.z))
	var chop := _sail(ShipMotion.new(hull), 60.0, wave.call(15.0, true))
	check(chop.x < 0.15 and chop.z < 0.02, "on waves of 15 m it hardly moves (%.2f m, %.2f degrees)" % [chop.x, rad_to_deg(chop.z)])
	var beam := _sail(ShipMotion.new(hull), 90.0, wave.call(90.0, false))
	check(beam.y > deg_to_rad(2.0) and beam.y < deg_to_rad(35.0), "waves from the side roll it (%.1f degrees)" % rad_to_deg(beam.y))
	# left alone after a push it rolls at its own pace and comes to rest
	var pushed := ShipMotion.new(hull)
	pushed.roll = 0.15
	var still := PackedFloat32Array()
	still.resize(ShipHull.COLUMNS)
	var turns := 0
	var before := 1.0
	for i in 60 * 30:
		pushed.advance(still, 1.0 / 30.0, 0.0, 0.0)
		if i < 30 * 30 and signf(pushed.roll) != before:
			before = signf(pushed.roll)
			turns += 1
	check(turns >= 3 and turns <= 20 and absf(pushed.roll) < 0.03, "after a push it rolls out (%d times over in 30 s, then %.1f degrees)" % [turns, rad_to_deg(pushed.roll)])
	var wild := ShipMotion.new(ShipHull.box(5.0, 1.8, 0.4))
	var worst := _sail(wild, 60.0, func(p: Vector2, t: float): return 3.0 * sin(p.y * 0.4 - 2.0 * t) + 2.0 * sin(p.x + 3.1 * t))
	check(worst.is_finite() and worst.x < 12.0, "a small boat in a wild sea keeps its numbers (%s)" % worst)


func _spatial(speed := 0.0, east := 0.0) -> Dictionary:
	var at := CesiumGeoreference.lla_to_ecef(ORIGIN.x, ORIGIN.y, ORIGIN.z + HOST_HEIGHT)
	var lat := deg_to_rad(ORIGIN.x)
	var lon := deg_to_rad(ORIGIN.y)
	var up := Vector3(cos(lat) * cos(lon), cos(lat) * sin(lon), sin(lat))
	var north := Vector3(-sin(lat) * cos(lon), -sin(lat) * sin(lon), cos(lat))
	var e := Vector3(-sin(lon), cos(lon), 0.0)
	var h := deg_to_rad(HEADING)
	var ahead := north * cos(h) + e * sin(h)
	var right := e * cos(h) - north * sin(h)
	var pitch := deg_to_rad(HOST_PITCH)
	var roll := deg_to_rad(HOST_ROLL)
	var bow := ahead * cos(pitch) + up * sin(pitch)
	var top := up * cos(pitch) - ahead * sin(pitch)
	var starboard := right * cos(roll) - top * sin(roll)
	var euler := SenDeadReckoner.euler_from_quat(Basis(bow, starboard, bow.cross(starboard)).get_rotation_quaternion())
	return {"key": 4, "type": "", "value": {"isFrozen": false,
		"worldLocation": {"x": at[0] + e.x * east, "y": at[1] + e.y * east, "z": at[2] + e.z * east},
		"orientation": {"psi": euler.x, "theta": euler.y, "phi": euler.z},
		"velocityVector": {"xVelocity": ahead.x * speed, "yVelocity": ahead.y * speed, "zVelocity": ahead.z * speed},
		"accelerationVector": {"xAcceleration": 0.0, "yAcceleration": 0.0, "zAcceleration": 0.0},
		"angularVelocity": {"xAngularVelocity": 0.0, "yAngularVelocity": 0.0, "zAngularVelocity": 0.0}}}


## Someone whom the host has put on the deck: the ship is 0.9 m lower than the host has it, rolled and pitched by the sea.
func _check_deck(ship: SenEntity, driver: ShipDriver, water: HatHotService) -> void:
	print("== on its deck")
	water.entity_manager = _manager
	var told: Dictionary = _spatial().value
	var host := CollisionService.Pose.new(PackedFloat64Array([told.worldLocation.x, told.worldLocation.y, told.worldLocation.z]),
		_axes(Vector3(told.orientation.psi, told.orientation.theta, told.orientation.phi)))
	# The deck amidships, from the model
	var deck := {}
	var along := 0.0
	for z in [0.0, 2.0, -2.0, 4.0, -4.0]:
		deck = ModelRays.hit(ship, Vector3(0, 30, z), Vector3(0, driver.hull.waterline - 1.0, z))
		along = z
		if not deck.is_empty():
			break
	check(not deck.is_empty(), "the trawler has a deck")
	if deck.is_empty():
		return
	var spot := Vector3(0, float(deck.position.y), along)
	var feet := host.point(spot)
	var person := SenRprPhysicalV20.HumanBase.new("sailor")
	var human := {"entityKind": 3, "domain": 1, "countryCode": 0, "category": 0, "subcategory": 0, "specific": 0, "extra": 0}
	person.publish(BUS, {"entityType": human, "alternateEntityType": human,
		"spatial": {"key": 0, "type": "", "value": {"isFrozen": false, "worldLocation": {"x": feet[0], "y": feet[1], "z": feet[2]},
			"orientation": told.orientation}},
		"entityIdentifier": {"federateIdentifier": {"siteID": 1, "applicationID": 1}, "entityNumber": 2}})
	check(await until(func(): return _manager.find_entity("sailor") != null), "a sailor whom the host has put on it")
	var sailor := _manager.find_entity("sailor")
	if sailor == null:
		return
	await pass_time(1.5)
	var shown := CollisionService.Pose.new(ship.ecef, CollisionService.axes_of(ship))
	var wanted := shown.point(spot)
	var off := CollisionService.between(wanted, sailor.ecef).length()
	var left := CollisionService.between(feet, sailor.ecef).length()
	check(off < 0.03 and left > 0.3, "stands on the deck as it is shown, %.2f m from where the host has him (%.3f m off the deck)" % [left, off])
	var mast: Vector3 = CollisionService.axes_of(sailor).y
	check(mast.angle_to(shown.basis.y) < deg_to_rad(0.2), "and leans with the ship (%.2f degrees off)" % rad_to_deg(mast.angle_to(shown.basis.y)))
	var height := water.query_entity("sailor")
	check(height.valid and absf(float(height.hat)) < 0.05, "his height above the ground counts from the deck (%.2f m)" % float(height.hat if height.valid else NAN))
	water.ship_decks = false
	var sea := water.query_entity("sailor")
	check(sea.valid and float(sea.hat) > 0.5, "with ship_decks off from the sea floor of the test (%.2f m)" % float(sea.hat if sea.valid else NAN))
	water.ship_decks = true
	# A host that asks for the deck's height puts its aircraft on the deck as shown: it must not be lifted a second time
	var asked := water.query_geodetic(sailor.get_lla()[0], sailor.get_lla()[1], sailor.get_lla()[2] + 5.0)
	check(asked.valid and absf(float(asked.hot) - float(sailor.get_lla()[2])) < 0.05, "a host that asks hears the height of the deck as shown")
	for i in 5:
		water.query_geodetic(sailor.get_lla()[0], sailor.get_lla()[1], sailor.get_lla()[2] + 5.0)
		await pass_time(0.5)
	check(CollisionService.between(feet, sailor.ecef).length() < 0.01, "and while it asks, nothing on that deck is carried")
	_manager.deck_carry = BaseEntityManager.DeckCarry.ALWAYS
	await pass_time(0.1)
	check(CollisionService.between(shown.point(spot), sailor.ecef).length() < 0.05, "unless deck_carry says always")
	_manager.deck_carry = BaseEntityManager.DeckCarry.AUTO
	await pass_time(7.0)
	check(CollisionService.between(shown.point(spot), sailor.ecef).length() < 0.05, "some seconds after its last question it is carried again")
	# Above the deck: a helicopter that hovers 10 m over it is not the ship's to move
	var high := host.point(spot + Vector3(0, 10, 0))
	person.spatial = {"key": 0, "type": "", "value": {"isFrozen": false, "worldLocation": {"x": high[0], "y": high[1], "z": high[2]},
		"orientation": told.orientation}}
	await pass_time(1.5)
	check(CollisionService.between(high, sailor.ecef).length() < 0.01, "10 m above the deck he is where the host has him")
	_manager.ship_height = HOST
	_manager.ship_rotation = HOST
	person.spatial = {"key": 0, "type": "", "value": {"isFrozen": false, "worldLocation": {"x": feet[0], "y": feet[1], "z": feet[2]},
		"orientation": told.orientation}}
	await pass_time(3.0)
	check(CollisionService.between(feet, sailor.ecef).length() < 0.01 and driver.host_pose == null, "a ship as the host has it carries nothing off")
	_manager.ship_height = WAVES
	_manager.ship_rotation = WAVES
	person.unpublish()
	await until(func(): return _manager.find_entity("sailor") == null)
	await pass_time(3.0)


## The frame of an entity (right, up, back) from its RPR angles.
static func _axes(o: Vector3) -> Basis:
	var e := SenEntity.new()
	e.orientation = o
	var axes := CollisionService.axes_of(e)
	e.free()
	return axes


func _check_sen() -> void:
	print("== a ship over Sen")
	var sen := root.get_node_or_null(^"Sen") as SenClient
	if sen == null or not sen.is_running():
		check(false, "the Sen kernel is running")
		return
	var georeference := CesiumGeoreference.new()
	root.add_child(georeference)
	var at := CesiumGeoreference.lla_to_ecef(ORIGIN.x, ORIGIN.y, ORIGIN.z)
	georeference.set_ecef_x(at[0])
	georeference.set_ecef_y(at[1])
	georeference.set_ecef_z(at[2])
	var frame := ShoreField._enu_at(at)
	var to_engine := georeference.get_tx_ecef_to_engine().basis
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var slab := BoxShape3D.new()
	slab.size = Vector3(4000, 2, 4000)
	shape.shape = slab
	shape.position.y = -1.0
	body.add_child(shape)
	body.transform = Transform3D(Basis(to_engine * frame[0], to_engine * frame[2], to_engine * -frame[1]), Vector3.ZERO)
	root.add_child(body)
	var water := Water.new()
	water.georeference = georeference
	root.add_child(water)
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.make_current()
	ShipDriver.water_for_tests = func(_entity, points: PackedVector2Array) -> PackedFloat32Array:
		var out := PackedFloat32Array()
		for p in points:
			out.append(_sea.call(p))
		return out
	_manager = BaseEntityManager.new()
	_manager.georeference = georeference
	_manager.model_registry = IrisModelRegistry.new()
	_manager.model_registry.verbose = false
	_manager.model_registry.threaded = false
	_manager.model_registry.add_dir("res://models")
	_manager.entity_models = {"1:3:0:87:0:0:0": "trawler"} as Dictionary[String, String]
	_manager.bus = BUS
	_manager.verbose = false
	_manager.smoothing = false
	root.add_child(_manager)
	var ship := SenRprPhysicalV20.SurfaceVesselBase.new("trawler")
	ship.publish(BUS, {"entityType": TYPE, "alternateEntityType": TYPE, "spatial": _spatial(),
		"entityIdentifier": {"federateIdentifier": {"siteID": 1, "applicationID": 1}, "entityNumber": 1}})
	check(await until(func(): return _manager.find_entity("trawler") != null), "the ship is shown")
	var entity := _manager.find_entity("trawler")
	if entity == null:
		return
	var driver := entity.behaviour as ShipDriver
	check(driver != null, "rpr.SurfaceVessel has a ShipDriver")
	if driver == null:
		return
	_time = IrisTime.now()
	await until(func(): return driver._hull_key.is_empty() and driver.hull != null)
	await pass_time(1.0)
	var state := driver.get_state()
	check(absf(state.water_level - ORIGIN.z) < 0.05, "the water under it is found (%.2f m)" % state.water_level)
	check(absf(state.height) < 0.02 and absf(state.roll) < 0.05 and absf(state.pitch) < 0.05, "waves decide, calm: it lies level at its waterline, whatever the host says (%.2f m, %.1f, %.1f)" % [state.height, state.roll, state.pitch])

	_sea = func(p: Vector2) -> float: return 0.6 + 0.05 * p.x + 0.04 * p.y # higher to starboard and at the bow
	await pass_time(60.0)
	state = driver.get_state()
	check(absf(state.height - 0.6) < 0.1, "the water rises: so does the ship (%.2f m)" % state.height)
	check(state.roll < -1.0 and state.pitch > 1.0, "and leans with it (roll %.1f, pitch %.1f)" % [state.roll, state.pitch])
	var lla := entity.get_lla()
	check(absf(lla[0] - ORIGIN.x) < 1e-6 and absf(lla[1] - ORIGIN.y) < 1e-6, "its position stays the host's")
	check(absf(wrapf(rad_to_deg(driver._heading) - HEADING, -180.0, 180.0)) < 0.2, "and its heading (%.1f)" % rad_to_deg(driver._heading))
	check(absf(lla[2] + driver.hull.waterline - ORIGIN.z - state.height) < 0.02, "the entity itself is there: labels, cameras and other computers follow")
	var own_roll: float = state.roll
	await _check_deck(entity, driver, water)

	_manager.ship_height = HOST
	await pass_time(3.0)
	state = driver.get_state()
	check(absf(state.height - HOST_HEIGHT) < 0.02 and absf(state.roll - own_roll) < 0.3, "height from the host, rotation from the waves (%.2f m, roll %.1f)" % [state.height, state.roll])
	_manager.ship_rotation = HOST
	await pass_time(3.0)
	state = driver.get_state()
	check(absf(state.roll - HOST_ROLL) < 0.05 and absf(state.pitch - HOST_PITCH) < 0.05, "both from the host (roll %.1f, pitch %.1f)" % [state.roll, state.pitch])
	_manager.ship_height = BOTH
	_manager.ship_rotation = BOTH
	await pass_time(3.0)
	state = driver.get_state()
	check(absf(state.height - HOST_HEIGHT - 0.6) < 0.1 and absf(state.roll - own_roll - HOST_ROLL) < 0.4, "both added (%.2f m, roll %.1f)" % [state.height, state.roll])
	_manager.ship_height = WAVES
	_manager.ship_rotation = WAVES
	_manager.ship_buoyancy = 0.0
	await pass_time(60.0)
	state = driver.get_state()
	check(absf(state.height) < 0.05 and absf(state.roll) < 0.2, "buoyancy 0: still on the water in any sea (%.2f m, %.1f)" % [state.height, state.roll])
	_manager.ship_buoyancy = 1.0

	ship.spatial = _spatial(0.0, 1500.0)
	await until(func(): return entity.has_update() and driver.get_state().water_level == driver.get_state().water_level, 2.0)
	await pass_time(2.0)
	state = driver.get_state()
	check(absf(state.height - 0.6) < 0.3 and absf(state.speed) < 0.5, "put somewhere else it lies on the water there (%.2f m, %.1f m/s)" % [state.height, state.speed])
	water.what = "sand"
	await pass_time(2.0)
	state = driver.get_state()
	check(state.on_land and absf(entity.get_lla()[2] - ORIGIN.z - HOST_HEIGHT) < 0.3, "on land (a dry dock) the host has it (%s, %.2f m)" % [state.on_land, entity.get_lla()[2]])
	ShipDriver.water_for_tests = Callable()
