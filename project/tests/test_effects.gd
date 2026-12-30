extends SceneTree
## Test of the entity and detonation effects (EntityEffects, ExhaustEffect, SmokeTrail, DetonationEffect):
##   godot --headless --path project -s res://tests/test_effects.gd
## publishes entities on a test bus and checks that BaseEntityManager switches their effects from the RPR attributes
## (afterburnerOn, trailingEffectsCode, damageState, flamesPresent, smokePlumePresent, guided munitions), reads
## `effects` points from a descriptor, and shows a MunitionDetonation event as an explosion.
##
## With a screenshot folder it also runs the effects demo in the main scene and saves views of it (windowed):
##   godot --path project -s res://tests/test_effects.gd --resolution 1280x720 -- <screenshot dir> [utc]

const TIMEOUT := 10.0
const BUS := "test.effects"
const F16 := {"entityKind": 1, "domain": 2, "countryCode": 225, "category": 1, "subcategory": 3, "specific": 0, "extra": 0}
const MISSILE := {"entityKind": 2, "domain": 9, "countryCode": 225, "category": 1, "subcategory": 1, "specific": 1, "extra": 0}
const TANK := {"entityKind": 1, "domain": 1, "countryCode": 225, "category": 1, "subcategory": 1, "specific": 1, "extra": 0}

var _failures := 0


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
	var args := OS.get_cmdline_user_args()
	_check_descriptor()
	_check_classify()
	_check_places()
	await _check_trail_box()
	await _check_sen()
	if args.size() >= 1 and DisplayServer.get_name() != "headless":
		await _demo(args[0], args[1] if args.size() >= 2 else "")
	print("== %s" % ("PASS" if _failures == 0 else "%d FAILURES" % _failures))
	quit(1 if _failures > 0 else 0)


func _check_descriptor() -> void:
	print("== descriptor effects")
	var d := IrisModelDefinition.new()
	d.parse({"irisModel": 1, "file": "x.glb", "transform": {"forward": "+X", "up": "+Y"}, "effects": [
		{"kind": "exhaust", "bone": "nozzle_jnt", "offset": 0.6, "size": 0.5},
		{"kind": "smoke_large", "position": [1, 2, 3]},
		{"kind": "fire", "node": "fx", "direction": [0, 2, 0]},
		{"kind": "rainbow"},
	], "lights": [
		{"kind": "beacon", "node": "fin", "color": [1, 1, 1], "intensity": 500},
		{"kind": "navigation_left", "position": [0, 0, -5]},
		{"kind": "disco"},
	]})
	check(d.lights.size() == 2 and d.lights[0].node == "fin" and d.lights[0].color == Color.WHITE and d.lights[0].intensity == 500.0,
		"2 lamps, with node, colour and intensity (an unknown kind is left out: %d)" % d.lights.size())
	check(d.lights.size() == 2 and d.lights[1].color.a == 0.0 and d.lights[1].position == Vector3(0, 0, -5), "a lamp of the usual colour at a position")
	check(d.effects.size() == 3, "3 effect points (an unknown kind is left out with a warning: %d)" % d.effects.size())
	if d.effects.size() == 3:
		check(d.effects[0].kind == "exhaust" and d.effects[0].node == "nozzle_jnt" and d.effects[0].offset == 0.6
				and d.effects[0].size == 0.5, "exhaust at bone nozzle_jnt, offset 0.6, size 0.5")
		check(d.effects[1].position == Vector3(1, 2, 3), "smoke_large at a position")
		check(d.effects[2].direction == Vector3(0, 1, 0), "a direction is normalised")
	check(not "effects" in " ".join(d.warnings) or "rainbow" in " ".join(d.warnings),
		"effects is implemented (warnings: %s)" % [d.warnings])


func _check_classify() -> void:
	print("== detonation size and kind")
	var c := DetonationEffect.classify(9, {}) # HE hit large
	check(c.size > 10.0 and c.kind == DetonationEffect.Kind.AIR, "heHitLarge: a large burst (%s)" % [c])
	c = DetonationEffect.classify(12, {})
	check(c.kind == DetonationEffect.Kind.GROUND, "dirtBlastMedium: on the ground (%s)" % [c])
	c = DetonationEffect.classify(15, {})
	check(c.kind == DetonationEffect.Kind.WATER, "waterBlastMedium: on water (%s)" % [c])
	c = DetonationEffect.classify(5, MISSILE, 2.0)
	check(c.kind == DetonationEffect.Kind.GROUND, "a plain detonation 2 m above the ground is a ground burst (%s)" % [c])
	c = DetonationEffect.classify(25, MISSILE, 2.0)
	check(c.kind == DetonationEffect.Kind.AIR, "airBurst stays in the air (%s)" % [c])
	c = DetonationEffect.classify(3, {}, INF, 2.0)
	check(is_equal_approx(c.size, 12.0), "the scale multiplies the size (%s)" % [c])


func _check_places() -> void:
	print("== where the lamps go")
	# A body 10 m long, a wing 8 m wide and a fin, nose along -Z
	var scene := Node3D.new()
	for part in [[Vector3(1, 1, 10), Vector3.ZERO], [Vector3(8, 0.1, 2), Vector3(0, 0, 1)], [Vector3(0.1, 2, 1), Vector3(0, 1.5, 4)]]:
		var m := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = part[0]
		box.subdivide_depth = 20
		m.mesh = box
		m.position = part[1]
		scene.add_child(m)
	var p := AircraftLights.find_places(scene, Transform3D.IDENTITY)
	check((p.left as Vector3).is_equal_approx(Vector3(-4, 0, 1)) and (p.right as Vector3).is_equal_approx(Vector3(4, 0, 1)), "wing tips (%s, %s)" % [p.left, p.right])
	check(is_equal_approx(p.tail.z, 5.0) and is_equal_approx(p.top.y, 2.5), "tail and fin tip (%s, %s)" % [p.tail, p.top])
	check(p.has("belly") and is_equal_approx(p.belly.y, -0.5) and p.has("front") and p.front.z < -2.0, "belly and under the nose")
	check(p.has("nose") and is_equal_approx(p.nose[1].x, 0.5), "sides of the nose")
	scene.free()
	var fighter := AircraftLights.default_lamps(p, {}, false)
	var airliner := AircraftLights.default_lamps(p, {"landing": true}, true)
	check(fighter.filter(func(l): return l[0] == "strobe").is_empty(), "a fighter has no strobes")
	check(airliner.filter(func(l): return l[0] == "strobe").size() == 2 and airliner.filter(func(l): return l[0] == "landing").is_empty(),
		"others have two; a kind that the descriptor places gets no usual lamp")
	var lit := 0
	for i in 1200:
		lit += int(AircraftLights.flash_level(AircraftLights.Flash.BEACON, i * 0.01, 0.0) > 0.5)
	check(lit > 60 and lit < 300, "a beacon is lit a small part of the time (%d of 1200)" % lit)


func _check_sen() -> void:
	print("== through Sen and BaseEntityManager")
	var sen := root.get_node_or_null(^"Sen") as SenClient
	if sen == null or not sen.is_running():
		check(false, "the Sen kernel is running")
		return
	var manager := BaseEntityManager.new()
	manager.model_registry = IrisModelRegistry.new()
	manager.bus = BUS
	manager.show_labels = false
	manager.verbose = false
	manager.trail_mode = EntityEffects.TrailMode.PUBLISHED
	root.add_child(manager)

	var aircraft := SenRprPhysicalV20.AircraftBase.new("jet")
	aircraft.publish(BUS, _values(F16, 1))
	check(await until(func(): return manager.find_entity("jet") != null), "jet shown")
	var jet := manager.find_entity("jet")
	if jet == null:
		return
	check(jet.effects != null, "an aircraft gets EntityEffects")
	check(jet.effects.get_exhausts().size() == 1, "one exhaust at the tail by default")
	check(not jet.effects.get_state().get("afterburner", true), "afterburner off")
	var lights := jet.effects.get_lights()
	check(lights != null and lights.get_lit().is_empty() and not lights.visible, "lamps, all off")
	aircraft.navigationLightsOn = true
	check(await until(func(): return lights.get_lit().size() == 3), "navigationLightsOn: red, green and white (%s)" % [lights.get_lit()])
	aircraft.antiCollisionLightsOn = true
	aircraft.landingLightsOn = true
	check(await until(func(): return lights.get_lit().has("beacon") and lights.get_lit().has("landing")), "beacons and landing light")
	check(lights.multimesh.instance_count == 6 and lights.visible, "drawn at once (%d lamps)" % lights.multimesh.instance_count)
	aircraft.navigationLightsOn = false
	check(await until(func(): return not lights.get_lit().has("navigation_left")), "navigation lights off again")
	manager.lights_enabled = false
	check(jet.effects.get_lights() == null, "lights_enabled off: none")
	manager.lights_enabled = true
	check(jet.effects.get_lights().get_lit().has("landing"), "on again, as the aircraft says")
	aircraft.afterburnerOn = true
	check(await until(func(): return jet.effects.get_state().get("afterburner", false)), "afterburnerOn: on")
	check(await until(func(): return jet.effects.get_exhausts()[0].get_level() > 0.99), "the flame lights up")
	check(not jet.effects.get_state().get("contrail", true), "no contrail (Published mode, no trailingEffectsCode)")
	aircraft.trailingEffectsCode = 2
	check(await until(func(): return jet.effects.get_state().get("contrail", false)), "trailingEffectsCode 2: contrail")
	var trails: Array = jet.effects.get_trails("contrail")
	check(trails.size() == 1 and trails[0].emitting, "the contrail trail emits")
	aircraft.afterburnerOn = false
	check(await until(func(): return jet.effects.get_exhausts()[0].get_level() < 0.01), "afterburner off: the flame dies down")
	manager.trail_mode = EntityEffects.TrailMode.OFF
	jet = manager.find_entity("jet")
	check(await until(func(): return not jet.effects.get_state().get("contrail", true)), "trail mode Off: no contrail")
	manager.trail_mode = EntityEffects.TrailMode.PUBLISHED

	var missile := SenRprPhysicalV20.MunitionBase.new("missile")
	missile.publish(BUS, _values(MISSILE, 2))
	check(await until(func(): return manager.find_entity("missile") != null), "missile shown")
	var m := manager.find_entity("missile")
	if m != null:
		check(await until(func(): return m.effects.get_state().get("motor", false)), "a guided munition burns its motor")
		check(m.effects.get_trails("motor").size() == 1 and m.effects.get_trails("motor")[0].emitting,
			"with a smoke trail")
		check(m.effects.get_exhausts()[0].rocket, "a rocket flame")

	var wreck := SenRprPhysicalV20.GroundVehicleBase.new("wreck")
	var v := _values(TANK, 3)
	v["damageState"] = SenRprEnumerationsV20.DamageStatusEnum32.destroyed
	wreck.publish(BUS, v)
	check(await until(func(): return manager.find_entity("wreck") != null), "wreck shown")
	var w := manager.find_entity("wreck")
	if w != null:
		check(await until(func(): return w.effects.get_state().get("fire", false)), "destroyed: fire")
		check(w.effects.get_state().get("smoke_large", false), "destroyed: a large smoke column")
		check(w.effects.get_trails("fire")[0].emitting and w.effects.get_trails("smoke_large")[0].emitting,
			"fire and smoke trails emit")
	wreck.damageState = SenRprEnumerationsV20.DamageStatusEnum32.slightDamage
	check(await until(func(): return w.effects.get_state().get("smoke_small", false) \
		and not w.effects.get_state().get("fire", true)), "slight damage: a small smoke column, no fire")
	wreck.smokePlumePresent = true
	check(await until(func(): return w.effects.get_state().get("smoke_large", false)), "smokePlumePresent: large smoke")
	wreck.trailingEffectsCode = 1
	check(await until(func(): return w.effects.get_state().get("dust", false)), "a ground vehicle's trailingEffectsCode: dust")

	# Detonations
	var events := SenBase.MunitionEventSourceBase.new("munitions")
	events.publish(BUS)
	await until(func(): return false, 0.5)
	var shown := []
	manager.detonation_shown.connect(func(ecef, size, kind): shown.append([ecef, size, kind]))
	events.emit_munitionDetonation([], SenRprBaseV20.WorldLocationStruct.from_dict({"x": 4847963.5, "y": -302859.9, "z": 4120620.3}),
		12, SenRprBaseV20.EventIdentifierStruct.from_dict({}), "jet", SenRprBaseV20.VelocityVectorStruct.from_dict({}),
		0, "missile", SenRprBaseV20.EntityTypeStruct.from_dict(MISSILE), 1, 0,
		SenRprBaseV20.RelativePositionStruct.from_dict({}), "wreck", 0)
	check(await until(func(): return not shown.is_empty()), "a MunitionDetonation event is shown as an explosion")
	if not shown.is_empty():
		check(shown[0][2] == DetonationEffect.Kind.GROUND and is_equal_approx(shown[0][0][0], 4847963.5),
			"at its location, as a ground burst (%s)" % [shown[0]])
		var fx := manager.find_children("Detonation*", "DetonationEffect", false, false)
		check(not fx.is_empty(), "a DetonationEffect under the manager")
	manager.detonations_enabled = false
	events.emit_munitionDetonation([], SenRprBaseV20.WorldLocationStruct.from_dict({"x": 4847963.5, "y": -302859.9, "z": 4120620.3}),
		12, SenRprBaseV20.EventIdentifierStruct.from_dict({}), "", SenRprBaseV20.VelocityVectorStruct.from_dict({}),
		0, "", SenRprBaseV20.EntityTypeStruct.from_dict(MISSILE), 1, 0, SenRprBaseV20.RelativePositionStruct.from_dict({}), "", 0)
	await until(func(): return false, 0.5)
	check(shown.size() == 1, "detonations off: not shown")

	# Effects off, then on again
	manager.effects_enabled = false
	check(manager.find_entity("jet").effects == null, "effects off: none on the entities")
	manager.effects_enabled = true
	check(manager.find_entity("jet").effects != null, "effects on again")

	# What never smoked costs nothing: no buffer, not processed
	var idle: SmokeTrail = manager.find_entity("jet").effects.get_trails("engine_smoke")[0]
	await until(func(): return not idle.is_processing())
	check(not idle.is_processing() and idle.multimesh == null, "a trail that never smoked sleeps, without a buffer")
	var flame: ExhaustEffect = manager.find_entity("jet").effects.get_exhausts()[0]
	check(await until(func(): return not flame.is_processing()), "a flame that is out sleeps")

	# Removal: the trails outlive the entity, under the manager
	aircraft.trailingEffectsCode = 2
	await until(func(): return false, 0.3)
	aircraft.unpublish()
	check(await until(func(): return manager.find_entity("jet") == null), "jet removed")
	check(not manager.find_children("Trail_contrail", "SmokeTrail", false, false).is_empty(),
		"its contrail stays under the manager to fade")
	var earth := CesiumGeoreference.new()
	root.add_child(earth)
	check(await until(func(): return manager.find_children("Trail_engine_smoke*", "SmokeTrail", false, false).is_empty()),
		"a trail that never smoked is gone (once there is a globe)")
	for o in [missile, wreck, events]:
		o.unpublish()
	manager.queue_free()


func _values(type: Dictionary, number: int) -> Dictionary:
	return {
		"entityType": type,
		"alternateEntityType": type,
		"entityIdentifier": {"federateIdentifier": {"siteID": 1, "applicationID": 1}, "entityNumber": number},
		"spatial": {"key": 1, "type": "", "value": {"isFrozen": false,
			"worldLocation": {"x": 4847963.5 + number * 50.0, "y": -302859.9, "z": 4120620.3},
			"orientation": {"psi": 0.0, "theta": 0.0, "phi": 0.0},
			"velocityVector": {"xVelocity": 0.0, "yVelocity": 0.0, "zVelocity": 0.0}}},
	}


# ------------------------------------------------------------------------------------------- windowed demo

## Runs the effects demo in the main scene and saves views of it.
func _demo(shots: String, utc: String) -> void:
	print("== demo (windowed)")
	DirAccess.make_dir_recursive_absolute(shots)
	var main: Node = load("res://main.tscn").instantiate()
	var clock = main.get_node("CelestialClock")
	if not utc.is_empty():
		clock.start_utc = utc
	clock.paused = true
	main.get_node("DebugPanel").start_visible = false
	root.add_child(main)
	var cam: GeoCamera = main.get_node("GeoCamera")
	cam.fly_controls = false
	var manager: BaseEntityManager = main.get_node("BaseEntityManager")
	manager.verbose = false
	var ls := main.get_node_or_null("LoadingScreen")
	# Let the terrain under the camera load
	var start := Time.get_ticks_msec()
	while Time.get_ticks_msec() - start < 12000:
		await process_frame
		if ls:
			ls.visible = false
	var demo := IrisEffectsDemo.new()
	root.add_child(demo)
	var err := demo.start(manager, root.get_viewport().get_camera_3d())
	check(err == OK, "demo started (%s)" % error_string(err))
	if err != OK:
		return
	var centre := demo._centre
	var centre_lla := CesiumGeoreference.ecef_to_lla(centre[0], centre[1], centre[2])
	# Views: from 2.5 km south-west and 900 m up looking at the centre, then chasing the F-16 and the F-18
	var views := [
		[4.0, "overview"], [9.0, "overview"], [14.0, "f16"], [18.0, "f16"], [22.0, "f18"], [26.0, "wreck"],
		[30.0, "overview"], [36.0, "f16"],
	]
	var t0 := Time.get_ticks_msec() * 0.001
	var shot := 0
	while shot < views.size():
		await process_frame
		var t := Time.get_ticks_msec() * 0.001 - t0
		var what: String = views[shot][1]
		match what:
			"overview":
				_place(cam, centre_lla, -1700.0, -1700.0, 700.0, centre)
			"wreck":
				var target := CesiumGeoreference.lla_to_ecef(centre_lla[0], centre_lla[1], centre_lla[2] + 40.0)
				_place(cam, centre_lla, -150.0, -650.0, 180.0, target)
			_:
				var e := manager.find_entity("DEMO-" + what.to_upper())
				if e != null and e.has_spatial:
					_chase(cam, e)
		if t >= views[shot][0]:
			var path := shots.path_join("effects_%02d_%s.png" % [shot, what])
			root.get_texture().get_image().save_png(path)
			print("  saved ", path)
			shot += 1
	# Explosions close up: a missile hit on the ground and an air burst, at fixed delays. The terrain height is
	# queried once the point is in view (only tiles in view are loaded)
	var lat := centre_lla[0] + 400.0 / 111000.0
	_place(cam, centre_lla, -350.0, 0.0, 250.0, CesiumGeoreference.lla_to_ecef(lat, centre_lla[1], centre_lla[2]))
	for i in 90:
		await process_frame
	var ground_h := centre_lla[2]
	var hat := root.find_children("*", "HatHotService", true, false)
	if not hat.is_empty():
		var r: HatHotResult = hat[0].query_geodetic(lat, centre_lla[1], centre_lla[2] + 2000.0)
		if r.valid and r.hot != null:
			ground_h = float(r.hot)
	print("  ground under the test burst: %.1f m" % ground_h)
	var ground := CesiumGeoreference.lla_to_ecef(lat, centre_lla[1], ground_h)
	_place(cam, PackedFloat64Array([centre_lla[0], centre_lla[1], ground_h]), -220.0, 150.0, 70.0,
		CesiumGeoreference.lla_to_ecef(lat, centre_lla[1], ground_h + 25.0))
	await _sequence(shots, "ground", func(): manager.spawn_detonation(ground, 8.0, DetonationEffect.Kind.GROUND))
	var air := CesiumGeoreference.lla_to_ecef(centre_lla[0] + 400.0 / 111000.0, centre_lla[1], centre_lla[2] + 450.0)
	_place(cam, centre_lla, -350.0, 0.0, 420.0, air)
	await _sequence(shots, "air", func(): manager.spawn_detonation(air, 6.0, DetonationEffect.Kind.AIR))
	var f16 := manager.find_entity("DEMO-F16")
	check(f16 != null and f16.effects != null and f16.effects.get_exhausts().size() >= 1,
		"DEMO-F16 has its exhaust(s) (%d)" % (f16.effects.get_exhausts().size() if f16 != null and f16.effects != null else -1))
	demo.stop()


## Triggers `boom` and saves views at fixed delays after it.
func _sequence(shots: String, label: String, boom: Callable) -> void:
	for i in 20:
		await process_frame
	boom.call()
	var t0 := Time.get_ticks_msec() * 0.001
	var delays := [0.05, 0.3, 0.9, 2.0, 6.0]
	for i in delays.size():
		while Time.get_ticks_msec() * 0.001 - t0 < delays[i]:
			await process_frame
		var path := shots.path_join("boom_%s_%d_%.2fs.png" % [label, i, delays[i]])
		root.get_texture().get_image().save_png(path)
		print("  saved ", path)


## Camera `east`, `north` metres from the point, `up` above it, looking at `target` (ECEF).
func _place(cam: GeoCamera, lla: PackedFloat64Array, east: float, north: float, up: float, target: PackedFloat64Array) -> void:
	cam.set_lla(lla[0] + north / 111000.0, lla[1] + east / (111000.0 * cos(deg_to_rad(lla[0]))), lla[2] + up)
	_look_at(cam, target)


## Camera behind and above the entity, looking at it.
func _chase(cam: GeoCamera, entity: SenEntity) -> void:
	var lla := entity.get_lla()
	var enu := _enu(lla[0], lla[1])
	var fwd: Vector3 = entity.body_axes_ecef()[0]
	var f := Vector2(fwd.dot(enu[0]), fwd.dot(enu[1]))
	f = f.normalized() if f.length() > 0.01 else Vector2(0.0, 1.0)
	var offset := -f * 55.0 + Vector2(-f.y, f.x) * 18.0
	cam.set_lla(lla[0] + offset.y / 111000.0, lla[1] + offset.x / (111000.0 * cos(deg_to_rad(lla[0]))), lla[2] + 8.0)
	_look_at(cam, entity.ecef)


func _look_at(cam: GeoCamera, target: PackedFloat64Array) -> void:
	var from := CesiumGeoreference.lla_to_ecef(cam.latitude, cam.longitude, cam.height)
	var d := Vector3(target[0] - from[0], target[1] - from[1], target[2] - from[2])
	var enu := _enu(cam.latitude, cam.longitude)
	var e := d.dot(enu[0])
	var n := d.dot(enu[1])
	var u := d.dot(enu[2])
	cam.set_view(rad_to_deg(atan2(e, n)), rad_to_deg(atan2(u, Vector2(e, n).length())))


func _enu(lat_deg: float, lon_deg: float) -> Array[Vector3]:
	var lat := deg_to_rad(lat_deg)
	var lon := deg_to_rad(lon_deg)
	return [
		Vector3(-sin(lon), cos(lon), 0.0),
		Vector3(-sin(lat) * cos(lon), -sin(lat) * sin(lon), cos(lat)),
		Vector3(cos(lat) * cos(lon), cos(lat) * sin(lon), sin(lat)),
	]


## The box of a trail holds every puff in the air and is not much larger (out of sight, a trail is not drawn), also once the
## first puffs have faded and the source has gone 3 km further.
func _check_trail_box() -> void:
	var earth := CesiumGeoreference.new()
	root.add_child(earth)
	earth.set_origin_lla(40.41, -3.71, 0.0)
	var source := Node3D.new()
	root.add_child(source)
	var trail := SmokeTrail.new()
	trail.lifetime = 0.6
	trail.end_size = 8.0
	source.add_child(trail)
	var start := Time.get_ticks_msec()
	var places := [] # [time, where the source was, in the trail's axes]
	var checked := 0
	var outside := 0
	var longest := 0.0
	while Time.get_ticks_msec() - start < 3000:
		source.position = Vector3(Time.get_ticks_msec() - start, 200.0, 0.0) # 1000 m/s
		var ecef := IrisFx.engine_to_ecef(earth, source.global_position)
		var born := IrisFx.now()
		await process_frame
		if trail._anchor.is_empty():
			continue
		places.append([born, trail._rel(ecef)])
		for place in places:
			if IrisFx.now() - place[0] < trail.lifetime:
				checked += 1
				outside += int(not trail.custom_aabb.has_point(place[1]))
		longest = maxf(longest, trail.custom_aabb.get_longest_axis_size())
	check(checked > 100 and outside == 0, "the box of a trail holds what is in the air (%d of %d places outside)" % [outside, checked])
	check(longest < 2600.0, "  and is no longer than it: %d m at most" % longest)
	source.free()
	earth.free()
