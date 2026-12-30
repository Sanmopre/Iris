class_name IrisTime
extends RefCounted
## The clock of everything that moves by itself in Iris (dead reckoning, effects, waves): seconds since Iris started. Several
## computers that show one scene (IrisChannels) share the clock of the main one: IrisChannels then holds the time of the
## frame that all of them draw, and everything in that frame uses the same instant.
##
## New code that moves by the time uses now() where the same picture is wanted on every computer (a function of the time),
## and steady() for ages and intervals. A shader takes shader_time() as a uniform instead of TIME.

## shader_time() starts again after so many seconds: a shader's numbers have 7 digits.
const ROLLOVER := 3600.0

static var _own := 0.0
static var _own_at := Time.get_ticks_usec()
static var _held := NAN
static var _shift := 0.0 # this computer's clock + this = the shared one
static var _jumps := 0.0 # the changes of clock in now(), which steady() leaves out


## This computer's own clock (s). It runs at Engine.time_scale (general.timeDilation), like everything else that Godot moves.
static func own() -> float:
	var ticks := Time.get_ticks_usec()
	_own += (ticks - _own_at) * 1e-6 * Engine.time_scale
	_own_at = ticks
	return _own


## The time (s): the shared one while IrisChannels holds it.
static func now() -> float:
	return own() + _shift if is_nan(_held) else _held


## now() without the jumps from one clock to another: births, ages and intervals.
static func steady() -> float:
	return now() - _jumps


## The time of this frame, for everything in it.
static func hold(time: float) -> void:
	_held = time


## The same, on a computer that takes over another one's clock with this frame.
static func join(time: float) -> void:
	_jumps += time - now()
	_held = time


## The clock runs on by itself from the time held.
static func release() -> void:
	if is_nan(_held):
		return
	_shift = _held - own()
	_held = NAN


## now() for a shader, in a uniform set every frame. The renderer's own TIME cannot be shared: it counts every stall of its
## computer, and scripts cannot read it.
static func shader_time() -> float:
	return fposmod(now(), ROLLOVER)
