class_name HostCameraMotion
extends RefCounted
## Moves a camera that the host places itself (iris.FreeView) between two updates, as BaseEntityManager moves the entities.
##
## A host sends the camera's place 20 or 60 times a second. Shown only where the last update has it, the camera stands and jumps
## while an aircraft that it flies along with moves in every frame: the aircraft shakes in the picture, by metres. Here the camera
## goes on with the speed of its last updates, each counted from when the host committed it, through the same reckoner and
## smoothing as the entities.
##
## The class says nothing about speed, so it is measured over the last updates. A camera is carried on only once three updates in a
## row lie on one course: one that is set once, or cut to another place, is at once exactly where the host says. When the updates
## stop, Sen being silent about what does not change, the camera goes back to the last place given and stands there.
##
##   update(lla, angles, commit time (s, the host's clock; 0: unknown), age (s): how long ago it arrived, now), then in every
##   frame situation(now): `lla` and `angles` are what to show. `now` is IrisTime.steady().

## Seconds of updates that the speed is measured over.
const WINDOW := 0.25
## Longer between two updates (s): the camera was set anew.
const LONGEST_INTERVAL := 1.0
## Seconds in which a correction of the angles, and the way back to where the camera stopped, fade (time constant).
const FADE := 0.1
## The host's clock against ours, as in SenEntityStates: drift (s per s), and what is not a delay any more (s).
const DRIFT := 0.0002
const CLOCK_JUMP := 0.25

## What to show: latitude, longitude (degrees), height (m); yaw, pitch, roll (degrees).
var lla := PackedFloat64Array([0.0, 0.0, 0.0])
var angles := Vector3.ZERO

var _samples: Array[Sample] = [] # the last updates on one course, oldest first
var _reckoner := SenDeadReckoner.new()
var _given_lla := PackedFloat64Array([0.0, 0.0, 0.0])
var _moving := false
var _settling := false # the updates stopped: on the way back to the last place given
var _settled_off := Vector3.ZERO # how far past that place it was then (m, ECEF)
var _interval := 0.0
var _rate := Vector3.ZERO # degrees per second
var _angles_off := Vector3.ZERO # what was shown minus the newest update, when that came: fades
var _angles_off_at := 0.0
# The host's clock (SenEntityStates.madeAt)
var _timed := false
var _base := 0.0
var _base_at := 0.0
var _late := 0


class Sample:
	var host_time := 0.0 # on the host's clock
	var made := 0.0 # on ours
	var x := 0.0
	var y := 0.0
	var z := 0.0
	var angles := Vector3.ZERO


## Smooths as the entities do: what it corrects in the aircraft and in the camera is then the same.
func configure(manager: BaseEntityManager) -> void:
	_reckoner.smoothing = manager.smoothing
	_reckoner.position_convergence_time = manager.position_convergence_time
	_reckoner.position_damping = manager.position_damping
	_reckoner.max_delta_time = manager.max_delta_time
	_reckoner.max_distance = manager.max_distance
	_reckoner.smoothing_interval = manager.smoothing_interval


func is_moving() -> bool:
	return _moving


func update(new_lla: PackedFloat64Array, new_angles: Vector3, commit_time: float, age: float, now: float) -> void:
	var s := Sample.new()
	var ecef := CesiumGeoreference.lla_to_ecef(new_lla[0], new_lla[1], new_lla[2])
	s.x = ecef[0]
	s.y = ecef[1]
	s.z = ecef[2]
	s.angles = new_angles
	s.made = _made_at(commit_time, now - maxf(age, 0.0))
	s.host_time = commit_time if commit_time > 0.0 else s.made
	_given_lla = new_lla.duplicate()
	if not _samples.is_empty() and s.host_time == _samples[-1].host_time:
		_samples.pop_back() # the same moment, told in two parts
	var shown := angles_at(now)
	if not _on_course(s):
		_samples.clear()
	_samples.append(s)
	while _samples.size() > 3 and s.host_time - _samples[0].host_time > WINDOW:
		_samples.pop_front()
	if _samples.size() < 3:
		_stand()
		return
	if not _moving or _settling:
		_reckoner = _fresh_reckoner()
	_moving = true
	_settling = false
	var span := s.host_time - _samples[0].host_time
	_interval = span / (_samples.size() - 1)
	_rate = _between(_samples[0].angles, s.angles) / span
	_angles_off = Vector3.ZERO
	_angles_off = _between(angles_at(now), shown)
	_angles_off_at = now
	_reckoner.update_spatial(_spatial(s, _speed(_samples[0], s)), s.made)


## Works out `lla` and `angles` for this frame.
func situation(now: float) -> void:
	if _moving and now - _samples[-1].made > _longest_silence():
		if not _settling:
			_settling = true
			var shown := angles_at(now)
			_rate = Vector3.ZERO
			_angles_off = Vector3.ZERO
			_angles_off = _between(_samples[-1].angles, shown)
			_angles_off_at = now
			var past := _reckoner.situation(now)
			_settled_off = Vector3(past.x - _samples[-1].x, past.y - _samples[-1].y, past.z - _samples[-1].z)
		elif now - _angles_off_at > 10.0 * FADE:
			_samples = [_samples[-1]]
			_stand()
	if not _moving:
		return
	if _settling:
		var off := _settled_off * exp(-(now - _angles_off_at) / FADE)
		lla = CesiumGeoreference.ecef_to_lla(_samples[-1].x + off.x, _samples[-1].y + off.y, _samples[-1].z + off.z)
	else:
		var s := _reckoner.situation(now)
		lla = CesiumGeoreference.ecef_to_lla(s.x, s.y, s.z)
	angles = angles_at(now)


## The angles at `now`: the last update's, turned on at the rate measured.
func angles_at(now: float) -> Vector3:
	if not _moving:
		return angles
	var out := _samples[-1].angles + _rate * (now - _samples[-1].made)
	if _reckoner.smoothing:
		out += _angles_off * exp(-maxf(now - _angles_off_at, 0.0) / FADE)
	return Vector3(fposmod(out.x, 360.0), clampf(out.y, -90.0, 90.0), wrapf(out.z, -180.0, 180.0))


## Exactly where the host has it.
func _stand() -> void:
	_moving = false
	_settling = false
	lla = _given_lla.duplicate()
	angles = _samples[-1].angles


## A host that says nothing for longer has stopped the camera.
func _longest_silence() -> float:
	return clampf(_interval * 2.0, 0.1, LONGEST_INTERVAL)


## Whether `s` is about where the updates before it lead: else the camera was put somewhere else.
func _on_course(s: Sample) -> bool:
	if _samples.is_empty():
		return false
	var last := _samples[-1]
	var dt := s.host_time - last.host_time
	if dt <= 0.0 or dt > LONGEST_INTERVAL:
		return false
	if _samples.size() == 1:
		return true # two make a course, the third says whether it is one
	var span := last.host_time - _samples[0].host_time
	var speed := _speed(_samples[0], last)
	var rate := _between(_samples[0].angles, last.angles) / span
	# Generous: hosts do not commit evenly, and a cut to a place this near is not seen as one
	var off := Vector3(s.x - last.x, s.y - last.y, s.z - last.z) - speed * dt
	var turned := _between(last.angles, s.angles) - rate * dt
	return off.length() <= 2.0 + 0.75 * speed.length() * dt and turned.length() <= 5.0 + 0.75 * rate.length() * dt


static func _speed(from: Sample, to: Sample) -> Vector3:
	return Vector3(to.x - from.x, to.y - from.y, to.z - from.z) / (to.host_time - from.host_time)


## The shorter way round from one set of angles to another (degrees).
static func _between(from: Vector3, to: Vector3) -> Vector3:
	return Vector3(wrapf(to.x - from.x, -180.0, 180.0), to.y - from.y, wrapf(to.z - from.z, -180.0, 180.0))


static func _spatial(s: Sample, speed: Vector3) -> Dictionary:
	return {"key": SenDeadReckoner.Algorithm.FPW, "value": {
		"worldLocation": {"x": s.x, "y": s.y, "z": s.z},
		"velocityVector": {"xVelocity": speed.x, "yVelocity": speed.y, "zVelocity": speed.z},
	}}


func _fresh_reckoner() -> SenDeadReckoner:
	var r := SenDeadReckoner.new()
	for setting in [&"smoothing", &"position_convergence_time", &"position_damping", &"max_delta_time", &"max_distance", &"smoothing_interval"]:
		r.set(setting, _reckoner.get(setting))
	return r


## When the host made an update that arrived at `arrival`: the fastest one so far had no delay, the others have what they came
## later than that (as SenEntityStates does for the entities).
func _made_at(commit_time: float, arrival: float) -> float:
	if commit_time <= 0.0:
		return arrival
	var behind := arrival - commit_time
	var base := _base + (arrival - _base_at) * DRIFT
	if not _timed or behind <= base:
		_timed = true
		_take_base(behind, arrival)
		return arrival
	var delay := behind - base
	if delay > CLOCK_JUMP: # the host's clock was set, or runs at another speed
		_late += 1
		if _late >= 3:
			_take_base(behind, arrival)
		return arrival
	_take_base(base, arrival)
	return arrival - delay


func _take_base(base: float, at: float) -> void:
	_base = base
	_base_at = at
	_late = 0
