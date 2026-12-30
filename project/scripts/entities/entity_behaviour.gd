class_name EntityBehaviour
extends Node3D
## What an entity does by itself with its class and attributes: the wheels and lamps of a ground vehicle, the steps of a
## person. A child of the SenEntity, made by BaseEntityManager from class_behaviours; subclasses override start(),
## visual_changed(), place() and release().
##
## place() runs once per frame for every entity, in the manager's placement step: after the entity got this frame's
## transform and before the cameras are placed. It must be cheap: there can be hundreds. Speeds come from what is shown
## (`entity.ecef` between frames), not from the spatial, so a channel of several computers (IrisChannels) moves the same.

## The entity, with `visual` (the model shown), `proxy` and `sen_object`; its global_transform is this frame's.
var entity: SenEntity
var manager: BaseEntityManager

## This frame, the same for every entity: the clock (IrisTime.steady()), the time since the last frame, and the free camera.
static var now := 0.0
static var delta := 0.0
static var camera_position := Vector3.ZERO
static var camera_forward := Vector3.FORWARD
## ECEF axes into the engine's (directions; for differences of `entity.ecef`).
static var to_engine := Basis.IDENTITY


static func begin_frame(camera: Camera3D, time: float, ecef_to_engine: Basis) -> void:
	to_engine = ecef_to_engine
	delta = clampf(time - now, 0.0, 0.25) if now > 0.0 else 0.0
	now = time
	if camera != null and camera.is_inside_tree():
		camera_position = camera.global_position
		camera_forward = -camera.global_basis.z


## Called once, after the entity is in the tree (its first visual may still be a stand-in).
func start() -> void:
	pass


## The entity's visual was replaced (the model finished loading): find its parts.
func visual_changed() -> void:
	pass


## A new frame: `entity` is placed; move its parts.
func place() -> void:
	pass


## The entity is about to go.
func release() -> void:
	pass


## An attribute of the entity's Sen object, or `fallback` if its class has none or it is not set.
func attribute(attribute_name: StringName, fallback: Variant) -> Variant:
	var obj := entity.sen_object if entity != null else null
	if obj == null or not obj.has_property(attribute_name):
		return fallback
	var value = obj.get_property(attribute_name)
	return fallback if value == null else value


## Calls `method` whenever one of `attributes` changes.
func watch(attributes: Array[StringName], method: Callable) -> void:
	for attribute_name in attributes:
		var changed := StringName(str(attribute_name) + "_changed")
		if entity.proxy != null and entity.proxy.has_signal(changed):
			entity.proxy.connect(changed, method.unbind(1))
