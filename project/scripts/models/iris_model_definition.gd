class_name IrisModelDefinition
extends RefCounted
## One external model: its descriptor (model.yaml) parsed and checked. See README.md, "External models".
##
## Implemented: the general fields, `transform` (placement in the body frame), `articulations`, `effects` (points of Iris'
## built-in effects) and `lights` (its lamps), both used by EntityEffects, and `rotors` (what turns by
## itself: RotorDriver). `vehicle` and `person` are for the behaviour of the entity (BaseEntityManager.class_behaviours), which
## reads them from `raw`. Other blocks (stations, damage, thermal, lods, skins,
## animations) are kept in `raw` and ignored with a warning.

## Descriptor format versions this Iris reads.
const SUPPORTED_VERSION := 1
const AXES := {"+X": Vector3(1, 0, 0), "-X": Vector3(-1, 0, 0), "+Y": Vector3(0, 1, 0), "-Y": Vector3(0, -1, 0),
	"+Z": Vector3(0, 0, 1), "-Z": Vector3(0, 0, -1)}
const MOTIONS := ["rotate", "translate", "scale", "animation"]
const FRAMES := ["parent", "local", "model"]
## Effect kinds of `effects` (models_extensions.md, section 9.2).
const EFFECT_KINDS := ["exhaust", "contrail", "smoke_small", "smoke_large", "fire", "dust", "wheel_spray", "wake", "vortex"]
## What each kind of rotor is unless its entry says otherwise: speed of the blade tips (m/s, which gives the rpm), seconds to
## full speed, weight that a square metre of the disc carries (kg; the wind it makes) and its RPR part.
const ROTOR_KINDS := {
	"main_rotor": {"tip_speed": 215.0, "spin_up": 20.0, "disc_load": 35.0, "part": 1184},
	"tail_rotor": {"tip_speed": 205.0, "spin_up": 20.0, "disc_load": 0.0, "part": 1216},
	"propeller": {"tip_speed": 230.0, "spin_up": 4.0, "disc_load": 90.0, "part": FIRST_PROPELLER},
	"other": {"tip_speed": 30.0, "spin_up": 4.0, "disc_load": 0.0, "part": 0},
}
const FIRST_PROPELLER := 1280 # propellerNumber1; 2 to 4 follow in steps of 32


## One entry of `articulations`: a (part, metric) pair of the Sen data bound to one motion.
class Articulation:
	## ArticulatedPartsTypeEnum32 value.
	var part := 0
	## ArticulatedTypeMetricEnum32 value, always the non-rate metric (the rate metric of the same part, metric + 1,
	## is integrated into this one).
	var metric := 0
	## rotate | translate | scale | animation
	var motion := "rotate"
	## Node or bone names (looked up anywhere in the glTF scene) moved by this entry.
	var targets := PackedStringArray()
	## Animation scrubbed by this entry (motion animation).
	var animation := ""
	## Axis of the motion, unit vector, in `frame`.
	var axis := Vector3.UP
	## parent: the target's parent frame; local: the target's own axes; model: the glTF scene's axes.
	var frame := "parent"
	var scale := 1.0
	var offset := 0.0
	var min_value := -INF
	var max_value := INF
	var default_value := 0.0
	## Seconds of exponential smoothing towards a new value (0: jump).
	var smoothing := 0.0
	## Seconds from `min` to `max` at a steady speed (0: `smoothing` counts). For what a motor moves: landing gear, flaps.
	var travel := 0.0

	## The shown value of a raw Sen value: clamp(raw * scale + offset, min, max).
	func map(raw: float) -> float:
		return clampf(raw * scale + offset, min_value, max_value)

	func describe() -> String:
		var what := animation if motion == "animation" else ",".join(targets)
		return "%s/%s -> %s %s" % [IrisModelDefinition.part_name(part), IrisModelDefinition.metric_name(metric),
			motion, what]


## One entry of `effects`: where one of Iris' built-in effects is placed on the model.
class EffectPoint:
	## exhaust | contrail | smoke_small | smoke_large | fire | dust | wake | vortex
	var kind := ""
	## Node or bone the point follows (looked up anywhere in the glTF scene); empty: `position`.
	var node := ""
	## Position in the model's (glTF) axes and units, when there is no node; or added to the node's.
	var position := Vector3.ZERO
	## Direction of the effect in the model's axes (exhaust: out of the nozzle); zero: the kind's default (exhaust
	## and contrail aft, the others up).
	var direction := Vector3.ZERO
	## Metres along `direction` from the node or position (e.g. from a nozzle bone's joint to the nozzle exit).
	var offset := 0.0
	## Size of the effect, metres (exhaust: nozzle radius; smoke and fire: column width; wake: the waterline beam); 0:
	## the default.
	var size := 0.0

	func describe() -> String:
		return "%s at %s" % [kind, node if not node.is_empty() else str(position)]



## One entry of `lights`: a lamp on the model.
class LightPoint extends EffectPoint:
	## Colour of the lamp; alpha 0: the kind's (AircraftLights.KINDS).
	var color := Color(0, 0, 0, 0)
	## Luminous intensity, cd (a flash: its peak); 0: the kind's.
	var intensity := 0.0


## One entry of `rotors`: a rotor, a propeller or anything else that turns by itself.
class Rotor:
	## main_rotor | tail_rotor | propeller | other
	var kind := "main_rotor"
	## Nodes or bones that turn (looked up anywhere in the glTF scene).
	var targets := PackedStringArray()
	## Axis in the model's axes; it turns counterclockwise for someone whom the axis points at.
	var axis := Vector3.UP
	## A point on the axis, in the model's axes and units; without it (has_pivot false) the origin of the first node or bone.
	var pivot := Vector3.ZERO
	var has_pivot := false
	## The pivot is the middle of what turns.
	var centred := false
	## Full speed, negative: the other way round; 0: from the radius.
	var rpm := 0.0
	## Seconds from standing to full speed (slowing down takes half as long again).
	var spin_up := 20.0
	## RPR part whose rate says how fast it turns (ArticulatedPartsTypeEnum32), 0: none.
	var part := 0
	## Share of the radius that is hub: it stays sharp, what is outside blurs into a disc.
	var hub := 0.13
	var blur := true
	## Weight that a square metre of the disc carries at full thrust, kg; 0: it blows nothing up.
	var disc_load := 0.0

	func describe() -> String:
		return "rotor %s" % ",".join(targets)


var name := ""
## The folder the descriptor's relative paths start from.
var base_dir := ""
var descriptor_path := ""
var description := ""
var author := ""
var license := ""
## Absolute path of the glTF (LOD 0).
var file := ""
var preload_model := false

# transform
var units := 1.0
var uniform_scale := 1.0
## The model's forward and up axes, in glTF axes.
var forward := Vector3(0, 0, 1)
var up := Vector3(0, 1, 0)
## The entity reference point, in the model's axes, metres.
var origin := Vector3.ZERO
## Extra correction, degrees: yaw, pitch, roll.
var rotation_deg := Vector3.ZERO

var articulations: Array[Articulation] = []
var effects: Array[EffectPoint] = []
var lights: Array[LightPoint] = []
var rotors: Array[Rotor] = []
## The descriptor as read (blocks that are not implemented yet stay here).
var raw := {}
## Problems found while parsing; the model is usable while `errors` is empty.
var errors := PackedStringArray()
var warnings := PackedStringArray()


## Parses a descriptor file. `default_name` is the model name when the file sets none.
static func from_file(path: String, default_name: String) -> IrisModelDefinition:
	var definition := IrisModelDefinition.new()
	definition.descriptor_path = path
	definition.base_dir = path.get_base_dir()
	definition.name = default_name
	if not FileAccess.file_exists(path):
		definition.errors.append("%s: no such file" % path)
		return definition
	var values = read_yaml(path)
	if not values is Dictionary:
		definition.errors.append("%s: not a YAML map" % path)
		return definition
	definition.parse(values)
	return definition


## A YAML file as a Dictionary (scalars as text), also from inside an exported game (Sen reads files of the disk only).
static func read_yaml(path: String) -> Variant:
	if not path.begins_with("res://") or FileAccess.file_exists(ProjectSettings.globalize_path(path)):
		return SenLocalObject.read_yaml(ProjectSettings.globalize_path(path))
	var copy := "user://yaml_%d.tmp" % OS.get_process_id()
	var out := FileAccess.open(copy, FileAccess.WRITE)
	if out == null:
		return null
	out.store_string(FileAccess.get_file_as_string(path))
	out.close()
	var values = SenLocalObject.read_yaml(ProjectSettings.globalize_path(copy))
	DirAccess.remove_absolute(copy)
	return values


func is_valid() -> bool:
	return errors.is_empty()


func parse(values: Dictionary) -> void:
	raw = values
	var version := int(_num(values.get("irisModel", SUPPORTED_VERSION), SUPPORTED_VERSION))
	if version > SUPPORTED_VERSION or version < 1:
		_error("irisModel %d is not supported (this Iris reads version %d)" % [version, SUPPORTED_VERSION])
		return
	var own_name := str(values.get("name", "")).strip_edges()
	if not own_name.is_empty():
		name = own_name
	description = str(values.get("description", ""))
	author = str(values.get("author", ""))
	license = str(values.get("license", ""))
	preload_model = _bool(values.get("preload", false))
	var file_name := str(values.get("file", "")).strip_edges()
	if file_name.is_empty():
		_error("no `file` (the glTF)")
	else:
		file = file_name if file_name.is_absolute_path() else base_dir.path_join(file_name).simplify_path()
		var in_project := file.begins_with("res://")
		if not (ResourceLoader.exists(file) if in_project else FileAccess.file_exists(file)):
			_error("file %s does not exist" % file)
		elif not file.get_extension().to_lower() in (["glb", "gltf", "tscn"] if in_project else ["glb", "gltf"]):
			_error("file %s is not glTF (.glb or .gltf)" % file)
	_parse_transform(values.get("transform", {}))
	var list = values.get("articulations", [])
	if list is Array:
		for i in list.size():
			if list[i] is Dictionary:
				_parse_articulation(list[i], i)
			else:
				_error("articulations[%d] is not a map" % i)
	elif list != null:
		_error("articulations is not a list")
	var fx = values.get("effects", [])
	if fx is Array:
		for i in fx.size():
			if fx[i] is Dictionary:
				_parse_effect(fx[i], i)
			else:
				_error("effects[%d] is not a map" % i)
	elif fx != null:
		_error("effects is not a list")
	var lamps = values.get("lights", [])
	if lamps is Array:
		for i in lamps.size():
			if lamps[i] is Dictionary:
				_parse_light(lamps[i], i)
			else:
				_error("lights[%d] is not a map" % i)
	elif lamps != null:
		_error("lights is not a list")
	var turning = values.get("rotors", [])
	if turning is Array:
		for i in turning.size():
			if turning[i] is Dictionary:
				_parse_rotor(turning[i], i)
			else:
				_error("rotors[%d] is not a map" % i)
	elif turning != null:
		_error("rotors is not a list")
	for block in ["stations", "damage", "thermal", "lods", "skins", "animations"]:
		if values.has(block):
			warnings.append("%s: `%s` is not implemented yet: ignored" % [name, block])


## The model's placement under SenEntity.visual: glTF scene -> body frame (-Z forward, +X right, +Y up).
func placement() -> Transform3D:
	var right := forward.cross(up)
	var model_axes := Basis(right, up, forward) # columns: the model's right, up, forward in glTF axes
	var body_axes := Basis(Vector3(1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, -1))
	var to_body := body_axes * model_axes.transposed()
	var extra := Basis.from_euler(Vector3(deg_to_rad(rotation_deg.y), deg_to_rad(rotation_deg.x),
		deg_to_rad(rotation_deg.z)), EULER_ORDER_YXZ)
	var linear := extra * to_body.scaled(Vector3.ONE * (units * uniform_scale))
	# origin is in model metres: in glTF units it is origin / units
	return Transform3D(linear, -(linear * (origin / units)))


## Default axis of a metric, in model (glTF) axes: Azimuth about up, Elevation about right, Rotation about forward;
## X / Y / Z along the body axes (DIS: X forward, Y right, Z down).
func default_axis(metric: int) -> Vector3:
	var right := forward.cross(up)
	match metric:
		5: return forward
		7: return right
		9: return -up
		11: return up
		13: return right
		15: return forward
	return up


static func part_name(value: int) -> String:
	var names: Dictionary = SenRprEnumerationsV20.ArticulatedPartsTypeEnum32
	for key in names:
		if names[key] == value:
			return key
	return str(value)


static func metric_name(value: int) -> String:
	var names: Dictionary = SenRprEnumerationsV20.ArticulatedTypeMetricEnum32
	for key in names:
		if names[key] == value:
			return key
	return str(value)


## An enumerator by name (case and separators ignored: "LeftAileron", "leftAileron", "left_aileron") or number.
static func enum_value(names: Dictionary, value: Variant) -> int:
	var text := str(value).strip_edges()
	if text.is_valid_int():
		return int(text)
	var wanted := text.to_lower().replace("_", "").replace(" ", "")
	for key in names:
		if str(key).to_lower() == wanted:
			return names[key]
	return -1


func _parse_transform(values: Variant) -> void:
	if values == null:
		return
	if not values is Dictionary:
		_error("transform is not a map")
		return
	units = _num(values.get("units", 1.0), 1.0)
	uniform_scale = _num(values.get("scale", 1.0), 1.0)
	if units <= 0.0 or uniform_scale <= 0.0:
		_error("transform: units and scale must be positive")
		units = 1.0
		uniform_scale = 1.0
	var f := str(values.get("forward", "+Z")).strip_edges().to_upper()
	var u := str(values.get("up", "+Y")).strip_edges().to_upper()
	if not AXES.has(f) or not AXES.has(u):
		_error("transform: forward and up are one of +X -X +Y -Y +Z -Z (%s, %s)" % [f, u])
	elif absf(AXES[f].dot(AXES[u])) > 0.5:
		_error("transform: forward (%s) and up (%s) must be perpendicular" % [f, u])
	else:
		forward = AXES[f]
		up = AXES[u]
	origin = _vec3(values.get("origin", null), Vector3.ZERO, "transform.origin")
	rotation_deg = _vec3(values.get("rotation", null), Vector3.ZERO, "transform.rotation")


func _parse_effect(values: Dictionary, index: int) -> void:
	var where := "effects[%d]" % index
	var e := EffectPoint.new()
	e.kind = str(values.get("kind", "")).strip_edges().to_lower()
	if not e.kind in EFFECT_KINDS:
		warnings.append("%s: %s: unknown effect kind '%s' (one of %s): ignored" % [name, where, e.kind,
			", ".join(EFFECT_KINDS)])
		return
	_parse_point(e, values, where)
	e.size = maxf(_num(values.get("size", 0.0), 0.0), 0.0)
	effects.append(e)


func _parse_light(values: Dictionary, index: int) -> void:
	var where := "lights[%d]" % index
	var l := LightPoint.new()
	l.kind = str(values.get("kind", "")).strip_edges().to_lower()
	if not AircraftLights.KINDS.has(l.kind):
		warnings.append("%s: %s: unknown light kind '%s' (one of %s): ignored" % [name, where, l.kind,
			", ".join(AircraftLights.KINDS.keys())])
		return
	_parse_point(l, values, where)
	if values.has("color"):
		var c := _vec3(values.color, Vector3.ONE, where + ".color").clampf(0.0, 1.0)
		l.color = Color(c.x, c.y, c.z)
	l.intensity = maxf(_num(values.get("intensity", 0.0), 0.0), 0.0)
	lights.append(l)


func _parse_rotor(values: Dictionary, index: int) -> void:
	var where := "rotors[%d]" % index
	var r := Rotor.new()
	r.kind = str(values.get("kind", "main_rotor")).strip_edges().to_lower()
	if not ROTOR_KINDS.has(r.kind):
		_error("%s: unknown rotor kind '%s' (one of %s)" % [where, r.kind, ", ".join(ROTOR_KINDS.keys())])
		return
	r.targets = _targets_of(values)
	if r.targets.is_empty():
		_error("%s: no node (node, nodes, bone or bones)" % where)
		return
	var usual: Dictionary = ROTOR_KINDS[r.kind]
	match r.kind:
		"tail_rotor": r.axis = forward.cross(up)
		"propeller": r.axis = forward
		_: r.axis = up
	if values.has("axis"):
		r.axis = _vec3(values["axis"], r.axis, where + ".axis")
		if r.axis.is_zero_approx():
			_error("%s: axis is zero" % where)
			return
		r.axis = r.axis.normalized()
	if str(values.get("pivot", "")).strip_edges().to_lower() == "center":
		r.centred = true
	elif values.has("pivot"):
		r.has_pivot = true
		r.pivot = _vec3(values["pivot"], Vector3.ZERO, where + ".pivot")
	r.rpm = _num(values.get("rpm", 0.0), 0.0)
	r.spin_up = maxf(_num(values.get("spin_up", usual.spin_up), usual.spin_up), 0.0)
	r.disc_load = maxf(_num(values.get("disc_load", usual.disc_load), usual.disc_load), 0.0)
	r.hub = clampf(_num(values.get("hub", r.hub), r.hub), 0.0, 1.0)
	r.blur = _bool(values.get("blur", true))
	if values.has("part"):
		r.part = enum_value(SenRprEnumerationsV20.ArticulatedPartsTypeEnum32, values["part"])
		if r.part < 0:
			_error("%s: unknown part '%s' (an ArticulatedPartsTypeEnum32 name or number)" % [where, values["part"]])
			return
	else:
		r.part = usual.part
		if r.kind == "propeller": # in the order of the list
			var before := rotors.filter(func(other: Rotor) -> bool: return other.kind == "propeller").size()
			r.part = FIRST_PROPELLER + 32 * before if before < 4 else 0
	rotors.append(r)


## `node`, `bone`, `nodes` and `bones` of an entry.
static func _targets_of(values: Dictionary) -> PackedStringArray:
	var out := PackedStringArray()
	for key in ["node", "bone"]:
		if values.has(key):
			out.append(str(values[key]).strip_edges())
	for key in ["nodes", "bones"]:
		if values.get(key) is Array:
			for target in values[key]:
				out.append(str(target).strip_edges())
	return out


## The place and direction of an entry of `effects` or `lights`.
func _parse_point(e: EffectPoint, values: Dictionary, where: String) -> void:
	for key in ["node", "bone"]:
		if values.has(key):
			e.node = str(values[key]).strip_edges()
	e.position = _vec3(values.get("position", null), Vector3.ZERO, where + ".position")
	e.direction = _vec3(values.get("direction", null), Vector3.ZERO, where + ".direction")
	if e.direction != Vector3.ZERO:
		e.direction = e.direction.normalized()
	e.offset = _num(values.get("offset", 0.0), 0.0)


func _parse_articulation(values: Dictionary, index: int) -> void:
	var where := "articulations[%d]" % index
	var a := Articulation.new()
	a.part = enum_value(SenRprEnumerationsV20.ArticulatedPartsTypeEnum32, values.get("part", ""))
	if a.part < 0:
		_error("%s: unknown part '%s' (an ArticulatedPartsTypeEnum32 name or number)" % [where, values.get("part", "")])
		return
	var metric := enum_value(SenRprEnumerationsV20.ArticulatedTypeMetricEnum32, values.get("metric", ""))
	if metric < 1 or metric > 16:
		_error("%s: unknown metric '%s' (an ArticulatedTypeMetricEnum32 name or number)" % [where, values.get("metric", "")])
		return
	a.metric = metric if metric % 2 == 1 else metric - 1
	a.targets = _targets_of(values)
	a.animation = str(values.get("animation", "")).strip_edges()
	var linear := a.metric in [1, 3, 5, 7, 9]
	var motion := str(values.get("motion", "")).strip_edges().to_lower()
	if motion.is_empty():
		motion = "animation" if not a.animation.is_empty() else ("translate" if linear else "rotate")
	if not motion in MOTIONS:
		_error("%s: unknown motion '%s' (%s)" % [where, motion, ", ".join(MOTIONS)])
		return
	a.motion = motion
	if motion == "animation":
		if a.animation.is_empty():
			_error("%s: motion animation needs `animation`" % where)
			return
	elif a.targets.is_empty():
		_error("%s: no node (node, nodes, bone or bones)" % where)
		return
	a.frame = str(values.get("frame", "parent")).strip_edges().to_lower()
	if not a.frame in FRAMES:
		_error("%s: unknown frame '%s' (%s)" % [where, a.frame, ", ".join(FRAMES)])
		return
	if values.has("axis"):
		a.axis = _vec3(values["axis"], Vector3.UP, where + ".axis")
		if a.axis.is_zero_approx():
			_error("%s: axis is zero" % where)
			return
		if motion != "scale":
			a.axis = a.axis.normalized()
	else:
		a.axis = default_axis(a.metric)
		a.frame = "model"
	a.scale = _num(values.get("scale", 1.0), 1.0)
	a.offset = _num(values.get("offset", 0.0), 0.0)
	var animation := motion == "animation"
	a.min_value = _num(values.get("min", 0.0 if animation else -INF), -INF)
	a.max_value = _num(values.get("max", 1.0 if animation else INF), INF)
	a.default_value = _num(values.get("default", 0.0), 0.0)
	a.smoothing = maxf(_num(values.get("smoothing", 0.0), 0.0), 0.0)
	a.travel = maxf(_num(values.get("travel", 0.0), 0.0), 0.0)
	if a.travel > 0.0 and not (is_finite(a.min_value) and is_finite(a.max_value) and a.max_value > a.min_value):
		_error("%s: travel needs min and max" % where)
		return
	articulations.append(a)


func _error(text: String) -> void:
	errors.append("%s (%s): %s" % [name, descriptor_path, text])


## Sen's YAML loader gives scalars as text: numbers back from strings.
static func _num(value: Variant, fallback: float) -> float:
	if value is float or value is int:
		return float(value)
	var text := str(value).strip_edges()
	return float(text) if text.is_valid_float() or text.is_valid_int() else fallback


static func _bool(value: Variant) -> bool:
	if value is bool:
		return value
	return str(value).strip_edges().to_lower() in ["true", "yes", "on", "1"]


func _vec3(value: Variant, fallback: Vector3, where: String) -> Vector3:
	if value == null:
		return fallback
	if value is Array and value.size() == 3:
		return Vector3(_num(value[0], 0.0), _num(value[1], 0.0), _num(value[2], 0.0))
	_error("%s: a list of 3 numbers" % where)
	return fallback
