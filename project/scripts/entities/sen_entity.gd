class_name SenEntity
extends Node3D
## One RPR BaseEntity from Sen, placed on the globe by BaseEntityManager.
##
## Holds the BaseEntity layer of the object (spatial, dead-reckoned and smoothed in C++ by the manager's
## SenEntityStates, or by a SenDeadReckoner where the extension has none),
## its class lineage, and its visual (a child: a scene chosen by class, or a cube) plus a
## label. The manager sets global_transform every frame; the visual's local frame is the
## entity body frame in Godot axes: -Z forward, +X right, +Y up.

## The Sen object and its typed proxy (generated class, e.g. SenRprPhysicalV20.Aircraft).
var sen_object: SenObject
var proxy
## Most specific class first, e.g. ["rpr.Aircraft", "rpr.Platform", ..., "hla.ObjectRoot"].
var lineage := PackedStringArray()
## Text shown on the label: the RPR marking if the class has one, else the object name.
var display_name := ""
## DIS entity type ("kind:domain:country:category:subcategory:specific:extra") and the model it maps to
## (BaseEntityManager.entity_models; "" if none).
var dis_code := ""
var model := ""
var visual: Node3D
## Moves the articulated parts of an external model (null with built-in visuals).
var articulations: ArticulationDriver
## Afterburner, contrails, smoke, fire... switched by the entity's attributes (null: none, e.g. effects off).
var effects: EntityEffects
## What the entity does by itself: wheels, steps... (null: nothing; see BaseEntityManager.class_behaviours).
var behaviour: EntityBehaviour
var label: Label3D
## Height of the label above the entity's origin, metres, along the local vertical (from the visual's bounds).
var label_height := 0.0

## Dead reckoning and smoothing of BaseEntity.spatial in C++ (sen-gdscript's SenEntityStates, shared by all the entities of the
## manager); null: `reckoner` does it.
var states: RefCounted
## The same in GDScript (port of Sen's sen::util::DeadReckoner): used when `states` is null.
var reckoner := SenDeadReckoner.new()
## The host has said nothing about it for longer than the manager's max_update_age: it stays where it was then.
var stale := false

## The situation shown this frame (set by the manager from the reckoner): ECEF position
## (doubles) and RPR orientation (psi, theta, phi relative to ECEF).
var ecef := PackedFloat64Array([0.0, 0.0, 0.0])
var orientation := Vector3.ZERO
var has_spatial := false


## Most specific qualified class name, e.g. "rpr.Aircraft".
var _told := {}
var _told_time := -2.0

func get_sen_class() -> String:
	return lineage[0] if not lineage.is_empty() else ""


## True if the entity is `qualified_class` or derives from it (e.g. "rpr.Platform").
func is_sen_class(qualified_class: String) -> bool:
	return qualified_class in lineage


## Latitude, longitude (degrees) and ellipsoid height (metres), in double precision.
func get_lla() -> PackedFloat64Array:
	return CesiumGeoreference.ecef_to_lla(ecef[0], ecef[1], ecef[2])


## Feeds a new RPR spatial variant (any Spatial*Struct alternative) to the dead reckoner, as made now. With `states` the updates
## of the Sen object need no call: they are taken in C++, with the time the host committed them.
func set_spatial(spatial) -> void:
	IrisProfiler.begin(&"Sen: entity updates")
	if states != null:
		states.update_spatial(sen_object.id, spatial, IrisTime.steady())
		has_spatial = has_spatial or states.has_spatial(sen_object.id)
	else:
		reckoner.update_spatial(spatial, IrisTime.steady())
		has_spatial = reckoner.has_spatial()
	IrisProfiler.end()


## Whether the host has given it a place.
func has_update() -> bool:
	return states.has_spatial(sen_object.id) if states != null else reckoner.has_spatial()


## The last update as the host sent it: `time` (IrisTime.steady() when it was made), `x`, `y`, `z`, `orientation`, `velocity`,
## `acceleration`, `angular_velocity` (Vector3) and `is_frozen`; velocity and acceleration in the axes of get_algorithm().
func last_update() -> Variant:
	if states != null:
		# Asked by effects and vapour in every frame: copied out of C++ only when there is a new one
		var time: float = states.get_update_time(sen_object.id)
		if time != _told_time:
			_told_time = time
			_told = states.get_update(sen_object.id)
		if not _told.is_empty():
			return _told
	return reckoner.get_update()


## The dead-reckoning algorithm of the last update (SenDeadReckoner.Algorithm).
func get_algorithm() -> int:
	return states.get_algorithm(sen_object.id) if states != null else reckoner.get_algorithm()


## Takes the dead-reckoned, smoothed situation at `time` (seconds) as the shown one.
func advance(time: float) -> void:
	var s := reckoner.situation(time)
	ecef[0] = s.x
	ecef[1] = s.y
	ecef[2] = s.z
	orientation = s.orientation


## Takes the situation that the main computer shows (IrisChannels): `values` from `at` on: x, y, z, psi, theta, phi.
func show_situation(values: PackedFloat64Array, at: int) -> void:
	ecef[0] = values[at]
	ecef[1] = values[at + 1]
	ecef[2] = values[at + 2]
	orientation = Vector3(values[at + 3], values[at + 4], values[at + 5])
	has_spatial = true


## Body axes (forward, right, down) in ECEF from the RPR / DIS Euler angles: the ECEF axes
## rotated by psi about Z, then theta about the new Y, then phi about the new X.
func body_axes_ecef() -> Array[Vector3]:
	var cpsi := cos(orientation.x)
	var spsi := sin(orientation.x)
	var cth := cos(orientation.y)
	var sth := sin(orientation.y)
	var cphi := cos(orientation.z)
	var sphi := sin(orientation.z)
	return [
		Vector3(cth * cpsi, cth * spsi, -sth),
		Vector3(sphi * sth * cpsi - cphi * spsi, sphi * sth * spsi + cphi * cpsi, sphi * cth),
		Vector3(cphi * sth * cpsi + sphi * spsi, cphi * sth * spsi - sphi * cpsi, cphi * cth),
	]
