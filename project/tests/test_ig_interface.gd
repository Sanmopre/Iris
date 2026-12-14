extends SceneTree
## Windowed end-to-end test of Iris' side of ig_interface on Sen, with the three F-18s over Madrid
## (sen-recordings/simple_planes), this script acting as the host:
##   godot --path project -s res://tests/test_ig_interface.gd --resolution 1600x900 -- [options]
## Options: replay=<recording dir> (starts it with replay_a400.bat once the tiles are loaded, stops it at the
## end; without it, start the replay yourself), shots=<dir> (screenshots), seconds=<jitter measurement, 15>.
##
## 1. RequestManager: finds Iris' "request_manager" on ig.control through a Sen query, as a host would, and
##    calls requestHatHot (geodetic and entity, every request type), requestPersistentHatHot (the response
##    objects appear on a bus and update), deleteRequest, and a line-of-sight method (not implemented: fails).
## 2. Views: publishes the views of tests/ig/host_views.yaml on ig.env (chase, orbit, free, NVG sensor view,
##    switched to IR, then EO with the iris_eo module, by the host for a while)
##    and checks what Iris makes of them: camera placement in the entity frame, orbit radius and focus, roll
##    lock, geodetic placement, field of view letterbox, pixel replication, mirror, sensor image, the main
##    window and the floating origin following it, no jitter of the followed aircraft, a host change of a
##    view, F2 (free-fly) and removing a view.

const VIEWS_YAML := "res://tests/ig/host_views.yaml"
const HITCH := 0.1

var _failures := 0
var _replay_pid := -1


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  ", "ok  " if ok else "FAIL", " ", what)
	if not ok:
		_failures += 1


func _now() -> float:
	return Time.get_ticks_usec() * 1e-6


func frames(n: int) -> void:
	for i in n:
		await process_frame


func run() -> void:
	var options := {}
	for arg in OS.get_cmdline_user_args():
		var parts := arg.split("=", true, 1)
		options[parts[0]] = parts[1] if parts.size() > 1 else ""
	var shots: String = options.get("shots", "")
	if shots != "":
		DirAccess.make_dir_recursive_absolute(shots)

	var main: Node = load("res://scenarios/formation_madrid.tscn").instantiate()
	main.get_node("CelestialClock").paused = true
	main.get_node("DebugPanel").start_visible = false
	var strip := main.get_node_or_null("EntityViews")
	if strip != null:
		main.remove_child(strip) # the host's views replace the scenario's own chase strip
		strip.free()
	root.add_child(main)
	var manager: BaseEntityManager = main.get_node("BaseEntityManager")
	manager.verbose = false
	var views: IgViewManager = main.get_node("IgViewManager")
	var requests: IgRequestManager = main.get_node("IgRequestManager")
	var ts: Cesium3DTileset = main.get_node("CesiumGeoreference/LocalTileset")

	print("== loading tiles")
	var start := _now()
	var quiet := 0
	while quiet <= 60 and _now() - start < 120.0:
		await process_frame
		var st: Dictionary = ts.get_frame_stats()
		quiet = quiet + 1 if int(st.get("load_queue", 0)) == 0 and int(st.get("tiles_created", 0)) == 0 else 0
	var ls := main.get_node_or_null("LoadingScreen")
	if ls:
		ls.visible = false
	if options.has("replay"):
		_start_replay(options["replay"])

	print("== waiting for the F-18s")
	start = _now()
	while _now() - start < 120.0:
		await process_frame
		if ["F-18_1", "F-18_2", "F-18_3"].all(func(n): return manager.find_entity(n) != null and manager.find_entity(n).has_spatial):
			break
	var f18 := ["F-18_1", "F-18_2", "F-18_3"].map(func(n): return manager.find_entity(n))
	check(f18.all(func(e): return e != null), "F-18_1..3 on ig.result (found by Sen object name)")
	if not f18.all(func(e): return e != null):
		_finish()
		return
	await frames(30)

	await _test_requests(requests, manager)
	await _test_views(views, manager, main, float(options.get("seconds", "15")), shots)
	_finish()


# -------------------------------------------------------------------------------------------------
# RequestManager

func _test_requests(requests: IgRequestManager, manager: BaseEntityManager) -> void:
	print("== RequestManager on Sen")
	var sen := root.get_node("Sen") as SenClient
	var sub := sen.open("SELECT * FROM %s" % requests.bus)
	var rm: SenObject = null
	var start := _now()
	while rm == null and _now() - start < 10.0:
		await process_frame
		for obj in sub.get_objects():
			if obj.get_local_name() == requests.object_name or obj.get_name() == requests.object_name:
				rm = obj
	check(rm != null and rm.is_a("ig_interface.RequestManager"), "%s found on %s (ig_interface.RequestManager)" % [requests.object_name, requests.bus])
	if rm == null:
		return

	var e1 := manager.find_entity("F-18_1")
	var lla := e1.get_lla()
	var geodetic := func(type: int, alt := 3000.0) -> Dictionary:
		return {"type": "ig_interface.GeodeticHatHotRequest", "value": {"source": {"lat": lla[0], "lon": lla[1], "alt": alt}, "type": type}}
	var entity := func(entity_name: String, type: int) -> Dictionary:
		return {"type": "ig_interface.EntityHatHotRequest", "value": {"entityName": entity_name, "offset": {"x": 0.0, "y": 0.0, "z": 0.0}, "type": type}}

	var r: Dictionary = await _call(rm, "requestHatHot", [geodetic.call(2)])
	var body: Dictionary = r.get("result", {}) if r.get("result") is Dictionary else {}
	check(r.ok and body.get("valid", false), "requestHatHot geodetic extended under F-18_1: valid (%s)" % _short(r))
	if r.ok and body.get("valid", false):
		var hot := float(body.hot)
		check(hot > 450.0 and hot < 1000.0, "  HOT %.1f m (Madrid terrain, ellipsoid height)" % hot)
		check(absf(float(body.hat) - (3000.0 - hot)) < 0.01, "  HAT %.1f m = 3000 - HOT" % float(body.hat))
		check(body.get("normal") is Dictionary and float(body.normal.elevation) > 45.0, "  normal %s" % body.get("normal"))
		check(body.get("material") != null, "  material %s" % body.get("material"))
	r = await _call(rm, "requestHatHot", [geodetic.call(0)])
	body = r.get("result", {}) if r.get("result") is Dictionary else {}
	check(r.ok and body.get("valid", false) and body.get("hat") != null and body.get("hot") == null and body.get("normal") == null,
			"requestHatHot type hat: only HAT (%s)" % _short(r))
	r = await _call(rm, "requestHatHot", [geodetic.call(1)])
	body = r.get("result", {}) if r.get("result") is Dictionary else {}
	check(r.ok and body.get("valid", false) and body.get("hot") != null and body.get("hat") == null, "requestHatHot type hot: only HOT (%s)" % _short(r))

	r = await _call(rm, "requestHatHot", [entity.call("F-18_1", 2)])
	body = r.get("result", {}) if r.get("result") is Dictionary else {}
	var height := e1.get_lla()[2]
	check(r.ok and body.get("valid", false) and absf(float(body.get("hat", 0.0)) + float(body.get("hot", 0.0)) - height) < 30.0,
			"requestHatHot entity F-18_1: HAT %s + HOT %s = its height %.0f m" % [body.get("hat"), body.get("hot"), height])
	r = await _call(rm, "requestHatHot", [entity.call("no_such_entity", 2)])
	body = r.get("result", {}) if r.get("result") is Dictionary else {}
	check(r.ok and not body.get("valid", true), "requestHatHot unknown entity: answered, not valid")

	# Persistent requests: response objects on a bus of the host's choice
	var out_bus := "ig.hathot"
	var out := sen.open("SELECT * FROM %s" % out_bus)
	r = await _call(rm, "requestPersistentHatHot", [entity.call("F-18_2", 2), {"name": "hathot_f18_2", "bus": out_bus}, 10])
	check(r.ok, "requestPersistentHatHot entity F-18_2 every 10 frames (%s)" % _short(r))
	r = await _call(rm, "requestPersistentHatHot", [geodetic.call(1, 0.0), {"name": "hathot_point", "bus": out_bus}, 30])
	check(r.ok, "requestPersistentHatHot geodetic every 30 frames (%s)" % _short(r))
	var objs := await _wait_objects(out, ["hathot_f18_2", "hathot_point"], 5.0)
	var resp: SenObject = objs.get("hathot_f18_2")
	check(resp != null and resp.is_a("ig_interface.EntityHatHotExtendedResponse"), "hathot_f18_2 published on %s as EntityHatHotExtendedResponse" % out_bus)
	check(objs.get("hathot_point") != null and objs.hathot_point.is_a("ig_interface.GeodeticHatHotResponse"), "hathot_point published as GeodeticHatHotResponse")
	if resp != null:
		check(str(resp.get_property("request").get("entityName", "")) == "F-18_2", "  request (static) = %s" % resp.get_property("request"))
		var changes := [0]
		resp.property_changed.connect(func(n, _v): if n == &"response": changes[0] += 1)
		await create_timer(2.0).timeout
		var last: Dictionary = resp.get_property("response")
		check(last.get("valid", false) and changes[0] >= 5, "  response updated %d times in 2 s, last %s" % [changes[0], _body(last)])
	r = await _call(rm, "deleteRequest", [{"name": "hathot_f18_2", "bus": out_bus}])
	check(r.ok, "deleteRequest hathot_f18_2")
	r = await _call(rm, "deleteRequest", [{"name": "hathot_point", "bus": out_bus}])
	start = _now()
	while out.size() > 0 and _now() - start < 5.0:
		await process_frame
	check(out.size() == 0, "  response objects gone from %s" % out_bus)
	r = await _call(rm, "deleteRequest", [{"name": "hathot_f18_2", "bus": out_bus}])
	check(not r.ok, "deleteRequest of a request that does not exist fails (%s)" % r.error)
	var source := {"key": 0, "value": {"position": {"lat": lla[0], "lon": lla[1], "alt": 3000.0}, "orientation": {"yaw": 0.0, "pitch": 0.0, "roll": 0.0}}}
	r = await _call(rm, "requestVectorLineOfSight", [source, 0.0, -10.0, 0.0, 5000.0, SenLineOfSightRequests.MaterialMask.new().to_dict(), 0])
	check(not r.ok and "not implemented" in r.error, "requestVectorLineOfSight not implemented yet: fails (%s)" % r.error)
	out.close()
	sub.close()


func _call(obj: SenObject, method: String, args: Array) -> Dictionary:
	var call := obj.call_method(method, args)
	await call.completed
	return {ok = call.ok, result = call.result, error = call.error}


func _short(r: Dictionary) -> String:
	return r.error if not r.ok else _body(r.result) if r.result is Dictionary else str(r.result)


func _body(b: Dictionary) -> String:
	var parts := []
	for k in ["valid", "hat", "hot", "material", "normal"]:
		var v = b.get(k)
		parts.append("%s=%s" % [k, ("%.1f" % v) if v is float else str(v)])
	return " ".join(parts)


func _wait_objects(sub: SenSubscription, names: Array, timeout: float) -> Dictionary:
	var found := {}
	var start := _now()
	while found.size() < names.size() and _now() - start < timeout:
		await process_frame
		for obj in sub.get_objects():
			if obj.get_name() in names:
				found[obj.get_name()] = obj
	return found


# -------------------------------------------------------------------------------------------------
# Views

func _test_views(views: IgViewManager, manager: BaseEntityManager, main: Node, seconds: float, shots: String) -> void:
	print("== host views (%s on %s)" % [VIEWS_YAML, views.bus])
	# The file is read with Sen's YAML loader; the values are set one by one (SenLocalObject.load_yaml does not
	# take variants written as {type: <unqualified name>, value: ...} yet, set_property does).
	var host := {}
	var config: Variant = SenLocalObject.read_yaml(VIEWS_YAML)
	for entry: Dictionary in config.get("objects", []):
		var view_name := str(entry.get("name", ""))
		var obj: SenLocalObjectBase = SenView.SensorViewBase.new(view_name) if entry.get("class") == "ig_interface.SensorView" 				else SenView.ViewBase.new(view_name)
		for key in entry:
			if not key in ["name", "class", "bus"]:
				obj.sen_local.set_property(key, entry[key])
		check(obj.publish(str(entry.get("bus", views.bus))) == OK, "%s (%s) published from YAML" % [view_name, obj.get_sen_class()])
		host[view_name] = obj
	var start := _now()
	while views.get_views().size() < 4 and _now() - start < 10.0:
		await process_frame
	await frames(30)
	check(views.get_views().size() == 4, "Iris shows %d views" % views.get_views().size())
	var chase := views.get_view("chase_f18_1")
	var orbit := views.get_view("orbit_f18_2")
	var free := views.get_view("free_madrid")
	var nvg := views.get_view("cockpit_f18_3")
	if [chase, orbit, free, nvg].has(null):
		return
	for v in views.get_views():
		check(v.status.is_empty() and v.viewport.render_target_update_mode == SubViewport.UPDATE_ALWAYS,
				"%s renders (%s)" % [v.view_name, "main window" if v.is_main else "inset"])

	print("== main window")
	check(views.get_main_view() == chase, "chase_f18_1 fills the window (first by name)")
	check(root.disable_3d and not main.get_node("GeoCamera").current, "the free-fly GeoCamera does not render meanwhile")
	var aspect := chase.wanted_aspect()
	var img: Vector2 = chase.get_node("Image").size
	check(absf(img.x / img.y - aspect) < 0.01, "fov -32/32/-18/18: image letterboxed to %.3f (%.0f x %.0f)" % [aspect, img.x, img.y])

	print("== placement")
	var e1 := manager.find_entity("F-18_1")
	var local := e1.global_transform.affine_inverse() * chase.camera.global_position
	check(local.distance_to(Vector3(0, 8, 60)) < 0.05, "chase camera at x -60, z +8 in F-18_1's frame (%s)" % local)
	var fwd := (e1.global_transform.basis.inverse() * -chase.camera.global_transform.basis.z).normalized()
	check(fwd.distance_to(Vector3(0, sin(deg_to_rad(-5.0)), -cos(deg_to_rad(-5.0)))) < 0.002, "  looking forward, 5 degrees down (%s)" % fwd)
	var gap := chase.camera.global_position.length()
	check(gap < views.recenter_distance + 100.0, "the floating origin follows the main view (camera %.0f m from it, re-centred past %.0f m)" % [gap, views.recenter_distance])

	var e2 := manager.find_entity("F-18_2")
	var d := orbit.camera.global_position.distance_to(e2.global_position)
	check(absf(d - 120.0) < 0.05, "orbit_f18_2 at radius %.2f m (120)" % d)
	var centre := orbit.camera.unproject_position(e2.global_position)
	var vp_size := Vector2(orbit.viewport.size)
	check(centre.distance_to(vp_size * 0.5) < 1.0, "  F-18_2 at the centre of the view (%s of %s)" % [centre, vp_size])
	var lla2 := e2.get_lla() # the local vertical at F-18_2
	var georef: CesiumGeoreference = main.get_node("CesiumGeoreference")
	var lat := deg_to_rad(lla2[0])
	var lon := deg_to_rad(lla2[1])
	var up := (georef.get_tx_ecef_to_engine().basis * Vector3(cos(lat) * cos(lon), cos(lat) * sin(lon), sin(lat))).normalized()
	check(absf(orbit.camera.global_transform.basis.x.dot(up)) < 0.01, "  roll locked: horizon level (right . up = %.4f)" % orbit.camera.global_transform.basis.x.dot(up))

	var cam_lla := free.camera.get_lla()
	check(absf(cam_lla[0] - 40.4165) < 1e-6 and absf(cam_lla[1] + 3.7026) < 1e-6 and absf(cam_lla[2] - 3000.0) < 0.01,
			"free_madrid at 40.4165, -3.7026, 3000 m (%s)" % cam_lla)
	check(absf(free.camera.pitch + 63.5) < 0.01, "  pitch -63.5")
	check(free.get_node("Image").flip_h and not free.get_node("Image").flip_v, "  mirror horizontal")
	var fimg: Vector2 = free.get_node("Image").size
	check(Vector2i(fimg / 2.0) == free.viewport.size, "  2x2 pixel replication: rendered at %s for %s" % [free.viewport.size, fimg])

	var vp := views.viewpoint_for(manager.find_entity("F-18_3"), SenBasicTypes.ViewPoint.cockpit)
	var e3 := manager.find_entity("F-18_3")
	var local3 := e3.global_transform.affine_inverse() * nvg.camera.global_position
	check(local3.distance_to(Vector3(vp[1], vp[2], -vp[0])) < 0.05, "cockpit_f18_3 at the cockpit viewpoint (%s)" % local3)

	print("== jitter of the followed aircraft (%.0f s)" % seconds)
	var tracked := {chase: e1, orbit: e2, nvg: e3}
	var stats := {}
	for v in tracked:
		stats[v] = {p1 = null, p2 = null, sum2 = 0.0, peak = 0.0, n = 0}
	var last := _now()
	var t0 := last
	var next_shot := 1.0
	var shot := 0
	var hitches := 0
	var frame_times := PackedFloat64Array()
	var max_gap := 0.0
	while _now() - t0 < seconds:
		await process_frame
		var now := _now()
		var dt := now - last
		last = now
		frame_times.append(dt)
		max_gap = maxf(max_gap, chase.camera.global_position.length())
		if dt > HITCH:
			hitches += 1
			for v in stats:
				stats[v].p1 = null
				stats[v].p2 = null
			continue
		for v: IgView in tracked:
			var s: Dictionary = stats[v]
			var p := v.camera.unproject_position(tracked[v].global_position)
			if s.p1 != null and s.p2 != null:
				var jerk: float = (p - 2.0 * s.p1 + s.p2).length()
				s.sum2 += jerk * jerk
				s.peak = maxf(s.peak, jerk)
				s.n += 1
			s.p2 = s.p1
			s.p1 = p
		if shots != "" and now - t0 >= next_shot:
			_shot(shots, "ig_views_%02d.png" % shot)
			shot += 1
			next_shot += seconds / 3.0
	frame_times.sort()
	var total := 0.0
	for t in frame_times:
		total += t
	print("  frames %d, frame time mean %.1f ms, p99 %.1f ms, max %.1f ms; main view up to %.0f m from the origin" % [
			frame_times.size(), 1000.0 * total / maxf(frame_times.size(), 1), 1000.0 * frame_times[int(frame_times.size() * 0.99)],
			1000.0 * frame_times[-1], max_gap])
	check(max_gap < views.recenter_distance + 100.0, "the origin keeps up with the main view")
	for v: IgView in tracked:
		var s: Dictionary = stats[v]
		var rms := sqrt(s.sum2 / maxf(s.n, 1))
		check(s.n > 100 and rms <= 0.25 and s.peak <= 1.5, "%s: %s still in its view, rms %.3f px, peak %.2f px (%d frames, %d hitches skipped)" % [
				v.view_name, tracked[v].display_name, rms, s.peak, s.n, hitches])

	print("== sensor view")
	var screen := root.get_texture().get_image()
	var rect := Rect2i(nvg.global_position + nvg.get_node("Image").position, nvg.get_node("Image").size)
	var sum := Color(0, 0, 0)
	var count := 0
	for y in range(rect.position.y, rect.end.y, 4):
		for x in range(rect.position.x, rect.end.x, 4):
			sum += screen.get_pixel(x, y)
			count += 1
	sum = sum / maxf(count, 1)
	check(sum.g > sum.r * 1.5 and sum.g > sum.b * 1.5 and sum.g > 0.05, "cockpit_f18_3 NVG image is green (mean %s)" % sum)

	print("== infrared sensor view")
	host["cockpit_f18_3"].sen_local.set_property(&"sensorType", 2) # ir
	await create_timer(0.5).timeout
	var infrared := Infrared.find(self)
	check(infrared != null and infrared.is_thermal(nvg.camera), "cockpit_f18_3 sensorType ir: a thermal camera")
	await frames(10)
	screen = root.get_texture().get_image()
	sum = Color(0, 0, 0)
	for y in range(rect.position.y, rect.end.y, 4):
		for x in range(rect.position.x, rect.end.x, 4):
			sum += screen.get_pixel(x, y)
	sum = sum / maxf(count, 1)
	check(absf(sum.g - sum.r) < 0.02 and absf(sum.g - sum.b) < 0.02 and sum.g > 0.03,
			"cockpit_f18_3 IR image is grey (mean %s)" % sum)
	if shots != "":
		_shot(shots, "ig_views_ir.png")
	var iris_eo := IrisEo.find(self)
	if iris_eo != null and IrisEo.available():
		print("== EO sensor view (iris_eo module)")
		host["cockpit_f18_3"].sen_local.set_property(&"sensorType", 0) # eo
		await create_timer(0.5).timeout
		check(iris_eo.is_eo(nvg.camera) and not infrared.is_thermal(nvg.camera), "cockpit_f18_3 sensorType eo: an EO camera (thermal off)")
		var eo_sensor: Node = iris_eo.sensor_for(nvg.camera, false)
		check(eo_sensor != null and not eo_sensor.get(&"stage_geometry"), "the host's field of view is kept (EO geometry stage off)")
		if shots != "":
			await frames(30)
			_shot(shots, "ig_views_eo.png")
	host["cockpit_f18_3"].sen_local.set_property(&"sensorType", 1) # back to nvg
	await create_timer(0.5).timeout
	check(not infrared.is_thermal(nvg.camera), "back to nvg: a visible camera again")
	if iris_eo != null and IrisEo.available():
		check(not iris_eo.is_eo(nvg.camera), "back to nvg: EO off")

	print("== host changes")
	host["chase_f18_1"].viewType = {"key": 1, "value": {"entity": "F-18_1", "situation": {"key": 1, "value": {
			"position": {"x": -100.0, "y": 20.0, "z": 10.0}, "orientation": {"yaw": 10.0, "pitch": -4.0, "roll": 0.0}}}}}
	await create_timer(0.5).timeout
	local = e1.global_transform.affine_inverse() * chase.camera.global_position
	check(local.distance_to(Vector3(20, 10, 100)) < 0.05, "chase_f18_1 moved to x -100, y 20, z 10 by the host (%s)" % local)
	host["chase_f18_1"].fov = null
	await create_timer(0.5).timeout
	img = chase.get_node("Image").size
	check(img == Vector2(root.get_visible_rect().size), "fov cleared: the image fills the window again (%s)" % img)

	views.set_free_fly(true)
	await frames(5)
	check(not root.disable_3d and main.get_node("GeoCamera").current and views.get_main_view() == null and not chase.is_main,
			"F2: free-fly GeoCamera in the window, chase_f18_1 now an inset")
	if shots != "":
		_shot(shots, "ig_views_free_fly.png")
	views.set_free_fly(false)
	await frames(5)
	check(root.disable_3d and views.get_main_view() == chase, "F2 again: the host view is back")

	host["orbit_f18_2"].unpublish()
	start = _now()
	while views.get_view("orbit_f18_2") != null and _now() - start < 5.0:
		await process_frame
	check(views.get_view("orbit_f18_2") == null, "orbit_f18_2 unpublished by the host: its view is gone")
	for k in host:
		host[k].unpublish()
	start = _now()
	while not views.get_views().is_empty() and _now() - start < 5.0:
		await process_frame
	await frames(5)
	check(views.get_views().is_empty() and not root.disable_3d and main.get_node("GeoCamera").current,
			"no host views left: the free-fly GeoCamera has the window")


func _shot(dir: String, file: String) -> void:
	var path := dir.path_join(file)
	root.get_texture().get_image().save_png(path)
	print("  saved ", path)


func _start_replay(recording: String) -> void:
	var bat := ProjectSettings.globalize_path("res://").path_join("../replay_a400.bat").simplify_path()
	_replay_pid = OS.create_process("cmd.exe", ["/c", bat.replace("/", "\\"), recording.replace("/", "\\")])
	print("  replay started: %s (pid %d)" % [recording, _replay_pid])


func _finish() -> void:
	if _replay_pid > 0:
		OS.execute("taskkill", ["/F", "/T", "/PID", str(_replay_pid)])
	print("== %s" % ("PASS" if _failures == 0 else "%d FAILURES" % _failures))
	quit(1 if _failures > 0 else 0)
