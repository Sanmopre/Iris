class_name IrisChannels
extends Node
## One scene on several computers, each running Iris and showing its part of it: a wall or a dome of screens, or the windows of
## a cockpit (channel_configuration.yaml: multiChannel, IrisChannelSettings). One computer, the main one, leads; the others,
## the channels, connect to it over TCP (IrisChannelLink) and show the same frame at the same moment.
##
## Every computer loads the terrain itself and takes entities, views and sensors from Sen itself. What decides how a frame
## looks comes from the main computer, for each frame ("state"):
##   - the time (IrisTime) and the simulated date (CelestialClock);
##   - the floating origin and the free camera, the eye the channels see from, and where the host's views look (gimbals too);
##   - where every entity is: the main computer's dead reckoning, as updates reach each computer at other moments;
##   - explosions, buildings that changed state, light groups and areas;
##   - weather, clouds, sea and night settings (SHARED: the exported properties of those nodes), when they change;
##   - the brightness the image is exposed for, else each screen would adapt to what it shows.
##
## A frame, with the frame lock:
##   main     moves everything, sends "state" n ........ waits until every channel is ready for n, sends "go" n, draws
##   channel  waits for "state" n, moves everything .... says "ready" n, waits for "go" n, draws
## Nobody waits longer than `longest_wait` for a computer: it is late from then on, and the others go on without it until it
## has caught up. The moment the image reaches the screen is up to each graphics card and its display (genlock is hardware).
##
## A channel whose main computer is gone shows the scene by itself (its own clock and dead reckoning), and connects again
## when it is back.

## Checked when a channel connects: both sides must speak the same.
const PROTOCOL := 1
const RETRY_SECONDS := 1.0
## An entity takes a moment to reach every computer over Sen; after so long (s) without it, something is wrong.
const LONGEST_MISSING := 10.0
## States sent and not answered yet, from which on a channel gets no more until it has caught up.
const MOST_ON_THEIR_WAY := 2
## The nodes whose exported properties are the same on every computer, without those that are about the computer's speed or
## the node's own business; "only" instead: just these. "also": properties that are not exported.
const SHARED := {
	"Atmosphere": {"not": ["precipitation_particle_scale", "radiance_size", "aerial_perspective_max_steps", "sunbeam_steps", "sunbeam_divider"],
		"also": ["exposure", "cloud_sun_share", "cloud_sun_nearness"]},
	"VolumetricClouds": {"not": ["resolution_divider", "shadow_map_size", "max_steps", "min_step", "max_step", "shadow_steps",
		"step_growth_distance", "accumulation", "reflection_size", "reflection_frames", "far_shadow_extent"]},
	"Ocean": {"not": ["sea_osm_id", "map_size", "wave_mesh", "mesh_radius", "mesh_spacing", "mesh_resolution", "mesh_max_height",
		"shore_waves", "wakes", "ship_waves", "ship_wave_resolution"]},
	"NightLights": {"not": ["lamp_lights", "pool_map_size"]},
	"GroundWeather": {"not": []}, # wet and snowy ground, where the scene has it
	"PlantWind": {"not": []}, # trees and crops in the wind
	"Seasons": {"not": []},
	"TreeViews": {"not": []}, # trees at middle distance
	"GroundDetail": {"not": ["enabled"]}, # with GroundCover: foliageQuality of each computer
	"InlandWater": {"not": ["wakes"]}, # rivers and lakes
	"FloodWater": {"not": []}, # rivers over their banks
	"FacadeRooms": {"not": ["steps"]}, # depth in the walls, rooms behind their windows
	"TileMotion": {"not": [], "also": ["turned", "facing"]}, # turbines, flags, wires, fountains, traffic lights
	"ChimneySmoke": {"not": ["most"]},
	"CameraGlass": {"not": [], "also": ["run_down", "blown", "airspeed", "host_glass"]}, # rain on the lens or windscreen
	"Birds": {"not": []},
	"PlaceNames": {"not": ["object_name"]},
	"Lightning": {"not": []}, # its flashes follow from the storms and the time
	"DustDevils": {"not": []},
	"Wildfires": {"not": []}, # everything about a fire follows from its numbers in `situation`, and the time
	"CelestialLights": {"not": []},
	"GasFlares": {"not": []},
	"BouncedLight": {"only": ["strength", "mirror_distance"]}, # whether there is any depends on each graphics card
	"BaseEntityManager": {"only": ["detonations_enabled", "detonation_scale", "effects_enabled", "trail_mode", "contrail_altitude", "munition_motor", "effects_scale", "vapour", "shock_waves",
		"vehicles_follow_ground", "vehicle_body_movement", "vehicle_brake_lamps", "people_follow_ground",
		"rotors_turn_in_flight", "rotor_wash", "lights_enabled", "light_brightness", "ship_height", "ship_rotation", "ship_buoyancy",
		"ship_wake", "deck_carry", "weather_on_entities", "dirt"]},
}

@export var entity_manager: BaseEntityManager
@export var view_manager: IgViewManager
@export var geo_camera: GeoCamera
@export var georeference: CesiumGeoreference
@export var clock: CelestialClock
@export var clouds: VolumetricClouds
@export var ocean: Ocean
@export var night_lights: NightLights
@export var eye_adaptation: EyeAdaptation
@export var buildings: IrisBuildings
@export var environment: IrisEnvironment
@export var orbit_camera: EntityOrbitCamera
@export var object_name := "channels"
## All computers draw a frame at the same moment; off: each draws the newest situation when it is ready.
@export var frame_lock := true:
	set(value):
		frame_lock = value
		if _object != null and bool(_object.frameLock) != value:
			_object.frameLock = value
@export var verbose := true

var settings: IrisChannelSettings
var frame := 0
## A channel: connected to the main computer, and showing what it sends.
var following := false

var _ground_weather: GroundWeather # where the scene has one
var _plant_wind: PlantWind
var _inland_water: InlandWater
var _flood_water: FloodWater
var _glass: CameraGlass
var _tile_motion: TileMotion
var _control: IrisSenControl
var _shared := {} # "Atmosphere.visibility" -> [node, property]
var _drawn := true # this frame's barrier was passed
var _sender: Node

# Main computer
class _Peer:
	var link: IrisChannelLink
	var name := ""
	var ready := 0 # the last frame it was ready for
	var answered := false
	var sent := 0 # the last frame it was sent
	var in_step := false
	var full := true # it gets everything with the next state, not only what changed
	var events: Array = [] # explosions it has not been sent
	var waited := 0.0 # this second
	var waits := 0
	var waited_ms := 0.0 # average of the last second
	var times_late := 0
	var missing := 0 # entities it has not found on Sen

var _server: TCPServer
var _strangers := {} # IrisChannelLink -> when it connected (ms): no name yet
var _peers: Array[_Peer] = []
var _times_late := {} # name -> times late in earlier connections
var _sent_scene := {} # what the channels have
var _object: SenChannels.ChannelGroupBase
var _publish_wait := 0.0

# Channel
var _link: IrisChannelLink
var _connecting: StreamPeerTCP
var _retry_at := 0
var _welcomed := false
var _state := {} # shown now
var _next := {} # new with this frame; empty: none
var _arrived := {} # not shown yet
var _scene := {} # everything shared, as the main computer last sent it
var _go := 0
var _eye: Node3D
var _eye_ecef := PackedFloat64Array()
var _eye_turn := Quaternion.IDENTITY # eye axes to ECEF
var _refused := ""
var _missing := 0 # entities of the main computer that did not come over Sen
var _complete_at := 0 # when none was missing (ms)
var _own_eye := true
var _own_damage := true


func _init() -> void:
	process_priority = IrisOrder.CHANNELS


func _ready() -> void:
	set_process(false)
	var config := get_node_or_null(^"/root/IrisConfig")
	if settings == null:
		settings = config.channels if config != null else IrisChannelSettings.new()
	if settings.role == IrisChannelSettings.Role.ALONE:
		return
	if not _find_nodes():
		return
	frame_lock = settings.frame_lock
	_ground_weather = IrisNodes.find(get_tree(), "GroundWeather") as GroundWeather
	_plant_wind = IrisNodes.find(get_tree(), "PlantWind") as PlantWind
	_inland_water = IrisNodes.find(get_tree(), "InlandWater") as InlandWater
	_flood_water = IrisNodes.find(get_tree(), "FloodWater") as FloodWater
	_glass = IrisNodes.find(get_tree(), "CameraGlass") as CameraGlass
	_tile_motion = IrisNodes.find(get_tree(), "TileMotion") as TileMotion
	_control = IrisNodes.find(get_tree(), "IrisSenControl") as IrisSenControl
	for node_name in SHARED:
		var node := IrisNodes.find(get_tree(), node_name)
		if node != null:
			_add_shared(node_name, node, SHARED[node_name])
	RenderingServer.frame_pre_draw.connect(_before_drawing)
	if settings.role == IrisChannelSettings.Role.MAIN:
		_start_main()
	else:
		_start_channel()
	set_process(true)


func _exit_tree() -> void:
	if RenderingServer.frame_pre_draw.is_connected(_before_drawing):
		RenderingServer.frame_pre_draw.disconnect(_before_drawing)
	for peer in _peers:
		peer.link.close("Iris was closed")
	_peers.clear()
	if _link != null:
		_link.close("Iris was closed")
	if _server != null:
		_server.stop()
	if _object != null:
		_object.unpublish()
	IrisTime.release()


func is_main() -> bool:
	return settings != null and settings.role == IrisChannelSettings.Role.MAIN


## For people: what this computer is, and how the others are.
func describe() -> String:
	if settings == null or settings.role == IrisChannelSettings.Role.ALONE:
		return "this computer alone"
	if not is_main():
		if following:
			return "%s, follows %s:%d%s" % [settings.name, settings.main_address, settings.port, _missing_text(_missing)]
		return "%s, %s" % [settings.name, _refused if not _refused.is_empty() else "looks for %s:%d" % [settings.main_address, settings.port]]
	var lines := PackedStringArray(["%s, the main one" % settings.name])
	for info in channel_infos():
		var line := "%s: %s" % [info.name, ["absent", "late", "in step, %.1f ms waited" % info.waited][info.state]]
		for peer in _peers:
			if peer.name == info.name:
				line += _missing_text(peer.missing)
		lines.append(line)
	return "\n".join(lines)


static func _missing_text(n: int) -> String:
	return ", %d entities did not reach it over Sen" % n if n > 0 else ""


## The other computers as iris.ChannelInfo dictionaries (on the main one).
func channel_infos() -> Array:
	var names := {}
	for channel in settings.channels:
		if channel != settings.name:
			names[channel] = null
	for peer in _peers:
		names[peer.name] = peer
	var out := []
	for channel in names:
		var peer: _Peer = names[channel]
		var state: int = SenChannels.ChannelState.absent
		if peer != null:
			state = SenChannels.ChannelState.inStep if peer.in_step else SenChannels.ChannelState.late
		out.append({"name": channel, "address": peer.link.address() if peer != null else "", "state": state,
			"waited": snappedf(peer.waited_ms, 0.01) if peer != null else 0.0,
			"timesLate": int(_times_late.get(channel, 0)) + (peer.times_late if peer != null else 0)})
	return out


# --- Both -------------------------------------------------------------------------------------------------------------

func _process(delta: float) -> void:
	if not _drawn: # nothing was drawn (a minimised window, no screen): the others must not wait for that
		_before_drawing()
	if not following: # else the number of the frame that the main computer sent
		frame += 1
	_drawn = false
	if is_main():
		_begin_main(delta)
	else:
		_begin_channel()


func _before_drawing() -> void:
	if _drawn:
		return
	_drawn = true
	IrisProfiler.begin(&"Channels: waiting")
	if is_main():
		_let_go()
	elif following:
		_wait_for_go()
	IrisProfiler.end()


## Calls `done` until it is true, at most `seconds`; whether it became true.
static func _wait(done: Callable, seconds: float) -> bool:
	var from := Time.get_ticks_usec()
	while not done.call():
		var waited := Time.get_ticks_usec() - from
		if waited > seconds * 1e6:
			return false
		# Awake for the first milliseconds, where the answer is due: a sleep lasts 1 ms or more on Windows
		if waited > 4000:
			OS.delay_usec(200)
	return true


## The settings of a node that can be sent: its exported values.
static func settings_of(node: Node) -> PackedStringArray:
	var out := PackedStringArray()
	for p in node.get_property_list():
		if p.usage & PROPERTY_USAGE_SCRIPT_VARIABLE and p.usage & PROPERTY_USAGE_STORAGE and _can_be_sent(p):
			out.append(p.name)
	return out


## Those of SHARED (`which`: its entry for the node).
static func shared_settings_of(node: Node, which: Dictionary) -> Array:
	if which.has("only"):
		return which.only
	return Array(settings_of(node)).filter(func(property: String) -> bool: return not property in which["not"])


func _add_shared(node_name: String, node: Node, which: Dictionary) -> void:
	for property in shared_settings_of(node, which) + which.get("also", []):
		_shared["%s.%s" % [node_name, property]] = [node, StringName(property)]


static func _can_be_sent(p: Dictionary) -> bool:
	return p.type in [TYPE_BOOL, TYPE_INT, TYPE_FLOAT, TYPE_STRING, TYPE_VECTOR2, TYPE_VECTOR3, TYPE_COLOR] \
			or p.type >= TYPE_PACKED_BYTE_ARRAY or p.name in ["extra_layers", "areas"]


## Everything shared, as it is here now.
func _read_scene() -> Dictionary:
	var out := {}
	for key in _shared:
		var value = _shared[key][0].get(_shared[key][1])
		if value is Array: # cloud layers, weather areas
			value = value.map(func(l): return l.pack() if l is WeatherArea else [l.type, l.coverage, l.base, l.top, l.density])
		out[key] = value
	out["cloud_start"] = clouds.get_pattern_start()
	out["light_areas"] = night_lights.light_areas()
	out["light_groups"] = _control.get_light_levels() if is_instance_valid(_control) else {}
	out["buildings"] = buildings.buildings.get_changed()
	out["camera_fov"] = [geo_camera.base_fov, geo_camera.zoom]
	return out


func _find_nodes() -> bool:
	for property in ["entity_manager", "view_manager", "geo_camera", "georeference", "clock", "clouds", "ocean", "night_lights",
			"eye_adaptation", "buildings", "environment", "orbit_camera"]:
		if get(property) == null:
			push_error("IrisChannels: the scene has no %s: this computer runs alone" % property)
			return false
	return true


func _show_view(orientation: Vector3, fov: Variant) -> void:
	view_manager.show_channel(settings.name, orientation, fov)


func _say(text: String) -> void:
	if verbose:
		print("[IrisChannels] ", text)


# --- The main computer ------------------------------------------------------------------------------------------------

func _start_main() -> void:
	_server = TCPServer.new()
	if _server.listen(settings.port) != OK:
		push_error("IrisChannels: port %d is in use: no other computer can join" % settings.port)
	else:
		_say("%s is the main computer; the others join it on port %d" % [settings.name, settings.port])
	var own: Dictionary = settings.channels.get(settings.name, {})
	if own.get("fov") != null:
		_show_view(own.orientation, own.fov)
	entity_manager.detonation_shown.connect(_on_detonation)
	_sender = _After.new()
	_sender.run = _send_state
	add_child(_sender)
	_publish()


func _begin_main(delta: float) -> void:
	IrisTime.hold(IrisTime.own())
	_share_clock()
	_accept()
	for peer in _peers:
		_hear(peer)
	for i in range(_peers.size() - 1, -1, -1):
		if not _peers[i].link.is_open():
			_say("%s left: %s" % [_peers[i].name, _peers[i].link.error])
			_forget(i)
	var main := view_manager.get_main_view()
	if view_manager.channel_view != null:
		# The eye adapts to the main screen; a host's view has no such eye
		eye_adaptation.camera = view_manager.channel_view.camera if main == null else geo_camera
	_publish_wait -= delta
	if _publish_wait <= 0.0:
		_publish_wait = 1.0
		for peer in _peers:
			peer.waited_ms = peer.waited * 1000.0 / maxi(peer.waits, 1)
			peer.waited = 0.0
			peer.waits = 0
		_publish_infos()


func _accept() -> void:
	while _server.is_connection_available():
		_strangers[IrisChannelLink.new(_server.take_connection())] = Time.get_ticks_msec()
	for link: IrisChannelLink in _strangers.keys():
		for message in link.take():
			_strangers.erase(link)
			_welcome(link, message)
			break
		if not link.is_open() or Time.get_ticks_msec() - int(_strangers.get(link, Time.get_ticks_msec())) > 5000:
			link.close("it did not say what it is")
			_strangers.erase(link)


func _welcome(link: IrisChannelLink, hello: Dictionary) -> void:
	var channel := str(hello.get("name", ""))
	var refused := ""
	if int(hello.get("iris_channels", 0)) != PROTOCOL:
		refused = "the main computer has another version of Iris"
	elif channel.is_empty() or channel == settings.name:
		refused = "the main computer itself shows '%s'" % channel
	if not refused.is_empty():
		push_warning("IrisChannels: %s may not join: %s" % [link.address(), refused])
		link.put({"refused": refused})
		link.close(refused)
		return
	for i in _peers.size():
		if _peers[i].name == channel: # started again before its old connection was given up
			_peers[i].link.close("it connected again")
			_forget(i)
			break
	var peer := _Peer.new()
	peer.link = link
	peer.name = channel
	_peers.append(peer)
	var part: Dictionary = settings.channels.get(channel, {})
	if part.is_empty():
		push_warning("IrisChannels: the configuration has no channel '%s': it shows the same as the free camera, or its own views" % channel)
	link.put({"welcome": settings.name, "orientation": part.get("orientation", Vector3.ZERO), "fov": part.get("fov"),
		"wait": settings.longest_wait})
	_say("%s joined from %s" % [channel, link.address()])
	_publish_wait = 0.0


func _forget(index: int) -> void:
	var peer := _peers[index]
	_times_late[peer.name] = int(_times_late.get(peer.name, 0)) + peer.times_late
	_peers.remove_at(index)
	_publish_wait = 0.0


func _hear(peer: _Peer) -> void:
	for message in peer.link.take():
		peer.ready = maxi(peer.ready, int(message.get("ready", 0)))
		peer.missing = int(message.get("missing", 0))
		peer.answered = true


func _on_detonation(ecef: PackedFloat64Array, size: float, kind: int) -> void:
	for peer in _peers:
		peer.events.append([ecef, size, kind, IrisTime.now()])


## Everything of this frame is in its place (after GeoViews): sent to the channels.
func _send_state() -> void:
	if _peers.is_empty():
		_sent_scene = {}
		return
	IrisProfiler.begin(&"Channels: sending")
	var scene := _read_scene()
	var changed := {}
	for key in scene:
		if not _sent_scene.has(key) or _sent_scene[key] != scene[key]:
			changed[key] = scene[key]
	_sent_scene = scene
	var main := view_manager.get_main_view()
	var state := {"state": frame, "time": IrisTime.now(), "date": clock.unix_time, "lock": frame_lock, "rate": clock.time_scale,
		"origin": PackedFloat64Array([geo_camera.latitude, geo_camera.longitude, geo_camera.height, geo_camera.heading, geo_camera.pitch]),
		"flash": fmod(Time.get_unix_time_from_system(), 3600.0),
		"level": eye_adaptation.get_level() if main == null and eye_adaptation.enabled else -1.0,
		"entities": entity_manager.get_situations(), "views": _read_views()}
	night_lights.flash_time = state.flash
	var eye := view_manager.get_eye()
	if eye != null:
		var to_ecef := georeference.get_tx_engine_to_ecef().basis
		var at := to_ecef * eye.global_position
		state["eye"] = PackedFloat64Array([georeference.get_ecef_x() + at.x, georeference.get_ecef_y() + at.y,
				georeference.get_ecef_z() + at.z])
		state["turn"] = (to_ecef * eye.global_basis).orthonormalized().get_rotation_quaternion()
	for peer in _peers:
		if peer.sent - peer.ready > MOST_ON_THEIR_WAY and (peer.answered or not peer.full):
			peer.full = true # it misses the changes of this one
			continue
		var message := state.duplicate()
		message["scene"] = scene if peer.full else changed
		if not peer.events.is_empty():
			message["explosions"] = peer.events
			peer.events = []
		peer.full = false
		peer.sent = frame
		peer.link.put(message)
	IrisProfiler.end()


## Where the host's views look, by name: they follow objects that reach each computer at another moment, and gimbals.
func _read_views() -> Dictionary:
	var out := {}
	for view in view_manager.get_views():
		var c := view.camera
		if view.status.is_empty():
			out[view.view_name] = PackedFloat64Array([c.heading, c.pitch, c.roll, c.latitude, c.longitude, c.height,
				c.anchor_offset.x, c.anchor_offset.y, c.anchor_offset.z])
	return out


## Waits for the channels that keep up, then all draw.
func _let_go() -> void:
	if _peers.is_empty():
		return
	var from := Time.get_ticks_usec()
	for peer in _peers:
		_hear(peer)
		if not peer.in_step and peer.answered and frame - peer.ready <= MOST_ON_THEIR_WAY:
			peer.in_step = true
	if frame_lock:
		_wait(func():
			var waiting := false
			for peer in _peers:
				if not peer.in_step or not peer.link.is_open() or peer.ready >= frame or peer.sent < frame:
					continue
				_hear(peer)
				if peer.ready < frame:
					waiting = true
				else:
					peer.waited += (Time.get_ticks_usec() - from) * 1e-6
			return not waiting, settings.longest_wait)
	for peer in _peers:
		peer.waits += 1
		var behind := frame - peer.ready
		if peer.in_step and (behind > 0 if frame_lock else behind > MOST_ON_THEIR_WAY):
			peer.in_step = false
			peer.times_late += 1
		if frame_lock:
			peer.link.put({"go": frame})


# --- Channels ---------------------------------------------------------------------------------------------------------

func _start_channel() -> void:
	_say("%s follows the main computer %s:%d" % [settings.name, settings.main_address, settings.port])
	_eye = Node3D.new()
	_eye.name = "Eye"
	_eye.top_level = true
	add_child(_eye)
	add_to_group(GeoViews.PLACERS)
	view_manager.views_placed.connect(_place_views)


func _begin_channel() -> void:
	if _link == null:
		_look_for_main()
	if _link == null:
		return
	if _welcomed and bool(_scene.get("lock", true)):
		_wait(func(): return _listen() or not _link.is_open(), settings.longest_wait)
	else:
		_listen()
	_next = _arrived
	_arrived = {}
	if not _link.is_open():
		_lose_main()
	elif not _next.is_empty():
		_state = _next
		_show(_state)
	# else the main computer is busy: the same instant again


## Takes what the main computer sent; whether there is a state to show.
func _listen() -> bool:
	for message in _link.take():
		if message.has("state"):
			_arrived = _join_states(_arrived, message)
		elif message.has("go"):
			_go = maxi(_go, int(message.go))
		elif message.has("welcome"):
			_on_welcome(message)
		elif message.has("refused"):
			_refused = str(message.refused)
			_link.close(_refused)
	return not _arrived.is_empty()


func _look_for_main() -> void:
	if _connecting != null:
		_connecting.poll()
		match _connecting.get_status():
			StreamPeerTCP.STATUS_CONNECTED:
				_link = IrisChannelLink.new(_connecting)
				_link.put({"iris_channels": PROTOCOL, "name": settings.name})
				_connecting = null
			StreamPeerTCP.STATUS_CONNECTING:
				return
			_:
				_connecting = null
				_retry_at = Time.get_ticks_msec() + int(RETRY_SECONDS * 1000.0)
	elif Time.get_ticks_msec() >= _retry_at:
		_connecting = StreamPeerTCP.new()
		if _connecting.connect_to_host(settings.main_address, settings.port) != OK:
			_connecting = null
			_retry_at = Time.get_ticks_msec() + int(RETRY_SECONDS * 1000.0)


func _on_welcome(message: Dictionary) -> void:
	_welcomed = true
	_refused = ""
	settings.longest_wait = float(message.wait)
	_show_view(message.orientation, message.fov)
	_say("%s follows %s" % [settings.name, message.welcome])


## Several states that waited together: the newest one, with what changed and exploded in all of them.
static func _join_states(older: Dictionary, newer: Dictionary) -> Dictionary:
	if not older.is_empty():
		newer["scene"] = (older.scene as Dictionary).merged(newer.scene, true)
		newer["explosions"] = older.get("explosions", []) + newer.get("explosions", [])
	return newer


func _show(state: Dictionary) -> void:
	if not following:
		following = true
		IrisTime.join(state.time)
		_own_eye = eye_adaptation.enabled
		_own_damage = buildings.detonation_damage
		environment.active = false
		buildings.detonation_damage = false
		clock.paused = true
		geo_camera.time_keys = false
		view_manager.camera_controls_blocked = true
		view_manager.origin_follows = false
		view_manager.given_eye = _eye
		orbit_camera.stop()
		orbit_camera.process_mode = Node.PROCESS_MODE_DISABLED
	frame = state.state
	_scene.merge(state.scene, true)
	_scene["lock"] = state.lock
	IrisTime.hold(state.time)
	_share_clock()
	clock.unix_time = state.date
	clock.time_scale = state.rate
	clock.time_changed.emit(clock.unix_time)
	_apply_scene(state.scene)
	# The same floating origin: sky, clouds and light are worked out for it
	var o: PackedFloat64Array = state.origin
	if geo_camera.latitude != o[0] or geo_camera.longitude != o[1] or geo_camera.height != o[2]:
		geo_camera.set_lla(o[0], o[1], o[2])
	geo_camera.set_view(o[3], o[4])
	if state.has("eye"):
		_eye_ecef = state.eye
		_eye_turn = state.turn
	entity_manager.follow(state.entities)
	_count_missing()
	for e in state.get("explosions", []):
		IrisTime.hold(e[3]) # it began when it did there, which can be a frame ago
		var explosion := entity_manager.spawn_detonation(e[0], e[1], e[2])
		IrisTime.hold(state.time)
		if explosion != null and e[3] < state.time:
			explosion._process(0.0) # nodes that come during a frame are first processed in the next one
	night_lights.flash_time = state.flash
	eye_adaptation.enabled = state.level >= 0.0
	eye_adaptation.fixed_level = state.level
	eye_adaptation.camera = view_manager.channel_view.camera if view_manager.channel_view != null else geo_camera


func _count_missing() -> void:
	var n := entity_manager.count_missing()
	var now := Time.get_ticks_msec()
	if n == 0 or _complete_at == 0:
		_complete_at = now
		_missing = 0
	elif now - _complete_at > LONGEST_MISSING * 1000.0:
		if _missing == 0:
			push_warning("IrisChannels: %d entities of the main computer did not reach %s over Sen: check its queries and the network, or start it again"
					% [n, settings.name])
		_missing = n


func _apply_scene(changed: Dictionary) -> void:
	for key in changed:
		var value = changed[key]
		if _shared.has(key):
			if key == "Atmosphere.areas":
				value = Array((value as Array).map(WeatherArea.unpack), TYPE_OBJECT, &"Resource", WeatherArea)
			elif value is Array:
				var layers: Array[CloudLayer] = []
				for l in value:
					var layer := CloudLayer.new()
					layer.type = l[0]
					layer.coverage = l[1]
					layer.base = l[2]
					layer.top = l[3]
					layer.density = l[4]
					layers.append(layer)
				value = layers
			_shared[key][0].set(_shared[key][1], value)
	if changed.has("camera_fov"):
		geo_camera.base_fov = changed.camera_fov[0]
		geo_camera.set_zoom(changed.camera_fov[1], true)
	if changed.has("light_areas"):
		night_lights.clear_light_areas()
		for area in changed.light_areas:
			var a: Dictionary = changed.light_areas[area]
			night_lights.set_light_area(area, a.latitude, a.longitude, a.radius, a.level)
	if changed.has("light_groups"):
		night_lights.clear_light_groups()
		for group in changed.light_groups:
			night_lights.set_light_group(group, changed.light_groups[group])
	# These wait until the clouds and the tileset's list of buildings are there
	if not (_scene.cloud_start as PackedFloat64Array).is_empty() and clouds.get_pattern_start() != _scene.cloud_start:
		clouds.set_pattern_start(_scene.cloud_start)
	var states := buildings.buildings.get_changed()
	if states != _scene.buildings:
		for ref in states:
			if not _scene.buildings.has(ref):
				buildings.set_state(ref, TileBuildings.INTACT)
		for ref in _scene.buildings:
			buildings.set_state(ref, _scene.buildings[ref])


## GeoViews.PLACERS: the eye, relative to the floating origin.
func place_on_origin() -> void:
	if _eye_ecef.is_empty():
		return
	var to_engine := georeference.get_tx_ecef_to_engine().basis
	_eye.global_transform = Transform3D(to_engine * Basis(_eye_turn), IrisFx.ecef_to_engine(georeference, _eye_ecef))


## The host's views look where they do on the main computer.
func _place_views() -> void:
	if not following or _state.is_empty():
		return
	for view in view_manager.get_views():
		var v: PackedFloat64Array = _state.views.get(view.view_name, PackedFloat64Array())
		if v.is_empty() or not view.status.is_empty():
			continue
		view.camera.set_view(v[0], v[1], v[2])
		if view.kind == IgView.Kind.FREE:
			view.camera.set_lla(v[3], v[4], v[5])
		else:
			view.camera.anchor_offset = Vector3(v[6], v[7], v[8])


func _wait_for_go() -> void:
	if _next.is_empty():
		return # no new state: this frame was answered already
	_link.put({"ready": frame, "missing": _missing})
	if not bool(_scene.lock):
		return
	_wait(func():
		_listen() # the next state can come right behind
		return _go >= frame or not _link.is_open(), settings.longest_wait * 2.0)


## The main computer is gone: this one goes on by itself.
func _lose_main() -> void:
	_say("%s has lost the main computer: %s" % [settings.name, _link.error])
	_link = null
	_welcomed = false
	_scene = {}
	_state = {}
	_next = {}
	_arrived = {}
	_missing = 0
	_complete_at = 0
	_go = 0
	_retry_at = Time.get_ticks_msec() + int(RETRY_SECONDS * (1000.0 if _refused.is_empty() else 10000.0))
	if not following:
		return
	following = false
	IrisTime.release()
	entity_manager.stop_following()
	clock.paused = false
	environment.active = true
	buildings.detonation_damage = _own_damage
	view_manager.origin_follows = true
	night_lights.flash_time = NAN
	_set_water_time(NAN)
	eye_adaptation.fixed_level = -1.0
	eye_adaptation.enabled = _own_eye


## The waves and the water shaders on the shared clock.
func _share_clock() -> void:
	_set_water_time(IrisTime.now())


func _set_water_time(time: float) -> void:
	ocean.shared_time = time
	if _ground_weather != null:
		_ground_weather.shared_time = time # the rings of raindrops in the puddles
	if _plant_wind != null:
		_plant_wind.shared_time = time
	if _inland_water != null:
		_inland_water.shared_time = time
	if _flood_water != null:
		_flood_water.shared_time = time
	if _glass != null:
		_glass.shared_time = time # drops and wipers
	if _tile_motion != null:
		_tile_motion.shared_time = time # flags, wires, fountains, traffic lights


# --- Sen --------------------------------------------------------------------------------------------------------------

func _publish() -> void:
	var sen := get_node_or_null(^"/root/Sen")
	if sen == null or not sen.is_running():
		return # IrisSenControl says so
	var bus: String = get_node(^"/root/IrisConfig").get_publish_bus()
	_object = SenChannels.ChannelGroupBase.new(object_name)
	_object.frameLock = frame_lock
	_object.channels = channel_infos()
	_object.property_set_remotely.connect(func(property: StringName, value: Variant):
		if property == &"frameLock":
			frame_lock = bool(value))
	_object.publish_failed.connect(func(error): push_error("IrisChannels: cannot publish %s on %s: %s" % [object_name, bus, error]))
	if _object.publish(bus, {"mainChannel": settings.name}) != OK:
		push_error("IrisChannels: cannot publish %s on %s" % [object_name, bus])


func _publish_infos() -> void:
	if _object != null:
		_object.channels = channel_infos()


## Runs right after GeoViews (process priority 50) has placed the origin, the entities and the cameras.
class _After extends Node:
	var run: Callable

	func _init() -> void:
		process_priority = IrisOrder.AFTER_ORIGIN

	func _process(_delta: float) -> void:
		run.call()
