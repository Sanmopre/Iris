class_name SmokeTube
extends SmokeTrail
## A SmokeTrail without gaps, for what moves fast: the way of the source as one bent tube of smoke (smoke_tube.gdshader) instead of
## single puffs, which stand apart like beads as soon as the source flies further than their size between two of them. Contrails, the
## smoke of missiles, engines and burning aircraft, and the vortices of wing tips.
##
## It is written in pieces, one instance each. The piece at the source is written anew every frame, so the trail reaches the source
## at any speed; it is finished when it is `piece` long, or when the source has turned. The way is measured in the air, which the
## wind and the rise of the smoke carry along: a source that stands still leaves a column.

const TUBE_SHADER := preload("res://scripts/entities/effects/smoke_tube.gdshader")
## A piece ends when the way has turned so far (cosine).
const STRAIGHT := 0.9986

## A piece that is not there: born long ago.
const NEVER := Color(-1.0e6, 0.0, 0.0, 0.0)

## Length of a finished piece (m).
var piece := 6.0
## How strong the trail is made now (0..1), and its life as a share of `lifetime`: both may change along the trail.
var strength := 1.0
var life := 1.0
## See the shader.
var widening := 0.5
var appears := 0.0
var torn := 0.8
var wander := 0.0
## Pieces finished so far.
var pieces := 0

var _before := PackedFloat64Array() # the source in the last frame
var _before_time := 0.0
var _way := Vector3.ZERO # where it moved then (ECEF, in the air)
var _began_way := Vector3.ZERO
var _began_strength := 0.0
var _began_life := 1.0
# Every piece: where it begins (from the anchor), how far it goes, its way there, when and how strong it was born (negative: not there)
var _froms := PackedVector3Array()
var _wholes := PackedVector3Array()
var _ways := PackedVector3Array()
var _births := PackedFloat64Array()
var _strengths := PackedFloat32Array()


func _build() -> void:
	_material = ShaderMaterial.new()
	_material.shader = TUBE_SHADER
	apply_look()
	var shape := CylinderMesh.new()
	shape.top_radius = 1.0
	shape.bottom_radius = 1.0
	shape.height = 1.0
	shape.radial_segments = 8
	shape.rings = 0
	shape.material = _material
	_multimesh = MultiMesh.new()
	_multimesh.transform_format = MultiMesh.TRANSFORM_3D
	_multimesh.use_custom_data = true
	_multimesh.use_colors = true
	_multimesh.mesh = shape
	_multimesh.instance_count = max_puffs
	for list in [_froms, _wholes, _ways, _births, _strengths]:
		list.resize(max_puffs)
	_kill_all()
	multimesh = _multimesh


func apply_look() -> void:
	if _material == null:
		return
	_material.set_shader_parameter("grain", IrisFx.grain())
	_material.set_shader_parameter("widening", widening)
	_material.set_shader_parameter("appears", appears)
	_material.set_shader_parameter("torn", torn)
	_material.set_shader_parameter("wander", wander)
	super()


func _process(delta: float) -> void:
	super(delta)
	if _georeference == null or _anchor.is_empty():
		return
	var axes := global_basis
	set_instance_shader_parameter(&"home", global_position)
	set_instance_shader_parameter(&"home_x", axes.x)
	set_instance_shader_parameter(&"home_y", axes.y)


func _emit(ecef: PackedFloat64Array, t: float) -> void:
	if _multimesh == null:
		_build()
	if not _anchor.is_empty() and _rel(ecef).length() > 50000.0:
		_anchor = PackedFloat64Array() # too far for the numbers: a new place to measure from, without the old smoke
		_kill_all()
	if _anchor.is_empty():
		_anchor = ecef.duplicate()
		_last = PackedFloat64Array()
		_drift_ecef = IrisFx.wind_ecef(get_tree(), _anchor) + IrisFx.up_ecef(_anchor) * rise
	if _last.is_empty() or _between(_before, ecef).length() > 3000.0:
		_before = ecef.duplicate()
		_before_time = t
		_begin(ecef, t, Vector3.ZERO)
		return
	var elapsed := t - _before_time
	if elapsed <= 0.0:
		return
	var moved := _between(_before, ecef) - _drift_ecef * elapsed
	_before = ecef.duplicate()
	_before_time = t
	if moved.length() > 1.0 and _way.dot(moved) < 0.0:
		# Put back by a late update: nobody turns round in a frame
		_take_back(ecef, t)
		return
	if moved.length() > 0.001:
		_way = moved.normalized()
	var whole := _between(_last, ecef)
	var in_air := whole - _drift_ecef * (t - _last_time)
	var long := in_air.length()
	if long < 0.02 or _way == Vector3.ZERO:
		return
	if _began_way == Vector3.ZERO:
		_began_way = in_air / long
	if in_air.dot(_way) < 0.0 or in_air.dot(_began_way) < 0.0:
		_begin(ecef, t, _way)
		return
	var from := _rel(_last)
	_multimesh.set_instance_transform(_next, Transform3D(Basis(_began_way, whole, _way), from))
	_multimesh.set_instance_custom_data(_next, Color(_last_time, t, _began_strength, strength))
	_multimesh.set_instance_color(_next, Color(_began_life, life, 0.0, 1.0))
	_froms[_next] = from
	_wholes[_next] = whole
	_ways[_next] = _began_way
	_births[_next] = _last_time
	_strengths[_next] = _began_strength
	_bounds.add(from)
	_bounds.add(from + whole)
	if long >= piece or (_began_way.dot(_way) < STRAIGHT and long > minf(piece, start_size) * 0.25):
		_next = (_next + 1) % max_puffs
		pieces += 1
		_begin(ecef, t, _way)


## The source was never as far as the trail goes: the smoke before `ecef` is taken away, and the trail goes on from what is left.
func _take_back(ecef: PackedFloat64Array, t: float) -> void:
	var here := _rel(ecef)
	for i in max_puffs:
		var born := _births[_next]
		if i > 0 and born < 0.0:
			break # the trail began further on
		var from := _froms[_next]
		if born >= 0.0 and (here - from - _drift_ecef * (t - born)).dot(_ways[_next]) > 0.0:
			_last = PackedFloat64Array([_anchor[0] + from.x, _anchor[1] + from.y, _anchor[2] + from.z])
			_last_time = born
			_began_way = _ways[_next]
			_began_strength = _strengths[_next]
			_way = _began_way
			return
		_multimesh.set_instance_custom_data(_next, NEVER)
		_births[_next] = -1.0
		_next = posmod(_next - 1, max_puffs)
	_way = Vector3.ZERO
	_begin(ecef, t, Vector3.ZERO)


func _begin(ecef: PackedFloat64Array, t: float, way: Vector3) -> void:
	_last = ecef.duplicate()
	_last_time = t
	_began_way = way
	_began_strength = strength
	_began_life = life


func _kill_all() -> void:
	super()
	_births.fill(-1.0)


static func _between(a: PackedFloat64Array, b: PackedFloat64Array) -> Vector3:
	return Vector3(b[0] - a[0], b[1] - a[1], b[2] - a[2])
