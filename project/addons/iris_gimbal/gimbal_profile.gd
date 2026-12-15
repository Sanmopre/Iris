class_name GimbalProfile
extends RefCounted
## A gimbal's mechanics, servo and tracker (a JSON file of profiles/; see turret_15in.json for every key).
## Angles in degrees, rates in degrees per second in the files; the fields here are the same units.

var name := "default"
var description := ""
var path := ""
## Pan (azimuth about the mount's up axis, positive right) limits; continuous: no limits, takes the short way.
var pan_continuous := true
var pan_min_deg := -180.0
var pan_max_deg := 180.0
## Tilt (elevation, positive up) limits.
var tilt_min_deg := -90.0
var tilt_max_deg := 30.0
## Slew rates and acceleration of the motors.
var pan_rate_max_deg_s := 60.0
var tilt_rate_max_deg_s := 60.0
var acceleration_deg_s2 := 120.0
## Position loop bandwidth: how hard the servo closes on a demand once near it.
var bandwidth_hz := 3.0
## Inertial stabilisation: the line of sight holds in space while the mount moves (gyro-stabilised turrets).
## Off: the camera moves with the mount (a fixed PTZ, a simple pan-tilt head).
var stabilized := true
## Image derotation: the horizon stays level (3-axis gimbals, derotating turrets). Off: the image rolls with
## the gimbal's kinematics (2-axis heads on a banking aircraft).
var derotate := true
## Residual line-of-sight jitter, microradians RMS: stabilised and unstabilised (mount vibration, wind).
var jitter_urad := 10.0
var vibration_urad := 150.0
## Tracker: measurement noise (microradians RMS), latency (s), lead (predicts the target's motion over the
## latency and the servo lag), coast time once the target is lost (s), on-target threshold (deg).
var track_noise_urad := 20.0
var track_latency_s := 0.04
var track_lead := true
var coast_s := 3.0
var on_target_deg := 0.2
## Stow position (relative to the mount).
var stow_pan_deg := 0.0
var stow_tilt_deg := -90.0


static func from_file(file: String) -> GimbalProfile:
	var d = JSON.parse_string(FileAccess.get_file_as_string(file))
	if not d is Dictionary:
		push_warning("GimbalProfile: %s is not a JSON object" % file)
		return null
	var p := from_dict(d)
	p.path = file
	if p.name == "default":
		p.name = file.get_file().get_basename()
	return p


static func from_dict(d: Dictionary) -> GimbalProfile:
	var p := GimbalProfile.new()
	for key in d:
		if key in p and key != "path":
			var current = p.get(key)
			if current is bool:
				p.set(key, bool(d[key]))
			elif current is float:
				p.set(key, float(d[key]))
			else:
				p.set(key, str(d[key]))
	return p


func to_dict() -> Dictionary:
	var out := {}
	for prop in get_property_list():
		if prop.usage & PROPERTY_USAGE_SCRIPT_VARIABLE and prop.name != "path":
			out[prop.name] = get(prop.name)
	return out


func duplicate_profile() -> GimbalProfile:
	var p := from_dict(to_dict())
	p.path = path
	return p


## The module's own profiles folder.
static func module_dir() -> String:
	return "res://addons/iris_gimbal/profiles"


## Profiles (.json) of the module's folder and of `extra_dirs`: name -> path, sorted by name. A later folder's
## profile replaces an earlier one of the same name.
static func scan(extra_dirs: PackedStringArray = PackedStringArray()) -> Dictionary:
	var found := {}
	var dirs := PackedStringArray([module_dir()])
	dirs.append_array(extra_dirs)
	for dir in dirs:
		for file in DirAccess.get_files_at(dir):
			if file.get_extension().to_lower() != "json":
				continue
			var p := from_file(dir.path_join(file))
			if p != null:
				found[p.name] = p.path
	var names := found.keys()
	names.sort()
	var out := {}
	for n in names:
		out[n] = found[n]
	return out
