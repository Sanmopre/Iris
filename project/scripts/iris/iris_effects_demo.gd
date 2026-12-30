class_name IrisEffectsDemo
extends Node
## A small scripted battle near the camera that shows Iris' effects without any host: Sen objects published by
## Iris itself on `BUS` and fed to the BaseEntityManager like any other.
##   - DEMO-F16 (the f16 model if mapped) orbits at 600 m with a contrail (trailingEffectsCode), afterburner on and
##     off every 6 s, and fires a missile at the ground every 7 s;
##   - DEMO-F18 orbits lower the other way on afterburner and drops a salvo of flares every 9 s;
##   - the missiles (guided rpr.Munition: motor flame and smoke trail) explode where they hit (MunitionDetonation
##     events of a base.MunitionEventSource), and air bursts go off around the orbit every 5 s;
##   - a destroyed tank burns (fire and smoke column) and another drives, raising dust.
## Start it with start(manager) (the debug panel's Effects page does); stop() takes everything away.

const BUS := "iris.demo"
const F16 := {"entityKind": 1, "domain": 2, "countryCode": 225, "category": 1, "subcategory": 3, "specific": 0, "extra": 0}
const F18 := {"entityKind": 1, "domain": 2, "countryCode": 225, "category": 1, "subcategory": 9, "specific": 1, "extra": 1}
const MISSILE := {"entityKind": 2, "domain": 9, "countryCode": 225, "category": 1, "subcategory": 1, "specific": 1, "extra": 0}
const FLARE := {"entityKind": 8, "domain": 2, "countryCode": 225, "category": 2, "subcategory": 1, "specific": 0, "extra": 0}
const TANK := {"entityKind": 1, "domain": 1, "countryCode": 225, "category": 1, "subcategory": 1, "specific": 1, "extra": 0}
const RATE := 20.0 # spatial updates per second

## Orbit radius (m) and height above the ground (m) of the F-16; the F-18 flies inside it, lower.
@export var orbit_radius := 1400.0
@export var orbit_height := 600.0
@export var speed := 190.0

var manager: BaseEntityManager
## The bus its objects are on.
var bus := BUS

var _running := false
var _subscription: SenSubscription
var _objects := {} # name -> SenLocalObjectBase
var _events: SenBase.MunitionEventSourceBase
var _centre := PackedFloat64Array() # ECEF, on the ground
var _east := Vector3.ZERO
var _north := Vector3.ZERO
var _up := Vector3.ZERO
var _t := 0.0
var _began := 0.0
var _since_update := 0.0
var _missiles := [] # {name, from (Vector3 local), to (Vector3 local), t0, duration}
var _flares := [] # {name, pos, vel, t0}
var _next_missile := 3.0
var _next_flares := 4.0
var _next_burst := 2.0
var _count := 0
var _rng := RandomNumberGenerator.new()
var _centre_height := 0.0
var _heights := {} # Vector2i (10 m cells around the centre) -> ellipsoid height of the ground there
var _service: HatHotService


func is_running() -> bool:
	return _running


## What the demo is doing (for the debug panel).
func describe() -> String:
	if not _running:
		return "stopped"
	return "running %.0f s: %d objects, %d missiles in flight" % [_t, _objects.size(), _missiles.size()]


## Starts the demo around a point on the ground `distance` metres in front of the camera (or `centre_lla`:
## latitude, longitude, ellipsoid height of the ground).
func start(entity_manager: BaseEntityManager, camera: Camera3D = null, distance := 1800.0,
		centre_lla := PackedFloat64Array()) -> Error:
	if _running:
		stop()
	manager = entity_manager
	if manager == null or manager.georeference == null:
		push_error("IrisEffectsDemo: no BaseEntityManager with a georeference")
		return ERR_UNCONFIGURED
	var sen := get_node_or_null(^"/root/Sen") as SenClient
	if sen == null or not sen.is_running():
		push_error("IrisEffectsDemo: the Sen kernel is not running")
		return ERR_UNAVAILABLE
	if centre_lla.size() < 3:
		centre_lla = _ground_ahead(camera, distance)
	if centre_lla.size() < 3:
		push_error("IrisEffectsDemo: no camera to place the demo")
		return ERR_UNCONFIGURED
	_centre = GeoViewCamera.lla_to_ecef(centre_lla[0], centre_lla[1], centre_lla[2])
	_centre_height = centre_lla[2]
	_heights.clear()
	var lat := deg_to_rad(centre_lla[0])
	var lon := deg_to_rad(centre_lla[1])
	_east = Vector3(-sin(lon), cos(lon), 0.0)
	_north = Vector3(-sin(lat) * cos(lon), -sin(lat) * sin(lon), cos(lat))
	_up = Vector3(cos(lat) * cos(lon), cos(lat) * sin(lon), sin(lat))
	_rng.randomize()
	_t = 0.0
	_began = Time.get_ticks_usec() * 1e-6
	_running = true
	_subscription = sen.open("SELECT * FROM %s" % bus)
	_subscription.object_added.connect(_on_added)
	_subscription.object_removed.connect(_on_removed)
	_publish_scene(camera)
	_update(0.0)
	print("[Demo] started at %.5f, %.5f (ground %.0f m)" % [centre_lla[0], centre_lla[1], centre_lla[2]])
	return OK


func stop() -> void:
	if not _running:
		return
	_running = false
	for n in _objects.keys():
		_objects[n].unpublish()
	_objects.clear()
	_missiles.clear()
	_flares.clear()
	if _events != null:
		_events.unpublish()
		_events = null
	if _subscription != null:
		for obj in _subscription.get_objects():
			_on_removed(obj)
		if _subscription.is_open():
			_subscription.close()
		_subscription = null
	print("[Demo] stopped")


func _exit_tree() -> void:
	stop()


func _on_added(obj: SenObject) -> void:
	if is_instance_valid(manager):
		manager.add_object(obj)


func _on_removed(obj: SenObject) -> void:
	if is_instance_valid(manager):
		manager.remove_object(obj)


func _process(delta: float) -> void:
	if not _running:
		return
	# The clock on the wall, as for a host: on a slow computer a frame's delta is cut
	_t = Time.get_ticks_usec() * 1e-6 - _began
	_since_update += delta
	if _since_update >= 1.0 / RATE:
		_update(_since_update)
		_since_update = 0.0


# ------------------------------------------------------------------------------------------- script

## The objects it starts with.
func _publish_scene(_camera: Camera3D) -> void:
	_events = SenBase.MunitionEventSourceBase.new("demo_munitions")
	_events.publish(bus)
	_publish_aircraft("DEMO-F16", F16, 2)
	_publish_aircraft("DEMO-F18", F18, 0)
	_publish_tank("DEMO-WRECK", Vector3(250.0, -150.0, 0.0), true)
	_publish_tank("DEMO-TANK", Vector3(-300.0, 200.0, 0.0), false)


func _update(dt: float) -> void:
	# F-16: wide orbit, contrail, afterburner every other 6 s
	var f16 := _orbit(orbit_radius, orbit_height, speed, 1.0, 0.0)
	_set_spatial("DEMO-F16", f16)
	_set_attribute("DEMO-F16", "afterburnerOn", int(_t / 6.0) % 2 == 0)
	# F-18: inner orbit the other way, lower, always on afterburner
	var f18 := _orbit(orbit_radius * 0.6, orbit_height * 0.6, speed * 0.85, -1.0, PI * 0.5)
	_set_spatial("DEMO-F18", f18)
	# Tank driving back and forth on a 600 m line
	var phase := fmod(_t / 40.0, 1.0)
	var along := (phase * 2.0 if phase < 0.5 else 2.0 - phase * 2.0) * 600.0 - 300.0
	var heading := Vector3(1, 0, 0) if phase < 0.5 else Vector3(-1, 0, 0)
	var tank_pos := Vector3(along, 250.0, 0.0)
	tank_pos.z = _ground_at(tank_pos) - _centre_height + 2.0
	_set_spatial("DEMO-TANK", {"pos": tank_pos, "fwd": heading, "right": heading.cross(Vector3(0, 0, 1)),
		"vel": heading * 15.0})
	# Missiles from the F-16 at the ground around the wreck
	if _t >= _next_missile:
		_next_missile = _t + 7.0
		var target := Vector3(250.0, -150.0, 0.0) + Vector3(_rng.randf_range(-250, 250), _rng.randf_range(-250, 250), 0.0)
		target.z = _ground_at(target) - _centre_height
		_launch_missile(f16.pos, target)
	_fly_missiles()
	# The wreck sits on the ground once the terrain under it is known
	if int(_t * RATE) % int(RATE) == 0:
		var wreck := Vector3(250.0, -150.0, 0.0)
		wreck.z = _ground_at(wreck) - _centre_height + 2.0
		_set_spatial("DEMO-WRECK", {"pos": wreck, "fwd": Vector3(0, 1, 0), "right": Vector3(1, 0, 0), "vel": Vector3.ZERO})
	# Flares from the F-18
	if _t >= _next_flares:
		_next_flares = _t + 9.0
		for i in 6:
			_drop_flare(f18, i)
	_fly_flares()
	# Air bursts around the orbit
	if _t >= _next_burst:
		_next_burst = _t + 5.0
		var a := _rng.randf() * TAU
		var r := orbit_radius * _rng.randf_range(0.7, 1.2)
		_detonate(Vector3(cos(a) * r, sin(a) * r, orbit_height + _rng.randf_range(-150.0, 250.0)), 25, MISSILE)


## Position and axes on a circle (local east, north, up from the centre), `direction` 1 counter-clockwise.
func _orbit(radius: float, height: float, v: float, direction: float, phase: float) -> Dictionary:
	var w := v / radius * direction
	var a := phase + _t * w
	var pos := Vector3(cos(a) * radius, sin(a) * radius, height)
	var fwd := Vector3(-sin(a), cos(a), 0.0) * direction
	var to_centre := Vector3(-cos(a), -sin(a), 0.0)
	# Banked into the turn: the lift (body up) leans towards the centre
	var bank := atan(v * v / (radius * 9.81))
	var up := Vector3(0.0, 0.0, cos(bank)) + to_centre * sin(bank)
	var right := fwd.cross(up)
	return {"pos": pos, "fwd": fwd, "right": right, "vel": fwd * v}


func _launch_missile(from: Vector3, to: Vector3) -> void:
	_count += 1
	var missile_name := "DEMO-MSL-%d" % _count
	var obj := SenRprPhysicalV20.MunitionBase.new(missile_name)
	obj.publish(bus, _static_values(MISSILE, missile_name))
	_objects[missile_name] = obj
	_missiles.append({"name": missile_name, "from": from, "to": to, "t0": _t,
		"duration": maxf((to - from).length() / 450.0, 1.5)})


func _fly_missiles() -> void:
	for m in _missiles.duplicate():
		var k := (_t - float(m.t0)) / float(m.duration)
		var from: Vector3 = m.from
		var to: Vector3 = m.to
		if k >= 1.0:
			_missiles.erase(m)
			_remove(m.name)
			_detonate(to, 12, MISSILE)
			continue
		# A gentle arc: launched level, diving onto the target
		var pos := from.lerp(to, k) + Vector3(0, 0, 120.0 * sin(k * PI) * (1.0 - k))
		var next := from.lerp(to, minf(k + 0.01, 1.0)) + Vector3(0, 0, 120.0 * sin(minf(k + 0.01, 1.0) * PI) * (1.0 - k))
		var fwd := (next - pos).normalized()
		var right := Vector3(fwd.y, -fwd.x, 0.0).normalized()
		_set_spatial(m.name, {"pos": pos, "fwd": fwd, "right": right, "vel": fwd * (to - from).length() / float(m.duration)})


func _drop_flare(aircraft: Dictionary, i: int) -> void:
	_count += 1
	var flare_name := "DEMO-FLR-%d" % _count
	var obj := SenRprPhysicalV20.ExpendablesBase.new(flare_name)
	obj.publish(bus, _static_values(FLARE, flare_name))
	_objects[flare_name] = obj
	var side: Vector3 = aircraft.right * (1.0 if i % 2 == 0 else -1.0)
	var vel: Vector3 = aircraft.vel * 0.7 + side * 25.0 + Vector3(0, 0, -10.0)
	_flares.append({"name": flare_name, "pos": aircraft.pos, "vel": vel, "t0": _t + i * 0.25})


func _fly_flares() -> void:
	for f in _flares.duplicate():
		var age := _t - float(f.t0)
		if age < 0.0:
			continue
		if age > 5.0:
			_flares.erase(f)
			_remove(f.name)
			continue
		var v0: Vector3 = f.vel
		var drag := exp(-age * 0.8)
		var pos: Vector3 = f.pos + v0 * (1.0 - drag) / 0.8 + Vector3(0, 0, -0.5 * 9.81 * age * age * 0.6)
		var vel := v0 * drag + Vector3(0, 0, -9.81 * age * 0.6)
		var fwd := vel.normalized()
		var right := fwd.cross(Vector3(0, 0, 1))
		_set_spatial(f.name, {"pos": pos, "fwd": fwd, "right": right if right.length() > 0.1 else Vector3(1, 0, 0),
			"vel": vel})


func _detonate(local: Vector3, result_code: int, munition: Dictionary) -> void:
	if _events == null:
		return
	var ecef := _ecef(local)
	_events.emit_munitionDetonation([],
		SenRprBaseV20.WorldLocationStruct.from_dict({"x": ecef[0], "y": ecef[1], "z": ecef[2]}),
		result_code,
		SenRprBaseV20.EventIdentifierStruct.from_dict({}),
		"DEMO-F16",
		SenRprBaseV20.VelocityVectorStruct.from_dict({}),
		0, "", SenRprBaseV20.EntityTypeStruct.from_dict(munition), 1, 0,
		SenRprBaseV20.RelativePositionStruct.from_dict({}), "", 0)


# ------------------------------------------------------------------------------------------- publishing

func _publish_aircraft(object_name: String, type: Dictionary, trailing: int) -> void:
	var obj := SenRprPhysicalV20.AircraftBase.new(object_name)
	var values := _static_values(type, object_name)
	values["trailingEffectsCode"] = trailing
	values["afterburnerOn"] = object_name == "DEMO-F18"
	obj.publish(bus, values)
	_objects[object_name] = obj


func _publish_tank(object_name: String, local: Vector3, destroyed: bool) -> void:
	var obj := SenRprPhysicalV20.GroundVehicleBase.new(object_name)
	var values := _static_values(TANK, object_name)
	if destroyed:
		values["damageState"] = SenRprEnumerationsV20.DamageStatusEnum32.destroyed
		values["flamesPresent"] = true
		values["smokePlumePresent"] = true
	else:
		values["trailingEffectsCode"] = 2
	obj.publish(bus, values)
	_objects[object_name] = obj
	_set_spatial(object_name, {"pos": local + Vector3(0, 0, 2.0), "fwd": Vector3(0, 1, 0), "right": Vector3(1, 0, 0),
		"vel": Vector3.ZERO})


func _static_values(type: Dictionary, marking: String) -> Dictionary:
	var bytes := []
	for c in marking.to_ascii_buffer().slice(0, 11):
		bytes.append(c)
	_count += 1
	return {
		"entityType": type,
		"alternateEntityType": type,
		"entityIdentifier": {"federateIdentifier": {"siteID": 77, "applicationID": 77}, "entityNumber": _count},
		"marking": {"markingEncodingType": 1, "markingData": bytes},
	}


func _set_attribute(object_name: String, property: String, value: Variant) -> void:
	var obj = _objects.get(object_name)
	if obj != null and obj.get(property) != value:
		obj.set(property, value)


func _remove(object_name: String) -> void:
	var obj = _objects.get(object_name)
	if obj != null:
		obj.unpublish()
		_objects.erase(object_name)


## Publishes a state in local axes (x east, y north, z up, from the centre on the ground): position, forward and
## right unit vectors, velocity (m/s).
func _set_spatial(object_name: String, s: Dictionary) -> void:
	var obj = _objects.get(object_name)
	if obj == null:
		return
	var ecef := _ecef(s.pos)
	var fwd := _axis(s.fwd).normalized()
	var right := _axis(s.right).normalized()
	var down := fwd.cross(right).normalized()
	right = down.cross(fwd).normalized()
	var vel := _axis(s.vel)
	obj.spatial = {"key": 1, "type": "", "value": {
		"isFrozen": false,
		"worldLocation": {"x": ecef[0], "y": ecef[1], "z": ecef[2]},
		"orientation": _orientation(fwd, right, down),
		"velocityVector": {"xVelocity": vel.x, "yVelocity": vel.y, "zVelocity": vel.z},
	}}


func _axis(local: Vector3) -> Vector3:
	return _east * local.x + _north * local.y + _up * local.z


func _ecef(local: Vector3) -> PackedFloat64Array:
	var d := _axis(local)
	return PackedFloat64Array([_centre[0] + d.x, _centre[1] + d.y, _centre[2] + d.z])


## RPR / DIS Euler angles (psi, theta, phi, relative to ECEF) of body axes given in ECEF (inverse of
## SenEntity.body_axes_ecef).
static func _orientation(fwd: Vector3, right: Vector3, down: Vector3) -> Dictionary:
	var theta := -asin(clampf(fwd.z, -1.0, 1.0))
	var psi := atan2(fwd.y, fwd.x)
	var phi := atan2(right.z, down.z)
	return {"psi": psi, "theta": theta, "phi": phi}


## Latitude, longitude, ground height of the demo's centre: where the camera looks, if it looks at loaded terrain
## within `distance` * 3; else `distance` metres ahead of it (on the ground under that point, or 300 m below the
## camera when no terrain is loaded there).
func _ground_ahead(camera: Camera3D, distance: float) -> PackedFloat64Array:
	if camera == null:
		camera = get_viewport().get_camera_3d() if is_inside_tree() else null
	if camera == null or manager == null:
		return PackedFloat64Array()
	var geo := manager.georeference
	var service := _hat_hot()
	if service != null:
		var from := camera.global_position
		var to := from - camera.global_basis.z * distance * 3.0
		var hit: Dictionary = service.raycast_terrain(from, to)
		if not hit.is_empty():
			var e := IrisFx.engine_to_ecef(geo, hit.position)
			return GeoViewCamera.ecef_to_lla(e[0], e[1], e[2])
	var here := IrisFx.engine_to_ecef(geo, camera.global_position)
	var up := IrisFx.up_ecef(here)
	var forward_ecef := geo.get_tx_ecef_to_engine().basis.inverse() * -camera.global_basis.z
	var flat := (forward_ecef - up * forward_ecef.dot(up))
	flat = flat.normalized() if flat.length() > 0.01 else Vector3(up.y, -up.x, 0.0).normalized()
	var p := PackedFloat64Array([here[0] + flat.x * distance, here[1] + flat.y * distance, here[2] + flat.z * distance])
	var lla := GeoViewCamera.ecef_to_lla(p[0], p[1], p[2])
	var camera_lla := GeoViewCamera.ecef_to_lla(here[0], here[1], here[2])
	var ground := _terrain_height(lla[0], lla[1])
	return PackedFloat64Array([lla[0], lla[1], ground if not is_nan(ground) else camera_lla[2] - 300.0])


## Ellipsoid height of the terrain at a latitude / longitude, NAN where no terrain is loaded (tiles out of view).
func _terrain_height(lat: float, lon: float) -> float:
	var service := _hat_hot()
	if service == null:
		return NAN
	var r := service.query_geodetic(lat, lon, 9000.0)
	return float(r.hot) if r.valid and r.hot != null else NAN


## Ground height under a local point (east, north from the centre), the centre's where unknown; remembered once
## found (the tiles there may load later: queried again until then).
func _ground_at(local: Vector3) -> float:
	var key := Vector2i(roundi(local.x / 10.0), roundi(local.y / 10.0))
	if _heights.has(key):
		return _heights[key]
	var e := _ecef(Vector3(local.x, local.y, 0.0))
	var lla := GeoViewCamera.ecef_to_lla(e[0], e[1], e[2])
	var h := _terrain_height(lla[0], lla[1])
	if is_nan(h):
		return _centre_height
	_heights[key] = h
	return h


func _hat_hot() -> HatHotService:
	if not is_instance_valid(_service) and is_inside_tree():
		var found := get_tree().root.find_children("*", "HatHotService", true, false)
		_service = found[0] if not found.is_empty() else null
	return _service
