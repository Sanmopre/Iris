extends SceneTree
## Iris (main.tscn) with the camera on an entity a host publishes: the free-fly camera waits over a point (so the
## terrain there loads before the entity arrives), and the orbit camera (EntityOrbitCamera, key F) takes the entity as
## soon as it has a position. Everything else is Iris as usual (F again: free flight; arrows: other entities).
##   godot --path project -s res://tests/watch_entity.gd -- [entity=<Sen name or marking>] [lat=<deg>] [lon=<deg>]
##         [distance=<m>] [debug=1]
## Defaults: entity F16_JSB_1 (the JSBSim host's F-16), at runway 36L of Madrid-Barajas, 35 m, debug mode off (debug=1:
## on, with the HAT/HOT queries drawn and the debug panel closed). tests\barajas_taxi.bat starts it with the host.

const ENTITY := "F16_JSB_1"
const LAT := 40.4926
const LON := -3.5746


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var options := {}
	for arg in OS.get_cmdline_user_args():
		var parts := arg.split("=", true, 1)
		options[parts[0]] = parts[1] if parts.size() > 1 else ""
	var entity_name := str(options.get("entity", ENTITY))
	var lat := float(options.get("lat", LAT))
	var lon := float(options.get("lon", LON))
	var distance := float(options.get("distance", 35.0))
	var main: Node = load("res://main.tscn").instantiate()
	root.add_child(main)
	if options.get("debug", "0") == "1":
		var config := root.get_node_or_null(^"IrisConfig")
		if config != null:
			config.set_debug_mode(true)
		var panel := main.get_node_or_null("DebugPanel")
		if panel != null:
			panel.call(&"set_open", false)
	var cam: GeoCamera = main.get_node("GeoCamera")
	var entities: BaseEntityManager = main.get_node("BaseEntityManager")
	var orbit: EntityOrbitCamera = main.get_node("EntityOrbitCamera")
	# Over the point, 300 m up and 400 m south, looking at it, until the entity arrives
	cam.set_lla(lat - 400.0 / 111000.0, lon, _ground_guess(lat, lon) + 300.0)
	_look_at(cam, lat, lon)
	print("[watch_entity] waiting for %s" % entity_name)
	while true:
		await create_timer(0.5).timeout
		var entity := entities.find_entity(entity_name)
		if entity != null and entity.has_spatial:
			orbit.start(entity)
			orbit.distance = distance
			print("[watch_entity] orbiting %s" % entity_name)
			entity.tree_exiting.connect(_wait_again.bind(entities, orbit, entity_name, distance), CONNECT_ONE_SHOT)
			return


## The host restarted (its entity removed): orbit the new one when it comes back.
func _wait_again(entities: BaseEntityManager, orbit: EntityOrbitCamera, entity_name: String, distance: float) -> void:
	while true:
		await create_timer(0.5).timeout
		var entity := entities.find_entity(entity_name)
		if entity != null and entity.has_spatial and not entity.is_queued_for_deletion():
			orbit.start(entity)
			orbit.distance = distance
			entity.tree_exiting.connect(_wait_again.bind(entities, orbit, entity_name, distance), CONNECT_ONE_SHOT)
			return


## Madrid's ground is about 600 to 700 m above the ellipsoid.
func _ground_guess(_lat: float, _lon: float) -> float:
	return 660.0


func _look_at(cam: GeoCamera, lat: float, lon: float) -> void:
	var target := CesiumGeoreference.lla_to_ecef(lat, lon, _ground_guess(lat, lon))
	var from := CesiumGeoreference.lla_to_ecef(cam.latitude, cam.longitude, cam.height)
	var d := Vector3(target[0] - from[0], target[1] - from[1], target[2] - from[2])
	var la := deg_to_rad(cam.latitude)
	var lo := deg_to_rad(cam.longitude)
	var e := Vector3(-sin(lo), cos(lo), 0.0)
	var n := Vector3(-sin(la) * cos(lo), -sin(la) * sin(lo), cos(la))
	var u := Vector3(cos(la) * cos(lo), cos(la) * sin(lo), sin(la))
	cam.set_view(rad_to_deg(atan2(d.dot(e), d.dot(n))), rad_to_deg(atan2(d.dot(u), Vector2(d.dot(e), d.dot(n)).length())))
