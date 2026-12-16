class_name IrisGimbalSen
extends RefCounted
## Sen side of the gimbals (IrisGimbal): the host publishes iris.GimbalView objects (project/types/stl/iris/gimbal.stl)
## and Iris moves a gimbal for each of them. Every frame, before the gimbal steps, update() reads the view object:
## - profile and configuration: the mechanics, servo and tracker: the profile (empty: IrisGimbal's default) with the
##   configuration's values over it (null: the profile's), applied when either changes;
## - function: what the gimbal does (angles, azimuthElevation, lookAt, track, lockPoint, rates, stow, lookAtGround,
##   scan, release), applied when it changes, and retried while it cannot be done (an entity not there yet, no terrain
##   on the line of sight);
## - joystick: while out of the centre the gimbal slews at the deflection times the top rates, over the function;
##   back in the centre the function applies again.
## feedback() gives what the gimbal does for the view's iris.ViewFeedback (IrisViewFeedback). The gimbal module itself
## knows nothing of Sen: everything goes through Gimbal's methods.

## GimbalConfiguration field -> GimbalProfile property.
const CONFIG_FIELDS := {
	"panContinuous": "pan_continuous", "panMinDeg": "pan_min_deg", "panMaxDeg": "pan_max_deg",
	"tiltMinDeg": "tilt_min_deg", "tiltMaxDeg": "tilt_max_deg", "panRateMaxDegS": "pan_rate_max_deg_s",
	"tiltRateMaxDegS": "tilt_rate_max_deg_s", "accelerationDegS2": "acceleration_deg_s2",
	"bandwidthHz": "bandwidth_hz", "stabilized": "stabilized", "derotate": "derotate", "jitterUrad": "jitter_urad",
	"vibrationUrad": "vibration_urad", "trackNoiseUrad": "track_noise_urad", "trackLatencyS": "track_latency_s",
	"trackLead": "track_lead", "coastS": "coast_s", "onTargetDeg": "on_target_deg", "stowPanDeg": "stow_pan_deg",
	"stowTiltDeg": "stow_tilt_deg",
}
## GimbalFunction keys (the variant's order in gimbal.stl)
enum Function { ANGLES, AZIMUTH_ELEVATION, LOOK_AT, TRACK, LOCK_POINT, RATES, STOW, LOOK_AT_GROUND, SCAN, RELEASE }
## Joystick dead zone (each axis, of -1..1)
const DEAD_ZONE := 0.02
## How often a function that cannot be done is tried again (s)
const RETRY_PERIOD := 0.25

var _glue: WeakRef # IrisGimbal
var _states := {} # view name -> _State


class _State:
	var function: Variant = null # the function last applied (a {key, value} Dictionary)
	var configuration: Variant = false # the configuration last applied (false: none yet)
	var profile := "" # the profile last applied
	var steering := false # the joystick is out of the centre
	var error := ""
	var retry_wait := 0.0


func _init(glue: IrisGimbal) -> void:
	_glue = weakref(glue)


## Forgets the views that are gone.
func prune(names: Dictionary) -> void:
	for view_name in _states.keys():
		if not names.has(view_name):
			_states.erase(view_name)


## Applies the view object's configuration, function and joystick to its gimbal `g`. Called by IrisGimbal once the
## view placed its camera this frame, before the gimbal steps.
func update(view_name: String, obj: Object, g: RefCounted, delta: float) -> void:
	var glue: IrisGimbal = _glue.get_ref()
	if glue == null:
		return
	var st: _State = _states.get(view_name)
	if st == null:
		st = _State.new()
		_states[view_name] = st
	# Profile and configuration
	var config: Variant = IrisEoSen._value(obj, &"configuration")
	var profile_name := str(IrisEoSen._value(obj, &"profile", ""))
	if not _same(config, st.configuration) or profile_name != st.profile:
		st.configuration = config.duplicate(true) if config is Dictionary else config
		st.profile = profile_name
		var p := glue.load_profile(profile_name if not profile_name.is_empty() else glue.default_profile)
		if p == null:
			if not profile_name.is_empty():
				push_warning("IrisGimbalSen: %s: no profile '%s'" % [view_name, profile_name])
			p = glue.load_profile(glue.default_profile)
		if p == null:
			p = g.get(&"profile")
		if config is Dictionary:
			for field in CONFIG_FIELDS:
				if config.has(field):
					var current: Variant = p.get(CONFIG_FIELDS[field])
					p.set(CONFIG_FIELDS[field], bool(config[field]) if current is bool else float(config[field]))
		g.call(&"set_profile", p)
	# Joystick
	var stick: Dictionary = IrisEoSen._value(obj, &"joystick", {})
	var x := clampf(float(stick.get("x", 0.0)), -1.0, 1.0)
	var y := clampf(float(stick.get("y", 0.0)), -1.0, 1.0)
	if absf(x) > DEAD_ZONE or absf(y) > DEAD_ZONE:
		var profile: RefCounted = g.get(&"profile")
		g.call(&"set_rates", x * float(profile.get(&"pan_rate_max_deg_s")), y * float(profile.get(&"tilt_rate_max_deg_s")))
		st.steering = true
		st.error = ""
		return
	# Function: when it changes, when the joystick lets go, and again while it cannot be done
	var function: Variant = IrisEoSen._value(obj, &"function", {})
	var changed := not _same(function, st.function)
	st.retry_wait -= delta
	if changed or st.steering or (not st.error.is_empty() and st.retry_wait <= 0.0):
		st.steering = false
		st.function = function.duplicate(true) if function is Dictionary else function
		st.error = run(g, function)
		st.retry_wait = RETRY_PERIOD


## Runs a GimbalFunction ({key, value}) on the gimbal. Returns an error ("" = done).
static func run(g: RefCounted, function: Variant) -> String:
	var key := Function.ANGLES
	var v := {}
	if function is Dictionary:
		key = int(function.get("key", Function.ANGLES)) as Function
		v = _dict(function.get("value"))
	match key:
		Function.ANGLES:
			g.call(&"set_angles", _finite(v.get("pan", 0.0)), _finite(v.get("tilt", 0.0)))
		Function.AZIMUTH_ELEVATION:
			g.call(&"set_az_el", _finite(v.get("azimuth", 0.0)), clampf(_finite(v.get("elevation", 0.0)), -90.0, 90.0))
		Function.LOOK_AT:
			var p := _dict(v.get("position"))
			var lat := _finite(p.get("lat", 0.0))
			var lon := _finite(p.get("lon", 0.0))
			if absf(lat) > 90.0 or absf(lon) > 360.0:
				return "latitude must be within -90..90 and longitude within -180..180 (degrees)"
			g.call(&"look_at", lat, lon, _finite(p.get("alt", 0.0)))
		Function.TRACK:
			var target := str(v.get("entity", ""))
			if str(g.get(&"target_name")) == target and int(g.get(&"mode")) == 6: # CameraGimbal.Mode.TRACK
				return ""
			return str(g.call(&"track", target))
		Function.LOCK_POINT:
			return str(g.call(&"lock_point"))
		Function.RATES:
			g.call(&"set_rates", _finite(v.get("pan", 0.0)), _finite(v.get("tilt", 0.0)))
		Function.STOW:
			g.call(&"stow")
		Function.LOOK_AT_GROUND:
			var lat := _finite(v.get("lat", 0.0))
			var lon := _finite(v.get("lon", 0.0))
			if absf(lat) > 90.0 or absf(lon) > 360.0:
				return "latitude must be within -90..90 and longitude within -180..180 (degrees)"
			g.call(&"look_at_ground", lat, lon)
		Function.SCAN:
			return str(g.call(&"scan", _finite(v.get("centerAzimuth", 0.0)), _finite(v.get("width", 0.0)),
					_finite(v.get("elevation", 0.0)), int(v.get("bars", 1)), _finite(v.get("barSpacing", 0.0)),
					_finite(v.get("rate", 0.0))))
		Function.RELEASE:
			g.call(&"release")
		_:
			return "unknown function %d" % key
	return ""


## iris.GimbalFeedback of a view's gimbal (a Dictionary for ViewFeedback.gimbal).
func feedback(view_name: String, g: RefCounted) -> Dictionary:
	var st: _State = _states.get(view_name)
	var s: Dictionary = g.call(&"get_status")
	var p: RefCounted = g.get(&"profile")
	var config := {}
	for field in CONFIG_FIELDS:
		var value: Variant = p.get(CONFIG_FIELDS[field])
		config[field] = bool(value) if value is bool else float(value)
	var glue: IrisGimbal = _glue.get_ref()
	return {
		"profile": str(p.get(&"name")),
		"availableProfiles": Array(glue.available_profiles()) if glue != null else [],
		"configuration": config,
		"target": str(g.get(&"target_name")),
		"error": st.error if st != null else "",
		"status": {
			"mode": int(s.mode), "trackState": int(s.track_state),
			# Within the ranges of gimbal.stl's quantities (Sen reports a value out of its range as an error)
			"panDeg": wrapf(float(s.pan), -180.0, 180.0), "tiltDeg": clampf(float(s.tilt), -180.0, 180.0),
			"panRateDegS": float(s.pan_rate), "tiltRateDegS": float(s.tilt_rate),
			"azimuthDeg": wrapf(float(s.azimuth), -180.0, 180.0), "elevationDeg": clampf(float(s.elevation), -90.0, 90.0),
			"errorDeg": clampf(float(s.error_deg), 0.0, 180.0), "onTarget": bool(s.on_target), "atLimit": bool(s.at_limit),
			"point": {"lat": clampf(float(s.lat), -90.0, 90.0), "lon": wrapf(float(s.lon), -180.0, 180.0),
					"alt": float(s.alt)} if bool(s.point_valid) else null,
			"slantRangeM": maxf(float(s.range), 0.0),
		},
	}


static func _dict(v: Variant) -> Dictionary:
	if v is SenStruct:
		return SenStruct._as_dict(v)
	return v if v is Dictionary else {}


static func _finite(v: Variant) -> float:
	var f := float(v)
	return 0.0 if is_nan(f) or is_inf(f) else f


static func _same(a: Variant, b: Variant) -> bool:
	if a is Dictionary and b is Dictionary:
		if a.size() != b.size():
			return false
		for k in a:
			if not b.has(k) or not _same(a[k], b[k]):
				return false
		return true
	if (a is float or a is int) and (b is float or b is int):
		return is_equal_approx(float(a), float(b))
	if typeof(a) != typeof(b):
		return false
	return a == b
