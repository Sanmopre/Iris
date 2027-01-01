class_name Wildfire
extends Node3D
## One wildfire: where and when it started, the winds it has had, and everything that is drawn of it. How it goes on follows from that
## (WildfireSpread), so the same numbers give the same fire on every computer. A burnt area is a fire that is over: an outline, and how long ago.
## Wildfires makes them and keeps their numbers.

## It is known where it burns and when.
signal spread_known

## Seconds between two looks at which squares burn, and how far ahead.
const LOOK := 2.0
const AHEAD := 4.0
const LONGEST := 125.0 # s that a square burns
const MOST_FLAMES := 9000
const LIGHTS := 6

var id := 0
var latitude := 0.0
var longitude := 0.0
## When it started (IrisTime.now()).
var started := 0.0
## Side of the square of land it can take (m).
var size := 2400.0
## Times as fast as the land and the wind say.
var pace := 1.0
## Seconds after its start at which it was put out.
var put_out := 1e9
## [[seconds after the start, where it blows to (degrees), m/s], ...]
var winds := []
## A burnt area: [latitude, longitude, ...] around it; empty for a fire.
var outline := PackedFloat64Array()
var seed := 0

var spread: WildfireSpread
var smoke: WildfireSmoke
var luminance := 60000.0
## The layer of the maps it is drawn with, -1: too far away.
var slice := -1

var _flames: MultiMeshInstance3D
var _flame_material: ShaderMaterial
var _lights: Array[OmniLight3D] = []
var _light_shares := PackedFloat32Array()
var _looked := -INF
var _task := -1
var _asked := 0


func _ready() -> void:
	top_level = true


func _exit_tree() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1


func is_over() -> bool:
	return not outline.is_empty()


## Works out the spread on a worker: at the start, and again when the wind has changed.
func work_out(layer: TerrainQueryLayer, height: float) -> void:
	_asked += 1
	var number := _asked
	var s := WildfireSpread.new()
	s.pace = pace
	s.base = height
	var known := spread
	var its_winds := winds.duplicate(true)
	var around := PackedVector2Array()
	for i in range(0, outline.size(), 2):
		around.append(Vector2((outline[i + 1] - longitude) * 111320.0 * cos(deg_to_rad(latitude)), (latitude - outline[i]) * 111320.0))
	var work := func() -> void:
		if known != null:
			s.copy_land(known)
		else:
			s.look(layer, latitude, longitude, size, seed)
		if around.is_empty():
			s.spread(its_winds)
		else:
			s.burn(around)
		_take.call_deferred(s, number)
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
	_task = WorkerThreadPool.add_task(work, false, "wildfire")


func _take(s: WildfireSpread, number: int) -> void:
	if number != _asked:
		return
	spread = s
	_looked = -INF
	spread_known.emit()


## The seconds after its start.
func age() -> float:
	return IrisTime.now() - started


## The wind at a time of the fire, towards east (x) and south (y), m/s.
func wind_at(time: float) -> Vector2:
	var wind := Vector2.ZERO
	for w: Array in winds:
		if w[0] <= time or w == winds[0]:
			wind = Vector2(sin(deg_to_rad(w[1])), -cos(deg_to_rad(w[1]))) * w[2]
	return wind


## How far the air has gone since the start (m, east and south).
func air_way(time: float) -> Vector2:
	var way := Vector2.ZERO
	for k in winds.size():
		var until: float = minf(time, winds[k + 1][0]) if k + 1 < winds.size() else time
		if until <= winds[k][0]:
			break
		way += Vector2(sin(deg_to_rad(winds[k][1])), -cos(deg_to_rad(winds[k][1]))) * winds[k][2] * (until - winds[k][0])
	return way


## Places where it burns at a time, out of the squares that the front reached between `youngest` and `oldest` seconds before: {places
## (metres east, up, south; all along the front), rate (kg/s that burn there and around), area (m2)}, or {}.
func burning_at(time: float, youngest: float, oldest: float, rng: RandomNumberGenerator, how_many := 1) -> Dictionary:
	if spread == null or is_over():
		return {}
	var first := spread.times.bsearch(time - oldest)
	var last := spread.times.bsearch(time - youngest, false)
	if last <= first:
		return {}
	# Spread along the front, by their way from its middle: the same column goes on from one puff to the next
	var middle := Vector2.ZERO
	var step := maxi((last - first) / 160, 1)
	var around := []
	for k in range(first, last, step):
		middle += spread.place_of(spread.order[k])
	middle /= ceilf(float(last - first) / step)
	for k in range(first, last, step):
		around.append([(spread.place_of(spread.order[k]) - middle).angle(), spread.order[k]])
	around.sort()
	var places := PackedVector3Array()
	for n in how_many:
		var i: int = around[clampi(int((n + 0.3 + 0.4 * rng.randf()) / how_many * around.size()), 0, around.size() - 1)][1]
		var at := spread.place_of(i) + Vector2(rng.randf() - 0.5, rng.randf() - 0.5) * spread.cell
		places.append(Vector3(at.x, spread.ground_at(at), at.y))
	return {"places": places, "area": (last - first) * spread.cell * spread.cell,
			"rate": (spread.burnt_mass[last] - spread.burnt_mass[first]) / (oldest - youngest)}


## Burnt land (m2), and the squares that burn now.
func burnt_area() -> float:
	return spread.times.bsearch(minf(age(), put_out), false) * spread.cell * spread.cell if spread != null else 0.0


func burns() -> bool:
	return spread != null and not is_over() and age() < put_out and spread.times.size() > 0 and age() < spread.times[-1] + LONGEST


## Once a frame, after the origin has moved. near: the camera (engine).
func show_now(georeference: CesiumGeoreference, camera: Vector3, exposure: float, sun: Vector3, shades: RID, renders: bool) -> void:
	if spread == null:
		return
	var ecef := CesiumGeoreference.lla_to_ecef(latitude, longitude, spread.base)
	position = IrisFx.ecef_to_engine(georeference, ecef)
	basis = Basis(Quaternion(Vector3.UP, (georeference.get_tx_ecef_to_engine().basis * IrisFx.up_ecef(ecef)).normalized()))
	visible = slice >= 0
	if is_over() or not visible:
		return
	var now := age()
	if _flames == null:
		_make()
	if absf(now - _looked) > LOOK:
		_looked = now
		_lay_flames(now, camera)
	var wind := wind_at(now)
	var clock := IrisTime.shader_time()
	var brightness := clampf(luminance * exposure, 1.3, 5.0)
	for m: ShaderMaterial in [_flame_material, _flame_material.next_pass]:
		if m != null:
			m.set_shader_parameter(&"now", now)
			m.set_shader_parameter(&"put_out", put_out)
			m.set_shader_parameter(&"clock", clock)
			m.set_shader_parameter(&"wind", Vector3(wind.x, 0.0, wind.y))
			m.set_shader_parameter(&"brightness", brightness)
	smoke.update(now, sun, minf(luminance * 0.10 * exposure, 0.85), slice, shades, renders)
	var fades := 1.0 - smoothstep(0.0, 14.0, now - put_out)
	for i in LIGHTS:
		_lights[i].light_energy = minf(4.0e6 * exposure, 2.2 * 900.0) * _light_shares[i] * fades * GasFlares.flicker(clock, i * 3.1)
		_lights[i].visible = _lights[i].light_energy > 0.5


func _make() -> void:
	_flames = MultiMeshInstance3D.new()
	_flames.multimesh = MultiMesh.new()
	_flames.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	_flames.multimesh.use_custom_data = true
	_flames.multimesh.mesh = QuadMesh.new()
	_flame_material = ShaderMaterial.new()
	_flame_material.shader = preload("wildfire_flames.gdshader")
	_flame_material.set_shader_parameter(&"grain", IrisFx.grain())
	IrisFx.cloud_mask(_flame_material)
	_flames.material_override = _flame_material
	_flames.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_flames.layers = IrisFx.EFFECT_LAYERS
	add_child(_flames)
	smoke = WildfireSmoke.new(self)
	add_child(smoke)
	# The smoke hangs over the flames and is drawn after them, whatever Godot finds nearer
	(smoke.material_override as ShaderMaterial).render_priority = 1
	_light_shares.resize(LIGHTS)
	for i in LIGHTS:
		var light := OmniLight3D.new()
		light.light_color = Color(1.0, 0.46, 0.16)
		light.omni_range = 190.0
		light.omni_attenuation = 1.6
		light.light_specular = 0.3
		light.shadow_enabled = false
		light.light_cull_mask = 0xFFFFF & ~IrisFx.EFFECT_LAYERS
		light.distance_fade_enabled = true
		light.distance_fade_begin = 9000.0
		light.distance_fade_length = 2000.0
		add_child(light)
		_lights.append(light)


## The tongues of flame on the squares that burn until the next look.
func _lay_flames(now: float, camera: Vector3) -> void:
	var first := spread.times.bsearch(now - LONGEST)
	var last := spread.times.bsearch(minf(now + AHEAD, put_out), false)
	var eye := (global_transform.affine_inverse() * camera)
	var data := PackedFloat32Array()
	var sums := []
	for i in LIGHTS:
		sums.append([Vector3.ZERO, 0.0])
	var middle := Vector2.ZERO
	for k in range(first, last):
		middle += spread.place_of(spread.order[k])
	middle /= maxf(last - first, 1.0)
	var low := Vector3(INF, INF, INF)
	var top := -low
	for k in range(first, last):
		var i := spread.order[k]
		if now > spread.times[k] + spread.lasts[i]:
			continue
		var at := spread.place_of(i)
		var high := spread.ground[i]
		var away := Vector3(at.x, high, at.y).distance_to(eye)
		var tongues := 30 if away < 450.0 else 14 if away < 900.0 else (7 if away < 2500.0 else 4)
		var larger := 1.0 if away < 900.0 else (1.15 if away < 2500.0 else 1.4)
		var rng := IrisFx.random([seed, i])
		for n in tongues:
			if data.size() >= MOST_FLAMES * 16:
				break
			var p := at + Vector2(rng.randf() - 0.5, rng.randf() - 0.5) * spread.cell * 1.3
			var when := spread.arrival_at(p) + rng.randf() * 6.0
			var tall := spread.flames[i] * larger * lerpf(0.45, 1.25, pow(rng.randf(), 1.5))
			var lasts := spread.lasts[i] * lerpf(0.45, 1.0, rng.randf())
			var number := rng.randf()
			if when >= WildfireSpread.NEVER:
				continue
			var y := spread.ground_at(p)
			data.append_array([1.0, 0.0, 0.0, p.x, 0.0, 1.0, 0.0, y, 0.0, 0.0, 1.0, p.y, when, lasts, tall, number])
			low = low.min(Vector3(p.x, y, p.y))
			top = top.max(Vector3(p.x, y, p.y))
		if now - spread.times[k] < 45.0 and now > spread.times[k]:
			var sector := int(fposmod((at - middle).angle() / TAU, 1.0) * LIGHTS) % LIGHTS
			sums[sector][0] += Vector3(at.x, high + 4.0 + spread.flames[i], at.y) * spread.flames[i]
			sums[sector][1] += spread.flames[i]
	_flames.multimesh.instance_count = data.size() / 16
	_flames.visible = not data.is_empty()
	if not data.is_empty():
		_flames.multimesh.buffer = data
		_flames.custom_aabb = AABB(low, top - low).grow(40.0)
	for i in LIGHTS:
		_light_shares[i] = clampf(sums[i][1] / 60.0, 0.0, 1.0)
		if sums[i][1] > 0.0:
			_lights[i].position = sums[i][0] / sums[i][1]
