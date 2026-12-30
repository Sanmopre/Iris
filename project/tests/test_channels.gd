extends SceneTree
## Headless test of one scene on several computers (IrisChannels), with two Iris processes on this one:
##   godot --headless --path project -s res://tests/test_channels.gd
##
## This process is the main computer, and the host: it publishes a turning aircraft, a view that follows it, and changes the
## weather, lights and buildings. It starts itself again as the channel "left". Both note down every frame they show, and the
## notes must agree frame by frame: time, date, positions, eye, weather. Then: a slow channel, a killed one, one that comes
## back, one that may not join, and a channel whose main computer goes away.

const TIMEOUT := 40.0
const FOLDER := "user://test_channels"
const LAT := 40.4100
const LON := -3.7100
const M := 1.0 / 111320.0 # about a metre, in degrees of latitude
const BUS := "ig.env"
const JET := {"entityKind": 1, "domain": 2, "countryCode": 225, "category": 1, "subcategory": 3, "specific": 0, "extra": 0}

var _failures := 0
var _port := 0
var _main: Node
var _channels: IrisChannels
var _notes := {} # frame -> what was shown
var _aircraft: SenRprPhysicalV20.AircraftBase
var _person: SenRprPhysicalV20.HumanBase
var _explosions := []


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  ", "ok  " if ok else "FAIL", " ", what)
	if not ok:
		_failures += 1


func until(condition: Callable, timeout := TIMEOUT) -> bool:
	var start := Time.get_ticks_msec()
	while not condition.call():
		if Time.get_ticks_msec() - start > timeout * 1000.0:
			return false
		await process_frame
	return true


func run() -> void:
	var child = IrisSpeedTest.option("--test-channel")
	if child:
		await _be_channel(child, int(IrisSpeedTest.option("--test-port")))
	else:
		await _be_main()


## `role`'s settings, as channel_configuration.yaml would give them.
func _settings(channel: String, port: int) -> IrisChannelSettings:
	var s := IrisChannelSettings.read({"multiChannel": {"enabled": true, "main": "center", "channel": channel, "port": port,
		"longestWaitMilliseconds": 400, "channels": [{"name": "center"},
		{"name": "left", "orientation": {"yaw": -60.0}, "fov": {"left": -30, "right": 30, "bottom": -18, "top": 18}}]}})
	return s


func _start(channel: String, port: int) -> void:
	var config: IrisConfig = root.get_node("IrisConfig")
	config.channels = _settings(channel, port)
	config.tileset_url = ProjectSettings.globalize_path(FOLDER + "/tileset.json")
	_main = load("res://main.tscn").instantiate()
	_main.get_node("DebugPanel").start_visible = false
	root.add_child(_main)
	_channels = _main.get_node("IrisChannels")
	(_main.get_node("BaseEntityManager") as BaseEntityManager).detonation_shown.connect(func(ecef, size, kind):
		_explosions.append([ecef, size, kind, IrisTime.now()]))
	var last := _Last.new()
	last.run = _note
	root.add_child(last)


## What this frame shows.
func _note() -> void:
	if _channels == null or not is_instance_valid(_channels):
		return
	var out := {"frame": _channels.frame, "following": _channels.following, "time": IrisTime.now(), "wall": Time.get_unix_time_from_system()}
	out["date"] = (_main.get_node("CelestialClock") as CelestialClock).unix_time
	var jet := (_main.get_node("BaseEntityManager") as BaseEntityManager).find_entity("jet")
	if jet != null and jet.has_spatial:
		out["jet"] = Array(jet.ecef) + [jet.orientation.x, jet.orientation.y, jet.orientation.z]
		out["jet_at"] = _list(jet.global_position)
	var walker := (_main.get_node("BaseEntityManager") as BaseEntityManager).find_entity("walker")
	if walker != null and walker.behaviour is PersonDriver and walker.behaviour.animator != null:
		var animator: PersonAnimator = walker.behaviour.animator
		out["step"] = walker.behaviour.get_state().phase
		out["feet"] = _list(animator.pose("L Foot").origin) + _list(animator.pose("R Foot").origin) + _list(animator.pose("Head").origin)
	var views := _main.get_node("IgViewManager") as IgViewManager
	var eye := views.get_eye()
	if eye != null:
		out["eye"] = _list(eye.global_position) + _list(-eye.global_basis.z)
	if views.channel_view != null:
		out["screen"] = _list(views.channel_view.camera.global_position) + _list(-views.channel_view.camera.global_basis.z)
	var chase := views.get_view("chase")
	if chase != null:
		out["chase"] = _list(chase.camera.global_position)
	var air: Atmosphere = _main.get_node("Atmosphere")
	var clouds: VolumetricClouds = _main.get_node("VolumetricClouds")
	out["weather"] = [air.visibility, air.fog_visibility, int(air.precipitation), clouds.coverage, clouds.extra_layers.size(), (_main.get_node("Ocean") as Ocean).sea_wind]
	var lights: NightLights = _main.get_node("NightLights")
	out["lights"] = [lights.light_level("street"), lights.light_areas().size()]
	out["buildings"] = (_main.get_node("IrisBuildings") as IrisBuildings).buildings.get_changed()
	out["explosions"] = _explosions.size()
	out["explosion_time"] = _explosions[-1][3] if not _explosions.is_empty() else 0.0
	_notes[_channels.frame] = out
	if _file != null:
		_file.store_line(Marshalls.variant_to_base64(out)) # as text, numbers would be rounded
		_file.flush()


static func _list(v: Vector3) -> Array:
	return [v.x, v.y, v.z]


# --- The channel ------------------------------------------------------------------------------------------------------

var _file: FileAccess


func _be_channel(channel: String, port: int) -> void:
	_file = FileAccess.open("%s/%s.txt" % [FOLDER, channel], FileAccess.WRITE)
	_start(channel, port)
	var start := Time.get_ticks_msec()
	while Time.get_ticks_msec() - start < 240000 and not FileAccess.file_exists(FOLDER + "/stop"):
		await process_frame
		if FileAccess.file_exists(FOLDER + "/slow"):
			OS.delay_msec(900)
		if FileAccess.file_exists(FOLDER + "/forget"): # as if the aircraft had not come over Sen
			DirAccess.remove_absolute(FOLDER + "/forget")
			var entities := _main.get_node("BaseEntityManager") as BaseEntityManager
			if entities.find_entity("jet") != null:
				entities.remove_object(entities.find_entity("jet").sen_object)
	quit()


# --- The main computer ------------------------------------------------------------------------------------------------

## The frames a channel has noted down so far.
func _theirs(channel := "left") -> Array:
	var out := []
	for line in FileAccess.get_file_as_string("%s/%s.txt" % [FOLDER, channel]).split("\n").slice(0, -1): # the last one may be half written
		var note = Marshalls.base64_to_variant(line)
		if note is Dictionary:
			out.append(note)
	return out


## The largest difference between what both showed of `key` in the same frames from `from` on, and in how many.
func _compare(theirs: Array, key: String, from: int) -> Array:
	var worst := 0.0
	var n := 0
	for note in theirs:
		if not note.following or note.frame < from or not _notes.has(note.frame) or not note.has(key) or not _notes[note.frame].has(key):
			continue
		n += 1
		var a = _notes[note.frame][key]
		var b = note[key]
		if a is Array:
			for i in a.size():
				worst = maxf(worst, absf(a[i] - b[i]))
		else:
			worst = maxf(worst, absf(a - b))
	return [worst, n]


func _launch(channel: String) -> int:
	return OS.create_process(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"), "-s",
		"res://tests/test_channels.gd", "--", "--test-channel=" + channel, "--test-port=%d" % _port])


## Says `hello` to the main computer; why it refused.
func _ask(hello: Dictionary) -> String:
	var socket := StreamPeerTCP.new()
	socket.connect_to_host("127.0.0.1", _port)
	await until(func():
		socket.poll()
		return socket.get_status() == StreamPeerTCP.STATUS_CONNECTED)
	var link := IrisChannelLink.new(socket)
	link.put(hello)
	var answers := []
	await until(func():
		answers.append_array(link.take())
		return not answers.is_empty() or not link.is_open(), 5.0)
	return str(answers[0].get("refused", "")) if not answers.is_empty() else ""


func _state_of(channel := "left") -> int:
	for info in _channels.channel_infos():
		if info.name == channel:
			return info.state
	return -1


## The channel shows the aircraft and the person.
func _all_arrived() -> bool:
	var theirs := _theirs()
	return not theirs.is_empty() and theirs[-1].has("jet") and theirs[-1].has("step")


func _in_step() -> bool:
	return _state_of() == SenChannels.ChannelState.inStep


func _be_main() -> void:
	DirAccess.make_dir_recursive_absolute(FOLDER)
	for f in DirAccess.get_files_at(FOLDER):
		DirAccess.remove_absolute(FOLDER.path_join(f))
	_write_tileset()
	_check_settings()
	var probe := TCPServer.new()
	probe.listen(0)
	_port = probe.get_local_port()
	probe.stop()
	_start("center", _port)
	check(_channels.is_main() and _state_of() == SenChannels.ChannelState.absent, "the main computer waits for left")
	_publish_jet()
	var sen := root.get_node("Sen") as SenClient
	var bus: String = root.get_node("IrisConfig").get_publish_bus()
	var sub := sen.open("SELECT iris.ChannelGroup FROM %s" % bus)
	check(await until(func(): return sub.find_by_name("channels") != null), "iris.ChannelGroup is on the publish bus")
	var group := SenChannels.ChannelGroup.new(sub.find_by_name("channels")) if sub.find_by_name("channels") != null else null

	print("== its part of the image")
	var manager: IgViewManager = _main.get_node("IgViewManager")
	manager.show_channel("test", Vector3.ZERO, {"left": -30.0, "right": 30.0, "bottom": -18.0, "top": 18.0})
	await process_frame
	manager.channel_view.set_slot(Rect2(0, 0, 1280, 720), true)
	var part := manager.channel_view
	await process_frame
	await process_frame
	var seen := part.camera.unproject_position(part.camera.global_transform * Vector3(-tan(deg_to_rad(30.0)), tan(deg_to_rad(18.0)), -1.0) )
	var corner := seen * Vector2(part._image.size) / Vector2(part.viewport.size) + part._image.position
	check(part._margin > 0 and corner.length() < 1.0, "the edge of its field of view is the edge of the screen (%s), more is drawn (%d pixels)" % [corner, part._margin])
	manager.show_channel("", Vector3.ZERO, null)

	print("== joining")
	var pid := _launch("left")
	check(await until(_in_step), "left joined and is in step")
	if _failures > 0:
		await _finish([pid])
		return
	check(await until(func(): return group.channels.size() == 1 and group.channels[0].state == SenChannels.ChannelState.inStep),
			"  a host sees it on Sen")
	var controls := sen.open("SELECT iris.IrisControl FROM %s" % bus)
	await _seconds(1.0)
	check(controls.get_objects().size() == 1, "one IrisControl on the publish bus (%d)" % controls.get_objects().size())

	print("== the same frames")
	check(await until(func(): return _notes[_channels.frame].has("jet")), "the aircraft is shown")
	check(await until(func(): return _notes[_channels.frame].has("step")), "a person walks")
	check(await until(_all_arrived), "left has found both on Sen")
	await _seconds(1.0)
	var from := _channels.frame
	var camera: GeoCamera = _main.get_node("GeoCamera")
	for i in 90:
		camera.set_lla(LAT + i * 1e-5, LON, 900.0 + i)
		camera.set_view(i * 2.0, -10.0)
		await process_frame
	await _seconds(0.5)
	var theirs := _theirs()
	for item in [["time", 1e-9, "the time (s)"], ["date", 1e-6, "the simulated date (s)"], ["jet", 1e-9, "where the aircraft is (m, rad)"],
			["jet_at", 1e-3, "  in engine coordinates"], ["eye", 1e-3, "the eye"], ["step", 1e-6, "the step of the person"],
			["feet", 1e-3, "  its feet and head (m)"]]:
		var r := _compare(theirs, item[0], from)
		check(r[1] > 60 and r[0] <= item[1], "%s: at most %s apart in %d frames" % [item[2], String.num_scientific(r[0]), r[1]])
	var turned := 0.0
	for note in theirs:
		if note.frame >= from and note.has("screen"):
			var a := Vector3(note.eye[3], note.eye[4], note.eye[5])
			turned = maxf(turned, absf(a.angle_to(Vector3(note.screen[3], note.screen[4], note.screen[5])) - _angle(-10.0)))
	check(turned < 1e-3, "left looks 60 degrees to the left of it (%s rad off)" % String.num_scientific(turned))
	_check_drawn_together(theirs, from)

	print("== a view of the host")
	var view := SenView.AttachViewBase.new("chase")
	view.entity = "jet"
	view.situation = SenCommon.Situation.from_dict({"position": {"x": -40.0, "y": 0.0, "z": -8.0}, "orientation": {"yaw": 0.0, "pitch": 0.0, "roll": 0.0}})
	check(view.publish(BUS) == OK, "a view behind the aircraft")
	check(await until(func(): return _notes[_channels.frame].has("chase")), "  shown on the main computer")
	await _seconds(1.0)
	from = _channels.frame
	await _seconds(1.0)
	theirs = _theirs()
	for item in [["chase", 1e-3, "where it is"], ["eye", 1e-3, "it is the eye of all screens"]]:
		var r := _compare(theirs, item[0], from)
		check(r[1] > 20 and r[0] <= item[1], "%s: at most %s apart in %d frames" % [item[2], String.num_scientific(r[0]), r[1]])
	view.unpublish()

	print("== the scene")
	var air: Atmosphere = _main.get_node("Atmosphere")
	var clouds: VolumetricClouds = _main.get_node("VolumetricClouds")
	air.visibility = 7000.0
	air.fog_visibility = 300.0
	air.precipitation = Precipitation.Type.SNOW
	clouds.coverage = 0.77
	var layer := CloudLayer.new()
	layer.base = 5000.0
	layer.top = 5600.0
	clouds.extra_layers = [layer] as Array[CloudLayer]
	(_main.get_node("Ocean") as Ocean).sea_wind = 9.0
	(_main.get_node("IrisSenControl") as IrisSenControl).set_light_group("street", 0.5)
	(_main.get_node("NightLights") as NightLights).set_light_area("blackout", LAT, LON, 500.0, 0.0)
	(_main.get_node("IrisBuildings") as IrisBuildings).buildings.set_state("w1", "damaged")
	var facade := CesiumGeoreference.lla_to_ecef(LAT + 1.0, LON, 655.0)
	(_main.get_node("BaseEntityManager") as BaseEntityManager).spawn_detonation(facade, 8.0)
	await _seconds(1.5)
	theirs = _theirs()
	var shown: Dictionary = theirs[-1]
	var mine: Dictionary = _notes[_channels.frame]
	check(_same(shown.weather, mine.weather) and _same(mine.weather, [7000.0, 300.0, Precipitation.Type.SNOW, 0.77, 1, 9.0]),
			"weather, clouds and sea (%s)" % [shown.weather])
	check(shown.lights == [0.5, 1], "a light group at half, and a dark area (%s)" % [shown.lights])
	check(shown.buildings == {"w1": "damaged"}, "a damaged building (%s)" % shown.buildings)
	check(shown.explosions == 1 and shown.explosion_time == mine.explosion_time, "an explosion, once, that began at the same time (%d)" % shown.explosions)

	print("== a slow one")
	FileAccess.open(FOLDER + "/slow", FileAccess.WRITE).close()
	check(await until(func(): return _state_of() == SenChannels.ChannelState.late), "left takes 0.9 s for a frame: late")
	var frames := _channels.frame
	await _seconds(2.0)
	check(_channels.frame - frames > 20, "  the main one goes on without it (%d frames in 2 s)" % (_channels.frame - frames))
	DirAccess.remove_absolute(FOLDER + "/slow")
	check(await until(_in_step), "  in step again once it is fast")
	check(_channels.channel_infos()[0].timesLate >= 1, "  and it was counted")

	print("== without the frame lock")
	group.frameLock = false
	check(await until(func(): return not _channels.frame_lock), "a host switches it off")
	await _seconds(0.5)
	from = _channels.frame
	await _seconds(1.0)
	var r := _compare(_theirs(), "jet", from)
	check(r[1] > 10 and r[0] <= 1e-9, "each frame still agrees (at most %s apart in %d frames)" % [String.num_scientific(r[0]), r[1]])
	group.frameLock = true
	await until(func(): return _channels.frame_lock)

	print("== an entity that does not arrive")
	FileAccess.open(FOLDER + "/forget", FileAccess.WRITE).close()
	check(await until(func(): return "1 entities did not reach" in _channels.describe(), 25.0), "the main computer says that left lacks the aircraft")

	print("== lost and back")
	OS.kill(pid)
	check(await until(func(): return _state_of() == SenChannels.ChannelState.absent), "left is gone")
	pid = _launch("left")
	check(await until(_in_step), "started again, it is in step")
	check(await until(_all_arrived), "  and has found the aircraft and the person")
	await _seconds(1.0)
	shown = _theirs()[-1]
	check(_same(shown.weather, _notes[_channels.frame].weather) and shown.buildings == {"w1": "damaged"}, "  with the scene as it is now")
	check("version" in await _ask({"iris_channels": 0, "name": "right"}), "another version may not join")
	check("center" in await _ask({"iris_channels": IrisChannels.PROTOCOL, "name": "center"}), "nor a second 'center'")
	var stranger := StreamPeerTCP.new()
	stranger.connect_to_host("127.0.0.1", _port)
	await until(func():
		stranger.poll()
		return stranger.get_status() == StreamPeerTCP.STATUS_CONNECTED)
	stranger.put_data("GET / HTTP/1.1\r\n\r\n".to_ascii_buffer())
	check(await until(func():
		stranger.poll()
		return stranger.get_status() != StreamPeerTCP.STATUS_CONNECTED), "what is not from Iris is shut out")
	check(_in_step() and _channels.channel_infos().size() == 1, "  left is not disturbed")

	print("== the main one gone")
	var last_frame := _channels.frame
	_channels.free()
	check(await until(func(): return not _theirs()[-1].following), "left goes on by itself")
	await _seconds(1.0)
	theirs = _theirs()
	check(theirs[-1].time > theirs[-10].time and theirs[-1].date > theirs[-10].date and theirs[-1].has("jet") and last_frame > 0,
			"  its time runs, and the aircraft flies")
	var steps := []
	for i in range(1, theirs.size()):
		if theirs[i - 1].following and not theirs[i].following:
			steps.append(theirs[i].time - theirs[i - 1].time)
	check(steps.size() == 1 and steps[0] >= 0.0 and steps[0] < 2.0, "  from the time it had (%s s later)" % [steps])
	await _finish([pid])


## The angle between a view at `pitch` and the same one turned by 60 degrees about its own up axis.
func _angle(_pitch: float) -> float:
	return deg_to_rad(60.0)


## Both sides noted the wall clock when they had placed the frame, before they wait for each other.
func _check_drawn_together(theirs: Array, from: int) -> void:
	var gaps := []
	for note in theirs:
		if note.frame >= from and _notes.has(note.frame):
			gaps.append(absf(note.wall - _notes[note.frame].wall) * 1000.0)
	gaps.sort()
	check(not gaps.is_empty() and gaps[gaps.size() / 2] < 30.0, "both have a frame ready within %.1f ms (median), %.1f ms (worst)"
			% [gaps[gaps.size() / 2] if not gaps.is_empty() else INF, gaps[-1] if not gaps.is_empty() else INF])


static func _same(a: Array, b: Array) -> bool:
	if a.size() != b.size():
		return false
	for i in a.size():
		if absf(a[i] - b[i]) > 1e-4:
			return false
	return true


func _seconds(s: float) -> void:
	await until(func(): return false, s)


func _finish(pids: Array) -> void:
	FileAccess.open(FOLDER + "/stop", FileAccess.WRITE).close()
	await _seconds(1.0)
	for pid in pids:
		if OS.is_process_running(pid):
			OS.kill(pid)
	print("== done, failures: ", _failures)
	quit(mini(_failures, 1))


func _check_settings() -> void:
	print("== settings")
	var config := {"multiChannel": {"enabled": true, "main": "a", "channels": [{"name": "a"}, {"name": "b", "orientation": {"yaw": 60}}]}}
	var s := IrisChannelSettings.read(config)
	check(s.role == IrisChannelSettings.Role.MAIN and s.name == "a" and s.publish_bus("iris.control") == "iris.control", "no name given: the main one")
	config.multiChannel["channel"] = "b"
	s = IrisChannelSettings.read(config)
	check(s.role == IrisChannelSettings.Role.CHANNEL and s.publish_bus("iris.control") == "iris.control_b" and s.channels.b.orientation.x == 60.0,
			"a channel, with its own bus and direction")
	config.multiChannel["enabled"] = false
	check(IrisChannelSettings.read(config).role == IrisChannelSettings.Role.ALONE, "not enabled: alone")
	check(IrisChannelSettings.read({}).role == IrisChannelSettings.Role.ALONE, "no multiChannel: alone")


## An aircraft that flies at 200 m/s, published 5 times a second.
func _publish_jet() -> void:
	_aircraft = SenRprPhysicalV20.AircraftBase.new("jet")
	var values := {"entityType": JET, "alternateEntityType": JET,
		"entityIdentifier": {"federateIdentifier": {"siteID": 1, "applicationID": 1}, "entityNumber": 1}, "spatial": _spatial(0.0)}
	check(_aircraft.publish("ig.result", values) == OK, "an aircraft is published")
	_person = SenRprPhysicalV20.HumanBase.new("walker")
	values.entityType = {"entityKind": 3, "domain": 1, "countryCode": 198, "category": 130, "subcategory": 0, "specific": 0, "extra": 0}
	values.alternateEntityType = values.entityType
	values.entityIdentifier.entityNumber = 2
	values.spatial = _walk(0.0)
	check(_person.publish("ig.result", values) == OK, "and a person")
	var from := Time.get_ticks_msec()
	var timer := Timer.new()
	timer.wait_time = 0.2
	timer.timeout.connect(func():
		_aircraft.spatial = _spatial((Time.get_ticks_msec() - from) * 1e-3)
		_person.spatial = _walk((Time.get_ticks_msec() - from) * 1e-3))
	root.add_child(timer)
	timer.start()


func _spatial(t: float) -> Dictionary:
	var at := CesiumGeoreference.lla_to_ecef(LAT, LON, 1200.0)
	return {"key": 4, "type": "", "value": {"isFrozen": false,
		"worldLocation": {"x": at[0] + 200.0 * t, "y": at[1], "z": at[2]},
		"orientation": {"psi": 0.1 * t, "theta": 0.0, "phi": 0.0},
		"velocityVector": {"xVelocity": 200.0, "yVelocity": 0.0, "zVelocity": 0.0},
		"accelerationVector": {"xAcceleration": 0.0, "yAcceleration": 0.0, "zAcceleration": 0.0},
		"angularVelocity": {"xAngularVelocity": 0.0, "yAngularVelocity": 0.0, "zAngularVelocity": 0.0}}}


## Somebody who walks east at 1.4 m/s, near the camera.
func _walk(t: float) -> Dictionary:
	var at := CesiumGeoreference.lla_to_ecef(LAT, LON, 899.0)
	var east := Vector3(-sin(deg_to_rad(LON)), cos(deg_to_rad(LON)), 0.0)
	var up := Vector3(cos(deg_to_rad(LAT)) * cos(deg_to_rad(LON)), cos(deg_to_rad(LAT)) * sin(deg_to_rad(LON)), sin(deg_to_rad(LAT)))
	return {"key": 1, "type": "", "value": {"isFrozen": false,
		"worldLocation": {"x": at[0] + east.x * 1.4 * t, "y": at[1] + east.y * 1.4 * t, "z": at[2]},
		"orientation": IrisEffectsDemo._orientation(east, east.cross(up), -up),
		"velocityVector": {"xVelocity": east.x * 1.4, "yVelocity": east.y * 1.4, "zVelocity": 0.0}}}


func _write_tileset() -> void:
	DirAccess.make_dir_recursive_absolute(FOLDER + "/district/states")
	var empty := {"asset": {"version": "1.1"}, "geometricError": 0.0, "root": {"geometricError": 0.0, "refine": "ADD",
			"boundingVolume": {"region": [deg_to_rad(LON - 0.001), deg_to_rad(LAT - 0.001), deg_to_rad(LON + 0.001), deg_to_rad(LAT + 0.001), 600.0, 700.0]}}}
	var top := empty.duplicate(true)
	top.asset["extras"] = {"digital_twin": {"buildings": ["district/buildings.json"]}}
	_write("tileset.json", top)
	_write("district/states/w1_damaged.json", empty)
	_write("district/states/w1_collapsed.json", empty)
	var first := _building("w1", 0.0)
	first.merge({"name": "Casa Ñ", "height": 18.0, "levels": 5, "year_built": 1890, "states": {"damaged": "states/w1_damaged.json", "collapsed": "states/w1_collapsed.json"}})
	_write("district/buildings.json", {"buildings": [first, _building("w2", 30.0)]})


## A square of 16 m, `north` metres off.
func _building(ref: String, north: float) -> Dictionary:
	var s := LAT + (north - 8.0) * M
	var n := LAT + (north + 8.0) * M
	var w := LON - 10.0 * M
	var e := LON + 10.0 * M
	return {"ref": ref, "district": "test", "ground": 650.0, "top": 668.0, "box": [deg_to_rad(w), deg_to_rad(s), deg_to_rad(e), deg_to_rad(n)],
		"outlines": [[[w, s], [e, s], [e, n], [w, n]]]}


func _write(file: String, content: Dictionary) -> void:
	FileAccess.open(FOLDER.path_join(file), FileAccess.WRITE).store_string(JSON.stringify(content))


## Runs after everything was placed and sent.
class _Last extends Node:
	var run: Callable

	func _init() -> void:
		process_priority = 100

	func _process(_delta: float) -> void:
		run.call()
