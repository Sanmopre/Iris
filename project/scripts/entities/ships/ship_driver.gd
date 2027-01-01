class_name ShipDriver
extends RotorDriver
## Lets a ship float on the sea that Iris shows (docs/features/ships.md). Where it is and where it heads always comes from the host
## (the entity's spatial); its height and its rotation (roll and pitch) come from the host, from the water, or from both, as
## BaseEntityManager.ship_height and ship_rotation say:
##
## - ShipHull: the hull, measured from the model once (or `hull` in its model.yaml);
## - ShipWaves (Ocean): the height of the water under each part of the hull now, and the waves the ship makes itself;
## - ShipMotion: how the hull moves on that water.
##
## The entity itself is moved (situate() changes its `ecef` and `orientation`), so its label, the cameras on it, its effects and the
## other computers of a wall (IrisChannels) all follow.

## The still water under the ship is looked for so often (s) ...
const LOOK_FOR_WATER := 0.5
## ... within this distance over and under where the host has the ship (m): a host may count its heights from another zero.
const LEVEL_REACH := 120.0
## Seconds that a change of the settings takes.
const CHANGE_SECONDS := 1.5
## So long after its last question a host still counts as one that knows the deck's height (s).
const DECK_ASKED := 5.0
## The bow throws up spray within this distance of the camera (m).
const SPRAY_NEAR := 1200.0

static var _hulls := {} # model name -> ShipHull, or the task that measures it: {"task", "out"}
## For tests: gives the height of the water (m over the still water) at PackedVector2Array of points of the hull (starboard, bow)
## of an entity, in place of the sea.
static var water_for_tests := Callable()

var hull: ShipHull
var motion: ShipMotion
## The still water here (ellipsoid height, m); NAN: no water known.
var water_level := NAN

var _hull_key := ""
var _wave_id := -1
var _waves: ShipWaves
var _looked := -INF
var _on_land := false
var _inland := false # on a river, a lake or a flood: the waves there are others than the sea's
var _own_height := 0.0 # share of the height that is Iris', 0..1
var _own_rotation := 0.0
var _settled := false
var _heading := 0.0 # rad, clockwise from north
var _shown_roll := 0.0
var _shown_pitch := 0.0
var _shown_height := 0.0 # of the waterline over the still water
var _way := 0.0 # m/s through the water, + ahead
var _turning := 0.0 # rad/s to starboard
var _last_at := PackedFloat64Array()
var _last_heading := NAN
var _last_time := -1.0
# host_pose: where the host has the ship in this frame, when Iris shows it elsewhere (higher, rolled, pitched): what stands on its
# deck goes along (BaseEntityManager._carry). Null when the ship is shown as the host says.
var _deck_asked := -INF # when a host last asked for the height of the deck
var _deck_known := 0.0 # 0..1, blended
var _deck_known_at := -1.0
var _decks := {} # entity's Sen id -> [where it was asked (the ship's frame), the deck's height there (NAN: none), its own underside, when]

var _spray: ShipSpray
var _bow_depth: Array[float] = [NAN, NAN] # how deep the bow is in the water at port and starboard (m)
var _bow_time := -1.0


func start() -> void:
	super.start()
	moves_entity = true


func visual_changed() -> void:
	super.visual_changed()
	var visual := entity.visual
	if visual == null:
		return
	var model_name: String = visual.get_meta(&"iris_model", "")
	if model_name.is_empty():
		_hull_key = ""
		_take_hull(ShipHull.measure(_meshes(visual), {})) # a stand-in: a few triangles
		return
	_hull_key = model_name
	if not _hulls.has(model_name):
		var definition: IrisModelDefinition = manager.model_registry.get_definition(model_name) if manager.model_registry != null else null
		var block: Variant = definition.raw.get("hull", {}) if definition != null else {}
		var out := {}
		var task := WorkerThreadPool.add_task(_measure.bind(_meshes(visual), block if block is Dictionary else {}, out), false, "Hull of " + model_name)
		_hulls[model_name] = {"task": task, "out": out}


static func _measure(meshes: Array, block: Dictionary, out: Dictionary) -> void:
	out["hull"] = ShipHull.measure(meshes, block)


## The meshes of a visual with their places in the entity's frame.
static func _meshes(node: Node, place := Transform3D.IDENTITY, out := []) -> Array:
	if node is Node3D and (node.has_meta(&"iris_rotor_disc") or node is GPUParticles3D):
		return out
	if node is Node3D:
		place = place * (node as Node3D).transform
	if node is MeshInstance3D and node.mesh != null:
		out.append([node.mesh, place])
	for child in node.get_children():
		_meshes(child, place, out)
	return out


func _take_hull(measured: ShipHull) -> void:
	var before := motion
	hull = measured
	motion = ShipMotion.new(hull)
	if before != null and _settled: # the model came: it goes on moving as its stand-in did
		motion.heave = before.heave
		motion.roll = before.roll
		motion.pitch = before.pitch
	if _wave_id >= 0 and is_instance_valid(_waves):
		_waves.remove(_wave_id)
	_wave_id = -1


func _find_hull() -> void:
	if _hull_key.is_empty() or not _hulls.has(_hull_key):
		return
	var known: Variant = _hulls[_hull_key]
	if known is Dictionary:
		if not WorkerThreadPool.is_task_completed(known.task):
			return
		WorkerThreadPool.wait_for_task_completion(known.task)
		known = known.out.get("hull")
		_hulls[_hull_key] = known
	_hull_key = ""
	if known is ShipHull:
		_take_hull(known)


# ------------------------------------------------------------------------------------------------ where it is shown

## This frame's situation came from the host: height and rotation as the settings say.
func situate(time: float) -> void:
	var at := entity.ecef.duplicate()
	var heading := entity.orientation
	var axes := CollisionService.axes_of(entity)
	_float(time)
	host_pose = CollisionService.Pose.new(at, axes) if hull != null and (entity.orientation != heading or entity.ecef != at) else null


## How much of the ship's own movement something on its deck takes over, 0..1: all of it when it stands on the deck (or lies deeper,
## in a hangar), none from 3 m above it. `local`: where the host has it, in the ship's frame as the host has the ship (right, up, back).
func deck_share(other: SenEntity, local: Vector3) -> float:
	var id := other.sen_object.id if other.sen_object != null else other.get_instance_id()
	var known: Array = _decks.get(id, [])
	if known.is_empty() or now - float(known[3]) > 1.0 or Vector2(local.x - known[0].x, local.z - known[0].z).length_squared() > 1.0:
		var hit := ModelRays.hit(entity, Vector3(local.x, local.y + 1.0, local.z), Vector3(local.x, hull.waterline - 1.0, local.z))
		var bounds := manager.get_entity_bounds(other)
		known = [local, float(hit.position.y) if not hit.is_empty() else NAN, bounds.position.y if bounds.size != Vector3.ZERO else 0.0, now]
		if _decks.size() > 256:
			_decks.clear()
		_decks[id] = known
	if is_nan(known[1]):
		return 0.0
	return 1.0 - smoothstep(0.5, 3.0, local.y + float(known[2]) - float(known[1]))


## A host asks for the height of the deck itself (HatHotService, at a point it gives).
func deck_was_asked() -> void:
	_deck_asked = IrisTime.now()


## 1 while a host places its aircraft by the deck's height that Iris tells it, 0 otherwise, changing within CHANGE_SECONDS.
func host_knows_deck() -> float:
	var time := IrisTime.now()
	if time != _deck_known_at:
		var step := clampf(time - _deck_known_at, 0.0, 0.25) if _deck_known_at >= 0.0 else 0.0
		_deck_known_at = time
		_deck_known = move_toward(_deck_known, 1.0 if time - _deck_asked < DECK_ASKED else 0.0, step / CHANGE_SECONDS)
	return smoothstep(0.0, 1.0, _deck_known)


func _float(time: float) -> void:
	_find_hull()
	if motion == null:
		return
	var step := clampf(time - _last_time, 0.0, 0.25) if _last_time >= 0.0 else 0.0
	_last_time = time
	var at := entity.ecef
	var lla := CesiumGeoreference.ecef_to_lla(at[0], at[1], at[2])
	var up := IrisFx.up_ecef(at)
	var axes := entity.body_axes_ecef()
	var ahead := axes[0] - up * axes[0].dot(up)
	if ahead.length_squared() < 0.01: # it stands on its bow or stern: that is the host's business
		_settled = false
		return
	ahead = ahead.normalized()
	var east := Vector3(-sin(deg_to_rad(lla[1])), cos(deg_to_rad(lla[1])), 0.0)
	var north := up.cross(east)
	_heading = atan2(ahead.dot(east), ahead.dot(north))
	_follow_way(at, ahead, step)
	_find_water(lla, time)

	var height_mode := manager.ship_height
	var rotation_mode := manager.ship_rotation
	var floats := not is_nan(water_level) and not _on_land and not _is_deep(lla[2])
	var target_height := 1.0 if floats and height_mode != BaseEntityManager.ShipControl.HOST else 0.0
	var target_rotation := 1.0 if floats and rotation_mode != BaseEntityManager.ShipControl.HOST else 0.0
	if not floats:
		_own_height = 0.0
		_own_rotation = 0.0
		_settled = false
		return
	var water := _water()
	if manager.ship_buoyancy != 1.0:
		for i in water.size():
			water[i] *= manager.ship_buoyancy
	if not _settled:
		motion.settle(water)
		_own_height = target_height
		_own_rotation = target_rotation
		_settled = true
	motion.advance(water, step, absf(_way), _turning)
	_own_height = move_toward(_own_height, target_height, step / CHANGE_SECONDS)
	_own_rotation = move_toward(_own_rotation, target_rotation, step / CHANGE_SECONDS)
	if _own_height <= 0.0 and _own_rotation <= 0.0:
		return

	# the waterline amidships over the still water
	var host_height := lla[2] + hull.waterline - water_level
	var own_height := motion.heave + (host_height if height_mode == BaseEntityManager.ShipControl.HOST_AND_WAVES else 0.0)
	var raise := (own_height - host_height) * smoothstep(0.0, 1.0, _own_height)
	entity.ecef[0] = at[0] + up.x * raise
	entity.ecef[1] = at[1] + up.y * raise
	entity.ecef[2] = at[2] + up.z * raise
	if _own_rotation <= 0.0:
		return
	var host_pitch := asin(clampf(axes[0].dot(up), -1.0, 1.0))
	var host_roll := asin(clampf(-axes[1].dot(up) / maxf(cos(host_pitch), 0.1), -1.0, 1.0))
	var both := rotation_mode == BaseEntityManager.ShipControl.HOST_AND_WAVES
	var share := smoothstep(0.0, 1.0, _own_rotation)
	var pitch := lerpf(host_pitch, motion.pitch + (host_pitch if both else 0.0), share)
	var roll := lerpf(host_roll, motion.roll + (host_roll if both else 0.0), share)
	var right := ahead.cross(up)
	var bow := ahead * cos(pitch) + up * sin(pitch)
	var top := up * cos(pitch) - ahead * sin(pitch)
	var starboard := right * cos(roll) - top * sin(roll)
	entity.orientation = SenDeadReckoner.euler_from_quat(Basis(bow, starboard, -(top * cos(roll) + right * sin(roll))).get_rotation_quaternion())


## Speed ahead and rate of turn, from what the host shows.
func _follow_way(at: PackedFloat64Array, ahead: Vector3, step: float) -> void:
	if step <= 0.0:
		return
	if _last_at.size() == 3:
		var moved := Vector3(at[0] - _last_at[0], at[1] - _last_at[1], at[2] - _last_at[2])
		if moved.length() > maxf(60.0 * step, 20.0): # it was put somewhere else
			_settled = false
			water_level = NAN
			_looked = -INF
			_way = 0.0
			_turning = 0.0
		else:
			var share := clampf(step * 4.0, 0.0, 1.0)
			_way = lerpf(_way, moved.dot(ahead) / step, share)
			_turning = lerpf(_turning, angle_difference(_last_heading, _heading) / step, share)
	_last_at = at.duplicate()
	_last_heading = _heading


## A submarine well under the water: the host moves it.
func _is_deep(height: float) -> bool:
	return entity.is_sen_class("rpr.SubmersibleVessel") and height + hull.waterline < water_level - 1.5 * hull.draft


func _water() -> PackedFloat32Array:
	if water_for_tests.is_valid():
		return water_for_tests.call(entity, hull.column_at)
	var out := PackedFloat32Array()
	if _find_waves():
		out = _waves.get_water(_wave_id)
	if out.is_empty():
		out.resize(ShipHull.COLUMNS)
	return out


func _find_waves() -> bool:
	if _wave_id >= 0 and is_instance_valid(_waves):
		return true
	var ocean := IrisNodes.find(get_tree(), &"Ocean") as Ocean if is_inside_tree() else null
	_waves = ocean.ships if ocean != null else null
	_wave_id = _waves.add(hull) if _waves != null else -1
	return _waves != null


## The still water at the ship: the sea, a river or a lake as drawn under it, also under a bridge.
func _find_water(lla: PackedFloat64Array, time: float) -> void:
	if time - _looked >= LOOK_FOR_WATER or time < _looked:
		_looked = time
		var found := _look_for_water(lla)
		if not is_nan(found):
			water_level = found if is_nan(water_level) or absf(found - water_level) > 5.0 else lerpf(water_level, found, 0.35)


func _look_for_water(lla: PackedFloat64Array) -> float:
	_on_land = false
	var service := IrisNodes.hat_hot(get_tree()) if is_inside_tree() else null
	if service != null:
		var from := CesiumGeoreference.lla_to_ecef(lla[0], lla[1], lla[2] + LEVEL_REACH)
		var down := HatHotService._down(lla[0], lla[1])
		var start := 0.0
		var ground := false
		for attempt in 5: # through bridges and cranes
			var hit := service.cast_ray(from, down, start, 2.0 * LEVEL_REACH)
			if hit.is_empty():
				break
			if service.surface_id_of(hit) == "water":
				_inland = not service.is_sea(hit)
				return lla[2] + LEVEL_REACH - float(hit.range)
			ground = true
			start = float(hit.range) + 0.3
		if ground:
			_on_land = true
			return NAN
	if not is_nan(water_level):
		return NAN # the tiles are gone for a moment
	var ocean := IrisNodes.find(get_tree(), &"Ocean") as Ocean if is_inside_tree() else null
	var level := ocean.shore.sea_height_near(entity.ecef) if ocean != null and ocean.shore != null else NAN
	if is_nan(level):
		level = Geoid.height(lla[0], lla[1])
	_inland = false
	level += ocean.tide_now if ocean != null else 0.0
	return level if absf(level - lla[2]) < LEVEL_REACH else NAN


# ------------------------------------------------------------------------------------------------ every frame

func place() -> void:
	super.place()
	if hull == null:
		return
	# as it is shown, whoever decided it: the host, the water, or the main computer of several
	var at := entity.ecef
	if manager.is_following():
		_find_hull()
		_find_water(entity.get_lla(), now)
		var up_here := IrisFx.up_ecef(at)
		var forward := entity.body_axes_ecef()[0]
		forward = (forward - up_here * forward.dot(up_here)).normalized()
		var frame := ShoreField._enu_at(at)
		_heading = atan2(forward.dot(frame[0]), forward.dot(frame[1]))
		_follow_way(at, forward, delta)
	if is_nan(water_level) or _on_land:
		return
	var up := IrisFx.up_ecef(at)
	var axes := entity.body_axes_ecef()
	_shown_pitch = asin(clampf(axes[0].dot(up), -1.0, 1.0))
	_shown_roll = asin(clampf(-axes[1].dot(up) / maxf(cos(_shown_pitch), 0.1), -1.0, 1.0))
	_shown_height = entity.get_lla()[2] + hull.waterline - water_level
	if not _find_waves():
		return
	var still := PackedFloat64Array([at[0] - up.x * _shown_height, at[1] - up.y * _shown_height, at[2] - up.z * _shown_height])
	var sails := absf(_shown_height) < maxf(3.0 * hull.draft, 15.0)
	_waves.place(_wave_id, still, _heading, _shown_roll, _shown_pitch, _shown_height, absf(_way),
			manager.ship_wake if sails else 0.0, _inland)
	_throw_spray(still, up, axes, sails)


## The bow throws up water where it falls into a wave.
func _throw_spray(still: PackedFloat64Array, up: Vector3, axes: Array[Vector3], sails: bool) -> void:
	var water := _waves.get_water(_wave_id)
	if not sails or water.size() != ShipHull.COLUMNS or manager.ship_wake <= 0.0 or nearest_viewer(entity.global_position) > SPRAY_NEAR:
		_bow_time = -1.0
		return
	var ahead := (axes[0] - up * axes[0].dot(up)).normalized()
	var right := ahead.cross(up)
	var step := now - _bow_time
	var sides: Array[Dictionary] = []
	var front := hull.area.position.y + hull.area.size.y
	for s in 2:
		var sign_of := -1.0 if s == 0 else 1.0
		var x := sign_of * hull.beam * 0.3
		var y := front - 0.1 * hull.length
		var i := ShipHull.COLUMNS - ShipHull.COLUMNS_ACROSS + (0 if s == 0 else ShipHull.COLUMNS_ACROSS - 1)
		var depth := water[i] - (_shown_height - x * sin(_shown_roll) + y * sin(_shown_pitch)) # over the waterline there
		if _bow_time >= 0.0 and step > 0.0 and step < 0.3:
			var closing := (depth - _bow_depth[s]) / step
			var wet := smoothstep(-0.8 * hull.draft, -0.2 * hull.draft, depth)
			var at := right * x + ahead * y + up * minf(water[i], _shown_height + 1.5 * hull.draft)
			sides.append({"ecef": PackedFloat64Array([still[0] + at.x, still[1] + at.y, still[2] + at.z]), "out": right * sign_of,
				"amount": ShipSpray.amount_of(closing, absf(_way)) * wet})
		if step > 0.0:
			_bow_depth[s] = depth
	if step > 0.0:
		_bow_time = now
	if _spray == null and sides.any(func(side): return side.amount > 0.03):
		_spray = ShipSpray.new()
		_spray.name = "ShipSpray"
		_spray.key = entity.sen_object.id
		manager.add_child(_spray)
	if _spray != null:
		_spray.throw(sides, ahead * _way, up, 0.5 * hull.beam, manager.ship_wake)


func release() -> void:
	super.release()
	if _spray != null:
		_spray.release()
		_spray = null
	if _wave_id >= 0 and is_instance_valid(_waves):
		_waves.remove(_wave_id)
	_wave_id = -1


## How it floats now, for the debug panel and tests: metres, degrees (roll: starboard down, pitch: bow up), m/s.
func get_state() -> Dictionary:
	return {"water_level": water_level, "height": _shown_height, "roll": rad_to_deg(_shown_roll), "pitch": rad_to_deg(_shown_pitch), "speed": _way,
		"on_land": _on_land, "own_height": _own_height, "own_rotation": _own_rotation, "hull": hull,
		"makes_waves": _wave_id >= 0 and is_instance_valid(_waves) and _waves.has_patch(_wave_id)}
