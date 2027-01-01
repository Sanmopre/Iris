class_name RotorDriver
extends EntityBehaviour
## Turns the rotors and propellers of an entity whose model has some (`rotors` in its model.yaml, docs/features/rotors.md), and
## raises what they blow up from the ground (RotorWash).
##
## | How fast | From |
## |---|---|
## | as published | articulatedParametersArray: the rate (RotationRate, AzimuthRate or ElevationRate, rad/s) of the rotor's part: helicopterMainRotor, helicopterTailRotor, propellerNumber1 to 4 |
## | at an angle | the same with Rotation, Azimuth or Elevation: the rotor stands there |
## | full speed | powerPlantOn, or in the air (BaseEntityManager.rotors_turn_in_flight) |
## | standing | else, and when it is destroyed on the ground |
##
## A rotor takes its time to reach full speed and to stop. The blades are drawn as they are while they are slow, and blurred
## over what they sweep in a frame when they are fast (rotor_disc.gdshader).

## Farther than this (m) from every camera the blades stand still.
const NEAR := 5000.0
## The ground under it is looked for within this distance of a camera (m) ...
const WASH_NEAR := 3500.0
## ... every so many seconds.
const LOOK_SECONDS := 0.25
## Faster than this (m/s) an aircraft flies, or is about to.
const FLYING_SPEED := 25.0
## Its lowest point is this high (m) when it flies.
const FLYING_HEIGHT := 1.0
## Times that a full-speed second is counted up to before it starts again (the turns that computers share).
const ROLLOVER := 512.0
const ROTATIONS := [11, 13, 15] # azimuth, elevation, rotation; the rates are one more

class _Rotor:
	var definition: IrisModelDefinition.Rotor
	var measured: RotorBlades.Measured
	var full := 1.0 # turns a second, signed
	var radius := 1.0 # m
	var level := 0.0 # share of full speed
	var seconds := 0.0 # at full speed, turned so far
	var angle := 0.0 # turns
	var rate := -1.0 # published (rad/s), -1: not
	var fixed := NAN # published angle (rad)
	## Each: {node, rest, pivot, axis, hand} or {skeleton, bone, ...} in the frame of what carries it.
	var turning: Array[Dictionary] = []
	var hub: Node3D # at the pivot, y along the axis; its child is the disc
	var disc: MeshInstance3D
	var blades: Array[MeshInstance3D] = []
	var blurred := -1.0

var speed := 0.0 # m/s, as shown
## The lowest point of the entity above the ground (m), INF: not known.
var height := INF

var _rotors: Array[_Rotor] = []
var _velocity := Vector3.ZERO # engine axes
var _followed := NAN
var _last := PackedFloat64Array()
var _look_wait := 0.0
var _power := false
var _destroyed := false
var _begun := false
var _bottom := 0.0
var _step := 1.0 / 60.0 # length of a frame, smoothed
var _wash: RotorWash
var _ground := {} # what is under it


func start() -> void:
	watch([&"powerPlantOn", &"damageState"], _read)
	watch([&"articulatedParametersArray"], _read_parts)
	_read()


## The rotors shown: [{kind, level, turns_per_second, angle (turns), radius}].
func get_rotors() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for r in _rotors:
		out.append({"kind": r.definition.kind, "level": r.level, "turns_per_second": r.full * r.level, "angle": r.angle,
			"radius": r.radius, "disc": r.disc, "blades": r.blades, "blurred": maxf(r.blurred, 0.0)})
	return out


func get_wash() -> RotorWash:
	return _wash


func _read() -> void:
	_power = bool(attribute(&"powerPlantOn", false))
	_destroyed = int(attribute(&"damageState", 0)) == SenRprEnumerationsV20.DamageStatusEnum32.destroyed


func _read_parts() -> void:
	if _rotors.is_empty():
		return
	for r in _rotors:
		r.rate = -1.0
		r.fixed = NAN
	var parameters = attribute(&"articulatedParametersArray", [])
	if not parameters is Array:
		return
	for parameter in parameters:
		var said := ArticulationDriver.read_parameter(parameter)
		if said.is_empty():
			continue
		for r in _rotors:
			if r.definition.part == 0 or r.definition.part != said.part:
				continue
			if said.metric in ROTATIONS:
				r.fixed = said.value
			elif said.metric - 1 in ROTATIONS:
				r.rate = absf(said.value)


# ------------------------------------------------------------------------------------------------ the model

func visual_changed() -> void:
	_rotors.clear() # their nodes go with the visual
	var visual := entity.visual
	var model_name: String = visual.get_meta(&"iris_model", "") if visual != null else ""
	var definition: IrisModelDefinition = manager.model_registry.get_definition(model_name) if not model_name.is_empty() \
			and manager.model_registry != null else null
	var measured: Array = visual.get_meta(IrisModelRegistry.ROTORS, []) if visual != null else []
	if definition == null or measured.is_empty():
		_drop_wash()
		return
	var scene := visual.get_child(0) as Node3D
	var metres := definition.units * definition.uniform_scale
	for i in measured.size():
		if measured[i] == null:
			push_warning("RotorDriver: %s: %s turns nothing: no such node or bone with a mesh" % [model_name, definition.rotors[i].describe()])
			continue
		_rotors.append(_build(scene, definition.rotors[i], measured[i], metres, i))
	if entity.articulations != null and not entity.articulations.posed.is_connected(_turn_again):
		entity.articulations.posed.connect(_turn_again)
	var bounds := EntityVisuals.bounds(visual, Transform3D.IDENTITY)
	_bottom = bounds.position.y
	_look_wait = 0.0
	_begun = false
	_read_parts()


func _build(scene: Node3D, definition: IrisModelDefinition.Rotor, measured: RotorBlades.Measured, metres: float, number: int) -> _Rotor:
	var r := _Rotor.new()
	r.definition = definition
	r.measured = measured
	r.radius = maxf(measured.radius * metres, 0.01)
	var tip: float = IrisModelDefinition.ROTOR_KINDS[definition.kind].tip_speed
	r.full = definition.rpm / 60.0 if definition.rpm != 0.0 else tip / (TAU * r.radius)
	for target_name in definition.targets:
		var target := ArticulationDriver.resolve(scene, target_name)
		if target.is_empty():
			continue
		var carrier: Transform3D # the frame of what carries it, in the model, at rest
		if target.has("skeleton"):
			var skeleton: Skeleton3D = target.skeleton
			var parent := skeleton.get_bone_parent(target.bone)
			carrier = RotorBlades.to_scene(skeleton, scene)
			if parent >= 0:
				carrier = carrier * skeleton.get_bone_global_rest(parent)
			target["rest"] = skeleton.get_bone_rest(target.bone)
			target["parent"] = parent
		else:
			carrier = RotorBlades.to_scene((target.node as Node3D).get_parent(), scene)
			target["rest"] = (target.node as Node3D).transform
		var inverse := carrier.affine_inverse()
		target["pivot"] = inverse * measured.pivot
		target["axis"] = (inverse.basis * measured.axis).normalized()
		target["hand"] = signf(carrier.basis.determinant())
		target["place"] = inverse * Transform3D(RotorBlades.frame_of(measured.axis), measured.pivot)
		r.turning.append(target)
	r.hub = Node3D.new()
	r.hub.name = "RotorHub_%d" % number
	var first: Dictionary = r.turning[0]
	if first.has("skeleton"):
		(first.skeleton as Skeleton3D).add_child(r.hub)
	else:
		(first.node as Node3D).get_parent().add_child(r.hub)
	r.hub.transform = first.place
	if measured.profile != null:
		r.disc = MeshInstance3D.new()
		r.disc.name = "RotorDisc"
		r.disc.mesh = _disc_mesh(measured)
		r.disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF # the blades cast theirs
		r.disc.set_meta(&"iris_rotor_disc", true)
		r.disc.layers |= IRScene.TWIN_LAYER # its shader shows it to infrared cameras itself
		r.disc.set_meta(&"ir_ignore", true)
		r.disc.visible = false
		r.hub.add_child(r.disc)
	for node in scene.find_children("*", "MeshInstance3D", true, false):
		if int(node.get_meta(RotorBlades.BLADES, -1)) == number:
			r.blades.append(node)
	return r


## The disc that the blades sweep, as high as they are at each radius; one for all entities with the model.
static func _disc_mesh(measured: RotorBlades.Measured) -> ArrayMesh:
	if measured.has_meta(&"disc"):
		return measured.get_meta(&"disc")
	const AROUND := 72
	var rings := measured.heights.size()
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	for i in rings + 1:
		var share := float(i) / rings
		var y := measured.heights[mini(i, rings - 1)]
		for k in AROUND + 1:
			var a := TAU * k / AROUND
			points.append(Vector3(cos(a) * share * measured.radius, y, -sin(a) * share * measured.radius))
			normals.append(Vector3.UP)
			uvs.append(Vector2(share, float(k) / AROUND))
			if i < rings and k < AROUND:
				var at := i * (AROUND + 1) + k
				indices.append_array([at, at + 1, at + AROUND + 1, at + 1, at + AROUND + 2, at + AROUND + 1])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var material := ShaderMaterial.new()
	material.shader = preload("res://scripts/entities/rotors/rotor_disc.gdshader")
	material.set_shader_parameter(&"profile", measured.profile)
	IrisFx.cloud_mask(material)
	mesh.surface_set_material(0, material)
	measured.set_meta(&"disc", mesh)
	return mesh


# ------------------------------------------------------------------------------------------------ every frame

func shared_motion() -> float:
	return _rotors[0].seconds if not _rotors.is_empty() else 0.0


func follow_motion(value: float) -> void:
	_followed = value


func place() -> void:
	if _rotors.is_empty():
		return
	if delta > 0.0:
		_step = lerpf(_step, clampf(delta, 1.0 / 240.0, 1.0 / 25.0), 0.2)
	_measure_speed()
	var away := nearest_viewer(entity.global_position)
	_look_wait -= delta
	if _look_wait <= 0.0:
		_look_wait = LOOK_SECONDS if away < WASH_NEAR else 2.0
		_look_down()
	var on := not _destroyed and (_power or manager.rotors_turn_in_flight and is_flying()) \
			or _destroyed and is_flying() and height > 5.0
	for i in _rotors.size():
		var r := _rotors[i]
		var full_seconds := maxf(r.definition.spin_up, 0.01)
		if r.rate >= 0.0:
			r.level = move_toward(r.level, minf(r.rate / (TAU * absf(r.full)), 2.0), delta / minf(full_seconds, 1.0)) \
					if _begun else r.rate / (TAU * absf(r.full))
		else:
			var target := 1.0 if on else 0.0
			r.level = move_toward(r.level, target, delta / (full_seconds if on else full_seconds * 1.5)) if _begun else target
		if i == 0 and not is_nan(_followed):
			r.seconds = _followed
		else:
			r.seconds = fposmod(r.seconds + r.level * delta, ROLLOVER)
		r.angle = r.fixed / TAU if not is_nan(r.fixed) and r.rate < 0.0 else fposmod(r.seconds * r.full, 1.0)
		if away < NEAR:
			_turn(r)
			_blur(r)
	_begun = true
	_blow(away)


## In the air: fast, or high above the ground.
func is_flying() -> bool:
	return speed > FLYING_SPEED or height < INF and height > FLYING_HEIGHT or entity.is_sen_class("rpr.Munition")


func _measure_speed() -> void:
	var at := entity.ecef
	if _last.size() == 3 and delta > 0.0:
		var moved := Vector3(at[0] - _last[0], at[1] - _last[1], at[2] - _last[2])
		var now_speed := moved.length() / delta
		if now_speed < 1500.0: # else it was put somewhere else
			speed = lerpf(speed, now_speed, clampf(delta * 5.0, 0.0, 1.0)) if _begun else now_speed
			_velocity = _velocity.lerp(to_engine * moved / delta, clampf(delta * 5.0, 0.0, 1.0))
	_last = at.duplicate()


## The articulations were posed: they put back what the rotor had turned.
func _turn_again() -> void:
	for r in _rotors:
		_turn(r)


func _turn(r: _Rotor) -> void:
	for target in r.turning:
		var angle := r.angle * TAU * float(target.hand)
		var pivot: Vector3 = target.pivot
		var turn := Basis(target.axis as Vector3, angle)
		var at := Transform3D(turn, pivot - turn * pivot) * (target.rest as Transform3D)
		if target.has("skeleton"):
			var skeleton: Skeleton3D = target.skeleton
			skeleton.set_bone_pose(target.bone, at)
		else:
			(target.node as Node3D).transform = at
	var first := r.turning[0]
	if first.has("skeleton") and int(first.parent) >= 0:
		r.hub.transform = (first.skeleton as Skeleton3D).get_bone_global_pose(first.parent) * (first.place as Transform3D)


## Blades as they are while a frame moves them by about their own width, and a disc when it is several times as much.
func _blur(r: _Rotor) -> void:
	if r.disc == null:
		return
	var sweep := absf(r.full) * r.level * _step
	var widths := sweep * TAU / maxf(r.measured.blade_angle, 0.005)
	var blur := smoothstep(1.2, 3.5, widths) if is_nan(r.fixed) or r.rate >= 0.0 else 0.0
	if blur > 0.0:
		r.disc.set_instance_shader_parameter(&"turn", r.angle)
		r.disc.set_instance_shader_parameter(&"sweep", minf(sweep, 1.0))
	if blur == r.blurred:
		return
	r.blurred = blur
	r.disc.visible = blur > 0.0
	r.disc.set_instance_shader_parameter(&"blur", blur)
	for node in r.blades:
		node.transparency = blur


# ------------------------------------------------------------------------------------------------ the ground under it

func _look_down() -> void:
	_ground = {}
	height = INF
	var service := IrisNodes.hat_hot(get_tree())
	var geo := manager.georeference
	if service == null or geo == null:
		return
	var ecef := entity.ecef
	var up := IrisFx.up_ecef(ecef)
	var down := PackedFloat64Array([-up.x, -up.y, -up.z])
	const ABOVE := 3.0 # the host's ground and the one drawn may differ
	var from := PackedFloat64Array([ecef[0] + up.x * ABOVE, ecef[1] + up.y * ABOVE, ecef[2] + up.z * ABOVE])
	var hit := service.cast_ray(from, down, 0.0, 12000.0)
	if hit.is_empty():
		return
	height = float(hit.range) - ABOVE + _bottom * entity.global_basis.y.dot(to_engine * up)
	if manager.rotor_wash <= 0.0 or height > 200.0:
		return
	var normal := (hit.normal as Vector3).normalized()
	var vertical := (to_engine * up).normalized()
	if normal.dot(vertical) < 0.0:
		normal = -normal
	if normal.dot(vertical) < 0.7: # a wall, the edge of a roof
		normal = vertical
	_ground = {"ecef": hit.ecef, "up": up, "normal": normal, "look": RotorWash.look_of(service.surface_id_of(hit), _weather())}
	if _on_a_ship(hit.position):
		_ground = {}


## Film of water, puddles and snow (m) on the ground here.
func _weather() -> Vector3:
	var weather := IrisNodes.find(get_tree(), &"GroundWeather") as GroundWeather
	if weather == null or not weather.enabled:
		return Vector3.ZERO
	var lla := entity.get_lla()
	return weather.ground_at(lla[0], lla[1], lla[2])


## A deck between the rotor and the sea: nothing to blow up.
func _on_a_ship(point: Vector3) -> bool:
	for ship in manager.get_entities("rpr.SurfaceVessel"):
		if ship.has_spatial and ship != entity and ship.global_position.distance_squared_to(point) < 90000.0:
			var box := manager.get_entity_bounds(ship)
			var at := ship.global_transform.affine_inverse() * point
			if at.x > box.position.x and at.x < box.end.x and at.z > box.position.z and at.z < box.end.z:
				return true
	return false


## The wind of all its rotors together, where it reaches the ground.
func _blow(away: float) -> void:
	if _ground.is_empty() or away > WASH_NEAR or manager.rotor_wash <= 0.0:
		if _wash != null:
			_wash.rest()
		return
	var area := 0.0
	var power := 0.0 # area times the square of the speed of the air
	var centre := Vector3.ZERO
	var out := Vector3.ZERO
	for r in _rotors:
		if r.definition.disc_load <= 0.0 or r.level < 0.2:
			continue
		var own := PI * r.radius * r.radius
		# Momentum theory: the air that carries the load leaves the disc with sqrt(2 load g / density)
		var square := 2.0 * r.definition.disc_load * 9.81 / 1.225 * r.level * r.level
		area += own
		power += own * square
		centre += r.hub.global_position * own
		out -= r.hub.global_basis.y.normalized() * own * square
	if area <= 0.0:
		if _wash != null:
			_wash.rest()
		return
	centre /= area
	var air := sqrt(power / area)
	# On its wheels or skids it does not carry its weight with the rotor yet
	if height < 0.4 and speed < 3.0:
		air *= 0.6
	if _wash == null:
		_wash = RotorWash.new()
		_wash.name = "RotorWash"
		_wash.key = entity.sen_object.id
		manager.add_child(_wash)
	_wash.strength = manager.rotor_wash
	_wash.blow(_ground, centre, out.normalized(), air, sqrt(area / PI), _velocity)


func _drop_wash() -> void:
	if _wash != null:
		_wash.release()
		_wash = null


func release() -> void:
	_drop_wash()
