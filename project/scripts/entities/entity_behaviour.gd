class_name EntityBehaviour
extends Node3D
## What an entity does by itself with its class and attributes: the wheels and lamps of a ground vehicle, the steps of a
## person. A child of the SenEntity, made by BaseEntityManager from class_behaviours; subclasses override start(),
## visual_changed(), situate(), place() and release().
##
## place() runs once per frame for every entity, in the manager's placement step: after the entity got this frame's
## transform and before the cameras are placed. It must be cheap: there can be hundreds. Speeds come from what is shown
## (`entity.ecef` between frames), not from the spatial, so a channel of several computers (IrisChannels) moves the same.

## The entity, with `visual` (the model shown), `proxy` and `sen_object`; its global_transform is this frame's.
var entity: SenEntity
var manager: BaseEntityManager
## situate() changes `entity.ecef` or `entity.orientation` (a ship on the water): the manager then places what it left there.
var moves_entity := false
## Where the host has the entity in this frame, when situate() moved it: what stands on it goes along (a ship's deck). Else null.
var host_pose: CollisionService.Pose

## This frame, the same for every entity: the clock (IrisTime.steady()), the time since the last frame, and the free camera.
static var now := 0.0
static var delta := 0.0
static var camera_position := Vector3.ZERO
static var camera_forward := Vector3.FORWARD
## Every camera that draws: the free one, the host's views, chase cameras.
static var viewers := PackedVector3Array()
## How much larger each of them shows things than a lens of 75 degrees does. Only long lenses count (1 for the others), so that channels of one
## scene with somewhat different fields of view still move everything alike.
static var _zooms := PackedFloat32Array()
## What each of them sees: the four sides of its view and the plane before it.
static var _views: Array[Array] = []
## ECEF axes into the engine's (directions; for differences of `entity.ecef`).
static var to_engine := Basis.IDENTITY


static func begin_frame(camera: Camera3D, time: float, ecef_to_engine: Basis) -> void:
	to_engine = ecef_to_engine
	delta = clampf(time - now, 0.0, 0.25) if now > 0.0 else 0.0
	now = time
	if camera != null and camera.is_inside_tree():
		camera_position = camera.global_position
		camera_forward = -camera.global_basis.z
	viewers.clear()
	_views.clear()
	_zooms.clear()
	if camera == null or not camera.is_inside_tree():
		return
	viewers.append(camera_position)
	_views.append(_view_of(camera))
	_zooms.append(_zoom_of(camera))
	for other in camera.get_tree().get_nodes_in_group(&"geo_cameras"):
		if other != camera and other is Camera3D and other.current:
			viewers.append(other.global_position)
			_views.append(_view_of(other))
			_zooms.append(_zoom_of(other))


static func _zoom_of(camera: Camera3D) -> float:
	var zoom := camera.get_camera_projection().y.y * 0.767
	return zoom if zoom > 4.0 else 1.0


static func _view_of(camera: Camera3D) -> Array[Plane]:
	var planes := camera.get_frustum() # near, far, left, top, right, bottom
	if planes.size() == 6:
		planes.remove_at(1)
	return planes


## Whether any camera that draws may see something within `margin` metres of `position`. What none sees needs no full care, but is
## not to stop: the next frame may show it, and its shadow may be in sight.
static func in_view(position: Vector3, margin: float) -> bool:
	for planes in _views:
		var inside := true
		for plane: Plane in planes:
			if plane.distance_to(position) > margin:
				inside = false
				break
		if inside:
			return true
	return _views.is_empty()


## As far away as `position` looks to the camera that shows it largest: a turret at 2 km with a field of view of 1 degree sees a car as
## from 25 m, and it needs the same care.
static func apparent_distance(position: Vector3) -> float:
	var nearest := INF
	for i in viewers.size():
		nearest = minf(nearest, viewers[i].distance_to(position) / _zooms[i])
	return nearest


## Metres from the nearest camera that draws.
static func nearest_viewer(position: Vector3) -> float:
	var nearest := INF
	for viewer in viewers:
		nearest = minf(nearest, viewer.distance_squared_to(position))
	return sqrt(nearest) if nearest < INF else 0.0


## Called once, after the entity is in the tree (its first visual may still be a stand-in).
func start() -> void:
	pass


## The entity's visual was replaced (the model finished loading): find its parts.
func visual_changed() -> void:
	pass


## A new frame, before anything is placed: `entity` took the host's situation for `time` (IrisTime.steady()). What changes it, as a ship
## does on the water, changes entity.ecef and entity.orientation here. Not called on a channel of several computers, which gets what the
## main computer shows.
func situate(_time: float) -> void:
	pass


## A new frame: `entity` is placed; move its parts.
func place() -> void:
	pass


## One number that says how far its movement is, where that depends on the past (the turn of a wheel, the step of a person): the
## main computer of several (IrisChannels) sends it with the situation, and the others get it in follow_motion().
func shared_motion() -> float:
	return 0.0


func follow_motion(_value: float) -> void:
	pass


## What it found of the ground under it (ground vehicles: lift and the two slopes; people: lift, and whether they stand on it), for
## the same reason: each computer probes the ground as its time allows, so two of them would set the same entity at heights that
## differ for some frames. x is NAN where there is nothing to share. The others get it in follow_ground().
func shared_ground() -> Vector3:
	return Vector3(NAN, 0.0, 0.0)


func follow_ground(_value: Vector3) -> void:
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
