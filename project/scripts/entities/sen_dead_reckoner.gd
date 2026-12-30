class_name SenDeadReckoner
extends RefCounted
## GDScript port of Sen's dead reckoning library (sen/libs/util, sen::util::DeadReckoner):
## the RPR dead-reckoning algorithms (algorithms.cpp, utils.cpp) and the smoothing that
## removes the jumps between updates (dead_reckoner_base.cpp, dead_reckoner_impl.cpp smoothImpl).
## Sen is Apache-2.0, (c) Airbus SAS, Airbus Helicopters, Airbus Defence and Space.
##
## Usage: update_spatial(spatial, now) when a new RPR spatial arrives, situation(now) every frame.
## Times are seconds (Time.get_ticks_usec() * 1e-6).
##
## Differences from the C++:
##   * ECEF positions are kept as separate doubles (GDScript float); Godot's Vector3 is 32-bit,
##     so it only holds velocities, accelerations and angles (relative precision ~1e-7).
##   * Sen's quaternions multiply in OSG order (a * b applies a, then b); Godot's in Hamilton
##     order (a * b applies b, then a). Every product below is written in Godot's order.
##   * sen-gdscript does not expose the producer's commit time, so the extrapolation starts when
##     the update is received (DrConfig.useCommitTimeAsOrigin = false in Sen).

## RPR spatial variant index = dead-reckoning algorithm (sen::util::SpatialAlgorithm).
enum Algorithm { STATIC, FPW, RPW, RVW, FVW, FPB, RPB, RVB, FVB }

const EPSILON := 0.1 # m/s, m/s2: below this an entity is not moving (constants.h)
const ROTATION_EPSILON := 1e-3 # rad/s (hasAngularVelocity)

# --- DrConfig (defaults as in Sen)
## Smooth position and orientation (removes the jumps at each update).
var smoothing := true
## No smoothing for displacements bigger than this (metres).
var max_distance := 100000.0
## No smoothing for time deltas bigger than this (seconds).
var max_delta_time := 1.0
## Maximum integration step of the smoothed solution (seconds).
var smoothing_interval := 0.02
## Convergence time of the smoothed position towards the updates (seconds).
var position_convergence_time := 0.5
var position_damping := 1.0
## Convergence time of the smoothed orientation (seconds).
var orientation_convergence_time := 0.05
var orientation_damping := 20.0

# --- Iris extension
## Convergence time and damping of the smoothed orientation when the updates carry no angular
## velocity (static, FPW, FVW spatials): the orientation then only changes at each update, and
## Sen's 0.05 s would snap a camera attached to the entity at every update (a 2 Hz turn: ~1.5 deg
## twice a second). About the update interval spreads each change until the next one.
var unrated_orientation_convergence_time := 0.5
var unrated_orientation_damping := 2.0
## A braking entity stops when its deceleration has used up its speed, instead of driving backwards until the next update (Sen's
## reckoner does that). For ground vehicles.
var stops := false


## sen::util::Situation. Location in ECEF (doubles), orientation = Euler angles (psi, theta,
## phi) of the body axes (x forward, y right, z down) relative to ECEF. Velocity and
## acceleration in ECEF (world algorithms) or body axes (body algorithms); angular velocity and
## angular acceleration in body axes.
class Situation:
	var is_frozen := false
	var time := 0.0
	var x := 0.0
	var y := 0.0
	var z := 0.0
	var orientation := Vector3.ZERO
	var velocity := Vector3.ZERO
	var angular_velocity := Vector3.ZERO
	var acceleration := Vector3.ZERO
	var angular_acceleration := Vector3.ZERO

	func copy() -> Situation:
		var s := Situation.new()
		s.is_frozen = is_frozen
		s.time = time
		s.x = x
		s.y = y
		s.z = z
		s.orientation = orientation
		s.velocity = velocity
		s.angular_velocity = angular_velocity
		s.acceleration = acceleration
		s.angular_acceleration = angular_acceleration
		return s


var _algorithm := Algorithm.STATIC
var _last := Situation.new() # the last spatial, at the time it was received
var _last_spatial = null # the last spatial value, to drop repeats
var _has_rates := false # the last spatial carries an angular velocity
var _smooth := Situation.new()
var _has_spatial := false
var _cached: Situation
var _cached_time := -1.0
var _resting := false # nothing moves until the next spatial: the smoothed situation is the last one


func has_spatial() -> bool:
	return _has_spatial


func get_algorithm() -> Algorithm:
	return _algorithm


## The last update as the host sent it, with the time it was received; velocity and acceleration in the axes of get_algorithm().
func get_update() -> Situation:
	return _last


## Stores a new RPR spatial (the Sen variant Dictionary {key, type, value}) received at `time`.
func update_spatial(spatial, time: float) -> void:
	if not spatial is Dictionary or not spatial.get("value") is Dictionary:
		return
	# A repeat of the last update brings no news: taking it as the state at `time` would pull a
	# moving entity back to where it was (publishers re-send unchanged values, e.g. on other
	# changes of the object)
	if spatial == _last_spatial:
		return
	_last_spatial = spatial
	var value: Dictionary = spatial["value"]
	var location = value.get("worldLocation")
	if not location is Dictionary:
		return
	# A default-constructed spatial (the Earth's centre) is not a position: objects published
	# before their first real update carry it
	if float(location.get("x", 0.0)) == 0.0 and float(location.get("y", 0.0)) == 0.0 			and float(location.get("z", 0.0)) == 0.0:
		return
	_algorithm = clampi(int(spatial.get("key", 0)), 0, Algorithm.FVB) as Algorithm
	var s := Situation.new()
	s.time = time
	s.is_frozen = value.get("isFrozen", false)
	s.x = location.get("x", 0.0)
	s.y = location.get("y", 0.0)
	s.z = location.get("z", 0.0)
	var o = value.get("orientation")
	if o is Dictionary:
		s.orientation = Vector3(o.get("psi", 0.0), o.get("theta", 0.0), o.get("phi", 0.0))
	var v = value.get("velocityVector")
	if v is Dictionary:
		s.velocity = Vector3(v.get("xVelocity", 0.0), v.get("yVelocity", 0.0), v.get("zVelocity", 0.0))
	var a = value.get("accelerationVector")
	if a is Dictionary:
		s.acceleration = Vector3(a.get("xAcceleration", 0.0), a.get("yAcceleration", 0.0), a.get("zAcceleration", 0.0))
	var w = value.get("angularVelocity")
	_has_rates = w is Dictionary
	if w is Dictionary:
		s.angular_velocity = Vector3(w.get("xAngularVelocity", 0.0), w.get("yAngularVelocity", 0.0), w.get("zAngularVelocity", 0.0))
	_last = s
	_has_spatial = true
	_cached_time = -1.0
	_resting = false


## The extrapolated (and, for world-referenced algorithms, smoothed) situation at `time`.
func situation(time: float) -> Situation:
	if _cached != null and _cached_time == time:
		return _cached
	if _resting:
		_cached.time = time
		_cached_time = time
		return _cached
	var update := _apply_algorithm(_algorithm, _last, time) if not stops else _until_stopped(time)
	if _is_body_referenced(_algorithm) or not smoothing:
		_cached = update
	else:
		_smooth_towards(update)
		_cached = _smooth
	_cached_time = time
	return _cached


## The last update carried on to `time`, or to the moment its deceleration stops it.
func _until_stopped(time: float) -> Situation:
	var v := _last.velocity
	var speed := v.length()
	var braking := -_last.acceleration.dot(v) / speed if speed > EPSILON else 0.0
	if braking <= EPSILON or time - _last.time <= speed / braking \
			or _algorithm in [Algorithm.STATIC, Algorithm.FPW, Algorithm.RPW, Algorithm.FPB, Algorithm.RPB]:
		return _apply_algorithm(_algorithm, _last, time)
	var s := _apply_algorithm(_algorithm, _last, _last.time + speed / braking)
	s.time = time
	s.velocity = Vector3.ZERO
	s.acceleration = Vector3.ZERO
	s.angular_velocity = Vector3.ZERO
	return s


# ------------------------------------------------------------------------------------------
# Algorithms (algorithms.cpp)
# ------------------------------------------------------------------------------------------

static func _is_body_referenced(algorithm: Algorithm) -> bool:
	return algorithm >= Algorithm.FPB


static func _apply_algorithm(algorithm: Algorithm, value: Situation, time: float) -> Situation:
	var s := value.copy()
	s.time = time
	if value.is_frozen:
		return s
	var delta := time - value.time
	match algorithm:
		Algorithm.STATIC:
			s.velocity = Vector3.ZERO
			s.angular_velocity = Vector3.ZERO
			s.acceleration = Vector3.ZERO
			s.angular_acceleration = Vector3.ZERO
		Algorithm.FPW:
			_extrapolate_location_world(s, value, delta)
			s.angular_velocity = Vector3.ZERO
			s.acceleration = Vector3.ZERO
		Algorithm.FPB:
			_extrapolate_location_body(s, value, delta)
			s.angular_velocity = Vector3.ZERO
			s.acceleration = Vector3.ZERO
		Algorithm.RPW:
			_extrapolate_location_world(s, value, delta)
			s.orientation = extrapolate_orientation(value.orientation, delta, value.angular_velocity)
			s.acceleration = Vector3.ZERO
		Algorithm.RPB:
			_extrapolate_location_body(s, value, delta)
			s.orientation = extrapolate_orientation(value.orientation, delta, value.angular_velocity)
			s.acceleration = Vector3.ZERO
		Algorithm.RVW:
			_extrapolate_location_world(s, value, delta)
			s.orientation = extrapolate_orientation(value.orientation, delta, value.angular_velocity)
		Algorithm.RVB:
			_extrapolate_location_body(s, value, delta)
			s.orientation = extrapolate_orientation(value.orientation, delta, value.angular_velocity)
			s.velocity = value.velocity + value.acceleration * delta
		Algorithm.FVW:
			# As in Sen: the orientation goes through extrapolateOrientation with the (zero) angular velocity
			_extrapolate_location_world(s, value, delta)
			s.orientation = extrapolate_orientation(value.orientation, delta, value.angular_velocity)
			s.velocity = value.velocity + value.acceleration * delta
		Algorithm.FVB:
			_extrapolate_location_body(s, value, delta)
			s.velocity = value.velocity + value.acceleration * delta
			s.angular_velocity = Vector3.ZERO
	s.angular_acceleration = Vector3.ZERO # no RPR spatial carries it
	return s


# ------------------------------------------------------------------------------------------
# Helpers (utils.cpp)
# ------------------------------------------------------------------------------------------

## p + v t + a t^2 / 2, in world (ECEF) axes. Writes the location of `out`.
static func _extrapolate_location_world(out: Situation, value: Situation, delta: float) -> void:
	var half_t2 := 0.5 * delta * delta
	out.x = value.x + value.velocity.x * delta + value.acceleration.x * half_t2
	out.y = value.y + value.velocity.y * delta + value.acceleration.y * half_t2
	out.z = value.z + value.velocity.z * delta + value.acceleration.z * half_t2


## Body-referenced integration with the R1 / R2 matrices of the angular velocity.
static func _extrapolate_location_body(out: Situation, value: Situation, delta: float) -> void:
	var q := quat_from_orientation(value.orientation)
	var d := q * (_r1(value.angular_velocity, delta, value.velocity)) + q * (_r2(value.angular_velocity, delta, value.acceleration))
	out.x = value.x + d.x
	out.y = value.y + d.y
	out.z = value.z + d.z


## makeR1(omega, delta) * v
static func _r1(omega: Vector3, delta: float, v: Vector3) -> Vector3:
	var w := omega.length()
	if w == 0.0:
		return v * delta
	var angle := w * delta
	return omega * omega.dot(v) * ((angle - sin(angle)) / (w * w * w)) + v * (sin(angle) / w) \
			+ omega.cross(v) * ((1.0 - cos(angle)) / (w * w))


## makeR2(omega, delta) * v
static func _r2(omega: Vector3, delta: float, v: Vector3) -> Vector3:
	var w := omega.length()
	if w == 0.0:
		return v * 0.5 * delta * delta
	var w2 := w * w
	var angle := w * delta
	var s := sin(angle)
	var c := cos(angle)
	return omega * omega.dot(v) * ((0.5 * w2 * delta * delta - c - w * delta * s + 1.0) / (w2 * w2)) \
			+ v * ((c + w * delta * s - 1.0) / w2) + omega.cross(v) * ((s - w * delta * c) / (w2 * w))


## Rotates the orientation by the angular velocity (body axes) over `delta` seconds.
static func extrapolate_orientation(orientation: Vector3, delta: float, angular_velocity: Vector3,
		angular_acceleration := Vector3.ZERO) -> Vector3:
	var q := quat_from_orientation(orientation)
	# Equivalent angular velocity in world axes over the interval
	var eq_omega := q * angular_velocity + q * angular_acceleration * 0.5 * delta
	var length := eq_omega.length()
	if length < 1e-7:
		return orientation
	# Sen: orientationQuat.makeRotate(angle, axis) = orientation, then the world rotation
	q = Quaternion(eq_omega / length, length * delta) * q
	return euler_from_quat(q)


## Rotation body -> ECEF of RPR Euler angles: Rz(psi) Ry(theta) Rx(phi) (Sen Quatd(yaw, pitch, bank)).
static func quat_from_orientation(o: Vector3) -> Quaternion:
	return Quaternion(Vector3(0, 0, 1), o.x) * Quaternion(Vector3(0, 1, 0), o.y) * Quaternion(Vector3(1, 0, 0), o.z)


## Sen Quat::getRotateInEulerYPB: (yaw, pitch, bank) = (psi, theta, phi).
static func euler_from_quat(q: Quaternion) -> Vector3:
	var sqw := q.w * q.w
	var sqx := q.x * q.x
	var sqy := q.y * q.y
	var sqz := q.z * q.z
	var sine := -2.0 * (q.x * q.z - q.y * q.w) / (sqx + sqy + sqz + sqw)
	if absf(sine) > 1.0 - 1e-6:
		return Vector3(2.0 * atan2(q.z, q.w), asin(clampf(sine, -1.0, 1.0)), 0.0)
	return Vector3(atan2(2.0 * (q.x * q.y + q.z * q.w), sqx - sqy - sqz + sqw),
			asin(clampf(sine, -1.0, 1.0)),
			atan2(2.0 * (q.y * q.z + q.x * q.w), -sqx - sqy + sqz + sqw))


static func _has_velocity(v: Vector3) -> bool:
	return absf(v.x) > EPSILON or absf(v.y) > EPSILON or absf(v.z) > EPSILON


# ------------------------------------------------------------------------------------------
# Smoothing (DeadReckonerBase::smooth, impl::smoothImpl)
# ------------------------------------------------------------------------------------------

func _smooth_towards(update: Situation) -> void:
	# No smoothing when frozen, or for long gaps in time or distance: jump to the update
	var dx := update.x - _smooth.x
	var dy := update.y - _smooth.y
	var dz := update.z - _smooth.z
	if update.is_frozen or update.time - _smooth.time > max_delta_time \
			or sqrt(dx * dx + dy * dy + dz * dz) > max_distance:
		_smooth = update.copy()
		_resting = update.is_frozen
		return

	var s := _smooth
	var delta := update.time - s.time
	if delta <= 1e-6:
		s.time = update.time
		s.is_frozen = update.is_frozen
		return
	var t := position_convergence_time
	var to := orientation_convergence_time if _has_rates else unrated_orientation_convergence_time
	var damping := orientation_damping if _has_rates else unrated_orientation_damping
	# The rotations stay quaternions between the steps (Sen goes through Euler angles each time): this runs for every
	# entity in every frame, more often the slower the frame is
	var smoothed := quat_from_orientation(s.orientation)
	var updated := quat_from_orientation(update.orientation)
	var turn := updated * update.angular_velocity # world axes
	var turn_rate := turn.length()
	var turn_axis := turn / turn_rate if turn_rate >= 1e-7 else Vector3.ZERO
	var delta_theta := Vector3.ZERO
	while delta > 1e-6:
		var step := minf(smoothing_interval, delta)
		# Negative: from the update back to the end of this step
		var time_from_update := -delta + step

		# Position: a critically damped pull towards the extrapolated update
		var half_step2 := 0.5 * step * step
		s.x += s.velocity.x * step + s.acceleration.x * half_step2
		s.y += s.velocity.y * step + s.acceleration.y * half_step2
		s.z += s.velocity.z * step + s.acceleration.z * half_step2
		s.velocity += s.acceleration * step
		var half_t2 := 0.5 * time_from_update * time_from_update
		var p1 := Vector3(update.x + update.velocity.x * time_from_update + update.acceleration.x * half_t2 - s.x,
				update.y + update.velocity.y * time_from_update + update.acceleration.y * half_t2 - s.y,
				update.z + update.velocity.z * time_from_update + update.acceleration.z * half_t2 - s.z)
		var v1 := update.velocity + update.acceleration * time_from_update
		# (p1 + v1 t + a1 t^2/2 - p0 - v0 t) 2/t^2 + (v1 - v0) damping, with p1 already relative to p0
		s.acceleration = (p1 + v1 * t + update.acceleration * 0.5 * t * t - s.velocity * t) * 2.0 / (t * t) \
				+ (v1 - s.velocity) * position_damping
		# A stopped entity sits exactly on the update
		if not _has_velocity(s.velocity) and not _has_velocity(s.acceleration):
			s.x = update.x
			s.y = update.y
			s.z = update.z
			s.velocity = Vector3.ZERO
			s.acceleration = Vector3.ZERO

		# Orientation: the same pull on the rotation (extrapolate_orientation, on quaternions)
		var spin := smoothed * (s.angular_velocity + s.angular_acceleration * 0.5 * step)
		var spin_rate := spin.length()
		if spin_rate >= 1e-7:
			smoothed = (Quaternion(spin / spin_rate, spin_rate * step) * smoothed).normalized()
		s.angular_velocity += s.angular_acceleration * step
		var from_smoothed := smoothed.inverse()
		var target := Quaternion(turn_axis, turn_rate * time_from_update) * updated if turn_rate >= 1e-7 else updated
		# Sen q01 = fromSmoothed * target (OSG order) = target * fromSmoothed (Godot order)
		var q01 := target * from_smoothed
		# Sen Quat::getRotate: the angle in -pi..pi about the unit axis
		var sin_half := sqrt(q01.x * q01.x + q01.y * q01.y + q01.z * q01.z)
		delta_theta = Vector3.ZERO
		if sin_half != 0.0:
			var angle := 2.0 * atan2(sin_half, q01.w)
			if angle > PI:
				angle -= TAU
			delta_theta = from_smoothed * (Vector3(q01.x, q01.y, q01.z) * (angle / sin_half))
		var omega := update.angular_velocity - s.angular_velocity
		s.angular_acceleration = (delta_theta + omega * to) * 2.0 / (to * to) + omega * damping

		s.time += step
		delta -= step
	s.orientation = euler_from_quat(smoothed)
	_resting = s.velocity == Vector3.ZERO and s.acceleration == Vector3.ZERO and update.velocity == Vector3.ZERO \
			and update.acceleration == Vector3.ZERO and update.angular_velocity == Vector3.ZERO \
			and s.angular_velocity.length_squared() < 1e-10 and delta_theta.length_squared() < 1e-10
	s.time = update.time
	s.is_frozen = update.is_frozen
