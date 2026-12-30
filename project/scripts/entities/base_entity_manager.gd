class_name BaseEntityManager
extends Node3D
## Places every RPR BaseEntity published on a Sen bus on the georeferenced globe.
##
## Works at the BaseEntity level of the RPR hierarchy: anything the generated
## SenFomTypeRegistry wraps as a SenRprBaseV20.BaseEntity (aircraft, ground vehicles, surface
## vessels, humans, expendables...) gets a SenEntity node, positioned from BaseEntity.spatial.
## Subclasses only change how an entity looks: the most specific class of the entity's lineage
## found in `class_scenes` (or `class_cube_sizes` / `class_colors` for the default cube) wins,
## so "rpr.Platform" covers aircraft and ground vehicles unless they have their own entry.
##
## Positions are kept as ECEF doubles and turned into engine coordinates every frame once the
## floating origin has moved and before the cameras are placed (GeoViews calls place_on_origin(),
## so a GeoViewCamera attached to an entity sees this frame's position, not last frame's: no lag
## and no jitter in its view; without GeoViews, at process priority 60). Between updates each entity
## is dead-reckoned with the algorithm its RPR spatial names (static, FPW, RVW, FVB...) and
## smoothed, with SenDeadReckoner (a GDScript port of Sen's sen::util::DeadReckoner).
##
## Signals let other scripts react per class (e.g. a ground-vehicle effect, an aircraft HUD).
##
## Effects: each physical entity gets an EntityEffects (afterburner, contrail, motor smoke, dust, smoke column, fire,
## switched by its RPR attributes), and each MunitionDetonation event of a base.MunitionEventSource object the
## query delivers is shown as an explosion (DetonationEffect) where it went off.

signal entity_added(entity: SenEntity)
signal entity_removed(entity: SenEntity)
## The entity looks different: its model has loaded and replaces the cube, say.
signal entity_visual_changed(entity: SenEntity)
## A detonation was shown: ECEF of the explosion, fireball radius (m), DetonationEffect.Kind.
signal detonation_shown(ecef: PackedFloat64Array, size: float, kind: int)

const REGISTRY := preload("res://sen_types/fom/sen_type_registry.gd")

## Sen bus to read entities from (when `query` is empty). Changing it at run time re-subscribes.
@export var bus := "ig.result":
	set(value):
		if value != bus:
			bus = value
			if is_node_ready():
				reopen()
## Sen query that selects the objects shown, e.g. "SELECT * FROM ig.result"; empty = every object on
## `bus`. Changing it at run time (the debug panel's Entities page) re-subscribes: the entities of the
## old query go away and those of the new one appear.
@export var query := "":
	set(value):
		value = value.strip_edges()
		if value != query:
			query = value
			if is_node_ready():
				reopen()
@export var georeference: CesiumGeoreference
## Only entities whose lineage contains one of these classes (empty = every BaseEntity).
@export var include_classes := PackedStringArray()
## Entity models (iris.EntityMapping: DIS entity type -> model name, e.g. "1:2:225:1:9:1:1" -> "f18"), normally
## set by IrisSenControl from entity_mappings.yaml. An entity's model is the one of its exact DIS code, else the one
## of the code with its trailing fields zeroed (extra, then specific, subcategory, category).
@export var entity_models: Dictionary[String, String] = {}

@export_group("Visuals")
## External models (glTF + model.yaml from the models folder, see IrisModelRegistry); null = the configuration's
## (IrisModelRegistry.shared()). An external model of the entity's name wins over `model_scenes`: while it loads,
## the entity shows its built-in visual, swapped when the model is ready.
var model_registry: IrisModelRegistry
## Scene instanced as the visual of an entity, by model (see `entity_models`); it wins over `class_scenes`.
@export var model_scenes: Dictionary[String, PackedScene] = {
	"flare": preload("res://scripts/entities/effects/flare.tscn"),
}
## Scene instanced as the visual of an entity, by qualified class (e.g. "rpr.Aircraft").
## Its local frame is the body frame in Godot axes: -Z forward, +X right, +Y up.
## A visual with a `release(keeper: Node)` method outlives its entity: it is moved under this
## node when the entity is removed and frees itself (e.g. a flare's smoke trail fading).
@export var class_scenes: Dictionary[String, PackedScene] = {
	"rpr.Expendables": preload("res://scripts/entities/effects/flare.tscn"),
}
## Models of the entities whose DIS type is not mapped, by class: one of the names (models or sets of them, see
## IrisModelRegistry), chosen from the entity's name. The most specific class wins.
@export var default_models: Dictionary[String, PackedStringArray] = {
	"rpr.Lifeform": ["people"],
	"rpr.NonHuman": [],
}
## What an entity does by itself, by class: a script that extends EntityBehaviour, placed with the entity every frame.
## The most specific class wins.
@export var class_behaviours: Dictionary[String, Script] = {
	"rpr.Lifeform": preload("res://scripts/entities/people/person_driver.gd"),
	"rpr.NonHuman": null,
	"rpr.GroundVehicle": preload("res://scripts/entities/vehicles/ground_vehicle_driver.gd"),
}
## Edge of the default cube, metres, by class; `default_cube_size` otherwise.
@export var class_cube_sizes: Dictionary[String, float] = {
	"rpr.Aircraft": 40.0,
	"rpr.GroundVehicle": 10.0,
	"rpr.SurfaceVessel": 30.0,
	"rpr.Lifeform": 2.0,
	"rpr.Expendables": 2.0,
	"rpr.Munition": 1.0,
}
@export var class_colors: Dictionary[String, Color] = {
	"rpr.Aircraft": Color(1.0, 0.35, 0.1),
	"rpr.GroundVehicle": Color(0.2, 0.8, 0.2),
	"rpr.SurfaceVessel": Color(0.2, 0.5, 1.0),
	"rpr.Lifeform": Color(1.0, 0.9, 0.2),
	"rpr.Expendables": Color(0.85, 0.85, 0.85),
	"rpr.Munition": Color(0.85, 0.85, 0.8),
}
@export var default_cube_size := 8.0
@export var default_color := Color(0.7, 0.4, 0.9)
## Show a label (marking or name) above each entity, readable from far away.
@export var show_labels := true
## Classes whose entities get no label (e.g. dozens of chaff objects).
@export var unlabelled_classes := PackedStringArray(["rpr.Expendables", "rpr.Munition"])
## Labels fade out beyond this distance from the camera (metres; 0 = always shown).
@export var label_max_distance := 20000.0
## Labels are hidden by what is in front of them (terrain, buildings, other models, clouds). Off: always on top.
@export var labels_occluded := true

@export_group("Effects")
## Built-in effects on entities (afterburner, contrails, motor smoke, dust, smoke columns, fire: EntityEffects).
@export var effects_enabled := true:
	set(value):
		effects_enabled = value
		_apply_effects()
## Aircraft contrails: Off, Published (trailingEffectsCode), High Altitude (published, or above
## `contrail_altitude`), Always.
@export var trail_mode := EntityEffects.TrailMode.HIGH_ALTITUDE:
	set(value):
		trail_mode = value
		_apply_effects()
## Ellipsoid height above which aircraft leave contrails in High Altitude mode, metres.
@export_range(0.0, 15000.0, 100.0) var contrail_altitude := 7500.0:
	set(value):
		contrail_altitude = value
		_apply_effects()
## Guided munitions (missiles) burn their motor, with a smoke trail, while they fly.
@export var munition_motor := true:
	set(value):
		munition_motor = value
		_apply_effects()
## Size of the entity effects (flames, trails, smoke).
@export_range(0.25, 4.0, 0.05) var effects_scale := 1.0:
	set(value):
		effects_scale = value
		_apply_effects()
## The lamps of aircraft: navigation, anti-collision, formation and landing lights (AircraftLights).
@export var lights_enabled := true:
	set(value):
		lights_enabled = value
		_apply_effects()
## Brightness of the lamps, 1: as real ones.
@export_range(0.1, 10.0, 0.1) var light_brightness := 1.0:
	set(value):
		light_brightness = value
		_apply_effects()
## MunitionDetonation events (base.MunitionEventSource objects) shown as explosions.
@export var detonations_enabled := true
## Size of the explosions.
@export_range(0.25, 4.0, 0.05) var detonation_scale := 1.0

@export_group("People")
## People stand on the ground that is drawn (each foot, near the camera) when it is within 1.6 m of where the host has them.
@export var people_follow_ground := true

@export_group("Vehicles")
## Ground vehicles stand on the ground that is drawn (each wheel, near the camera) when it is within 2.5 m of where the host has them.
@export var vehicles_follow_ground := true
## How much a vehicle dives, squats and leans on its springs; 0: not at all.
@export_range(0.0, 3.0, 0.05) var vehicle_body_movement := 1.0
## Brake lamps are lit while a vehicle slows down, also when the host does not say so (brakeLightsOn).
@export var vehicle_brake_lamps := true
## So many vehicles near the camera light the street with their beams; the others only show their lamps.
@export_range(0, 64) var vehicle_light_sources := 16
## And so many of these throw shadows.
@export_range(0, 16) var vehicle_light_shadows := 3

@export_group("Dead reckoning")
## Smooth position and orientation between updates (Sen DrConfig.smoothing).
@export var smoothing := true
## Seconds for the smoothed position to converge on the updates (Sen default 0.5).
@export var position_convergence_time := 0.5
@export var position_damping := 1.0
## Seconds for the smoothed orientation to converge (Sen default 0.05).
@export var orientation_convergence_time := 0.05
@export var orientation_damping := 20.0
## The same when the updates carry no angular velocity (static, FPW, FVW spatials): their
## orientation only changes at each update, so it is spread over about the update interval.
@export var unrated_orientation_convergence_time := 0.5
@export var unrated_orientation_damping := 2.0
## No smoothing past these gaps: the entity jumps (Sen defaults 1 s, 100 km).
@export var max_delta_time := 1.0
@export var max_distance := 100000.0
## Longest step of the smoothed solution, seconds (Sen default 0.02).
@export var smoothing_interval := 0.02

@export_group("Camera")
## Camera moved next to an entity by focus().
@export var focus_camera: GeoCamera
## Classes the camera keys cycle through (focus candidates, see get_focus_candidates(); empty = all). The orbit
## camera (EntityOrbitCamera, F) uses them.
@export var focus_classes := PackedStringArray(["rpr.Platform"])
@export var verbose := true

var _subscription: SenSubscription
var _open_query := ""
var _untyped := {} # SenObject id -> name, objects whose class this process does not know
var _entities := {} # SenObject id -> SenEntity
var _by_name := {} # name asked for -> SenEntity or null (find_entity)
var _labels_on := true # IrisConfig's debug mode
var _materials := {} # Color -> StandardMaterial3D
var _placed_frame := -1
var _advanced_frame := -1
var _external := false
var _event_sources := {} # SenObject id -> base.MunitionEventSource proxy
var _hat_hot: HatHotService
var _behaving := 0 # entities with a behaviour
var _following := false # the situations come from the main computer (follow())
var _given_ids := PackedInt64Array()
var _given_values := PackedFloat64Array()
var _given_motions := PackedFloat32Array()


func _init() -> void:
	process_priority = 60


func _ready() -> void:
	add_to_group(GeoViews.PLACERS)
	var light := EntityLight.new()
	light.name = "EntityLight"
	add_child(light)
	IrisDebug.watch(self, _set_labels_on)
	if model_registry == null:
		model_registry = IrisModelRegistry.shared()
	model_registry.model_loaded.connect(_on_model_loaded)
	if georeference == null:
		var found := get_tree().root.find_children("*", "CesiumGeoreference", true, false)
		if not found.is_empty():
			georeference = found[0]
	# At the end of the frame: IrisSenControl, which comes later in the scene, may take over (set_external_feed). A query that
	# is closed right after it was opened can leave its session of Sen without a connection for good (Sen 0.7.2)
	_open_first.call_deferred()


func _open_first() -> void:
	if is_inside_tree() and _subscription == null:
		reopen()


func _exit_tree() -> void:
	_close()


## The query in use: `query`, or every object on `bus` (with an external feed, the queries of IrisControl).
func get_effective_query() -> String:
	if _external:
		var control := get_tree().root.find_child("IrisSenControl", true, false) if is_inside_tree() else null
		return "IrisControl: " + "; ".join(control.get_queries()) if control != null else "external"
	return query if not query.is_empty() else "SELECT * FROM %s" % bus


## Stops subscribing on its own: the objects come from add_object() / remove_object() (IrisSenControl routes the
## objects of its queries here). Drops the entities of the own subscription.
func set_external_feed(on: bool) -> void:
	if on == _external:
		return
	_close()
	_external = on
	if not on and is_node_ready():
		reopen()


func is_external_feed() -> bool:
	return _external


## An object from an external feed (ignored unless it is a BaseEntity).
func add_object(obj: SenObject) -> void:
	_on_object_added(obj)


func remove_object(obj: SenObject) -> void:
	_on_object_removed(obj)


## Applies the dead-reckoning settings to every entity shown (after changing them).
func apply_dead_reckoning() -> void:
	for id in _entities:
		_configure((_entities[id] as SenEntity).reckoner)


## The model of a DIS entity type ("kind:domain:country:category:subcategory:specific:extra"), "" if not mapped. A type of a country
## that has no mapping of its own takes the one of country 0 (other): civilian vehicles, people.
func model_for_dis(code: String) -> String:
	var model := _model_for_code(code)
	if model.is_empty():
		var parts := code.split(":")
		if parts.size() == 7 and parts[2] != "0":
			parts[2] = "0"
			model = _model_for_code(":".join(parts))
	return model


func _model_for_code(code: String) -> String:
	if entity_models.has(code):
		return entity_models[code]
	var parts := code.split(":")
	for i in range(parts.size() - 1, 2, -1):
		if parts[i] == "0":
			continue
		parts[i] = "0"
		var generic := ":".join(parts)
		if entity_models.has(generic):
			return entity_models[generic]
	return ""


## DIS code of an RPR entity type struct (EntityTypeStruct).
static func dis_code(entity_type: Variant) -> String:
	if not entity_type is Dictionary:
		return ""
	var t: Dictionary = entity_type
	var fields := ["entityKind", "domain", "countryCode", "category", "subcategory", "specific", "extra"]
	var out := PackedStringArray()
	for f in fields:
		out.append(str(int(t.get(f, 0))))
	return ":".join(out)


## Names of the objects the query delivers whose class this process does not know (they arrive as
## hla.ObjectRoot and are not shown): a sign the Sen types (FOM) are missing or named differently.
func get_untyped_objects() -> PackedStringArray:
	return PackedStringArray(_untyped.values())


## Drops the current subscription and its entities and opens `get_effective_query()`.
func reopen() -> void:
	if _external:
		return
	_close()
	var sen := get_node_or_null(^"/root/Sen") as SenClient
	if sen == null:
		push_error("BaseEntityManager: no Sen autoload (enable the Godot Sen plugin)")
		return
	_open_query = get_effective_query()
	if verbose:
		print("[BaseEntityManager] query: %s" % _open_query)
	_subscription = sen.open(_open_query)
	_subscription.object_added.connect(_on_object_added)
	_subscription.object_removed.connect(_on_object_removed)
	_subscription.error.connect(func(message): push_error("BaseEntityManager: %s (%s)" % [message, _open_query]))
	for obj in _subscription.get_objects():
		_on_object_added(obj)


func _close() -> void:
	if _subscription != null:
		_subscription.object_added.disconnect(_on_object_added)
		_subscription.object_removed.disconnect(_on_object_removed)
		if _subscription.is_open():
			_subscription.close()
	_subscription = null
	_untyped.clear()
	for id in _event_sources.keys():
		_remove_event_source(id)
	for id in _entities.keys():
		_on_object_removed((_entities[id] as SenEntity).sen_object)


## Every entity shown, optionally only those of (or derived from) `qualified_class`.
func get_entities(qualified_class := "") -> Array[SenEntity]:
	var result: Array[SenEntity] = []
	for id in _entities:
		var entity: SenEntity = _entities[id]
		if qualified_class.is_empty() or entity.is_sen_class(qualified_class):
			result.append(entity)
	return result


## The entity whose Sen object is called `entity_name`, else the one with that marking, or null.
func find_entity(entity_name: String) -> SenEntity:
	if entity_name.is_empty():
		return null
	if not _by_name.has(entity_name):
		if _by_name.size() > 4096: # names that a host made up
			_by_name.clear()
		_by_name[entity_name] = _look_for(entity_name)
	return _by_name[entity_name]


func _look_for(entity_name: String) -> SenEntity:
	var by_marking: SenEntity = null
	for id in _entities:
		var entity: SenEntity = _entities[id]
		if entity.sen_object != null \
				and (entity.sen_object.get_name() == entity_name or entity.sen_object.get_local_name() == entity_name):
			return entity
		if by_marking == null and entity.display_name == entity_name:
			by_marking = entity
	return by_marking


## Size of the entity (metres): the longest edge of what it shows, or of its class' cube while that has no meshes.
func get_entity_size(entity: SenEntity) -> float:
	var size := get_entity_bounds(entity).get_longest_axis_size()
	return size if size > 0.1 else _cube_size(entity.lineage)


## The box around the entity's visual, in the entity's frame (empty without meshes).
func get_entity_bounds(entity: SenEntity) -> AABB:
	return _visual_bounds(entity.visual, Transform3D.IDENTITY) if is_instance_valid(entity.visual) else AABB()


## Places the entities now unless that was done this frame: for nodes placed relative to entities
## from GeoViews' placement step (the PLACERS group), whatever their order in it.
func ensure_placed() -> void:
	if _placed_frame != Engine.get_process_frames():
		place_on_origin()


## The entities the camera keys cycle through: placed, of `focus_classes`, sorted by name.
func get_focus_candidates() -> Array[SenEntity]:
	var out: Array[SenEntity] = []
	for entity in get_entities():
		if entity.has_spatial and not entity.is_queued_for_deletion() \
				and (focus_classes.is_empty() or _lineage_matches(entity.lineage, focus_classes)):
			out.append(entity)
	out.sort_custom(func(a, b): return a.display_name.naturalnocasecmp_to(b.display_name) < 0)
	return out


## Takes every entity's dead-reckoned situation for this frame, once per frame (place_on_origin() does it too).
## A camera that follows an entity calls it before moving the floating origin, so it and the entity use the
## same situation: no jitter.
func advance_entities() -> void:
	var frame := Engine.get_process_frames()
	if _advanced_frame == frame:
		return
	_advanced_frame = frame
	IrisProfiler.begin(&"Entities: dead reckoning")
	if _following:
		_show_given()
		IrisProfiler.end()
		return
	var now := IrisTime.steady()
	for id in _entities:
		var entity: SenEntity = _entities[id]
		if entity.has_spatial:
			entity.advance(now)
	IrisProfiler.end()


## The situation of every entity as shown this frame, for other computers that show the same scene: {ids: Sen object ids (the
## same in every process), values: x, y, z, psi, theta, phi of each, motions: EntityBehaviour.shared_motion() of each}.
func get_situations() -> Dictionary:
	var ids := PackedInt64Array()
	var values := PackedFloat64Array()
	ids.resize(_entities.size())
	values.resize(_entities.size() * 6)
	var n := 0
	for id in _entities:
		var entity: SenEntity = _entities[id]
		if not entity.has_spatial:
			continue
		ids[n] = id
		var at := n * 6
		values[at] = entity.ecef[0]
		values[at + 1] = entity.ecef[1]
		values[at + 2] = entity.ecef[2]
		values[at + 3] = entity.orientation.x
		values[at + 4] = entity.orientation.y
		values[at + 5] = entity.orientation.z
		n += 1
	ids.resize(n)
	values.resize(n * 6)
	var out := {"ids": ids, "values": values}
	if _behaving > 0:
		var motions := PackedFloat32Array()
		motions.resize(n)
		for i in n:
			var behaviour := (_entities[ids[i]] as SenEntity).behaviour
			if is_instance_valid(behaviour):
				motions[i] = behaviour.shared_motion()
		out["motions"] = motions
	return out


## Shows the entities where the main computer has them (its get_situations()) instead of dead-reckoning them here; entities it
## does not show are hidden. Its explosions come through spawn_detonation() too.
func follow(situations: Dictionary) -> void:
	_following = true
	_given_ids = situations.ids
	_given_values = situations.values
	_given_motions = situations.get("motions", PackedFloat32Array())


## Back to this computer's own dead reckoning.
func stop_following() -> void:
	if not _following:
		return
	_following = false
	for id in _entities:
		var entity: SenEntity = _entities[id]
		entity.has_spatial = entity.reckoner.has_spatial()
		entity.visible = entity.visible and entity.has_spatial
		if is_instance_valid(entity.behaviour):
			entity.behaviour.follow_motion(NAN)


## Entities of the main computer that this one does not know: it has not found them on Sen.
func count_missing() -> int:
	var n := 0
	for id in _given_ids:
		if not _entities.has(id):
			n += 1
	return n


func is_following() -> bool:
	return _following


func _show_given() -> void:
	for id in _entities:
		(_entities[id] as SenEntity).has_spatial = false
	for i in mini(_given_ids.size(), _given_values.size() / 6):
		var entity: SenEntity = _entities.get(_given_ids[i])
		if entity != null:
			entity.show_situation(_given_values, i * 6)
			if i < _given_motions.size() and is_instance_valid(entity.behaviour):
				entity.behaviour.follow_motion(_given_motions[i])
	for id in _entities:
		var entity: SenEntity = _entities[id]
		if not entity.has_spatial:
			entity.visible = false


## Moves `focus_camera` 400 m behind (south of) the entity, 150 m above it, looking at it.
func focus(entity: SenEntity) -> void:
	if focus_camera == null or entity == null or not entity.has_spatial:
		return
	var lla := entity.get_lla()
	focus_camera.set_lla(lla[0] - 400.0 / 111000.0, lla[1], lla[2] + 150.0)
	focus_camera.set_view(0.0, -20.0)


func _on_object_added(obj: SenObject) -> void:
	if _entities.has(obj.id):
		return
	var proxy = REGISTRY.wrap(obj)
	if proxy is SenBase.MunitionEventSource:
		_add_event_source(obj, proxy)
		return
	if not proxy is SenRprBaseV20.BaseEntity:
		if obj.get_sen_class() == "hla.ObjectRoot" and not _untyped.has(obj.id):
			_untyped[obj.id] = obj.get_name()
			if _untyped.size() == 1:
				push_warning("BaseEntityManager: '%s' arrived as %s: its class is not among this process' Sen types (FOM not loaded, or loaded under another package name), so it is not shown" % [obj.get_name(), obj.get_sen_class()])
		return
	var lineage := PackedStringArray(obj.get_class_lineage())
	if not include_classes.is_empty() and not _lineage_matches(lineage, include_classes):
		return
	var entity := SenEntity.new()
	entity.sen_object = obj
	entity.proxy = proxy
	entity.lineage = lineage
	entity.display_name = _display_name(obj)
	entity.dis_code = dis_code(obj.get_property("entityType")) if obj.has_property("entityType") else ""
	entity.model = _choose_model(entity)
	_configure(entity.reckoner)
	entity.reckoner.stops = entity.is_sen_class("rpr.GroundVehicle")
	entity.name = "%s_%d" % [entity.get_sen_class().get_slice(".", 1), obj.id]
	_set_visual(entity, _create_visual(lineage, entity.model))
	if show_labels and not _lineage_matches(lineage, unlabelled_classes):
		entity.label = _create_label(entity.display_name)
		entity.label.visible = _labels_on
		entity.add_child(entity.label)
		_update_label_height(entity)
	entity.visible = false
	add_child(entity)
	_entities[obj.id] = entity
	_by_name.clear()
	_attach_effects(entity)
	_attach_behaviour(entity)
	entity.set_spatial(obj.get_property("spatial"))
	# BaseEntity.spatial_changed: the same signal for every class of the hierarchy
	proxy.spatial_changed.connect(entity.set_spatial)
	if verbose:
		print("[BaseEntityManager] + %s (%s, id %d%s)" % [entity.display_name, entity.get_sen_class(), obj.id,
			", model " + entity.model if not entity.model.is_empty() else ""])
	entity_added.emit(entity)


func _on_object_removed(obj: SenObject) -> void:
	if _event_sources.has(obj.id):
		_remove_event_source(obj.id)
		return
	var entity: SenEntity = _entities.get(obj.id)
	if entity == null:
		return
	_entities.erase(obj.id)
	_by_name.clear()
	if verbose:
		print("[BaseEntityManager] - %s (%s, id %d)" % [entity.display_name, entity.get_sen_class(), obj.id])
	entity_removed.emit(entity)
	if is_instance_valid(entity.visual) and entity.visual.has_method(&"release"):
		entity.visual.release(self)
	if is_instance_valid(entity.effects):
		entity.effects.release()
	if is_instance_valid(entity.behaviour):
		entity.behaviour.release()
	entity.queue_free()


func _process(_delta: float) -> void:
	# Normally done by GeoViews, after the origin moved and before the cameras
	if _placed_frame != Engine.get_process_frames():
		place_on_origin()


## Places every entity for this frame: dead-reckoned position and orientation, relative to the
## floating origin as it is now. Called by GeoViews (group GeoViews.PLACERS).
func place_on_origin() -> void:
	if georeference == null:
		return
	_placed_frame = Engine.get_process_frames()
	IrisProfiler.begin(&"Entities: placing them")
	var ecef_to_engine := georeference.get_tx_ecef_to_engine().basis
	var ox := georeference.get_ecef_x()
	var oy := georeference.get_ecef_y()
	var oz := georeference.get_ecef_z()
	advance_entities()
	for id in _entities:
		var entity: SenEntity = _entities[id]
		if not entity.has_spatial:
			continue
		# Offset from the origin in double precision, then into the engine frame
		var offset := Vector3(entity.ecef[0] - ox, entity.ecef[1] - oy, entity.ecef[2] - oz)
		var body := entity.body_axes_ecef()
		var basis := (ecef_to_engine * Basis(body[1], -body[2], -body[0])).orthonormalized() # right, up, back
		entity.global_transform = Transform3D(basis, ecef_to_engine * offset)
		if entity.label != null:
			# Local vertical (geocentric: within 0.2 degrees of the geodetic one) into the body frame
			var up := (ecef_to_engine * Vector3(entity.ecef[0], entity.ecef[1], entity.ecef[2])).normalized()
			entity.label.position = basis.transposed() * (up * entity.label_height)
		entity.visible = true
	IrisProfiler.end()
	if _behaving > 0:
		IrisProfiler.begin(&"Entities: behaviour")
		EntityBehaviour.begin_frame(get_viewport().get_camera_3d() if is_inside_tree() else null, IrisTime.steady(), ecef_to_engine)
		GroundHeight.begin_frame(georeference)
		for id in _entities:
			var entity: SenEntity = _entities[id]
			if entity.has_spatial and is_instance_valid(entity.behaviour):
				entity.behaviour.place()
		IrisProfiler.begin(&"Entities: ground under them")
		GroundHeight.answer(self, _find_hat_hot())
		IrisProfiler.end()
		IrisProfiler.end()


func _configure(reckoner: SenDeadReckoner) -> void:
	reckoner.smoothing = smoothing
	reckoner.position_convergence_time = position_convergence_time
	reckoner.position_damping = position_damping
	reckoner.orientation_convergence_time = orientation_convergence_time
	reckoner.orientation_damping = orientation_damping
	reckoner.unrated_orientation_convergence_time = unrated_orientation_convergence_time
	reckoner.unrated_orientation_damping = unrated_orientation_damping
	reckoner.max_delta_time = max_delta_time
	reckoner.max_distance = max_distance
	reckoner.smoothing_interval = smoothing_interval


# ---------------------------------------------------------------------------------------------- effects

## Shows an explosion at an ECEF point: `size` is the fireball radius (m), `kind` a DetonationEffect.Kind.
func spawn_detonation(ecef: PackedFloat64Array, size: float, kind: int = DetonationEffect.Kind.AIR) -> DetonationEffect:
	var fx := DetonationEffect.new()
	fx.name = "Detonation"
	fx.ecef = ecef.duplicate()
	fx.size = size
	fx.kind = kind
	add_child(fx)
	detonation_shown.emit(fx.ecef, size, kind)
	return fx


## Shows a MunitionDetonation (the event's arguments as published): size and kind from the result code and the
## munition type (DetonationEffect.classify), the surface from the terrain under the point when it is loaded.
func show_detonation(location: Variant, result_code: int, munition_type: Variant) -> DetonationEffect:
	var loc: Dictionary = location.to_dict() if location is Object and location.has_method(&"to_dict") \
			else (location if location is Dictionary else {})
	var ecef := PackedFloat64Array([float(loc.get("x", 0.0)), float(loc.get("y", 0.0)), float(loc.get("z", 0.0))])
	if ecef[0] == 0.0 and ecef[1] == 0.0 and ecef[2] == 0.0:
		return null
	var mtype: Dictionary = munition_type.to_dict() if munition_type is Object and munition_type.has_method(&"to_dict") \
			else (munition_type if munition_type is Dictionary else {})
	var hat := INF
	var water := false
	var service := _find_hat_hot()
	if service != null:
		var lla := GeoViewCamera.ecef_to_lla(ecef[0], ecef[1], ecef[2])
		var r := service.query_geodetic(lla[0], lla[1], lla[2])
		if r.valid and r.hat != null:
			hat = float(r.hat)
			water = r.material != null and int(r.material) == HatHotService.MaterialCode.water
	var c := DetonationEffect.classify(result_code, mtype, hat, detonation_scale)
	var kind: int = c.kind
	if kind == DetonationEffect.Kind.GROUND and water:
		kind = DetonationEffect.Kind.WATER
	return spawn_detonation(ecef, c.size, kind)


func _add_event_source(obj: SenObject, proxy) -> void:
	if _event_sources.has(obj.id):
		return
	_event_sources[obj.id] = proxy
	proxy.munitionDetonation.connect(_on_munition_detonation)
	if verbose:
		print("[BaseEntityManager] + munition event source %s" % obj.get_name())


func _remove_event_source(id: int) -> void:
	var proxy = _event_sources.get(id)
	_event_sources.erase(id)
	if proxy != null and proxy.munitionDetonation.is_connected(_on_munition_detonation):
		proxy.munitionDetonation.disconnect(_on_munition_detonation)


func _on_munition_detonation(_parts: Array, location, result_code, _event_id, _firing: String, _velocity, _fuse,
		_munition: String, munition_type, _quantity: int, _rate: int, _relative, _target: String, _warhead) -> void:
	if detonations_enabled and not _following:
		IrisProfiler.begin(&"Entities: detonations")
		show_detonation(location, int(result_code), munition_type)
		IrisProfiler.end()


func _find_hat_hot() -> HatHotService:
	if not is_instance_valid(_hat_hot) and is_inside_tree():
		var found := get_tree().root.find_children("*", "HatHotService", true, false)
		_hat_hot = found[0] if not found.is_empty() else null
	return _hat_hot


## Physical entities get effects (expendables have their own visual: FlareEffect).
func _attach_effects(entity: SenEntity) -> void:
	if not effects_enabled or not entity.is_sen_class("rpr.PhysicalEntity") or entity.is_sen_class("rpr.Expendables"):
		return
	var fx := EntityEffects.new()
	_configure_effects(fx)
	entity.effects = fx
	entity.add_child(fx)
	fx.setup(entity)


## The behaviour of the entity's class (class_behaviours), if it has one.
func _attach_behaviour(entity: SenEntity) -> void:
	var script: Script = _lineage_value(entity.lineage, class_behaviours, null)
	if script == null:
		return
	var behaviour := script.new() as EntityBehaviour
	if behaviour == null:
		push_error("BaseEntityManager: %s is not an EntityBehaviour" % script.resource_path)
		return
	behaviour.name = "Behaviour"
	behaviour.entity = entity
	behaviour.manager = self
	entity.behaviour = behaviour
	entity.add_child(behaviour)
	_behaving += 1
	behaviour.tree_exiting.connect(func(): _behaving -= 1, CONNECT_ONE_SHOT)
	behaviour.start()
	behaviour.visual_changed()


## The model of an entity: the one its DIS type is mapped to, else one of its class' (default_models). Of a set of models, one
## chosen from the entity's name.
func _choose_model(entity: SenEntity) -> String:
	var key := entity.sen_object.get_name()
	var model := model_for_dis(entity.dis_code)
	if model.is_empty():
		model = IrisModelRegistry.pick(_lineage_value(entity.lineage, default_models, PackedStringArray()), key)
	return model_registry.resolve(model, key) if model_registry != null else model


func _configure_effects(fx: EntityEffects) -> void:
	fx.trail_mode = trail_mode
	fx.contrail_altitude = contrail_altitude
	fx.munition_motor = munition_motor
	fx.scale_factor = effects_scale
	fx.lights_enabled = lights_enabled
	fx.light_brightness = light_brightness
	fx.keeper = self


## The effect settings changed: every entity's effects follow.
func _apply_effects() -> void:
	if not is_node_ready():
		return
	for id in _entities:
		var entity: SenEntity = _entities[id]
		if not effects_enabled:
			if is_instance_valid(entity.effects):
				entity.effects.release()
				entity.effects.queue_free()
			entity.effects = null
		elif not is_instance_valid(entity.effects):
			_attach_effects(entity)
		else:
			_configure_effects(entity.effects)
			entity.effects.rebuild()


## Replaces an entity's visual (the old one is freed) and binds an external model's articulations to the entity.
func _set_visual(entity: SenEntity, visual: Node3D) -> void:
	if is_instance_valid(entity.visual):
		entity.remove_child(entity.visual)
		entity.visual.queue_free()
	entity.visual = visual
	entity.add_child(visual)
	entity.articulations = IrisModelRegistry.get_driver(visual)
	if entity.articulations != null:
		entity.articulations.bind_proxy(entity.proxy, entity.sen_object)
	_update_label_height(entity)
	if is_instance_valid(entity.effects):
		entity.effects.rebuild()
	if is_instance_valid(entity.behaviour):
		entity.behaviour.visual_changed()


## The label floats just above the visual whatever its attitude: half its largest extent (the radius it sweeps when
## rolling or pitching) plus a margin. Placed along the local vertical every frame (place_on_origin), so it stays
## above the entity in a bank or upside down, instead of following the body's up axis.
func _update_label_height(entity: SenEntity) -> void:
	if entity.label == null or not is_instance_valid(entity.visual):
		return
	var bounds := _visual_bounds(entity.visual, Transform3D.IDENTITY)
	var radius := bounds.get_longest_axis_size() * 0.5 if bounds.size != Vector3.ZERO else 0.0
	if radius <= 0.0:
		radius = _cube_size(entity.lineage) * 0.5
	entity.label_height = bounds.get_center().length() + radius + 1.0


## Bounds of the meshes under `node`, in the frame `node` is placed in by `to_parent` (computed from the local
## transforms: the visual may not be in the tree yet).
static func _visual_bounds(node: Node, to_parent: Transform3D) -> AABB:
	var bounds := AABB()
	var xform: Transform3D = to_parent * (node as Node3D).transform if node is Node3D else to_parent
	if node is VisualInstance3D and not node is Label3D:
		var box: AABB = xform * (node as VisualInstance3D).get_aabb()
		if box.size != Vector3.ZERO:
			bounds = box
	for child in node.get_children():
		var box := _visual_bounds(child, xform)
		if box.size == Vector3.ZERO:
			continue
		bounds = box if bounds.size == Vector3.ZERO else bounds.merge(box)
	return bounds


## An external model finished loading: the entities waiting for it get it as their visual.
func _on_model_loaded(model_name: String, ok: bool) -> void:
	if not ok:
		return
	for id in _entities:
		var entity: SenEntity = _entities[id]
		if entity.model == model_name and not _is_external_visual(entity.visual, model_name):
			_set_visual(entity, model_registry.instantiate(model_name))
			entity_visual_changed.emit(entity)
			if verbose:
				print("[BaseEntityManager] %s shown as model %s" % [entity.display_name, model_name])


static func _is_external_visual(visual: Node, model_name: String) -> bool:
	return visual != null and visual.get_meta(&"iris_model", "") == model_name


## The visual for a model and lineage: the external model of that name (when loaded; the load starts here), the
## model's built-in scene, the most specific class with a scene, else a cube.
func _create_visual(lineage: PackedStringArray, model := "") -> Node3D:
	if not model.is_empty() and model_registry != null and model_registry.has_model(model):
		if model_registry.request(model):
			var instance := model_registry.instantiate(model)
			if instance != null:
				return instance
	if model_scenes.has(model) and model_scenes[model] != null:
		return model_scenes[model].instantiate()
	for qualified_class in lineage:
		if class_scenes.has(qualified_class) and class_scenes[qualified_class] != null:
			return class_scenes[qualified_class].instantiate()
	var cube := MeshInstance3D.new()
	cube.name = "Cube"
	var mesh := BoxMesh.new()
	mesh.size = Vector3.ONE * _cube_size(lineage)
	mesh.material = _material(_lineage_value(lineage, class_colors, default_color))
	cube.mesh = mesh
	return cube


func _cube_size(lineage: PackedStringArray) -> float:
	return _lineage_value(lineage, class_cube_sizes, default_cube_size)


## The labels are shown in IrisConfig's debug mode only.
func _set_labels_on(on: bool) -> void:
	_labels_on = on
	for entity in get_entities():
		if entity.label != null:
			entity.label.visible = on


func _create_label(text: String) -> Label3D:
	var label := Label3D.new()
	label.name = "Label"
	label.text = text
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.fixed_size = true
	# Occluded: the label is depth tested and, drawn in the opaque pass (opaque prepass), writes depth, so the
	# cloud composite (which cuts clouds by scene depth) covers it only when a cloud is in front of it
	label.no_depth_test = not labels_occluded
	if labels_occluded:
		label.alpha_cut = Label3D.ALPHA_CUT_OPAQUE_PREPASS
	if label_max_distance > 0.0:
		label.visibility_range_end = label_max_distance
		label.visibility_range_end_margin = label_max_distance * 0.1
		label.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	label.pixel_size = 0.0015
	label.font_size = 24
	label.outline_size = 8
	label.layers = IrisFx.ANNOTATION_LAYER # not drawn by sensor cameras
	return label


func _material(color: Color) -> StandardMaterial3D:
	if not _materials.has(color):
		var material := StandardMaterial3D.new()
		material.albedo_color = color
		material.emission_enabled = true
		material.emission = color * 0.4
		_materials[color] = material
	return _materials[color]


## The value of the most specific class of `lineage` present in `table`.
static func _lineage_value(lineage: PackedStringArray, table: Dictionary, fallback):
	for qualified_class in lineage:
		if table.has(qualified_class):
			return table[qualified_class]
	return fallback


static func _lineage_matches(lineage: PackedStringArray, classes: PackedStringArray) -> bool:
	for qualified_class in classes:
		if qualified_class in lineage:
			return true
	return false


## The RPR marking (PhysicalEntity.marking, ASCII bytes) as text, or the object name.
static func _display_name(obj: SenObject) -> String:
	var marking = obj.get_property("marking")
	if marking is Dictionary and marking.get("markingData") is Array:
		var bytes := PackedByteArray()
		for b in marking["markingData"]:
			if int(b) > 0:
				bytes.append(int(b))
		var text := bytes.get_string_from_ascii().strip_edges()
		if not text.is_empty():
			return text
	return obj.name
