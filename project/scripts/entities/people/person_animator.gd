class_name PersonAnimator
extends RefCounted
## Poses one of Iris' people (res://models: a skeleton made by tools/people) from the shared movements in
## res://models/people/clips.glb. The pose is a function of what it is given - clips, the moment in each, their shares - so it can
## be the same on every computer and can be skipped in any frame.
##
##     animator.lower(0, a, time_a, b, time_b, share_of_b)     what the body does: two clips mixed
##     animator.lower(1, ...); animator.fade(share_of_1)       the same for what it does next, while one changes into the other
##     animator.arms(clip, time, share)                        what the arms do over it
##     animator.apply()

const CLIPS := "res://models/people/clips.glb"
const TABLE := "res://models/people/clips.json"
const LAYERS := ["a", "b"]

static var _library: AnimationLibrary
static var _table := {} # clip -> {length, loop, speed}

var skeleton: Skeleton3D
## Height of the hips when standing (m, in the model's own size).
var hips := 0.9
## Bone name (without "Bip01 ") -> index.
var bones := {}

var _tree: AnimationTree
var _skeleton_path := "" # in the clips
var _chains := {} # clip_rotation()
var _nodes := {} # "a1" ... -> AnimationNodeAnimation
var _names := {} # "a1" ... -> clip playing there


## The movements, loaded once for everybody.
static func library() -> AnimationLibrary:
	if _library == null:
		var scene := (load(CLIPS) as PackedScene).instantiate()
		var player := scene.find_children("*", "AnimationPlayer", true, false)[0] as AnimationPlayer
		_library = player.get_animation_library(&"")
		scene.free()
		for clip in _library.get_animation_list():
			_library.get_animation(clip).loop_mode = Animation.LOOP_NONE # apply() seeks: the caller wraps the time
	return _library


static func table() -> Dictionary:
	if _table.is_empty():
		_table = JSON.parse_string(FileAccess.get_file_as_string(TABLE))
	return _table


static func length(clip: String) -> float:
	return table()[clip].length


## Speed of a clip of steps for a person whose hips are 1 m high (m/s).
static func speed(clip: String) -> float:
	return table()[clip].speed


## Whether `scene` is a model this can move.
static func fits(scene: Node) -> bool:
	return _find_skeleton(scene) != null


static func _find_skeleton(scene: Node) -> Skeleton3D:
	for found in scene.find_children("*", "Skeleton3D", true, false):
		if found.find_bone("Bip01 Pelvis") >= 0:
			return found
	return null


func _init(scene: Node3D) -> void:
	skeleton = _find_skeleton(scene)
	for i in skeleton.get_bone_count():
		bones[skeleton.get_bone_name(i).trim_prefix("Bip01 ")] = i
	hips = skeleton.get_bone_global_rest(bones["Bip01"]).origin.y
	skeleton.motion_scale = hips
	_tree = AnimationTree.new()
	_tree.name = "Movements"
	_tree.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	_tree.add_animation_library(&"", library())
	_tree.tree_root = _build()
	scene.add_child(_tree)
	_tree.root_node = _tree.get_path_to(skeleton.owner if skeleton.owner != null else scene)
	_tree.active = true


## a1 + a2 -> a;  b1 + b2 -> b;  a + b -> body;  body + arms -> output
func _build() -> AnimationNodeBlendTree:
	var root := AnimationNodeBlendTree.new()
	for layer in LAYERS:
		for k in ["1", "2"]:
			_clip_node(root, layer + k)
		_mix(root, layer, layer + "1_at", layer + "2_at")
	_mix(root, "body", "a", "b")
	_clip_node(root, "arms")
	var over := _mix(root, "over", "body", "arms_at")
	over.filter_enabled = true
	_skeleton_path = str(library().get_animation(library().get_animation_list()[0]).track_get_path(0)).get_slice(":", 0)
	for bone in bones:
		if _belongs_to_arm(bones[bone]):
			over.set_filter_path(NodePath("%s:%s" % [_skeleton_path, skeleton.get_bone_name(bones[bone])]), true)
	root.connect_node(&"output", 0, &"over")
	return root


func _belongs_to_arm(bone: int) -> bool:
	while bone >= 0:
		if skeleton.get_bone_name(bone).ends_with("Clavicle"):
			return true
		bone = skeleton.get_bone_parent(bone)
	return false


func _clip_node(root: AnimationNodeBlendTree, id: String) -> void:
	var node := AnimationNodeAnimation.new()
	node.animation = &"idle_1_m"
	_nodes[id] = node
	_names[id] = "idle_1_m"
	root.add_node(id, node)
	root.add_node(id + "_at", AnimationNodeTimeSeek.new())
	root.connect_node(id + "_at", 0, id)


func _mix(root: AnimationNodeBlendTree, id: String, first: String, second: String) -> AnimationNodeBlend2:
	var node := AnimationNodeBlend2.new()
	root.add_node(id, node)
	root.connect_node(id, 0, first)
	root.connect_node(id, 1, second)
	return node


func lower(layer: int, first: String, first_time: float, second: String, second_time: float, share: float) -> void:
	var id: String = LAYERS[layer]
	_play(id + "1", first, first_time)
	_play(id + "2", second, second_time)
	_tree.set("parameters/%s/blend_amount" % id, share)


func fade(share: float) -> void:
	_tree.set(&"parameters/body/blend_amount", share)


func arms(clip: String, time: float, share: float) -> void:
	if share > 0.0:
		_play("arms", clip, time)
	_tree.set(&"parameters/over/blend_amount", share)


func apply() -> void:
	_tree.advance(0.0)


func _play(id: String, clip: String, time: float) -> void:
	if _names[id] != clip:
		_names[id] = clip
		_nodes[id].animation = StringName(clip)
	_tree.set("parameters/%s_at/seek_request" % id, time)


# --------------------------------------------------------------------------------- the pose, after apply()

## A bone in the skeleton's frame.
func pose(bone: String) -> Transform3D:
	return skeleton.get_bone_global_pose(bones[bone])


## Turns a bone, and what hangs on it, by `turn` (skeleton's axes) about its joint.
func turn_bone(bone: String, turn: Quaternion) -> void:
	var i: int = bones[bone]
	var parent := skeleton.get_bone_global_pose(skeleton.get_bone_parent(i)).basis.get_rotation_quaternion()
	skeleton.set_bone_pose_rotation(i, (parent.inverse() * turn * parent * skeleton.get_bone_pose_rotation(i)).normalized())


## How a clip alone turns a bone, in the skeleton's frame.
func clip_rotation(clip: String, time: float, bone: String) -> Quaternion:
	var key := clip + "/" + bone
	var animation := library().get_animation(clip)
	if not _chains.has(key):
		var chain := [] # from the root: [bone, track]
		var i: int = bones[bone]
		while i >= 0:
			var path := NodePath("%s:%s" % [_skeleton_path, skeleton.get_bone_name(i)])
			chain.push_front([i, animation.find_track(path, Animation.TYPE_ROTATION_3D)])
			i = skeleton.get_bone_parent(i)
		_chains[key] = chain
	var rotation := Quaternion.IDENTITY
	for link in _chains[key]:
		rotation *= animation.rotation_track_interpolate(link[1], time) if link[1] >= 0 \
				else skeleton.get_bone_rest(link[0]).basis.get_rotation_quaternion()
	return rotation.normalized()


## Turns a bone to `rotation` (skeleton's axes).
func set_global_rotation(bone: String, rotation: Quaternion) -> void:
	var i: int = bones[bone]
	var parent := skeleton.get_bone_global_pose(skeleton.get_bone_parent(i)).basis.get_rotation_quaternion()
	skeleton.set_bone_pose_rotation(i, (parent.inverse() * rotation).normalized())


func move_hips(offset: Vector3) -> void:
	var i: int = bones["Bip01"]
	skeleton.set_bone_pose_position(i, skeleton.get_bone_pose_position(i) + offset)


## Puts a foot at `to` (skeleton's frame, the ankle) by bending hip and knee; `tilt` turns the foot to the slope.
func reach(side: String, to: Vector3, tilt: Quaternion) -> void:
	_bend([side + " Thigh", side + " Calf", side + " Foot"], to, tilt)


## Puts a hand with the middle of its palm at `to`, the fingers along `fingers`, the palm facing `inward` (skeleton's frame).
func hold(side: String, to: Vector3, fingers: Vector3, inward: Vector3) -> void:
	var hand := pose(side + " Hand").origin
	var knuckle := pose(side + " Finger2").origin
	var along := (knuckle - hand).normalized()
	# From the little finger to the forefinger, across the fingers: out of the palm on the right, out of the back on the left
	var across := (pose(side + " Finger1").origin - pose(side + " Finger4").origin).cross(along) * (-1.0 if side == "L" else 1.0)
	var now_at := Basis.looking_at(along, across)
	var turn := (Basis.looking_at(fingers, inward) * now_at.transposed()).get_rotation_quaternion()
	_bend([side + " UpperArm", side + " Forearm", side + " Hand"], to - turn * (palm(side) - hand), turn)


## Middle of the inner side of a hand.
func palm(side: String) -> Vector3:
	var hand := pose(side + " Hand").origin
	var knuckles := (pose(side + " Finger1").origin + pose(side + " Finger3").origin) * 0.5
	var inner := (pose(side + " Finger1").origin - pose(side + " Finger4").origin).cross(knuckles - hand).normalized()
	return hand.lerp(knuckles, 0.8) + inner * (-0.022 if side == "L" else 0.022)


func _bend(limb: Array[String], to: Vector3, tilt: Quaternion) -> void:
	var thigh := pose(limb[0])
	var calf := pose(limb[1])
	var foot := pose(limb[2])
	var foot_turn := tilt * foot.basis.get_rotation_quaternion()
	var upper := calf.origin - thigh.origin
	var lower_leg := foot.origin - calf.origin
	var whole := foot.origin - thigh.origin
	var l1 := upper.length()
	var l2 := lower_leg.length()
	var way := to - thigh.origin
	var d := clampf(way.length(), absf(l1 - l2) + 0.05, (l1 + l2) * 0.998)
	var axis := whole.cross(upper)
	if axis.length() < 1e-4:
		axis = Vector3.LEFT if limb[0].ends_with("Thigh") else Vector3.RIGHT # a straight leg bends forward
	axis = axis.normalized()
	var hip := acos(clampf((l1 * l1 + d * d - l2 * l2) / (2.0 * l1 * d), -1.0, 1.0)) - whole.angle_to(upper)
	var knee := acos(clampf((l1 * l1 + l2 * l2 - d * d) / (2.0 * l1 * l2), -1.0, 1.0)) - (-upper).angle_to(lower_leg)
	var aim := Quaternion(whole.normalized(), way.normalized())
	var bend := aim * Quaternion(axis, hip)
	set_global_rotation(limb[0], bend * thigh.basis.get_rotation_quaternion())
	set_global_rotation(limb[1], bend * Quaternion(axis, knee) * calf.basis.get_rotation_quaternion())
	set_global_rotation(limb[2], foot_turn)
