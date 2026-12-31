extends SceneTree
## Test of Birds: the models of all kinds with their levels of detail; flocks that feed, fly and come down again without running into each
## other or into roofs; the V of geese and cranes; the same picture on every computer; birds that are there when they should be; and the
## random flocks, which suit what is around the camera and can be switched off.
##
## Usage (exit code 0 = pass, 1 = fail):
##   godot --headless --path project --script res://tests/test_birds.gd

const LAT := 38.45
const LON := -4.9

var _failures: Array[String] = []


## A town of flat roofs (12 m high, streets between them) with parks, and water in the west.
class Town:
	extends HatHotService
	var rays := 0

	func cast_ray(origin: PackedFloat64Array, _direction: PackedFloat64Array, _start: float, _end: float, _mask: int = 0, _foliage := -1.0) -> Dictionary:
		rays += 1
		var lla := CesiumGeoreference.ecef_to_lla(origin[0], origin[1], origin[2])
		var at := surface(lla[0], lla[1])
		return {"range": lla[2] - float(at[0]), "id": at[1]}

	static func surface(lat: float, lon: float) -> Array:
		var x := (lon - LON) * 111320.0 * cos(deg_to_rad(LAT))
		var z := (lat - LAT) * 111320.0
		if x < -900.0:
			return [600.0, "water"]
		var park := fposmod(x, 240.0) < 90.0
		var roof := fposmod(x, 60.0) > 18.0 and fposmod(z, 80.0) > 15.0
		return [600.0, "grass"] if park else ([612.0, "roof_tile"] if roof else [600.0, "asphalt"])

	func query_quietly(lat: float, lon: float, _alt: float) -> HatHotResult:
		var r := HatHotResult.new()
		r.valid = true
		r.hot = surface(lat, lon)[0]
		return r

	func surface_id_of(hit: Dictionary) -> String:
		return hit.id


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var b := _world()
	await process_frame
	_check(b.is_loaded and b.get_stats().groups == 0, "a tileset without a list, and no terrain: no birds")
	_test_models(b)
	_test_ground(b)
	_test_passage(b)
	_test_seasons(b)
	_test_list(b)
	await _test_random(b)
	b.queue_free()
	print("[birds] %s" % ("PASS" if _failures.is_empty() else "FAIL: " + ", ".join(_failures)))
	quit(0 if _failures.is_empty() else 1)


func _world() -> Birds:
	var b := Birds.new()
	b.clock = CelestialClock.new()
	b.clock.paused = true
	b.add_child(b.clock)
	b.hat_hot_service = Town.new()
	b.add_child(b.hat_hot_service)
	root.add_child(b)
	return b


func _test_models(b: Birds) -> void:
	for kind: String in Birds.KINDS.keys().map(func(k: String) -> String: return k + "_flying") + ["pigeon", "sparrow", "starling", "magpie", "gull", "stork", "nest"]:
		var meshes := b.model(kind)
		var triangles := meshes.map(func(m: Mesh) -> int: return m.get_faces().size() / 3)
		_check(meshes.size() == BirdGroup.LEVELS and triangles[0] > triangles[1] and triangles[1] > triangles[2], "%s: each level is simpler %s" % [kind, triangles])
		_check((meshes[0] as Mesh).surface_get_material(0).has_meta(&"ir_move"), "%s moves in the infrared camera too" % kind)
		if kind.ends_with("_flying"):
			var span: float = Birds.KINDS[kind.trim_suffix("_flying")].span
			_check(absf((meshes[0] as Mesh).get_aabb().size.x / span - 1.0) < 0.08, "%s is as wide as a real one (%.2f m)" % [kind, (meshes[0] as Mesh).get_aabb().size.x])


func _test_ground(b: Birds) -> void:
	for kind: String in ["pigeon", "sparrow", "starling", "magpie"]:
		var flock := BirdFlocks.Ground.new(b, kind, "a", LAT, LON, 600.0, 16)
		while not flock.survey.work(Time.get_ticks_usec() + 100000):
			pass
		for i in 30:
			flock.prepare()
		_check(flock.spots.size() >= 2, "%s: open places to come down (%d)" % [kind, flock.spots.size()])
		for p in flock.spots:
			var lla := CesiumGeoreference.ecef_to_lla(flock.ecef[0] + (flock.frame * p).x, flock.ecef[1] + (flock.frame * p).y, flock.ecef[2] + (flock.frame * p).z)
			_check(Town.surface(lla[0], lla[1])[1] == "grass", "%s: not on a street or a roof" % kind)
		var cycle: float = Birds.KINDS[kind].stays + Birds.KINDS[kind].away
		var nearest := INF
		var fastest := 0.0
		var lowest := INF
		var on_ground := 0
		var in_air := 0
		var before := PackedVector3Array()
		var dt := 0.05
		for step in int(cycle * 1.5 / dt):
			var now := _places(flock, step * dt)
			for i in now.size():
				var high := now[i].y - flock.survey.top(now[i].x, now[i].z)
				lowest = minf(lowest, high)
				if now[i].y > 2.0:
					in_air += 1
				elif absf(now[i].y) < 0.2:
					on_ground += 1
				if step > 0:
					fastest = maxf(fastest, now[i].distance_to(before[i]) / dt)
				if step % 5 == 0:
					for j in i:
						nearest = minf(nearest, now[i].distance_to(now[j]))
			before = now
		var kind_of: Dictionary = Birds.KINDS[kind]
		_check(on_ground > 1000 and in_air > 1000, "%s: they feed on the ground and fly" % kind)
		_check(nearest > kind_of.apart * 0.12, "%s: they keep apart (%.2f m)" % [kind, nearest])
		_check(fastest < kind_of.speed * 2.5, "%s: they never jump (%.1f m/s)" % [kind, fastest])
		_check(lowest > -4.0, "%s: over the roofs, not through them (%.1f m)" % [kind, lowest])
		var other := BirdFlocks.Ground.new(b, kind, "a", LAT, LON, 600.0, 16)
		while not other.survey.work(Time.get_ticks_usec() + 100000):
			pass
		for i in 30:
			other.prepare()
		_check(_places(other, 777.7) == _places(flock, 777.7), "%s: two computers with one clock show the same" % kind)


func _test_passage(b: Birds) -> void:
	var sky := BirdFlocks.Passage.new(b, "s", LAT, LON, 600.0, 1200.0)
	var seen := {}
	var nearest := INF
	var fastest := 0.0
	for month: int in [10, 3, 6]:
		var before := PackedVector3Array()
		for step in 4000:
			var now := _at(sky, step * 0.5, 30.0, month)
			seen[[month, sky.species]] = maxi(now.size(), seen.get([month, sky.species], 0))
			for i in now.size():
				if before.size() == now.size() and before[i].distance_to(now[i]) < 200.0:
					fastest = maxf(fastest, before[i].distance_to(now[i]) / 0.5)
				for j in i:
					nearest = minf(nearest, now[i].distance_to(now[j]) / float(Birds.KINDS[sky.species].span))
			before = now
	_check(seen.has([10, "goose"]) and seen.has([10, "crane"]), "geese and cranes in October")
	_check(not seen.has([6, "goose"]) and seen.get([6, "gull"], 0) >= 7, "gulls in their place in June")
	_check(nearest > 0.6, "wing tips stay apart (%.2f spans)" % nearest)
	_check(fastest < 26.0, "they fly steadily (%.1f m/s)" % fastest)


func _test_seasons(b: Birds) -> void:
	var swifts := BirdFlocks.Swifts.new(b, "s", LAT, LON, 640.0, 24)
	_check(_at(swifts, 100.0, 0.0, 7).size() == 24, "swifts at sunset in July")
	_check(_at(swifts, 100.0, 60.0, 7).size() < 12, "fewer of them at noon")
	_check(_at(swifts, 100.0, 0.0, 1).is_empty(), "none in January")
	_check(_at(swifts, 100.0, -20.0, 7).is_empty(), "none at night")
	var swarm := BirdFlocks.Swarm.new(b, "w", LAT, LON, 640.0, 200)
	_check(_at(swarm, 100.0, 1.0, 12).size() == 200, "a cloud of starlings on a winter evening")
	_check(_at(swarm, 100.0, 40.0, 12).is_empty() and _at(swarm, 100.0, 1.0, 6).is_empty(), "not at noon, not in June")
	var nearest := INF
	var some := _at(swarm, 100.0, 1.0, 12)
	for i in some.size():
		for j in i:
			nearest = minf(nearest, some[i].distance_to(some[j]))
	_check(nearest > 0.15, "none of them touch (%.2f m)" % nearest)
	var gulls := BirdFlocks.Soarers.new(b, "gull", "g", LAT, LON, 640.0, 12, 90.0)
	var fastest := 0.0
	var slowest := INF
	nearest = INF
	for step in 1200:
		var a := _places(gulls, step * 0.25)
		var c := _places(gulls, step * 0.25 + 0.1)
		for i in a.size():
			fastest = maxf(fastest, a[i].distance_to(c[i]) / 0.1)
			slowest = minf(slowest, a[i].distance_to(c[i]) / 0.1)
			for j in i:
				nearest = minf(nearest, a[i].distance_to(a[j]))
	_check(fastest < 16.0 and slowest > 5.0, "gulls sail at %.1f to %.1f m/s" % [slowest, fastest])
	_check(nearest > 0.8, "and don't meet (%.2f m)" % nearest)


func _test_list(b: Birds) -> void:
	var middle := [LON, LAT, 600.0]
	b.add_list({"birds": [{"species": "swift", "ref": "s", "count": 20, "radius": 90.0, "middle": middle}, {"species": "dragon", "ref": "d", "middle": middle},
			{"species": "pigeon", "ref": "p", "count": 20, "radius": 40.0, "middle": middle, "outline": [[LON - 0.0003, LAT - 0.0003], [LON + 0.0003, LAT - 0.0003], [LON + 0.0003, LAT + 0.0003]]}]})
	_check(b.get_stats().groups == 2, "the list's flocks, without kinds that have no model")
	for g in b._groups:
		g.free_nodes()
	b._groups.clear()


func _test_random(b: Birds) -> void:
	var georeference := CesiumGeoreference.new()
	root.add_child(georeference)
	var at := CesiumGeoreference.lla_to_ecef(LAT, LON, 600.0)
	georeference.set_ecef_x(at[0])
	georeference.set_ecef_y(at[1])
	georeference.set_ecef_z(at[2])
	b.georeference = georeference
	var camera := Camera3D.new()
	georeference.add_child(camera)
	camera.position = Vector3(0.0, 1.7, 0.0)
	camera.make_current()
	for i in 3000:
		await process_frame
		if b._cell_surveys.is_empty() and b._cells.size() >= 58 and b._empty.is_empty():
			break
	var kinds := {}
	for g in b._groups:
		kinds[g.species] = kinds.get(g.species, 0) + 1
	print("[birds] around the camera: ", kinds)
	_check(kinds.get("pigeon", 0) > 5 and kinds.get("sparrow", 0) > 3, "a town has pigeons and sparrows")
	_check(kinds.get("gull", 0) > 0, "there are gulls over the water")
	_check(b._groups.any(func(g: BirdGroup) -> bool: return g is BirdFlocks.Passage), "flocks cross the sky")
	var names := b._groups.map(func(g: BirdGroup) -> String: return g.ref)
	names.sort()
	b.amount = 3.0
	for i in 20:
		await process_frame
	b.amount = 1.0
	for i in 3000:
		await process_frame
		if b._cell_surveys.is_empty() and b._cells.size() >= 58 and b._empty.is_empty():
			break
	var again := b._groups.map(func(g: BirdGroup) -> String: return g.ref)
	again.sort()
	_check(names == again, "the same place always has the same flocks (%d)" % again.size())
	b.random_birds = false
	for i in 12:
		await process_frame
	_check(b.get_stats().groups == 0, "random birds can be switched off")


func _places(g: BirdGroup, time: float) -> PackedVector3Array:
	return _at(g, time, 45.0, 6)


func _at(g: BirdGroup, time: float, sun: float, month: int) -> PackedVector3Array:
	g.eye = Vector3(0.0, 200.0, 0.0)
	g.zoom = 0.0 # one level of detail, nobody too far away
	g.begin()
	g.place(time, sun, month)
	var flying := PackedVector3Array()
	var out := {}
	for kind: String in g._buffers:
		for buffer: PackedFloat32Array in g._buffers[kind]:
			for i in range(0, buffer.size(), 16):
				out[buffer[i + 15]] = Vector3(buffer[i + 3], buffer[i + 7], buffer[i + 11]) # (by what makes it different, so that i is always the same bird)
	g.end()
	var keys := out.keys()
	keys.sort()
	for k in keys:
		flying.append(out[k])
	return flying


func _check(ok: bool, what: String) -> void:
	print("[birds] %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_failures.append(what)
