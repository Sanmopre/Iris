extends SceneTree
## Test of the ground vehicles of Iris (project/models, VehicleModel, GroundVehicleDriver, VehicleLights):
##   godot --headless --path project -s res://tests/test_vehicles.gd
## every vehicle can be read and shown; a car driven over Sen by rpr.GroundVehicle turns its wheels by the distance, steers into
## the curve, leans, brakes with its lamps on, and shows the lamps, indicators and doors the host asks for.

const TIMEOUT := 10.0
const BUS := "test.vehicles"
const ORIGIN := Vector3(40.41, -3.71, 650.0) # latitude, longitude, height

var _failures := 0
var _manager: BaseEntityManager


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
	_check_models()
	_check_weather()
	await _check_sen()
	print("== %s" % ("PASS" if _failures == 0 else "%d FAILURES" % _failures))
	quit(1 if _failures > 0 else 0)


## Water, dust, mud and snow on a vehicle (EntityWeather).
func _check_weather() -> void:
	print("== weather on a vehicle")
	var air := Atmosphere.new()
	var ground := GroundWeather.new()
	ground.atmosphere = air
	var here := PackedFloat64Array([ORIGIN.x, ORIGIN.y, ORIGIN.z])
	var nowhere := Vector3(NAN, 0.0, 0.0)
	var drive := func(on: EntityWeather, seconds: float, speed: float, soil: String, flying := false) -> void:
		for i in int(seconds):
			on.advance(1.0, ground, air, here, speed, soil, nowhere, Vector3.UP, flying)
	var car := EntityWeather.new("car", 0.8, 1.5)
	var twin := EntityWeather.new("car", 0.8, 1.5)
	check(car.dust == twin.dust and car.dust < 0.8, "the same dirt on every computer")
	drive.call(car, 5.0, 0.0, "asphalt")
	check(car.wet == 0.0 and car.snow == 0.0, "dry in dry weather")
	var before := car.dust
	drive.call(car, 120.0, 12.0, "soil")
	check(car.dust > before + 0.3, "a track makes it dusty (%.2f, %.2f)" % [before, car.dust])
	air.precipitation = Precipitation.Type.RAIN
	air.precipitation_intensity = 0.8
	drive.call(car, 60.0, 0.0, "asphalt")
	check(car.wet > 0.9 and car.rain > 0.5, "rain wets it")
	drive.call(car, 1800.0, 0.0, "asphalt")
	check(car.dust < 0.1, "and washes off the dust")
	air.precipitation = Precipitation.Type.NONE
	ground.wetness = 1.0
	before = car.mud
	drive.call(car, 60.0, 12.0, "soil")
	check(car.mud > before + 0.5, "a wet track makes it muddy (%.2f)" % car.mud)
	ground.wetness = 0.0
	drive.call(car, 1800.0, 0.0, "asphalt")
	check(car.wet < 0.1, "it dries")
	ground.snow_depth = 0.1
	drive.call(car, 2.0, 0.0, "asphalt")
	check(car.snow > 0.05, "snow lies on it")
	drive.call(car, 200.0, 25.0, "asphalt")
	check(car.snow < 0.01, "and is blown off on the way")
	var jet := EntityWeather.new("jet", 0.2, 10.0)
	drive.call(jet, 2.0, 0.0, "asphalt")
	check(jet.snow > 0.05, "snow on a parked aircraft")
	drive.call(jet, 20.0, 90.0, "", true)
	check(jet.snow < 0.01 and jet.mud < 0.25, "none on one in the air")
	ground.free()
	air.free()


func _check_models() -> void:
	print("== the vehicles of Iris")
	var registry := IrisModelRegistry.new()
	registry.threaded = false
	registry.verbose = false
	registry.add_dir(IrisModelRegistry.BUILT_IN_DIR)
	var vehicles := 0
	var bad := PackedStringArray()
	for model_name in registry.get_model_names():
		var definition := registry.get_definition(model_name)
		var vehicle := VehicleModel.of(definition)
		if vehicle == null:
			continue
		vehicles += 1
		registry.request(model_name)
		var instance := registry.instantiate(model_name)
		var meshes := vehicle.dress(instance) if instance != null else []
		var ok: bool = meshes.size() == 2 and vehicle.wheels.size() >= 4 and vehicle.wheelbase > 1.5 and vehicle.wheelbase < 7.0 \
				and vehicle.lamps.has("low") and vehicle.lamps.has("tail") and vehicle.lamps.has("left") and vehicle.lamps.has("right") \
				and not definition.license.is_empty() and not definition.author.is_empty()
		for i in 4:
			ok = ok and vehicle.wheels[i].index == i and (vehicle.wheels[i].pivot.x > 0.0) == (i % 2 == 0) and vehicle.wheels[i].steers == (i < 2)
		if ok:
			var box: AABB = meshes[0].mesh.get_aabb()
			ok = absf(box.position.y) < 0.12 and absf(box.size.z - vehicle.length) < 0.1
		if not ok:
			bad.append(model_name)
		if instance != null:
			instance.free()
	check(vehicles >= 30 and bad.is_empty(), "%d vehicles: two meshes, four wheels on the ground, lamps, a licence (not: %s)" % [vehicles, bad])
	var empty := PackedStringArray()
	for group in registry.get_sets():
		if registry.resolve(group, "x") == group:
			empty.append(group)
	check(empty.is_empty() and registry.get_sets().size() > 10, "every set has members")
	check(registry.resolve("car", "ego") == registry.resolve("car", "ego"), "the same name gets the same car")
	check(VehicleModel.plate_of("a", "1234 BCD") == Vector2i(VehicleModel.pack_text("1234"), VehicleModel.pack_text("BCD")), "a marking that is a plate is shown")
	check(VehicleModel.plate_of("a", "Alpha 1") == VehicleModel.plate_of("a", ""), "any other marking: a plate from the name")


## Metres north and east of the origin, heading (degrees, clockwise from north) and speed -> the spatial a host publishes (RVW).
func _spatial(north: float, east: float, heading: float, speed: float, turn := 0.0, braking := 0.0) -> Dictionary:
	var lat := deg_to_rad(ORIGIN.x)
	var lon := deg_to_rad(ORIGIN.y)
	var up := Vector3(cos(lat) * cos(lon), cos(lat) * sin(lon), sin(lat))
	var n := Vector3(-sin(lat) * cos(lon), -sin(lat) * sin(lon), cos(lat))
	var e := Vector3(-sin(lon), cos(lon), 0.0)
	var forward := n * cos(deg_to_rad(heading)) + e * sin(deg_to_rad(heading))
	var right := e * cos(deg_to_rad(heading)) - n * sin(deg_to_rad(heading))
	var at := CesiumGeoreference.lla_to_ecef(ORIGIN.x, ORIGIN.y, ORIGIN.z)
	var q := Basis(forward, right, -up).get_rotation_quaternion()
	var o := SenDeadReckoner.euler_from_quat(q)
	var v := forward * speed
	var a := right * speed * turn - forward * braking
	return {"key": SenDeadReckoner.Algorithm.RVW, "type": "", "value": {"isFrozen": false,
		"worldLocation": {"x": at[0] + n.x * north + e.x * east, "y": at[1] + n.y * north + e.y * east, "z": at[2] + n.z * north + e.z * east},
		"orientation": {"psi": o.x, "theta": o.y, "phi": o.z},
		"velocityVector": {"xVelocity": v.x, "yVelocity": v.y, "zVelocity": v.z},
		"accelerationVector": {"xAcceleration": a.x, "yAcceleration": a.y, "zAcceleration": a.z},
		"angularVelocity": {"xAngularVelocity": 0.0, "yAngularVelocity": 0.0, "zAngularVelocity": turn}}}


func _articulated(part: int, value: float) -> Dictionary:
	return {"articulatedParameterChange": 0, "partAttachedTo": 0, "parameterValue": {"key": 0, "type": "", "value":
			{"classVal": part, "typeMetric": 1, "value": value}}}


func _check_sen() -> void:
	print("== a car driven over Sen")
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
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.make_current()
	_manager = BaseEntityManager.new()
	_manager.georeference = georeference
	_manager.model_registry = IrisModelRegistry.new()
	_manager.model_registry.verbose = false
	_manager.model_registry.threaded = false
	_manager.model_registry.add_dir(IrisModelRegistry.BUILT_IN_DIR)
	_manager.entity_models = {"1:1:0:81:0:0:0": "toyota_corolla_2014"} as Dictionary[String, String]
	_manager.bus = BUS
	_manager.verbose = false
	root.add_child(_manager)

	var type := {"entityKind": 1, "domain": 1, "countryCode": 198, "category": 81, "subcategory": 43, "specific": 0, "extra": 0}
	var car := SenRprPhysicalV20.GroundVehicleBase.new("car")
	car.publish(BUS, {"entityType": type, "alternateEntityType": type,
		"entityIdentifier": {"federateIdentifier": {"siteID": 1, "applicationID": 1}, "entityNumber": 1}, "spatial": _spatial(0, 0, 0, 0)})
	check(await until(func(): return _manager.find_entity("car") != null), "the car is shown")
	var entity := _manager.find_entity("car")
	if entity == null:
		return
	var driver := entity.behaviour as GroundVehicleDriver
	check(driver != null and driver.model != null and entity.model == "toyota_corolla_2014", "a Spanish car takes the mapping of country 0, with a driver")
	if driver == null or driver.model == null:
		return
	check(driver.lamps == 0, "no lamps")

	# A left-hand curve of 20 m radius at 10 m/s, 20 updates a second
	var drive := {"distance": 0.0}
	await _drive(car, 2.5, func(t: float) -> Dictionary:
		var angle := t * 10.0 / 20.0
		return _spatial(20.0 * sin(angle), -20.0 + 20.0 * cos(angle), -rad_to_deg(angle), 10.0, -0.5))
	check(absf(driver.speed - 10.0) < 0.6, "speed %.2f m/s of 10" % driver.speed)
	var expected := atan(driver.model.wheelbase / 20.0)
	check(absf(driver.steering - expected) < 0.05, "the front wheels steer left by %.3f rad, the curve asks for %.3f" % [driver.steering, expected])
	check(driver._springs.y > 0.015, "it leans to the right, out of the curve (%.3f rad)" % driver._springs.y)

	# The wheels roll: angle = distance / radius
	var turned := 0.0
	drive.last = driver._turned # a dictionary: the function below changes it
	var from := entity.ecef.duplicate()
	var angle0 := 2.5 * 0.5
	await _drive(car, 0.6, func(t: float) -> Dictionary:
		var angle := angle0 + t * 0.5
		return _spatial(20.0 * sin(angle), -20.0 + 20.0 * cos(angle), -rad_to_deg(angle), 10.0, -0.5), func():
			drive.distance += fposmod(driver._turned - drive.last, TAU)
			drive.last = driver._turned)
	turned = drive.distance * driver.model.radius
	var moved := Vector3(entity.ecef[0] - from[0], entity.ecef[1] - from[1], entity.ecef[2] - from[2]).length()
	check(turned > 3.0 and absf(turned / moved - 1.0) < 0.05, "the wheels roll %.2f m while the car moves %.2f m" % [turned, moved])

	# Straight on, then braking at 5 m/s2
	await _drive(car, 2.5, func(t: float) -> Dictionary: return _spatial(10.0 + 10.0 * t, 0, 0, 10.0))
	check(driver.lamps & 16 == 0, "no brake lamps at a steady speed")
	await _drive(car, 0.9, func(t: float) -> Dictionary: return _spatial(35.0 + 10.0 * t - 2.5 * t * t, 0, 0, 10.0 - 5.0 * t, 0.0, 5.0))
	check(driver.lamps & 16 != 0, "brake lamps while it slows down")
	check(driver._springs.x > 0.008, "it dives (%.3f rad)" % driver._springs.x)
	car.spatial = _spatial(45.0, 0, 0, 0)
	check(await until(func(): return driver.speed == 0.0 and driver.lamps & 16 == 0), "standing: brake lamps off")
	await _drive(car, 0.7, func(t: float) -> Dictionary: return _spatial(45.0 - 2.0 * t, 0, 0, -2.0))
	check(driver.lamps & 128 != 0 and driver.speed < -1.0, "reversing lamps while it goes backwards (%.2f m/s)" % driver.speed)

	print("== lamps and doors")
	car.spatial = _spatial(43.0, 0, 0, 0)
	car.headLightsOn = true
	check(await until(func(): return driver.lamps & 1 != 0 and driver.lamps & 8 != 0), "headLightsOn: low beams and tail lamps")
	car.brakeLightsOn = true
	check(await until(func(): return driver.lamps & 16 != 0), "brakeLightsOn")
	car.articulatedParametersArray = [_articulated(3552, -1.0), _articulated(2144, 1.0 + 16.0)]
	check(await until(func(): return driver.lamps & 32 != 0), "indicator left: on")
	check(await until(func(): return driver.lamps & 32 == 0), "and off again")
	check(driver.lamps & 64 == 0, "the right one is not")
	check(await until(func(): return driver._door.count(1.0) == 2), "the front left door and the boot open")
	check(driver.lamps & (1 << 15) != 0, "with light in the cabin")
	car.articulatedParametersArray = []
	check(await until(func(): return driver._door.count(0.0) == 8), "they shut")
	car.damageState = SenRprEnumerationsV20.DamageStatusEnum32.destroyed
	check(await until(func(): return driver.lamps == 0 and driver._burnt == 1.0), "destroyed: burnt, no lamps")
	check(_manager.get_node_or_null(^"VehicleLights") != null, "light sources are managed")
	car = null
	_manager.queue_free()
	await process_frame


## Publishes `at(time)` 20 times a second for `seconds`.
func _drive(car: Object, seconds: float, at: Callable, each := Callable()) -> void:
	var start := Time.get_ticks_usec() * 1e-6
	var sent := -1.0
	while true:
		var t := Time.get_ticks_usec() * 1e-6 - start
		if t > seconds:
			break
		if t - sent >= 0.05:
			sent = t
			car.spatial = at.call(t)
		await process_frame
		if each.is_valid():
			each.call()
