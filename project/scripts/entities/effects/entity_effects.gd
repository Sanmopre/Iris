class_name EntityEffects
extends Node3D
## The built-in effects of one entity, switched by its RPR attributes (models_extensions.md, sections 8 and 9.2):
##
## | Effect | Switched by | Where |
## |---|---|---|
## | afterburner flame (ExhaustEffect) | Platform.afterburnerOn | `exhaust` points |
## | rocket motor flame + smoke trail | guided munitions (DIS kind 2, category 1) while they fly | `exhaust` points |
## | contrail (SmokeTrail) | trailingEffectsCode (aircraft; see `trail_mode`) | `contrail` points, else `exhaust` |
## | dust trail | trailingEffectsCode (ground vehicles, while moving) | `dust` points |
## | spray of the wheels | the ground is wet (GroundWeather) and a ground vehicle, or an aircraft on its wheels, runs fast over it |
##   `wheel_spray` points, else `dust` (vehicles) or below the middle (aircraft) |
## | engine smoke | engineSmokeOn | `exhaust` points |
## | smoke column | smokePlumePresent, damage (slight: small, moderate / destroyed: large) | `smoke_*` points |
## | fire | flamesPresent, damageState destroyed | `fire` points |
## | lamps (AircraftLights) | navigationLightsOn, antiCollisionLightsOn, formationLightsOn, landingLightsOn | the descriptor's
##   `lights`, else on the shape of an aircraft |
## | vapour and shock waves (AircraftVapour) | the aircraft's speed, turns and the humidity | the wings of the model; `vortex` points |
## | wake on the sea (Ocean's WakeField: bow waves, Kelvin arms, stern wake) | surface vessels, always (it grows with
##   the speed) | the `wake` point (its size: the waterline beam) |
##
## Points come from the model's descriptor (`effects`, see IrisModelDefinition.EffectPoint); kinds it does not
## place get defaults from the visual's bounds (exhaust at the tail, smoke and fire at the centre, dust at the
## bottom). A child of the SenEntity (body frame), built by BaseEntityManager; rebuilt when the visual changes.
## Trails are top level, anchored in ECEF: release() hands them to a keeper so they fade after the entity is gone.

enum TrailMode { OFF, PUBLISHED, HIGH_ALTITUDE, ALWAYS }

const TRAIL_ATTRIBUTES := [&"afterburnerOn", &"trailingEffectsCode", &"smokePlumePresent", &"flamesPresent",
	&"engineSmokeOn", &"damageState"]

## Aircraft contrails: OFF, PUBLISHED (trailingEffectsCode), HIGH_ALTITUDE (published, or above
## `contrail_altitude`), ALWAYS.
var trail_mode := TrailMode.HIGH_ALTITUDE
## Slower than this (m/s) wheels raise no spray, and at SPRAY_FULL all of it; it is looked at every SPRAY_SECONDS.
const SPRAY_FROM := 7.0
const SPRAY_FULL := 30.0
const SPRAY_SECONDS := 0.4

## Ellipsoid height above which aircraft leave contrails in HIGH_ALTITUDE mode, metres.
var contrail_altitude := 7500.0
## Guided munitions burn their motor (flame and smoke trail) while they exist.
var munition_motor := true
## Multiplies the size of every effect.
var scale_factor := 1.0
## Draws the lamps that the entity says are on, so many times brighter than real ones.
var lights_enabled := true
var light_brightness := 1.0
## The vapour of AircraftVapour (1: as in reality, 0: none), and its shock waves.
var vapour := 1.0
var shock_waves := 1.0
## Where released trails go (outlive the entity); null: the entity's parent.
var keeper: Node

var _entity: SenEntity
var _points := {} # kind -> Array[Dictionary] {anchor: Node3D, target: Dictionary, base: Vector3, dir: Vector3, size}
var _moving_points: Array[Dictionary] = [] # those on a node or bone of the visual, which may be animated
var _exhausts: Array[ExhaustEffect] = []
var _trails := {} # role -> Array[SmokeTrail]
var _fire_lights: Array[OmniLight3D] = []
var _state := {}
var _connected := false
var _altitude := 0.0
var _altitude_age := 1e9
var _is_aircraft := false
var _is_ground := false
var _is_munition := false
var _is_ship := false
## Of the trail on the sea: 1 as in reality, 0 none.
var wake_strength := 1.0
var _wake_id := -1 # the entity's wake in the Ocean, -1: none
var _guided := false
var _flying := false # an aircraft that moves fast
var _spray_wait := 0.0
var _spray_last := PackedFloat64Array()
var _spray_at := 0.0
var _bottom := 0.0 # of the visual (m, body frame)
var _vapour: AircraftVapour # null: no wings
var _lights: AircraftLights # null: no lamps on this visual


func _init() -> void:
	name = "Effects"
	process_priority = IrisOrder.ON_ENTITIES


## Binds to `entity` (its visual and Sen object); call after adding this node under it, and again when the
## visual changes.
func setup(entity: SenEntity) -> void:
	_entity = entity
	_is_aircraft = entity.is_sen_class("rpr.Aircraft")
	_is_ground = entity.is_sen_class("rpr.GroundVehicle")
	_is_munition = entity.is_sen_class("rpr.Munition")
	_is_ship = entity.is_sen_class("rpr.SurfaceVessel")
	var parts := entity.dis_code.split(":")
	_guided = _is_munition and parts.size() > 3 and parts[3] == "1"
	if not _connected and entity.proxy != null:
		_connected = true
		for attribute in TRAIL_ATTRIBUTES:
			var signal_name := StringName(str(attribute) + "_changed")
			if entity.proxy.has_signal(signal_name):
				entity.proxy.connect(signal_name, _on_attribute_changed.unbind(1))
		for attribute in AircraftLights.ATTRIBUTES:
			var signal_name := StringName(str(attribute) + "_changed")
			if entity.proxy.has_signal(signal_name):
				entity.proxy.connect(signal_name, _switch_lights.unbind(1))
	rebuild()


## Re-places the effect points on the current visual (the external model replaced the built-in one): flames are
## rebuilt, running trails are released (they fade where they are) and restarted from the new points.
func rebuild() -> void:
	release_trails()
	for e in _exhausts:
		e.queue_free()
	_exhausts.clear()
	for l in _fire_lights:
		l.queue_free()
	_fire_lights.clear()
	if _lights != null:
		_lights.queue_free()
		_lights = null
	if _vapour != null:
		_vapour.queue_free()
		_vapour = null
	for kind in _points:
		for p in _points[kind]:
			(p.anchor as Node).queue_free()
	_points.clear()
	_moving_points.clear()
	if _entity == null:
		return
	_build_points()
	_build_effects()
	_build_lights()
	_build_vapour()
	_update_wake()
	_refresh()
	_switch_lights()


## Hands the trails to `keeper` (they stop and fade there).
func release_trails() -> void:
	var to := keeper if is_instance_valid(keeper) else (_entity.get_parent() if _entity != null else null)
	for role in _trails:
		for trail in _trails[role]:
			if is_instance_valid(trail):
				trail.release(to)
	_trails.clear()
	if _vapour != null:
		_vapour.release(to)


## The entity is gone: trails fade under `keeper`, flames go out with the entity, the wake stays on the sea.
func release() -> void:
	release_trails()
	var ocean := _ocean()
	if _wake_id >= 0 and ocean != null:
		ocean.release_wake(_wake_id)
	_wake_id = -1


## Which effects are on now (for tests and the debug panel): role -> bool.
func get_state() -> Dictionary:
	return _state.duplicate()


func get_exhausts() -> Array[ExhaustEffect]:
	return _exhausts


func get_trails(role: String) -> Array:
	return _trails.get(role, [])


func get_lights() -> AircraftLights:
	return _lights


func get_vapour() -> AircraftVapour:
	return _vapour


func _on_attribute_changed() -> void:
	_refresh()


func _prop(attribute: StringName, fallback: Variant) -> Variant:
	var obj := _entity.sen_object if _entity != null else null
	if obj == null or not obj.has_property(attribute):
		return fallback
	var v = obj.get_property(attribute)
	return fallback if v == null else v


# ------------------------------------------------------------------------------------------- points

func _build_points() -> void:
	var visual := _entity.visual
	var definition: IrisModelDefinition = null
	var model_name: String = visual.get_meta(&"iris_model", "") if visual != null else ""
	if not model_name.is_empty():
		definition = IrisModelRegistry.shared().get_definition(model_name)
	var bounds := EntityVisuals.bounds(visual, Transform3D.IDENTITY) if visual != null else AABB()
	if bounds.size == Vector3.ZERO:
		bounds = AABB(Vector3.ONE * -1.0, Vector3.ONE * 2.0)
	var length := bounds.size.z
	if definition != null:
		var placement := definition.placement()
		var scene := visual.get_child(0) if visual.get_child_count() > 0 else visual
		for e in definition.effects:
			var target := _resolve(scene, e.node) if not e.node.is_empty() else {}
			if not e.node.is_empty() and target.is_empty():
				push_warning("EntityEffects: %s: no node or bone '%s' for %s" % [model_name, e.node, e.describe()])
			var dir := (placement.basis * e.direction).normalized() if e.direction != Vector3.ZERO \
					else _default_dir(e.kind)
			_add_point(e.kind, target, placement * e.position, dir, e.size, e.offset)
	# Defaults for the kinds the descriptor does not place
	var tail := Vector3(bounds.get_center().x, bounds.get_center().y, bounds.end.z)
	var centre := bounds.get_center()
	if not _points.has("exhaust") and (_is_aircraft or _is_munition):
		var r := clampf(length * (0.03 if _is_aircraft else 0.05), 0.08, 0.8)
		_add_point("exhaust", {}, tail, _default_dir("exhaust"), r, 0.0)
	if not _points.has("smoke_small"):
		_add_point("smoke_small", {}, centre, Vector3.UP, 0.0, 0.0)
	if not _points.has("smoke_large"):
		_add_point("smoke_large", {}, centre, Vector3.UP, 0.0, 0.0)
	if not _points.has("fire"):
		_add_point("fire", {}, centre, Vector3.UP, clampf(maxf(bounds.size.x, bounds.size.z) * 0.25, 1.0, 6.0), 0.0)
	if not _points.has("wake") and _is_ship:
		# the hull at the waterline: about a sixth as wide as long (the visual's bounds include flight decks, sponsons)
		_add_point("wake", {}, Vector3(centre.x, 0.0, centre.z), _default_dir("wake"),
				minf(bounds.size.x, length / 6.0), 0.0)
	if not _points.has("dust") and _is_ground:
		_add_point("dust", {}, Vector3(centre.x, bounds.position.y, bounds.end.z), Vector3.UP,
				clampf(bounds.size.x, 1.5, 6.0), 0.0)
	_bottom = bounds.position.y
	if not _points.has("wheel_spray") and (_is_ground or _is_aircraft):
		if _is_ground and definition != null and _points.has("dust"):
			for p in _points["dust"].duplicate():
				_add_point("wheel_spray", p.target, p.base, p.dir, p.size, p.offset)
		else: # an aircraft's main wheels stand a third of its width apart, a little behind the middle
			var width := clampf(bounds.size.x * (0.9 if _is_ground else 0.18), 1.2, 8.0)
			_add_point("wheel_spray", {}, Vector3(centre.x, bounds.position.y + 0.2,
					bounds.end.z - 0.3 if _is_ground else centre.z + length * 0.08), Vector3.UP, width, 0.0)


func _add_point(kind: String, target: Dictionary, base: Vector3, dir: Vector3, size: float, offset: float) -> Node3D:
	var anchor := Node3D.new()
	anchor.name = "%s_%d" % [kind, _points.get(kind, []).size()]
	anchor.basis = _looking(dir)
	add_child(anchor)
	var p := {"anchor": anchor, "target": target, "base": base, "dir": dir, "size": size, "offset": offset}
	if not _points.has(kind):
		_points[kind] = []
	_points[kind].append(p)
	if not target.is_empty():
		_moving_points.append(p)
	_place(p)
	return anchor


func _default_dir(kind: String) -> Vector3:
	if kind == "wake":
		return Vector3(0, 0, -1) # forward: the wake's anchor looks ahead
	return Vector3(0, 0, 1) if kind in ["exhaust", "contrail"] else Vector3.UP # body frame: +Z is aft


static func _looking(dir: Vector3) -> Basis:
	if dir.length() < 1e-4:
		return Basis.IDENTITY
	var up := Vector3.UP if absf(dir.normalized().dot(Vector3.UP)) < 0.95 else Vector3.BACK
	return Basis.looking_at(dir, up)


## A node or skeleton bone by name under `scene` (as ArticulationDriver resolves them).
static func _resolve(scene: Node, target_name: String) -> Dictionary:
	for skeleton in scene.find_children("*", "Skeleton3D", true, false):
		var bone: int = skeleton.find_bone(target_name)
		if bone >= 0:
			return {"skeleton": skeleton, "bone": bone}
	var node := scene.find_child(target_name, true, false) as Node3D
	return {"node": node} if node != null else {}


## Moves a point's anchor to its node or bone (they may be animated) plus the offset along its direction.
func _place(p: Dictionary) -> void:
	var anchor: Node3D = p.anchor
	var target: Dictionary = p.target
	var position_body: Vector3 = p.base
	if target.has("skeleton") and is_instance_valid(target.skeleton):
		var skeleton: Skeleton3D = target.skeleton
		position_body = _to_body(skeleton, skeleton.get_bone_global_pose(target.bone).origin)
	elif target.has("node") and is_instance_valid(target.node):
		position_body = _to_body(target.node, Vector3.ZERO)
	anchor.position = position_body + (p.dir as Vector3) * float(p.offset)


## A point in `node`'s frame into this node's frame (the entity body frame), from the local transforms (works
## before the entity is placed).
func _to_body(node: Node3D, point: Vector3) -> Vector3:
	var xform := Transform3D.IDENTITY
	var n: Node = node
	while n != null and n != _entity and n is Node3D:
		xform = (n as Node3D).transform * xform
		n = n.get_parent()
	return xform * point


# ------------------------------------------------------------------------------------------- effects

func _build_effects() -> void:
	var s := scale_factor
	for p in _points.get("exhaust", []):
		var fx := ExhaustEffect.new()
		fx.name = "Exhaust"
		fx.flicker_seed = IrisFx.random([_entity.sen_object.id, _exhausts.size()]).randf() * 100.0
		fx.rocket = _is_munition
		var r: float = (p.size if p.size > 0.0 else 0.45) * s
		fx.radius = r
		fx.length = r * (16.0 if _is_munition else 13.0)
		if _is_munition:
			fx.luminance = 1.0e6
			fx.luminous_intensity = 150000.0
		(p.anchor as Node3D).add_child(fx)
		_exhausts.append(fx)
	var contrail_points: Array = _points.get("contrail", _points.get("exhaust", []))
	for p in contrail_points:
		# The water of the exhaust freezes a moment behind the engine
		_trail("contrail", p.anchor, {
			"piece": 14.0, "max_puffs": 2048, "lifetime": 45.0, "start_size": 1.6 * s, "end_size": 26.0 * s, "appears": 0.16,
			"opacity": 0.72, "color": Color(0.97, 0.98, 1.0), "rise": 0.0, "infrared": SmokeTrail.ICE}, true)
	for p in _points.get("exhaust", []):
		if _is_munition:
			_trail("motor", p.anchor, {
				"piece": 9.0, "max_puffs": 3072, "lifetime": 20.0, "start_size": 1.1 * s, "end_size": 15.0 * s, "opacity": 0.93,
				"color": Color(0.92, 0.92, 0.92), "heat_time": 0.04, "fire_luminance": 1.5e6,
				"fire_brightness_range": Vector2(2.0, 6.0), "rise": 0.3, "infrared": Vector4(0.3, 0.45, 500.0, 0.3)}, true)
		_trail("engine_smoke", p.anchor, {
			"spacing": 5.0, "rate": 10.0, "piece": 6.0, "max_puffs": 2048, "lifetime": 16.0, "start_size": 1.0 * s,
			"end_size": 12.0 * s, "opacity": 0.6, "color": Color(0.28, 0.27, 0.26), "rise": 0.5,
			"infrared": Vector4(0.08, 0.22, 200.0, 0.4)}, _is_aircraft or _is_munition)
	for p in _points.get("smoke_small", []):
		var w: float = p.size if p.size > 0.0 else 1.0
		_trail("smoke_small", p.anchor, {
			"spacing": 6.0, "rate": 1.2, "max_puffs": 256, "lifetime": 35.0, "start_size": 3.0 * w * s,
			"end_size": 35.0 * w * s, "opacity": 0.35, "color": Color(0.33, 0.32, 0.3), "rise": 3.0,
			"scatter": 1.0 * w * s})
		if _is_aircraft: # also while it flies
			_trail("smoke_small_flying", p.anchor, {
				"piece": 8.0, "max_puffs": 1024, "lifetime": 20.0, "start_size": 1.5 * w * s, "end_size": 16.0 * w * s,
				"opacity": 0.55, "color": Color(0.33, 0.32, 0.3), "rise": 1.0}, true)
	for p in _points.get("smoke_large", []):
		var w: float = p.size if p.size > 0.0 else 1.0
		# A column that widens as it rises: few big puffs, each translucent (they pile up)
		_trail("smoke_large", p.anchor, {
			"spacing": 8.0, "rate": 1.6, "max_puffs": 512, "lifetime": 60.0, "start_size": 6.0 * w * s,
			"end_size": 90.0 * w * s, "opacity": 0.42, "color": Color(0.16, 0.15, 0.14), "rise": 5.0, "infrared": Vector4(0.12, 0.3, 150.0, 3.0),
			"scatter": 2.5 * w * s})
		if _is_aircraft:
			_trail("smoke_large_flying", p.anchor, {
				"piece": 10.0, "max_puffs": 1024, "lifetime": 30.0, "start_size": 3.0 * w * s, "end_size": 32.0 * w * s,
				"opacity": 0.93, "color": Color(0.13, 0.12, 0.115), "rise": 1.5}, true)
	for p in _points.get("fire", []):
		var w: float = p.size if p.size > 0.0 else 2.0
		_trail("fire", p.anchor, {
			"spacing": 2.0, "rate": 28.0, "max_puffs": 256, "lifetime": 1.6, "start_size": 1.6 * w * s,
			"end_size": 0.9 * w * s, "opacity": 0.9, "color": Color(0.12, 0.1, 0.09), "heat_time": 0.8,
			"fire_luminance": 1.0e6, "fire_brightness_range": Vector2(1.5, 4.0), "fire_color": Color(1.0, 0.42, 0.08),
			"rise": 4.0, "scatter": 0.6 * w * s})
		if _is_aircraft:
			_trail("fire_flying", p.anchor, {
				"piece": 3.0, "max_puffs": 256, "lifetime": 0.9, "start_size": 0.9 * w * s, "end_size": 1.5 * w * s, "opacity": 0.9,
				"color": Color(0.12, 0.1, 0.09), "heat_time": 0.3, "fire_luminance": 1.0e6, "fire_brightness_range": Vector2(1.5, 4.0),
				"fire_color": Color(1.0, 0.42, 0.08), "rise": 2.0}, true)
		var light := OmniLight3D.new()
		light.name = "FireLight"
		light.light_color = Color(1.0, 0.55, 0.25)
		light.omni_attenuation = 2.0
		light.shadow_enabled = false
		light.light_cull_mask = ~IrisFx.EFFECT_LAYERS
		light.position = Vector3.UP * w
		light.visible = false
		(p.anchor as Node3D).add_child(light)
		_fire_lights.append(light)
	for p in _points.get("dust", []):
		var w: float = p.size if p.size > 0.0 else 3.0
		_trail("dust", p.anchor, {
			"spacing": 2.5, "rate": 0.0, "max_puffs": 1024, "lifetime": 10.0, "start_size": 0.6 * w * s,
			"end_size": 5.0 * w * s, "opacity": 0.45, "color": Color(0.6, 0.53, 0.42), "rise": 0.4, "infrared": SmokeTrail.DUST,
			"scatter": 0.3 * w})
	for p in _points.get("wheel_spray", []):
		var w: float = p.size if p.size > 0.0 else 2.0
		_trail("wheel_spray", p.anchor, {
			"spacing": 0.8, "rate": 0.0, "max_puffs": 512, "lifetime": 2.4, "start_size": 0.5 * w * s,
			"end_size": 1.9 * w * s, "opacity": 0.4, "color": Color(0.95, 0.97, 1.0), "rise": 0.35, "scatter": 0.3 * w,
			"infrared": SmokeTrail.DROPS})


## The lamps: those of the descriptor (any platform), and on aircraft the usual ones for the kinds it does not place.
func _build_lights() -> void:
	if not lights_enabled or not _entity.is_sen_class("rpr.Platform"):
		return
	var visual := _entity.visual
	var model_name: String = visual.get_meta(&"iris_model", "") if visual != null else ""
	var definition: IrisModelDefinition = IrisModelRegistry.shared().get_definition(model_name) if not model_name.is_empty() else null
	var lights := AircraftLights.new()
	lights.setup(_entity.sen_object.id, light_brightness)
	var placed := {}
	if definition != null:
		var placement := definition.placement()
		var scene := visual.get_child(0) if visual.get_child_count() > 0 else visual
		for l in definition.lights:
			var target := _resolve(scene, l.node) if not l.node.is_empty() else {}
			if not l.node.is_empty() and target.is_empty():
				push_warning("EntityEffects: %s: no node or bone '%s' for %s" % [model_name, l.node, l.describe()])
			var dir: Vector3 = (placement.basis * l.direction).normalized() if l.direction != Vector3.ZERO \
					else AircraftLights.KINDS[l.kind].direction
			lights.add_lamp(_add_point("light", target, placement * l.position, dir, 0.0, l.offset), l.kind, l.color, l.intensity,
					not target.is_empty())
			placed[l.kind] = true
	if _is_aircraft and visual != null:
		var places: Dictionary = visual.get_meta(&"iris_light_places", {})
		if places.is_empty():
			places = AircraftLights.places_of_bounds(EntityVisuals.bounds(visual, Transform3D.IDENTITY))
		# DIS category of a platform in the air: 1 fighter, 2 attack
		var parts := _entity.dis_code.split(":")
		var strobes := not (parts.size() > 3 and parts[3] in ["1", "2"])
		for lamp in AircraftLights.default_lamps(places, placed, strobes):
			lights.add_lamp(_add_point("light", {}, lamp[1], lamp[2], 0.0, 0.0), lamp[0])
	if lights.get_lamps().is_empty():
		lights.free()
		return
	_lights = lights
	add_child(lights)


## The vapour of an aircraft with wings, at the `vortex` points of its descriptor or at the wing tips.
func _build_vapour() -> void:
	var visual := _entity.visual
	if not _is_aircraft or visual == null or not AircraftVapour.has_wings(_entity.dis_code) or vapour <= 0.0 and shock_waves <= 0.0:
		return
	var shape: Dictionary = visual.get_meta(WingShape.META, {})
	if shape.is_empty():
		if visual.has_meta(&"iris_model"):
			return # a model without wings
		shape = WingShape.shape_of_bounds(EntityVisuals.bounds(visual, Transform3D.IDENTITY))
	_vapour = AircraftVapour.new()
	_vapour.setup(_entity, shape)
	_vapour.strength = vapour
	_vapour.shocks = shock_waves
	add_child(_vapour)
	if not _points.has("vortex"):
		for tip in [shape.left, shape.right]:
			_add_point("vortex", {}, tip, _default_dir("contrail"), 0.0, 0.0)
	for p in _points["vortex"]:
		_vapour.add_thread(p.anchor, p.size, scale_factor)


func _switch_lights() -> void:
	if _lights == null:
		return
	var on := {}
	for attribute in AircraftLights.ATTRIBUTES:
		on[attribute] = bool(_prop(attribute, false))
	_lights.switch(on)


## The wake on the sea follows the `wake` point (a ship's), sized by its size (beam) and the visual's length.
func _update_wake() -> void:
	var points: Array = _points.get("wake", [])
	var ocean := _ocean()
	if points.is_empty() or ocean == null:
		return
	var p: Dictionary = points[0]
	var visual := _entity.visual
	var bounds := EntityVisuals.bounds(visual, Transform3D.IDENTITY) if visual != null else AABB()
	var length := maxf(bounds.size.z, 1.0)
	var beam: float = p.size if p.size > 0.0 else length / 6.0
	if _wake_id < 0:
		_wake_id = ocean.add_wake(p.anchor, length, beam, wake_strength)
	else:
		ocean.set_wake_source(_wake_id, p.anchor, length, beam, wake_strength)


func _ocean() -> Node:
	if not is_inside_tree():
		return null
	var ocean := get_tree().get_first_node_in_group(&"ocean")
	return ocean if ocean != null and ocean.has_method(&"add_wake") else null


## `tube`: one piece of smoke without gaps, for what flies fast; else puffs.
func _trail(role: String, anchor: Node3D, look: Dictionary, tube := false) -> SmokeTrail:
	var trail: SmokeTrail = SmokeTube.new() if tube else SmokeTrail.new()
	trail.name = "Trail_" + role
	trail.rng = IrisFx.random([_entity.sen_object.id, role, _trails.get(role, []).size()])
	for key in look:
		trail.set(key, look[key])
	trail.emitting = false
	trail.source = anchor
	anchor.add_child(trail)
	if not _trails.has(role):
		_trails[role] = []
	_trails[role].append(trail)
	return trail


## Switches the effects from the attributes (and, for contrails and dust, altitude and motion).
func _refresh() -> void:
	if _entity == null:
		return
	var afterburner := bool(_prop(&"afterburnerOn", false))
	var trailing := int(_prop(&"trailingEffectsCode", 0))
	var smoke_plume := bool(_prop(&"smokePlumePresent", false))
	var flames := bool(_prop(&"flamesPresent", false))
	var engine_smoke := bool(_prop(&"engineSmokeOn", false))
	# A person who is hurt or dead does not burn
	var damage := int(_prop(&"damageState", 0)) if not _entity.is_sen_class("rpr.Lifeform") else 0
	var motor := _is_munition and (munition_motor and _guided or trailing > 0 or afterburner)
	var contrail := false
	if _is_aircraft:
		match trail_mode:
			TrailMode.PUBLISHED: contrail = trailing > 0
			TrailMode.HIGH_ALTITUDE: contrail = trailing > 0 or _altitude > contrail_altitude
			TrailMode.ALWAYS: contrail = true
	var dust := _is_ground and trailing > 0
	var destroyed := damage == SenRprEnumerationsV20.DamageStatusEnum32.destroyed
	_state = {
		"afterburner": afterburner and not _is_munition,
		"motor": motor,
		"contrail": contrail,
		"dust": dust,
		"engine_smoke": engine_smoke,
		"smoke_small": damage == SenRprEnumerationsV20.DamageStatusEnum32.slightDamage and not smoke_plume,
		"smoke_large": smoke_plume or damage >= SenRprEnumerationsV20.DamageStatusEnum32.moderateDamage,
		"fire": flames or destroyed,
		"wheel_spray": _state.get("wheel_spray", false),
	}
	for e in _exhausts:
		e.on = _state.afterburner or _state.motor
	var trail_size: float = [1.0, 1.0, 1.5, 2.2][clampi(trailing, 0, 3)]
	for role in _trails:
		for trail in _trails[role]:
			trail.emitting = _is_on(role)
			if role == "contrail" or role == "dust":
				var base: float = trail.get_meta(&"base_end", trail.end_size)
				trail.set_meta(&"base_end", base)
				trail.end_size = base * trail_size
				trail.apply_look()
	for l in _fire_lights:
		l.visible = _state.fire


## Whether a trail smokes now. A damaged aircraft leaves a trail while it flies (`_flying`), and a column where it stands or lies.
func _is_on(role: String) -> bool:
	if _is_aircraft and (role.ends_with("_flying") or _trails.has(role + "_flying")):
		return _state.get(role.trim_suffix("_flying"), false) and role.ends_with("_flying") == _flying
	return _state.get(role, false)


func _look_whether_flying() -> void:
	var flying := (_entity.last_update().velocity as Vector3).length() > (20.0 if _flying else 30.0)
	if flying != _flying:
		_flying = flying
		_refresh()


func _process(delta: float) -> void:
	if _entity == null:
		return
	if _is_aircraft:
		_look_whether_flying()
	for p in _moving_points:
		_place(p)
	if _lights != null:
		_lights.update(delta)
	if _vapour != null:
		_vapour.update(delta)
	if _state.get("fire", false) and not _fire_lights.is_empty():
		var exposure := IrisFx.exposure(get_tree())
		var t := fmod(IrisTime.now(), IrisTime.ROLLOVER)
		for i in _fire_lights.size():
			var flicker := 0.75 + 0.25 * sin(t * 13.0 + i) * sin(t * 7.3 + i * 2.0)
			var energy := minf(40000.0 * scale_factor * exposure, 300.0) * flicker
			_fire_lights[i].light_energy = energy
			_fire_lights[i].omni_range = clampf(sqrt(energy / 0.002), 5.0, 600.0)
	if _trails.has("wheel_spray"):
		_spray_wait -= delta
		if _spray_wait <= 0.0:
			_spray_wait = SPRAY_SECONDS
			_look_for_spray()
	# Altitude for high-altitude contrails, twice a second
	if _is_aircraft and trail_mode == TrailMode.HIGH_ALTITUDE and _entity.has_spatial:
		_altitude_age += delta
		if _altitude_age > 0.5:
			_altitude_age = 0.0
			var was := _altitude > contrail_altitude
			_altitude = _entity.get_lla()[2]
			if was != (_altitude > contrail_altitude):
				_refresh()


## Wheels that run fast through water leave a mist behind them.
func _look_for_spray() -> void:
	var at := _entity.ecef
	var now := IrisFx.now()
	var speed := 0.0
	if _spray_last.size() == 3 and at.size() == 3 and now > _spray_at:
		speed = Vector3(at[0] - _spray_last[0], at[1] - _spray_last[1], at[2] - _spray_last[2]).length() / (now - _spray_at)
	_spray_last = at.duplicate()
	_spray_at = now
	var share := 0.0
	if speed > SPRAY_FROM and speed < 150.0 and _entity.has_spatial:
		var weather := IrisNodes.find(get_tree(), &"GroundWeather") as GroundWeather
		if weather != null and weather.enabled and not weather.is_dry():
			var lla := _entity.get_lla()
			var lies := weather.ground_at(lla[0], lla[1], lla[2])
			if lies.z < 0.01: # snow is not water
				share = clampf(smoothstep(0.25, 0.8, lies.x) * 0.6 + lies.y * 0.6, 0.0, 1.0) * smoothstep(SPRAY_FROM, SPRAY_FULL, speed)
	if share > 0.02 and _is_aircraft and not _on_wheels():
		share = 0.0
	var on := share > 0.02
	_state["wheel_spray"] = on
	for trail in _trails["wheel_spray"]:
		trail.emitting = on
		if on:
			trail.opacity = 0.5 * share
			trail.apply_look()


## Whether the lowest point of an aircraft is on the ground (or nearly).
func _on_wheels() -> bool:
	var service := IrisNodes.hat_hot(get_tree())
	if service == null:
		return false
	var at := _entity.ecef
	var up := IrisFx.up_ecef(at)
	const ABOVE := 3.0
	var from := PackedFloat64Array([at[0] + up.x * ABOVE, at[1] + up.y * ABOVE, at[2] + up.z * ABOVE])
	var hit := service.cast_ray(from, PackedFloat64Array([-up.x, -up.y, -up.z]), 0.0, 60.0)
	return not hit.is_empty() and float(hit.range) - ABOVE + _bottom < 0.7
