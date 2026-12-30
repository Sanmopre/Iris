extends SceneTree
## Demo of the HAT/HOT requests in debug mode: Iris (main.tscn) with an F-16 held still 14 m above runway 36L of
## Madrid-Barajas, turning, pitching and rolling in place, and one PersistentHatHotRequest on it with ten model points
## (nose, tail, fin, wingtips, gear, canopy, belly), answered every frame; this script publishes both, as a host
## would. Debug mode is on, so Iris draws each point (green), its ray down to the terrain (white) and the hit (red).
##   godot --path project -s res://tests/demo_hat_hot.gd --resolution 1600x900 -- [lat=<deg>] [lon=<deg>] [height=<m>]
## Fly the camera with the usual keys; F3 switches the debug mode (and the drawing) off and on.

const ENTITY := "HATHOT-F16"
const ENTITY_BUS := "ig.result" # in Iris' currentQueries
const REQUEST_BUS := "ig.env" # IgRequestManager's requests bus
## Madrid-Barajas, on runway 36L, 300 m from its threshold
const LAT := 40.4953
const LON := -3.5746
## Model points, body frame (metres: x right, y forward, z up from the entity's position)
const POINTS := [
	{"name": "nose", "x": 0.0, "y": 7.6, "z": 0.0},
	{"name": "tail", "x": 0.0, "y": -7.4, "z": 0.3},
	{"name": "fin_top", "x": 0.0, "y": -6.2, "z": 3.4},
	{"name": "left_wingtip", "x": -4.7, "y": -1.6, "z": 0.0},
	{"name": "right_wingtip", "x": 4.7, "y": -1.6, "z": 0.0},
	{"name": "nose_gear", "x": 0.0, "y": 4.4, "z": -1.7},
	{"name": "left_gear", "x": -1.2, "y": -0.4, "z": -1.8},
	{"name": "right_gear", "x": 1.2, "y": -0.4, "z": -1.8},
	{"name": "canopy", "x": 0.0, "y": 4.0, "z": 1.3},
	{"name": "belly", "x": 0.0, "y": 0.0, "z": -1.2},
]

var _aircraft: SenRprPhysicalV20.AircraftBase
var _request: SenTerrainRequests.PersistentHatHotRequestBase
var _centre := PackedFloat64Array() # ECEF of the aircraft
var _east := Vector3.ZERO
var _north := Vector3.ZERO
var _up := Vector3.ZERO
var _t := 0.0
var _readout: Label
var _hats := {} # point name -> last HAT (m) or null


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var options := {}
	for arg in OS.get_cmdline_user_args():
		var parts := arg.split("=", true, 1)
		options[parts[0]] = parts[1] if parts.size() > 1 else ""
	var lat := float(options.get("lat", LAT))
	var lon := float(options.get("lon", LON))
	var height := float(options.get("height", 14.0))
	var main: Node = load("res://main.tscn").instantiate()
	root.add_child(main)
	var config := root.get_node_or_null(^"IrisConfig")
	if config != null:
		config.set_debug_mode(true)
	var panel := main.get_node_or_null("DebugPanel")
	if panel != null:
		panel.call(&"set_open", false)
	var cam: GeoCamera = main.get_node("GeoCamera")
	var service: HatHotService = main.find_children("*", "HatHotService", true, false)[0]
	var lat_m := 111000.0
	var lon_m := 111000.0 * cos(deg_to_rad(lat))
	# The camera over the spot until the terrain under it is loaded
	cam.set_lla(lat - 40.0 / lat_m, lon - 30.0 / lon_m, 900.0)
	_look_at(cam, CesiumGeoreference.lla_to_ecef(lat, lon, 600.0))
	var ground := NAN
	var start := Time.get_ticks_msec()
	while Time.get_ticks_msec() - start < 90000:
		await create_timer(1.0).timeout
		var r := service.query_geodetic(lat, lon, 3000.0, SenTerrainRequests.HatHotRequestType.hot)
		if r.valid and Time.get_ticks_msec() - start > 8000:
			ground = float(r.hot)
			break
	if is_nan(ground):
		push_error("demo_hat_hot: no terrain loaded at %.5f, %.5f" % [lat, lon])
		quit(1)
		return
	print("[demo_hat_hot] ground at %.5f, %.5f: %.1f m (ellipsoid); aircraft %.0f m above it" % [lat, lon, ground, height])
	_centre = CesiumGeoreference.lla_to_ecef(lat, lon, ground + height)
	var la := deg_to_rad(lat)
	var lo := deg_to_rad(lon)
	_east = Vector3(-sin(lo), cos(lo), 0.0)
	_north = Vector3(-sin(la) * cos(lo), -sin(la) * sin(lo), cos(la))
	_up = Vector3(cos(la) * cos(lo), cos(la) * sin(lo), sin(la))
	var at := _camera_offset()
	cam.set_lla(lat + at.y / lat_m, lon + at.x / lon_m, ground + height + at.z)
	_look_at(cam, _centre)

	_aircraft = SenRprPhysicalV20.AircraftBase.new(ENTITY)
	var bytes := []
	for c in ENTITY.to_ascii_buffer():
		bytes.append(c)
	_aircraft.publish(ENTITY_BUS, {
		"entityType": IrisEffectsDemo.F16,
		"alternateEntityType": IrisEffectsDemo.F16,
		"entityIdentifier": {"federateIdentifier": {"siteID": 78, "applicationID": 78}, "entityNumber": 1},
		"marking": {"markingEncodingType": 1, "markingData": bytes},
	})
	_update()
	_build_readout()
	_start_requests(main, service, lat, lon, ground)
	process_frame.connect(_on_frame)


## Where the camera starts, from the aircraft: metres east, north, up (here 30 m south-west, level with it).
func _camera_offset() -> Vector3:
	return Vector3(-22.0, -20.0, 1.0)


## Publishes the requests the demo shows (here the HAT/HOT one; demos extending this one publish theirs).
func _start_requests(_main: Node, service: HatHotService, _lat: float, _lon: float, _ground: float) -> void:
	_request = SenTerrainRequests.PersistentHatHotRequestBase.new("hathot_f16")
	_request.sen_local.set_property("request", {"type": "ig_interface.EntityHatHotRequest", "value": {
		"entityName": ENTITY, "offset": {"x": 0.0, "y": 0.0, "z": 0.0},
		"type": SenTerrainRequests.HatHotRequestType.extended, "modelPoints": POINTS}})
	_request.updatePeriod = 1
	_request.publish(REQUEST_BUS)
	service.queried.connect(_on_queried)


## Every frame after the aircraft moved.
func _frame() -> void:
	pass


func _on_frame() -> void:
	_t += root.get_process_delta_time()
	_update()
	_frame()


## Fixed position; heading turning, pitch swinging up to 60 degrees, rolling all the way round.
func _update() -> void:
	var yaw := deg_to_rad(25.0) * _t
	var pitch := deg_to_rad(60.0) * sin(_t * 0.35)
	var roll := deg_to_rad(50.0) * _t + deg_to_rad(30.0) * sin(_t * 0.9)
	var fwd := Vector3(sin(yaw) * cos(pitch), cos(yaw) * cos(pitch), sin(pitch))
	var right0 := Vector3(cos(yaw), -sin(yaw), 0.0)
	var up0 := right0.cross(fwd)
	var right := right0 * cos(roll) - up0 * sin(roll)
	var f := (_east * fwd.x + _north * fwd.y + _up * fwd.z).normalized()
	var r := (_east * right.x + _north * right.y + _up * right.z).normalized()
	var down := f.cross(r).normalized()
	_aircraft.spatial = {"key": 1, "type": "", "value": {
		"isFrozen": false,
		"worldLocation": {"x": _centre[0], "y": _centre[1], "z": _centre[2]},
		"orientation": IrisEffectsDemo._orientation(f, r, down),
		"velocityVector": {"xVelocity": 0.0, "yVelocity": 0.0, "zVelocity": 0.0},
	}}


func _on_queried(key: String, result: HatHotResult) -> void:
	if not key.begins_with(ENTITY + " "):
		return
	var offset := key.substr(ENTITY.length() + 1)
	for p in POINTS:
		if offset == str(Vector3(p.x, p.y, p.z)):
			_hats[p.name] = result.hat if result.valid else null
	var lines := ["HAT/HOT request hathot_f16 on %s: %d model points, every frame" % [ENTITY, POINTS.size()],
		"green: model point   white: ray to the terrain   red: hit", ""]
	for p in POINTS:
		var hat = _hats.get(p.name)
		lines.append("%-14s %s" % [p.name, "HAT %6.2f m" % hat if hat != null else "-"])
	_readout.text = "\n".join(lines)


func _build_readout() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 10
	root.add_child(layer)
	_readout = Label.new()
	_readout.position = Vector2(16, 16)
	_readout.add_theme_font_size_override(&"font_size", 15)
	_readout.add_theme_constant_override(&"outline_size", 5)
	_readout.add_theme_color_override(&"font_outline_color", Color.BLACK)
	var mono := SystemFont.new()
	mono.font_names = PackedStringArray(["Consolas", "Courier New", "monospace"])
	_readout.add_theme_font_override(&"font", mono)
	layer.add_child(_readout)
	IrisDebug.watch(_readout, func(on: bool): layer.visible = on)


func _look_at(cam: GeoCamera, target: PackedFloat64Array) -> void:
	var from := CesiumGeoreference.lla_to_ecef(cam.latitude, cam.longitude, cam.height)
	var d := Vector3(target[0] - from[0], target[1] - from[1], target[2] - from[2])
	var lat := deg_to_rad(cam.latitude)
	var lon := deg_to_rad(cam.longitude)
	var e := Vector3(-sin(lon), cos(lon), 0.0)
	var n := Vector3(-sin(lat) * cos(lon), -sin(lat) * sin(lon), cos(lat))
	var u := Vector3(cos(lat) * cos(lon), cos(lat) * sin(lon), sin(lat))
	cam.set_view(rad_to_deg(atan2(d.dot(e), d.dot(n))), rad_to_deg(atan2(d.dot(u), Vector2(d.dot(e), d.dot(n)).length())))
