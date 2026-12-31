extends SceneTree
## Test of the entities' dead reckoning in C++ (sen-gdscript's SenEntityStates, docs/features/entities.md) against the GDScript port
## that Iris used before and still has (SenDeadReckoner):
##   godot --headless --path project -s res://tests/test_entity_time.gd
##
##   - the two give the same places and attitudes, for every algorithm of the RPR spatial;
##   - what an uneven network does to an aircraft, stamped at the frame (before) and by the host's commit time (now);
##   - a host that says nothing more;
##   - through Sen: an aircraft published here is taken in C++, with its commit time, and placed; the GDScript way still works;
##   - what a frame costs with 1000 entities, both ways.

const BUS := "test.entitytime"
const TYPE := {"entityKind": 1, "domain": 2, "countryCode": 999, "category": 1, "subcategory": 1, "specific": 1, "extra": 0}
const START := Vector3(4847963.5, -302859.9, 4120620.3)

var _failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  ", "ok  " if ok else "FAIL", " ", what)
	if not ok:
		_failures += 1


func until(condition: Callable, timeout := 10.0) -> bool:
	var start := Time.get_ticks_msec()
	while not condition.call():
		if Time.get_ticks_msec() - start > timeout * 1000.0:
			return false
		await process_frame
	return true


func spatial(key: int, x: float, y: float, z: float, orientation := Vector3.ZERO, velocity := Vector3.ZERO,
		angular_velocity := Vector3.ZERO, acceleration := Vector3.ZERO) -> Dictionary:
	return {"key": key, "type": "", "value": {
		"isFrozen": false,
		"worldLocation": {"x": x, "y": y, "z": z},
		"orientation": {"psi": orientation.x, "theta": orientation.y, "phi": orientation.z},
		"velocityVector": {"xVelocity": velocity.x, "yVelocity": velocity.y, "zVelocity": velocity.z},
		"accelerationVector": {"xAcceleration": acceleration.x, "yAcceleration": acceleration.y, "zAcceleration": acceleration.z},
		"angularVelocity": {"xAngularVelocity": angular_velocity.x, "yAngularVelocity": angular_velocity.y, "zAngularVelocity": angular_velocity.z},
	}}


func run() -> void:
	await process_frame
	if not ClassDB.class_exists(&"SenEntityStates"):
		check(false, "this sen-gdscript has SenEntityStates")
		quit(1)
		return
	_same_as_gdscript()
	_uneven_network()
	await _through_sen(true)
	await _through_sen(false)
	_cost()
	print("== %s" % ("PASS" if _failures == 0 else "%d FAILURES" % _failures))
	quit(1 if _failures > 0 else 0)


## Every algorithm, with random movements and updates at uneven times: C++ and GDScript side by side.
func _same_as_gdscript() -> void:
	print("== C++ and GDScript give the same")
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	for smoothing in [false, true]:
		for algorithm in 9:
			var states: RefCounted = ClassDB.instantiate(&"SenEntityStates")
			var script := SenDeadReckoner.new()
			states.smoothing = smoothing
			script.smoothing = smoothing
			states.track_id(1, null)
			var worst := 0.0
			var worst_angle := 0.0
			var place := [START.x, START.y, START.z]
			var next_update := 0.0
			var time := 100.0
			for frame in 600:
				time = 100.0 + frame / 60.0
				if time >= next_update:
					next_update = time + rng.randf_range(0.05, 0.4)
					for i in 3:
						place[i] += rng.randf_range(-20.0, 20.0)
					var s := spatial(algorithm, place[0], place[1], place[2],
						Vector3(rng.randf_range(-PI, PI), rng.randf_range(-1.2, 1.2), rng.randf_range(-PI, PI)),
						Vector3(rng.randf_range(-250, 250), rng.randf_range(-250, 250), rng.randf_range(-50, 50)),
						Vector3(rng.randf_range(-0.5, 0.5), rng.randf_range(-0.5, 0.5), rng.randf_range(-0.5, 0.5)),
						Vector3(rng.randf_range(-20, 20), rng.randf_range(-20, 20), rng.randf_range(-20, 20)))
					states.update_spatial(1, s, time)
					script.update_spatial(s, time)
				states.advance(time)
				var a: PackedFloat64Array = states.get_values()
				var b := script.situation(time)
				worst = maxf(worst, Vector3(a[0] - b.x, a[1] - b.y, a[2] - b.z).length())
				# By the axes: the angle between two nearly equal quaternions is lost in their 7 digits
				var qa := SenDeadReckoner.quat_from_orientation(Vector3(a[3], a[4], a[5]))
				var qb := SenDeadReckoner.quat_from_orientation(b.orientation)
				for axis in [Vector3.RIGHT, Vector3.UP, Vector3.BACK]:
					worst_angle = maxf(worst_angle, rad_to_deg((qa * axis).distance_to(qb * axis)))
			check(worst < 0.05 and worst_angle < 0.05, "%s%s: within %.4f m and %.4f degrees over 10 s" % [
				SenDeadReckoner.Algorithm.keys()[algorithm], ", smoothed" if smoothing else "", worst, worst_angle])
	# A braking car stops
	var states: RefCounted = ClassDB.instantiate(&"SenEntityStates")
	states.smoothing = false
	states.track_id(1, null)
	states.set_stops(1, true)
	states.update_spatial(1, spatial(SenDeadReckoner.Algorithm.RVW, START.x, START.y, START.z, Vector3.ZERO, Vector3(10, 0, 0), Vector3.ZERO, Vector3(-5, 0, 0)), 100.0)
	states.advance(105.0)
	check(absf(states.get_values()[0] - START.x - 10.0) < 1e-4, "a car that brakes stands after 10 m and does not come back (%.3f)" % (states.get_values()[0] - START.x))


## 250 m/s, ten updates a second, 30 ms of network and up to 30 ms more: how far behind it is shown, and how fast.
func _fly(timed: bool, native: bool) -> PackedFloat64Array:
	seed(7)
	var states: RefCounted = ClassDB.instantiate(&"SenEntityStates")
	var script := SenDeadReckoner.new()
	states.track_id(1, null)
	var waiting: Array = []
	var sent := 0
	var out := PackedFloat64Array([INF, -INF, INF, -INF])
	var before := NAN
	for frame in 480:
		var now := 10.0 + frame / 60.0
		while sent * 0.1 + 10.0 <= now + 0.5:
			var made := sent * 0.1 + 10.0
			waiting.append([made + 0.03 + randf() * 0.03, made])
			sent += 1
		var left: Array = []
		for update in waiting:
			if update[0] > now:
				left.append(update)
				continue
			var s := spatial(SenDeadReckoner.Algorithm.FPW, START.x + 250.0 * (update[1] - 10.0), START.y, START.z, Vector3.ZERO, Vector3(250, 0, 0))
			if not native:
				script.update_spatial(s, now)
			elif timed:
				states.update_spatial_timed(1, s, update[1] + 5000.0, update[0]) # the host's clock is 5000 s ahead
			else:
				states.update_spatial(1, s, now)
		waiting = left
		var x := NAN
		if native:
			states.advance(now)
			if states.get_flags()[0] != 0:
				x = states.get_values()[0]
		elif script.has_spatial():
			x = script.situation(now).x
		if frame > 120 and not is_nan(x):
			var behind := START.x + 250.0 * (now - 10.0) - x
			out[0] = minf(out[0], behind)
			out[1] = maxf(out[1], behind)
			out[2] = minf(out[2], (x - before) * 60.0)
			out[3] = maxf(out[3], (x - before) * 60.0)
		before = x
	return out


func _uneven_network() -> void:
	print("== an aircraft at 250 m/s over an uneven network (30 to 60 ms)")
	var script := _fly(false, false)
	var frame := _fly(false, true)
	var host := _fly(true, true)
	print("     GDScript, stamped at the frame:  %.2f to %.2f m behind, speed %.1f to %.1f m/s" % [script[0], script[1], script[2], script[3]])
	print("     C++, stamped at the frame:       %.2f to %.2f m behind, speed %.1f to %.1f m/s" % [frame[0], frame[1], frame[2], frame[3]])
	print("     C++, by the host's commit time:  %.2f to %.2f m behind, speed %.1f to %.1f m/s" % [host[0], host[1], host[2], host[3]])
	check(absf(script[1] - frame[1]) < 0.05 and absf(script[0] - frame[0]) < 0.05, "stamped alike, C++ and GDScript show the same")
	check(host[1] - host[0] < 0.7 and script[1] - script[0] > 3.0, "by the host's time it keeps its distance: %.2f m of wobble instead of %.2f m" % [host[1] - host[0], script[1] - script[0]])
	check(host[3] - host[2] < 1.5 and script[3] - script[2] > 6.0, "and its speed: %.1f m/s of swing instead of %.1f" % [host[3] - host[2], script[3] - script[2]])


func _through_sen(native: bool) -> void:
	print("== an aircraft over Sen, dead reckoning in %s" % ("C++" if native else "GDScript"))
	var sen := root.get_node_or_null(^"Sen") as SenClient
	if sen == null or not sen.is_running():
		check(false, "the Sen kernel is running")
		return
	IrisTime.release()
	var georeference := CesiumGeoreference.new()
	root.add_child(georeference)
	georeference.set_ecef_x(START.x)
	georeference.set_ecef_y(START.y)
	georeference.set_ecef_z(START.z)
	var manager := BaseEntityManager.new()
	manager.georeference = georeference
	manager.native_dead_reckoning = native
	manager.bus = BUS
	manager.verbose = false
	manager.effects_enabled = false
	root.add_child(manager)
	check(manager.is_native() == native, "the manager works in %s" % ("C++" if native else "GDScript"))
	var object_name := "jet_native" if native else "jet_script"
	var jet := SenRprPhysicalV20.AircraftBase.new(object_name)
	var born := IrisTime.steady()
	jet.publish(BUS, {"entityType": TYPE, "alternateEntityType": TYPE,
		"spatial": spatial(SenDeadReckoner.Algorithm.FPW, START.x, START.y, START.z, Vector3(0.4, 0.1, 0.0), Vector3(200, 0, 0)),
		"entityIdentifier": {"federateIdentifier": {"siteID": 1, "applicationID": 1}, "entityNumber": 7 if native else 8}})
	check(await until(func(): return manager.find_entity(object_name) != null), "it is shown")
	var entity := manager.find_entity(object_name)
	if entity == null:
		return
	check(await until(func(): return entity.has_spatial and entity.visible), "and placed")
	# Ten updates a second for a second, as a host does: where it is at each instant
	var updates := 0
	var last_sent := -1.0
	var start := IrisTime.steady()
	var worst := 0.0
	while IrisTime.steady() - start < 1.0:
		var t := IrisTime.steady()
		if t - last_sent >= 0.1:
			last_sent = t
			updates += 1
			jet.spatial = spatial(SenDeadReckoner.Algorithm.FPW, START.x + 200.0 * (t - born), START.y, START.z, Vector3(0.4, 0.1, 0.0), Vector3(200, 0, 0))
		await process_frame
		var now := IrisTime.steady()
		if now - start > 0.5:
			worst = maxf(worst, absf(entity.ecef[0] - START.x - 200.0 * (now - born)))
	# The entity was born when it was seen, a frame or so after it was published; after that it must be where the host has it
	check(worst < 12.0, "it is where its host has it (within %.2f m at 200 m/s)" % worst)
	var east := georeference.get_tx_ecef_to_engine().basis * Vector3(entity.ecef[0] - START.x, entity.ecef[1] - START.y, entity.ecef[2] - START.z)
	check(entity.global_position.distance_to(east) < 0.01, "its node is at its place (%.3f m off)" % entity.global_position.distance_to(east))
	var axes := entity.body_axes_ecef()
	var forward := georeference.get_tx_ecef_to_engine().basis * axes[0]
	check((-entity.global_basis.z).distance_to(forward) < 1e-4, "and looks where it heads")
	var told = entity.last_update()
	check((told.velocity as Vector3).is_equal_approx(Vector3(200, 0, 0)) and entity.get_algorithm() == SenDeadReckoner.Algorithm.FPW, "the effects get the host's last words")
	var stats := manager.get_entity_stats()
	if native:
		check(stats.updates >= updates and stats.timed_updates >= updates - 2, "%d updates taken in C++, %d of them by their commit time" % [stats.updates, stats.timed_updates])
		check(stats.max_delay_ms < 50.0, "in one process they come at once (at most %.2f ms after the fastest)" % stats.max_delay_ms)
		var value = entity.sen_object.get_property("spatial")
		check(value is Dictionary and absf(float(value.value.worldLocation.x) - START.x) > 50.0, "get_property still gives the spatial as it is now")
		check(entity.sen_object.get_property_age("spatial") < 1.0 and entity.sen_object.get_property_commit_time("spatial") > 0.0, "and Sen tells when it was committed")
		# The host says nothing more
		manager.max_update_age = 0.3
		manager.apply_dead_reckoning()
		check(await until(func(): return entity.stale, 3.0), "silent for longer than max_update_age: it is stale")
		var stood := entity.ecef[0]
		for i in 10:
			await process_frame
		check(entity.ecef[0] == stood and manager.get_entity_stats().stale == 1, "and stands")
		jet.spatial = spatial(SenDeadReckoner.Algorithm.FPW, stood + 10.0, START.y, START.z, Vector3(0.4, 0.1, 0.0), Vector3(200, 0, 0))
		check(await until(func(): return not entity.stale, 3.0), "an update moves it again")
	jet.unpublish()
	check(await until(func(): return manager.find_entity(object_name) == null), "unpublished: gone")
	manager.queue_free()
	georeference.queue_free()
	await process_frame


## 1000 aircraft with updates ten times a second: what a frame costs.
func _cost() -> void:
	print("== 1000 entities: the cost of a frame")
	var n := 1000
	var states: RefCounted = ClassDB.instantiate(&"SenEntityStates")
	var holder := Node3D.new()
	root.add_child(holder)
	var entities: Array[SenEntity] = []
	var by_id := {}
	for i in n:
		var entity := SenEntity.new()
		holder.add_child(entity)
		entities.append(entity)
		by_id[i + 1] = entity
		states.track_id(i + 1, entity)
	var to_engine := Basis.IDENTITY
	var script_usec := 0
	var native_usec := 0
	var script_update_usec := 0
	var frames := 120
	for frame in frames:
		var now := 10.0 + frame / 60.0
		if frame % 6 == 0:
			for i in n:
				var s := spatial(SenDeadReckoner.Algorithm.RVW, START.x + i * 50.0 + 200.0 * (now - 10.0), START.y, START.z,
					Vector3(0.3, 0.1, 0.0), Vector3(200, 0, 0), Vector3(0, 0, 0.05), Vector3(0, 1, 0))
				var t := Time.get_ticks_usec()
				entities[i].reckoner.update_spatial(s, now)
				script_update_usec += Time.get_ticks_usec() - t
				states.update_spatial(i + 1, s, now)
		# GDScript: as BaseEntityManager did it
		var t0 := Time.get_ticks_usec()
		for entity in entities:
			entity.advance(now)
			var offset := Vector3(entity.ecef[0] - START.x, entity.ecef[1] - START.y, entity.ecef[2] - START.z)
			var body := entity.body_axes_ecef()
			entity.global_transform = Transform3D((to_engine * Basis(body[1], -body[2], -body[0])).orthonormalized(), to_engine * offset)
		var t1 := Time.get_ticks_usec()
		# C++: as it does now, with the copy for the scripts that read entity.ecef
		states.advance(now)
		var ids: PackedInt64Array = states.get_ids()
		var values: PackedFloat64Array = states.get_values()
		var flags: PackedByteArray = states.get_flags()
		for i in ids.size():
			if flags[i] == 0:
				continue
			var entity: SenEntity = by_id.get(ids[i])
			var at := i * 6
			var ecef := entity.ecef
			ecef[0] = values[at]
			ecef[1] = values[at + 1]
			ecef[2] = values[at + 2]
			entity.orientation = Vector3(values[at + 3], values[at + 4], values[at + 5])
			entity.has_spatial = true
		states.place(START.x, START.y, START.z, to_engine)
		var t2 := Time.get_ticks_usec()
		script_usec += t1 - t0
		native_usec += t2 - t1
	var script_ms := script_usec / 1000.0 / frames
	var native_ms := native_usec / 1000.0 / frames
	print("     GDScript: %.2f ms a frame, and %.2f ms for the 1000 updates of a tenth of a second" % [script_ms, script_update_usec / 1000.0 / (frames / 6.0)])
	print("     C++:      %.2f ms a frame (%.0f times less); its updates come from Sen without a script" % [native_ms, script_ms / maxf(native_ms, 0.001)])
	check(native_ms * 2.0 < script_ms, "C++ takes less than half the time")
	holder.queue_free()
