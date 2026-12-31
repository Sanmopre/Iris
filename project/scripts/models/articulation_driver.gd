class_name ArticulationDriver
extends Node
## Moves the articulated parts of an external model from the entity's RPR ArticulatedParametersArray
## (README.md, "External models"). A child of the model root (IrisModelRegistry.instantiate); `scene` is the
## glTF scene under it.
##
## Each articulation of the descriptor binds one (part, metric) pair of the Sen data to nodes or skeleton bones
## (rotate, translate, scale) or to a glTF animation scrubbed at value x length. The rate metric of the pair
## (e.g. AzimuthRate for Azimuth) is integrated every frame into the same value. Pairs the data does not carry
## take their `default`; pairs the model does not know are ignored.
##
## The pose is rebuilt only when a value changes: every driven node and bone back to its rest, then the animations,
## then the other motions in descriptor order.

## Emitted after the pose is rebuilt.
signal posed

var definition: IrisModelDefinition
var scene: Node3D

## Per articulation (same order as definition.articulations): raw Sen value, rate, target and shown value.
var _raw: PackedFloat64Array
var _rate: PackedFloat64Array
var _target: PackedFloat64Array
var _shown: PackedFloat64Array
## Per articulation: resolved targets ([{node} or {skeleton, bone}]) and, for animations, sampled tracks.
var _targets: Array = []
var _tracks: Array = []
## (part << 8 | metric) -> articulation indices.
var _by_pair := {}
## Every node and bone the driver writes, to reset to their rest pose.
var _rest_nodes := {} # Node3D -> Transform3D
var _rest_bones := {} # Skeleton3D -> PackedInt32Array
var _dirty := true
var _bound_signal: Signal


## Resolves the descriptor's nodes, bones and animations in `scene`. Returns the problems (missing names).
func setup(model_definition: IrisModelDefinition, model_scene: Node3D) -> PackedStringArray:
	definition = model_definition
	scene = model_scene
	var problems := PackedStringArray()
	var count := definition.articulations.size()
	_raw.resize(count)
	_rate.resize(count)
	_target.resize(count)
	_shown.resize(count)
	_targets.resize(count)
	_tracks.resize(count)
	var players := scene.find_children("*", "AnimationPlayer", true, false)
	for i in count:
		var a: IrisModelDefinition.Articulation = definition.articulations[i]
		_raw[i] = a.default_value
		_rate[i] = 0.0
		_target[i] = a.map(a.default_value)
		_shown[i] = _target[i]
		_targets[i] = []
		_tracks[i] = []
		var key := (a.part << 8) | a.metric
		if not _by_pair.has(key):
			_by_pair[key] = PackedInt32Array()
		_by_pair[key].append(i)
		if a.motion == "animation":
			var tracks := _resolve_animation(players, a.animation)
			if tracks.is_empty():
				problems.append("%s: animation '%s' not found (or it moves nothing)" % [a.describe(), a.animation])
			_tracks[i] = tracks
			continue
		for target_name in a.targets:
			var target := _resolve_target(target_name)
			if target.is_empty():
				problems.append("%s: no node or bone named '%s'" % [a.describe(), target_name])
			else:
				_targets[i].append(target)
				_remember_rest(target)
	_dirty = true
	_update_processing()
	return problems


## Listens to an entity's ArticulatedParametersArray (`proxy`: a generated PhysicalEntity proxy, or anything with
## the property and its _changed signal) and applies its current value.
func bind_proxy(proxy: Object, sen_object: Object = null) -> void:
	if proxy == null or not proxy.has_signal(&"articulatedParametersArray_changed"):
		return
	_bound_signal = Signal(proxy, &"articulatedParametersArray_changed")
	_bound_signal.connect(set_parameters)
	if sen_object != null and sen_object.has_method(&"get_property"):
		var current = sen_object.get_property("articulatedParametersArray")
		if current is Array:
			set_parameters(current)


func _exit_tree() -> void:
	if not _bound_signal.is_null() and _bound_signal.is_connected(set_parameters):
		_bound_signal.disconnect(set_parameters)


## Takes a whole ArticulatedParametersArray: ArticulatedParameterStruct objects or their Dictionaries
## ({partAttachedTo, parameterValue: {key: 0, value: {classVal, typeMetric, value}}}). Attached parts (key 1) are
## ignored. Pairs of the model absent from the array go back to their default.
func set_parameters(parameters: Array) -> void:
	if definition == null:
		return
	var seen := {}
	for i in _raw.size():
		_rate[i] = 0.0
	for parameter in parameters:
		var said := read_parameter(parameter)
		if said.is_empty():
			continue
		var metric: int = said.metric
		var value: float = said.value
		var rate := metric % 2 == 0
		var key: int = (int(said.part) << 8) | (metric - 1 if rate else metric)
		for i in _by_pair.get(key, PackedInt32Array()):
			if rate:
				_rate[i] = value
			else:
				_raw[i] = value
				seen[i] = true
	for i in _raw.size():
		var a: IrisModelDefinition.Articulation = definition.articulations[i]
		if not seen.has(i) and _rate[i] == 0.0:
			_raw[i] = a.default_value
		_set_target(i, a.map(_raw[i]))
	_update_processing()


## One entry of an ArticulatedParametersArray (a struct object or its Dictionary): {part, metric, value}, {} if it is an attached part.
static func read_parameter(parameter: Variant) -> Dictionary:
	var entry: Dictionary = parameter.to_dict() if parameter is Object and parameter.has_method(&"to_dict") \
		else (parameter if parameter is Dictionary else {})
	var variant = entry.get("parameterValue", {})
	if not variant is Dictionary or int(variant.get("key", -1)) != 0:
		return {}
	var part = variant.get("value", {})
	if part is Object and part.has_method(&"to_dict"):
		part = part.to_dict()
	if not part is Dictionary:
		return {}
	return {"part": int(part.get("classVal", 0)), "metric": int(part.get("typeMetric", 0)), "value": float(part.get("value", 0.0))}


## Sets the Sen value of one (part, metric) pair (as the RPR data would), for tests and tools.
func set_value(part: int, metric: int, value: float) -> void:
	var key := (part << 8) | metric
	for i in _by_pair.get(key, PackedInt32Array()):
		_raw[i] = value
		_set_target(i, definition.articulations[i].map(value))
	_update_processing()


## The shown (mapped) value of each articulation, in descriptor order.
func get_values() -> PackedFloat64Array:
	return _shown


## Rebuilds the pose now (it is also done in _process when something changed).
func apply_pose() -> void:
	if definition == null:
		return
	for node in _rest_nodes:
		if is_instance_valid(node):
			node.transform = _rest_nodes[node]
	for skeleton in _rest_bones:
		if is_instance_valid(skeleton):
			for bone in _rest_bones[skeleton]:
				skeleton.reset_bone_pose(bone)
	for i in definition.articulations.size():
		if definition.articulations[i].motion == "animation":
			_apply_animation(i)
	for i in definition.articulations.size():
		var a: IrisModelDefinition.Articulation = definition.articulations[i]
		if a.motion != "animation":
			for target in _targets[i]:
				_apply_motion(a, target, _shown[i])
	_dirty = false
	posed.emit()


func _process(delta: float) -> void:
	if definition == null:
		set_process(false)
		return
	var moving := false
	for i in _raw.size():
		var a: IrisModelDefinition.Articulation = definition.articulations[i]
		if _rate[i] != 0.0:
			_raw[i] += _rate[i] * delta
			_target[i] = a.map(_raw[i])
			moving = true
		if _shown[i] != _target[i]:
			if a.travel > 0.0:
				_shown[i] = move_toward(_shown[i], _target[i], (a.max_value - a.min_value) * delta / a.travel)
				moving = moving or _shown[i] != _target[i]
			elif a.smoothing > 0.0:
				_shown[i] = lerpf(_shown[i], _target[i], 1.0 - exp(-3.0 * delta / a.smoothing))
				if absf(_shown[i] - _target[i]) < 1e-5:
					_shown[i] = _target[i]
				else:
					moving = true
			else:
				_shown[i] = _target[i]
			_dirty = true
	if _dirty:
		apply_pose()
	set_process(moving)


func _set_target(i: int, value: float) -> void:
	_target[i] = value
	var a: IrisModelDefinition.Articulation = definition.articulations[i]
	if a.smoothing <= 0.0 and a.travel <= 0.0 and _shown[i] != value:
		_shown[i] = value
		_dirty = true


func _update_processing() -> void:
	var moving := _dirty
	for i in _raw.size():
		if _rate[i] != 0.0 or _shown[i] != _target[i]:
			moving = true
	set_process(moving)


# ---------------------------------------------------------------- motions

func _apply_motion(a: IrisModelDefinition.Articulation, target: Dictionary, value: float) -> void:
	var skeleton: Skeleton3D = target.get("skeleton")
	var bone: int = target.get("bone", -1)
	var node: Node3D = target.get("node")
	var rotation: Quaternion
	var position: Vector3
	var scale: Vector3
	if skeleton != null:
		rotation = skeleton.get_bone_pose_rotation(bone)
		position = skeleton.get_bone_pose_position(bone)
		scale = skeleton.get_bone_pose_scale(bone)
	else:
		rotation = node.quaternion
		position = node.position
		scale = node.scale
	match a.motion:
		"rotate":
			match a.frame:
				"local":
					rotation = rotation * Quaternion(a.axis, value)
				"parent":
					rotation = Quaternion(a.axis, value) * rotation
				"model":
					var axis := _parent_basis_in_scene(target).inverse() * a.axis
					rotation = Quaternion(axis.normalized(), value) * rotation
			rotation = rotation.normalized()
		"translate":
			var offset := a.axis * value
			match a.frame:
				"local":
					offset = rotation * offset
				"model":
					offset = _parent_basis_in_scene(target).inverse() * offset
			position += offset
		"scale":
			for k in 3:
				if absf(a.axis[k]) > 0.5:
					scale[k] = value
	if skeleton != null:
		skeleton.set_bone_pose_rotation(bone, rotation)
		skeleton.set_bone_pose_position(bone, position)
		skeleton.set_bone_pose_scale(bone, scale)
	else:
		node.transform = Transform3D(Basis(rotation).scaled(scale), position)


## Basis of the target's parent (bone or node) in the glTF scene's axes, as posed now.
func _parent_basis_in_scene(target: Dictionary) -> Basis:
	var skeleton: Skeleton3D = target.get("skeleton")
	if skeleton != null:
		var parent := skeleton.get_bone_parent(target.bone)
		var in_skeleton := skeleton.get_bone_global_pose(parent).basis if parent >= 0 else Basis.IDENTITY
		return _to_scene(skeleton).basis * in_skeleton
	var node: Node3D = target.node
	var parent_node := node.get_parent() as Node3D
	return _to_scene(parent_node).basis if parent_node != null else Basis.IDENTITY


## Transform of a node relative to the glTF scene root (the scene's own transform excluded).
func _to_scene(node: Node) -> Transform3D:
	var t := Transform3D.IDENTITY
	while node != null and node != scene:
		if node is Node3D:
			t = (node as Node3D).transform * t
		node = node.get_parent()
	return t


func _apply_animation(i: int) -> void:
	for track in _tracks[i]:
		var animation: Animation = track.animation
		var t := clampf(_shown[i], 0.0, 1.0) * animation.length
		var k: int = track.track
		var skeleton: Skeleton3D = track.get("skeleton")
		var bone: int = track.get("bone", -1)
		var node: Node3D = track.get("node")
		match animation.track_get_type(k):
			Animation.TYPE_POSITION_3D:
				var p := animation.position_track_interpolate(k, t)
				if skeleton != null: skeleton.set_bone_pose_position(bone, p)
				else: node.position = p
			Animation.TYPE_ROTATION_3D:
				var q := animation.rotation_track_interpolate(k, t)
				if skeleton != null: skeleton.set_bone_pose_rotation(bone, q)
				else: node.quaternion = q
			Animation.TYPE_SCALE_3D:
				var s := animation.scale_track_interpolate(k, t)
				if skeleton != null: skeleton.set_bone_pose_scale(bone, s)
				else: node.scale = s


# ---------------------------------------------------------------- resolution

func _resolve_target(target_name: String) -> Dictionary:
	return resolve(scene, target_name)


## A node (Node3D) or a skeleton bone by name, anywhere in a model; "a/b" is a path from its root. {node} or {skeleton, bone}.
static func resolve(model: Node3D, target_name: String) -> Dictionary:
	if target_name.contains("/"):
		var by_path := model.get_node_or_null(NodePath(target_name)) as Node3D
		if by_path != null:
			return {"node": by_path}
	for skeleton in model.find_children("*", "Skeleton3D", true, false):
		var bone: int = skeleton.find_bone(target_name)
		if bone >= 0:
			return {"skeleton": skeleton, "bone": bone}
	if model.name == target_name:
		return {}
	var node := model.find_child(target_name, true, false) as Node3D
	if node != null and not node is Skeleton3D:
		return {"node": node}
	return {}


func _remember_rest(target: Dictionary) -> void:
	if target.has("skeleton"):
		var skeleton: Skeleton3D = target.skeleton
		if not _rest_bones.has(skeleton):
			_rest_bones[skeleton] = PackedInt32Array()
		if not target.bone in _rest_bones[skeleton]:
			_rest_bones[skeleton].append(target.bone)
	elif not _rest_nodes.has(target.node):
		_rest_nodes[target.node] = (target.node as Node3D).transform


func _is_rest(animation: Animation, track: int, node: Node3D) -> bool:
	match animation.track_get_type(track):
		Animation.TYPE_POSITION_3D:
			return (animation.track_get_key_value(track, 0) as Vector3).is_equal_approx(node.position)
		Animation.TYPE_ROTATION_3D:
			return absf((animation.track_get_key_value(track, 0) as Quaternion).dot(node.quaternion)) > 0.999999
		_:
			return (animation.track_get_key_value(track, 0) as Vector3).is_equal_approx(node.scale)


## The 3D tracks of an animation (any AnimationPlayer of the scene), with their node or bone resolved.
func _resolve_animation(players: Array[Node], animation_name: String) -> Array:
	var tracks := []
	for player: AnimationPlayer in players:
		if not player.has_animation(animation_name):
			continue
		var animation := player.get_animation(animation_name)
		var root := player.get_node_or_null(player.root_node)
		if root == null:
			continue
		for k in animation.get_track_count():
			if not animation.track_get_type(k) in [Animation.TYPE_POSITION_3D, Animation.TYPE_ROTATION_3D,
					Animation.TYPE_SCALE_3D]:
				continue
			var path := animation.track_get_path(k)
			var node := root.get_node_or_null(NodePath(str(path.get_concatenated_names())))
			if node == null:
				continue
			# Godot's import gives every clip a one-key track for what other clips move. At rest it says nothing, and the last
			# clip would hold the parts of the others still.
			if animation.track_get_key_count(k) == 1 and node is Node3D and not node is Skeleton3D and _is_rest(animation, k, node):
				continue
			var track := {"animation": animation, "track": k}
			var bone_name := str(path.get_concatenated_subnames())
			if node is Skeleton3D and not bone_name.is_empty():
				var bone: int = node.find_bone(bone_name)
				if bone < 0:
					continue
				track["skeleton"] = node
				track["bone"] = bone
				_remember_rest({"skeleton": node, "bone": bone})
			elif node is Node3D:
				track["node"] = node
				_remember_rest({"node": node})
			else:
				continue
			tracks.append(track)
		break
	return tracks
