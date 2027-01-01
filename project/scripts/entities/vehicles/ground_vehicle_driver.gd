class_name GroundVehicleDriver
extends EntityBehaviour
## What a ground vehicle (rpr.GroundVehicle) does by itself when it is shown with one of Iris' vehicles (project/models).
##
## The host says where it is (`spatial`) and which lamps and doors are on or open; the rest follows from the movement shown:
##   wheels     turn with the distance driven and steer into the curve that is driven; so does the steering wheel
##   ground     every wheel stands on the ground that is drawn, whatever small error the host's height has
##   body       dives when braking, squats when accelerating, leans out of curves, on its springs
##   lamps      brake lamps also while it slows down, reversing lamps while it goes backwards, indicators blink
##
## | Shown | Attribute |
## |---|---|
## | low and high beam | headLightsOn, spotLightsOn |
## | tail and position lamps, plate lamps | tailLightsOn, headLightsOn |
## | brake lamps | brakeLightsOn, or slowing down (BaseEntityManager.vehicle_brake_lamps) |
## | daytime running lamps | runningLightsOn |
## | light in the cabin | interiorLightsOn, or an open door |
## | blue lights | antiCollisionLightsOn |
## | fog lamps | formationLightsOn |
## | indicators | articulatedParametersArray: otherFixedPositionParts, position: -1 left, 1 right, 2 both |
## | doors | articulatedParametersArray: otherExtendableParts, position: sum of 1 front left, 2 front right, 4 rear left, 8 rear right,
##   16 boot, 32 bonnet; hatchState open: the front left door; rampDeployed: the boot |
## | burnt, on flat tyres | damageState (moderateDamage: scorched; destroyed) |
## | number plate | marking, if it is one ("1234 BCD"), else made from the name |

const INDICATORS := 3552 # otherFixedPositionParts (rpr.ArticulatedPartsTypeEnum32)
const DOORS := 2144 # otherExtendableParts
const POSITION := 1
const DOOR_BITS := {"front_left": 1, "front_right": 2, "rear_left": 4, "rear_right": 8, "boot": 16, "boot_2": 16, "bonnet": 32}
const ATTRIBUTES: Array[StringName] = [&"headLightsOn", &"spotLightsOn", &"tailLightsOn", &"brakeLightsOn", &"runningLightsOn",
	&"interiorLightsOn", &"antiCollisionLightsOn", &"formationLightsOn", &"damageState", &"hatchState", &"rampDeployed", &"marking",
	&"articulatedParametersArray"]

## Distances from the camera (m): springs and a probe of the ground under each wheel; ground followed at all; details at all;
## moved in every frame (less when more than MOST vehicles are that near: _full). What no camera sees moves like what is furthest
## away; nearer than UNSEEN_MARGIN to the edge of a view counts as seen.
const NEAR := 50.0
const GROUND := 260.0
const DETAIL := 450.0
const HALF := 80.0
const MOST := 100
const UNSEEN_MARGIN := 15.0
## A larger step between two frames is a jump, not a drive (m).
const JUMP := 40.0
## The ground is followed when it is no further than this from where the host says it is (m).
const REACH := 2.5

const P_MOTION := &"motion"
const P_STANCE := &"stance"
const P_SUSPENSION := &"suspension"
const P_DOORS_A := &"doors_a"
const P_DOORS_B := &"doors_b"
const P_PAINT := &"paint"
const P_MARKS := &"marks"
const P_SNOWED := &"snowed"
const P_WEATHERED := &"weathered"
## Wheels leave tracks in the snow nearer than this (m), in pieces so long.
const TRACKS := 150.0
const TRACK_PIECE := 0.45

var model: VehicleModel
var speed := 0.0 # m/s, forwards +
## How warm the engine is, 0..1: infrared cameras see it (vehicle_look.gdshaderinc).
var warmth := 0.0
var acceleration := 0.0
var yaw_rate := 0.0 # rad/s, to the left +
var steering := 0.0 # rad, to the left +
var bend := 0.0
## Which lamps are lit now (bits of VehicleModel.LAMPS).
var lamps := 0
## From the camera, last time (m).
var distance := INF

static var _full := HALF # nearer than this (m) a vehicle moves in every frame
static var _full_count := 0
static var _frame := -1

var _meshes: Array[MeshInstance3D] = []
var _rids: Array[RID] = []
var _contact: MeshInstance3D # the dark ground under the vehicle
var _shown := [{}, {}] # by mesh: parameter -> value
var _placement := Transform3D.IDENTITY
var _x := 0.0
var _y := 0.0
var _z := 0.0
var _known := false
var _forward := Vector3.FORWARD
var _turned := 0.0
var _skipped := 0.0
var _turn := 0 # spreads the far vehicles over the frames
var _phase := 0.0

var _springs := Vector3.ZERO # pitch, roll, heave
var _spring_speed := Vector3.ZERO
var _wheel_height := PackedFloat32Array([0.0, 0.0, 0.0, 0.0])
var _ground := Vector3.ZERO # height, slope along, slope across: what the visual is moved by
var _grounded := false
var _probes: Array[GroundHeight] = []
var _probe: GroundHeight
var _given_ground := Vector3(NAN, 0.0, 0.0) # from the main computer of several

var _given := 0 # lamps the host switched on
var _indicators := 0
var _hazard_phase := 0.0
var _seen := 0.0 # s since it came
var _warm_shown := 0.0
var _closely := false
var _door_target := PackedFloat32Array()
var _door := PackedFloat32Array()
var _doors_moving := false
var _doors_shown: Array[bool] = [false, false] # by mesh: as they are now
var _burnt := 0.0
var _weather: EntityWeather # water, dust, mud and snow on it
var _on_it := Vector4.ZERO # as the shaders get it
var _paint := Vector4(0.5, 0.5, 0.5, 0.0)
var _plate := Vector2i.ZERO
var _display := 0
var _marks := Vector4i.ZERO
var _track_from: Array[Vector3] = [] # where the last piece of each wheel's track ended (relative to the vehicle's place then)
var _track_ecef := PackedFloat64Array()
var _twins: Array[Node3D] = [null, null] # of the infrared camera


func start() -> void:
	watch(ATTRIBUTES, _read_attributes)
	var random := IrisFx.random([entity.sen_object.get_name(), "vehicle"])
	_turn = random.randi() % 8
	_phase = random.randf()
	GroundWeather.register_globals()
	_door.resize(8)
	_door_target.resize(8)
	VehicleLights.join(self)


func release() -> void:
	VehicleLights.leave(self)


func _exit_tree() -> void:
	VehicleLights.leave(self)


func visual_changed() -> void:
	model = null
	_meshes.clear()
	_contact = null
	_closely = false
	_rids.clear()
	_shown = [{}, {}]
	_doors_shown = [false, false]
	var visual := entity.visual
	if visual == null or not visual.has_meta(&"iris_model"):
		return
	model = VehicleModel.of(manager.model_registry.get_definition(str(visual.get_meta(&"iris_model"))))
	if model == null:
		return
	_placement = visual.transform
	_meshes = model.dress(visual)
	for mesh in _meshes:
		_rids.append(mesh.get_instance())
	_contact = model.add_contact(_meshes[0]) if not _meshes.is_empty() else null
	_paint = model.paint_of(entity.sen_object.get_name())
	_weather = EntityWeather.new(entity.sen_object.get_name(), 0.35 if model.lamps.has("taxi") else 0.8, model.height)
	_display = VehicleModel.pack_text(str(IrisFx.random([entity.sen_object.get_name(), "line"]).randi_range(1, 150)).lpad(3))
	_read_attributes()
	_door = _door_target.duplicate()
	for i in _meshes.size():
		_give(i, P_PAINT, _paint)
		_show_all(i)


func place() -> void:
	if model == null:
		return
	distance = minf(entity.global_position.distance_to(camera_position), apparent_distance(entity.global_position))
	_show_closely(distance < VehicleModel.FAR and nearest_viewer(entity.global_position) > VehicleModel.FAR - VehicleModel.FAR_MARGIN)
	# What is far away is not seen in every frame: every second, fourth or eighth is enough. Of what is out of view, wheels, springs
	# and lamps every eighth; the vehicle itself moves in every frame
	_skipped += delta
	var frame := Engine.get_process_frames()
	if frame != _frame:
		_full = clampf(_full * (0.9 if _full_count > MOST else 1.05), 12.0, HALF)
		_full_count = 0
		_frame = frame
	var seen := in_view(entity.global_position, UNSEEN_MARGIN)
	if distance < _full and seen:
		_full_count += 1
	elif _known and (frame + _turn) % (8 if not seen else 2 if distance < _full * 2.0 else (4 if distance < DETAIL else 8)) != 0:
		return
	var dt := _skipped
	_skipped = 0.0
	_move(dt)
	_follow_ground(dt)
	_spring(dt)
	_take_weather(dt)
	_light(dt)
	_warm_up(dt)
	if _doors_moving:
		_move_doors(dt)
	if distance < DETAIL:
		_show_all(0 if distance < VehicleModel.FAR else 1)
		if _closely or absf(distance - VehicleModel.FAR) < VehicleModel.FAR_MARGIN * 2.0:
			_show_all(1 if distance < VehicleModel.FAR else 0)
	elif _marks_changed() or absf(warmth - _warm_shown) > 0.1:
		_show_all(1)


# ------------------------------------------------------------------------------------------ movement

func _move(dt: float) -> void:
	var ecef := entity.ecef
	var step := to_engine * Vector3(ecef[0] - _x, ecef[1] - _y, ecef[2] - _z)
	_x = ecef[0]
	_y = ecef[1]
	_z = ecef[2]
	var basis := entity.global_transform.basis
	var forward := -basis.z
	var was := _forward
	_forward = forward
	if not _known or step.length_squared() > JUMP * JUMP * maxf(1.0, dt * dt):
		_known = true
		speed = 0.0
		acceleration = 0.0
		yaw_rate = 0.0
		_grounded = false
		return
	if dt <= 0.0:
		return
	var along := step.dot(forward)
	if absf(along) < 0.0005:
		along = 0.0
	_turned = fposmod(_turned + along / model.radius, TAU)
	var before := speed
	speed = lerpf(speed, along / dt, 1.0 - exp(-dt * 12.0))
	if absf(speed) < 0.02:
		speed = 0.0
	acceleration = lerpf(acceleration, clampf((speed - before) / dt, -12.0, 12.0), 1.0 - exp(-dt * 6.0))
	yaw_rate = lerpf(yaw_rate, clampf(was.cross(forward).dot(basis.y) / dt, -2.0, 2.0), 1.0 - exp(-dt * 8.0))
	# The wheels point where the curve asks for; standing, they stay as they are
	if absf(speed) > 0.6:
		var wanted := clampf(atan(model.wheelbase * yaw_rate / speed), -0.62, 0.62)
		steering = lerpf(steering, wanted, 1.0 - exp(-dt * 6.0))
		if absf(steering) < 0.0004:
			steering = 0.0
	if model.tail_length > 0.0:
		# The rear part is pulled at the joint, its axle rolls where it points
		bend = clampf(bend + (-speed * sin(bend) / model.tail_length - yaw_rate) * dt, -0.8, 0.8)
		if _contact != null and distance < VehicleModel.FAR * 1.2:
			_contact.set_instance_shader_parameter(&"bend", bend)


## Water, dust, mud and snow on the vehicle, and the tracks of its wheels.
func _take_weather(dt: float) -> void:
	var weather := IrisNodes.find(get_tree(), &"GroundWeather") as GroundWeather
	if distance < DETAIL:
		var air := weather.atmosphere if weather != null else null
		var under := _probe.material if _probe != null and _probe.found else (_probes[0].material if not _probes.is_empty() else "")
		_weather.advance(dt, weather, air, entity.get_lla(), speed, under, entity.global_position, entity.global_basis.y, false)
		if manager.weather_on_entities:
			_on_it = Vector4(snappedf(_weather.wet, 0.02), snappedf(_weather.rain, 0.1), snappedf(clampf(_weather.dust * manager.dirt, 0.0, 1.0), 0.02),
					snappedf(clampf(_weather.mud * manager.dirt, 0.0, 1.0), 0.02))
		else:
			_on_it = Vector4.ZERO
	if weather == null or not weather.enabled or distance > TRACKS or not _grounded or model.wheels.size() < 4 or not weather.takes_tracks():
		_track_ecef.clear()
		return
	var here := entity.ecef
	var pose := entity.global_transform
	var now: Array[Vector3] = []
	for wheel in model.wheels:
		now.append(pose * Vector3(-wheel.pivot.x, 0.0, -wheel.pivot.z) - pose.origin)
	if _track_ecef.size() == 3:
		var gone := to_engine * Vector3(here[0] - _track_ecef[0], here[1] - _track_ecef[1], here[2] - _track_ecef[2])
		if gone.length() < TRACK_PIECE:
			return
		if gone.length() < 12.0 and _track_from.size() == now.size():
			for i in now.size():
				# The front wheels run in the tracks of the rear ones, but in curves
				if not model.wheels[i].steers or absf(steering) > 0.02:
					weather.press_snow(pose.origin - gone + _track_from[i], pose.origin + now[i], clampf(model.wheels[i].radius * 0.62, 0.16, 0.32))
	_track_from = now
	_track_ecef = PackedFloat64Array([here[0], here[1], here[2]])


## The body on its springs, near the camera; further away it is not seen.
func _spring(dt: float) -> void:
	if distance > NEAR * 1.5 or manager.vehicle_body_movement <= 0.0:
		_springs = Vector3.ZERO
		_spring_speed = Vector3.ZERO
		return
	var strength := manager.vehicle_body_movement
	var tall := clampf(model.height / 1.5, 0.8, 1.6)
	var target := Vector3(clampf(-acceleration * 0.0052, -0.05, 0.05) * strength, clampf(speed * yaw_rate * 0.0075 * tall, -0.09, 0.09) * strength, 0.0)
	# About 1.4 swings a second, a heavy vehicle slower; damped to stop after one and a half
	var w := TAU * clampf(1.4 * sqrt(1400.0 / model.mass), 0.8, 1.6)
	var steps := clampi(ceili(dt / 0.025), 1, 10)
	var h := minf(dt / steps, 0.03)
	for i in steps:
		_spring_speed += ((target - _springs) * w * w - _spring_speed * 0.7 * w) * h
		_springs += _spring_speed * h
	if _springs.is_zero_approx() and _spring_speed.length_squared() < 1e-9:
		_springs = Vector3.ZERO


func shared_ground() -> Vector3:
	return _ground


func follow_ground(value: Vector3) -> void:
	_given_ground = value


## Puts the vehicle on the ground that is drawn: a probe under each wheel near the camera, one under the body further away.
func _follow_ground(dt: float) -> void:
	var reach := manager.vehicles_follow_ground and distance < GROUND
	var target := Vector3.ZERO
	var found := false
	var bumps := _wheel_height
	if is_finite(_given_ground.x):
		# The main computer of several found the ground: the same here
		_ground = _given_ground
		_grounded = true
		_settle(dt, PackedFloat32Array([0.0, 0.0, 0.0, 0.0]))
		return
	if reach:
		var pose := entity.global_transform
		var up := pose.basis.y
		if distance < NEAR and model.wheels.size() >= 4:
			if _probes.is_empty():
				for i in 4:
					_probes.append(GroundHeight.new())
			var h := PackedFloat32Array([0.0, 0.0, 0.0, 0.0])
			found = true
			for i in 4:
				var at := model.wheels[i].pivot
				var point := pose * Vector3(-at.x, 0.0, -at.z)
				_probes[i].ask(point, up)
				h[i] = _probes[i].offset(point, up)
				found = found and _probes[i].found and absf(h[i]) < REACH
			if found:
				var front := (h[0] + h[1]) * 0.5
				var rear := (h[2] + h[3]) * 0.5
				var base := maxf(model.wheels[0].pivot.z - model.wheels[2].pivot.z, 0.5)
				target.y = (front - rear) / base
				target.x = rear - target.y * model.wheels[2].pivot.z
				target.z = (h[0] + h[2] - h[1] - h[3]) * 0.5 / model.track
				bumps = PackedFloat32Array([0.0, 0.0, 0.0, 0.0])
				for i in 4:
					var at := model.wheels[i].pivot
					bumps[i] = clampf(h[i] - (target.x + target.y * at.z + target.z * at.x), -0.09, 0.09)
		if not found:
			if _probe == null:
				_probe = GroundHeight.new()
				_probe.step = 1.5
			_probe.ask(pose.origin, up)
			var offset := _probe.offset(pose.origin, up)
			if _probe.found and absf(offset) < REACH:
				found = true
				var n := _probe.normal
				var along := n.dot(up)
				target = Vector3(offset, n.dot(pose.basis.z) / along, n.dot(pose.basis.x) / along)
				if absf(target.y) > 0.4 or absf(target.z) > 0.4:
					target.y = 0.0 # a kerb or a wall, not a road
					target.z = 0.0
				bumps = PackedFloat32Array([0.0, 0.0, 0.0, 0.0])
		# Fades out with the distance, so that nothing jumps where it ends
		target *= clampf((GROUND - distance) / 60.0, 0.0, 1.0)
	if found and not _grounded:
		_ground = target # the first time at once
		_grounded = true
	else:
		# Slopes are taken over a moment, as the springs do; quicker when driving faster
		var k := 1.0 - exp(-dt * (5.0 + absf(speed) * 0.9))
		_ground = _ground.lerp(target, k)
	_settle(dt, bumps)


## The wheels take the bumps over a moment, and the body is set on the ground found.
func _settle(dt: float, bumps: PackedFloat32Array) -> void:
	var kb := 1.0 - exp(-dt * (8.0 + absf(speed) * 2.0))
	for i in 4:
		_wheel_height[i] = lerpf(_wheel_height[i], bumps[i], kb)
	if _ground.length_squared() < 1e-9:
		if entity.visual.transform != _placement:
			entity.visual.transform = _placement
		return
	# Model axes: height, nose up, left side up; the visual is in body axes (-Z forward, +X right)
	var fit := Basis(Vector3.RIGHT, atan(_ground.y)) * Basis(Vector3.BACK, -atan(_ground.z))
	entity.visual.transform = Transform3D(fit, Vector3(0.0, _ground.x, 0.0)) * _placement


# ------------------------------------------------------------------------------------------ lamps and doors

func _read_attributes() -> void:
	if entity == null or entity.sen_object == null:
		return
	_given = 0
	var low := bool(attribute(&"headLightsOn", false))
	if low:
		_given |= _bit("low") | _bit("tail") | _bit("position") | _bit("plate_lamp")
	if attribute(&"spotLightsOn", false):
		_given |= _bit("high")
	if attribute(&"tailLightsOn", false):
		_given |= _bit("tail") | _bit("position") | _bit("plate_lamp")
	if attribute(&"brakeLightsOn", false):
		_given |= _bit("brake")
	if attribute(&"runningLightsOn", false):
		_given |= _bit("day")
	if attribute(&"interiorLightsOn", false):
		_given |= _bit("interior")
	if attribute(&"antiCollisionLightsOn", false):
		_given |= _bit("beacon_a") | _bit("beacon_b")
	if attribute(&"formationLightsOn", false):
		_given |= _bit("fog_front") | _bit("fog_rear")
	var damage := int(attribute(&"damageState", 0))
	_burnt = 1.0 if damage >= 3 else (0.4 if damage == 2 else 0.0)

	var open := 0
	_indicators = 0
	for parameter in attribute(&"articulatedParametersArray", []):
		var part := _articulation(parameter)
		if part.is_empty() or int(part.get("typeMetric", 0)) != POSITION:
			continue
		match int(part.get("classVal", 0)):
			INDICATORS:
				var side := roundi(float(part.get("value", 0.0)))
				_indicators = {-1: _bit("left"), 1: _bit("right"), 2: _bit("left") | _bit("right")}.get(side, 0)
			DOORS:
				open |= roundi(float(part.get("value", 0.0)))
	if int(attribute(&"hatchState", 0)) >= 4:
		open |= 1
	if attribute(&"rampDeployed", false):
		open |= 16
	if model != null:
		for door in model.doors:
			_door_target[door.index] = 1.0 if open & int(DOOR_BITS.get(door.name, 0)) else 0.0
		_doors_moving = true
		_doors_shown = [false, false]
		_plate = VehicleModel.plate_of(entity.sen_object.get_name(), entity.display_name)


## {classVal, typeMetric, value} of an ArticulatedParameterStruct (an object or its Dictionary); {} if it is an attached part.
static func _articulation(parameter: Variant) -> Dictionary:
	var entry: Dictionary = parameter.to_dict() if parameter is Object and parameter.has_method(&"to_dict") \
			else (parameter if parameter is Dictionary else {})
	var variant = entry.get("parameterValue", {})
	if not variant is Dictionary or int(variant.get("key", -1)) != 0:
		return {}
	var part = variant.get("value", {})
	if part is Object and part.has_method(&"to_dict"):
		part = part.to_dict()
	return part if part is Dictionary else {}


static func _bit(lamp: String) -> int:
	return 1 << int(VehicleModel.LAMPS[lamp])


func _light(dt: float) -> void:
	var on := _given
	if _burnt >= 1.0:
		lamps = 0
		return
	if manager.vehicle_brake_lamps:
		# On from 1 m/s2 of braking, off below 0.4: does not flicker
		var braking := -acceleration * signf(speed)
		if absf(speed) > 0.3 and (braking > 1.0 or braking > 0.4 and lamps & 16):
			on |= 16
	if speed < -0.15:
		on |= 128
	if _indicators != 0:
		if fposmod(now * 1.45 + _phase, 1.0) < 0.5:
			on |= _indicators
	const BLUE := (1 << 11) | (1 << 12)
	if on & BLUE:
		# Two flashes left, two flashes right
		var t := fposmod(now * 2.0 + _phase, 1.0)
		var flash := fposmod(t * 6.0, 1.0) < 0.6 and fposmod(t, 0.5) < 0.34
		on &= ~BLUE
		if flash:
			on |= 1 << 11 if t < 0.5 else 1 << 12
	if model.lamps.has("taxi"):
		on |= 1 << 14
	if _door[0] + _door[1] + _door[2] + _door[3] + _door[4] > 0.05:
		on |= 1 << 15
	lamps = on


## An engine that runs is warm after some minutes, and stays so for an hour when it is off. It runs while the vehicle moves, its lights are on
## or the host says so (powerPlantOn). A vehicle that drives when it is first seen has been on the road for a while.
func _warm_up(dt: float) -> void:
	var running := absf(speed) > 0.3 or lamps & 3 != 0 or bool(attribute(&"powerPlantOn", false))
	_seen += dt
	if running and _seen < 5.0:
		warmth = 1.0
	warmth = clampf(lerpf(warmth, 1.0 if running else 0.0, 1.0 - exp(-dt / (240.0 if running else 2400.0))), 0.0, 1.0)


func _move_doors(dt: float) -> void:
	_doors_moving = false
	for i in 8:
		if _door[i] != _door_target[i]:
			_door[i] = move_toward(_door[i], _door_target[i], dt / 1.1)
			_doors_moving = true


# ------------------------------------------------------------------------------------------ to the renderer

func _marks_changed() -> bool:
	return _marks.w != lamps


## Seen large through a long lens: the near mesh, however far away it is (the distances of the renderer know no lens).
func _show_closely(on: bool) -> void:
	if on == _closely or _meshes.size() < 2:
		return
	_closely = on
	var meshes: Array[MeshInstance3D] = [_meshes[0], _contact, _meshes[1]]
	for twin: Variant in _twins:
		if is_instance_valid(twin):
			meshes.append(twin as MeshInstance3D)
	for mesh in meshes:
		if mesh == null:
			continue
		if mesh == _meshes[1] or mesh.get_parent() == _meshes[1]:
			mesh.visibility_range_begin = 1.0e6 if on else VehicleModel.FAR
		else:
			mesh.visibility_range_end = 0.0 if on else VehicleModel.FAR


func _show_all(mesh: int) -> void:
	if mesh >= _meshes.size():
		return
	_warm_shown = warmth
	if (Engine.get_process_frames() + _turn) % 16 == 0 and not is_instance_valid(_twins[mesh]):
		_find_twin(mesh)
	_give(mesh, P_MOTION, Vector4(_turned, steering, _springs.x, _springs.y))
	_give(mesh, P_STANCE, Vector4(-0.07 if _burnt >= 1.0 else 0.0, _burnt, bend, _on_it.w))
	_give(mesh, P_WEATHERED, Vector4(_on_it.x, _on_it.y, _on_it.z, snappedf(warmth, 0.02)))
	if distance < NEAR * 1.5 or not _shown[mesh].has(P_SUSPENSION):
		_give(mesh, P_SUSPENSION, Vector4(_wheel_height[0], _wheel_height[1], _wheel_height[2], _wheel_height[3]))
	if _doors_moving or not _doors_shown[mesh]:
		_doors_shown[mesh] = not _doors_moving
		_give(mesh, P_DOORS_A, Vector4(_ease(0), _ease(1), _ease(2), _ease(3)))
		_give(mesh, P_DOORS_B, Vector4(_ease(4), _ease(5), _ease(6), _ease(7)))
	_marks = Vector4i(_plate.x, _plate.y, _display, lamps)
	_give(mesh, P_MARKS, _marks)
	_give(mesh, P_SNOWED, snappedf(_weather.snow, 0.001) if manager.weather_on_entities else 0.0)


func _ease(door: int) -> float:
	var t := _door[door]
	return t * t * (3.0 - 2.0 * t)


## Sets an instance uniform if it changed, also of the infrared twin if there is one.
func _give(mesh: int, parameter: StringName, value: Variant) -> void:
	var shown: Dictionary = _shown[mesh]
	if shown.get(parameter) == value:
		return
	shown[parameter] = value
	RenderingServer.instance_geometry_set_shader_parameter(_rids[mesh], parameter, value)
	if _twins[mesh] != null and is_instance_valid(_twins[mesh]):
		RenderingServer.instance_geometry_set_shader_parameter((_twins[mesh] as GeometryInstance3D).get_instance(), parameter, value)


## The infrared camera draws a twin of the mesh (IRScene): it gets the same values.
func _find_twin(mesh: int) -> void:
	_twins[mesh] = null
	for child in _meshes[mesh].get_children(true):
		if child.has_meta(&"ir_twin"):
			_twins[mesh] = child
			(child as GeometryInstance3D).visibility_range_begin = _meshes[mesh].visibility_range_begin
			(child as GeometryInstance3D).visibility_range_end = _meshes[mesh].visibility_range_end
			var known: Dictionary = _shown[mesh]
			_shown[mesh] = {}
			for parameter in known:
				_give(mesh, parameter, known[parameter])
