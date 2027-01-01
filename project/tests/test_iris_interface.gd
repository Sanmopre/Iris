extends SceneTree
## Headless test of Iris' own Sen objects (package iris, IrisSenControl), with this script acting as a host on the
## Sen bus:
##   godot --headless --path project -s res://tests/test_iris_interface.gd
##
## Loads main.tscn with the configuration in res://config, then, through Sen queries as another participant would:
##   - finds control (iris.IrisControl), display (iris.DisplayConfiguration), status (iris.IrisStatus) and
##     request_manager on the publish bus, with the values of the YAML files;
##   - the entity extensions of extensions.yaml on iris.extensions;
##   - publishes an RPR aircraft (F-18_1, DIS type of an f18) on ig.result and a View (camera_1) on ig.env: they
##     show up in availableEntities (usingExtension: its extension is there) and availableCameras, and camera_1 is
##     laid out where display.viewports puts it;
##   - calls addNewQuery / removeQuery (valid, duplicate, no bus, does not parse) and createEntityExtension /
##     deleteEntityExtension (with their errors);
##   - switches light groups and areas (setLightGroup, setLightArea and their opposites, with their errors);
##   - sets the writable properties (globalConfiguration, deadReckoningConfiguration, enableStatus, debugMode, viewports) and
##     checks Iris applied them; status updates while enableStatus is on and stops when it is off.

const TIMEOUT := 20.0

var _failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  ", "ok  " if ok else "FAIL", " ", what)
	if not ok:
		_failures += 1


func seconds(s: float) -> void:
	await create_timer(s).timeout


## Waits until `condition` is true (or TIMEOUT); returns whether it became true.
func until(condition: Callable, timeout := TIMEOUT) -> bool:
	var start := Time.get_ticks_msec()
	while not condition.call():
		if Time.get_ticks_msec() - start > timeout * 1000.0:
			return false
		await process_frame
	return true


func call_ok(call: SenCall) -> Variant:
	await call.completed
	if not call.ok:
		return "call failed: " + call.error
	return call.result


func run() -> void:
	var main: Node = load("res://main.tscn").instantiate()
	main.get_node("DebugPanel").start_visible = false
	root.add_child(main)
	var iris: IrisSenControl = main.get_node("IrisSenControl")
	var entities: BaseEntityManager = main.get_node("BaseEntityManager")
	var views: IgViewManager = main.get_node("IgViewManager")
	var requests: IgRequestManager = main.get_node("IgRequestManager")
	var sen := root.get_node("Sen") as SenClient
	var bus := iris.publish_bus

	print("== objects on %s" % bus)
	check(bus == "iris.control", "publish bus from sen_configuration.yaml (%s)" % bus)
	check(requests.bus == bus, "request_manager on the publish bus too (%s)" % requests.bus)
	# One query per class: in one process, sen_gdscript cannot open the same query Iris has open (SELECT * FROM
	# iris.control); a host in another process can.
	var subs := {}
	for c in ["iris.IrisControl", "iris.DisplayConfiguration", "iris.IrisStatus", "ig_interface.RequestManager"]:
		subs[c] = sen.open("SELECT %s FROM %s" % [c, bus])
	var found := await until(func():
		return subs["iris.IrisControl"].find_by_name("control") != null and subs["iris.DisplayConfiguration"].find_by_name("display") != null \
			and subs["iris.IrisStatus"].find_by_name("status") != null and subs["ig_interface.RequestManager"].find_by_name("request_manager") != null)
	check(found, "control, display, status and request_manager found by queries")
	if not found:
		return _finish()
	var control_obj: SenObject = subs["iris.IrisControl"].find_by_name("control")
	var display_obj: SenObject = subs["iris.DisplayConfiguration"].find_by_name("display")
	var status_obj: SenObject = subs["iris.IrisStatus"].find_by_name("status")
	check(control_obj.is_a("iris.IrisControl"), "control is an iris.IrisControl")
	check(display_obj.is_a("iris.DisplayConfiguration"), "display is an iris.DisplayConfiguration")
	check(status_obj.is_a("iris.IrisStatus"), "status is an iris.IrisStatus")
	var control := SenIris.IrisControl.new(control_obj)

	print("== values from the configuration")
	check(control.publishBus == "iris.control", "publishBus = %s" % control.publishBus)
	check(control.interfaceVersion == IrisInterface.VERSION, "interfaceVersion = %s" % control.interfaceVersion)
	var tileset_url: String = root.get_node("IrisConfig").tileset_url
	check(control.tileset == tileset_url, "tileset = %s (sen_configuration.yaml)" % control.tileset)
	var models_dir: String = root.get_node("IrisConfig").models_dir
	check(control.modelsPath == models_dir, "modelsPath = %s (sen_configuration.yaml)" % control.modelsPath)
	check(control.currentQueries.size() == 6 and "SELECT * FROM iris.extensions" in control.currentQueries \
		and "SELECT base.MunitionEventSource FROM ig.result" in control.currentQueries,
		"currentQueries = %s" % [control.currentQueries])
	check(control.enableStatus, "enableStatus = true")
	var g := control.globalConfiguration
	check(g.general.maxFPS == 60 and g.general.vsync and g.scalability.visualEffectQuality == SenCommon.ScalabilityValue.cinematic \
		and g.superResolution.method == SenCommon.SuperResolutionValue.dlss, "globalConfiguration (maxFPS 60, vsync, dlss, cinematic effects)")
	check(Engine.max_fps == 60, "maxFPS applied (Engine.max_fps = %d)" % Engine.max_fps)
	var dr := control.deadReckoningConfiguration
	check(dr.algorithm == SenCommon.SpatialAlgorithm.drRVW and dr.positionConvergenceTimeMilliseconds == 500 and dr.smoothing,
		"deadReckoningConfiguration (drRVW, 500 ms)")
	check(is_equal_approx(entities.position_convergence_time, 0.5) and is_equal_approx(entities.orientation_damping, 20.0),
		"dead reckoning applied to the entity manager")
	var mappings := control.entityMappings
	check(mappings.size() == 100 and mappings[0].model == "f18" and "1:2:225:1:9:1:1" in mappings[0].disCodeList,
		"entityMappings (%d, first f18)" % mappings.size())
	check(entities.entity_models.get("1:2:198:4:7:0:0") == "a400m", "entity models given to the entity manager")
	check(entities.model_for_dis("1:2:225:1:3:3:0") == "f16", "an F-16C (the JSBSim host's) maps to f16 through 1:2:225:1:3:0:0")
	check(entities.model_for_dis("1:1:0:81:63:0:0") == "car_wagon" and entities.model_for_dis("1:1:0:81:99:0:0") == "car",
		"a wagon maps to car_wagon, any other car to car through 1:1:0:81:0:0:0")
	check(entities.model_for_dis("1:1:198:82:18:0:0") == "bus_articulated" and entities.model_for_dis("1:1:225:1:1:3:0") == "",
		"a Spanish bus maps through country 0; a tank has no model")
	check(entities.model_for_dis("1:3:225:1:2:1:0") == "cvn-65" and entities.model_for_dis("1:3:225:1:1:3:0") == "cvn-68"
		and entities.model_for_dis("1:3:225:1:3:1:0") == "cvn-68", "the CVN-65 maps to cvn-65, a Nimitz class ship and any other US carrier to cvn-68")
	var display := SenDisplay.DisplayConfiguration.new(display_obj)
	check(display.windowSize.width == 1920 and display.windowSize.height == 1080 and display.viewports.size() == 4
		and display.viewports[1].camera == "camera_2" and display.viewports[1].position.x == 960,
		"display: 1920x1080, 4 viewports")

	print("== status")
	await seconds(1.2)
	var st := SenStatus.IrisStatus.new(status_obj)
	check(st.memory.physicalMemory.total > 0.5, "memory total %.1f GB" % st.memory.physicalMemory.total)
	check(not st.cpu.brand.is_empty() and st.cpu.logicalCores > 0, "cpu %s, %d cores" % [st.cpu.brand, st.cpu.logicalCores])
	var two_threads := "processor : 0\nmodel : 167\nmicrocode : 0x1f\nphysical id : 0\ncore id : 0\n"
	var info := IrisStatusSampler.parse_cpuinfo(two_threads + two_threads.replace("core id : 0", "core id : 1") + two_threads)
	check(info == {"physicalCores": 2, "modelId": 167, "microcodeRevision": 31}, "threads of a core counted once %s" % info)
	check(IrisStatusSampler.parse_cpuinfo("").physicalCores == 0, "an unknown processor says 0 cores, not a guess")
	check(st.engine.framesPerSecond > 0 and st.engine.deltaTime > 0.0, "engine %d fps, %.1f ms" % [st.engine.framesPerSecond, st.engine.deltaTime])
	check(st.engine.targetFramesPerSecond == IrisStatusSampler.target_fps() and st.engine.lateFrames >= 0 \
		and st.engine.longestFrameTime > 0.0, "engine target %d fps, %d late frames, longest %.1f ms" \
		% [st.engine.targetFramesPerSecond, st.engine.lateFrames, st.engine.longestFrameTime])
	print("     gpu '%s' (%s), memory pressure %d" % [st.gpu.brand, st.gpu.rhi, st.memory.memoryPressureStatus])

	print("== entity extensions (extensions.yaml)")
	var ext_sub := sen.open("SELECT iris.EntityExtension FROM iris.extensions")
	check(await until(func(): return ext_sub.size() == 3), "3 extensions on iris.extensions (%d)" % ext_sub.size())
	var ext := ext_sub.find_by_name("F-18_2_extension")
	check(ext != null and ext.is_a("iris.EntityExtension") and ext.get_property("entity") == "F-18_2",
		"F-18_2_extension for F-18_2")

	print("== an entity and a view from the host")
	var aircraft := SenRprPhysicalV20.AircraftBase.new("F-18_1")
	var f18_type := {"entityKind": 1, "domain": 2, "countryCode": 225, "category": 1, "subcategory": 9, "specific": 1, "extra": 1}
	check(aircraft.publish("ig.result", {
		"entityType": f18_type,
		"alternateEntityType": f18_type,
		"entityIdentifier": {"federateIdentifier": {"siteID": 1, "applicationID": 1}, "entityNumber": 1},
	}) == OK, "F-18_1 published on ig.result")
	check(await until(func(): return _entity(control, "F-18_1") != null), "F-18_1 in availableEntities")
	var element = _entity(control, "F-18_1")
	check(element != null and element.usingExtension, "F-18_1 usingExtension (F-18_1_extension)")
	var shown := entities.find_entity("F-18_1")
	check(shown != null and shown.model == "f18", "F-18_1 shown as model f18 (%s)" % (shown.model if shown else "-"))

	var view := SenView.FreeViewBase.new("camera_1")
	view.position = SenCommon.GeodeticPosition.from_dict({"lat": 40.4, "lon": -3.7, "alt": 1000.0})
	check(view.publish("ig.env") == OK, "camera_1 (iris.FreeView) published on ig.env")
	check(await until(func(): return "camera_1" in control.availableCameras), "camera_1 in availableCameras")
	var slots := views.get_viewport_slots()
	check(slots.has("camera_1"), "camera_1 laid out by display.viewports (%s)" % [slots.get("camera_1")])
	var feedback_sub := sen.open("SELECT iris.ViewFeedback FROM %s" % bus)
	check(await until(func(): return feedback_sub.find_by_name("camera_1_feedback") != null),
		"camera_1_feedback (iris.ViewFeedback) on %s" % bus)
	var feedback := feedback_sub.find_by_name("camera_1_feedback")
	check(feedback != null and str(feedback.get_property("view")) == "camera_1" and str(feedback.get_property("status")) == "",
		"  view camera_1, rendering")
	view.sensorObject = "no_such_sensor"
	check(await until(func(): return feedback != null and str(feedback.get_property("status")).begins_with("waiting for sensor")),
		"  sensorObject naming a sensor that is not there: %s" % (feedback.get_property("status") if feedback != null else "-"))
	var sensor := SenEo.ElectroOpticSensorBase.new("no_such_sensor")
	check(sensor.publish("ig.env") == OK, "no_such_sensor (iris.ElectroOpticSensor) published on ig.env")
	check(await until(func(): return feedback != null and str(feedback.get_property("status")) == ""), "  the view renders again")
	sensor.unpublish()

	print("== addNewQuery / removeQuery")
	check(await call_ok(control.addNewQuery("SELECT * FROM ig.extra")) == null, "addNewQuery(SELECT * FROM ig.extra)")
	check(await until(func(): return "SELECT * FROM ig.extra" in control.currentQueries), "currentQueries has it")
	var r = await call_ok(control.addNewQuery("SELECT * FROM ig.extra"))
	check(r is String and "already" in r, "duplicate query: %s" % r)
	r = await call_ok(control.addNewQuery("SELECT *"))
	check(r is String and "bus" in r, "query without bus: %s" % r)
	r = await call_ok(control.addNewQuery("SELECT nope.Nothing FROM ig.x WHERE"))
	check(r is String and not r.is_empty(), "query that does not parse: %s" % r)
	check(not "SELECT nope.Nothing FROM ig.x WHERE" in iris.get_queries(), "a rejected query is not kept")
	check(await call_ok(control.removeQuery("SELECT * FROM ig.extra")) == null, "removeQuery(SELECT * FROM ig.extra)")
	r = await call_ok(control.removeQuery("SELECT * FROM ig.extra"))
	check(r is String and not r.is_empty(), "removing it again: %s" % r)
	check(await call_ok(control.removeQuery("SELECT rpr.BaseEntity FROM ig.result")) == null, "removeQuery(entities)")
	check(await until(func(): return _entity(control, "F-18_1") == null and entities.find_entity("F-18_1") == null),
		"F-18_1 gone with its query")
	check(await call_ok(control.addNewQuery("SELECT * FROM ig.result")) == null, "addNewQuery(SELECT * FROM ig.result)")
	check(await until(func(): return _entity(control, "F-18_1") != null), "F-18_1 back")

	print("== createEntityExtension / deleteEntityExtension")
	check(await call_ok(control.createEntityExtension("F-18_9", "iris.extensions")) == null, "createEntityExtension(F-18_9)")
	check(await until(func(): return ext_sub.find_by_name("F-18_9_extension") != null), "F-18_9_extension on iris.extensions")
	r = await call_ok(control.createEntityExtension("F-18_9", "iris.extensions"))
	check(r is String and "exists" in r, "twice: %s" % r)
	r = await call_ok(control.deleteEntityExtension("F-18_9", "other.bus"))
	check(r is String and not r.is_empty(), "wrong bus: %s" % r)
	r = await call_ok(control.deleteEntityExtension("F-18_7", "iris.extensions"))
	check(r is String and "not found" in r, "unknown entity: %s" % r)
	check(await call_ok(control.deleteEntityExtension("F-18_9", "iris.extensions")) == null, "deleteEntityExtension(F-18_9)")
	check(await until(func(): return ext_sub.find_by_name("F-18_9_extension") == null), "F-18_9_extension gone")
	check(await call_ok(control.deleteEntityExtension("F-18_1", "iris.extensions")) == null, "deleteEntityExtension(F-18_1)")
	check(await until(func(): return _entity(control, "F-18_1") != null and not _entity(control, "F-18_1").usingExtension),
		"F-18_1 no longer usingExtension")

	print("== lights")
	var night: NightLights = main.get_node("NightLights")
	var tiles: Cesium3DTileset = main.get_node("CesiumGeoreference/LocalTileset")
	check(await call_ok(control.setLightGroup("airport/TST/09-27", 0.0)) == null, "setLightGroup(airport/TST/09-27, 0)")
	check(tiles.get_light_group_level("airport/TST/09-27/papi") == 0.0, "the PAPI under it is off")
	check(tiles.get_light_group_level("airport/TST/18-36/papi") == 1.0, "the other runway's is not")
	check(await until(func(): return control.lightGroupLevels.size() == 1 and control.lightGroupLevels[0].group == "airport/TST/09-27" \
			and control.lightGroupLevels[0].level == 0.0), "lightGroupLevels has it")
	r = await call_ok(control.setLightGroup(" ", 0.0))
	check(r is String and "no name" in r, "without a name: %s" % r)
	check(await call_ok(control.resetLightGroups()) == null and tiles.get_light_group_level("airport/TST/09-27/papi") == 1.0, "resetLightGroups()")
	var area := SenCommon.LightArea.from_dict({"name": "blackout", "latitude": 40.0, "longitude": -3.0, "radius": 500.0, "level": 0.0})
	check(await call_ok(control.setLightArea(area)) == null, "setLightArea(blackout)")
	check(night.light_areas().get("blackout", {}).get("radius", 0.0) == 500.0, "Iris has the area")
	check(await until(func(): return control.lightAreas.size() == 1 and control.lightAreas[0].name == "blackout"), "lightAreas has it")
	check(await call_ok(control.removeLightArea("blackout")) == null and night.light_areas().is_empty(), "removeLightArea(blackout)")
	r = await call_ok(control.removeLightArea("blackout"))
	check(r is String and "no light area" in r, "twice: %s" % r)

	print("== writable properties")
	var g2 := control.globalConfiguration
	g2.general.maxFPS = 30
	g2.general.timeDilation = 0.5
	check(await call_ok(control.set_globalConfiguration(g2)) == null, "set globalConfiguration")
	check(await until(func(): return Engine.max_fps == 30 and is_equal_approx(Engine.time_scale, 0.5)),
		"applied: max_fps %d, time_scale %.2f" % [Engine.max_fps, Engine.time_scale])
	Engine.time_scale = 1.0
	var dr2 := control.deadReckoningConfiguration
	dr2.positionDamping = 2.5
	dr2.positionConvergenceTimeMilliseconds = 250
	check(await call_ok(control.set_deadReckoningConfiguration(dr2)) == null, "set deadReckoningConfiguration")
	check(await until(func(): return is_equal_approx(entities.position_damping, 2.5) and is_equal_approx(entities.position_convergence_time, 0.25)),
		"applied to the entity manager")
	check(is_equal_approx(entities.find_entity("F-18_1").reckoner.position_damping, 2.5) and (not entities.is_native() or is_equal_approx(entities._states.position_damping, 2.5)), "and to the entity shown")

	var vps := [{"camera": "camera_1", "position": {"x": 100, "y": 50}, "size": {"width": 400, "height": 300}}]
	check(await call_ok(display_obj.set_property("viewports", vps)) == null, "set display.viewports")
	var window := Vector2(root.get_visible_rect().size)
	var expected := Rect2(Vector2(100, 50) * window / Vector2(1920, 1080), Vector2(400, 300) * window / Vector2(1920, 1080))
	check(await until(func(): return views.get_viewport_slots().get("camera_1", Rect2()).is_equal_approx(expected)),
		"camera_1 at %s" % [views.get_viewport_slots().get("camera_1")])

	print("== a gimbal view (iris.GimbalView)")
	var gimbal_view := SenGimbal.GimbalViewBase.new("gimbal_1")
	gimbal_view.entity = "F-18_1"
	gimbal_view.function = {"key": 1, "value": {"azimuth": 135.0, "elevation": -20.0}}
	check(gimbal_view.publish("ig.env") == OK, "gimbal_1 on F-18_1 published on ig.env")
	check(await until(func(): return feedback_sub.find_by_name("gimbal_1_feedback") != null), "gimbal_1_feedback published")
	var gimbal_feedback := feedback_sub.find_by_name("gimbal_1_feedback")
	check(await until(func(): return gimbal_feedback != null and "F-18_1" in str(gimbal_feedback.get_property("status"))),
		"  status: %s" % (gimbal_feedback.get_property("status") if gimbal_feedback != null else "-"))
	check(await until(func(): return gimbal_feedback != null and gimbal_feedback.get_property("gimbal") is Dictionary),
		"  gimbal: the configuration in use (%s)" % str(gimbal_feedback.get_property("gimbal") if gimbal_feedback != null else "-").left(100))
	gimbal_view.unpublish()
	check(await until(func(): return feedback_sub.find_by_name("gimbal_1_feedback") == null), "gimbal_1 unpublished: its feedback is gone")

	check(await call_ok(control.set_enableStatus(false)) == null, "set enableStatus false")
	await seconds(0.3)
	var before = status_obj.get_property("engine")
	await seconds(1.5)
	check(status_obj.get_property("engine") == before, "status no longer updated")
	check(await call_ok(control.set_enableStatus(true)) == null, "set enableStatus true")
	check(await until(func(): return status_obj.get_property("engine") != before, 3.0), "status updated again")

	# debugMode: Iris' own UI (entity labels, the debug panel...); off by default (sen_configuration.yaml)
	var label_of := func() -> Label3D:
		var e := entities.find_entity("F-18_1")
		return e.label if e != null else null
	var panel := main.get_node("DebugPanel") as CanvasLayer
	check(not control.debugMode and label_of.call() != null and not label_of.call().visible and not panel.visible,
		"debugMode off: no entity label, no debug panel")
	check(await call_ok(control.set_debugMode(true)) == null, "set debugMode true")
	check(await until(func(): return label_of.call().visible and panel.visible), "debugMode on: entity label and debug panel shown")
	check(await call_ok(control.set_debugMode(false)) == null, "set debugMode false")
	check(await until(func(): return not label_of.call().visible and not panel.visible), "debugMode off again: hidden")
	# Switched in Iris (F3): published
	root.get_node("IrisConfig").set_debug_mode(true)
	check(await until(func(): return control.debugMode == true), "debug mode switched in Iris: control.debugMode true")
	root.get_node("IrisConfig").set_debug_mode(false)
	check(await until(func(): return control.debugMode == false), "and back: control.debugMode false")

	aircraft.unpublish()
	view.unpublish()
	check(await until(func(): return _entity(control, "F-18_1") == null and not "camera_1" in control.availableCameras),
		"entity and camera removed with their objects")
	_finish()


func _entity(control: SenIris.IrisControl, entity_name: String) -> Variant:
	for e in control.availableEntities:
		if e.entity == entity_name:
			return e
	return null


func _finish() -> void:
	print("== %s" % ("all passed" if _failures == 0 else "%d FAILED" % _failures))
	quit(1 if _failures > 0 else 0)
