extends SceneTree
## Test of cameras that the host moves itself (HostCameraMotion, docs/features/views.md), without Sen:
##   godot --headless --path project -s res://tests/test_free_view_motion.gd
##
##   - it flies along with an aircraft (dead-reckoned from the same updates) and keeps its distance, straight and in a turn, over an
##     uneven network;
##   - set once or cut to another place, it is there at once, exactly;
##   - when the updates stop, it stands where the last one has it;
##   - it turns the shorter way round.

const LAT := 37.4
const LON := -5.9
const HOST_CLOCK := 5000.0

var _failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  ", "ok  " if ok else "FAIL", " ", what)
	if not ok:
		_failures += 1


func run() -> void:
	for hz in [20.0, 60.0]:
		_fly_along(hz, 82.0, 0.0, 0.05)
		_fly_along(hz, 250.0, 0.0, 0.1)
		_fly_along(hz, 105.0, 3.1, 0.3)
	_cuts()
	_stops()
	_turns_round()
	print("== %s" % ("PASS" if _failures == 0 else "%d FAILURES" % _failures))
	quit(1 if _failures > 0 else 0)


## Where the aircraft is at `t`, `behind` metres back along its course: latitude, longitude, height, heading.
func _course(t: float, speed: float, turn: float) -> PackedFloat64Array:
	var w := deg_to_rad(turn)
	var h := PI * 0.5 + w * t
	var east := speed * t if w == 0.0 else -speed / w * cos(h)
	var north := 0.0 if w == 0.0 else speed / w * (sin(h) - 1.0)
	return PackedFloat64Array([LAT + rad_to_deg(north / 6365000.0), LON + rad_to_deg(east / (6385000.0 * cos(deg_to_rad(LAT)))), 600.0, rad_to_deg(h)])


func _spatial(t: float, speed: float, turn: float) -> Dictionary:
	var c := _course(t, speed, turn)
	var a := _course(t - 0.01, speed, turn)
	var b := _course(t + 0.01, speed, turn)
	var p := CesiumGeoreference.lla_to_ecef(c[0], c[1], c[2])
	var pa := CesiumGeoreference.lla_to_ecef(a[0], a[1], a[2])
	var pb := CesiumGeoreference.lla_to_ecef(b[0], b[1], b[2])
	return {"key": SenDeadReckoner.Algorithm.FPW, "type": "", "value": {"isFrozen": false,
		"worldLocation": {"x": p[0], "y": p[1], "z": p[2]}, "orientation": {"psi": 0.0, "theta": 0.0, "phi": 0.0},
		"velocityVector": {"xVelocity": (pb[0] - pa[0]) / 0.02, "yVelocity": (pb[1] - pa[1]) / 0.02, "zVelocity": (pb[2] - pa[2]) / 0.02}}}


## The camera is 100 m up over the aircraft; both are told together, 5 to 25 ms late. How much their distance changes in a frame.
func _fly_along(hz: float, speed: float, turn: float, allowed: float) -> void:
	seed(3)
	var aircraft := SenDeadReckoner.new()
	var clock := HostCameraMotion.new() # stamps the aircraft's updates as SenEntityStates does
	var camera := HostCameraMotion.new()
	var waiting: Array = []
	var sent := 0
	var before := Vector3.INF
	var held_before := Vector3.INF
	var held := PackedFloat64Array()
	var worst := 0.0
	var worst_held := 0.0
	var worst_angle := 0.0
	for frame in 480:
		var now := 10.0 + frame / 60.0 + 0.003
		while 10.0 + sent / hz <= now:
			var made := 10.0 + sent / hz
			waiting.append([made + 0.005 + randf() * 0.02, made])
			sent += 1
		while not waiting.is_empty() and waiting[0][0] <= now:
			var u: Array = waiting.pop_front()
			var t: float = u[1] - 10.0
			var c := _course(t, speed, turn)
			aircraft.update_spatial(_spatial(t, speed, turn), clock._made_at(u[1] + HOST_CLOCK, u[0]))
			held = PackedFloat64Array([c[0], c[1], c[2] + 100.0])
			camera.update(held, Vector3(c[3], 0.0, 0.0), u[1] + HOST_CLOCK, now - u[0], now)
		if held.is_empty():
			continue
		camera.situation(now)
		var a := aircraft.situation(now)
		var p := CesiumGeoreference.lla_to_ecef(camera.lla[0], camera.lla[1], camera.lla[2])
		var q := CesiumGeoreference.lla_to_ecef(held[0], held[1], held[2])
		var gap := Vector3(a.x - p[0], a.y - p[1], a.z - p[2])
		var held_gap := Vector3(a.x - q[0], a.y - q[1], a.z - q[2])
		if frame > 180:
			worst = maxf(worst, gap.distance_to(before))
			worst_held = maxf(worst_held, held_gap.distance_to(held_before))
			worst_angle = maxf(worst_angle, absf(wrapf(camera.angles.x - _course(now - 10.0, speed, turn)[3], -180.0, 180.0)))
		before = gap
		held_before = held_gap
	check(worst < allowed and worst < worst_held * 0.2, "%.0f m/s, %.1f degrees/s, %.0f updates/s: the aircraft moves %.4f m a frame at most against the camera (%.2f m with the updates alone)" % [
		speed, turn, hz, worst, worst_held])
	check(worst_angle < 0.3, "  and the camera looks along the course, within %.3f degrees" % worst_angle)


func _send(camera: HostCameraMotion, t: float, lla: PackedFloat64Array, angles := Vector3.ZERO) -> void:
	camera.update(lla, angles, t + HOST_CLOCK, 0.0, t)
	camera.situation(t)


func _cuts() -> void:
	print("== cuts")
	var camera := HostCameraMotion.new()
	var here := PackedFloat64Array([LAT, LON, 600.0])
	_send(camera, 1.0, here, Vector3(350, -10, 0))
	camera.situation(5.0)
	check(camera.lla == here and camera.angles == Vector3(350, -10, 0), "set once: exactly there, also later")
	for i in 40:
		var c := _course(6.0 + i * 0.05, 82.0, 0.0)
		_send(camera, 6.0 + i * 0.05, PackedFloat64Array([c[0], c[1], c[2]]), Vector3(90, 0, 0))
	check(camera.is_moving(), "a course: it is carried on")
	var there := PackedFloat64Array([LAT + 0.001, LON, 300.0])
	_send(camera, 8.0, there, Vector3(200, -40, 0))
	check(camera.lla == there and camera.angles == Vector3(200, -40, 0), "cut to another place 100 m away: at once, exactly")
	_send(camera, 8.05, here, Vector3(10, 0, 0))
	_send(camera, 8.1, there, Vector3(200, -40, 0))
	check(camera.lla == there and not camera.is_moving(), "to and fro between two places is no course")


func _stops() -> void:
	print("== the updates stop")
	var camera := HostCameraMotion.new()
	var last: PackedFloat64Array
	var t := 0.0
	for i in 60:
		t = 1.0 + i * 0.05
		last = _course(t, 20.0, 0.0).slice(0, 3)
		_send(camera, t, last, Vector3(90, 0, 0))
	var end := CesiumGeoreference.lla_to_ecef(last[0], last[1], last[2])
	var farthest := 0.0
	for i in 240:
		camera.situation(t + i / 60.0)
		var p := CesiumGeoreference.lla_to_ecef(camera.lla[0], camera.lla[1], camera.lla[2])
		farthest = maxf(farthest, Vector3(p[0] - end[0], p[1] - end[1], p[2] - end[2]).length())
	check(farthest < 4.0, "from 20 m/s it overshoots by %.2f m" % farthest)
	check(camera.lla == last and not camera.is_moving(), "and stands exactly where the last one has it")


func _turns_round() -> void:
	print("== through north")
	var camera := HostCameraMotion.new()
	var worst := 0.0
	for i in 200:
		var t := 1.0 + i * 0.01
		if i % 5 == 0:
			_send(camera, t, PackedFloat64Array([LAT, LON, 600.0]), Vector3(fposmod(340.0 + 20.0 * (t - 1.0), 360.0), 0, 0))
		camera.situation(t)
		if i > 80: # the start has faded
			worst = maxf(worst, absf(wrapf(camera.angles.x - 340.0 - 20.0 * (t - 1.0), -180.0, 180.0)))
	check(worst < 0.1, "20 degrees/s from 340 to 20: within %.3f degrees" % worst)
