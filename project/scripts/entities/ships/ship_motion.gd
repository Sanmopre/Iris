class_name ShipMotion
extends RefCounted
## How a ship moves on the water: up and down (heave), over its length (pitch) and to its sides (roll), from the height of the water
## under each part of its hull (ShipHull.COLUMNS columns). Position and heading are not its business.
##
## Every column carries as much as it is under water, so a ship lifts its bow to a wave, rolls in a beam sea, slams, and hardly
## notices waves much shorter than itself. The water around the hull that moves with it makes it heavier, and brakes it.

const GRAVITY := 9.81
const LONGEST_STEP := 1.0 / 90.0

var hull: ShipHull
## Over the still water (m) and its speed (m/s).
var heave := 0.0
var heave_speed := 0.0
## Starboard side down, and bow up (rad), and their speeds.
var roll := 0.0
var roll_speed := 0.0
var pitch := 0.0
var pitch_speed := 0.0

var _roll_inertia := 1.0 # per displaced volume (m2), with the water that turns along
var _pitch_inertia := 1.0
var _roll_stiffness := 1.0 # what the columns lack or have too much of the wanted metacentric height (m)
var _rest_roll := 0.0 # moments at rest (m), taken off: it lies level
var _rest_pitch := 0.0
var _before := PackedFloat32Array()


func _init(ship: ShipHull) -> void:
	hull = ship
	var gyration := 0.39 * hull.beam
	_roll_inertia = 1.25 * gyration * gyration
	gyration = 0.25 * hull.length
	_pitch_inertia = 1.9 * gyration * gyration
	var still := PackedFloat32Array()
	still.resize(ShipHull.COLUMNS)
	var rest := _lift(still, 0.0, 0.0, 0.0)
	_rest_roll = rest.y
	_rest_pitch = rest.z
	var tilt := 0.02
	var by_columns := -(_lift(still, 0.0, tilt, 0.0).y - _rest_roll) / tilt
	_roll_stiffness = hull.metacentric_height - by_columns


## Moves on by `seconds`. water: the height of the water at each column (m over the still water); speed: through the water (m/s);
## turn: rate of turn to starboard (rad/s); strength: 0 calm to 1, how much of the waves it feels.
func advance(water: PackedFloat32Array, seconds: float, speed: float, turn: float) -> void:
	if seconds <= 0.0:
		return
	var steps := clampi(ceili(seconds / LONGEST_STEP), 1, 60)
	var dt := minf(seconds / steps, 1.0 / 30.0)
	if _before.size() != water.size():
		_before = water.duplicate()
	var now := PackedFloat32Array()
	now.resize(water.size())
	# how the water itself rises and tilts under the hull: only movement against it is braked
	var rises := 0.0
	var tips := 0.0
	var leans := 0.0
	var whole := 0.0
	var along := 0.0
	var across := 0.0
	for i in water.size():
		var a := hull.column_area[i]
		var d := (water[i] - _before[i]) / seconds * a
		var at := hull.column_at[i]
		rises += d
		tips += d * at.y
		leans -= d * at.x
		whole += a
		along += a * at.y * at.y
		across += a * at.x * at.x
	rises /= maxf(whole, 0.01)
	tips /= maxf(along, 0.01)
	leans /= maxf(across, 0.01)
	var froude := speed / sqrt(GRAVITY * hull.length)
	var planing := smoothstep(0.55, 1.1, froude)
	# a planing hull runs bow up and higher; a slow ship sinks a little and heels outwards in a turn, a fast boat inwards
	var trim := deg_to_rad(1.2) * smoothstep(0.3, 0.55, froude) + deg_to_rad(3.0) * planing - deg_to_rad(1.6) * smoothstep(1.4, 2.6, froude)
	var lift := 0.35 * hull.draft * planing - 0.02 * hull.draft * froude * froude * (1.0 - planing) * 4.0
	var sideways := speed * turn / GRAVITY # share of gravity
	var heel := lerpf(-0.45 * hull.draft * sideways, 1.1 * hull.metacentric_height * sideways, planing) # moment (m)
	var heave_rate := sqrt(GRAVITY * whole / (1.9 * hull.displaced)) # how fast it bobs (rad/s)
	var heave_brake := 2.0 * (0.35 + 0.25 * planing) * heave_rate
	var pitch_brake := 2.0 * (0.32 + 0.3 * planing) * heave_rate
	var roll_rate := sqrt(GRAVITY * maxf(hull.metacentric_height, 0.05) / _roll_inertia)
	var roll_brake := 2.0 * (0.07 + 0.12 * minf(froude * 3.0, 1.0) + 0.25 * planing) * roll_rate
	var slope := 0.0
	for step in steps:
		var share := float(step + 1) / steps
		for i in water.size():
			now[i] = lerpf(_before[i], water[i], share)
			slope += now[i] * hull.column_area[i] * hull.column_at[i].x
		var push := _lift(now, heave - lift, roll, pitch - trim)
		# a ship rights itself to the water, not to the horizon: what the columns have too much of it is taken off against its slope
		var tilted := roll + slope / maxf(across, 0.01)
		slope = 0.0
		var up := (push.x / hull.displaced - 1.0) * GRAVITY / 1.9
		heave_speed += (clampf(up, -GRAVITY, 3.0 * GRAVITY) - heave_brake * (heave_speed - rises)) * dt
		var over := (push.y - _rest_roll - _roll_stiffness * sin(tilted) + heel) * GRAVITY / _roll_inertia
		roll_speed += (over - roll_brake * (roll_speed - leans * 0.5) - 0.6 * roll_speed * absf(roll_speed)) * dt
		var bow := (push.z - _rest_pitch) * GRAVITY / _pitch_inertia
		pitch_speed += (bow - pitch_brake * (pitch_speed - tips)) * dt
		heave += heave_speed * dt
		roll = clampf(roll + roll_speed * dt, -1.0, 1.0)
		pitch = clampf(pitch + pitch_speed * dt, -0.6, 0.6)
	_before = water.duplicate()
	if not (is_finite(heave) and is_finite(roll) and is_finite(pitch)):
		reset()


## Still, as it lies in calm water.
func reset() -> void:
	heave = 0.0
	heave_speed = 0.0
	roll = 0.0
	roll_speed = 0.0
	pitch = 0.0
	pitch_speed = 0.0
	_before = PackedFloat32Array()


## Right onto the water as it is now (it was just put there).
func settle(water: PackedFloat32Array) -> void:
	reset()
	var whole := 0.0
	for i in water.size():
		heave += water[i] * hull.column_area[i]
		whole += hull.column_area[i]
	heave /= maxf(whole, 0.01)
	_before = water.duplicate()


## What the columns push with: x: volume under water (m3); y: moment to starboard down, z: bow up, both per displaced volume (m).
func _lift(water: PackedFloat32Array, height: float, lean: float, tip: float) -> Vector3:
	var volume := 0.0
	var side := 0.0
	var bow := 0.0
	var sr := sin(lean)
	var sp := sin(tip)
	for i in water.size():
		var a := hull.column_area[i]
		if a <= 0.0:
			continue
		var at := hull.column_at[i]
		var deep := clampf(water[i] - (height - at.x * sr + at.y * sp + hull.column_bottom[i]), 0.0, hull.column_height[i]) * a
		volume += deep
		side -= deep * at.x
		bow += deep * at.y
	return Vector3(volume, side / hull.displaced, bow / hull.displaced)
