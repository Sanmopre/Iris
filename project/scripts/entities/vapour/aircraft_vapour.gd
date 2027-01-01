class_name AircraftVapour
extends Node3D
## What the air shows around a fast aircraft, a child of its EntityEffects:
##   - vapour over the wings in hard turns and pull-ups, and the vortices of the wing roots of fighters (vapour.gdshader);
##   - the threads that the wing tips draw behind them (SmokeTube at the `vortex` points, else at the tips);
##   - the cone of cloud around the aircraft near the speed of sound;
##   - above it, its shock waves, seen edge-on as faint lines (shock_shell.gdshader).
##
## Nothing has to be published: the speed, the g and the Mach number come from the entity's spatial, the air from the weather
## (VapourAir). Where the wings are is read from the model (WingShape).

const SHADER := preload("res://scripts/entities/vapour/vapour.gdshader")
const SHOCK_SHADER := preload("res://scripts/entities/vapour/shock_shell.gdshader")
## Farther from every camera than this (m) the cloud and the shock waves are not drawn, and wing tips draw no threads.
const SEEN_WITHIN := 15000.0
const SHOCKS_WITHIN := 4000.0
## Weight that a square metre of wing carries (Pa): fighters and attack aircraft; others by their span (m).
const LOAD_FIGHTER := 4000.0
const LOAD_BY_SPAN := [Vector2(10.0, 800.0), Vector2(20.0, 2500.0), Vector2(34.0, 5800.0), Vector2(60.0, 6500.0)]
## The threads of the wing tips live so long (s) in air that is hardly damp enough, and in very damp air.
const THREAD_LIFE := Vector2(0.25, 3.5)
## Changes of the g and of the Mach number take so long to show (s).
const SETTLES := 0.12
## Without an update for so long (s) the last turn no longer counts.
const FORGETS := 1.5

## 1: as in reality; more: as if the air were cooled so many times more; 0: none.
var strength := 1.0
## How clear the shock waves are, 1: faint, as in reality; 0: none.
var shocks := 1.0

## This frame's: the g along the aircraft's up, the Mach number, the airspeed (m/s), the air, and how much cloud there is (0..1)
## over the wings, in the tips' vortices and in the cone.
var load_factor := 1.0
var mach := 0.0
var airspeed := 0.0
var air: VapourAir
var over_wings := 0.0
var in_vortices := 0.0
var in_cone := 0.0

var _entity: SenEntity
var _shape := {}
var _slender := false
var _load := LOAD_FIGHTER
var _threads: Array[SmokeTube] = []
var _cloud: MeshInstance3D
var _shells: Array[MeshInstance3D] = []
var _history: Array = [] # [time, velocity in ECEF (Vector3)] of the last updates
var _update_seen := -1.0
var _last_place := PackedFloat64Array()
var _velocity := Vector3.ZERO
var _acceleration := Vector3.ZERO
var _air_age := 1e9
var _georeference: CesiumGeoreference

static var _material: ShaderMaterial
static var _shock_material: ShaderMaterial


## How often an aircraft without vapour is looked at (seconds).
const QUIET_STEP := 0.1
var _quiet := false
var _unseen := 0.0

func _init() -> void:
	name = "Vapour"


## Whether an aircraft of this DIS type has wings that make vapour: not helicopters, balloons and airships.
static func has_wings(dis_code: String) -> bool:
	var parts := dis_code.split(":")
	var category := int(parts[3]) if parts.size() > 3 else 0
	return not (category >= 20 and category < 30) and category < 90


## `shape` as WingShape measures it. The threads are added with add_thread().
func setup(entity: SenEntity, shape: Dictionary) -> void:
	_entity = entity
	_shape = shape
	var parts := entity.dis_code.split(":")
	_slender = parts.size() > 3 and parts[3] in ["1", "2"]
	_load = LOAD_FIGHTER if _slender else _load_of_span(float(shape.half_span) * 2.0)


static func _load_of_span(span: float) -> float:
	var out: float = LOAD_BY_SPAN[0].y
	for i in range(1, LOAD_BY_SPAN.size()):
		var a: Vector2 = LOAD_BY_SPAN[i - 1]
		var b: Vector2 = LOAD_BY_SPAN[i]
		if span > a.x:
			out = lerpf(a.y, b.y, clampf((span - a.x) / (b.x - a.x), 0.0, 1.0))
	return out


## A thread of cloud that starts at `anchor`; `width` (m) 0: by the span.
func add_thread(anchor: Node3D, width := 0.0, size := 1.0) -> void:
	var tube := SmokeTube.new()
	tube.name = "Trail_vortex"
	var wide := width if width > 0.0 else clampf(float(_shape.half_span) * 0.016, 0.03, 0.4)
	tube.start_size = wide * size
	tube.end_size = wide * size * 7.0
	tube.lifetime = THREAD_LIFE.y
	tube.piece = 2.0
	tube.max_puffs = 1024
	tube.opacity = 0.75
	tube.color = Color(0.96, 0.97, 0.99)
	tube.infrared = SmokeTrail.ICE
	tube.rise = 0.0
	tube.wander = 0.07
	tube.torn = 0.6
	tube.source = anchor
	tube.emitting = false
	anchor.add_child(tube)
	_threads.append(tube)


func get_threads() -> Array[SmokeTube]:
	return _threads


func get_cloud() -> MeshInstance3D:
	return _cloud


func get_shells() -> Array[MeshInstance3D]:
	return _shells


## The entity goes, or its visual changes: the threads stay in the air.
func release(keeper: Node) -> void:
	for tube in _threads:
		if is_instance_valid(tube):
			tube.release(keeper)
	_threads.clear()


## A new frame.
func update(delta: float) -> void:
	if _entity == null or not _entity.has_spatial or _shape.is_empty():
		return
	_follow_updates()
	# While nothing shows, ten looks a second are enough to see it begin (each aircraft at its own moment); with vapour or a
	# shock wave to draw, every frame
	_unseen += delta
	if _quiet and _unseen < QUIET_STEP:
		return
	delta = _unseen
	_unseen = 0.0
	var distance := EntityBehaviour.nearest_viewer(global_position)
	if distance > SEEN_WITHIN or strength <= 0.0 and shocks <= 0.0:
		_quiet = true
		_rest()
		return
	_measure(delta)
	_quiet = over_wings == 0.0 and in_vortices == 0.0 and in_cone == 0.0 and mach < 0.85 and absf(load_factor) < 2.0
	_show_cloud(distance)
	_show_threads()
	_show_shocks(distance)


# ------------------------------------------------------------------------------------------- how it flies

## The velocity and the acceleration that the host's updates tell. The places shown between them would not do: the smoothing of the
## dead reckoning moves them about, and twice differentiated that is many g.
func _follow_updates() -> void:
	var told = _entity.last_update()
	if told.time == _update_seen:
		if IrisTime.steady() - _update_seen > FORGETS:
			_acceleration = Vector3.ZERO
			_history.clear()
		return
	var body := _entity.get_algorithm() >= SenDeadReckoner.Algorithm.FPB
	var turned: Quaternion = SenDeadReckoner.quat_from_orientation(told.orientation) if body else Quaternion.IDENTITY
	var velocity: Vector3 = turned * (told.velocity as Vector3)
	var place := PackedFloat64Array([told.x, told.y, told.z])
	if velocity.length_squared() < 0.01 and not _last_place.is_empty() and told.time - _update_seen > 0.001:
		# A host that sends only places
		velocity = Vector3(place[0] - _last_place[0], place[1] - _last_place[1], place[2] - _last_place[2]) / (told.time - _update_seen)
	_last_place = place
	_update_seen = told.time
	_velocity = velocity if not told.is_frozen else Vector3.ZERO
	var acceleration: Vector3 = turned * (told.acceleration + (told.angular_velocity.cross(told.velocity) if body else Vector3.ZERO))
	# Many hosts send no acceleration: then from the velocities, over a sixth of a second or more, for the updates come unevenly
	if acceleration.length() < 0.5:
		var before = null
		for entry in _history:
			if told.time - float(entry[0]) >= 0.15:
				before = entry
		if before == null and not _history.is_empty() and told.time - float(_history[0][0]) > 0.04:
			before = _history[0]
		if before != null:
			acceleration = (velocity - (before[1] as Vector3)) / (told.time - float(before[0]))
	_history.append([told.time, velocity])
	while _history.size() > 1 and told.time - float(_history[0][0]) > FORGETS:
		_history.pop_front()
	_acceleration = acceleration.limit_length(200.0) if not told.is_frozen else Vector3.ZERO


func _measure(delta: float) -> void:
	_air_age += delta
	var lla := _entity.get_lla()
	if _air_age > 0.5 or air == null:
		_air_age = 0.0
		var atmosphere := IrisNodes.atmosphere(get_tree())
		air = VapourAir.at(lla[2], atmosphere.air_temperature if atmosphere != null else 15.0, _humidity(atmosphere, lla[2]))
	var axes := _entity.body_axes_ecef()
	var up := IrisFx.up_ecef(_entity.ecef)
	airspeed = (_velocity - IrisFx.wind_ecef(get_tree(), _entity.ecef)).length() if _velocity != Vector3.ZERO else 0.0
	var share := 1.0 - exp(-delta / SETTLES)
	load_factor = lerpf(load_factor, (_acceleration / VapourAir.GRAVITY + up).dot(-axes[2]), share)
	mach = lerpf(mach, airspeed / air.sound, share)
	if airspeed < 25.0:
		over_wings = 0.0
		in_vortices = 0.0
		in_cone = 0.0
		return
	# The wing of a slow aircraft carries only what its speed allows
	var most := 0.5 * air.density * airspeed * airspeed * (1.7 if _slender else 2.6)
	var carried := clampf(_load * load_factor, -most, most)
	over_wings = air.cloud(air.over_wing(carried) * strength) * signf(carried)
	in_vortices = air.cloud(air.in_vortex(carried, airspeed, _slender) * strength)
	in_cone = air.cloud(VapourAir.near_sound(mach) * strength)


## The relative humidity (0..1) at a height: what the weather tells, near 1 in rain, fog and clouds.
func _humidity(atmosphere: Atmosphere, height: float) -> float:
	var dry := lerpf(1.0, 0.5, smoothstep(2000.0, 9000.0, height)) # the air above is drier
	if atmosphere == null:
		return 0.6 * dry
	var humidity := atmosphere.humidity / 100.0
	if humidity <= 0.0:
		humidity = 0.6
		if atmosphere.visibility > 0.0:
			humidity = lerpf(0.9, 0.6, clampf(atmosphere.visibility / 20000.0, 0.0, 1.0))
		if atmosphere.precipitation != Precipitation.Type.NONE:
			humidity = maxf(humidity, lerpf(0.75, 0.93, clampf(atmosphere.precipitation_intensity, 0.0, 1.0)))
	humidity *= dry
	if atmosphere.fog_visibility > 0.0 and height > atmosphere.fog_base and height < atmosphere.fog_top:
		humidity = maxf(humidity, 0.97)
	var clouds := IrisNodes.find(get_tree(), &"VolumetricClouds") as VolumetricClouds
	if clouds != null and clouds.coverage > 0.15 and height > clouds.cloud_floor - 200.0 and height < clouds.cloud_ceiling:
		humidity = maxf(humidity, 0.85)
	return humidity


# ------------------------------------------------------------------------------------------- what is drawn

func _rest() -> void:
	over_wings = 0.0
	in_vortices = 0.0
	in_cone = 0.0
	if _cloud != null:
		_cloud.visible = false
	for shell in _shells:
		shell.visible = false
	for tube in _threads:
		tube.strength = 0.0
		tube.emitting = false


func _show_cloud(distance: float) -> void:
	var white := air.whiteness()
	var fade := 1.0 - smoothstep(SEEN_WITHIN * 0.8, SEEN_WITHIN, distance)
	if maxf(absf(over_wings), in_cone) * white * fade < 0.01:
		if _cloud != null:
			_cloud.visible = false
		return
	if _cloud == null:
		_build_cloud()
	_cloud.visible = true
	var half: float = _shape.half_span
	var front: Vector2 = _shape.front
	var back: Vector2 = _shape.back
	var top: Vector2 = _shape.top
	var root: float = _shape.root
	var length: float = _shape.tail - _shape.nose
	var chord := maxf(back.x - front.x, 0.3)
	var box := AABB(Vector3(-half, minf(top.x, top.x + top.y * half) - 0.3, minf(front.x, front.x + front.y * half) - chord * 0.3), Vector3.ZERO)
	box = box.expand(Vector3(half, maxf(top.x, top.x + top.y * half) + chord * 0.45 + 0.3, maxf(back.x, back.x + back.y * half) + chord * 0.8))
	if over_wings < 0.0:
		box = box.expand(Vector3(0.0, top.x - chord * 0.45, 0.0))
	# The shock wave goes aft with the speed, from the middle of the wing to its back edge and further; the cone grows with it
	var far := smoothstep(0.93, 1.05, mach)
	var middle: float = _shape.middle
	var cone_a := Vector4.ZERO
	var cone_b := Vector4.ZERO
	if in_cone > 0.005:
		var root_front := front.x + front.y * root
		var root_back := back.x + back.y * root
		var radius := minf(half * lerpf(0.75, 1.2, far), length * 0.42)
		cone_a = Vector4(lerpf(lerpf(root_front, root_back, 0.65), root_back + chord * 0.25, far), radius, radius * 1.05, in_cone)
		# One at the tail comes last
		var tail_radius := radius * 0.5
		cone_b = Vector4(float(_shape.tail) - length * 0.05, tail_radius, tail_radius * 0.9, in_cone * smoothstep(0.97, 1.01, mach) * 0.8)
		for k in [cone_a, cone_b]:
			if k.w > 0.005:
				var wide: float = k.y * 1.25
				box = box.expand(Vector3(-wide, middle - wide, k.x - k.z * 1.15)).expand(Vector3(wide, middle + wide, k.x + 0.1 * k.y + 0.3))
	_cloud.transform = Transform3D(Basis.from_scale(box.size), box.get_center())
	_cloud.set_instance_shader_parameter(&"box_from", box.position)
	_cloud.set_instance_shader_parameter(&"box_to", box.end)
	_cloud.set_instance_shader_parameter(&"wing", Vector4(half, root, top.x, top.y))
	_cloud.set_instance_shader_parameter(&"edges", Vector4(front.x, front.y, back.x, back.y))
	_cloud.set_instance_shader_parameter(&"amounts", Vector4(over_wings, maxf(over_wings, 0.0) if _slender else 0.0, white * fade,
			fmod(IrisTime.now() + (_entity.sen_object.id % 97), 60.0)))
	_cloud.set_instance_shader_parameter(&"cone_a", cone_a)
	_cloud.set_instance_shader_parameter(&"cone_b", cone_b)
	_cloud.set_instance_shader_parameter(&"axis_y", middle)


func _build_cloud() -> void:
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = SHADER
		_material.set_shader_parameter("grain", IrisFx.grain())
		IrisFx.cloud_mask(_material)
	_cloud = MeshInstance3D.new()
	_cloud.name = "Cloud"
	var box := BoxMesh.new()
	box.material = _material
	_cloud.mesh = box
	_cloud.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_cloud.layers = IrisFx.EFFECT_LAYERS
	add_child(_cloud)


func _show_threads() -> void:
	var white := air.whiteness()
	# In damp air the thread stays longer
	var damp := clampf(1.0 - air.spread / 14.0, 0.0, 1.0)
	var t := fmod(IrisTime.now(), IrisTime.ROLLOVER)
	for i in _threads.size():
		var tube := _threads[i]
		# The air is not the same everywhere: the thread is thicker here and thinner there
		var uneven := 0.5 + 0.25 * sin(t * 23.0 + i * 2.1) + 0.25 * sin(t * 61.0 + i * 4.3) * sin(t * 7.0 + i)
		tube.strength = in_vortices * white * lerpf(0.55, 1.0, uneven)
		tube.life = lerpf(THREAD_LIFE.x, THREAD_LIFE.y, damp * in_vortices) / THREAD_LIFE.y * lerpf(0.7, 1.0, uneven)
		var on := in_vortices * white > 0.01
		if tube.emitting != on:
			tube.emitting = on


## A bow wave before the nose and one at the tail, once it is faster than sound.
func _show_shocks(distance: float) -> void:
	var clear := shocks * smoothstep(1.01, 1.06, mach) * sqrt(clampf(air.density / 1.225, 0.0, 1.2)) \
			* (1.0 - smoothstep(SHOCKS_WITHIN * 0.6, SHOCKS_WITHIN, distance))
	if clear < 0.01:
		for shell in _shells:
			shell.visible = false
		return
	if _shells.is_empty():
		_build_shells()
	var length: float = _shape.tail - _shape.nose
	var open := sqrt(maxf(mach * mach - 1.0, 0.02)) # aft for each metre outwards
	var reach := length * 2.6
	var places := [Vector3(0.0, _shape.middle, _shape.nose), Vector3(0.0, _shape.middle, lerpf(_shape.nose, _shape.tail, 0.42)),
		Vector3(0.0, _shape.middle, _shape.tail - length * 0.04)]
	var stand := length * 0.03 / maxf(mach - 0.95, 0.1)
	for i in _shells.size():
		var shell := _shells[i]
		shell.visible = true
		shell.position = places[i]
		shell.set_instance_shader_parameter(&"shell", Vector4(open, reach, 0.36 * clear * [1.0, 0.5, 0.8][i], stand if i == 0 else 0.0))
		shell.custom_aabb = AABB(Vector3(-reach, -reach, -stand - 1.0), Vector3(2.0 * reach, 2.0 * reach, open * reach + stand + 2.0))


func _build_shells() -> void:
	if _shock_material == null:
		_shock_material = ShaderMaterial.new()
		_shock_material.shader = SHOCK_SHADER
	var shape := CylinderMesh.new()
	shape.top_radius = 1.0
	shape.bottom_radius = 1.0
	shape.height = 1.0
	shape.radial_segments = 128
	shape.rings = 24
	shape.cap_top = false
	shape.cap_bottom = false
	shape.material = _shock_material
	for i in 3:
		var shell := MeshInstance3D.new()
		shell.name = "Shock%d" % i
		shell.mesh = shape
		shell.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		shell.layers = IrisFx.PARTICLE_LAYER
		add_child(shell)
		_shells.append(shell)
