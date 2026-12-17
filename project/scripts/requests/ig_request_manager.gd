class_name IgRequestManager
extends Node
## Publishes Iris' ig_interface.RequestManager on Sen and answers the host's HAT/HOT queries with a HatHotService:
##
##   requestHatHot(request) -> HatHotResponseBody
##       answered at once, from the terrain loaded now (see HatHotService).
##   ig_interface.PersistentHatHotRequest objects the host publishes (found on `requests_bus`, or through
##       IrisSenControl's queries, see set_external_feed)
##       each answered by a GeodeticHatHotResponse, EntityHatHotResponse or, for an entity request with model points
##       (the EntityHatHotRequest's modelPoints, else for an extended request `contact_points`),
##       EntityHatHotExtendedResponse,
##       named "<request>_response" on `responses_bus` (the RequestManager's requestsResponsesBus), whose `response`
##       (and `contactPointsVal`, each point answered with the request's type) is updated every `updatePeriod`
##       frames of the IG (as CIGI's update period). When the host changes the request, the response answers the new
##       one at once (published again when its class or the model points change); when the host removes it, the
##       response is unpublished.
## The line-of-sight methods are not implemented yet: calls to them fail with "not implemented", and line-of-sight
## request objects are not answered.
##
## The object name is the one the Unreal IG (SenPlugin) uses, "request_manager". As there, it is published on the
## configurable publish bus (config/sen_configuration.yaml: publishBus, iris.control), next to iris.IrisControl.
## Heights are ellipsoid heights (as HatHotService and the entity positions use).

const REQUEST_CLASS := "ig_interface.PersistentHatHotRequest"
const RESPONSE_SUFFIX := "_response"

## Answers the queries.
@export var hat_hot_service: HatHotService
## Name and bus of the published RequestManager ("" = IrisConfig's publish bus; set to it at _ready).
@export var object_name := "request_manager"
@export var bus := ""
## Bus of the response objects (the RequestManager's requestsResponsesBus; "" = `bus`, set to it at _ready).
@export var responses_bus := ""
## Sen bus the host publishes its persistent requests on, while no external feed gives them (set_external_feed).
@export var requests_bus := "ig.env"
## Contact points (EntityHatHotExtendedResponse.contactPointsDef) by entity class, most specific class first:
## class -> Array of {name, x, y, z} (metres in the body frame: x right, y forward, z up). Empty: none.
@export var contact_points: Dictionary[String, Array] = {}
@export var verbose := true

## Emitted when the RequestManager is on the bus (or could not be published).
signal ready_on_bus
signal publish_failed(error: String)

var _impl: _Impl
var _subscription: SenSubscription
var _external := false
## SenObject id of a host request -> {source: SenObject, name: String, object: SenLocalObjectBase or null,
##   request: Dictionary, period: int, kind: String, entity: String, points: Array, point_type: int, next_frame: int,
##   error: String}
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
	if responses_bus.is_empty():
		responses_bus = bus
	_impl = _Impl.new(object_name)
	_impl.owner_node = weakref(self)
	_impl.published.connect(func():
		if verbose:
			print("[IgRequestManager] published %s on %s" % [object_name, bus])
		ready_on_bus.emit())
	_impl.publish_failed.connect(func(e):
		push_error("IgRequestManager: cannot publish %s on %s: %s" % [object_name, bus, e])
		publish_failed.emit(e))
	_impl.publish(bus, {"requestsResponsesBus": responses_bus})
	if not _external:
		_open()


func _exit_tree() -> void:
	_close()
	for id in _persistent.keys():
		_forget(id)
	if _impl != null:
		_impl.unpublish()


## The RequestManager object (to call its methods locally, e.g. from tests).
func get_object() -> SenLocalObjectBase:
	return _impl


## Persistent requests answered now: request object name -> request variant dictionary.
func get_persistent_requests() -> Dictionary:
	var out := {}
	for id in _persistent:
		out[_persistent[id].name] = _persistent[id].request
	return out


func _process(_delta: float) -> void:
	var frame := Engine.get_process_frames()
	for id in _persistent:
		var p: Dictionary = _persistent[id]
		if p.object != null and frame >= p.next_frame:
			p.next_frame = frame + p.period
			_update_persistent(p)


# -------------------------------------------------------------------------------------------------
# Host request objects

## Stops subscribing to `requests_bus` on its own: the objects come from add_object() / remove_object()
## (IrisSenControl routes the objects of its queries here).
func set_external_feed(on: bool) -> void:
	if on == _external:
		return
	_external = on
	_close()
	if not on and is_node_ready():
		_open()


## An object from an external feed (ignored unless it is a persistent request).
func add_object(obj: SenObject) -> void:
	_on_object_added(obj)


func remove_object(obj: SenObject) -> void:
	_on_object_removed(obj)


func _open() -> void:
	var sen := get_node_or_null(^"/root/Sen") as SenClient
	if sen == null or requests_bus.is_empty():
		return
	_subscription = sen.open("SELECT %s FROM %s" % [REQUEST_CLASS, requests_bus])
	_subscription.object_added.connect(_on_object_added)
	_subscription.object_removed.connect(_on_object_removed)
	_subscription.error.connect(func(message): push_error("IgRequestManager: %s" % message))
	for obj in _subscription.get_objects():
		_on_object_added(obj)


func _close() -> void:
	if _subscription == null:
		return
	_subscription.object_added.disconnect(_on_object_added)
	_subscription.object_removed.disconnect(_on_object_removed)
	for obj in _subscription.get_objects():
		_on_object_removed(obj)
	if _subscription.is_open():
		_subscription.close()
	_subscription = null


func _on_object_added(obj: SenObject) -> void:
	var id := obj.get_id()
	if _persistent.has(id) or not obj.is_a(REQUEST_CLASS):
		return
	var request_name := obj.get_name() if not obj.get_name().is_empty() else obj.get_local_name()
	var p := {source = obj, name = request_name, object = null, request = {}, period = 1, kind = "", entity = "",
		points = [], point_type = SenTerrainRequests.HatHotRequestType.extended, next_frame = 0, error = ""}
	_persistent[id] = p
	obj.property_changed.connect(_on_request_changed.bind(id))
	_apply_request(p)


func _on_object_removed(obj: SenObject) -> void:
	_forget(obj.get_id())


func _forget(id: int) -> void:
	if not _persistent.has(id):
		return
	var p: Dictionary = _persistent[id]
	if is_instance_valid(p.source) and p.source.property_changed.is_connected(_on_request_changed):
		p.source.property_changed.disconnect(_on_request_changed)
	_unpublish_response(p)
	_persistent.erase(id)
	if verbose:
		print("[IgRequestManager] persistent HAT/HOT %s removed" % p.name)


func _on_request_changed(_property: StringName, _value: Variant, id: int) -> void:
	if _persistent.has(id):
		_apply_request(_persistent[id])


## Reads the host's request and answers it: publishes the response object (again, when its class or its contact
## points change), or updates the published one.
func _apply_request(p: Dictionary) -> void:
	var raw: Variant = _plain(p.source.get_property(&"request"))
	var request: Dictionary = raw if raw is Dictionary else {}
	p.request = request
	p.period = maxi(int(p.source.get_property(&"updatePeriod")), 1)
	var key := int(request.get("key", -1))
	var value: Dictionary = request.get("value", {}) if request.get("value") is Dictionary else {}
	if not request.has("key"):
		var type_name := str(request.get("type", ""))
		key = 0 if type_name.ends_with("GeodeticHatHotRequest") else 1 if type_name.ends_with("EntityHatHotRequest") else -1
	if key != 0 and key != 1:
		var error := "unknown HatHot request (variant key %d)" % key
		if error != p.error:
			push_warning("IgRequestManager: %s: %s" % [p.name, error])
		p.error = error
		_unpublish_response(p)
		return
	p.error = ""

	var kind := "geodetic"
	var entity := ""
	var points := []
	var request_type := int(value.get("type", 0))
	var host_points: Variant = value.get("modelPoints")
	if key == 1:
		entity = str(value.get("entityName", ""))
		kind = "entity"
		if host_points is Array:
			kind = "extended"  # the host's model points
			points = host_points
		elif request_type == SenTerrainRequests.HatHotRequestType.extended:
			kind = "extended"
			points = _contact_points_for(entity)
	p.point_type = request_type
	if p.object != null and kind == p.kind and points == p.points:
		p.entity = entity
		p.object.sen_local.set_property(&"request", value)
		_update_persistent(p)
		p.next_frame = Engine.get_process_frames() + p.period
		return

	_unpublish_response(p)
	p.kind = kind
	p.entity = entity
	p.points = points
	var response_name: String = p.name + RESPONSE_SUFFIX
	match kind:
		"geodetic":
			p.object = SenTerrainRequests.GeodeticHatHotResponseBase.new(response_name)
		"entity":
			p.object = SenTerrainRequests.EntityHatHotResponseBase.new(response_name)
		_:
			p.object = SenTerrainRequests.EntityHatHotExtendedResponseBase.new(response_name)
	var statics := {"requestName": p.name}
	if kind == "extended":
		statics["contactPointsDef"] = points
	p.object.sen_local.set_property(&"request", value)
	_update_persistent(p)  # the first answer goes out with the object
	var err: Error = p.object.publish(responses_bus, statics)
	if err != OK:
		push_error("IgRequestManager: cannot publish %s on %s (error %d)" % [response_name, responses_bus, err])
		p.object = null
		return
	p.next_frame = Engine.get_process_frames() + p.period
	if verbose:
		print("[IgRequestManager] persistent HAT/HOT %s: %s on %s every %d frames" % [p.name, response_name, responses_bus, p.period])


func _unpublish_response(p: Dictionary) -> void:
	if p.object != null:
		p.object.unpublish()
		p.object = null
	p.kind = ""


# -------------------------------------------------------------------------------------------------
# Methods

## requestHatHot: one answer, now.
func request_hat_hot(request: Dictionary) -> Dictionary:
	var result := hat_hot_service.query_request(_plain(request))
	if verbose and not result.valid:
		print("[IgRequestManager] requestHatHot: %s" % result.error)
	return result.to_response_body()


func _update_persistent(p: Dictionary) -> void:
	# plain values (the typed setters take SenStruct objects)
	p.object.sen_local.set_property(&"response", hat_hot_service.query_request(p.request).to_response_body())
	if p.kind == "extended":
		var values := []
		for r in hat_hot_service.query_entity_points(p.entity, p.points, p.point_type):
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
