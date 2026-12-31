class_name IgRequestManager
extends Node
## Publishes Iris' ig_interface.RequestManager on Sen and answers the host's HAT/HOT and line of sight queries with
## a HatHotService (and its LineOfSightService):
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
##   requestSegmentLineOfSight(source, destination, materialMask, responseCoordinateSystem) and
##   requestVectorLineOfSight(source, azimuth, elevation, minRange, maxRange, materialMask, responseCoordinateSystem)
##       -> LineOfSightResponseList, answered at once (see LineOfSightService); fail for an unknown entity.
##   ig_interface.LineOfSightSegmentRequest and LineOfSightVectorRequest objects the host publishes (same feed)
##       each answered by a LineOfSightResponse "<request>_response" on `responses_bus`, whose latestResponse is
##       set (and newResponse emitted) every `updatePeriod` frames, from the request as it is then; unpublished
##       with the request.
##   ig_interface.CollisionDetectionRequest objects the host publishes (same feed)
##       each answered by a CollisionDetectionResponse "<request>_response" on `responses_bus`: CollisionRequests, a child.
##   the ig_interface.HostFrame object of the host (same feed): its number goes back in the answers to persistent requests
##       (`answered`), with Iris' own frame and the time.
##   requestSegmentLineOfSightWith, requestVectorLineOfSightWith: the one-off ones with LineOfSightOptions.
##   requestGeoidHeight(lat, lon): from the ellipsoid up to mean sea level (Geoid).
##
## The object name is the one the Unreal IG (SenPlugin) uses, "request_manager". As there, it is published on the
## configurable publish bus (config/sen_configuration.yaml: publishBus, iris.control), next to iris.IrisControl.
## Heights are ellipsoid heights (as HatHotService and the entity positions use) where nothing else is said.

const REQUEST_CLASS := "ig_interface.PersistentHatHotRequest"
const LOS_CLASS := "ig_interface.BaseLineOfSightRequest"
const LOS_SEGMENT_CLASS := "ig_interface.LineOfSightSegmentRequest"
const LOS_VECTOR_CLASS := "ig_interface.LineOfSightVectorRequest"
const HOST_FRAME_CLASS := "ig_interface.HostFrame"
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
## Milliseconds per frame for the standing requests (heights and lines of sight together). Those that do not fit wait for the
## next frame, the longest waiting first, so a host that asks for a thousand answers per frame gets them late instead of making
## every frame long; get_request_stats() and IrisStatus.requests tell how late. 0: no limit.
@export_range(0.0, 50.0, 0.1) var standing_budget_msec := 4.0

## Emitted when the RequestManager is on the bus (or could not be published).
signal ready_on_bus
signal publish_failed(error: String)

## Collision detection.
var collisions: CollisionRequests

var _impl: _Impl
var _subscriptions: Array[SenSubscription] = []
var _external := false
## SenObject id of a host request -> {source: SenObject, name: String, object: SenLocalObjectBase or null,
##   request: Dictionary, period: int, kind: String, entity: String, points: Array, point_type: int, next_frame: int,
##   error: String}
var _persistent := {}
var _changed := {} # ids of standing requests that the host changed since the last frame
## SenObject id of a host line of sight request -> {source: SenObject, name, object: LineOfSightResponseBase,
##   period: int, next_frame: int, error: String}
var _los := {}
## The hosts' ig_interface.HostFrame objects (one is expected; of several the last one that came counts).
var _host_frames: Array[SenObject] = []
var _late := 0 # standing requests that were due this frame and wait for the next
var _late_frames := 0 # the longest that one of them waits now, frames
var _worst_late_frames := 0 # since the last get_request_stats(true)
var _answers := 0 # standing answers since Iris started


func _init() -> void:
	# After the entities have this frame's places (ENTITIES, and GeoViews before it): an answer about an entity holds for the
	# frame that is drawn, not for the one before
	process_priority = IrisOrder.REQUESTS


func _ready() -> void:
	if hat_hot_service == null:
		hat_hot_service = IrisNodes.hat_hot(get_tree())
	if hat_hot_service == null:
		push_error("IgRequestManager: no HatHotService")
		return
	if bus.is_empty():
		bus = IrisNodes.publish_bus()
	if responses_bus.is_empty():
		responses_bus = bus
	collisions = CollisionRequests.new()
	collisions.name = "CollisionRequests"
	collisions.service = CollisionService.new(hat_hot_service)
	collisions.bus = responses_bus
	collisions.verbose = verbose
	add_child(collisions)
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
	# At the end of the frame, see BaseEntityManager._ready
	_open_first.call_deferred()


func _exit_tree() -> void:
	_close()
	for id in _persistent.keys():
		_forget(id)
	for id in _los.keys():
		_forget_los(id)
	if _impl != null:
		_impl.unpublish()


## The RequestManager object (to call its methods locally, e.g. from tests).
func get_object() -> SenLocalObjectBase:
	return _impl


## Persistent line of sight requests answered now: their object names.
func get_line_of_sight_requests() -> PackedStringArray:
	var out := PackedStringArray()
	for id in _los:
		out.append(_los[id].name)
	return out


## Persistent requests answered now: request object name -> request variant dictionary.
func get_persistent_requests() -> Dictionary:
	var out := {}
	for id in _persistent:
		out[_persistent[id].name] = _persistent[id].request
	return out


func _process(_delta: float) -> void:
	var frame := Engine.get_process_frames()
	for id in _changed:
		if _persistent.has(id):
			_apply_request(_persistent[id])
	_changed.clear()
	# Those that are due, the longest due first
	var due: Array = []
	for id in _persistent:
		var p: Dictionary = _persistent[id]
		if p.object != null and frame >= p.next_frame:
			due.append(p)
	for id in _los:
		var l: Dictionary = _los[id]
		if l.object != null and frame >= l.next_frame:
			due.append(l)
	if due.is_empty():
		_late = 0
		_late_frames = 0
		return
	var limited := standing_budget_msec > 0.0 and due.size() > 1
	if limited:
		due.sort_custom(func(a, b): return a.next_frame < b.next_frame)
	var start := Time.get_ticks_usec()
	var budget := int(standing_budget_msec * 1000.0)
	var done := 0
	for r: Dictionary in due:
		if limited and done > 0 and Time.get_ticks_usec() - start >= budget:
			break
		done += 1
		# The period counts from when it was due, so a late answer does not make the next one later still: but never due in the past
		r.next_frame = maxi(r.next_frame + r.period, frame + 1) if r.next_frame > 0 else frame + r.period
		if r.has("request"):
			IrisProfiler.begin(&"Requests: standing heights")
			_update_persistent(r)
		else:
			IrisProfiler.begin(&"Requests: standing lines of sight")
			_update_los(r)
		IrisProfiler.end()
	_answers += done
	_late = due.size() - done
	_late_frames = frame - int(due[done].next_frame) + 1 if _late > 0 else 0
	_worst_late_frames = maxi(_worst_late_frames, _late_frames)


## How the standing requests are kept up with: {standing: how many there are, late: those that were due in the last frame and
## wait (standing_budget_msec), late_frames: the longest that one waits now, worst_late_frames: the longest since the last call
## with `reset`, answers: standing answers since Iris started}.
func get_request_stats(reset := false) -> Dictionary:
	var stats := {"standing": _persistent.size() + _los.size(), "late": _late, "late_frames": _late_frames,
		"worst_late_frames": _worst_late_frames, "answers": _answers}
	if reset:
		_worst_late_frames = _late_frames
	return stats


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


func _open_first() -> void:
	if is_inside_tree() and not _external and _subscriptions.is_empty():
		_open()


func _open() -> void:
	var sen := get_node_or_null(^"/root/Sen") as SenClient
	if sen == null or requests_bus.is_empty():
		return
	for request_class in [REQUEST_CLASS, LOS_CLASS, CollisionRequests.REQUEST_CLASS, HOST_FRAME_CLASS]:
		var subscription := sen.open("SELECT %s FROM %s" % [request_class, requests_bus])
		subscription.object_added.connect(_on_object_added)
		subscription.object_removed.connect(_on_object_removed)
		subscription.error.connect(func(message): push_error("IgRequestManager: %s" % message))
		_subscriptions.append(subscription)
		for obj in subscription.get_objects():
			_on_object_added(obj)


func _close() -> void:
	for subscription in _subscriptions:
		subscription.object_added.disconnect(_on_object_added)
		subscription.object_removed.disconnect(_on_object_removed)
		for obj in subscription.get_objects():
			_on_object_removed(obj)
		if subscription.is_open():
			subscription.close()
	_subscriptions.clear()


func _on_object_added(obj: SenObject) -> void:
	var id := obj.get_id()
	if obj.is_a(LOS_SEGMENT_CLASS) or obj.is_a(LOS_VECTOR_CLASS):
		_add_los(obj)
		return
	if obj.is_a(HOST_FRAME_CLASS):
		if not obj in _host_frames:
			_host_frames.append(obj)
		return
	if obj.is_a(CollisionRequests.REQUEST_CLASS):
		if collisions != null:
			collisions.add(obj)
		return
	if _persistent.has(id) or not obj.is_a(REQUEST_CLASS):
		return
	var request_name := obj.get_name() if not obj.get_name().is_empty() else obj.get_local_name()
	var p := {source = obj, name = request_name, object = null, request = {}, period = 1, kind = "", entity = "",
		points = [], point_type = SenTerrainRequests.HatHotRequestType.extended, next_frame = 0, error = ""}
	_persistent[id] = p
	obj.property_changed.connect(_on_request_changed.bind(id))
	_apply_request(p)
	# The first answer went out with the object, before the entities moved in this frame: the next one comes in this frame too
	p.next_frame = 0


func _on_object_removed(obj: SenObject) -> void:
	_forget(obj.get_id())
	_forget_los(obj.get_id())
	_host_frames.erase(obj)
	if collisions != null:
		collisions.remove(obj.get_id())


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
	_changed[id] = true


## Reads the host's request and answers it: publishes the response object (again, when its class or its contact
## points change), or updates the published one.
func _apply_request(p: Dictionary) -> void:
	var raw: Variant = plain(p.source.get_property(&"request"))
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
# Host line of sight request objects

func _add_los(obj: SenObject) -> void:
	var id := obj.get_id()
	if _los.has(id):
		return
	var request_name := obj.get_name() if not obj.get_name().is_empty() else obj.get_local_name()
	var l := {source = obj, name = request_name, object = null, period = 1, next_frame = 0, error = ""}
	_los[id] = l
	obj.property_changed.connect(_on_los_changed.bind(id))
	var response_name: String = request_name + RESPONSE_SUFFIX
	l.object = SenLineOfSightRequests.LineOfSightResponseBase.new(response_name)
	l.period = maxi(int(obj.get_property(&"updatePeriod")), 1)
	_update_los(l, false)  # the first answer goes out with the object
	var err: Error = l.object.publish(responses_bus, {"requestName": request_name})
	if err != OK:
		push_error("IgRequestManager: cannot publish %s on %s (error %d)" % [response_name, responses_bus, err])
		l.object = null
		return
	l.next_frame = 0 # (as for the heights: again in this frame, after the entities moved)
	if verbose:
		print("[IgRequestManager] persistent line of sight %s: %s on %s every %d frames" % [request_name, response_name, responses_bus, l.period])


func _forget_los(id: int) -> void:
	if not _los.has(id):
		return
	var l: Dictionary = _los[id]
	if is_instance_valid(l.source) and l.source.property_changed.is_connected(_on_los_changed):
		l.source.property_changed.disconnect(_on_los_changed)
	if l.object != null:
		l.object.unpublish()
	_los.erase(id)
	if verbose:
		print("[IgRequestManager] persistent line of sight %s removed" % l.name)


## The host changed its request: answered again with the next frame, once for everything it changed.
func _on_los_changed(_property: StringName, _value: Variant, id: int) -> void:
	if not _los.has(id):
		return
	var l: Dictionary = _los[id]
	l.period = maxi(int(l.source.get_property(&"updatePeriod")), 1)
	l.next_frame = 0


## Answers the request as it is now: latestResponse, and newResponse (`emit`).
func _update_los(l: Dictionary, emit := true) -> void:
	var src: SenObject = l.source
	var mask: Dictionary = plain(src.get_property(&"materialMask"))
	var coordinates := int(src.get_property(&"responseCoordinateSystem"))
	var extended := bool(src.get_property(&"extended"))
	var source: Dictionary = plain(src.get_property(&"source"))
	var options := LineOfSightService.Options.new()
	options.height_reference = int(src.get_property(&"heightReference"))
	options.all_surfaces = bool(src.get_property(&"allSurfaces"))
	options.minimum_opacity = float(src.get_property(&"minimumOpacity"))
	var answer: Dictionary
	if src.is_a(LOS_SEGMENT_CLASS):
		options.hit_destination_entity = bool(src.get_property(&"hitDestinationEntity"))
		answer = hat_hot_service.line_of_sight.segment(source, plain(src.get_property(&"destination")), mask,
			coordinates, extended, l.name, options)
	else:
		answer = hat_hot_service.line_of_sight.vector(source, float(src.get_property(&"azimuth")),
			float(src.get_property(&"elevation")), float(src.get_property(&"minRange")),
			float(src.get_property(&"maxRange")), mask, coordinates, extended, l.name, options)
	l.object.sen_local.set_property(&"answered", _answered())
	var error := str(answer.get("error", ""))
	if error != l.error and not error.is_empty():
		push_warning("IgRequestManager: line of sight %s: %s" % [l.name, error])
	l.error = error
	var response: Array = answer.get("response", [])
	l.object.sen_local.set_property(&"latestResponse", response)
	if emit:
		l.object.emit_newResponse(response)


# -------------------------------------------------------------------------------------------------
# Methods

## requestHatHot: one answer, now.
func request_hat_hot(request: Dictionary) -> Dictionary:
	IrisProfiler.begin(&"Requests: heights asked")
	var result := hat_hot_service.query_request(plain(request))
	IrisProfiler.end()
	if verbose and not result.valid:
		print("[IgRequestManager] requestHatHot: %s" % result.error)
	return result.to_response_body()


## requestSegmentLineOfSight / requestVectorLineOfSight: one answer, now. {"response": Array} or {"error": String}.
func request_segment_line_of_sight(source: Dictionary, destination: Dictionary, mask: Dictionary,
		coordinates: int, extended := false, options: LineOfSightService.Options = null) -> Dictionary:
	IrisProfiler.begin(&"Requests: lines of sight asked")
	var answer: Dictionary = hat_hot_service.line_of_sight.segment(plain(source), plain(destination), plain(mask), coordinates,
		extended, "", options)
	IrisProfiler.end()
	return answer


func request_vector_line_of_sight(source: Dictionary, azimuth: float, elevation: float, min_range: float,
		max_range: float, mask: Dictionary, coordinates: int, extended := false,
		options: LineOfSightService.Options = null) -> Dictionary:
	IrisProfiler.begin(&"Requests: lines of sight asked")
	var answer: Dictionary = hat_hot_service.line_of_sight.vector(plain(source), azimuth, elevation, min_range, max_range,
		plain(mask), coordinates, extended, "", options)
	IrisProfiler.end()
	return answer


## ig_interface.LineOfSightOptions as the service takes them.
static func _options(o: Dictionary) -> LineOfSightService.Options:
	var out := LineOfSightService.Options.new()
	out.height_reference = int(o.heightReference)
	out.all_surfaces = bool(o.allSurfaces)
	out.minimum_opacity = float(o.minimumOpacity)
	out.hit_destination_entity = bool(o.hitDestinationEntity)
	return out


## ig_interface.AnswerFrame of an answer made now.
func _answered() -> Dictionary:
	var host: Variant = _host_frames.back().get_property(&"frame") if not _host_frames.is_empty() else null
	return {"igFrame": Engine.get_process_frames() & 0xFFFFFFFF, "hostFrame": host, "time": int(Time.get_unix_time_from_system() * 1e9)}


func _update_persistent(p: Dictionary) -> void:
	p.object.sen_local.set_property(&"answered", _answered())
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
static func plain(v: Variant) -> Variant:
	if v is SenStruct:
		return v.to_dict()
	if v is Dictionary:
		var out := {}
		for k in v:
			out[k] = plain(v[k])
		return out
	if v is Array:
		return v.map(plain)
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

	func _requestSegmentLineOfSight(source: Dictionary, destination: Dictionary, materialMask: SenLineOfSightRequests.MaterialMask, responseCoordinateSystem: SenBasicTypes.CoordinateSystemType):
		var node := _node()
		if node == null:
			return fail("the IG request manager is gone")
		var answer := node.request_segment_line_of_sight(source, destination, materialMask.to_dict(), responseCoordinateSystem)
		return fail(answer.error) if answer.has("error") else answer.response

	func _requestSegmentLineOfSightWith(source: Dictionary, destination: Dictionary, options: SenLineOfSightRequests.LineOfSightOptions):
		var node := _node()
		if node == null:
			return fail("the IG request manager is gone")
		var o := options.to_dict()
		var answer := node.request_segment_line_of_sight(source, destination, o.materialMask, o.responseCoordinateSystem, o.extended, IgRequestManager._options(o))
		return fail(answer.error) if answer.has("error") else answer.response

	func _requestVectorLineOfSightWith(source: Dictionary, azimuth: float, elevation: float, minRange: float, maxRange: float, options: SenLineOfSightRequests.LineOfSightOptions):
		var node := _node()
		if node == null:
			return fail("the IG request manager is gone")
		var o := options.to_dict()
		var answer := node.request_vector_line_of_sight(source, azimuth, elevation, minRange, maxRange, o.materialMask, o.responseCoordinateSystem, o.extended, IgRequestManager._options(o))
		return fail(answer.error) if answer.has("error") else answer.response

	func _requestGeoidHeight(lat: float, lon: float):
		return Geoid.height(lat, lon)

	func _requestVectorLineOfSight(source: Dictionary, azimuth: float, elevation: float, minRange: float, maxRange: float, materialMask: SenLineOfSightRequests.MaterialMask, responseCoordinateSystem: SenBasicTypes.CoordinateSystemType):
		var node := _node()
		if node == null:
			return fail("the IG request manager is gone")
		var answer := node.request_vector_line_of_sight(source, azimuth, elevation, minRange, maxRange, materialMask.to_dict(), responseCoordinateSystem)
		return fail(answer.error) if answer.has("error") else answer.response
