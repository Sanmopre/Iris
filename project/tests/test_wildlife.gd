extends SceneTree
## Test of Wildlife: the models of all kinds with their levels of detail, herds that follow the places of the list without running
## into each other, the same picture on every computer, and birds that are there when they should be: swifts on summer evenings,
## storks until August, nobody awake at night.
##
## Usage (exit code 0 = pass, 1 = fail):
##   godot --headless --path project --script res://tests/test_wildlife.gd

const LAT := 38.45
const LON := -4.9
const METRE := 1.0 / 111000.0

var _failures: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var w := _world()
	await process_frame
	_check(w.is_loaded and w.get_stats().groups == 0, "a tileset without a list has no animals")
	_test_models(w)
	_test_herd(w)
	_test_slope()
	_test_birds(w)
	w.queue_free()
	print("[wildlife] %s" % ("PASS" if _failures.is_empty() else "FAIL: " + ", ".join(_failures)))
	quit(0 if _failures.is_empty() else 1)


func _world() -> Wildlife:
	var w := Wildlife.new()
	w.clock = CelestialClock.new()
	w.clock.paused = true
	w.add_child(w.clock)
	root.add_child(w)
	return w


func _test_models(w: Wildlife) -> void:
	for kind: String in Wildlife.KINDS:
		var meshes := w.model(kind)
		var triangles := meshes.map(func(m: Mesh) -> int: return m.get_faces().size() / 3)
		_check(meshes.size() == Wildlife.LEVELS and triangles[0] > triangles[1] and triangles[1] > triangles[2], "%s: each level is simpler %s" % [kind, triangles])
		_check((meshes[0] as Mesh).surface_get_material(0).has_meta(&"ir_move"), "%s moves in the infrared camera too" % kind)


func _test_herd(w: Wildlife) -> void:
	var paths := []
	for i in 9: # three by three, 2.5 m apart, over three places 30 m from each other
		var path := []
		for k in 3:
			path.append([LON + (i % 3 * 2.5) * METRE / cos(deg_to_rad(LAT)), LAT + (i / 3 * 2.5 + k * 30.0) * METRE, 640.0 + k])
		paths.append(path)
	w.add_list({"herds": [{"species": "sheep", "ref": "a", "paths": paths}, {"species": "dragon", "ref": "b", "paths": paths}, {"species": "cow", "ref": "c", "paths": []}]})
	_check(w.get_stats().groups == 1, "kinds without a model and empty herds are left out")
	var herd: Wildlife.Group = w._groups[0]
	var nearest := INF
	var fastest := 0.0
	var farthest := 0.0
	var before := PackedVector3Array()
	for step in 1200:
		var now := _places(herd, step * 0.5)
		for i in now.size():
			farthest = maxf(farthest, now[i].z * -1.0)
			for j in i:
				nearest = minf(nearest, now[i].distance_to(now[j]))
			if step > 0:
				fastest = maxf(fastest, now[i].distance_to(before[i]) / 0.5)
		before = now
	_check(before.size() == 9, "nine sheep")
	_check(nearest > 0.7, "they keep apart (%.2f m)" % nearest)
	_check(fastest < 1.2, "they walk and never jump (%.2f m/s)" % fastest)
	_check(farthest > 60.0 and farthest < 68.0, "they reach the last place and no more (%.1f m)" % farthest)

	var other := Wildlife.Herd.new(w, {"species": "sheep", "ref": "a", "paths": paths})
	_check(_places(other, 777.7) == _places(herd, 777.7), "two computers with one clock show the same")
	w.amount = 0.0
	_check(_places(herd, 10.0).is_empty(), "amount 0: none")
	w.amount = 1.0
	var place: Dictionary = w.places()[0]
	_check(absf(place.latitude - LAT) < 0.001 and place.animals == 9, "places() finds them")


func _test_slope() -> void:
	var ground := Vector3(-0.3, 1.0, 0.2).normalized()
	for turn in 8:
		var stands := Wildlife.Herd._on_slope(Basis(Vector3.UP, turn * PI / 4.0), ground)
		_check(absf(asin(stands.z.dot(ground))) < 0.05, "it leans with the slope, looking to %d degrees" % (turn * 45))
		_check(absf(stands.x.dot(ground)) < 0.2, "and a little across it")


func _test_birds(w: Wildlife) -> void:
	var middle := [LON, LAT, 640.0]
	var swifts := Wildlife.Flock.new(w, {"species": "swift", "ref": "s", "count": 24, "radius": 90.0, "middle": middle})
	_check(_count(swifts, 0.0, 7) == 24, "swifts at sunset in July")
	_check(_count(swifts, 60.0, 7) < 10, "few of them at noon")
	_check(_count(swifts, 0.0, 1) == 0, "none in January")
	_check(_count(swifts, -20.0, 7) == 0, "none at night")
	var gulls := Wildlife.Flock.new(w, {"species": "gull", "ref": "g", "count": 12, "radius": 60.0, "middle": middle})
	_check(_count(gulls, 40.0, 1) == 12, "gulls all year")
	var apart := 0.0
	for step in 200:
		var a := _places(gulls, step * 0.1)
		var b := _places(gulls, step * 0.1 + 0.1)
		for i in a.size():
			apart = maxf(apart, a[i].distance_to(b[i]) / 0.1)
	_check(apart > 5.0 and apart < 16.0, "they fly as fast as gulls (%.1f m/s)" % apart)


func _places(g: Wildlife.Group, time: float) -> PackedVector3Array:
	return _at(g, time, 45.0, 6)


func _count(g: Wildlife.Group, sun: float, month: int) -> int:
	return _at(g, 100.0, sun, month).size()


func _at(g: Wildlife.Group, time: float, sun: float, month: int) -> PackedVector3Array:
	g.eye = Vector3(0.0, 0.0, 5000.0) # far away: nobody looks for the ground, one level of detail
	g.begin()
	g.place(time, sun, month)
	var out := PackedVector3Array()
	for kind: String in g._buffers:
		for buffer: PackedFloat32Array in g._buffers[kind]:
			for i in range(0, buffer.size(), 16):
				out.append(Vector3(buffer[i + 3], buffer[i + 7], buffer[i + 11]))
	g.end()
	return out


func _check(ok: bool, what: String) -> void:
	print("[wildlife] %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_failures.append(what)
