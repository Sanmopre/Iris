extends SceneTree
## Demo of ships' wakes: Iris (main.tscn) with the USS Enterprise (CVN-65, model cvn-65) steaming along the coast of
## Huelva, off Punta Umbria, weaving gently so its wake curves, and the orbit camera on it. This script publishes the
## ship as a host would (rpr.SurfaceVessel, DIS 1:3:225:1:2:1:0) on the sea surface's height. The ship leaves its
## wake on the sea (Ocean's WakeField): foam at the bow and along the hull, the Kelvin arms, and the stern's
## turbulent wake, white then a smooth slick that stays for minutes where the ship passed.
##   godot --path project -s res://tests/demo_carrier_wake.gd --resolution 1600x900 -- [lat=<deg>] [lon=<deg>]
##         [heading=<deg>] [knots=<speed>] [weave=<deg>] [distance=<m>] [utc=<ISO time>] [time_scale=<x>]
##         [shots=<folder>]
## Orbit with the mouse (EntityOrbitCamera: F free flight / back, wheel distance). Needs the model folder's cvn-65.

const ENTITY := "CVN-65"
const ENTITY_BUS := "ig.result" # in Iris' currentQueries
const CVN65 := {"entityKind": 1, "domain": 3, "countryCode": 225, "category": 1, "subcategory": 2, "specific": 1, "extra": 0}
## About 4 km off the beach of El Portil, west of Punta Umbria; the coast runs east-south-east from there
const LAT := 37.165
const LON := -7.06

var _ship: SenRprPhysicalV20.SurfaceVesselBase
var _ocean: Ocean
var _lat := LAT
var _lon := LON
var _sea := NAN
var _sea_check := 0.0
var _course := 105.0
var _weave := 20.0
var _speed := 9.26
var _t := 0.0


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var options := {}
	for arg in OS.get_cmdline_user_args():
		var parts := arg.split("=", true, 1)
		options[parts[0]] = parts[1] if parts.size() > 1 else ""
	_lat = float(options.get("lat", LAT))
	_lon = float(options.get("lon", LON))
	_course = float(options.get("heading", 105.0))
	_speed = float(options.get("knots", 18.0)) * 0.514444
	_weave = float(options.get("weave", 20.0))
	var distance := float(options.get("distance", 650.0))
	Engine.time_scale = float(options.get("time_scale", 1.0)) # > 1: everything faster (the wake ages as fast)
	var main: Node = load("res://main.tscn").instantiate()
	if options.has("utc"):
		main.get_node("CelestialClock").start_utc = options["utc"]
	root.add_child(main)
	var panel := main.get_node_or_null("DebugPanel")
	if panel != null:
		panel.call(&"set_open", false)
	var cam: GeoCamera = main.get_node("GeoCamera")
	var entities: BaseEntityManager = main.get_node("BaseEntityManager")
	var orbit: EntityOrbitCamera = main.get_node("EntityOrbitCamera")
	_ocean = main.get_node("Ocean")
	var service: HatHotService = main.find_children("*", "HatHotService", true, false)[0]
	# The camera over the start until the sea there is loaded; the ship sits on its surface
	cam.set_lla(_lat - 900.0 / 111000.0, _lon, 400.0)
	cam.set_view(0.0, -20.0)
	var start := Time.get_ticks_msec()
	while Time.get_ticks_msec() - start < 90000:
		await create_timer(1.0).timeout
		var r := service.query_geodetic(_lat, _lon, 3000.0, SenTerrainRequests.HatHotRequestType.hot)
		if r.valid and Time.get_ticks_msec() - start > 6000:
			_sea = float(r.hot)
			break
	if is_nan(_sea):
		push_error("demo_carrier_wake: no sea loaded at %.5f, %.5f" % [_lat, _lon])
		quit(1)
		return
	print("[demo_carrier_wake] sea at %.5f, %.5f: %.1f m (ellipsoid); %s at %.0f knots, course %.0f" % [_lat, _lon,
			_sea, ENTITY, _speed / 0.514444, _course])
	_ship = SenRprPhysicalV20.SurfaceVesselBase.new(ENTITY)
	var bytes := []
	for c in "CVN65".to_ascii_buffer():
		bytes.append(c)
	_ship.publish(ENTITY_BUS, {
		"entityType": CVN65,
		"alternateEntityType": CVN65,
		"entityIdentifier": {"federateIdentifier": {"siteID": 65, "applicationID": 65}, "entityNumber": 1},
		"marking": {"markingEncodingType": 1, "markingData": bytes},
	})
	_update(0.0)
	process_frame.connect(_on_frame)
	while true:
		await create_timer(0.5).timeout
		var entity := entities.find_entity(ENTITY)
		if entity != null and entity.has_spatial:
			orbit.start(entity)
			orbit.distance = distance
			orbit.pitch = -14.0
			orbit.heading = _course + 150.0 # from astern, off the port quarter
			print("[demo_carrier_wake] orbiting %s" % ENTITY)
			if options.has("shots"):
				_shots(str(options["shots"]), orbit)
			return


## shots=<folder>: screenshots after 20 s, 1, 3 and 6 minutes (the last one from above, the wake's whole length), then
## quits (for checking the wake without watching).
func _shots(folder: String, orbit: EntityOrbitCamera) -> void:
	for at in [20.0, 60.0, 180.0, 360.0]:
		while _t < at:
			await process_frame # _t is simulated time (time_scale)
		if at == 360.0:
			orbit.pitch = -45.0
			orbit.distance = 2500.0
			for i in 90:
				await process_frame
		var path := folder.path_join("wake_%03d.png" % int(at))
		root.get_texture().get_image().save_png(path)
		print("[demo_carrier_wake] saved %s" % path)
	quit(0)


func _on_frame() -> void:
	var dt := root.get_process_delta_time()
	_t += dt
	_update(dt)


## Steams on: the course weaves +-`_weave` degrees every five minutes; the height follows the sea tiles' surface.
func _update(dt: float) -> void:
	var heading := _course + _weave * sin(TAU * _t / 300.0)
	var h := deg_to_rad(heading)
	_lat += _speed * dt * cos(h) / 110950.0
	_lon += _speed * dt * sin(h) / (111320.0 * cos(deg_to_rad(_lat)))
	_sea_check -= dt
	if _sea_check <= 0.0 and _ocean.shore != null:
		_sea_check = 1.0
		var s := _ocean.shore.sea_height_near(CesiumGeoreference.lla_to_ecef(_lat, _lon, _sea))
		if not is_nan(s):
			_sea = s if absf(s - _sea) > 5.0 else lerpf(_sea, s, 0.2) # no jumps: the ship is heavy
	var c := CesiumGeoreference.lla_to_ecef(_lat, _lon, _sea)
	var la := deg_to_rad(_lat)
	var lo := deg_to_rad(_lon)
	var east := Vector3(-sin(lo), cos(lo), 0.0)
	var north := Vector3(-sin(la) * cos(lo), -sin(la) * sin(lo), cos(la))
	var up := Vector3(cos(la) * cos(lo), cos(la) * sin(lo), sin(la))
	var f := east * sin(h) + north * cos(h)
	var r := east * cos(h) - north * sin(h)
	var v := f * _speed
	_ship.spatial = {"key": 1, "type": "", "value": {
		"isFrozen": false,
		"worldLocation": {"x": c[0], "y": c[1], "z": c[2]},
		"orientation": IrisEffectsDemo._orientation(f, r, -up),
		"velocityVector": {"xVelocity": v.x, "yVelocity": v.y, "zVelocity": v.z},
	}}
