class_name PersonGear
extends Node3D
## What one of Iris' people holds and wears (res://models/people: rifle, pistol, torch, parachute), placed from the pose of the
## hands and the back after every new pose. A child of the person's skeleton; things are loaded when first needed.

enum Carry { NONE, BACK, HANDS }

const FILES := {"rifle": "res://models/people/rifle.glb", "pistol": "res://models/people/pistol.glb",
	"torch": "res://models/people/torch.glb", "parachute": "res://models/people/parachute.glb"}
## The right eye from the joint of the head (m, for hips at 0.9 m).
const EYE := Vector3(-0.032, 0.075, 0.09)
## Luminous intensity of a torch (cd) and how far it lights (m).
const TORCH_CANDELA := 6000.0
const TORCH_REACH := 45.0
## Brightest the torch's pool may get at 3 m, in the picture's units.
const TORCH_MAX_DISPLAY := 6.0

var _animator: PersonAnimator
var _things := {} # name -> Node3D
var _light: SpotLight3D
var _back := Transform3D.IDENTITY # of the rifle, in the chest's frame


func setup(animator: PersonAnimator) -> void:
	_animator = animator
	name = "Gear"
	animator.skeleton.add_child(self)
	# Slung across the back, muzzle down to the left
	var chest := animator.skeleton.get_bone_global_rest(animator.bones["Spine2"])
	var along := Vector3(0.45, -1.0, 0.0).normalized()
	var out := Vector3(0.0, 0.0, -1.0)
	var at := chest.origin + Vector3(-0.07, 0.03, -0.2) * animator.hips / 0.9
	_back = chest.affine_inverse() * Transform3D(Basis(out.cross(along), out, along), at)


## `rifle`, `pistol`: a Carry; `torch`: it is on; `open`: 0..1, the parachute; `ahead`: where a rifle at the shoulder points.
func place(rifle: Carry, pistol: Carry, torch: bool, open: float, exposure: float,
		ahead := Vector3.ZERO) -> void:
	_show("rifle", rifle != Carry.NONE)
	_show("pistol", pistol == Carry.HANDS)
	var on_weapon := rifle == Carry.HANDS or pistol == Carry.HANDS
	_show("torch", torch and not on_weapon)
	_show("parachute", open > 0.0)
	if rifle == Carry.BACK:
		_things["rifle"].transform = _animator.pose("Spine2") * _back
	elif rifle == Carry.HANDS:
		var at := _aimed(ahead) if ahead != Vector3.ZERO else _between_hands()
		_things["rifle"].transform = at
		# The right hand round the grip, the left one under the handguard
		_animator.hold("R", at * Vector3(-0.018, 0.005, -0.012), at.basis * Vector3(0.12, -0.35, 1.0).normalized(), at.basis.x)
		_animator.hold("L", at * Vector3(0.0, 0.044, 0.25), at.basis * Vector3(-0.5, 0.05, 0.85).normalized(), at.basis.y)
	if pistol == Carry.HANDS:
		var at := _in_hand(0.1)
		_things["pistol"].transform = at
		# The left hand round the fingers of the right one
		_animator.hold("L", at * Vector3(0.04, -0.012, 0.03), at.basis * Vector3(-0.55, -0.25, 0.8).normalized(), -at.basis.x)
	if torch and not on_weapon:
		_things["torch"].transform = _in_hand(0.02)
	if open > 0.0:
		var chest := _animator.pose("Spine2").origin
		_things["parachute"].transform = Transform3D(Basis.from_scale(Vector3(lerpf(0.12, 1.0, open), lerpf(0.6, 1.0, open),
				lerpf(0.12, 1.0, open))), chest + Vector3(0, 0.12, -0.03))
	_light_up(torch, "rifle" if rifle == Carry.HANDS else ("pistol" if pistol == Carry.HANDS else "torch"), exposure)


func _show(thing: String, on: bool) -> void:
	if not on:
		if _things.has(thing):
			_things[thing].visible = false
		return
	if not _things.has(thing):
		var node := (load(FILES[thing]) as PackedScene).instantiate() as Node3D
		node.name = thing.capitalize()
		_things[thing] = node
		add_child(node)
	_things[thing].visible = true


## At the right shoulder, the sight before the eye.
func _aimed(ahead: Vector3) -> Transform3D:
	var size := _animator.hips / 0.9
	var head := _animator.pose("Head")
	var neck := _animator.skeleton.get_bone_global_rest(_animator.bones["Head"]).basis.get_rotation_quaternion()
	var turn := head.basis.get_rotation_quaternion() * neck.inverse()
	var eye := head.origin + turn * EYE * size
	var basis := _facing(ahead, Vector3.UP)
	var shoulder := _animator.pose("R UpperArm").origin
	var butt := (shoulder - eye).dot(ahead) + 0.05
	return Transform3D(basis, eye + ahead * (butt + 0.255) - basis.y * 0.16)


func _between_hands() -> Transform3D:
	var grip := _animator.palm("R")
	var front := _animator.palm("L") + Vector3.UP * 0.05 # the handguard lies on the left hand
	var along := (front - grip - Vector3.UP * 0.03).normalized()
	var chest := _animator.pose("Spine2").basis.get_rotation_quaternion() \
			* _animator.skeleton.get_bone_global_rest(_animator.bones["Spine2"]).basis.get_rotation_quaternion().inverse()
	var up := chest * Vector3(0, 1, 0)
	if absf(up.dot(along)) > 0.85: # lying: the sights up all the same
		up = Vector3.UP
	return Transform3D(_facing(along, up), grip)


func _in_hand(ahead: float) -> Transform3D:
	var hand := _animator.pose("R Hand").origin
	var fore := (hand - _animator.pose("R Forearm").origin).normalized()
	var along := (fore + (_animator.pose("R Finger2").origin - hand).normalized() * ahead * 5.0).normalized()
	return Transform3D(_facing(along, Vector3.UP if absf(along.y) < 0.9 else Vector3.BACK), _animator.palm("R"))


## +Z along `along`, +Y as near `up` as it can.
static func _facing(along: Vector3, up: Vector3) -> Basis:
	var x := up.cross(along).normalized()
	return Basis(x, along.cross(x), along)


func _light_up(on: bool, holder: String, exposure: float) -> void:
	if not on:
		if _light != null:
			_light.visible = false
		return
	if _light == null:
		_light = SpotLight3D.new()
		_light.name = "Beam"
		_light.spot_range = TORCH_REACH
		_light.spot_angle = 24.0
		_light.spot_angle_attenuation = 1.6
		_light.spot_attenuation = 1.0
		_light.light_color = Color(1.0, 0.97, 0.9)
		_light.light_volumetric_fog_energy = 0.6
		_light.shadow_enabled = true
		_light.distance_fade_enabled = true
		_light.distance_fade_begin = 250.0
		_light.distance_fade_shadow = 60.0
		_light.distance_fade_length = 60.0
		add_child(_light)
	_light.visible = true
	_light.light_energy = minf(TORCH_CANDELA * exposure, TORCH_MAX_DISPLAY * 9.0)
	var at: Transform3D = _things[holder].transform
	var ahead: float = {"rifle": 0.4, "pistol": 0.18, "torch": 0.15}[holder]
	_light.transform = Transform3D(at.basis * Basis(Vector3.UP, PI), at.origin + at.basis.z * ahead)
