class_name GroundHeight
extends RefCounted
## The ground under a point of an entity (a wheel, a foot): its height and slope, from the terrain queries of HatHotService
## (every surface that is drawn: streets, squares, bridges). One object per point, kept by an EntityBehaviour:
##
##     _probe.ask(global_position, up)          every frame, wherever the point is now
##     if _probe.found: y = _probe.offset(global_position, up)
##
## A query costs too much for every point in every frame, so it is asked again only when the point has moved `step` metres, and
## all points together get BUDGET_USEC per frame, first come first served. In between, the last piece of ground is taken as a
## plane, so a point that moves on follows the slope. Positions are engine coordinates; the ground is kept in ECEF, because the
## floating origin moves.

const BUDGET_USEC := 1500

static var _waiting: Array[GroundHeight] = []
static var _queries := 0
static var _now := PackedFloat64Array([0.0, 0.0, 0.0]) # the floating origin
static var _moves := 0 # how often it moved
static var _to_engine := Basis.IDENTITY

## How far above and below the point the ground is looked for (m): little, so that a car under a bridge stays there.
var above := 1.5
var below := 3.0
## Distance to move before asking again (m).
var step := 0.6
## The last query found ground.
var found := false
## Its normal, engine axes of the last answer (unit).
var normal := Vector3.UP
## What the ground is made of there (surface_material of the tiles), or empty.
var material := ""

var _asked := false
var _answered := false
var _position := Vector3.ZERO # of the query, engine
var _up := Vector3.UP
var _origin := PackedFloat64Array([0.0, 0.0, 0.0]) # the floating origin of the answer
var _move := -1
var _ground := Vector3.ZERO # engine, with that origin
var _asked_at := Vector3.ZERO


## The point is here now (engine coordinates; `up`: the local vertical).
func ask(position: Vector3, up: Vector3) -> void:
	if _move != _moves:
		_follow_origin()
	_position = position
	_up = up
	if _asked or _answered and position.distance_squared_to(_asked_at) < step * step:
		return
	_asked = true
	_waiting.append(self)


## Height of the ground above the point, along `up` (m); 0 while it is not known.
func offset(position: Vector3, up: Vector3) -> float:
	if not found:
		return 0.0
	var along := normal.dot(up)
	return normal.dot(_ground - position) / along if along > 0.3 else 0.0


## Forget the ground (the entity jumped).
func reset() -> void:
	found = false
	_answered = false


## The floating origin of this frame (BaseEntityManager, before the entities ask).
static func begin_frame(georeference: CesiumGeoreference) -> void:
	var x := georeference.get_ecef_x()
	var y := georeference.get_ecef_y()
	var z := georeference.get_ecef_z()
	if x != _now[0] or y != _now[1] or z != _now[2]:
		_now = PackedFloat64Array([x, y, z])
		_moves += 1
		_to_engine = georeference.get_tx_ecef_to_engine().basis


## The floating origin moved: the ground stays where it was on the globe.
func _follow_origin() -> void:
	_move = _moves
	if _answered:
		var shift := _to_engine * Vector3(_origin[0] - _now[0], _origin[1] - _now[1], _origin[2] - _now[2])
		_ground += shift
		_asked_at += shift
	_origin = _now


## Answers the points that wait, as many as fit in the budget (BaseEntityManager, once per frame).
static func answer(manager: BaseEntityManager, service: HatHotService) -> void:
	_queries = 0
	if _waiting.is_empty():
		return
	if service == null or manager.georeference == null:
		for probe in _waiting:
			probe._asked = false
		_waiting.clear()
		return
	var start := Time.get_ticks_usec()
	var to_ecef := manager.georeference.get_tx_ecef_to_engine().basis.inverse()
	var n := 0
	while n < _waiting.size() and (n < 4 or Time.get_ticks_usec() - start < BUDGET_USEC):
		_waiting[n]._query(manager.georeference, to_ecef, service)
		n += 1
	_queries = n
	_waiting = _waiting.slice(n)


## Points that wait for an answer, and queries made in the last frame.
static func get_stats() -> Dictionary:
	return {"waiting": _waiting.size(), "queries": _queries}


func _query(georeference: CesiumGeoreference, to_ecef: Basis, service: HatHotService) -> void:
	_asked = false
	_answered = true
	_asked_at = _position
	var top := to_ecef * (_position + _up * above)
	var down := to_ecef * -_up
	var hit := service.cast_ray(PackedFloat64Array([_origin[0] + top.x, _origin[1] + top.y, _origin[2] + top.z]),
			PackedFloat64Array([down.x, down.y, down.z]), 0.0, above + below)
	found = not hit.is_empty()
	if not found:
		return
	_ground = hit.position
	material = str(hit.get("surface_material", ""))
	normal = (hit.normal as Vector3).normalized()
	if normal.dot(_up) < 0.0:
		normal = -normal
