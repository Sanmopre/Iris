class_name PersonDriver
extends EntityBehaviour
## A person of the simulation (rpr.Lifeform, rpr.Human) as a moving human: BaseEntityManager.class_behaviours.
##
## The host says where the person is (spatial) and how it holds itself; this shows it:
##   - standing, walking and running follow the speed the person really has on the screen, so that feet do not slide; the
##     stanceCode only decides whether a speed in between is a fast walk or a slow run. Sideways and backwards steps too;
##   - stanceCode: kneeling, prone, crawling, squatting, crouching, sitting, swimming, jumping, parachuting (with its canopy),
##     surrender and detained (complianceState too); those that can move do when the person moves;
##   - damageState: destroyed falls down and stays there, moderateDamage limps;
##   - primaryWeaponState (a rifle) and secondaryWeaponState (a pistol): stowed, deployed, firingPosition; flashLightsOn;
##   - the feet stand on the ground that is drawn, when it is near the height the host gives (`GROUND_REACH`), each foot on its
##     own step or slope near the camera.
## The nearer a camera, the more often a person gets a new pose (UPDATE_DISTANCES), and seldom while no camera sees them (UNSEEN).

const Stance := SenRprEnumerationsV20.StanceCodeEnum32
const Weapon := SenRprEnumerationsV20.WeaponStateEnum32
const Damage := SenRprEnumerationsV20.DamageStatusEnum32
const Compliance := SenRprEnumerationsV20.ComplianceStateEnum32
const ATTRIBUTES: Array[StringName] = [&"stanceCode", &"primaryWeaponState", &"secondaryWeaponState", &"complianceState",
	&"flashLightsOn", &"damageState"]

## What the whole body does. WALK and RUN share the step.
enum Act { WALK, RUN, HURT, KNEEL, PRONE, SQUAT, CROUCH, SIT, SWIM, JUMP, LAND, PARACHUTE, DEAD }

## Clips by speed, the first one standing.
const WALK_CLIPS := ["walk_slow", "walk", "walk_fast"]
const RUN_CLIPS := ["run_slow", "run", "run_fast"]
const IDLE_CLIPS := ["idle_1", "idle_2", "idle_1", "idle_4", "idle_3", "idle_1", "idle_5"]
## Acts that rest in one clip and move in another.
const RESTING := {Act.KNEEL: ["kneel", "crouch_walk"], Act.PRONE: ["prone", "crawl"], Act.CROUCH: ["crouch", "crouch_walk"],
	Act.SWIM: ["tread", "swim"], Act.SQUAT: ["squat", "crouch_walk"]}
## Speed of the swimming clip's strokes (hips at 1 m).
const SWIM_SPEED := 0.9
## Seconds an act takes to become another.
const CHANGE_SECONDS := {Act.DEAD: 0.12, Act.JUMP: 0.1, Act.LAND: 0.08, Act.SIT: 0.7, Act.PRONE: 0.8, Act.KNEEL: 0.5, Act.CROUCH: 0.45,
	Act.SQUAT: 0.6, Act.PARACHUTE: 0.4}
const DEFAULT_CHANGE := 0.35
## m/s: slower is standing; where a walk becomes a run and back (hips at 1 m), when the stance does not say.
const STANDING := 0.06
const RUN_FROM := 2.35
const WALK_FROM := 2.0
## Beyond these distances from the nearest camera (m) a new pose 30, 15, 8, 4, 2 times a second; nearer, in every frame.
const UPDATE_DISTANCES := [30.0, 70.0, 150.0, 300.0, 600.0]
## Seconds between the poses of a person no camera sees, and how near to the edge of the view (m) counts as seen: their shadow.
const UNSEEN := 0.125
const UNSEEN_MARGIN := 15.0
## Footprints in the snow are made nearer than this (m).
const PRINTS_DISTANCE := 60.0
## Each foot finds its own ground nearer than this (m).
const FEET_DISTANCE := 45.0
## Beyond this in one frame the person was put elsewhere (m).
const JUMP_DISTANCE := 4.0

## How far the drawn ground may be from the height given by the host (m): higher up people are on something Iris does not know,
## and stay there.
const GROUND_REACH := 1.6

var animator: PersonAnimator
var gear: PersonGear

var _placement := Transform3D.IDENTITY # the model in the body frame
var _sex := "m"
var _scale := 1.0
var _seed := 0
var _act := Act.WALK
var _act_since := -100.0
var _before := Act.WALK
var _before_since := -100.0
var _changed := -100.0
var _landed := -100.0
var _phase := 0.0 # of the steps, 0..1
var _printed := -1 # half of the round of the last footprint
var _given_phase := NAN
var _velocity := Vector3.ZERO # engine axes, smoothed
var _speed := 0.0 # along the ground, m/s
var _last := PackedFloat64Array([0.0, 0.0, 0.0])
var _placed := false
var _measured_at := 0.0
var _passed := 0.0 # seconds since the last place()
var _yaw_rate := 0.0
var _facing := Vector3.FORWARD
var _aside := 0.0 # radians between where it looks and where it walks
var _backwards := false
var _turned_since := 0.0
var _arms := "" # clip over the arms
var _arms_share := 0.0
var _posed_at := -100.0
var _poses := 0
var _turn := 0
var _ground := GroundHeight.new()
var _feet: Array[GroundHeight] = [GroundHeight.new(), GroundHeight.new()]
var _lift := 0.0 # of the whole person, smoothed
var _foot_lift := [0.0, 0.0]
var _grounded := false
var _given_ground := Vector3(NAN, 0.0, 0.0) # from the main computer of several
var _firm_at := 0.0
var _stance := 0
var _primary := 0
var _secondary := 0
var _torch := false
var _damage := 0
var _surrender := false
var _detained := false


func start() -> void:
	name = "Person"
	watch(ATTRIBUTES, _read)
	_seed = hash([entity.sen_object.get_name(), "person"])
	var rng := IrisFx.random(_seed)
	_scale = rng.randf_range(0.965, 1.035)
	_phase = rng.randf()
	_ground.above = 1.2
	_ground.step = 0.35
	for foot in _feet:
		foot.above = 0.7
		foot.below = 1.2
		foot.step = 0.07
	_read()
	# As it is when it appears, not on its way there
	_act = _wanted_act()
	_before = _act


func visual_changed() -> void:
	animator = null
	gear = null
	var visual := entity.visual
	if visual == null:
		return
	if not PersonAnimator.fits(visual):
		# The stand-in: nobody rather than a cube, while the model is on its way
		visual.visible = not (manager.model_registry != null and manager.model_registry.is_loading(entity.model))
		return
	visual.visible = true
	animator = PersonAnimator.new(visual.get_child(0))
	gear = PersonGear.new()
	gear.setup(animator)
	_placement = visual.transform
	var definition := manager.model_registry.get_definition(entity.model) if manager.model_registry != null else null
	var person = definition.raw.get("person", {}) if definition != null else {}
	_sex = "f" if person is Dictionary and str(person.get("female", "false")) == "true" else "m"
	_posed_at = -100.0


func _read() -> void:
	_stance = int(attribute(&"stanceCode", 0))
	_primary = int(attribute(&"primaryWeaponState", 0))
	_secondary = int(attribute(&"secondaryWeaponState", 0))
	_torch = bool(attribute(&"flashLightsOn", false))
	_damage = int(attribute(&"damageState", 0))
	var compliance := int(attribute(&"complianceState", 0))
	_surrender = _stance == Stance.surrender or compliance == Compliance.surrender
	_detained = _stance == Stance.detained or compliance == Compliance.detained
	_posed_at = -100.0 # show it now


## What moves in this person, for the other computers that show the scene: the step (BaseEntityManager.get_situations).
func shared_motion() -> float:
	return _phase


func follow_motion(value: float) -> void:
	_given_phase = value


func shared_ground() -> Vector3:
	return Vector3(_lift, 1.0 if _grounded else 0.0, 0.0)


func follow_ground(value: Vector3) -> void:
	_given_ground = value


## For tests and the debug panel.
func get_state() -> Dictionary:
	return {"act": Act.keys()[_act], "speed": _speed, "phase": _phase, "arms": _arms if _arms_share > 0.5 else "", "lift": _lift,
		"on_ground": _grounded, "poses": _poses, "aside": rad_to_deg(_aside), "backwards": _backwards}


func place() -> void:
	if animator == null:
		return
	var up := _up()
	_measure(up)
	_choose_act()
	_step()
	_stand(up)
	var distance := apparent_distance(entity.global_position)
	# By the time all computers share, so that they show the same poses
	var interval := 0.0
	for limit in UPDATE_DISTANCES:
		if distance > limit:
			interval = maxf(interval * 2.0, 1.0 / 30.0)
	if interval < UNSEEN and not in_view(entity.global_position, UNSEEN_MARGIN):
		interval = UNSEEN
	if interval > 0.0:
		var turn := floori((IrisTime.now() + float(_seed % 1009) * 0.0137) / interval)
		if turn == _turn and _posed_at >= 0.0:
			return
		_turn = turn
	var passed := clampf(now - _posed_at, 0.0, 1.0)
	_posed_at = now
	_pose(up, distance, passed)
	if distance < PRINTS_DISTANCE:
		_leave_prints()


## Footprints in the snow: twice in a round of the steps, where the foot is that the person stands on then.
func _leave_prints() -> void:
	var half := int(_phase * 2.0)
	if half == _printed or not _grounded or not _steps():
		return
	_printed = half
	var weather := IrisNodes.find(get_tree(), &"GroundWeather") as GroundWeather
	if weather == null or not weather.takes_tracks():
		return
	var to_world := animator.skeleton.global_transform
	var left := animator.pose("L Foot").origin
	var right := animator.pose("R Foot").origin
	var at := to_world * (left if left.y < right.y else right)
	var ahead := _facing.rotated(_up(), _aside)
	weather.press_snow(at - ahead * 0.09, at + ahead * 0.21, 0.115, true)


## The local vertical, in engine axes.
func _up() -> Vector3:

	return (to_engine * Vector3(entity.ecef[0], entity.ecef[1], entity.ecef[2])).normalized()


## How the person moves, from where it is shown in this frame and was in the last one.
func _measure(up: Vector3) -> void:
	var moved := Vector3(entity.ecef[0] - _last[0], entity.ecef[1] - _last[1], entity.ecef[2] - _last[2])
	for i in 3:
		_last[i] = entity.ecef[i]
	var ahead := -entity.global_basis.z
	var level := ahead - up * ahead.dot(up)
	if level.length() < 0.2: # lying in the data, or no orientation at all: it looks where it goes
		level = _velocity - up * _velocity.dot(up) if _velocity.length() > 0.2 else _facing - up * _facing.dot(up)
	level = level.normalized() if level.length() > 1e-3 else up.cross(Vector3.RIGHT).normalized()
	_passed = now - _measured_at # not `delta`, which is cut: the way since then is not
	_measured_at = now
	if not _placed or moved.length() > maxf(JUMP_DISTANCE, 60.0 * _passed):
		_placed = true
		_velocity = Vector3.ZERO
		_yaw_rate = 0.0
		_facing = level
		_ground.reset()
		for foot in _feet:
			foot.reset()
		return
	if _passed <= 0.0:
		_facing = level
		return
	var velocity := to_engine * moved / _passed
	_velocity = _velocity.lerp(velocity, 1.0 - exp(-_passed / 0.12))
	_yaw_rate = lerpf(_yaw_rate, _facing.signed_angle_to(level, up) / _passed, 1.0 - exp(-_passed / 0.15))
	_facing = level
	var flat := _velocity - up * _velocity.dot(up)
	_speed = flat.length()
	if _speed < STANDING:
		_speed = 0.0
	var aside := 0.0
	if _speed > 0.25:
		aside = _facing.signed_angle_to(flat, up)
		# Backwards only after a while: a correction of the dead reckoning may put a person back for a moment
		var turned := absf(aside) > deg_to_rad(82.0 if _backwards else 98.0)
		if turned == _backwards:
			_turned_since = now
		elif now - _turned_since > 0.3:
			_backwards = turned
			_turned_since = now
		if turned:
			aside -= signf(aside) * PI
	else:
		_backwards = false
		_turned_since = now
	_aside = lerp_angle(_aside, clampf(aside, -1.35, 1.35), 1.0 - exp(-_passed / 0.2))


# ----------------------------------------------------------------------------------------------- what it does

func _wanted_act() -> Act:
	if _damage == Damage.destroyed:
		return Act.DEAD
	match _stance:
		Stance.kneeling: return Act.KNEEL
		Stance.prone, Stance.crawling: return Act.PRONE
		Stance.squatting: return Act.SQUAT
		Stance.crouching: return Act.CROUCH
		Stance.sitting: return Act.SIT
		Stance.swimming: return Act.SWIM
		Stance.parachuting: return Act.PARACHUTE
		Stance.jumping: return Act.JUMP
	if _act == Act.JUMP or _act == Act.PARACHUTE:
		_landed = now
		return Act.LAND
	if _act == Act.LAND and now - _landed < 0.9 and _speed < 1.0:
		return Act.LAND
	if _damage == Damage.moderateDamage:
		return Act.HURT
	var pace := _speed / _hips()
	match _stance:
		Stance.uprightWalking: return Act.RUN if pace > 3.4 else Act.WALK
		Stance.uprightRunning: return Act.RUN if pace > 1.3 else Act.WALK
	return Act.RUN if pace > (WALK_FROM if _act == Act.RUN else RUN_FROM) else Act.WALK


func _choose_act() -> void:
	var wanted := _wanted_act()
	if wanted == _act:
		return
	if now - _changed < 0.15 and wanted != Act.DEAD: # let the last change get going
		return
	_before = _act
	_before_since = _act_since
	_act = wanted
	_act_since = now
	_changed = now


func _hips() -> float:
	return animator.hips * _scale if animator != null else 0.9


## Speed the legs go at: turning on the spot takes steps as well.
func _pace() -> float:
	var turning := absf(_yaw_rate) * 0.28 if absf(_yaw_rate) > 0.5 else 0.0
	return maxf(_speed, turning) / _hips()


## The step goes on by the way walked.
func _step() -> void:
	if not is_nan(_given_phase):
		_phase = _given_phase
		return
	var pace := _pace()
	if pace <= 0.0 or _passed <= 0.0:
		return
	var rate := 0.0
	match _act:
		Act.WALK: rate = _gait(WALK_CLIPS, pace)[3]
		Act.RUN: rate = _gait(RUN_CLIPS, pace)[3]
		Act.HURT: rate = _gait(["walk_hurt"], pace)[3]
		Act.KNEEL, Act.PRONE, Act.CROUCH, Act.SQUAT:
			var clip: String = RESTING[_act][1]
			rate = pace / PersonAnimator.speed(clip) / PersonAnimator.length(clip)
		Act.SWIM:
			rate = pace / SWIM_SPEED / PersonAnimator.length("swim")
	_phase = fposmod(_phase + (-rate if _backwards else rate) * _passed, 1.0)


## [slower clip ("" = standing), faster clip, share of the faster one, steps per second] for a pace (hips at 1 m).
func _gait(clips: Array, pace: float) -> Array:
	var slow := ""
	var slow_speed := 0.0
	var slow_rate := 0.0
	for clip in clips:
		var fast: String = clip + "_" + _sex
		var speed := PersonAnimator.speed(fast)
		var rate := 1.0 / PersonAnimator.length(fast)
		if pace <= speed:
			if slow.is_empty():
				# Slower than the slowest: shorter steps, and fewer
				var share := sqrt(pace / speed) if clips[0] != "run_slow" else 1.0
				return ["", fast, share, rate * (pace / speed) / maxf(share, 1e-3)]
			var share := (pace - slow_speed) / (speed - slow_speed)
			return [slow, fast, share, lerpf(slow_rate, rate, share)]
		slow = fast
		slow_speed = speed
		slow_rate = rate
	return [slow, slow, 1.0, slow_rate * pace / slow_speed]


# ----------------------------------------------------------------------------------------------- where it stands

func _stand(up: Vector3) -> void:
	var act := _act
	var afloat := act == Act.SWIM or act == Act.PARACHUTE
	var target := 0.0
	_grounded = false
	if manager.people_follow_ground and not afloat:
		_ground.ask(entity.global_position, up)
		var offset := _ground.offset(entity.global_position, up)
		if _ground.found and absf(offset) < GROUND_REACH and (act != Act.JUMP or offset > 0.0):
			target = offset
			_grounded = true
			# A sudden hole may be no more than a gap between two pieces of the ground
			if target > _lift - 0.45 or _posed_at < 0.0:
				_firm_at = now
			elif now - _firm_at < 0.4:
				target = _lift
	_lift = target if absf(target - _lift) > 1.0 or _posed_at < 0.0 else lerpf(_lift, target, 1.0 - exp(-delta / 0.08))
	if is_finite(_given_ground.x):
		# The main computer of several found the ground: the same here
		_lift = _given_ground.x
		_grounded = _given_ground.y > 0.5
	# The body lies along the slope, and stands upright on it
	var vertical := up
	if _grounded and (act == Act.PRONE or act == Act.DEAD) and _ground.normal.dot(up) > 0.5:
		vertical = up.slerp(_ground.normal, _change())
	var ahead := _facing.rotated(up, _aside) if absf(_aside) > 0.001 and _steps() else _facing
	ahead = (ahead - vertical * ahead.dot(vertical)).normalized()
	var body := Basis(ahead.cross(vertical).normalized(), vertical, -ahead).scaled(Vector3.ONE * _scale)
	var at := Transform3D(body, entity.global_position + up * _lift)
	entity.visual.transform = entity.global_transform.affine_inverse() * at * _placement


func _steps() -> bool:
	return _act == Act.WALK or _act == Act.RUN or _act == Act.HURT


## Share of the present act, 0..1, since it began.
func _change() -> float:
	return smoothstep(0.0, 1.0, (now - _changed) / CHANGE_SECONDS.get(_act, DEFAULT_CHANGE))


# ----------------------------------------------------------------------------------------------- its pose

func _pose(up: Vector3, distance: float, passed: float) -> void:
	_poses += 1
	var share := _change()
	_layer(0, _before if share < 1.0 else _act, _before_since if share < 1.0 else _act_since)
	if share < 1.0:
		_layer(1, _act, _act_since)
	animator.fade(share if share < 1.0 else 0.0)
	var upright := _act in [Act.WALK, Act.RUN, Act.HURT, Act.KNEEL, Act.CROUCH, Act.LAND]
	var arms := _wanted_arms() if upright else ""
	if _act == Act.PRONE and _speed < 0.2 and share > 0.7 and _primary >= Weapon.deployed and not _surrender:
		arms = "rifle_aim"
	if arms != _arms and _arms_share <= 0.01:
		_arms = arms
	_arms_share = move_toward(_arms_share, 1.0 if arms == _arms and not arms.is_empty() else 0.0, passed / 0.3)
	if _arms.is_empty():
		_arms_share = 0.0
	var arms_time := fposmod(IrisTime.now() + _seed % 97, PersonAnimator.length(_arms)) if not _arms.is_empty() else 0.0
	animator.arms(_arms, arms_time, smoothstep(0.0, 1.0, _arms_share))
	animator.apply()
	if absf(_aside) > 0.05 and _steps():
		# The legs go one way, the chest and the head still look ahead
		for bone in ["Spine", "Spine1", "Spine2"]:
			animator.turn_bone(bone, Quaternion(Vector3.UP, -_aside / 3.0))
	if _arms_share > 0.0 and _arms.ends_with("aim"):
		_level_arms(arms_time, smoothstep(0.0, 1.0, _arms_share))
	elif _arms_share > 0.0 and _arms == "pistol_low":
		for bone in ["L UpperArm", "R UpperArm"]:
			animator.turn_bone(bone, Quaternion(Vector3.RIGHT, 0.75 * smoothstep(0.0, 1.0, _arms_share)))
	if distance < FEET_DISTANCE and _grounded and (_steps() or _act == Act.LAND) and manager.people_follow_ground:
		_place_feet(up, passed)
	else:
		_foot_lift = [0.0, 0.0]
	_carry(upright, arms)


## Two clips of an act for a layer of the animator, at their moments.
func _layer(layer: int, act: Act, since: float) -> void:
	var first := ""
	var second := ""
	var share := 0.0
	var second_time := 0.0
	var pace := _pace()
	match act:
		Act.WALK, Act.RUN, Act.HURT:
			var gait := _gait({Act.WALK: WALK_CLIPS, Act.RUN: RUN_CLIPS, Act.HURT: ["walk_hurt"]}[act], pace)
			first = gait[0]
			second = gait[1]
			share = gait[2]
			second_time = _phase * PersonAnimator.length(second)
			if not first.is_empty():
				animator.lower(layer, first, _phase * PersonAnimator.length(first), second, second_time, share)
				return
		Act.KNEEL, Act.PRONE, Act.CROUCH, Act.SWIM, Act.SQUAT:
			first = RESTING[act][0]
			if act == Act.SQUAT:
				first += "_" + _sex
			second = RESTING[act][1]
			share = smoothstep(0.05, 0.35, _speed)
			animator.lower(layer, first, _loop_time(first), second, _phase * PersonAnimator.length(second), share)
			return
		Act.SIT:
			first = "sit_%d_%s" % [1 + _seed % 2, _sex]
			animator.lower(layer, first, _loop_time(first), first, _loop_time(first), 0.0)
			return
		Act.PARACHUTE:
			animator.lower(layer, "parachute", _loop_time("parachute"), "parachute", _loop_time("parachute"), 0.0)
			return
		Act.JUMP:
			var into := now - since
			var takeoff := PersonAnimator.length("jump")
			animator.lower(layer, "jump", minf(into * 1.6, takeoff), "fall", _loop_time("fall"), smoothstep(0.6, 0.85, into))
			return
		Act.LAND, Act.DEAD:
			var clip := "land" if act == Act.LAND else "die"
			var time := clampf(now - since, 0.0, PersonAnimator.length(clip))
			animator.lower(layer, clip, time, clip, time, 0.0)
			return
	var idle := _idle()
	animator.lower(layer, idle[0], idle[1], second, second_time, share if pace > 0.0 else 0.0)


func _loop_time(clip: String) -> float:
	return fposmod(IrisTime.now() + float(_seed % 1009), PersonAnimator.length(clip))


## The clip of standing still and its moment: one after the other, each person at another place of the row.
func _idle() -> Array:
	var whole := 0.0
	for clip in IDLE_CLIPS:
		whole += PersonAnimator.length(clip + "_" + _sex)
	var time := fposmod(IrisTime.now() + float(_seed % 1009), whole)
	for clip in IDLE_CLIPS:
		var length := PersonAnimator.length(clip + "_" + _sex)
		if time < length:
			return [clip + "_" + _sex, time]
		time -= length
	return ["idle_1_" + _sex, 0.0]


func _wanted_arms() -> String:
	if _surrender:
		return "arms_up"
	if _detained:
		return "arms_back"
	if _primary == Weapon.firingPosition:
		return "rifle_aim"
	if _secondary == Weapon.firingPosition:
		return "pistol_aim"
	if _primary == Weapon.deployed:
		return "rifle_low"
	if _secondary == Weapon.deployed:
		return "pistol_low"
	return "lamp" if _torch else ""


## Someone who aims points ahead, whatever the body does: shoulders and head are turned as in the clip, not as the chest.
func _level_arms(time: float, share: float) -> void:
	var turn := Quaternion(Vector3.UP, -_aside) if absf(_aside) > 0.05 and _steps() else Quaternion.IDENTITY
	for bone in ["Neck", "Head", "L Clavicle", "R Clavicle"]:
		animator.set_global_rotation(bone, animator.pose(bone).basis.get_rotation_quaternion().slerp(
				turn * animator.clip_rotation(_arms, time, bone), share))


## Each foot on the ground under it: the hips go down to the lower one, the other leg bends.
func _place_feet(up: Vector3, passed: float) -> void:
	var skeleton := animator.skeleton
	var to_world := skeleton.global_transform
	var unit := to_world.basis.y.length()
	var body := entity.global_position + up * _lift
	var tilts := [Quaternion.IDENTITY, Quaternion.IDENTITY]
	for i in 2:
		var foot := to_world * animator.pose(["L", "R"][i] + " Foot").origin
		# The point under the ankle, at the height the person stands on
		var under := foot - up * (foot - body).dot(up)
		_feet[i].ask(under, up)
		var lift := 0.0
		if _feet[i].found:
			lift = clampf(_feet[i].offset(under, up), -0.4, 0.4)
			var normal := (to_world.basis.inverse() * _feet[i].normal).normalized()
			if normal.y > 0.8:
				tilts[i] = Quaternion(Vector3.UP, normal)
		_foot_lift[i] = lerpf(_foot_lift[i], lift, 1.0 - exp(-passed / 0.07))
	var low := minf(minf(_foot_lift[0], _foot_lift[1]), 0.0)
	if absf(_foot_lift[0]) < 0.004 and absf(_foot_lift[1]) < 0.004:
		return
	var ankles := [animator.pose("L Foot").origin, animator.pose("R Foot").origin]
	animator.move_hips(Vector3(0, low / unit, 0))
	for i in 2:
		animator.reach(["L", "R"][i], ankles[i] + Vector3(0, _foot_lift[i] / unit, 0), tilts[i])


func _carry(upright: bool, arms: String) -> void:
	var ready := arms == _arms and _arms_share > 0.45
	var lying := _act == Act.PRONE
	var rifle := PersonGear.Carry.NONE
	if _primary >= Weapon.deployed and ready and _arms.begins_with("rifle"):
		rifle = PersonGear.Carry.HANDS
	elif _primary != Weapon.noWeapon:
		rifle = PersonGear.Carry.BACK
	var pistol := PersonGear.Carry.HANDS if ready and _arms.begins_with("pistol") else PersonGear.Carry.NONE
	var torch := _torch and (upright and (ready or not _arms.is_empty()) or lying) and _act != Act.DEAD
	var open := clampf((now - _act_since) / 1.2, 0.02, 1.0) if _act == Act.PARACHUTE else 0.0
	if _act == Act.PARACHUTE and _before == Act.PARACHUTE:
		open = 1.0
	gear.place(rifle, pistol, torch, smoothstep(0.0, 1.0, open), IrisFx.exposure(get_tree()) if torch else 0.0,
			Vector3.BACK.rotated(Vector3.UP, -_aside if _steps() else 0.0) if _arms == "rifle_aim" else Vector3.ZERO)
