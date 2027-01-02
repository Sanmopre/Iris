extends "res://tests/demo_hat_hot.gd"
## Demo of collision detection in debug mode, in a street of Madrid (La Latina): this script publishes, as a host would,
##   COL-CAR     a car that drives up to a wall and back, with segments (feelers) out of its front, its sides, its
##               corners and down to the road, and a box around it
##   COL-PARKED  a car beside its way, with a box of its own
##   gate        a sphere at a place on the map, over the car's way
## each with a CollisionDetectionRequest, and Iris draws them: white, red while they touch something. The readout lists what
## the response of the car says.
##   godot --path project -s res://tests/demo_collisions.gd --resolution 1600x900 -- [lat=<deg>] [lon=<deg>] [heading=<deg>] [shots=<dir>]
## The wall is the first one from that place in that direction. shots: saves a picture away from the wall, one beside the other car and one at the wall, and quits.

const CAR := "COL-CAR"
const PARKED := "COL-PARKED"
## A place with room, and the direction from it to the wall (degrees from north)
const PLACE := Vector2(40.41150, -3.71020)
const HEADING := 0.0
const ALL := {"object": true, "building": true, "biomeTree": true, "biomeBush": true, "solidGround": true,
	"water": true, "particle": true, "dynamicObject": true, "streamedObject": true, "softGround": true}
## Where the car's reference point is from the wall: farthest and nearest (m).
const FAR := 12.0
const NEAR := 2.0
## Feelers of the car: name, start, end (x forward, y right, z up).
const FEELERS := [
	["front", Vector3(2.0, 0.0, 0.6), Vector3(3.6, 0.0, 0.6)],
	["front left", Vector3(1.9, -0.6, 0.6), Vector3(3.2, -1.7, 0.6)],
	["front right", Vector3(1.9, 0.6, 0.6), Vector3(3.2, 1.7, 0.6)],
	["left", Vector3(0.0, -0.8, 0.7), Vector3(0.0, -2.0, 0.7)],
	["right", Vector3(0.0, 0.8, 0.7), Vector3(0.0, 2.0, 0.7)],
	["rear", Vector3(-2.0, 0.0, 0.6), Vector3(-3.4, 0.0, 0.6)],
	["road", Vector3(0.0, 0.0, 0.5), Vector3(0.0, 0.0, -0.4)],
]

var _hosts: Array[SenLocalObjectBase] = [] # kept while the demo runs
var _cars := {}
var _service: HatHotService
var _wall := {} # position (ECEF), towards (ECEF), side (ECEF): of the way to it
var _answers: SenSubscription


func run() -> void:
	var options := {}
	for arg in OS.get_cmdline_user_args():
		var parts := arg.split("=", true, 1)
		options[parts[0]] = parts[1] if parts.size() > 1 else ""
	var lat := float(options.get("lat", PLACE.x))
	var lon := float(options.get("lon", PLACE.y))
	var heading := deg_to_rad(float(options.get("heading", HEADING)))
	var shots: String = options.get("shots", "")
	var main: Node = load("res://main.tscn").instantiate()
	if not shots.is_empty():
		main.get_node("VolumetricClouds").free()
		RenderingServer.viewport_set_active(root.get_viewport_rid(), false) # faster without a graphics card
		main.get_node("BouncedLight").enabled = false # takes many frames; the shade is black without it
		main.get_node("WorldEnvironment").environment.sky.process_mode = Sky.PROCESS_MODE_QUALITY
		main.get_node("EyeAdaptation").speed = 20.0
		main.get_node("CesiumGeoreference/LocalTileset").maximum_screen_space_error *= 5.0 # (memory)
		main.get_node("HatHotService").layer_memory = 64
		main.get_node("CelestialClock").start_utc = "2026-06-21T11:00:00Z"
	root.add_child(main)
	var config := root.get_node_or_null(^"IrisConfig")
	if config != null:
		config.set_debug_mode(true)
	main.get_node("DebugPanel").call(&"set_open", false)
	_service = main.get_node("HatHotService")
	var cam: GeoCamera = main.get_node("GeoCamera")
	cam.set_lla(lat, lon, 760.0)
	_axes_at(lat, lon)
	var start := Time.get_ticks_msec()
	while _wall.is_empty() and Time.get_ticks_msec() - start < 120000:
		await create_timer(1.0).timeout
		_find_wall(lat, lon, heading)
	if _wall.is_empty():
		push_error("demo_collisions: no wall near %.5f, %.5f" % [lat, lon])
		quit(1)
		return
	_publish_all()
	_place_camera(cam)
	_build_readout()
	process_frame.connect(_on_frame)
	if not shots.is_empty():
		await _take(main, shots)


## The free camera behind the car, a little to its side, looking at its way.
func _place_camera(cam: GeoCamera) -> void:
	var at := _on_way(17.0, 3.4)
	var lla := CesiumGeoreference.ecef_to_lla(at[0], at[1], at[2])
	cam.set_lla(lla[0], lla[1], lla[2] + 3.2)
	_look_at(cam, _on_way(6.0, -0.2, 0.8))


func _axes_at(lat: float, lon: float) -> void:
	var axes := LineOfSightService._enu(CesiumGeoreference.lla_to_ecef(lat, lon, 0.0))
	_east = axes[0]
	_north = axes[1]
	_up = axes[2]


## The wall in a direction from a place.
func _find_wall(lat: float, lon: float, heading: float) -> void:
	var ground := _service.query_quietly(lat, lon, 3000.0)
	if not ground.valid:
		return
	var direction := _north * cos(heading) + _east * sin(heading)
	var hit := _service.line_of_sight.first_surface(CesiumGeoreference.lla_to_ecef(lat, lon, float(ground.hot) + 1.0),
			PackedFloat64Array([direction.x, direction.y, direction.z]), 0.0, 60.0, {"building": true})
	if hit.is_empty():
		return
	var normal := _service._engine_to_ecef_basis() * (hit.normal as Vector3)
	normal = (normal - _up * normal.dot(_up)).normalized()
	var towards := normal if normal.dot(direction) > 0.0 else -normal
	_wall = {"position": hit.ecef, "towards": towards, "side": towards.cross(_up)}


## A point `back` metres before the wall, `side` metres to the right of the way, `up` above the ground there (ECEF).
func _on_way(back: float, side := 0.0, up := 0.0) -> PackedFloat64Array:
	var d: Vector3 = _wall.towards * -back + _wall.side * side
	var p: PackedFloat64Array = _wall.position
	var lla := CesiumGeoreference.ecef_to_lla(p[0] + d.x, p[1] + d.y, p[2] + d.z)
	var ground := _service.query_quietly(lla[0], lla[1], lla[2])
	return CesiumGeoreference.lla_to_ecef(lla[0], lla[1], (float(ground.hot) if ground.valid else lla[2] - 1.0) + up)


func _publish_all() -> void:
	var number := 1
	for car_name: String in [CAR, PARKED]:
		var type := {"entityKind": 1, "domain": 1, "countryCode": 198, "category": 81, "subcategory": 43 if car_name == CAR else 53, "specific": 0, "extra": 0}
		var car := SenRprPhysicalV20.GroundVehicleBase.new(car_name)
		car.publish(ENTITY_BUS, {"entityType": type, "alternateEntityType": type, "spatial": _spatial(FAR if car_name == CAR else 5.4, 0.0 if car_name == CAR else -2.3),
			"entityIdentifier": {"federateIdentifier": {"siteID": 78, "applicationID": 78}, "entityNumber": number}})
		_cars[car_name] = car
		number += 1
	var segments := []
	for i in FEELERS.size():
		segments.append({"id": i + 1, "enabled": true, "start": _xyz(FEELERS[i][1]), "end": _xyz(FEELERS[i][2]), "materialMask": ALL, "materials": []})
	_ask("car", _of_entity(CAR), segments, [_box(1, Vector3(5.0, 2.2, 1.7), 0.85)])
	_ask("parked", _of_entity(PARKED), [], [_box(1, Vector3(5.0, 2.2, 1.7), 0.85)])
	var gate := _on_way(7.5, 2.2, 1.0)
	var lla := CesiumGeoreference.ecef_to_lla(gate[0], gate[1], gate[2])
	_ask("gate", {"key": 0, "value": {"position": {"lat": lla[0], "lon": lla[1], "alt": lla[2]}, "orientation": {"yaw": 0.0, "pitch": 0.0, "roll": 0.0}}},
		[], [{"id": 1, "enabled": true, "centre": _xyz(Vector3.ZERO), "orientation": {"yaw": 0.0, "pitch": 0.0, "roll": 0.0},
			"shape": {"key": 0, "value": {"radius": 1.3}}}])
	_answers = (root.get_node("Sen") as SenClient).open("SELECT ig_interface.CollisionDetectionResponse FROM %s"
			% IrisNodes.find(self, &"IgRequestManager").responses_bus)


func _ask(request_name: String, owner: Dictionary, segments: Array, volumes: Array) -> void:
	var r := SenCollisionRequests.CollisionDetectionRequestBase.new(request_name)
	r.sen_local.set_property("owner", owner)
	r.sen_local.set_property("segments", segments)
	r.sen_local.set_property("volumes", volumes)
	r.enabled = true
	r.publish(REQUEST_BUS)
	_hosts.append(r)


static func _of_entity(entity_name: String) -> Dictionary:
	return {"key": 1, "value": {"name": entity_name, "offset": _xyz(Vector3.ZERO)}}


static func _xyz(p: Vector3) -> Dictionary:
	return {"x": p.x, "y": p.y, "z": p.z}


## A box of a depth, width and height, its centre `up` metres over the reference point.
static func _box(id: int, size: Vector3, up: float) -> Dictionary:
	return {"id": id, "enabled": true, "centre": _xyz(Vector3(0, 0, up)), "orientation": {"yaw": 0.0, "pitch": 0.0, "roll": 0.0},
		"shape": {"key": 1, "value": {"depth": size.x, "width": size.y, "height": size.z}}}


func _spatial(back: float, side: float) -> Dictionary:
	var at := _on_way(back, side)
	return {"key": 1, "type": "", "value": {"isFrozen": false, "worldLocation": {"x": at[0], "y": at[1], "z": at[2]},
		"orientation": IrisEffectsDemo._orientation(_wall.towards, _wall.side, -_up),
		"velocityVector": {"xVelocity": 0.0, "yVelocity": 0.0, "zVelocity": 0.0}}}


func _update() -> void:
	_cars[CAR].spatial = _spatial(lerpf(FAR, NEAR, 0.5 - 0.5 * cos(_t * 0.6)), 0.0)


func _frame() -> void:
	for answer in _answers.get_objects():
		if str(answer.get_property("requestName")) != "car":
			continue
		var lines := ["Collision detection of %s (car_response, every frame)" % CAR, "white: free   red: touching", ""]
		var touched := {}
		for c: Dictionary in answer.get_property("segmentCollisions"):
			touched[int(c.segmentId)] = "%s, %.2f m, %s" % [c.contactedEntity if c.contactedEntity != null else "terrain", c.distance,
				SenBasicTypes.Material_.find_key(int(c.material))]
		for i in FEELERS.size():
			lines.append("%-12s %s" % [FEELERS[i][0], touched.get(i + 1, "-")])
		for c: Dictionary in answer.get_property("volumeCollisions"):
			lines.append("%-12s touches the volume of %s" % ["box", c.contactedRequest])
		_readout.text = "\n".join(lines)


func _shots() -> Array:
	return [["collisions_free", FAR], ["collisions_beside", 5.0], ["collisions_wall", 2.55]]


## Pictures with the car at the start, beside the other one and at the wall.
func _take(main: Node, folder: String) -> void:
	process_frame.disconnect(_on_frame)
	var tiles: Cesium3DTileset = main.get_node("CesiumGeoreference/LocalTileset")
	var quiet := 0
	var start := Time.get_ticks_msec()
	while quiet < 10 and Time.get_ticks_msec() - start < 240000:
		await process_frame
		var st: Dictionary = tiles.get_frame_stats()
		quiet = quiet + 1 if int(st.get("load_queue", 0)) == 0 and int(st.get("tiles_created", 0)) == 0 else 0
	var loading := main.get_node_or_null("LoadingScreen") # (gone once everything is loaded)
	if loading != null:
		loading.visible = false
	for shot: Array in _shots():
		if _cars.has(CAR):
			_cars[CAR].spatial = _spatial(shot[1], 0.0)
		start = Time.get_ticks_msec()
		while Time.get_ticks_msec() - start < 6000:
			await process_frame
			_frame()
		RenderingServer.viewport_set_active(root.get_viewport_rid(), true)
		for i in 4:
			await process_frame
			_frame()
		root.get_texture().get_image().save_png(folder.path_join("%s.png" % shot[0]))
		print("[demo] %s\n%s" % [shot[0], _readout.text])
		RenderingServer.viewport_set_active(root.get_viewport_rid(), false)
	quit()
