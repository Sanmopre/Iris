class_name PuffBounds
extends RefCounted
## The box around the puffs of a trail (SmokeTrail, FlareEffect), so that trails out of sight are not drawn. Only the birth
## places are known to the script, the shader moves the puffs: the box holds every place of the last one to two lifetimes,
## carried by the wind for a lifetime, with the largest puff around it.

## Room added when the box is set (part of its size, and metres): a trail that grows does not set it every frame.
const ROOM := 0.25
const ROOM_METRES := 20.0

var _now := AABB()
var _before := AABB()
var _has_now := false
var _has_before := false
var _since := 0.0
var _stale := true


## Every puff is gone (a new anchor).
func clear() -> void:
	_has_now = false
	_has_before = false
	_stale = true


## A puff born here (from the anchor).
func add(at: Vector3) -> void:
	if _has_now:
		_now = _now.expand(at)
	else:
		_now = AABB(at, Vector3.ZERO)
		_has_now = true


## Sets the trail's box, when it must change. `drift` in the trail's own axes (m/s).
func apply(trail: GeometryInstance3D, now: float, drift: Vector3, lifetime: float, largest_puff: float) -> void:
	if now - _since > lifetime or now < _since:
		_before = _now
		_has_before = _has_now
		_has_now = false
		_since = now
		_stale = true
	if not _has_now and not _has_before:
		return
	var box := _now if _has_now else _before
	if _has_now and _has_before:
		box = _now.merge(_before)
	box = box.merge(AABB(box.position + drift * lifetime, box.size)).grow(largest_puff)
	if _stale or not trail.custom_aabb.encloses(box):
		_stale = false
		trail.custom_aabb = box.grow(box.get_longest_axis_size() * ROOM + ROOM_METRES)
