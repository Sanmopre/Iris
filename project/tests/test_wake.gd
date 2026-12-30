extends SceneTree
## Windowed test of ships' wakes (Ocean's WakeField; needs a real viewport):
##   godot --path project -s res://tests/test_wake.gd --resolution 1280x720 [-- out.png]
## Loads main.tscn over the sea off Punta Umbria, moves a ship-sized node east at 9 m/s for two minutes (of a clock of its own)
## with a wake, and reads the wake field back: white foam just behind the stern, waves in the V behind it, nothing far
## to the side or ahead, the slick still there at the start of the track; and a jump (the ship placed elsewhere at once)
## leaves no wake across the gap; after the wake is released (the ship gone), it stays on the sea; and with strength 0
## there is none. Optionally saves a screenshot.

const LAT := 37.14
const LON := -7.0
const SPEED := 9.0
const LENGTH := 100.0
const BEAM := 15.0

var _failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  ", "ok  " if ok else "FAIL", " ", what)
	if not ok:
		_failures += 1


func run() -> void:
	root.disable_3d = OS.get_cmdline_user_args().is_empty()  # only the pictures of the wakes are looked at
	var main: Node = load("res://main.tscn").instantiate()
	var cam = main.get_node("GeoCamera")
	cam.latitude = LAT - 0.01
	cam.longitude = LON + 0.005
	cam.height = 800.0
	cam.pitch = -50.0
	main.get_node("DebugPanel").start_visible = false
	root.add_child(main)
	for i in 120:
		await process_frame
	var ocean: Ocean = main.get_node("Ocean")
	var geo: CesiumGeoreference = ocean.georeference
	print("== wake")
	check(ocean.wake != null, "the ocean has a wake field")
	var start := CesiumGeoreference.lla_to_ecef(LAT, LON, 50.0)
	var to_engine := geo.get_tx_ecef_to_engine().basis
	var o := PackedFloat64Array([geo.get_ecef_x(), geo.get_ecef_y(), geo.get_ecef_z()])
	var east := (to_engine * Vector3(-sin(deg_to_rad(LON)), cos(deg_to_rad(LON)), 0.0)).normalized()
	var ship := Node3D.new()
	ship.name = "Ship"
	root.add_child(ship)
	var p0 := to_engine * Vector3(start[0] - o[0], start[1] - o[1], start[2] - o[2])
	ship.global_position = p0
	ship.global_basis = Basis.looking_at(east, (p0 - to_engine * -Vector3(o[0], o[1], o[2])).normalized())
	var id := ocean.add_wake(ship, LENGTH, BEAM)
	check(id >= 0, "wake added")
	# The clock is the test's own, a second for each picture: a slow computer gets the same track.
	var t := 0.0
	while t < 120.0:
		await process_frame
		t += 1.0
		ocean.shared_time = t
		ship.global_position = p0 + east * (SPEED * t)
	for i in 3:
		await process_frame
	var travelled := SPEED * t
	check(ocean.wake.point_count(id) > 15, "track recorded (%d points over %.0f m)" % [ocean.wake.point_count(id), travelled])
	# Points along the track, metres east of the start (and north of it)
	var at := func(e: float, n: float) -> PackedFloat64Array:
		var d := Vector3(-sin(deg_to_rad(LON)), cos(deg_to_rad(LON)), 0.0) * e \
				+ Vector3(-sin(deg_to_rad(LAT)) * cos(deg_to_rad(LON)), -sin(deg_to_rad(LAT)) * sin(deg_to_rad(LON)), cos(deg_to_rad(LAT))) * n
		return PackedFloat64Array([start[0] + d.x, start[1] + d.y, start[2] + d.z])
	var stern := ocean.wake.sample_at_ecef(at.call(travelled - LENGTH * 0.7, 0.0))
	var highest := 0.0
	var outside := 0.0
	for e in range(200, 700, 7):
		highest = maxf(highest, absf(ocean.wake.sample_at_ecef(at.call(travelled - LENGTH * 0.5 - e, 0.25 * e)).z))
		outside = maxf(outside, absf(ocean.wake.sample_at_ecef(at.call(travelled - LENGTH * 0.5 - e, 1.1 * e + 300.0)).z))
	var side := ocean.wake.sample_at_ecef(at.call(travelled - 200.0, 600.0))
	var ahead := ocean.wake.sample_at_ecef(at.call(travelled + 400.0, 0.0))
	var old := ocean.wake.sample_at_ecef(at.call(60.0, 0.0))
	check(stern.x > 0.5, "white foam behind the stern (foam %.2f, slick %.2f)" % [stern.x, stern.y])
	check(highest > 0.02 and highest < 3.0, "waves in the V behind it (%.2f m)" % highest)
	check(outside < 0.1 * highest, "and none beside the V (%.3f m)" % outside)
	check(side.x == 0.0 and side.y == 0.0, "nothing far beside the track (%.2f, %.2f)" % [side.x, side.y])
	check(ahead.x == 0.0 and ahead.y == 0.0, "nothing ahead of the ship (%.2f, %.2f)" % [ahead.x, ahead.y])
	check(old.y > 0.4, "the slick stays at the start of the track, %.0f s later (%.2f)" % [t, old.y])
	print("== jump")
	# The ship placed 2 km further on at once (a host teleporting it): no wake across the gap
	ship.global_position = p0 + east * (travelled + 2000.0)
	for i in 10:
		await process_frame
	var gap := ocean.wake.sample_at_ecef(at.call(travelled + 1000.0, 0.0))
	check(ocean.wake.wake_count() == 2 and gap.x == 0.0 and gap.y == 0.0,
			"a jump leaves the track so far and starts a new one (%d wakes, gap %.2f)" % [ocean.wake.wake_count(), gap.x])
	print("== released")
	ship.queue_free()
	for i in 10:
		await process_frame
	check(ocean.wake.wake_count() >= 1, "the wake outlives its ship")
	var after := ocean.wake.sample_at_ecef(at.call(travelled - LENGTH * 0.7, 0.0))
	check(after.x > 0.3, "and stays on the sea (foam %.2f)" % after.x)
	print("== strength 0")
	var quiet := Node3D.new()
	root.add_child(quiet)
	quiet.global_position = p0 - east * 3000.0
	ocean.add_wake(quiet, LENGTH, BEAM, 0.0)
	for i in 60:
		quiet.global_position += east * 2.0
		await process_frame
	var none := ocean.wake.sample_at_ecef(at.call(-3000.0 - LENGTH * 0.5 + 60.0, 0.0))
	check(none.x < 0.01 and none.y < 0.01, "a ship that leaves no wake (foam %.2f)" % none.x)
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		root.get_texture().get_image().save_png(args[0])
		print("saved ", args[0])
	print("== done, failures: %d" % _failures)
	quit(1 if _failures > 0 else 0)
