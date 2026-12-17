extends SceneTree
## Windowed end-to-end test of Iris' side of ig_interface on Sen, with the three F-18s over Madrid
## (sen-recordings/simple_planes), this script acting as the host:
##   godot --path project -s res://tests/test_ig_interface.gd --resolution 1600x900 -- [options]
## Options: replay=<recording dir> (starts it with tests\replay_a400.bat once the tiles are loaded, stops it at the
## end; without it, start the replay yourself), shots=<dir> (screenshots), seconds=<jitter measurement, 15>.
##
## 1. RequestManager: finds Iris' "request_manager" on ig.control through a Sen query, as a host would, and
##    calls requestHatHot (geodetic and entity, every request type), requestVectorLineOfSight and
##    requestSegmentLineOfSight; publishes PersistentHatHotRequest objects and a LineOfSightVectorRequest on ig.env
##    (their "<request>_response" objects appear on requestsResponsesBus and update), changes them and removes them.
## 2. Views: publishes the views and sensors of tests/ig/host_views.yaml on ig.env (an attached chase view, an attached
##    view through an InfraredSensor, a free view, a gimbal view through an ElectroOpticSensor tracking another
##    aircraft) and checks what Iris makes of them: camera placement in the entity frame, geodetic placement, field
##    of view letterbox, mirror, the sensor images (IR, EO), the gimbal tracking its target, the joystick steering
##    it and the function taking over again, the views' iris.ViewFeedback objects, the main window and the
##    floating origin following it, no jitter of the followed aircraft, host changes of a view and of a sensor,
##    F2 (free-fly) and removing views and sensors.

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
	# Not "SELECT * FROM <bus>": Iris' own currentQueries may hold that text, and one process cannot open a query twice
	var sub := sen.open("SELECT ig_interface.RequestManager FROM %s" % requests.bus)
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
		return {"type": "ig_interface.EntityHatHotRequest", "value": {"entityName": entity_name, "offset": {"x": 0.0, "y": 0.0, "z": 0.0}, "type": type, "modelPoints": null}}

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

	# Persistent requests: objects the host publishes (on ig.env, which Iris queries), answered by "<request>_response"
	# objects on the RequestManager's requestsResponsesBus
	var out_bus := str(rm.get_property("requestsResponsesBus"))
	check(out_bus == requests.responses_bus, "requestsResponsesBus = %s" % out_bus)
	var out_entity := sen.open("SELECT ig_interface.EntityHatHotResponse FROM %s" % out_bus)
	var out_geodetic := sen.open("SELECT ig_interface.GeodeticHatHotResponse FROM %s" % out_bus)
	var host_f18 := SenTerrainRequests.PersistentHatHotRequestBase.new("hathot_f18_2")
	var model_points := [{"name": "nose", "x": 0.0, "y": 8.0, "z": 0.0}, {"name": "tail", "x": 0.0, "y": -8.0, "z": 2.0}]
	var f18_request: Dictionary = entity.call("F-18_2", 2)
	f18_request.value["modelPoints"] = model_points
	host_f18.sen_local.set_property("request", f18_request)
	host_f18.updatePeriod = 10
	var host_point := SenTerrainRequests.PersistentHatHotRequestBase.new("hathot_point")
	host_point.sen_local.set_property("request", geodetic.call(1, 0.0))
	host_point.updatePeriod = 30
	check(host_f18.publish("ig.env") == OK and host_point.publish("ig.env") == OK, "PersistentHatHotRequest hathot_f18_2 (entity F-18_2, extended, 2 model points, every 10 frames) and hathot_point (geodetic, hot, every 30) published on ig.env")
	var objs := await _wait_objects(out_entity, ["hathot_f18_2_response"], 5.0)
	objs.merge(await _wait_objects(out_geodetic, ["hathot_point_response"], 5.0))
	var resp: SenObject = objs.get("hathot_f18_2_response")
	check(resp != null and resp.is_a("ig_interface.EntityHatHotExtendedResponse"), "hathot_f18_2_response published on %s as EntityHatHotExtendedResponse" % out_bus)
	check(objs.get("hathot_point_response") != null and objs.hathot_point_response.is_a("ig_interface.GeodeticHatHotResponse"), "hathot_point_response published as GeodeticHatHotResponse")
	if resp != null:
		check(str(resp.get_property("requestName")) == "hathot_f18_2", "  requestName (static) = %s" % resp.get_property("requestName"))
		check(str(resp.get_property("request").get("entityName", "")) == "F-18_2", "  request = %s" % resp.get_property("request"))
		var changes := [0]
		resp.property_changed.connect(func(n, _v): if n == &"response": changes[0] += 1)
		await create_timer(2.0).timeout
		var last: Dictionary = resp.get_property("response")
		check(last.get("valid", false) and changes[0] >= 5, "  response updated %d times in 2 s, last %s" % [changes[0], _body(last)])
		var defs: Array = resp.get_property("contactPointsDef")
		var vals: Array = resp.get_property("contactPointsVal")
		check(defs.map(func(d): return d.get("name")) == ["nose", "tail"], "  contactPointsDef = the host's model points (%s)" % [defs.map(func(d): return d.get("name"))])
		check(vals.size() == 2 and vals.all(func(v): return v.get("valid", false) and v.get("hat") != null and v.get("normal") != null),
				"  contactPointsVal: an extended answer per point (%s)" % [vals.map(func(v): return _body(v))])
		if vals.size() == 2 and vals.all(func(v): return v.get("valid", false)):
			check(absf(float(vals[0].hat) - float(vals[1].hat)) < 30.0, "  nose HAT %.1f, tail HAT %.1f" % [float(vals[0].hat), float(vals[1].hat)])
		# The host changes its request: the same response object answers the new one
		f18_request = entity.call("F-18_3", 2)
		f18_request.value["modelPoints"] = model_points
		host_f18.sen_local.set_property("request", f18_request)
		start = _now()
		while str(resp.get_property("request").get("entityName", "")) != "F-18_3" and _now() - start < 5.0:
			await process_frame
		check(str(resp.get_property("request").get("entityName", "")) == "F-18_3", "  host changes the request to F-18_3: the response answers it")
	# A change of class (geodetic -> entity) publishes the response again as the new class
	host_point.sen_local.set_property("request", entity.call("F-18_1", 0))
	objs = await _wait_objects(out_entity, ["hathot_point_response"], 5.0)
	var point_resp: SenObject = objs.get("hathot_point_response")
	check(point_resp != null and not point_resp.is_a("ig_interface.EntityHatHotExtendedResponse"),
			"hathot_point changed to an entity hat request: response published again as EntityHatHotResponse")
	# Model points on a hat request: an EntityHatHotExtendedResponse, each point answered with HAT only
	var wheel_request: Dictionary = entity.call("F-18_1", 0)
	wheel_request.value["modelPoints"] = [{"name": "wheel", "x": 0.0, "y": 0.0, "z": -2.0}]
	host_point.sen_local.set_property("request", wheel_request)
	start = _now()
	while (point_resp == null or not is_instance_valid(point_resp) or not point_resp.is_a("ig_interface.EntityHatHotExtendedResponse")) and _now() - start < 5.0:
		await process_frame
		point_resp = null
		for obj in out_entity.get_objects():
			if obj.get_name() == "hathot_point_response":
				point_resp = obj
	check(point_resp != null and point_resp.is_a("ig_interface.EntityHatHotExtendedResponse"), "  model points added: published again as EntityHatHotExtendedResponse")
	if point_resp != null:
		await frames(5)
		var vals: Array = point_resp.get_property("contactPointsVal")
		check(vals.size() == 1 and vals[0].get("valid", false) and vals[0].get("hat") != null and vals[0].get("hot") == null,
				"    wheel answered with HAT only (%s)" % [vals.map(func(v): return _body(v))])
	host_f18.unpublish()
	host_point.unpublish()
	start = _now()
	while (out_entity.size() > 0 or out_geodetic.size() > 0) and _now() - start < 5.0:
		await process_frame
	check(out_entity.size() == 0 and out_geodetic.size() == 0, "  host requests removed: response objects gone from %s" % out_bus)
	var source := {"key": 0, "value": {"position": {"lat": lla[0], "lon": lla[1], "alt": 3000.0}, "orientation": {"yaw": 0.0, "pitch": 0.0, "roll": 0.0}}}
	var all_mask := {"object": true, "building": true, "biomeTree": true, "biomeBush": true, "solidGround": true,
		"water": true, "particle": true, "dynamicObject": true, "streamedObject": true, "softGround": true}
	# One-off line of sight: straight down from 3000 m, then from F-18_1 to F-18_2 (entity positions)
	r = await _call(rm, "requestVectorLineOfSight", [source, 0.0, -90.0, 0.0, 10000.0, all_mask, 0])
	check(r.ok and r.result is Array and r.result.size() >= 1 and r.result[0].has("visible"),
			"requestVectorLineOfSight down from 3000 m: %s" % [_los(r)])
	var f18_1 := {"key": 1, "value": {"name": "F-18_1", "offset": {"x": 0.0, "y": 0.0, "z": 0.0}}}
	var f18_2 := {"key": 1, "value": {"name": "F-18_2", "offset": {"x": 0.0, "y": 0.0, "z": 0.0}}}
	r = await _call(rm, "requestSegmentLineOfSight", [f18_1, f18_2, all_mask, 1])
	check(r.ok and r.result is Array and r.result.size() >= 1, "requestSegmentLineOfSight F-18_1 -> F-18_2: %s" % [_los(r)])
	r = await _call(rm, "requestSegmentLineOfSight", [f18_1, {"key": 1, "value": {"name": "nobody", "offset": {"x": 0.0, "y": 0.0, "z": 0.0}}}, all_mask, 0])
	check(not r.ok and "unknown entity" in r.error, "requestSegmentLineOfSight to an unknown entity: fails (%s)" % r.error)

	# Persistent line of sight: a LineOfSightVectorRequest the host publishes, answered on requestsResponsesBus
	var out_los := sen.open("SELECT ig_interface.LineOfSightResponse FROM %s" % out_bus)
	var host_los := SenLineOfSightRequests.LineOfSightVectorRequestBase.new("los_f18_1")
	host_los.sen_local.set_property("source", f18_1)
	host_los.sen_local.set_property("materialMask", all_mask)
	host_los.sen_local.set_property("azimuth", 0.0)
	host_los.sen_local.set_property("elevation", -30.0)
	host_los.sen_local.set_property("minRange", 0.0)
	host_los.sen_local.set_property("maxRange", 20000.0)
	host_los.sen_local.set_property("responseCoordinateSystem", 1)
	host_los.sen_local.set_property("extended", true)
	host_los.updatePeriod = 5
	check(host_los.publish("ig.env") == OK, "LineOfSightVectorRequest los_f18_1 (from F-18_1, 30 deg down, every 5 frames) published on ig.env")
	var los_objs := await _wait_objects(out_los, ["los_f18_1_response"], 5.0)
	var los_resp: SenObject = los_objs.get("los_f18_1_response")
	check(los_resp != null, "los_f18_1_response published on %s" % out_bus)
	if los_resp != null:
		check(str(los_resp.get_property("requestName")) == "los_f18_1", "  requestName = %s" % los_resp.get_property("requestName"))
		var events := [0]
		los_resp.event_received.connect(func(n, _args): if n == &"newResponse": events[0] += 1)
		await create_timer(2.0).timeout
		var latest: Array = los_resp.get_property("latestResponse")
		check(latest.size() >= 1 and events[0] >= 5, "  newResponse %d times in 2 s, latest %s" % [events[0], _los({ok = true, result = latest})])
		if latest.size() >= 1 and not latest[0].get("visible", true):
			check(latest[0].get("intersection") is Dictionary and latest[0].get("normal") != null and latest[0].get("material") != null,
					"  hit in F-18_1's coordinates, extended (normal, material): %s" % latest[0])
		# The host changes the request: answered again
		host_los.sen_local.set_property("maxRange", 1.0)
		start = _now()
		while _now() - start < 5.0:
			await process_frame
			latest = los_resp.get_property("latestResponse")
			if latest.size() == 1 and latest[0].get("visible", false):
				break
		check(latest.size() == 1 and latest[0].get("visible", false), "  maxRange 1 m: nothing hit, visible")
	host_los.unpublish()
	start = _now()
	while out_los.size() > 0 and _now() - start < 5.0:
		await process_frame
	check(out_los.size() == 0, "  host request removed: los_f18_1_response gone")
	out_los.close()
	out_entity.close()
	out_geodetic.close()
	sub.close()


func _call(obj: SenObject, method: String, args: Array) -> Dictionary:
	var call := obj.call_method(method, args)
	await call.completed
	return {ok = call.ok, result = call.result, error = call.error}


## A line of sight answer, short: "visible" or the hits (entity or range).
func _los(r: Dictionary) -> String:
	if not r.ok:
		return r.error
	var parts := []
	for h in r.result:
		var what = h.get("entityCollided")
		parts.append("visible" if h.get("visible", false) else "hit %s at %.0f m" % [what if what != null else "terrain", float(h.get("range", 0.0))])
	return ", ".join(parts)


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

## A host object of a class in host_views.yaml.
func _host_object(qualified_class: String, object_name: String) -> SenLocalObjectBase:
	match qualified_class:
		"iris.AttachView":
			return SenView.AttachViewBase.new(object_name)
		"iris.FreeView":
			return SenView.FreeViewBase.new(object_name)
		"iris.GimbalView":
			return SenGimbal.GimbalViewBase.new(object_name)
		"iris.ElectroOpticSensor":
			return SenEo.ElectroOpticSensorBase.new(object_name)
		"iris.InfraredSensor":
			return SenIr.InfraredSensorBase.new(object_name)
	return null


func _test_views(views: IgViewManager, manager: BaseEntityManager, main: Node, seconds: float, shots: String) -> void:
	print("== host views (%s on %s)" % [VIEWS_YAML, views.bus])
	# The file is read with Sen's YAML loader; the values are set one by one (SenLocalObject.load_yaml does not
	# take variants written as {type: <unqualified name>, value: ...} yet, set_property does).
	var host := {}
	var config: Variant = SenLocalObject.read_yaml(VIEWS_YAML)
	for entry: Dictionary in config.get("objects", []):
		var object_name := str(entry.get("name", ""))
		var obj := _host_object(str(entry.get("class")), object_name)
		if obj == null:
			check(false, "%s: unknown class %s" % [object_name, entry.get("class")])
			continue
		for key in entry:
			if not key in ["name", "class", "bus"]:
				obj.sen_local.set_property(key, entry[key])
		check(obj.publish(str(entry.get("bus", views.bus))) == OK, "%s (%s) published from YAML" % [object_name, obj.get_sen_class()])
		host[object_name] = obj
	var start := _now()
	while (views.get_views().size() < 4 or views.get_sensors().size() < 2) and _now() - start < 10.0:
		await process_frame
	await frames(30)
	check(views.get_views().size() == 4, "Iris shows %d views" % views.get_views().size())
	check(views.get_sensors().size() == 2, "Iris keeps %d sensor objects" % views.get_sensors().size())
	var chase := views.get_view("chase_f18_1")
	var ir := views.get_view("cockpit_f18_3")
	var free := views.get_view("free_madrid")
	var turret := views.get_view("turret_f18_2")
	if [chase, ir, free, turret].has(null):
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

	var e3 := manager.find_entity("F-18_3")
	var local3 := e3.global_transform.affine_inverse() * ir.camera.global_position
	check(local3.distance_to(Vector3(0, 0.5, -9)) < 0.05, "cockpit_f18_3 at x 9, z 0.5 in F-18_3's frame (%s)" % local3)

	var cam_lla := free.camera.get_lla()
	check(absf(cam_lla[0] - 40.4165) < 1e-6 and absf(cam_lla[1] + 3.7026) < 1e-6 and absf(cam_lla[2] - 3000.0) < 0.01,
			"free_madrid at 40.4165, -3.7026, 3000 m (%s)" % cam_lla)
	check(absf(free.camera.pitch + 63.5) < 0.01, "  pitch -63.5")
	check(free.get_node("Image").flip_h and not free.get_node("Image").flip_v, "  mirror horizontal")

	var e2 := manager.find_entity("F-18_2")
	var local2 := e2.global_transform.affine_inverse() * turret.camera.global_position
	check(local2.distance_to(Vector3(0, -1.5, -5)) < 0.05, "turret_f18_2's mount at x 5, z -1.5 in F-18_2's frame (%s)" % local2)

	print("== gimbal view")
	var glue := IrisGimbal.find(self)
	if glue != null and IrisGimbal.available():
		start = _now()
		var g: RefCounted = glue.get_gimbals().get("turret_f18_2")
		while (g == null or int(g.call(&"get_status").track_state) != 2) and _now() - start < 10.0:
			await process_frame
			g = glue.get_gimbals().get("turret_f18_2")
		check(g != null and int(g.call(&"get_status").mode) == 6 and str(g.get(&"target_name")) == "F-18_1",
				"turret_f18_2 function track F-18_1: the gimbal tracks it (%s)" % (g.call(&"get_status") if g != null else "no gimbal"))
		await create_timer(1.0).timeout
		# The aircraft fly close: allow for the shown entity's smoothing (a few metres) at that distance
		var to_target: Vector3 = e1.global_position - turret.camera.global_position
		var off := rad_to_deg((-turret.camera.global_transform.basis.z).angle_to(to_target))
		var allowed := maxf(1.0, rad_to_deg(atan(3.0 / maxf(to_target.length(), 1.0))))
		check(off < allowed, "  F-18_1 near the centre of the turret's image (%.2f deg off at %.0f m, within %.2f)" % [off, to_target.length(), allowed])
		host["turret_f18_2"].joystick = SenGimbal.GimbalJoystick.from_dict({"x": 1.0, "y": 0.0})
		await create_timer(0.5).timeout
		check(g != null and int(g.call(&"get_status").mode) == 4, "joystick x 1: the gimbal slews (mode rate)")
		host["turret_f18_2"].joystick = SenGimbal.GimbalJoystick.from_dict({"x": 0.0, "y": 0.0})
		await create_timer(0.5).timeout
		check(g != null and int(g.call(&"get_status").mode) == 6, "joystick back in the centre: tracking F-18_1 again")
		host["turret_f18_2"].function = {"key": 0, "value": {"pan": 30.0, "tilt": -10.0}}
		await create_timer(3.0).timeout
		var st: Dictionary = g.call(&"get_status") if g != null else {}
		check(int(st.get("mode", -1)) == 2 and absf(float(st.get("pan", 0.0)) - 30.0) < 0.5 and absf(float(st.get("tilt", 0.0)) + 10.0) < 0.5,
				"function angles 30, -10: pan %.2f, tilt %.2f" % [float(st.get("pan", 0.0)), float(st.get("tilt", 0.0))])
		host["turret_f18_2"].function = {"key": 3, "value": {"entity": "F-18_1"}}
	else:
		print("  (no iris_gimbal module: skipped)")

	print("== sensors")
	var iris_ir := IrisIr.find(self)
	var infrared := Infrared.find(self)
	var thermal: bool = (iris_ir != null and iris_ir.is_ir(ir.camera)) or (infrared != null and infrared.is_thermal(ir.camera))
	check(thermal and ir.sensor_kind == IgView.Sensor.IR, "cockpit_f18_3 through ir_sensor: a thermal camera")
	var iris_eo := IrisEo.find(self)
	if iris_eo != null and IrisEo.available():
		check(iris_eo.is_eo(turret.camera), "turret_f18_2 through eo_sensor: an EO camera")
		var eo_sensor: Node = iris_eo.sensor_for(turret.camera, false)
		check(eo_sensor != null and eo_sensor.get(&"stage_geometry") and absf(float(eo_sensor.get(&"focal_length_mm")) - 30.0) < 0.01,
				"  no view fov: the sensor's focal length (30 mm) sets the field of view")
		host["eo_sensor"].focalLengthMm = 40.0
		await create_timer(0.5).timeout
		check(eo_sensor != null and absf(float(eo_sensor.get(&"focal_length_mm")) - 40.0) < 0.01, "  the host zooms to 40 mm")
		host["eo_sensor"].focalLengthMm = 1000.0
		await create_timer(0.5).timeout
		var longest: float = eo_sensor.focal_length_range().y if eo_sensor != null else -1.0
		check(eo_sensor != null and absf(float(eo_sensor.get(&"focal_length_mm")) - longest) < 0.01,
				"  1000 mm: clamped to the lens' longest (%.1f mm)" % longest)
	await frames(10)
	var screen := root.get_texture().get_image()
	var rect := Rect2i(ir.global_position + ir.get_node("Image").position, ir.get_node("Image").size)
	var sum := Color(0, 0, 0)
	var count := 0
	for y in range(rect.position.y, rect.end.y, 4):
		for x in range(rect.position.x, rect.end.x, 4):
			sum += screen.get_pixel(x, y)
			count += 1
	sum = sum / maxf(count, 1)
	check(absf(sum.g - sum.r) < 0.03 and absf(sum.g - sum.b) < 0.03 and sum.g > 0.03, "cockpit_f18_3 IR image is grey (mean %s)" % sum)
	if shots != "":
		_shot(shots, "ig_views_sensors.png")

	print("== feedback")
	var sen := root.get_node("Sen") as SenClient
	var config_node := root.get_node_or_null("IrisConfig")
	var feedback_bus: String = config_node.get_publish_bus() if config_node != null else "iris.control"
	var fsub := sen.open("SELECT iris.ViewFeedback FROM %s" % feedback_bus)
	var fobjs := await _wait_objects(fsub, ["chase_f18_1_feedback", "cockpit_f18_3_feedback", "free_madrid_feedback", "turret_f18_2_feedback"], 5.0)
	check(fobjs.size() == 4, "a ViewFeedback per view on %s (%s)" % [feedback_bus, fobjs.keys()])
	await create_timer(1.0).timeout
	var tf: SenObject = fobjs.get("turret_f18_2_feedback")
	if tf != null:
		var gf: Variant = tf.get_property("gimbal")
		check(gf is Dictionary and str(gf.get("target", "")) == "F-18_1", "  turret_f18_2_feedback.gimbal: target F-18_1 (%s)" % str(gf).left(120))
		if iris_eo != null and IrisEo.available():
			var ef: Variant = tf.get_property("electroOptic")
			check(ef is Dictionary and float(ef.get("focalLengthMaxMm", 0.0)) > 0.0, "  turret_f18_2_feedback.electroOptic: lens range %s" % str(ef).left(120))
	var cf: SenObject = fobjs.get("chase_f18_1_feedback")
	if cf != null:
		check(str(cf.get_property("status")) == "" and cf.get_property("gimbal") == null and cf.get_property("electroOptic") == null,
				"  chase_f18_1_feedback: renders, no gimbal, no sensor")

	print("== jitter of the followed aircraft (%.0f s)" % seconds)
	var tracked := {chase: e1, ir: e3}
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

	print("== host changes")
	host["chase_f18_1"].situation = SenCommon.Situation.from_dict({
			"position": {"x": -100.0, "y": 20.0, "z": 10.0}, "orientation": {"yaw": 10.0, "pitch": -4.0, "roll": 0.0}})
	await create_timer(0.5).timeout
	local = e1.global_transform.affine_inverse() * chase.camera.global_position
	check(local.distance_to(Vector3(20, 10, 100)) < 0.05, "chase_f18_1 moved to x -100, y 20, z 10 by the host (%s)" % local)
	host["chase_f18_1"].fov = null
	await create_timer(0.5).timeout
	img = chase.get_node("Image").size
	check(img == Vector2(root.get_visible_rect().size), "fov cleared: the image fills the window again (%s)" % img)
	host["chase_f18_1"].sensorObject = "ir_sensor"
	await create_timer(0.5).timeout
	check(chase.sensor_kind == IgView.Sensor.IR, "chase_f18_1 given ir_sensor too: a second thermal view of the same sensor")
	host["chase_f18_1"].sensorObject = ""
	await create_timer(0.5).timeout
	check(chase.sensor_kind == IgView.Sensor.NONE and chase.get_sensor() == null, "sensorObject cleared: the plain image again")
	host["ir_sensor"].unpublish()
	host.erase("ir_sensor")
	await create_timer(0.5).timeout
	check(ir.status.begins_with("waiting for sensor"), "ir_sensor unpublished: cockpit_f18_3 waits for it (%s)" % ir.status)

	views.set_free_fly(true)
	await frames(5)
	check(not root.disable_3d and main.get_node("GeoCamera").current and views.get_main_view() == null and not chase.is_main,
			"F2: free-fly GeoCamera in the window, chase_f18_1 now an inset")
	if shots != "":
		_shot(shots, "ig_views_free_fly.png")
	views.set_free_fly(false)
	await frames(5)
	check(root.disable_3d and views.get_main_view() == chase, "F2 again: the host view is back")

	host["turret_f18_2"].unpublish()
	start = _now()
	while views.get_view("turret_f18_2") != null and _now() - start < 5.0:
		await process_frame
	check(views.get_view("turret_f18_2") == null, "turret_f18_2 unpublished by the host: its view is gone")
	if glue != null:
		check(not glue.get_gimbals().has("turret_f18_2"), "  and its gimbal")
	start = _now()
	while fsub.get_objects().any(func(o): return o.get_name() == "turret_f18_2_feedback") and _now() - start < 5.0:
		await process_frame
	check(not fsub.get_objects().any(func(o): return o.get_name() == "turret_f18_2_feedback"), "  and its ViewFeedback")
	for k in host:
		host[k].unpublish()
	start = _now()
	while not views.get_views().is_empty() and _now() - start < 5.0:
		await process_frame
	await frames(5)
	check(views.get_views().is_empty() and not root.disable_3d and main.get_node("GeoCamera").current,
			"no host views left: the free-fly GeoCamera has the window")
	fsub.close()


func _shot(dir: String, file: String) -> void:
	var path := dir.path_join(file)
	root.get_texture().get_image().save_png(path)
	print("  saved ", path)


func _start_replay(recording: String) -> void:
	var bat := ProjectSettings.globalize_path("res://").path_join("../tests/replay_a400.bat").simplify_path()
	_replay_pid = OS.create_process("cmd.exe", ["/c", bat.replace("/", "\\"), recording.replace("/", "\\")])
	print("  replay started: %s (pid %d)" % [recording, _replay_pid])


func _finish() -> void:
	if _replay_pid > 0:
		OS.execute("taskkill", ["/F", "/T", "/PID", str(_replay_pid)])
	print("== %s" % ("PASS" if _failures == 0 else "%d FAILURES" % _failures))
	quit(1 if _failures > 0 else 0)
