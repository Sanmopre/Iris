class_name CameraGimbal
extends RefCounted
## A pan / tilt gimbal that points a georeferenced camera (GeoCamera or GeoViewCamera of cesium_godot): it looks at a
## geodetic point, a node (an entity), a direction, or sweeps a sector, moving like a real turret: slew rates and
## acceleration limited motors, a position loop of finite bandwidth, angle limits (or a continuous pan), inertial
## stabilisation, image derotation, line-of-sight jitter, and a tracker with latency, noise, lead and coasting.
##
## Frames. The camera's reference frame F is its anchor's (GeoViewCamera attached to a node) or the local level frame
## at the camera (east, up, south: geodetic GeoViewCamera, GeoCamera). The mount M = F * mount_angles (heading,
## pitch, roll in degrees, as GeoViewCamera's): where the turret is installed and which way its zero points. Pan turns
## about the mount's up axis (positive right), tilt about its right axis (positive up). The owner sets mount_angles
## before every step() (in Iris: the view's own angles) and leaves the camera's angles to the gimbal while it is on.
##
## Step it once per frame after the camera's anchor was placed and before the camera is (cesium_godot's GeoViews
## placement step: the PLACERS group); step() writes the camera's angles (GeoCamera: set_view()). Mode OFF writes
## nothing: the camera is the owner's again.
##
## Everything persistent is kept in ECEF (directions and points), so the floating origin moving and the engine frame
## turning with it change nothing.

## Same order as iris.GimbalMode.
enum Mode { OFF, STOW, ANGLES, AZ_EL, RATE, POINT, TRACK, SCAN }
## Same order as iris.GimbalTrackState.
enum TrackState { NONE, ACQUIRING, TRACKING, COASTING, LOST, LIMITS }

const MODE_NAMES := ["off", "stow", "angles", "azimuthElevation", "rate", "point", "track", "scan"]
const TRACK_NAMES := ["none", "acquiring", "tracking", "coasting", "lost", "limits"]
## Servo integration step (s): longer frames are split.
const MAX_STEP := 1.0 / 240.0
## Terrain queries (line-of-sight point, occlusion of the target): seconds between them.
const QUERY_PERIOD := 0.1
## Ground height under a lookAtGround point: seconds between queries (finer tiles load while looking at it).
const GROUND_PERIOD := 0.5
## Longest line of sight searched for terrain (m).
const RAY_RANGE := 200000.0
## Target positions kept for the tracker's latency (s).
const HISTORY_S := 2.0
## Feedforward filter (s): the demand's rate, smoothed.
const FF_TAU := 0.08
## Tracker: the target's motion relative to the camera is measured over this window (s) of its delayed positions.
const TRACK_RATE_WINDOW := 0.15

signal mode_changed(mode: int)

var profile := GimbalProfile.new()
var mode := Mode.OFF
var track_state := TrackState.NONE
## Name of the tracked target (TRACK), as given to track().
var target_name := ""
## Resolves a target name to a Node3D, or null while there is none (not placed, gone): Callable(name: String).
var target_resolver := Callable()
## Mount installation angles (degrees: heading, pitch, roll) in the camera's reference frame. Set before every step().
var mount_angles := Vector3.ZERO
## Tilesets for the terrain queries (Cesium3DTileset with build_ray_data or create_physics_meshes). Empty: the camera's.
var tilesets: Array = []

## Servo state: angles relative to the mount (degrees) and line-of-sight rates (degrees per second).
var pan := 0.0
var tilt := 0.0
var pan_rate := 0.0
var tilt_rate := 0.0
var at_limit := false
## Angle between the line of sight and the demand (degrees).
var error_deg := 0.0

var _camera: WeakRef
var _rng := RandomNumberGenerator.new()
var _time := 0.0
var _engaged := false

# Frame of this step
var _georef: Node
var _pos := Vector3.ZERO # camera, engine frame
var _ref := Basis.IDENTITY # F
var _mount := Basis.IDENTITY # M
var _east := Vector3.RIGHT
var _north := Vector3.FORWARD
var _up := Vector3.UP
var _to_ecef := Basis.IDENTITY
var _to_engine := Basis.IDENTITY
var _origin := PackedFloat64Array([0.0, 0.0, 0.0])
var _anchored := false

# Demand
var _hold_body := Vector2.ZERO # ANGLES (pan, tilt), RATE unstabilised
var _hold_az_el := Vector2.ZERO # AZ_EL, RATE stabilised (degrees)
var _rates := Vector2.ZERO # RATE
var _point := PackedFloat64Array() # POINT: ECEF
var _point_ground := false
var _point_lat_lon := Vector2.ZERO
var _ground_wait := 0.0
var _ground_found := false
var _scan := {}
var _ff := Vector2.ZERO
var _prev_world := false
var _prev_body := Vector2.ZERO
var _prev_dir_ecef := Vector3.ZERO
var _prev_valid := false
var _los_ecef := Vector3.ZERO
var _los_valid := false
var _written := Vector2(INF, INF) # GeoCamera: the heading / pitch written last

# Tracker
var _target_id := 0
var _resolve_wait := 0.0
var _history: Array = [] # [time, Vector3: the target relative to the camera, ECEF axes, metres]
var _has_est := false
var _rel := Vector3.ZERO # estimate: the target relative to the camera (ECEF axes, m)
var _rel_v := Vector3.ZERO # its rate (m/s)
var _est := PackedFloat64Array() # the estimate's ECEF position (status)
var _last_seen := -INF
var _occluded := false
var _noise := Vector2.ZERO
var _jitter := Vector2.ZERO

# Status
var _query_wait := 0.0
var _point_info := {"valid": false}


func _init(camera: Camera3D = null, gimbal_profile: GimbalProfile = null) -> void:
	_rng.randomize()
	if camera != null:
		set_camera(camera)
	if gimbal_profile != null:
		set_profile(gimbal_profile)


func set_camera(camera: Camera3D) -> void:
	_camera = weakref(camera) if camera != null else null
	_engaged = false


func get_camera() -> Camera3D:
	var c = _camera.get_ref() if _camera != null else null
	return c as Camera3D if c != null and is_instance_valid(c) else null


## Uses a copy of the profile (its configuration can then be changed alone).
func set_profile(p: GimbalProfile) -> void:
	profile = p.duplicate_profile()
	_clamp_state()


# ---------------------------------------------------------------------------------------------------- commands

## Gimbal off: the camera is its owner's again.
func release() -> void:
	_set_mode(Mode.OFF)


func stow() -> void:
	_set_mode(Mode.STOW)


## Holds pan and tilt relative to the mount (degrees).
func set_angles(pan_deg: float, tilt_deg: float) -> void:
	_hold_body = Vector2(pan_deg, tilt_deg)
	_set_mode(Mode.ANGLES)


## Holds a direction in space: azimuth from true north, elevation from the local horizon (degrees).
func set_az_el(azimuth_deg: float, elevation_deg: float) -> void:
	_hold_az_el = Vector2(fposmod(azimuth_deg, 360.0), clampf(elevation_deg, -90.0, 90.0))
	_set_mode(Mode.AZ_EL)


## Slews at these rates (degrees per second, clamped to the profile's); 0, 0 holds the line of sight.
func set_rates(pan_rate_deg_s: float, tilt_rate_deg_s: float) -> void:
	var start := mode != Mode.RATE
	_rates = Vector2(clampf(pan_rate_deg_s, -profile.pan_rate_max_deg_s, profile.pan_rate_max_deg_s),
			clampf(tilt_rate_deg_s, -profile.tilt_rate_max_deg_s, profile.tilt_rate_max_deg_s))
	if start:
		# From where the line of sight is now
		_engage()
		_hold_body = Vector2(pan, tilt)
		_hold_az_el = _los_az_el()
		_set_mode(Mode.RATE)


## Looks at a geodetic point: latitude, longitude (degrees), height above the WGS84 ellipsoid (m).
func look_at(lat: float, lon: float, alt: float) -> void:
	_point = _lla_to_ecef(lat, lon, alt)
	_point_ground = false
	_set_mode(Mode.POINT)


## Looks at the ground at latitude, longitude: the terrain height there from the tiles (queried again as finer tiles
## load). Until a tile is found under it, the point is on the ellipsoid.
func look_at_ground(lat: float, lon: float) -> void:
	_point_lat_lon = Vector2(lat, lon)
	_point_ground = true
	_ground_found = false
	_ground_wait = 0.0
	_point = _lla_to_ecef(lat, lon, 0.0)
	_set_mode(Mode.POINT)
	_update_ground(0.0, true)


## Looks at the ECEF point (metres) and holds it.
func look_at_ecef(ecef: PackedFloat64Array) -> void:
	_point = ecef.duplicate()
	_point_ground = false
	_set_mode(Mode.POINT)


## Follows the target target_resolver gives for this name. Returns an error ("" = tracking).
func track(name: String) -> String:
	if name.is_empty():
		return "no target given"
	var node := _resolve(name)
	if node == null:
		return "no target named '%s'" % name
	target_name = name
	_target_id = node.get_instance_id()
	_reset_tracker()
	_set_mode(Mode.TRACK)
	return ""


## Follows this node (target_name is its name; it is resolved again by target_resolver if it is freed).
func track_node(node: Node3D) -> void:
	target_name = str(node.name)
	_target_id = node.get_instance_id()
	_reset_tracker()
	_set_mode(Mode.TRACK)


## Holds the point of the terrain on the line of sight (geo-lock). Returns an error ("" = locked).
func lock_point() -> String:
	if not _frame():
		return "the camera is not placed"
	var d := _los_dir()
	var hit := _raycast(_pos + d * 0.5, _pos + d * RAY_RANGE)
	if hit.is_empty():
		return "no terrain on the line of sight"
	look_at_ecef(_engine_to_ecef(hit.position))
	return ""


## Sector scan: azimuth sweeps `width` degrees around `center_az` (true north) at `rate` degrees per second, in `bars`
## bars of elevation `spacing` degrees apart, centred on `elevation`.
func scan(center_az: float, width: float, elevation: float, bars: int, spacing: float, rate: float) -> String:
	if width < 0.0 or bars < 1 or rate <= 0.0:
		return "scan needs width >= 0, bars >= 1, rate > 0"
	_scan = {
		center = fposmod(center_az, 360.0), width = minf(width, 360.0), elevation = elevation, bars = bars,
		spacing = spacing, rate = minf(rate, profile.pan_rate_max_deg_s), offset = -minf(width, 360.0) * 0.5,
		dir = 1.0, bar = 0, bar_dir = 1,
	}
	_set_mode(Mode.SCAN)
	return ""


func _set_mode(m: Mode) -> void:
	if m != Mode.OFF:
		_engage()
	else:
		_engaged = false
	if m != Mode.TRACK:
		target_name = ""
		_target_id = 0
		track_state = TrackState.NONE
	_prev_valid = false
	_ff = Vector2.ZERO
	error_deg = 180.0 # not on target before a step has measured it
	if m != mode:
		mode = m
		mode_changed.emit(m)


## Takes over the camera from where it looks now.
func _engage() -> void:
	if _engaged:
		return
	var cam := get_camera()
	if cam == null or not _frame():
		return
	_engaged = true
	var d := -cam.global_transform.basis.z.normalized()
	var a := _body(d)
	pan = a.x
	tilt = a.y
	pan_rate = 0.0
	tilt_rate = 0.0
	_clamp_state()
	_los_ecef = _to_ecef * _los_dir()
	_los_valid = true
	_written = Vector2(INF, INF)


# ---------------------------------------------------------------------------------------------------- step

## Moves the gimbal by `delta` seconds and points the camera. Call once per frame (see the class description).
func step(delta: float) -> void:
	if mode == Mode.OFF or delta <= 0.0:
		return
	var cam := get_camera()
	if cam == null or not _frame():
		return
	_time += delta
	if not _engaged:
		_engage()
	_check_manual(cam)
	# Stabilisation: the line of sight held in space while the mount moved (as fast as the motors allow); a body-
	# referenced demand cages the gimbal to the mount
	var world_demand := mode in [Mode.AZ_EL, Mode.POINT, Mode.TRACK, Mode.SCAN] \
			or (mode == Mode.RATE and profile.stabilized)
	if profile.stabilized and world_demand and _los_valid:
		var held := _body(_to_engine * _los_ecef)
		pan += clampf(_wrap_pan(held.x - pan), -profile.pan_rate_max_deg_s * delta, profile.pan_rate_max_deg_s * delta)
		tilt += clampf(held.y - tilt, -profile.tilt_rate_max_deg_s * delta, profile.tilt_rate_max_deg_s * delta)
		_clamp_state()
	# Demand
	var demand_dir := Vector3.ZERO # world demand (engine frame), or
	var demand_body := Vector2.ZERO # body demand
	match mode:
		Mode.STOW:
			demand_body = Vector2(profile.stow_pan_deg, profile.stow_tilt_deg)
		Mode.ANGLES:
			demand_body = _hold_body
		Mode.AZ_EL:
			demand_dir = _dir_az_el(_hold_az_el)
		Mode.RATE:
			if profile.stabilized:
				_hold_az_el = Vector2(fposmod(_hold_az_el.x + _rates.x * delta, 360.0),
						clampf(_hold_az_el.y + _rates.y * delta, -90.0, 90.0))
				demand_dir = _dir_az_el(_hold_az_el)
			else:
				_hold_body += _rates * delta
				_hold_body = Vector2(_limit_pan(_hold_body.x, pan), clampf(_hold_body.y, profile.tilt_min_deg,
						profile.tilt_max_deg))
				demand_body = _hold_body
		Mode.POINT:
			_update_ground(delta, false)
			demand_dir = _ecef_to_engine(_point) - _pos
		Mode.TRACK:
			demand_dir = _track_step(delta)
		Mode.SCAN:
			demand_dir = _scan_step(delta)
	var dem: Vector2
	if world_demand:
		if demand_dir.length_squared() < 1e-12:
			demand_dir = _los_dir()
		demand_dir = demand_dir.normalized()
		dem = _body(demand_dir)
	else:
		dem = demand_body
		demand_dir = _dir_body(dem)
	# Feedforward: how fast the demand moves in space, seen from the mount now (the mount's own motion is
	# stabilisation's, or an error the position loop corrects)
	if _prev_valid:
		var prev := _body(_to_engine * _prev_dir_ecef) if _prev_world else _prev_body
		# (always the short way round, also with a limited pan: straight behind is 180 or -180, whichever the rounding gives)
		var ff := Vector2(wrapf(dem.x - prev.x, -180.0, 180.0), dem.y - prev.y) / delta
		var k := 1.0 - exp(-delta / FF_TAU)
		_ff = _ff.lerp(ff, k)
		_ff.x = clampf(_ff.x, -profile.pan_rate_max_deg_s, profile.pan_rate_max_deg_s)
		_ff.y = clampf(_ff.y, -profile.tilt_rate_max_deg_s, profile.tilt_rate_max_deg_s)
	_prev_valid = true
	_prev_world = world_demand
	_prev_body = dem
	_prev_dir_ecef = _to_ecef * demand_dir
	# Limits
	var target := Vector2(_limit_pan(dem.x, pan), clampf(dem.y, profile.tilt_min_deg, profile.tilt_max_deg))
	at_limit = absf(_wrap_pan(target.x - dem.x)) > 1e-3 or absf(target.y - dem.y) > 1e-3
	# Servo
	var n := maxi(1, ceili(delta / MAX_STEP))
	var h := delta / n
	for i in n:
		var e_pan := _wrap_pan(target.x - pan) if profile.pan_continuous else target.x - pan
		pan_rate = _servo(e_pan, pan_rate, _ff.x, profile.pan_rate_max_deg_s, h)
		tilt_rate = _servo(target.y - tilt, tilt_rate, _ff.y, profile.tilt_rate_max_deg_s, h)
		pan += pan_rate * h
		tilt += tilt_rate * h
		_clamp_state()
	var los := _los_dir()
	_los_ecef = _to_ecef * los
	_los_valid = true
	error_deg = rad_to_deg(los.angle_to(demand_dir))
	if mode == Mode.TRACK:
		_update_track_state()
	_write(cam, los, delta)
	_query_wait -= delta
	if _query_wait <= 0.0:
		_query_wait = QUERY_PERIOD
		_update_point(los)


## One axis of the position loop: the rate it commands (feedforward plus a proportional term, never faster than it
## can brake to a stop on the demand), reached as fast as the acceleration allows.
func _servo(err: float, rate: float, ff: float, rate_max: float, h: float) -> float:
	var a := maxf(profile.acceleration_deg_s2, 1e-3)
	var k := TAU * maxf(profile.bandwidth_hz, 0.01)
	var fb := signf(err) * minf(k * absf(err), sqrt(2.0 * a * absf(err)))
	var want := clampf(ff + fb, -rate_max, rate_max)
	return rate + clampf(want - rate, -a * h, a * h)


func _clamp_state() -> void:
	if profile.pan_continuous:
		pan = wrapf(pan, -180.0, 180.0)
	else:
		if pan < profile.pan_min_deg or pan > profile.pan_max_deg:
			pan = clampf(pan, profile.pan_min_deg, profile.pan_max_deg)
			pan_rate = 0.0
	if tilt < profile.tilt_min_deg or tilt > profile.tilt_max_deg:
		tilt = clampf(tilt, profile.tilt_min_deg, profile.tilt_max_deg)
		tilt_rate = 0.0


## A pan demand within the limits: of its equivalents (+-360), the reachable one nearest to `from`.
func _limit_pan(p: float, from: float) -> float:
	if profile.pan_continuous:
		return wrapf(p, -180.0, 180.0)
	var best := clampf(p, profile.pan_min_deg, profile.pan_max_deg)
	var best_cost := INF
	for k in [-360.0, 0.0, 360.0]:
		var c: float = p + k
		var clamped := clampf(c, profile.pan_min_deg, profile.pan_max_deg)
		# Reachable first (no clamping), then the nearest
		var cost := absf(clamped - c) * 1000.0 + absf(clamped - from)
		if cost < best_cost:
			best_cost = cost
			best = clamped
	return best


func _wrap_pan(d: float) -> float:
	return wrapf(d, -180.0, 180.0) if profile.pan_continuous else d


## GeoCamera: a user's mouse look takes over (the gimbal then holds where they looked).
func _check_manual(cam: Camera3D) -> void:
	if not cam is GeoCamera or _written.x == INF:
		return
	if absf(wrapf(cam.heading - _written.x, -180.0, 180.0)) > 0.01 or absf(cam.pitch - _written.y) > 0.01:
		var d := _dir_az_el(Vector2(cam.heading, cam.pitch))
		var a := _body(d)
		pan = a.x
		tilt = a.y
		pan_rate = 0.0
		tilt_rate = 0.0
		_los_ecef = _to_ecef * d
		set_az_el(cam.heading, cam.pitch)


# ---------------------------------------------------------------------------------------------------- output

func _write(cam: Camera3D, los: Vector3, delta: float) -> void:
	# Jitter: what the stabilisation leaves (and the mount's vibration when it is not stabilised)
	var sigma := (profile.jitter_urad if profile.stabilized or not _anchored else profile.vibration_urad) * 1e-6
	_jitter = _filtered_noise(_jitter, sigma, 0.03, delta)
	var right := los.cross(_up)
	right = right.normalized() if right.length_squared() > 1e-10 else (_mount.x)
	var up := right.cross(los).normalized()
	var d := (los + right * _jitter.x + up * _jitter.y).normalized()
	if cam is GeoCamera:
		var az := rad_to_deg(atan2(d.dot(_east), d.dot(_north)))
		var el := rad_to_deg(asin(clampf(d.dot(_up), -1.0, 1.0)))
		cam.set_view(az, el)
		_written = Vector2(cam.heading, cam.pitch)
		return
	var b: Basis
	if profile.derotate:
		b = Basis(right, up, -d)
	else:
		b = _mount * _gimbal_basis(pan, tilt)
		b = Basis(Quaternion(los, d)) * b
	var e := (_ref.transposed() * b).orthonormalized().get_euler(EULER_ORDER_YXZ)
	cam.set(&"heading", -rad_to_deg(e.y))
	cam.set(&"pitch", rad_to_deg(e.x))
	cam.set(&"roll", -rad_to_deg(e.z))


static func _gimbal_basis(p: float, t: float) -> Basis:
	return Basis(Vector3.UP, deg_to_rad(-p)) * Basis(Vector3.RIGHT, deg_to_rad(t))


static func _angles_basis(a: Vector3) -> Basis:
	return Basis(Vector3.UP, deg_to_rad(-a.x)) * Basis(Vector3.RIGHT, deg_to_rad(a.y)) \
			* Basis(Vector3.FORWARD, deg_to_rad(a.z))


func _filtered_noise(state: Vector2, sigma: float, tau: float, delta: float) -> Vector2:
	if sigma <= 0.0:
		return Vector2.ZERO
	var a := exp(-delta / tau)
	var s := sqrt(1.0 - a * a) * sigma
	return state * a + Vector2(_rng.randfn(0.0, s), _rng.randfn(0.0, s))


# ---------------------------------------------------------------------------------------------------- frames

## The camera's frame for this step. False when the camera cannot be placed (no georeference).
func _frame() -> bool:
	var cam := get_camera()
	if cam == null or not cam.is_inside_tree():
		return false
	_georef = cam.get(&"georeference")
	if _georef == null or not is_instance_valid(_georef) or not _georef.is_inside_tree():
		return false
	_to_ecef = _georef.get_tx_engine_to_ecef().basis
	_to_engine = _georef.get_tx_ecef_to_engine().basis
	_origin = PackedFloat64Array([_georef.get_ecef_x(), _georef.get_ecef_y(), _georef.get_ecef_z()])
	var lat := deg_to_rad(float(cam.get(&"latitude")))
	var lon := deg_to_rad(float(cam.get(&"longitude")))
	_east = (_to_engine * Vector3(-sin(lon), cos(lon), 0.0)).normalized()
	_north = (_to_engine * Vector3(-sin(lat) * cos(lon), -sin(lat) * sin(lon), cos(lat))).normalized()
	_up = (_to_engine * Vector3(cos(lat) * cos(lon), cos(lat) * sin(lon), sin(lat))).normalized()
	var level := Basis(_east, _up, -_north)
	_anchored = false
	if cam is GeoCamera:
		_pos = Vector3.ZERO # the GeoCamera stays at the engine origin
		_ref = level
	else:
		var anchor = cam.get(&"anchor")
		if anchor is Node3D and is_instance_valid(anchor) and anchor.is_inside_tree():
			var a: Transform3D = anchor.global_transform.orthonormalized()
			var o: Vector3 = cam.get(&"anchor_offset")
			_pos = a.origin + a.basis * Vector3(o.x, o.y, -o.z)
			_ref = a.basis
			_anchored = true
		else:
			_pos = _ecef_to_engine(_lla_to_ecef(float(cam.get(&"latitude")), float(cam.get(&"longitude")),
					float(cam.get(&"height"))))
			_ref = level
	_mount = _ref * _angles_basis(mount_angles)
	return true


## Pan, tilt (degrees) of a direction (engine frame) seen from the mount.
func _body(d: Vector3) -> Vector2:
	var m := _mount.transposed() * d.normalized()
	return Vector2(rad_to_deg(atan2(m.x, -m.z)), rad_to_deg(asin(clampf(m.y, -1.0, 1.0))))


## Direction (engine frame) of pan, tilt (degrees) on the mount.
func _dir_body(a: Vector2) -> Vector3:
	return (_mount * _gimbal_basis(a.x, a.y) * Vector3.FORWARD).normalized()


func _los_dir() -> Vector3:
	return _dir_body(Vector2(pan, tilt))


## Direction (engine frame) of azimuth (from true north), elevation (degrees) at the camera.
func _dir_az_el(a: Vector2) -> Vector3:
	var az := deg_to_rad(a.x)
	var el := deg_to_rad(a.y)
	return ((_east * sin(az) + _north * cos(az)) * cos(el) + _up * sin(el)).normalized()


func _los_az_el() -> Vector2:
	var d := _los_dir()
	return Vector2(fposmod(rad_to_deg(atan2(d.dot(_east), d.dot(_north))), 360.0),
			rad_to_deg(asin(clampf(d.dot(_up), -1.0, 1.0))))


func _ecef_to_engine(p: PackedFloat64Array) -> Vector3:
	return _to_engine * Vector3(p[0] - _origin[0], p[1] - _origin[1], p[2] - _origin[2])


func _engine_to_ecef(v: Vector3) -> PackedFloat64Array:
	var d := _to_ecef * v
	return PackedFloat64Array([_origin[0] + d.x, _origin[1] + d.y, _origin[2] + d.z])


static func _lla_to_ecef(lat: float, lon: float, alt: float) -> PackedFloat64Array:
	return CesiumGeoreference.lla_to_ecef(lat, lon, alt)


# ---------------------------------------------------------------------------------------------------- terrain

func _tilesets() -> Array:
	if not tilesets.is_empty():
		return tilesets
	var cam := get_camera()
	var list = cam.get(&"tilesets") if cam != null else null
	return list if list is Array else []


## Nearest terrain hit between two engine points ({} = none): {position, distance}.
func _raycast(from: Vector3, to: Vector3) -> Dictionary:
	var best := {}
	var best_t := INF
	for tileset in _tilesets():
		if tileset == null or not is_instance_valid(tileset) or not tileset.is_inside_tree():
			continue
		var hit := {}
		if tileset.get(&"build_ray_data"):
			hit = tileset.raycast(from, to)
		elif tileset.get(&"create_physics_meshes"):
			hit = _raycast_colliders(tileset, from, to)
		if not hit.is_empty():
			var t: float = (hit.position - from).length()
			if t < best_t:
				best_t = t
				best = {position = hit.position, distance = t}
	return best


func _raycast_colliders(tileset: Node3D, from: Vector3, to: Vector3) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(from, to)
	query.hit_back_faces = true
	var exclude: Array[RID] = []
	for attempt in 8:
		query.exclude = exclude
		var hit := tileset.get_world_3d().direct_space_state.intersect_ray(query)
		if hit.is_empty():
			return {}
		if hit.collider is Node and tileset.is_ancestor_of(hit.collider):
			return hit
		exclude.append(hit.rid)
	return {}


## lookAtGround: the terrain height under the point, again every GROUND_PERIOD.
func _update_ground(delta: float, now: bool) -> void:
	if not _point_ground:
		return
	_ground_wait -= delta
	if not now and _ground_wait > 0.0:
		return
	_ground_wait = GROUND_PERIOD
	if not _frame():
		return
	var top := _ecef_to_engine(_lla_to_ecef(_point_lat_lon.x, _point_lat_lon.y, 9000.0))
	var bottom := _ecef_to_engine(_lla_to_ecef(_point_lat_lon.x, _point_lat_lon.y, -500.0))
	var hit := _raycast(top, bottom)
	if not hit.is_empty():
		_point = _engine_to_ecef(hit.position)
		_ground_found = true


## Where the line of sight meets the terrain, or the tracked target.
func _update_point(los: Vector3) -> void:
	var p := Vector3.ZERO
	var valid := false
	if mode == Mode.TRACK and track_state in [TrackState.TRACKING, TrackState.ACQUIRING] and _has_est:
		p = _ecef_to_engine(_est)
		valid = true
	else:
		var hit := _raycast(_pos + los * 0.5, _pos + los * RAY_RANGE)
		if not hit.is_empty():
			p = hit.position
			valid = true
	if not valid:
		_point_info = {"valid": false}
		return
	var e := _engine_to_ecef(p)
	var lla := CesiumGeoreference.ecef_to_lla(e[0], e[1], e[2])
	_point_info = {"valid": true, "lat": lla[0], "lon": lla[1], "alt": lla[2], "range": (p - _pos).length()}


# ---------------------------------------------------------------------------------------------------- tracker

func _resolve(name: String) -> Node3D:
	if not target_resolver.is_valid():
		return null
	var n = target_resolver.call(name)
	return n as Node3D if n != null and is_instance_valid(n) else null


func _target_node() -> Node3D:
	var n := instance_from_id(_target_id) if _target_id != 0 else null
	if n is Node3D and is_instance_valid(n) and n.is_inside_tree() and not n.is_queued_for_deletion():
		return n
	return null


func _reset_tracker() -> void:
	_history.clear()
	_has_est = false
	_rel = Vector3.ZERO
	_rel_v = Vector3.ZERO
	_est = PackedFloat64Array()
	_last_seen = -INF
	_occluded = false
	_noise = Vector2.ZERO
	_resolve_wait = 0.0
	track_state = TrackState.ACQUIRING


## The aim direction (engine frame) of the tracker this frame. Like an image tracker, it measures where the target is
## relative to the camera (the motion both share cancels): the measurement is `track_latency_s` old, its rate is taken
## over TRACK_RATE_WINDOW of those measurements, and with `track_lead` the aim is put forward by the latency.
func _track_step(delta: float) -> Vector3:
	var node := _target_node()
	if node == null:
		_resolve_wait -= delta
		if _resolve_wait <= 0.0:
			_resolve_wait = 0.25
			node = _resolve(target_name)
			_target_id = node.get_instance_id() if node != null else 0
	var seen := false
	if node != null and node.is_visible_in_tree():
		_history.append([_time, _to_ecef * (node.global_position - _pos)])
		while _history.size() > 2 and _history[0][0] < _time - HISTORY_S:
			_history.pop_front()
		if _query_wait <= 0.0:
			var to := node.global_position
			var dist := (to - _pos).length()
			var hit := _raycast(_pos, to)
			_occluded = not hit.is_empty() and hit.distance < dist - maxf(2.0, dist * 0.01)
		seen = not _occluded
	else:
		_history.clear()
	var latency := maxf(profile.track_latency_s, 0.0)
	if seen:
		var reacquired := not _has_est or _time - _last_seen > maxf(profile.coast_s, 0.5)
		var t_meas := _time - latency
		_rel = _sample(t_meas)
		var t0 := maxf(float(_history[0][0]), t_meas - TRACK_RATE_WINDOW)
		if t_meas - t0 > 0.02:
			_rel_v = (_rel - _sample(t0)) / (t_meas - t0)
		elif reacquired:
			_rel_v = Vector3.ZERO
		_has_est = true
		_last_seen = _time
	elif _has_est:
		if _time - _last_seen <= profile.coast_s:
			_rel += _rel_v * delta # coasting on the predicted motion
		else:
			_rel_v = Vector3.ZERO # lost: holds the last direction
	if not _has_est:
		return _los_dir()
	_est = _add(_engine_to_ecef(_pos), _rel)
	var aim := _rel
	if profile.track_lead and _time - _last_seen <= profile.coast_s:
		aim += _rel_v * latency
	if aim.length_squared() < 1e-6:
		return _los_dir()
	var d := (_to_engine * aim).normalized()
	if seen:
		_noise = _filtered_noise(_noise, profile.track_noise_urad * 1e-6, 0.05, delta)
		var right := d.cross(_up)
		right = right.normalized() if right.length_squared() > 1e-10 else _mount.x
		var up := right.cross(d).normalized()
		d = (d + right * _noise.x + up * _noise.y).normalized()
	return d


func _update_track_state() -> void:
	if not _has_est:
		track_state = TrackState.LOST
	elif _time - _last_seen > 1e-6:
		track_state = TrackState.COASTING if _time - _last_seen <= profile.coast_s else TrackState.LOST
	elif at_limit:
		track_state = TrackState.LIMITS
	elif error_deg <= profile.on_target_deg:
		track_state = TrackState.TRACKING
	elif error_deg > profile.on_target_deg * 3.0 or track_state != TrackState.TRACKING:
		track_state = TrackState.ACQUIRING


## The target's position relative to the camera at time t (interpolated in the history; its ends beyond it).
func _sample(t: float) -> Vector3:
	if _history.is_empty():
		return _rel
	if t <= _history[0][0]:
		return _history[0][1]
	for i in range(_history.size() - 1, -1, -1):
		var a: Array = _history[i]
		if a[0] <= t:
			if i == _history.size() - 1:
				return a[1]
			var b: Array = _history[i + 1]
			var f: float = (t - a[0]) / maxf(b[0] - a[0], 1e-6)
			return (a[1] as Vector3).lerp(b[1], f)
	return _history[0][1]


static func _add(a: PackedFloat64Array, v: Vector3) -> PackedFloat64Array:
	return PackedFloat64Array([a[0] + v.x, a[1] + v.y, a[2] + v.z])


# ---------------------------------------------------------------------------------------------------- scan

func _scan_step(delta: float) -> Vector3:
	var s := _scan
	var half: float = s.width * 0.5
	# The sweep waits for the gimbal at the start of every bar (as a scan pattern generator slaved to the servo)
	if error_deg < maxf(profile.on_target_deg * 5.0, 1.0) or s.width <= 0.0:
		s.offset += s.dir * s.rate * delta
	if s.offset > half or s.offset < -half:
		s.offset = clampf(s.offset, -half, half)
		s.dir = -s.dir
		if s.bars > 1:
			s.bar += s.bar_dir
			if s.bar < 0 or s.bar >= s.bars:
				s.bar_dir = -s.bar_dir
				s.bar += 2 * s.bar_dir
	var el: float = s.elevation + (float(s.bar) - (s.bars - 1) * 0.5) * s.spacing
	return _dir_az_el(Vector2(s.center + s.offset, clampf(el, -90.0, 90.0)))


# ---------------------------------------------------------------------------------------------------- status

## What the gimbal does now: mode, track_state, target, pan / tilt and rates (degrees, degrees per second),
## azimuth / elevation of the line of sight, error_deg, on_target, at_limit, and the point it looks at
## (point_valid, lat, lon, alt, range).
func get_status() -> Dictionary:
	var az_el := _los_az_el() if _frame() else Vector2.ZERO
	return {
		"mode": mode, "mode_name": MODE_NAMES[mode], "track_state": track_state,
		"track_state_name": TRACK_NAMES[track_state], "target": target_name,
		"pan": pan, "tilt": tilt, "pan_rate": pan_rate, "tilt_rate": tilt_rate,
		"azimuth": az_el.x, "elevation": az_el.y, "error_deg": error_deg if mode != Mode.OFF else 0.0,
		"on_target": mode != Mode.OFF and error_deg <= profile.on_target_deg, "at_limit": at_limit,
		"point_valid": bool(_point_info.get("valid", false)), "lat": float(_point_info.get("lat", 0.0)),
		"lon": float(_point_info.get("lon", 0.0)), "alt": float(_point_info.get("alt", 0.0)),
		"range": float(_point_info.get("range", 0.0)),
	}
