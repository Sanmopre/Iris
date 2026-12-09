class_name IgRequestManager
extends Node
## Publishes Iris' ig_interface.RequestManager on Sen and answers its HAT/HOT methods with a HatHotService:
##
##   requestHatHot(request) -> HatHotResponseBody
##       answered at once, from the terrain loaded now (see HatHotService).
##   requestPersistentHatHot(request, publishInformation, updatePeriod)
##       publishes a GeodeticHatHotResponse, EntityHatHotResponse or, for an extended entity request,
##       EntityHatHotExtendedResponse named publishInformation.name on publishInformation.bus, and updates its
##       `response` every `updatePeriod` frames of the IG (as CIGI's update period). A new request with the same
##       name and bus replaces the old one.
##   deleteRequest(publishInformation)
##       unpublishes that response object.
## The line-of-sight methods are not implemented yet: calls to them fail with "not implemented".
##
## The object name is the one the Unreal IG (SenPlugin) uses, "request_manager". As there, it is published on the
## configurable publish bus (config/sen_configuration.yaml: publishBus, iris.control), next to iris.IrisControl.
## Heights are ellipsoid heights (as HatHotService and the entity positions use).

## Answers the queries.
@export var hat_hot_service: HatHotService
## Name and bus of the published RequestManager ("" = IrisConfig's publish bus; set to it at _ready).
@export var object_name := "request_manager"
@export var bus := ""
## Static properties of the RequestManager (used by the line-of-sight requests, not implemented yet).
@export var line_of_sight_buses := PackedStringArray()
@export var line_of_sight_responses_bus := ""
## Contact points (EntityHatHotExtendedResponse.contactPointsDef) by entity class, most specific class first:
## class -> Array of {name, x, y, z} (metres in the body frame: x right, y forward, z up). Empty: none.
@export var contact_points: Dictionary[String, Array] = {}
@export var verbose := true

## Emitted when the RequestManager is on the bus (or could not be published).
signal ready_on_bus
signal publish_failed(error: String)

var _impl: _Impl
## "bus/name" -> {object: SenLocalObjectBase, request: Dictionary, period: int, kind: String, entity: String,
##                points: Array, next_frame: int}
var _persistent := {}


func _ready() -> void:
	if hat_hot_service == null:
		for node in get_tree().root.find_children("*", "Node", true, false):
			if node is HatHotService:
				hat_hot_service = node
				break
	if hat_hot_service == null:
		push_error("IgRequestManager: no HatHotService")
		return
	if bus.is_empty():
		var config := get_node_or_null(^"/root/IrisConfig")
		bus = config.get_publish_bus() if config != null else "ig.control"
	_impl = _Impl.new(object_name)
	_impl.owner_node = weakref(self)
	_impl.published.connect(func():
		if verbose:
			print("[IgRequestManager] published %s on %s" % [object_name, bus])
		ready_on_bus.emit())
	_impl.publish_failed.connect(func(e):
		push_error("IgRequestManager: cannot publish %s on %s: %s" % [object_name, bus, e])
		publish_failed.emit(e))
	_impl.publish(bus, {
		"lineOfSightBuses": Array(line_of_sight_buses),
		"lineOfSightResponsesBus": line_of_sight_responses_bus,
	})


func _exit_tree() -> void:
	for key in _persistent.keys():
		_persistent[key].object.unpublish()
	_persistent.clear()
	if _impl != null:
		_impl.unpublish()


## The RequestManager object (to call its methods locally, e.g. from tests).
func get_object() -> SenLocalObjectBase:
	return _impl


## Persistent requests now published: "bus/name" -> request variant dictionary.
func get_persistent_requests() -> Dictionary:
	var out := {}
	for key in _persistent:
		out[key] = _persistent[key].request
	return out


func _process(_delta: float) -> void:
	var frame := Engine.get_process_frames()
	for key in _persistent:
		var p: Dictionary = _persistent[key]
		if frame >= p.next_frame:
			p.next_frame = frame + p.period
			_update_persistent(p)


# -------------------------------------------------------------------------------------------------
# Methods

## requestHatHot: one answer, now.
func request_hat_hot(request: Dictionary) -> Dictionary:
	var result := hat_hot_service.query_request(_plain(request))
	if verbose and not result.valid:
		print("[IgRequestManager] requestHatHot: %s" % result.error)
	return result.to_response_body()


## requestPersistentHatHot: publishes the response object. Returns "" or an error.
func request_persistent_hat_hot(request: Dictionary, information: Dictionary, period: int) -> String:
	request = _plain(request)
	var target_name := str(information.get("name", ""))
	var target_bus := str(information.get("bus", ""))
	if target_name.is_empty() or target_bus.is_empty():
		return "publishInformation needs a name and a bus"
	var key := int(request.get("key", -1))
	var value: Dictionary = request.get("value", {})
	if not request.has("key"):
		var type_name := str(request.get("type", ""))
		key = 0 if type_name.ends_with("GeodeticHatHotRequest") else 1 if type_name.ends_with("EntityHatHotRequest") else -1
	if key != 0 and key != 1:
		return "unknown HatHot request (variant key %d)" % key
	_delete(target_bus, target_name)

	var p := {request = request, period = maxi(period, 1), next_frame = 0, entity = "", points = []}
	var statics := {"request": value}
	if key == 0:
		p.object = SenTerrainRequests.GeodeticHatHotResponseBase.new(target_name)
		p.kind = "geodetic"
	else:
		p.entity = str(value.get("entityName", ""))
		if int(value.get("type", 0)) == SenTerrainRequests.HatHotRequestType.extended:
			p.object = SenTerrainRequests.EntityHatHotExtendedResponseBase.new(target_name)
			p.kind = "extended"
			p.points = _contact_points_for(p.entity)
			statics["contactPointsDef"] = p.points
		else:
			p.object = SenTerrainRequests.EntityHatHotResponseBase.new(target_name)
			p.kind = "entity"
	_update_persistent(p)  # the first answer goes out with the object
	var err: Error = p.object.publish(target_bus, statics)
	if err != OK:
		return "cannot publish %s on %s (error %d)" % [target_name, target_bus, err]
	_persistent["%s/%s" % [target_bus, target_name]] = p
	p.next_frame = Engine.get_process_frames() + p.period
	if verbose:
		print("[IgRequestManager] persistent HAT/HOT %s on %s every %d frames" % [target_name, target_bus, p.period])
	return ""


## deleteRequest. Returns "" or an error.
func delete_request(information: Dictionary) -> String:
	var target_name := str(information.get("name", ""))
	var target_bus := str(information.get("bus", ""))
	if not _delete(target_bus, target_name):
		return "no persistent request %s on %s" % [target_name, target_bus]
	if verbose:
		print("[IgRequestManager] deleted %s on %s" % [target_name, target_bus])
	return ""


func _delete(target_bus: String, target_name: String) -> bool:
	var key := "%s/%s" % [target_bus, target_name]
	if not _persistent.has(key):
		return false
	_persistent[key].object.unpublish()
	_persistent.erase(key)
	return true


func _update_persistent(p: Dictionary) -> void:
	# plain values (the typed setters take SenStruct objects)
	p.object.sen_local.set_property(&"response", hat_hot_service.query_request(p.request).to_response_body())
	if p.kind == "extended":
		var values := []
		for r in hat_hot_service.query_entity_points(p.entity, p.points, SenTerrainRequests.HatHotRequestType.extended):
			values.append(r.to_response_body())
		p.object.sen_local.set_property(&"contactPointsVal", values)


## Contact points of the entity named `entity_name`, from `contact_points` by its class.
func _contact_points_for(entity_name: String) -> Array:
	var entity := hat_hot_service.find_entity(entity_name)
	if entity == null:
		return []
	for qualified_class in entity.lineage:
		if contact_points.has(qualified_class):
			return contact_points[qualified_class].duplicate(true)
	return []


## Typed structs (SenStruct) to plain dictionaries: callers in this process may pass either.
static func _plain(v: Variant) -> Variant:
	if v is SenStruct:
		return v.to_dict()
	if v is Dictionary:
		var out := {}
		for k in v:
			out[k] = _plain(v[k])
		return out
	if v is Array:
		return v.map(_plain)
	return v


## The Sen object: forwards the calls to the node (weak reference: no cycle, freed with the node).
class _Impl extends SenRequestManager.RequestManagerBase:
	var owner_node: WeakRef

	func _node() -> IgRequestManager:
		return owner_node.get_ref() as IgRequestManager if owner_node != null else null

	func _requestHatHot(request: Dictionary):
		var node := _node()
		if node == null:
			return fail("the IG request manager is gone")
		return node.request_hat_hot(request)

	func _requestPersistentHatHot(request: Dictionary, publishInformation: SenRequestManager.PublishInformation, updatePeriod: int):
		var node := _node()
		if node == null:
			return fail("the IG request manager is gone")
		var err := node.request_persistent_hat_hot(request, publishInformation.to_dict(), updatePeriod)
		return fail(err) if not err.is_empty() else null

	func _deleteRequest(information: SenRequestManager.PublishInformation):
		var node := _node()
		if node == null:
			return fail("the IG request manager is gone")
		var err := node.delete_request(information.to_dict())
		return fail(err) if not err.is_empty() else null
