class_name IrisSenControl
extends Node
## Iris' own Sen objects (package `iris`, project/types/stl/iris), as the Unreal IG's sen_link publishes the `mirror`
## ones. All of them go on the publish bus (config/sen_configuration.yaml: publishBus), next to the RequestManager:
##
##   control  iris.IrisControl
##            availableCameras    names of the views Iris renders (IgViewManager)
##            availableEntities   entities Iris shows ({entity, usingExtension}), usingExtension while an
##                                iris.EntityExtension for that entity reaches Iris through a query
##            currentQueries      the Sen queries Iris takes its objects from (entities, views, extensions);
##                                addNewQuery / removeQuery change them at run time (errors: duplicate, no bus,
##                                query that does not parse)
##            createEntityExtension / deleteEntityExtension  publish / remove an iris.EntityExtension
##                                "<entity>_extension" on a bus
##            globalConfiguration  [writable] applied to Godot (IrisGlobalSettings)
##            deadReckoningConfiguration [writable] applied to every entity (BaseEntityManager)
##            entityMappings      DIS entity type -> model (BaseEntityManager.entity_models)
##            publishBus          [static]
##            tileset             [static] the tileset Iris loads (sen_configuration.yaml: tileset)
##            modelsPath          [static] the folder of external models (sen_configuration.yaml: modelsPath)
##            enableStatus        [writable] whether `status` is updated
##            debugMode           [writable] Iris' own UI on screen (IrisConfig.set_debug_mode)
##            lightGroups         the groups of lights in the loaded tiles; setLightGroup / resetLightGroups switch or dim
##                                them (lightGroupLevels), setLightArea / removeLightArea the city's lights in a circle on
##                                the ground (lightAreas): NightLights
##   display  iris.DisplayConfiguration
##            viewports           [writable] the views' layout in the window (IgViewManager.set_viewports)
##            windowSize, windowPosition [writable] the window, when it is windowed
##   status   iris.IrisStatus: memory, gpu, cpu, engine (IrisStatusSampler), every `status_period` seconds while
##            enableStatus is on
##
## Everything starts from the configuration folder (IrisConfig): config.yaml gives the control and the display
## (displayConfiguration) their values, extensions.yaml the EntityExtension objects published at start.
## The queries replace the entity, view and request managers' own subscriptions (set_external_feed): each object a query
## delivers goes to the manager that handles its class, once even if several queries deliver it.

signal published_all
## The host changed a writable property (after it was applied).
signal configuration_changed(property: StringName)

## Seconds between two lists of entities, at least.
const ENTITIES_PERIOD := 0.1
const CONTROL_PROPERTIES := ["currentQueries", "globalConfiguration", "deadReckoningConfiguration",
	"entityMappings", "publishBus", "enableStatus", "debugMode"]
const DISPLAY_PROPERTIES := ["viewports", "windowSize", "windowPosition"]

@export var entity_manager: BaseEntityManager
@export var view_manager: IgViewManager
@export var request_manager: IgRequestManager
@export var environment: IrisEnvironment
@export var control_name := "control"
@export var display_name := "display"
@export var status_name := "status"
## Seconds between updates of `status` (while enableStatus is on).
@export var status_period := 0.5
## addNewQuery waits this long (seconds) for Sen to reject a query before accepting it.
@export var query_check_time := 0.3
## Seconds between looks at the light groups of the loaded tiles (IrisControl.lightGroups).
@export var light_groups_period := 1.0
## Apply globalConfiguration to Godot (window, quality, time scale...). Off: only published.
@export var apply_global_configuration := true
@export var verbose := true

var publish_bus := ""
## This computer follows another one that shows the same scene (IrisChannels), which is the one that hosts talk to.
var follows_main := false
var control: _Control
var display: SenDisplay.DisplayConfigurationBase
var status: SenStatus.IrisStatusBase

var _sampler := IrisStatusSampler.new()
var _status_wait := 0.0
var _night_lights: NightLights
var _light_levels := {} # light group -> level, in the order they were set
var _light_groups_wait := 0.0
var _queries: Array[String] = []
var _subscriptions := {} # query -> SenSubscription
var _refs := {} # Sen object id -> number of queries that deliver it
var _remote_extensions := {} # entity name -> SenObject (iris.EntityExtension)
var _local_extensions := {} # entity name -> {object: EntityExtensionBase, bus: String}
var _entities: Array[Dictionary] = [] # iris.EntityListElement
var _entities_changed := false # since availableEntities was set
var _entities_wait := 0.0
var _pending := 0


func _ready() -> void:
	var sen := get_node_or_null(^"/root/Sen")
	if sen == null or not sen.is_running():
		push_error("IrisSenControl: the Sen kernel is not running: Iris publishes no objects")
		return
	if entity_manager == null:
		entity_manager = IrisNodes.find(get_tree(), &"BaseEntityManager") as BaseEntityManager
	if view_manager == null:
		view_manager = IrisNodes.find(get_tree(), &"IgViewManager") as IgViewManager
	if request_manager == null:
		request_manager = IrisNodes.find(get_tree(), &"IgRequestManager") as IgRequestManager
	_night_lights = IrisNodes.find(get_tree(), &"NightLights") as NightLights
	if environment == null:
		environment = IrisNodes.find(get_tree(), &"IrisEnvironment") as IrisEnvironment
	var config_node := get_node_or_null(^"/root/IrisConfig")
	var config: Dictionary = config_node.config if config_node != null else {}
	follows_main = config_node != null and config_node.channels.role == IrisChannelSettings.Role.CHANNEL
	publish_bus = IrisNodes.publish_bus()

	control = _Control.new(control_name)
	control.owner_node = weakref(self)
	if config_node != null and config_node.fill_object(control, config, CONTROL_PROPERTIES) != OK:
		push_error("IrisSenControl: the configuration of %s does not fit iris.IrisControl (see the error above)" % control_name)
	display = SenDisplay.DisplayConfigurationBase.new(display_name)
	var display_config = config.get("displayConfiguration", {})
	if config_node != null and display_config is Dictionary \
			and config_node.fill_object(display, display_config, DISPLAY_PROPERTIES) != OK:
		push_error("IrisSenControl: displayConfiguration does not fit iris.DisplayConfiguration (see the error above)")
	status = SenStatus.IrisStatusBase.new(status_name)
	_sample_status(0.0, true)

	_apply_entity_mappings()
	_apply_dead_reckoning()
	if apply_global_configuration:
		IrisGlobalSettings.apply(_value(control, &"globalConfiguration"), self)
	_apply_display()
	_apply_debug_mode()

	control.property_set_remotely.connect(_on_control_set)
	# Debug mode switched in Iris (F3): published, so hosts see it
	var iris_config := get_node_or_null(^"/root/IrisConfig")
	if iris_config != null:
		iris_config.debug_mode_changed.connect(func(on: bool):
			if bool(_value(control, &"debugMode", false)) != on:
				control.debugMode = on)
	display.property_set_remotely.connect(_on_display_set)
	if entity_manager != null:
		entity_manager.entity_added.connect(_on_entity_added)
		entity_manager.entity_removed.connect(_on_entity_removed)
	if view_manager != null:
		view_manager.views_changed.connect(_on_views_changed)

	_publish(control, publish_bus, {"publishBus": publish_bus, "interfaceVersion": IrisInterface.VERSION,
		"tileset": config_node.get_public_tileset_url() if config_node != null else "",
		"modelsPath": config_node.models_dir if config_node != null else ""})
	_publish(display, publish_bus)
	_publish(status, publish_bus)

	# The queries replace the managers' own subscriptions
	if entity_manager != null:
		entity_manager.set_external_feed(true)
	if view_manager != null:
		view_manager.set_external_feed(true)
	if request_manager != null:
		request_manager.set_external_feed(true)
	for query in control.currentQueries:
		var q := str(query).strip_edges()
		if not q.is_empty() and not q in _queries:
			_queries.append(q)
			_open(q)
	control.currentQueries = _queries.duplicate()
	if config_node != null and not follows_main:
		_publish_extensions(config_node.config_path("extensions.yaml"))


func _exit_tree() -> void:
	for q in _subscriptions.keys():
		_close(q)
	for entity in _local_extensions:
		_local_extensions[entity].object.unpublish()
	_local_extensions.clear()
	for object in [control, display, status]:
		if object != null:
			object.unpublish()


func _process(delta: float) -> void:
	_sampler.frame()
	if control == null:
		return
	_entities_wait -= delta
	if _entities_changed and _entities_wait <= 0.0:
		# Entities come and go by the hundred, and the property is the whole list, for every host
		_entities_changed = false
		_entities_wait = ENTITIES_PERIOD
		IrisProfiler.begin(&"Sen: list of entities")
		control.availableEntities = _entities.duplicate(true)
		IrisProfiler.end()
	_status_wait -= delta
	if control.enableStatus and _status_wait <= 0.0:
		_status_wait = status_period
		IrisProfiler.begin(&"Sen: status")
		_sample_status(delta, false)
		IrisProfiler.end()
	_light_groups_wait -= delta
	if _night_lights != null and _light_groups_wait <= 0.0:
		_light_groups_wait = light_groups_period
		var groups := Array(_night_lights.light_groups())
		if groups != Array(control.lightGroups):
			control.lightGroups = groups


## The queries in use (IrisControl.currentQueries).
func get_queries() -> Array[String]:
	return _queries.duplicate()


# -------------------------------------------------------------------------------------------------
# IrisControl methods (called by _Control); each returns "" or an error

func add_query(query: String) -> String:
	var q := query.strip_edges()
	if q in _queries or _subscriptions.has(q): # (the second: another call waits for Sen's answer to it)
		return "Query already exists"
	if RegEx.create_from_string("(?i)\\bFROM\\s+\\S").search(q) == null:
		return "The query names no bus (no FROM <bus>)"
	var sub := _open(q)
	var errors := PackedStringArray()
	sub.error.connect(func(message): errors.append(message))
	await get_tree().create_timer(query_check_time).timeout
	# Iris may have shut down, or the queries been set anew, during the wait
	if not is_inside_tree() or _subscriptions.get(q) != sub:
		return "Iris stopped or the queries changed while the query was checked"
	if not errors.is_empty():
		_close(q)
		return errors[0]
	_queries.append(q)
	control.currentQueries = _queries.duplicate()
	if verbose:
		print("[IrisSenControl] query added: %s" % q)
	return ""


func remove_query(query: String) -> String:
	var q := query.strip_edges()
	if not q in _queries:
		return "Query does not exist"
	_close(q)
	_queries.erase(q)
	control.currentQueries = _queries.duplicate()
	if verbose:
		print("[IrisSenControl] query removed: %s" % q)
	return ""


func create_entity_extension(entity: String, bus: String) -> String:
	if _local_extensions.has(entity):
		return "Entity extension already exists"
	if bus.strip_edges().is_empty():
		return "No bus given"
	var extension := SenEntityExtension.EntityExtensionBase.new(entity + "_extension")
	var err := extension.publish(bus, {"entity": entity})
	if err != OK:
		return "Cannot publish %s_extension on %s (error %d)" % [entity, bus, err]
	_local_extensions[entity] = {object = extension, bus = bus}
	if verbose:
		print("[IrisSenControl] extension %s_extension published on %s" % [entity, bus])
	return ""


func delete_entity_extension(entity: String, bus: String) -> String:
	if not _local_extensions.has(entity):
		return "Entity extension not found"
	if _local_extensions[entity].bus != bus:
		return "Nothing published on that bus"
	_local_extensions[entity].object.unpublish()
	_local_extensions.erase(entity)
	if verbose:
		print("[IrisSenControl] extension %s_extension removed from %s" % [entity, bus])
	return ""


func set_light_group(group: String, level: float) -> String:
	var path := group.strip_edges().trim_suffix("/")
	if path.is_empty():
		return "The group has no name"
	if _night_lights == null:
		return "This scene has no night lights"
	_night_lights.set_light_group(path, level)
	_light_levels.erase(path)
	_light_levels[path] = clampf(level, 0.0, 1.0)
	_publish_light_levels()
	return ""


func reset_light_groups() -> String:
	if _night_lights == null:
		return "This scene has no night lights"
	_night_lights.clear_light_groups()
	_light_levels.clear()
	_publish_light_levels()
	return ""


## The groups set (lightGroupLevels): group -> level.
func get_light_levels() -> Dictionary:
	return _light_levels.duplicate()


func set_light_area(area: Dictionary) -> String:
	var area_name := str(area.get("name", "")).strip_edges()
	if area_name.is_empty():
		return "The area has no name"
	if _night_lights == null:
		return "This scene has no night lights"
	if not _night_lights.set_light_area(area_name, float(area.get("latitude", 0.0)), float(area.get("longitude", 0.0)),
			float(area.get("radius", 0.0)), float(area.get("level", 0.0))):
		return "There are %d light areas already" % NightLights.MAX_AREAS
	_publish_light_areas()
	return ""


func remove_light_area(area_name: String) -> String:
	if _night_lights == null or not _night_lights.clear_light_area(area_name.strip_edges()):
		return "There is no light area '%s'" % area_name
	_publish_light_areas()
	return ""


func _publish_light_levels() -> void:
	control.lightGroupLevels = _light_levels.keys().map(func(group): return {"group": group, "level": _light_levels[group]})
	if verbose:
		print("[IrisSenControl] light groups: %s" % _light_levels)


func _publish_light_areas() -> void:
	var areas := _night_lights.light_areas()
	control.lightAreas = areas.keys().map(func(n): return (areas[n] as Dictionary).merged({"name": n}))
	if verbose:
		print("[IrisSenControl] light areas: %s" % areas)


# -------------------------------------------------------------------------------------------------
# Queries and the objects they deliver

func _open(q: String) -> SenSubscription:
	var sen := get_node(^"/root/Sen") as SenClient
	var sub := sen.open(q)
	sub.object_added.connect(_on_object_added)
	sub.object_removed.connect(_on_object_removed)
	sub.error.connect(func(message): push_error("IrisSenControl: query '%s': %s" % [q, message]))
	_subscriptions[q] = sub
	for obj in sub.get_objects():
		_on_object_added(obj)
	if verbose:
		print("[IrisSenControl] query: %s" % q)
	return sub


func _close(q: String) -> void:
	var sub: SenSubscription = _subscriptions.get(q)
	if sub == null:
		return
	_subscriptions.erase(q)
	sub.object_added.disconnect(_on_object_added)
	sub.object_removed.disconnect(_on_object_removed)
	for obj in sub.get_objects():
		_on_object_removed(obj)
	if sub.is_open():
		sub.close()


func _on_object_added(obj: SenObject) -> void:
	var id := obj.get_id()
	_refs[id] = int(_refs.get(id, 0)) + 1
	if _refs[id] > 1:
		return
	if obj.is_a("iris.EntityExtension"):
		var entity := str(obj.get_property("entity"))
		if _remote_extensions.has(entity) and _remote_extensions[entity] != obj:
			push_warning("IrisSenControl: entity '%s' already has an extension; '%s' replaces it" % [entity, obj.get_name()])
		_remote_extensions[entity] = obj
		_set_using_extension(entity, true)
		return
	if environment != null and environment.add_object(obj):
		return
	IrisProfiler.begin(&"Sen: objects that come")
	if view_manager != null:
		view_manager.add_object(obj)
	if request_manager != null and not follows_main: # the main computer answers
		request_manager.add_object(obj)
	if entity_manager != null:
		entity_manager.add_object(obj)
	IrisProfiler.end()


func _on_object_removed(obj: SenObject) -> void:
	var id := obj.get_id()
	if not _refs.has(id):
		return
	_refs[id] -= 1
	if _refs[id] > 0:
		return
	_refs.erase(id)
	if obj.is_a("iris.EntityExtension"):
		for entity in _remote_extensions.keys():
			if _remote_extensions[entity] == obj:
				_remote_extensions.erase(entity)
				_set_using_extension(entity, false)
		return
	if environment != null and environment.remove_object(obj):
		return
	IrisProfiler.begin(&"Sen: objects that go")
	if view_manager != null:
		view_manager.remove_object(obj)
	if request_manager != null:
		request_manager.remove_object(obj)
	if entity_manager != null:
		entity_manager.remove_object(obj)
	IrisProfiler.end()


func _on_entity_added(entity: SenEntity) -> void:
	var entity_name := entity.sen_object.get_name()
	_entities.append({"entity": entity_name, "usingExtension": _extension_for(entity.sen_object) != ""})
	_entities_changed = true


func _on_entity_removed(entity: SenEntity) -> void:
	var entity_name := entity.sen_object.get_name()
	for i in _entities.size():
		if _entities[i].entity == entity_name:
			_entities.remove_at(i)
			break
	_entities_changed = true


## Name under which an extension for this entity's object is known ("" if none).
func _extension_for(obj: SenObject) -> String:
	for n in [obj.get_name(), obj.get_local_name()]:
		if _remote_extensions.has(n):
			return n
	return ""


func _set_using_extension(entity: String, on: bool) -> void:
	var changed := false
	for element in _entities:
		if element.entity == entity or (entity_manager != null and _matches(element.entity, entity)):
			element.usingExtension = on
			changed = true
	if changed:
		_entities_changed = true


func _matches(entity_name: String, extension_entity: String) -> bool:
	var e := entity_manager.find_entity(entity_name)
	return e != null and (e.sen_object.get_local_name() == extension_entity or e.sen_object.get_name() == extension_entity)


func _on_views_changed() -> void:
	var names := []
	for view in view_manager.get_views():
		names.append(view.view_name)
	control.availableCameras = names


## extensions.yaml: an "objects" list of iris.EntityExtension, each filled by Sen's YAML loader.
func _publish_extensions(path: String) -> void:
	if path.is_empty() or not FileAccess.file_exists(path):
		return
	var file = SenLocalObject.read_yaml(path)
	if not file is Dictionary or not file.get("objects") is Array:
		return
	for entry in file.objects:
		if not entry is Dictionary or str(entry.get("class", "iris.EntityExtension")) != "iris.EntityExtension":
			continue
		var extension := SenEntityExtension.EntityExtensionBase.new(str(entry.get("name", "")))
		if extension.load_yaml(path) != OK:
			continue
		var entity := str(extension.sen_local.get_property(&"entity"))
		var bus := extension.sen_local.get_yaml_bus()
		if _local_extensions.has(entity):
			push_warning("IrisSenControl: %s: a second extension for '%s' is not published" % [path, entity])
			continue
		_local_extensions[entity] = {object = extension, bus = bus}
		_publish(extension, bus)


func _publish(object: SenLocalObjectBase, bus: String, statics := {}) -> void:
	_pending += 1
	object.published.connect(_on_published.bind(object.get_object_name(), bus), CONNECT_ONE_SHOT)
	object.publish_failed.connect(_on_publish_failed.bind(object.get_object_name(), bus))
	if object.publish(bus, statics) != OK:
		push_error("IrisSenControl: cannot publish %s on %s" % [object.get_object_name(), bus])


func _on_publish_failed(error: String, object_name: String, bus: String) -> void:
	push_error("IrisSenControl: cannot publish %s on %s: %s" % [object_name, bus, error])


func _on_published(object_name: String, bus: String) -> void:
	if verbose:
		print("[IrisSenControl] published %s on %s" % [object_name, bus])
	_pending -= 1
	if _pending == 0:
		published_all.emit()


# -------------------------------------------------------------------------------------------------
# Configuration

func _on_control_set(property: StringName, _new_value: Variant) -> void:
	match property:
		&"globalConfiguration":
			if apply_global_configuration:
				IrisGlobalSettings.apply(_value(control, &"globalConfiguration"), self)
		&"deadReckoningConfiguration":
			_apply_dead_reckoning()
		&"enableStatus":
			_status_wait = 0.0
		&"debugMode":
			_apply_debug_mode()
	if verbose:
		print("[IrisSenControl] host set %s.%s" % [control_name, property])
	configuration_changed.emit(property)


## IrisControl.debugMode to IrisConfig, which the UI follows.
func _apply_debug_mode() -> void:
	var config_node := get_node_or_null(^"/root/IrisConfig")
	if config_node != null:
		config_node.set_debug_mode(bool(_value(control, &"debugMode", false)))


func _on_display_set(property: StringName, _new_value: Variant) -> void:
	_apply_display()
	if verbose:
		print("[IrisSenControl] host set %s.%s" % [display_name, property])
	configuration_changed.emit(property)


func _apply_entity_mappings() -> void:
	if entity_manager == null:
		return
	var models: Dictionary[String, String] = {}
	for mapping in _value(control, &"entityMappings", []):
		var model_name := str(mapping.get("model", "")).strip_edges()
		if model_name.is_empty():
			continue
		for code in mapping.get("disCodeList", []):
			models[str(code).strip_edges()] = model_name
	entity_manager.entity_models = models


func _apply_dead_reckoning() -> void:
	if entity_manager == null:
		return
	var dr: Dictionary = _value(control, &"deadReckoningConfiguration")
	if dr.is_empty():
		return
	entity_manager.smoothing = bool(dr.get("smoothing", true))
	entity_manager.max_distance = float(dr.get("maxDistance", 100000.0))
	entity_manager.max_delta_time = float(dr.get("maxDeltaTimeMilliseconds", 1000)) / 1000.0
	entity_manager.smoothing_interval = float(dr.get("smoothingIntervalMilliseconds", 20)) / 1000.0
	entity_manager.position_convergence_time = float(dr.get("positionConvergenceTimeMilliseconds", 500)) / 1000.0
	entity_manager.position_damping = float(dr.get("positionDamping", 1.0))
	entity_manager.orientation_convergence_time = float(dr.get("orientationConvergenceTimeMilliseconds", 50)) / 1000.0
	entity_manager.orientation_damping = float(dr.get("orientationDamping", 20.0))
	entity_manager.use_commit_time = bool(dr.get("useCommitTimeAsOrigin", true))
	entity_manager.max_update_age = float(dr.get("maxUpdateAgeMilliseconds", 0)) / 1000.0
	entity_manager.apply_dead_reckoning()


func _apply_display() -> void:
	var size: Dictionary = _value(display, &"windowSize")
	var window_size := Vector2(float(size.get("width", 0)), float(size.get("height", 0)))
	if view_manager != null:
		view_manager.set_viewports(_value(display, &"viewports", []), window_size)
	var window := get_tree().root
	if apply_global_configuration and IrisGlobalSettings._window_is_ours() and window.mode == Window.MODE_WINDOWED:
		if window_size.x > 0 and window_size.y > 0:
			window.size = Vector2i(window_size)
		var pos: Dictionary = _value(display, &"windowPosition")
		if not pos.is_empty():
			window.position = Vector2i(int(pos.get("x", 0)), int(pos.get("y", 0)))


func _sample_status(delta: float, first: bool) -> void:
	status.sen_local.set_property(&"gpu", _sampler.gpu_info())
	status.sen_local.set_property(&"cpu", _sampler.cpu_info(0.0 if first else _sampler.main_thread_usage(delta)))
	status.sen_local.set_property(&"memory", _sampler.memory_info())
	status.sen_local.set_property(&"engine", _sampler.engine_info(get_viewport(), delta if delta > 0.0 else get_process_delta_time()))
	if entity_manager != null:
		var e := entity_manager.get_entity_stats()
		status.sen_local.set_property(&"entities", {"shown": e.entities, "stale": e.stale, "updates": e.get("updates", 0),
			"meanUpdateDelay": e.get("mean_delay_ms", 0.0), "maxUpdateDelay": e.get("max_delay_ms", 0.0)})
	var requests := IrisNodes.request_manager(get_tree()) if is_inside_tree() else null
	if requests != null:
		var r: Dictionary = requests.get_request_stats(true)
		status.sen_local.set_property(&"requests", {"standing": r.standing, "late": r.late, "lateFrames": r.late_frames,
			"worstLateFrames": r.worst_late_frames})


## A property as plain values (structs as dictionaries).
static func _value(object: SenLocalObjectBase, property: StringName, default: Variant = {}) -> Variant:
	var v = object.sen_local.get_property(property)
	return v if v != null else default


## The Sen object: forwards the calls to the node (weak reference: no cycle, freed with the node).
class _Control extends SenIris.IrisControlBase:
	var owner_node: WeakRef

	func _node() -> IrisSenControl:
		return owner_node.get_ref() as IrisSenControl if owner_node != null else null

	static func _result(err: String) -> Variant:
		return err if not err.is_empty() else null # MaybeError: the error, or none

	func _addNewQuery(query: String):
		var node := _node()
		return _result(await node.add_query(query)) if node != null else "Iris is shutting down"

	func _removeQuery(query: String):
		var node := _node()
		return _result(node.remove_query(query)) if node != null else "Iris is shutting down"

	func _createEntityExtension(entity: String, bus: String):
		var node := _node()
		return _result(node.create_entity_extension(entity, bus)) if node != null else "Iris is shutting down"

	func _setLightGroup(group: String, level: float):
		var node := _node()
		return _result(node.set_light_group(group, level)) if node != null else "Iris is shutting down"

	func _resetLightGroups():
		var node := _node()
		return _result(node.reset_light_groups()) if node != null else "Iris is shutting down"

	func _setLightArea(area: SenCommon.LightArea):
		var node := _node()
		return _result(node.set_light_area(area.to_dict())) if node != null else "Iris is shutting down"

	func _removeLightArea(area_name: String):
		var node := _node()
		return _result(node.remove_light_area(area_name)) if node != null else "Iris is shutting down"

	func _deleteEntityExtension(entity: String, bus: String):
		var node := _node()
		return _result(node.delete_entity_extension(entity, bus)) if node != null else "Iris is shutting down"
