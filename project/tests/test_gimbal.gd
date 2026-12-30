extends SceneTree
## The gimbal module (addons/iris_gimbal) and its Iris glue (IrisGimbal, IrisGimbalSen) on Iris' scene (main.tscn):
## slews within the rate limits, settles on azimuth / elevation and geodetic points, tracks a moving target (lead
## against lag), coasts and loses it, respects angle limits, scans, slews at rates, locks a ground point and holds it
## while the camera moves, gives way to the user's mouse look, releases the camera. Then a gimbal on a GeoViewCamera
## carried by a banking, turning aircraft: stabilised against not stabilised, derotated video. Then IrisGimbalSen, as it
## drives a host's iris.GimbalView: configuration, functions (and their errors), joystick steering, feedback.
##   godot --path project -s res://tests/test_gimbal.gd --resolution 1280x720

var _failures := 0
var _main: Node
var _cam: GeoCamera
var _g: CameraGimbal
var _target: Node3D


func check(ok: bool, what: String) -> void:
	print("  ", "ok  " if ok else "FAIL", " ", what)
	if not ok:
		_failures += 1


func _initialize() -> void:
	run.call_deferred()


func frames(n: int) -> void:
	for i in n:
		await process_frame


## Waits `seconds` of game time, calling `each` (if valid) every frame; returns the largest |pan_rate|, |tilt_rate|.
func run_for(seconds: float, each := Callable()) -> Vector2:
	var t := 0.0
	var peak := Vector2.ZERO
	while t < seconds:
		await process_frame
		var dt := get_root().get_process_delta_time()
		t += dt
		if each.is_valid():
			each.call(t)
		peak = Vector2(maxf(peak.x, absf(_g.pan_rate)), maxf(peak.y, absf(_g.tilt_rate)))
	return peak


## Engine position of an east / north / up offset (metres) from the GeoCamera (which is at the engine origin).
func enu(e: float, n: float, u: float) -> Vector3:
	var b := _cam.get_enu_basis()
	return b[0] * e + b[1] * n + b[2] * u


func forward() -> Vector3:
	return -_cam.global_transform.basis.z


func angle_to(p: Vector3, from := Vector3.ZERO, fwd := Vector3.ZERO) -> float:
	var f: Vector3 = fwd if fwd != Vector3.ZERO else forward()
	return rad_to_deg(f.angle_to(p - from))


func run() -> void:
	_main = load("res://main.tscn").instantiate()
	var clock = _main.get_node("CelestialClock")
	clock.start_utc = "2026-06-15T10:00:00Z"
	clock.paused = true
	_main.get_node("DebugPanel").start_visible = false
	_cam = _main.get_node("GeoCamera")
	_cam.pitch = -12.0
	_cam.heading = 0.0
	_cam.height = 300.0
	root.add_child(_main)
	var ts: Node = _main.get_node("CesiumGeoreference/LocalTileset")
	var start := Time.get_ticks_msec()
	var quiet := 0
	while quiet <= 60 and Time.get_ticks_msec() - start < 90000:
		await process_frame
		var st: Dictionary = ts.call(&"get_frame_stats")
		quiet = quiet + 1 if int(st.get("load_queue", 0)) == 0 and int(st.get("tiles_created", 0)) == 0 else 0
	var ls := _main.get_node_or_null("LoadingScreen")
	if ls:
		ls.visible = false
	_cam.fly_controls = false # the test moves it

	var glue := IrisGimbal.find(self)
	check(glue != null and IrisGimbal.available(), "IrisGimbal in the scene, module installed")
	check(glue.available_profiles().size() >= 4, "profiles: %s" % ", ".join(glue.available_profiles()))
	_g = glue.gimbal_for(IrisGimbal.FREE_CAMERA)
	check(_g != null and _g.profile.name == "Airborne turret (15 in)", "free-fly gimbal, default profile")

	# --- Slew to an azimuth: rate limited, then settled
	_g.set_az_el(90.0, -10.0)
	var peak := await run_for(0.6)
	check(peak.x <= _g.profile.pan_rate_max_deg_s + 0.01, "pan rate within %.0f deg/s (peak %.1f)" % [
			_g.profile.pan_rate_max_deg_s, peak.x])
	check(_g.error_deg > 30.0, "a 90 deg slew is not done in 0.6 s (error %.1f deg)" % _g.error_deg)
	await run_for(2.5)
	var st := _g.get_status()
	check(absf(wrapf(_cam.heading - 90.0, -180, 180)) < 0.05 and absf(_cam.pitch + 10.0) < 0.05,
			"settled at az 90 el -10 (camera %.3f, %.3f)" % [_cam.heading, _cam.pitch])
	check(st.on_target and absf(st.azimuth - 90.0) < 0.05, "status: on target, az %.3f" % st.azimuth)

	# --- Geodetic point
	var p := enu(1500.0, 800.0, -250.0)
	var e := _g._engine_to_ecef(p)
	var lla := CesiumGeoreference.ecef_to_lla(e[0], e[1], e[2])
	_g.look_at(lla[0], lla[1], lla[2])
	await run_for(3.0)
	check(angle_to(p) < 0.05, "looks at a geodetic point (%.4f deg off)" % angle_to(p))

	# --- Track a target crossing at 120 m/s, 1.5 km away
	_target = Node3D.new()
	_target.name = "Synthetic"
	_main.add_child(_target)
	var path := func(t: float) -> Vector3: return enu(-600.0 + 120.0 * t, 1500.0, -100.0)
	_target.global_position = path.call(0.0)
	_g.target_resolver = func(n: String) -> Node3D: return _target if n == "synthetic" else null
	check(not _g.track("nobody").is_empty(), "track: unknown target refused")
	var clock_t := [0.0]
	var mover := func(t: float) -> void: _target.global_position = path.call(clock_t[0] + t)
	check(_g.track("synthetic").is_empty(), "track: target accepted")
	await run_for(3.0, mover)
	clock_t[0] += 3.0
	var errs := []
	await run_for(2.0, func(t: float) -> void:
		mover.call(t)
		errs.append(angle_to(_target.global_position)))
	clock_t[0] += 2.0
	var lead_err := _mean(errs)
	check(_g.track_state == CameraGimbal.TrackState.TRACKING, "tracking (%s)" % CameraGimbal.TRACK_NAMES[_g.track_state])
	check(lead_err < 0.15, "with lead: %.3f deg behind a 4.6 deg/s crossing target" % lead_err)
	_g.profile.track_lead = false
	_g.profile.track_latency_s = 0.15
	await run_for(1.5, func(t: float) -> void: mover.call(t))
	clock_t[0] += 1.5
	errs.clear()
	await run_for(1.5, func(t: float) -> void:
		mover.call(t)
		errs.append(angle_to(_target.global_position)))
	clock_t[0] += 1.5
	var lag_err := _mean(errs)
	check(lag_err > lead_err + 0.3 and lag_err < 1.5, "without lead, 150 ms latency: lags %.3f deg (%.0f m)" % [
			lag_err, 120.0 * 0.15])
	_g.profile.track_lead = true
	_g.profile.track_latency_s = 0.033
	await run_for(1.5, func(t: float) -> void: mover.call(t)) # the tracker settles on the new latency
	clock_t[0] += 1.5
	# Lost: coasts on the predicted motion, then holds
	_target.visible = false
	await run_for(0.5, func(t: float) -> void: mover.call(t))
	clock_t[0] += 0.5
	check(_g.track_state == CameraGimbal.TrackState.COASTING, "target hidden: coasting")
	check(angle_to(_target.global_position) < 0.5, "coasting follows the predicted motion (%.3f deg)" % angle_to(
			_target.global_position))
	await run_for(3.0, func(t: float) -> void: mover.call(t))
	clock_t[0] += 3.0
	check(_g.track_state == CameraGimbal.TrackState.LOST, "after coast_s: lost")
	_target.visible = true
	await run_for(2.0, func(t: float) -> void: mover.call(t))
	clock_t[0] += 2.0
	check(_g.track_state == CameraGimbal.TrackState.TRACKING, "seen again: re-acquired (%.3f deg)" % angle_to(
			_target.global_position))

	# --- Angle limits (drone gimbal: pan -160..160 from north)
	_g.set_profile(glue.load_profile("Drone 3-axis gimbal"))
	_g.set_az_el(180.0, -20.0)
	await run_for(3.0)
	check(_g.at_limit and absf(absf(_g.pan) - 160.0) < 0.01, "limited pan stops at %.2f, at limit" % _g.pan)
	_g.set_angles(0.0, 60.0)
	await run_for(2.0)
	check(absf(_g.tilt - 30.0) < 0.01 and _g.at_limit, "tilt stops at its 30 deg limit")
	_g.stow()
	await run_for(2.0)
	check(absf(_g.tilt + 90.0) < 0.05 and absf(_cam.pitch + 89.0) < 0.01, "stowed: looking down")
	_g.set_profile(glue.load_profile("Airborne turret (15 in)"))

	# --- Rates
	_g.set_az_el(0.0, -10.0)
	await run_for(2.0)
	_g.set_rates(10.0, 0.0)
	await run_for(2.0)
	var az := float(_g.get_status().azimuth)
	check(az > 17.0 and az < 21.0, "10 deg/s for 2 s: azimuth %.2f" % az)
	_g.set_rates(0.0, 0.0)
	await run_for(0.5)
	var held := float(_g.get_status().azimuth)
	await run_for(1.0)
	check(absf(float(_g.get_status().azimuth) - held) < 0.05, "rates 0: holds")

	# --- Scan: 60 deg at 20 deg/s, two bars
	_g.scan(0.0, 60.0, -10.0, 2, 3.0, 20.0)
	var azs := []
	var els := []
	await run_for(9.0, func(_t: float) -> void:
		var s := _g.get_status()
		azs.append(wrapf(s.azimuth, -180.0, 180.0))
		els.append(s.elevation))
	check(azs.min() < -28.0 and azs.max() > 28.0, "scan covers -30..30 (%.1f..%.1f)" % [azs.min(), azs.max()])
	check(els.min() < -11.0 and els.max() > -9.0, "scan steps between bars (%.1f..%.1f)" % [els.min(), els.max()])

	# --- Lock a ground point, move the camera: it stays on it
	_g.set_az_el(30.0, -25.0)
	await run_for(2.0)
	var err := _g.lock_point()
	if err.is_empty():
		var locked := _g._ecef_to_engine(_g._point)
		var lat0 := _cam.latitude
		for i in 60:
			_cam.set_lla(lat0 + 0.00003 * i, _cam.longitude, _cam.height)
			await process_frame
		await run_for(1.0)
		var locked_now := _g._ecef_to_engine(_g._point)
		check(angle_to(locked_now) < 0.1, "ground point held while the camera moved 200 m (%.3f deg)" % angle_to(
				locked_now))
		check(_g.get_status().point_valid, "status: line-of-sight point on the terrain")
		check(locked.distance_to(locked_now) > 100.0, "(the origin moved with the camera)")
	else:
		print("  (no terrain under the line of sight: %s; lock not tested)" % err)

	# --- The user looks around: the gimbal holds the new direction
	_g.set_az_el(0.0, -5.0)
	await run_for(2.0)
	_cam.set_view(200.0, -20.0)
	await run_for(0.5)
	check(_g.mode == CameraGimbal.Mode.AZ_EL and absf(_cam.heading - 200.0) < 0.1, "mouse look taken over (%.2f)" % _cam.heading)
	_g.release()
	await run_for(0.2)
	_cam.set_view(10.0, -3.0)
	await run_for(0.3)
	check(_g.mode == CameraGimbal.Mode.OFF and absf(_cam.heading - 10.0) < 0.01, "released: the camera is free")

	await _test_view_camera(glue)
	await _test_sen(glue)

	_target.queue_free()
	await frames(5)
	print("test_gimbal: %s (%d failures)" % ["PASSED" if _failures == 0 else "FAILED", _failures])
	quit(1 if _failures > 0 else 0)


## A GeoViewCamera on an aircraft that turns and banks: the gimbal under it holds a ground point.
func _test_view_camera(glue: IrisGimbal) -> void:
	var georef: CesiumGeoreference = _main.get_node("CesiumGeoreference")
	var aircraft := Node3D.new()
	aircraft.name = "Aircraft"
	_main.add_child(aircraft)
	var vp := SubViewport.new()
	vp.size = Vector2i(320, 240)
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_main.add_child(vp)
	var vcam := GeoViewCamera.new()
	vcam.georeference = georef
	vcam.anchor = aircraft
	vcam.anchor_offset = Vector3(0, -1.5, 2.0)
	vcam.select_tiles = false
	vp.add_child(vcam)
	var g: CameraGimbal = (load(IrisGimbal.MODULE) as GDScript).new(vcam, glue.load_profile("Airborne turret (15 in)"))
	var ground := enu(800.0, 2500.0, -300.0)
	var e := g._engine_to_ecef(ground) if g._frame() else PackedFloat64Array()
	check(e.size() == 3, "view camera: gimbal frame")
	if e.size() != 3:
		return
	var b := _cam.get_enu_basis()
	var fly := func(t: float) -> void:
		# 60 m/s north-east, banking 30 deg in a turn and rolling +-10 deg at 0.5 Hz
		var heading := deg_to_rad(20.0 + 6.0 * t)
		var fwd: Vector3 = (b[0] * sin(heading) + b[1] * cos(heading)).normalized()
		var right: Vector3 = fwd.cross(b[2]).normalized()
		var bank := deg_to_rad(30.0 + 10.0 * sin(TAU * 0.5 * t))
		var up: Vector3 = b[2].rotated(fwd, bank)
		right = right.rotated(fwd, bank)
		aircraft.global_transform = Transform3D(Basis(right, up, -fwd), fwd * 60.0 * t + b[2] * 50.0)
	var results := {}
	for profile_name in ["Airborne turret (15 in)", "Ground PTZ mast"]:
		g.set_profile(glue.load_profile(profile_name))
		fly.call(0.0)
		g.look_at_ecef(e)
		var errs := []
		var levels := []
		var t := 0.0
		while t < 6.0:
			fly.call(t)
			g.mount_angles = Vector3.ZERO
			g.step(1.0 / 60.0)
			vcam.place()
			if t > 3.0:
				var f: Vector3 = -vcam.global_transform.basis.z
				errs.append(rad_to_deg(f.angle_to(ground - vcam.global_position)))
				levels.append(absf(rad_to_deg(asin(clampf(vcam.global_transform.basis.x.dot(b[2]), -1.0, 1.0)))))
			t += 1.0 / 60.0
		results[profile_name] = [_mean(errs), errs.max(), levels.max()]
		print("  %s: error mean %.3f max %.3f deg, image roll max %.2f deg" % [profile_name, _mean(errs),
				errs.max(), levels.max()])
	var stab: Array = results["Airborne turret (15 in)"]
	var ptz: Array = results["Ground PTZ mast"]
	check(stab[1] < 0.1, "stabilised turret holds the point on a banking aircraft (max %.3f deg)" % stab[1])
	check(ptz[1] > stab[1] * 3.0, "unstabilised head wanders more (max %.3f deg)" % ptz[1])
	check(stab[2] < 0.5, "derotated: the horizon stays level (%.2f deg)" % stab[2])
	check(ptz[2] > 5.0, "not derotated: the image rolls with the aircraft (%.1f deg)" % ptz[2])
	vp.queue_free()
	aircraft.queue_free()


## A host's iris.GimbalView as IrisGimbalSen reads it (get_property).
class _ViewStub extends RefCounted:
	var values := {"profile": "", "configuration": null, "function": {"key": 0, "value": {"pan": 0.0, "tilt": 0.0}},
			"joystick": {"x": 0.0, "y": 0.0}}

	func get_property(property: StringName) -> Variant:
		return values.get(String(property))


## Steps the free camera's gimbal for `t` seconds with IrisGimbalSen driving it from `view`.
func drive(sen: IrisGimbalSen, view: _ViewStub, t: float) -> void:
	var end := Time.get_ticks_msec() + int(t * 1000.0)
	while Time.get_ticks_msec() < end:
		sen.update("free", view, _g, 1.0 / 60.0)
		await process_frame


func _test_sen(glue: IrisGimbal) -> void:
	var sen: IrisGimbalSen = glue._sen
	var view := _ViewStub.new()
	print("== IrisGimbalSen (a host's GimbalView)")
	view.values.configuration = {"panRateMaxDegS": 12.0}
	await drive(sen, view, 0.1)
	check(is_equal_approx(_g.profile.pan_rate_max_deg_s, 12.0), "configuration: the host sets the pan rate")
	check(_g.profile.tilt_rate_max_deg_s > 12.0, "  the other values stay the default profile's")
	view.values.configuration = null
	await drive(sen, view, 0.1)
	check(not is_equal_approx(_g.profile.pan_rate_max_deg_s, 12.0), "configuration not set: the default profile")
	view.values.profile = "Ground PTZ mast"
	view.values.configuration = {"panRateMaxDegS": 7.0}
	await drive(sen, view, 0.1)
	check(_g.profile.name == "Ground PTZ mast" and is_equal_approx(_g.profile.pan_rate_max_deg_s, 7.0),
			"profile Ground PTZ mast, with the configuration over it")
	var fb := sen.feedback("free", _g)
	check(fb.profile == "Ground PTZ mast" and "Ground PTZ mast" in fb.availableProfiles, "feedback: profile and availableProfiles")
	view.values.profile = ""
	view.values.configuration = null
	await drive(sen, view, 0.1)
	check(_g.profile.name == glue.default_profile, "profile empty: the default profile (%s)" % _g.profile.name)
	view.values.function = {"key": IrisGimbalSen.Function.AZIMUTH_ELEVATION, "value": {"azimuth": 45.0, "elevation": -15.0}}
	await drive(sen, view, 3.0)
	var st: Dictionary = _g.get_status()
	check(_g.mode == CameraGimbal.Mode.AZ_EL and absf(float(st.azimuth) - 45.0) < 0.2 and absf(float(st.elevation) + 15.0) < 0.2,
			"function azimuthElevation 45, -15 (az %.2f, el %.2f)" % [st.azimuth, st.elevation])
	view.values.function = {"key": IrisGimbalSen.Function.TRACK, "value": {"entity": "no such entity"}}
	await drive(sen, view, 0.3)
	var f := sen.feedback("free", _g)
	check(_g.mode == CameraGimbal.Mode.AZ_EL and "no target" in str(f.error), "function track of a missing entity: error '%s', kept retrying" % f.error)
	view.values.function = {"key": IrisGimbalSen.Function.LOOK_AT, "value": {"position": {"lat": 91.0, "lon": 0.0, "alt": 0.0}}}
	await drive(sen, view, 0.1)
	check("latitude" in str(sen.feedback("free", _g).error), "function lookAt: bad latitude refused")
	view.values.function = {"key": IrisGimbalSen.Function.LOOK_AT, "value": {"position": {"lat": _cam.latitude + 0.01, "lon": _cam.longitude, "alt": 0.0}}}
	await drive(sen, view, 0.3)
	check(_g.mode == CameraGimbal.Mode.POINT and str(sen.feedback("free", _g).error).is_empty(), "function lookAt: point mode")
	view.values.function = {"key": IrisGimbalSen.Function.ANGLES, "value": {"pan": 20.0, "tilt": -30.0}}
	await drive(sen, view, 3.0)
	check(_g.mode == CameraGimbal.Mode.ANGLES and absf(_g.pan - 20.0) < 0.3 and absf(_g.tilt + 30.0) < 0.3,
			"function angles 20, -30 (pan %.2f, tilt %.2f)" % [_g.pan, _g.tilt])
	view.values.joystick = {"x": 0.5, "y": 0.0}
	await drive(sen, view, 1.0)
	check(_g.mode == CameraGimbal.Mode.RATE and _g.pan_rate > 0.0, "joystick x 0.5: slews right (%.1f deg/s)" % _g.pan_rate)
	view.values.joystick = {"x": 0.0, "y": 0.0}
	await drive(sen, view, 3.0)
	check(_g.mode == CameraGimbal.Mode.ANGLES and absf(_g.pan - 20.0) < 0.3, "joystick released: the function's angles again")
	view.values.function = {"key": IrisGimbalSen.Function.RATES, "value": {"pan": -5.0, "tilt": 0.0}}
	await drive(sen, view, 1.0)
	check(_g.mode == CameraGimbal.Mode.RATE and _g.pan_rate < -4.0, "function rates -5, 0 (%.1f deg/s)" % _g.pan_rate)
	view.values.function = {"key": IrisGimbalSen.Function.STOW, "value": {}}
	await drive(sen, view, 0.1)
	check(_g.mode == CameraGimbal.Mode.STOW, "function stow")
	view.values.function = {"key": IrisGimbalSen.Function.LOCK_POINT, "value": {}}
	await drive(sen, view, 0.3)
	f = sen.feedback("free", _g)
	check(_g.mode == CameraGimbal.Mode.POINT or not str(f.error).is_empty(), "function lockPoint: locked, or why not ('%s')" % f.error)
	check(f.has("configuration") and f.has("status") and f.status.has("trackState"), "feedback: configuration, target, error, status")
	view.values.function = {"key": IrisGimbalSen.Function.LOOK_AT_GROUND, "value": {"lat": _cam.latitude + 0.01, "lon": _cam.longitude}}
	await drive(sen, view, 0.3)
	f = sen.feedback("free", _g)
	check(_g.mode == CameraGimbal.Mode.POINT and str(f.error).is_empty(), "function lookAtGround: point mode")
	view.values.function = {"key": IrisGimbalSen.Function.SCAN, "value": {"centerAzimuth": 90.0, "width": 40.0,
			"elevation": -10.0, "bars": 2, "barSpacing": 3.0, "rate": 10.0}}
	await drive(sen, view, 0.3)
	check(_g.mode == CameraGimbal.Mode.SCAN, "function scan")
	view.values.function = {"key": IrisGimbalSen.Function.SCAN, "value": {"centerAzimuth": 90.0, "width": 40.0,
			"elevation": -10.0, "bars": 0, "barSpacing": 3.0, "rate": 10.0}}
	await drive(sen, view, 0.1)
	check("bars" in str(sen.feedback("free", _g).error), "function scan: bad values refused ('%s')" % sen.feedback("free", _g).error)
	view.values.function = {"key": IrisGimbalSen.Function.RELEASE, "value": {}}
	await drive(sen, view, 0.1)
	check(_g.mode == CameraGimbal.Mode.OFF, "function release")
	_g.release()


static func _mean(a: Array) -> float:
	if a.is_empty():
		return 0.0
	var s := 0.0
	for v in a:
		s += v
	return s / a.size()
