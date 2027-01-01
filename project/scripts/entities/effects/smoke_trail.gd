class_name SmokeTrail
extends MultiMeshInstance3D
## Puffs left in the air behind a moving point: contrails, missile smoke, engine smoke, dust, smoke columns and fire.
##
## The emitter is `source` (a Node3D, by default the parent): while `emitting`, a puff is left every `spacing`
## metres it travels and at least `rate` per second (so a still source makes a column: smoke plumes, fires). Puffs
## are drawn by flare_smoke.gdshader from one MultiMesh: the script only writes the birth position (in ECEF,
## relative to an anchor, so they stay put while the floating origin follows the camera) and time of each new
## puff; the shader grows, lights, drifts (wind + rise) and fades them. The first `heat_time` seconds a puff glows
## as flame (afterburning missile smoke, fires).
##
## The node is top level (placed from the anchor every frame). release() stops it and frees it once the last puff
## has faded, re-parented under a keeper so the trail outlives its entity.
##
## A trail that is not emitting and has no puffs in the air costs nothing: it has no buffers until its first puff,
## and does not process. Every entity has several, and most never smoke.

const SMOKE_SHADER := preload("res://scripts/entities/effects/flare_smoke.gdshader")

## Emits while true.
var emitting := true:
	set(value):
		emitting = value
		if value:
			set_process(true)
## The node whose position the puffs are left at (null: the parent).
var source: Node3D
## A puff every `spacing` metres travelled ...
var spacing := 4.0
## ... and at least `rate` per second.
var rate := 10.0
## Puffs in the ring buffer: lifetime * the highest emission rate should fit.
var max_puffs := 1024
var lifetime := 20.0
var start_size := 2.0
var end_size := 20.0
var opacity := 0.5
var color := Color(0.85, 0.85, 0.87)
## Seconds a puff glows as flame before it is smoke (0: never).
var heat_time := 0.0
var fire_color := Color(1.0, 0.5, 0.15)
## Luminance of the flame (cd/m2) and the brightness range it is shown with.
var fire_luminance := 2.0e6
var fire_brightness_range := Vector2(3.0, 16.0)
## Rise of the puffs (m/s; hot smoke), added to the wind.
var rise := 0.5
## Random scatter of the birth positions, metres.
var scatter := 0.0
## To infrared cameras: how thick it is in LWIR and MWIR (1: as to the eye), how much warmer than the air it is born (K), and
## seconds until it has mixed with as much air again (negative: dust, as warm as the ground). See flare_smoke.gdshader.
var infrared := SMOKE
## Kinds of it: smoke of something hot; what an aircraft's trail of ice, dust and drops of water look like.
const SMOKE := Vector4(0.08, 0.22, 60.0, 2.0)
const ICE := Vector4(0.5, 0.6, 0.0, 1.0)
const DUST := Vector4(0.55, 0.65, 0.0, -1.0)
const DROPS := Vector4(0.85, 0.95, -1.5, 1.0)
## Where the puffs' random numbers come from.
var rng := RandomNumberGenerator.new()

var _georeference: CesiumGeoreference
var _multimesh: MultiMesh
var _material: ShaderMaterial
var _next := 0
var _anchor := PackedFloat64Array() # ECEF the puff positions are relative to
var _last := PackedFloat64Array() # ECEF of the last puff
var _last_time := 0.0
var _released := false
var _stopped_at := -1.0
var _up := Vector3.UP # engine frame, at the anchor
var _drift_ecef := Vector3.ZERO
var _drift_age := 1e9
var _bounds := PuffBounds.new()


func _init() -> void:
	process_priority = IrisOrder.TRAILS
	top_level = true
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	layers = IrisFx.EFFECT_LAYERS
	visible = false


func _ready() -> void:
	_georeference = IrisFx.find_georeference(self)


## The puffs' buffer and material, at the first puff.
func _build() -> void:
	_material = ShaderMaterial.new()
	_material.shader = SMOKE_SHADER
	apply_look()
	var quad := QuadMesh.new()
	quad.material = _material
	_multimesh = MultiMesh.new()
	_multimesh.transform_format = MultiMesh.TRANSFORM_3D
	_multimesh.use_custom_data = true
	_multimesh.mesh = quad
	_multimesh.instance_count = max_puffs
	_kill_all()
	multimesh = _multimesh


## Applies the look variables (sizes, colours, lifetime...) to the material: after changing them.
func apply_look() -> void:
	if _material == null:
		return
	_material.set_shader_parameter("lifetime", lifetime)
	_material.set_shader_parameter("start_size", start_size)
	_material.set_shader_parameter("end_size", end_size)
	_material.set_shader_parameter("heat_time", maxf(heat_time, 0.001))
	_material.set_shader_parameter("smoke_color", color)
	_material.set_shader_parameter("opacity", opacity)
	_material.set_shader_parameter("fire_color", fire_color)
	_material.set_shader_parameter("ir_look", infrared)
	_material.set_shader_parameter("white_hot", fire_color.lerp(Color(1.0, 0.92, 0.75), 0.6))
	IrisFx.cloud_mask(_material)


## Stops emitting; the node is moved under `keeper` (if any) and frees itself once its puffs have faded.
func release(keeper: Node = null) -> void:
	if _released:
		return
	_released = true
	emitting = false
	set_process(true) # to free itself
	if keeper != null and keeper.is_inside_tree() and get_parent() != keeper:
		reparent(keeper, false)


## Live puffs (approximate: those born less than a lifetime ago).
func live_puffs() -> int:
	if _multimesh == null:
		return 0
	var t := IrisFx.now()
	var n := 0
	for i in _multimesh.instance_count:
		var age := t - _multimesh.get_instance_custom_data(i).r
		if age >= 0.0 and age <= lifetime:
			n += 1
	return n


func _process(_delta: float) -> void:
	if _anchor.is_empty() and not emitting:
		# It has no puffs
		if _released:
			queue_free()
		else:
			set_process(false)
		return
	if _georeference == null:
		_georeference = IrisFx.find_georeference(self)
		if _georeference == null:
			return
	var t := IrisFx.now()
	var from := source if is_instance_valid(source) else get_parent() as Node3D
	if emitting and from != null and from.is_inside_tree() and from.is_visible_in_tree():
		_stopped_at = -1.0
		_emit(IrisFx.engine_to_ecef(_georeference, from.global_position), t)
	elif _stopped_at < 0.0:
		_stopped_at = t
		_last = PackedFloat64Array()
	if _anchor.is_empty():
		return
	var to_engine := _georeference.get_tx_ecef_to_engine().basis
	var offset := Vector3(_anchor[0] - _georeference.get_ecef_x(), _anchor[1] - _georeference.get_ecef_y(),
			_anchor[2] - _georeference.get_ecef_z())
	global_transform = Transform3D(to_engine, to_engine * offset)
	visible = true
	# Wind changes slowly: re-read it every few seconds
	_drift_age += get_process_delta_time()
	if _drift_age > 2.0:
		_drift_age = 0.0
		var up := IrisFx.up_ecef(_anchor)
		_drift_ecef = IrisFx.wind_ecef(get_tree(), _anchor) + up * rise
		_up = to_engine * up
	set_instance_shader_parameter(&"now", t)
	set_instance_shader_parameter(&"drift", to_engine * _drift_ecef)
	_bounds.apply(self, t, _drift_ecef, lifetime, end_size)
	if heat_time > 0.0:
		var exposure := IrisFx.exposure(get_tree())
		set_instance_shader_parameter(&"fire_brightness",
				clampf(fire_luminance * exposure, fire_brightness_range.x, fire_brightness_range.y))
	else:
		set_instance_shader_parameter(&"fire_brightness", 0.0)
	if _stopped_at >= 0.0 and t - _stopped_at > lifetime + 0.5:
		if _released:
			queue_free()
		elif not emitting:
			# Every puff has faded: asleep until it emits again, from a new anchor
			_anchor = PackedFloat64Array()
			visible = false
			set_process(false)


func _emit(ecef: PackedFloat64Array, t: float) -> void:
	if _multimesh == null:
		_build()
	if _anchor.is_empty() or _last.is_empty():
		if _anchor.is_empty():
			_anchor = ecef.duplicate()
		_last = ecef.duplicate()
		_last_time = t
		_add(_rel(ecef), t)
		return
	var step := Vector3(ecef[0] - _last[0], ecef[1] - _last[1], ecef[2] - _last[2])
	var distance := step.length()
	var elapsed := t - _last_time
	if distance > 3000.0 or _rel(ecef).length() > 50000.0:
		# A jump (late update, restarted recording) or far from the anchor: no puffs across it, and a new anchor
		# (the old puffs are dropped: their offsets are from the old one)
		_anchor = ecef.duplicate()
		_last = ecef.duplicate()
		_last_time = t
		_kill_all()
		return
	var count := floori(distance / spacing)
	var by_rate := floori(elapsed * rate)
	count = maxi(count, by_rate)
	if count == 0:
		return
	count = mini(count, max_puffs / 4)
	var start := _rel(_last)
	for i in range(1, count + 1):
		var k := float(i) / float(count)
		var p := start + step * k
		if scatter > 0.0:
			p += Vector3(rng.randf() - 0.5, rng.randf() - 0.5, rng.randf() - 0.5) * 2.0 * scatter
		_add(p, _last_time + elapsed * k)
	_last = ecef.duplicate()
	_last_time = t


func _rel(ecef: PackedFloat64Array) -> Vector3:
	return Vector3(ecef[0] - _anchor[0], ecef[1] - _anchor[1], ecef[2] - _anchor[2])


func _add(position_from_anchor: Vector3, birth: float) -> void:
	_multimesh.set_instance_transform(_next, Transform3D(Basis.IDENTITY, position_from_anchor))
	_multimesh.set_instance_custom_data(_next, Color(birth, rng.randf(), 0.0, 0.0))
	_next = (_next + 1) % max_puffs
	_bounds.add(position_from_anchor)


func _kill_all() -> void:
	_bounds.clear()
	for i in _multimesh.instance_count:
		_multimesh.set_instance_custom_data(i, Color(-1.0e6, 0.0, 0.0, 0.0))
