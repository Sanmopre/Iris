class_name IrisPerformanceHost
extends Node
## The other side of Iris in the performance test: publishes entities, views and requests on Sen as a simulation host
## does, and measures how long Iris takes to answer. The test starts it as a second process (`Iris --headless --
## --performance-host=<port>`), so that everything goes through Sen's network and none of its work slows Iris down. Without
## that process (`in_process`) it runs inside Iris, and its own time shows up as "Test".
##
## Commands and answers are dictionaries, one per line of JSON on a local TCP connection: {"id", "do", ...} -> {"id", ...}.

const AIRCRAFT := {"entityKind": 1, "domain": 2, "countryCode": 225, "category": 1, "subcategory": 0, "specific": 0, "extra": 0}
const ALL_MATERIALS := {"object": true, "building": true, "biomeTree": true, "biomeBush": true, "solidGround": true,
	"water": true, "particle": true, "dynamicObject": true, "streamedObject": true, "softGround": true}
const ANSWER_SECONDS := 10.0

static var wanted_port := -1

## The buses of this test: with its number, as two tests on one network would see each other's objects.
var bus := ""
var clock_bus := ""

var _socket: StreamPeerTCP
var _text := ""
var _aircraft: Array = []  # {object, phase, radius, height, next}
var _requests: Array = []
var _views: Array = []
var _clock: SenLocalObjectBase
var _next_clock := 0
var _manager: SenObject
var _subscriptions := {}
var _place := {}
var _rate := 20.0
var _sent := 0
var _count := 0


## In the host's process, before the scene is loaded: an empty scene in the place of Iris' own.
static func arm() -> bool:
	var given = IrisSpeedTest.option("--performance-host")
	if given == null:
		return false
	wanted_port = int(given)
	var scene := PackedScene.new()
	var node := Node.new()
	node.name = "Main"
	scene.pack(node)
	node.free()
	scene.take_over_path("res://main.tscn")
	ProjectSettings.set_meta(&"iris_performance_host_scene", scene)  # kept, or the real one would be loaded
	return true


func _ready() -> void:
	name = "IrisPerformanceHost"
	use(wanted_port)
	if wanted_port > 0:
		Engine.max_fps = 250
		_socket = StreamPeerTCP.new()
		_socket.connect_to_host("127.0.0.1", wanted_port)


func use(number: int) -> void:
	bus = "iris.performance_%d" % number
	clock_bus = "iris.performance_clock_%d" % number


func _process(_delta: float) -> void:
	if _socket != null:
		_listen()
	_fly()
	var now := Time.get_ticks_msec()
	if _clock != null and now >= _next_clock:
		_next_clock = now + 50
		_clock.sensorObject = "%.6f" % Time.get_unix_time_from_system()


func _listen() -> void:
	_socket.poll()
	var status := _socket.get_status()
	if status == StreamPeerTCP.STATUS_CONNECTING:
		return
	if status != StreamPeerTCP.STATUS_CONNECTED:
		get_tree().quit()  # Iris is gone
		return
	var n := _socket.get_available_bytes()
	if n > 0:
		_text += _socket.get_utf8_string(n)
	while "\n" in _text:
		var line := _text.get_slice("\n", 0)
		_text = _text.substr(line.length() + 1)
		_answer(line)


func _answer(line: String) -> void:
	var command = JSON.parse_string(line)
	if not command is Dictionary:
		return
	if command.do == "quit":
		get_tree().quit()
		return
	var out: Dictionary = await run(command)
	out["id"] = command.id
	_socket.put_data((JSON.stringify(out) + "\n").to_utf8_buffer())


## Carries out a command; what it measured.
func run(command: Dictionary) -> Dictionary:
	var sen := get_node_or_null(^"/root/Sen") as SenClient
	if sen == null or not sen.is_running():
		return {"error": "the Sen kernel of the host is not running"}
	match command.do:
		"hello":
			return {"process": OS.get_process_id()}
		"find":
			return await _find_iris(sen)
		"entities":
			return await _set_entities(command)
		"sent":
			return {"updates": _sent, "seconds": Time.get_ticks_usec() / 1e6}
		"clock":
			return _set_clock(command.on)
		"requests":
			return await _call_iris(command)
		"persistent":
			return _set_persistent(command)
		"views":
			return _set_views(command)
	return {"error": "unknown command %s" % command.do}


# ------------------------------------------------------------------------------------------------- entities

## Aircraft in circles over a point: {count, rate (updates per second and aircraft), lat, lon, h}.
func _set_entities(command: Dictionary) -> Dictionary:
	var from := Time.get_ticks_usec()
	_rate = float(command.get("rate", 20.0))
	if command.has("lat"):
		var lat := deg_to_rad(float(command.lat))
		var lon := deg_to_rad(float(command.lon))
		_place = {"centre": CesiumGeoreference.lla_to_ecef(command.lat, command.lon, command.h),
			"east": Vector3(-sin(lon), cos(lon), 0.0), "north": Vector3(-sin(lat) * cos(lon), -sin(lat) * sin(lon), cos(lat)),
			"up": Vector3(cos(lat) * cos(lon), cos(lat) * sin(lon), sin(lat))}
	var count := int(command.count)
	while _aircraft.size() > count:
		_aircraft.pop_back().object.unpublish()
	while _aircraft.size() < count:
		var i := _aircraft.size()
		_count += 1
		var call_sign := "PERF%04d" % i
		var object := SenRprPhysicalV20.AircraftBase.new("performance_%d" % _count)
		# rings of 40, a kilometre up and a few hundred metres apart
		var a := {"object": object, "phase": i * 2.399963, "radius": 500.0 + 220.0 * (i / 40), "height": 250.0 + 45.0 * (i % 17), "next": i * 1000.0 / maxf(_rate, 0.1) / maxf(count, 1.0)}
		object.spatial = _spatial(a, 0.0)
		object.publish(bus, {"entityType": AIRCRAFT, "alternateEntityType": AIRCRAFT,
			"entityIdentifier": {"federateIdentifier": {"siteID": 78, "applicationID": 78}, "entityNumber": _count % 65535},
			"marking": {"markingEncodingType": 1, "markingData": Array(call_sign.to_ascii_buffer())}})
		_aircraft.append(a)
	return {"count": count, "publish_ms": (Time.get_ticks_usec() - from) / 1000.0, "at": Time.get_unix_time_from_system()}


func _fly() -> void:
	if _aircraft.is_empty() or _rate <= 0.0:
		return
	var now := Time.get_ticks_msec()
	var step := 1000.0 / _rate
	for a in _aircraft:
		if now >= a.next:
			a.next = maxf(a.next + step, now - step)
			a.object.spatial = _spatial(a, now / 1000.0)
			_sent += 1


func _spatial(a: Dictionary, t: float) -> Dictionary:
	var angle: float = a.phase + t * 180.0 / a.radius
	var out: Vector3 = _place.east * cos(angle) + _place.north * sin(angle)
	var forward: Vector3 = _place.north * cos(angle) - _place.east * sin(angle)
	var at: Vector3 = out * a.radius + _place.up * a.height
	var down: Vector3 = -_place.up
	var right := down.cross(forward).normalized()
	var velocity := forward * 180.0
	return {"key": 1, "type": "", "value": {"isFrozen": false,
		"worldLocation": {"x": _place.centre[0] + at.x, "y": _place.centre[1] + at.y, "z": _place.centre[2] + at.z},
		"orientation": {"psi": atan2(forward.y, forward.x), "theta": -asin(clampf(forward.z, -1.0, 1.0)), "phi": atan2(right.z, down.z)},
		"velocityVector": {"xVelocity": velocity.x, "yVelocity": velocity.y, "zVelocity": velocity.z}}}


## An object (a view on a bus of its own, that nobody draws) whose text is the time it was written, 20 times a second: Iris reads how old it is when it arrives.
func _set_clock(on: bool) -> Dictionary:
	if on and _clock == null:
		_clock = SenView.FreeViewBase.new("performance_clock")
		_clock.publish(clock_bus)
	elif not on and _clock != null:
		_clock.unpublish()
		_clock = null
	return {}


# ------------------------------------------------------------------------------------------------- requests

func _find_iris(sen: SenClient) -> Dictionary:
	if _manager != null and is_instance_valid(_manager):
		return {}
	var config := get_node(^"/root/IrisConfig")
	var query := "SELECT ig_interface.RequestManager FROM %s" % config.get_publish_bus()
	if not _subscriptions.has(query):
		_subscriptions[query] = sen.open(query)
	var until := Time.get_ticks_msec() + 20000
	while Time.get_ticks_msec() < until:
		for o in _subscriptions[query].get_objects():
			_manager = o
			return {}
		await get_tree().process_frame
	return {"error": "Iris was not found on Sen"}


## Asks Iris for heights ("height") or lines of sight ("sight"): {what, count, together, points: [[lat, lon, h], ...]}.
## `together` calls wait for their answers at a time. Returns the milliseconds of each call, and of all.
func _call_iris(command: Dictionary) -> Dictionary:
	if _manager == null:
		return {"error": "Iris was not found on Sen"}
	var state := {"sent": 0, "done": 0, "failed": 0, "ms": []}
	var count := int(command.count)
	var from := Time.get_ticks_usec()
	var last := from
	while state.done < count:
		while state.sent < count and state.sent - state.done < int(command.together):
			_one_call(command, state)
		var before: int = state.done
		await get_tree().process_frame
		if state.done > before:
			last = Time.get_ticks_usec()
		elif Time.get_ticks_usec() - last > ANSWER_SECONDS * 1e6:
			return {"error": "%d of %d calls were not answered" % [count - state.done, count], "ms": state.ms}
	return {"ms": state.ms, "failed": state.failed, "seconds": (Time.get_ticks_usec() - from) / 1e6}


func _one_call(command: Dictionary, state: Dictionary) -> void:
	var p: Array = command.points[state.sent % command.points.size()]
	state.sent += 1
	var from := Time.get_ticks_usec()
	var c: SenCall
	if command.what == "height":
		c = _manager.call_method("requestHatHot", [_height_request(p)])
	else:
		c = _manager.call_method("requestVectorLineOfSight", [_source(p), float(state.sent * 37 % 360 - 180), -30.0, 0.0, 5000.0, ALL_MATERIALS, 0])
	await c.completed
	state.ms.append(snappedf((Time.get_ticks_usec() - from) / 1000.0, 0.001))
	state.done += 1
	if not c.ok:
		state.failed += 1


static func _height_request(p: Array) -> Dictionary:
	return {"type": "ig_interface.GeodeticHatHotRequest", "value": {"source": {"lat": p[0], "lon": p[1], "alt": p[2]}, "type": 2, "heightReference": null}}


static func _source(p: Array) -> Dictionary:
	return {"key": 0, "value": {"position": {"lat": p[0], "lon": p[1], "alt": p[2]}, "orientation": {"yaw": 0.0, "pitch": 0.0, "roll": 0.0}}}


## Requests that Iris answers again every frame: {height, sight: how many of each, points}.
func _set_persistent(command: Dictionary) -> Dictionary:
	for r in _requests:
		r.unpublish()
	_requests.clear()
	for i in int(command.height):
		_count += 1
		var r := SenTerrainRequests.PersistentHatHotRequestBase.new("performance_height_%d" % _count)
		r.sen_local.set_property("request", _height_request(command.points[i % command.points.size()]))
		r.updatePeriod = 1
		r.publish(bus)
		_requests.append(r)
	for i in int(command.sight):
		_count += 1
		var r := SenLineOfSightRequests.LineOfSightVectorRequestBase.new("performance_sight_%d" % _count)
		var values := {"source": _source(command.points[i % command.points.size()]), "materialMask": ALL_MATERIALS, "azimuth": float(i * 37 % 360 - 180),
			"elevation": -30.0, "minRange": 0.0, "maxRange": 5000.0, "responseCoordinateSystem": 0, "extended": true}
		for property in values:
			r.sen_local.set_property(property, values[property])
		r.updatePeriod = 1
		r.publish(bus)
		_requests.append(r)
	return {"count": _requests.size()}


# ------------------------------------------------------------------------------------------------- views

## Cameras for Iris to draw: {views: [{lat, lon, h, heading, pitch}, ...]}.
func _set_views(command: Dictionary) -> Dictionary:
	for v in _views:
		v.unpublish()
	_views.clear()
	for v in command.views:
		_count += 1
		var view := SenView.FreeViewBase.new("performance_view_%d" % _count)
		view.sen_local.set_property("position", {"lat": v.lat, "lon": v.lon, "alt": v.h})
		view.sen_local.set_property("orientation", {"yaw": v.heading, "pitch": v.pitch, "roll": 0.0})
		view.publish(bus)
		_views.append(view)
	return {"count": _views.size()}
