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
## smoothed: in C++ by sen-gdscript's SenEntityStates (Sen's own sen::util, with the time the host
## committed each update), or by SenDeadReckoner, the GDScript port of it, where the extension has no
## SenEntityStates or `native_dead_reckoning` is off.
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
	"rpr.SurfaceVessel": preload("res://scripts/entities/ships/ship_driver.gd"),
	"rpr.SubmersibleVessel": preload("res://scripts/entities/ships/ship_driver.gd"),
	"rpr.Platform": preload("res://scripts/entities/rotors/rotor_driver.gd"),
	"rpr.Munition": preload("res://scripts/entities/rotors/rotor_driver.gd"),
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

## The clouds that aircraft make in damp air: over the wings and behind their tips in hard turns, and around the aircraft near the
## speed of sound. 1 as in reality; more: also in drier air; 0 none (AircraftVapour).
@export_range(0.0, 3.0, 0.05) var vapour := 1.0:
	set(value):
		vapour = value
		_apply_effects()
## The shock waves of aircraft faster than sound, seen as faint lines: 1 as in reality, 0 none.
@export_range(0.0, 5.0, 0.05) var shock_waves := 1.0:
	set(value):
		shock_waves = value
		_apply_effects()

@export_group("Rotors")
## Rotors and propellers turn in the air also when the host does not say that the engines run (powerPlantOn). Off: only when it
## says so, or publishes how fast they turn.
@export var rotors_turn_in_flight := true
## Dust, snow and spray that rotors and propellers blow up: 1 as in reality, 0 none.
@export_range(0.0, 3.0, 0.05) var rotor_wash := 1.0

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

## Who decides something about a ship: HOST: its spatial. WAVES: the water that Iris shows under it. HOST_AND_WAVES: the movement on
## the waves is added to what the host says.
enum ShipControl { HOST, WAVES, HOST_AND_WAVES }

@export_group("Weather on entities")
## Rain wets vehicles, aircraft and ships, snow lies on them, and they get dusty and muddy (EntityWeather).
@export var weather_on_entities := true
## How dirty they are (0 = just washed, 1 = as usual).
@export_range(0.0, 2.0, 0.05) var dirt := 1.0

@export_group("Ships")
## Height of ships (rpr.SurfaceVessel, and submarines at the surface). Where they are and head always comes from the host.
@export var ship_height := ShipControl.WAVES
## Roll and pitch of ships.
@export var ship_rotation := ShipControl.WAVES
## How much ships feel the waves: 1 as in reality, 0 they lie still on the water.
@export_range(0.0, 2.0, 0.05) var ship_buoyancy := 1.0
## Whether what the host puts on a deck goes along with the ship as Iris shows it. AUTO: not while the host asks for the deck's height
## itself (HAT/HOT at points over the ship): then its aircraft stand on the deck as shown already. ALWAYS, NEVER: whatever it asks.
enum DeckCarry { AUTO, ALWAYS, NEVER }
@export var deck_carry := DeckCarry.AUTO
## Strength of the waves, foam and trail that ships make: 1 as in reality, 0 none.
@export_range(0.0, 2.0, 0.05) var ship_wake := 1.0:
	set(value):
		ship_wake = value
		_apply_effects()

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
## Dead reckoning, smoothing and placing in C++ (SenEntityStates of sen-gdscript). Off, or where the extension has none: in
## GDScript (SenDeadReckoner), stamped with the frame an update is seen in. Read when the node gets ready.
@export var native_dead_reckoning := true
## An update counts from the instant its host committed it, not from when it got here: an uneven network no longer shows as an
## entity that wobbles. The host's clock need not be ours: its difference is measured. With `native_dead_reckoning` only.
@export var use_commit_time := true
## A moving entity whose host says nothing about it for so many seconds stays where it was then, and counts as stale
## (get_entity_stats()). 0: never, it moves on as its last update says. With `native_dead_reckoning` only.
@export var max_update_age := 0.0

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
var _placed_frame := -1
var _advanced_frame := -1
var _external := false
var visuals := EntityVisuals.new(self) ## what the entities are shown with
var _detonations := EntityDetonations.new(self)
var _behaving := 0 # entities with a behaviour
var _following := false # the situations come from the main computer (follow())
var _given_ids := PackedInt64Array()
var _given_values := PackedFloat64Array()
var _given_motions := PackedFloat32Array()
var _given_grounds := PackedVector3Array()
var _carriers: Array[ShipDriver] = [] # ships that Iris shows elsewhere than the host has them, this frame
var _on_deck := {} # ShipDriver -> entities near enough to stand on it
var _deck_turn := 0
var _states: RefCounted # SenEntityStates: dead reckoning in C++ (null: in GDScript, each entity's reckoner)
var _stale := 0


func _init() -> void:
	process_priority = IrisOrder.ENTITIES


func _ready() -> void:
	add_to_group(GeoViews.PLACERS)
	if native_dead_reckoning and ClassDB.class_exists(&"SenEntityStates"):
		_states = ClassDB.instantiate(&"SenEntityStates")
		_configure_states()
	elif native_dead_reckoning and verbose:
		print("[BaseEntityManager] this sen-gdscript has no SenEntityStates: dead reckoning in GDScript")
	var light := EntityLight.new()
	light.name = "EntityLight"
	add_child(light)
	if DisplayServer.get_name() != "headless":
		var looks := EntityWeatherLooks.new()
		looks.name = "EntityWeatherLooks"
		looks.manager = self
		add_child(looks)
	IrisDebug.watch(self, _set_labels_on)
	if model_registry == null:
		model_registry = IrisModelRegistry.shared()
	model_registry.model_loaded.connect(_on_model_loaded)
	if georeference == null:
		georeference = IrisNodes.georeference(get_tree())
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
	_configure_states()
	for id in _entities:
		_configure((_entities[id] as SenEntity).reckoner)


## Whether the entities are dead-reckoned in C++ (SenEntityStates).
func is_native() -> bool:
	return _states != null


## What the updates of the hosts are like: {native, entities, stale: entities whose host says nothing (max_update_age), updates,
## repeats, timed_updates, mean_delay_ms and max_delay_ms: how much later than the fastest update the updates came}. Without
## native dead reckoning only the first three.
func get_entity_stats() -> Dictionary:
	var stats := {"native": _states != null, "entities": _entities.size(), "stale": _stale}
	if _states != null:
		stats.merge(_states.get_stats(), true)
		stats["native"] = true
		stats["entities"] = _entities.size()
	return stats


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
	_detonations.clear()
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
	return size if size > 0.1 else visuals.cube_size(entity.lineage)


## The box around the entity's visual, in the entity's frame (empty without meshes).
func get_entity_bounds(entity: SenEntity) -> AABB:
	return EntityVisuals.bounds(entity.visual, Transform3D.IDENTITY) if is_instance_valid(entity.visual) else AABB()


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
				and (focus_classes.is_empty() or EntityVisuals.lineage_matches(entity.lineage, focus_classes)):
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
	if _states != null:
		_advance_native(now)
		IrisProfiler.end()
		return
	_carriers.clear()
	for id in _entities:
		var entity: SenEntity = _entities[id]
		if entity.has_spatial:
			entity.advance(now)
			if is_instance_valid(entity.behaviour):
				entity.behaviour.situate(now)
				if entity.behaviour.host_pose != null and entity.behaviour is ShipDriver:
					_carriers.append(entity.behaviour as ShipDriver)
	_carry(PackedInt64Array())
	IrisProfiler.end()


## The same in C++: one call for all of them, then what each shows is copied to it for the scripts that read it.
func _advance_native(now: float) -> void:
	_states.begin_frame(now, Engine.time_scale)
	_states.advance(now)
	var ids: PackedInt64Array = _states.get_ids()
	var values: PackedFloat64Array = _states.get_values()
	var flags: PackedByteArray = _states.get_flags()
	_stale = 0
	_carriers.clear()
	for i in ids.size():
		var flag := flags[i]
		if flag == 0:
			continue
		var entity: SenEntity = _entities.get(ids[i])
		if entity == null:
			continue
		var at := i * 6
		var ecef := entity.ecef
		ecef[0] = values[at]
		ecef[1] = values[at + 1]
		ecef[2] = values[at + 2]
		entity.orientation = Vector3(values[at + 3], values[at + 4], values[at + 5])
		entity.has_spatial = true
		entity.stale = flag & 2 != 0
		if entity.stale:
			_stale += 1
		var behaviour := entity.behaviour
		if behaviour != null and is_instance_valid(behaviour):
			behaviour.situate(now)
			if behaviour.moves_entity:
				_states.set_shown(i, ecef[0], ecef[1], ecef[2], entity.orientation.x, entity.orientation.y, entity.orientation.z)
				if behaviour.host_pose != null and behaviour is ShipDriver:
					_carriers.append(behaviour as ShipDriver)
	_carry(ids)


## What the host has put on the deck of a ship goes along with the ship where Iris shows it elsewhere than the host has it (on the
## waves: higher or lower, rolled and pitched): a helicopter on a frigate would else hang in the air or sink into the deck. All of
## the ship's own movement for what stands on the deck, less for what is above it, none from 3 m (ShipDriver.deck_share).
func _carry(ids: PackedInt64Array) -> void:
	if _carriers.is_empty():
		if not _on_deck.is_empty():
			_on_deck.clear()
		return
	# Who is near which ship is looked up for one ship per frame: it changes slowly
	_deck_turn += 1
	var due := _carriers[_deck_turn % _carriers.size()]
	for ship in _on_deck.keys():
		if not is_instance_valid(ship) or not ship in _carriers:
			_on_deck.erase(ship)
	for ship in _carriers:
		var carried := 1.0 if deck_carry == DeckCarry.ALWAYS else (0.0 if deck_carry == DeckCarry.NEVER else 1.0 - ship.host_knows_deck())
		if carried <= 0.0:
			continue
		if ship == due or not _on_deck.has(ship):
			var near: Array[SenEntity] = []
			var reach := ship.hull.area.size.length() * 0.5 + maxf(absf(ship.hull.area.get_center().x), absf(ship.hull.area.get_center().y)) + 60.0
			var at := ship.host_pose.ecef
			for id in _entities:
				var entity: SenEntity = _entities[id]
				if entity.has_spatial and absf(entity.ecef[0] - at[0]) < reach and absf(entity.ecef[1] - at[1]) < reach \
						and absf(entity.ecef[2] - at[2]) < reach and not entity.behaviour is ShipDriver:
					near.append(entity)
			_on_deck[ship] = near
		var from := ship.host_pose
		var to := CollisionService.Pose.new(ship.entity.ecef, CollisionService.axes_of(ship.entity))
		var footprint := ship.hull.area.grow(1.0)
		for entity: SenEntity in _on_deck[ship]:
			if not is_instance_valid(entity) or not entity.has_spatial:
				continue
			var local := from.basis.transposed() * CollisionService.between(from.ecef, entity.ecef) # right, up, back
			if not footprint.has_point(Vector2(local.x, -local.z)) or local.y < ship.hull.waterline - ship.hull.draft - 1.0:
				continue
			var share := ship.deck_share(entity, local) * carried
			if share <= 0.0:
				continue
			var there := to.point(local)
			var turn := Quaternion.IDENTITY.slerp((to.basis * from.basis.transposed()).get_rotation_quaternion(), share)
			var axes := entity.body_axes_ecef()
			for i in 3:
				entity.ecef[i] = lerpf(entity.ecef[i], there[i], share)
			entity.orientation = SenDeadReckoner.euler_from_quat(Basis(turn * axes[0], turn * axes[1], turn * axes[2]).get_rotation_quaternion())
			if _states != null:
				var index := ids.find(entity.sen_object.id) if entity.sen_object != null else -1
				if index >= 0:
					_states.set_shown(index, entity.ecef[0], entity.ecef[1], entity.ecef[2], entity.orientation.x, entity.orientation.y,
						entity.orientation.z)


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
		var grounds := PackedVector3Array()
		grounds.resize(n)
		for i in n:
			var behaviour := (_entities[ids[i]] as SenEntity).behaviour
			grounds[i] = behaviour.shared_ground() if is_instance_valid(behaviour) else Vector3(NAN, 0.0, 0.0)
		out["grounds"] = grounds
	return out


## Shows the entities where the main computer has them (its get_situations()) instead of dead-reckoning them here; entities it
## does not show are hidden. Its explosions come through spawn_detonation() too.
func follow(situations: Dictionary) -> void:
	_following = true
	_given_ids = situations.ids
	_given_values = situations.values
	_given_motions = situations.get("motions", PackedFloat32Array())
	_given_grounds = situations.get("grounds", PackedVector3Array())


## Back to this computer's own dead reckoning.
func stop_following() -> void:
	if not _following:
		return
	_following = false
	for id in _entities:
		var entity: SenEntity = _entities[id]
		entity.has_spatial = entity.has_update()
		entity.visible = entity.visible and entity.has_spatial
		if is_instance_valid(entity.behaviour):
			entity.behaviour.follow_motion(NAN)
			entity.behaviour.follow_ground(Vector3(NAN, 0.0, 0.0))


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
			if i < _given_grounds.size() and is_instance_valid(entity.behaviour):
				entity.behaviour.follow_ground(_given_grounds[i])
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
		_detonations.add_source(obj, proxy)
		return
	if not proxy is SenRprBaseV20.BaseEntity:
		if obj.get_sen_class() == "hla.ObjectRoot" and not _untyped.has(obj.id):
			_untyped[obj.id] = obj.get_name()
			if _untyped.size() == 1:
				push_warning("BaseEntityManager: '%s' arrived as %s: its class is not among this process' Sen types (FOM not loaded, or loaded under another package name), so it is not shown" % [obj.get_name(), obj.get_sen_class()])
		return
	var lineage := PackedStringArray(obj.get_class_lineage())
	if not include_classes.is_empty() and not EntityVisuals.lineage_matches(lineage, include_classes):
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
	if _states != null:
		entity.states = _states
	entity.name = "%s_%d" % [entity.get_sen_class().get_slice(".", 1), obj.id]
	_set_visual(entity, visuals.create(lineage, entity.model))
	if show_labels and not EntityVisuals.lineage_matches(lineage, unlabelled_classes):
		entity.label = visuals.create_label(entity.display_name)
		entity.label.visible = _labels_on
		entity.add_child(entity.label)
		visuals.place_label(entity)
	entity.visible = false
	add_child(entity)
	_entities[obj.id] = entity
	_by_name.clear()
	_attach_effects(entity)
	_attach_behaviour(entity)
	if _states != null:
		# From here on the updates of `spatial` go straight into the states, in C++: no Dictionary, no signal
		_states.begin_frame(IrisTime.steady(), Engine.time_scale) # what it says now counts as said now
		_states.track(obj, entity)
		_states.set_stops(obj.id, entity.reckoner.stops)
		entity.has_spatial = _states.has_spatial(obj.id)
	else:
		entity.set_spatial(obj.get_property("spatial"))
		# BaseEntity.spatial_changed: the same signal for every class of the hierarchy
		proxy.spatial_changed.connect(entity.set_spatial)
	if verbose:
		print("[BaseEntityManager] + %s (%s, id %d%s)" % [entity.display_name, entity.get_sen_class(), obj.id,
			", model " + entity.model if not entity.model.is_empty() else ""])
	entity_added.emit(entity)


func _on_object_removed(obj: SenObject) -> void:
	if _detonations.has_source(obj.id):
		_detonations.remove_source(obj.id)
		return
	var entity: SenEntity = _entities.get(obj.id)
	if entity == null:
		return
	_entities.erase(obj.id)
	_by_name.clear()
	if _states != null:
		_states.untrack(obj.id)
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
	if _states != null and not _following:
		_states.place(ox, oy, oz, ecef_to_engine)
		if show_labels:
			for id in _entities:
				var entity: SenEntity = _entities[id]
				if entity.label != null and entity.has_spatial and entity.label.visible:
					var up := (ecef_to_engine * Vector3(entity.ecef[0], entity.ecef[1], entity.ecef[2])).normalized()
					entity.label.position = entity.global_basis.transposed() * (up * entity.label_height)
	for id in (_entities if _states == null or _following else {}):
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
		GroundHeight.answer(self, IrisNodes.hat_hot(get_tree()))
		IrisProfiler.end()
		WaterWash.show(get_tree(), georeference)
		IrisProfiler.end()


func _configure_states() -> void:
	if _states == null:
		return
	_states.smoothing = smoothing
	_states.position_convergence_time = position_convergence_time
	_states.position_damping = position_damping
	_states.orientation_convergence_time = orientation_convergence_time
	_states.orientation_damping = orientation_damping
	_states.unrated_orientation_convergence_time = unrated_orientation_convergence_time
	_states.unrated_orientation_damping = unrated_orientation_damping
	_states.max_delta_time = max_delta_time
	_states.max_distance = max_distance
	_states.smoothing_interval = smoothing_interval
	_states.use_commit_time = use_commit_time
	_states.max_age = max_update_age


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


## Shows a MunitionDetonation (the event's arguments as published).
func show_detonation(location: Variant, result_code: int, munition_type: Variant) -> DetonationEffect:
	return _detonations.show(location, result_code, munition_type)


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
	var script: Script = EntityVisuals.for_lineage(entity.lineage, class_behaviours, null)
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
		model = IrisModelRegistry.pick(EntityVisuals.for_lineage(entity.lineage, default_models, PackedStringArray()), key)
	return model_registry.resolve(model, key) if model_registry != null else model


func _configure_effects(fx: EntityEffects) -> void:
	fx.trail_mode = trail_mode
	fx.contrail_altitude = contrail_altitude
	fx.munition_motor = munition_motor
	fx.scale_factor = effects_scale
	fx.wake_strength = ship_wake
	fx.lights_enabled = lights_enabled
	fx.light_brightness = light_brightness
	fx.vapour = vapour
	fx.shock_waves = shock_waves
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
	visuals.place_label(entity)
	if is_instance_valid(entity.effects):
		entity.effects.rebuild()
	if is_instance_valid(entity.behaviour):
		entity.behaviour.visual_changed()


## An external model finished loading: the entities waiting for it get it as their visual.
func _on_model_loaded(model_name: String, ok: bool) -> void:
	if not ok:
		return
	for id in _entities:
		var entity: SenEntity = _entities[id]
		if entity.model == model_name and not EntityVisuals.is_model(entity.visual, model_name):
			_set_visual(entity, model_registry.instantiate(model_name))
			entity_visual_changed.emit(entity)
			if verbose:
				print("[BaseEntityManager] %s shown as model %s" % [entity.display_name, model_name])


## The labels are shown in IrisConfig's debug mode only.
func _set_labels_on(on: bool) -> void:
	_labels_on = on
	for entity in get_entities():
		if entity.label != null:
			entity.label.visible = on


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
