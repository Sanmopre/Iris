extends SceneTree
## Headless checks of SenDeadReckoner (the GDScript port of Sen's dead reckoner).
##   godot --headless --path project -s res://tests/test_dead_reckoner.gd

var failures := 0


func check(ok: bool, what: String) -> void:
	print("  %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func spatial(key: int, pos: Vector3, orientation := Vector3.ZERO, velocity := Vector3.ZERO,
		angular_velocity := Vector3.ZERO, acceleration := Vector3.ZERO) -> Dictionary:
	return {"key": key, "type": "", "value": {
		"isFrozen": false,
		"worldLocation": {"x": 4847963.5 + pos.x, "y": -302859.9 + pos.y, "z": 4120620.3 + pos.z},
		"orientation": {"psi": orientation.x, "theta": orientation.y, "phi": orientation.z},
		"velocityVector": {"xVelocity": velocity.x, "yVelocity": velocity.y, "zVelocity": velocity.z},
		"accelerationVector": {"xAcceleration": acceleration.x, "yAcceleration": acceleration.y, "zAcceleration": acceleration.z},
		"angularVelocity": {"xAngularVelocity": angular_velocity.x, "yAngularVelocity": angular_velocity.y, "zAngularVelocity": angular_velocity.z},
	}}


func _initialize() -> void:
	print("== SenDeadReckoner")
	# 1. Quaternion of the RPR angles == the explicit rotation matrix (SenEntity.body_axes_ecef)
	var entity := SenEntity.new()
	var worst := 0.0
	var worst_euler := 0.0
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in 200:
		var o := Vector3(rng.randf_range(-PI, PI), rng.randf_range(-1.5, 1.5), rng.randf_range(-PI, PI))
		entity.orientation = o
		var axes := entity.body_axes_ecef()
		var q := SenDeadReckoner.quat_from_orientation(o)
		worst = maxf(worst, (q * Vector3(1, 0, 0) - axes[0]).length())
		worst = maxf(worst, (q * Vector3(0, 1, 0) - axes[1]).length())
		worst = maxf(worst, (q * Vector3(0, 0, 1) - axes[2]).length())
		var back := SenDeadReckoner.euler_from_quat(q)
		worst_euler = maxf(worst_euler, (SenDeadReckoner.quat_from_orientation(back) * Vector3(1, 0, 0) - axes[0]).length())
	entity.free()
	check(worst < 1e-5, "quaternion matches the RPR rotation matrix (max error %s)" % str(worst))
	check(worst_euler < 1e-5, "Euler angles round-trip (max error %s)" % str(worst_euler))

	# 2. FVW: linear position extrapolation, no smoothing
	var dr := SenDeadReckoner.new()
	dr.smoothing = false
	dr.update_spatial(spatial(SenDeadReckoner.Algorithm.FVW, Vector3.ZERO, Vector3.ZERO, Vector3(10, 0, 5),
			Vector3.ZERO, Vector3(0, 2, 0)), 100.0)
	var s := dr.situation(102.0)
	check(absf(s.x - 4847963.5 - 20.0) < 1e-6 and absf(s.y + 302859.9 - 4.0) < 1e-6 and absf(s.z - 4120620.3 - 10.0) < 1e-6,
			"FVW: p + v t + a t^2/2 after 2 s (%.3f %.3f %.3f)" % [s.x - 4847963.5, s.y + 302859.9, s.z - 4120620.3])

	# 2b. A ground vehicle that brakes from 10 m/s at 5 m/s2 stands after 2 s and 10 m
	for algorithm in [SenDeadReckoner.Algorithm.RVW, SenDeadReckoner.Algorithm.FVB]:
		var car := SenDeadReckoner.new()
		car.smoothing = false
		car.stops = true
		car.update_spatial(spatial(algorithm, Vector3.ZERO, Vector3.ZERO, Vector3(10, 0, 0), Vector3.ZERO, Vector3(-5, 0, 0)), 100.0)
		s = car.situation(101.0)
		check(absf(s.x - 4847963.5 - 7.5) < 1e-5, "braking: 7.5 m after 1 s (%.3f)" % (s.x - 4847963.5))
		s = car.situation(105.0)
		check(absf(s.x - 4847963.5 - 10.0) < 1e-5 and s.velocity == Vector3.ZERO, "braking: stands at 10 m, does not come back (%.3f)" % (s.x - 4847963.5))

	# 3. RVW: a level entity turning at 0.1 rad/s about its down axis gains 0.1 rad of yaw per second
	dr.update_spatial(spatial(SenDeadReckoner.Algorithm.RVW, Vector3.ZERO, Vector3(0.3, 0, 0), Vector3.ZERO,
			Vector3(0, 0, 0.1)), 200.0)
	s = dr.situation(203.0)
	check(absf(s.orientation.x - 0.6) < 1e-5 and absf(s.orientation.y) < 1e-5, "RVW: yaw 0.3 -> %.5f after 3 s at 0.1 rad/s" % s.orientation.x)

	# 4. Smoothing: 100 m/s along x, published at 12.5 Hz with zero velocity (as in the a400
	# recording): unsmoothed the shown position jumps 8 m per update; smoothed it moves continuously
	for smooth in [false, true]:
		dr = SenDeadReckoner.new()
		dr.smoothing = smooth
		var max_step := 0.0
		var prev := 0.0
		var t := 0.0
		var next_update := 0.0
		var lag := 0.0
		while t < 10.0:
			if t >= next_update:
				dr.update_spatial(spatial(SenDeadReckoner.Algorithm.FVW, Vector3(100.0 * next_update, 0, 0)), t)
				next_update += 0.08
			var x := dr.situation(t).x - 4847963.5
			if t > 2.0:
				max_step = maxf(max_step, absf(x - prev))
				lag = 100.0 * t - x
			prev = x
			t += 1.0 / 60.0
		print("     smoothing %s: largest frame step %.2f m (ideal %.2f), lag at the end %.1f m" % [smooth, max_step, 100.0 / 60.0, lag])
		if smooth:
			check(max_step < 2.5, "smoothed motion is continuous (largest frame step %.2f m)" % max_step)
		else:
			check(max_step > 7.0, "unsmoothed motion jumps at each update (%.2f m)" % max_step)

	# 5. A stopped entity sits exactly on its position
	dr = SenDeadReckoner.new()
	dr.update_spatial(spatial(SenDeadReckoner.Algorithm.FVW, Vector3(5, 0, 0)), 10.0)
	dr.situation(10.0)
	dr.update_spatial(spatial(SenDeadReckoner.Algorithm.FVW, Vector3(5, 0, 0)), 10.5)
	s = dr.situation(11.0)
	check(absf(s.x - 4847963.5 - 5.0) < 1e-9, "stopped entity stays on its position")

	# 6. An entity at rest costs nothing until its next spatial, and then moves smoothly from where it is
	for i in 200:
		s = dr.situation(11.0 + i / 60.0)
	check(dr._resting and s.time > 14.0, "at rest: nothing to work out")
	dr.update_spatial(spatial(SenDeadReckoner.Algorithm.FVW, Vector3(15, 0, 0), Vector3(0.2, 0, 0)), 14.4)
	s = dr.situation(14.42)
	check(s.x - 4847963.5 < 6.0, "the next update pulls it smoothly (%.2f m after 0.02 s)" % (s.x - 4847963.5))
	for i in 600:
		s = dr.situation(14.42 + i / 60.0)
	check(dr._resting and absf(s.x - 4847963.5 - 15.0) < 1e-9 and absf(s.orientation.x - 0.2) < 1e-4,
			"and it rests at the new position and attitude")

	print("== failures: %d" % failures)
	quit(1 if failures > 0 else 0)
