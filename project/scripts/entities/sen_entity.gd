class_name SenEntity
extends Node3D
## One RPR BaseEntity from Sen, placed on the globe by BaseEntityManager.
##
## Holds the BaseEntity layer of the object (spatial: ECEF position, velocity, orientation),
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
var visual: Node3D
var label: Label3D

## BaseEntity.spatial, updated by the manager.
var ecef := PackedFloat64Array([0.0, 0.0, 0.0])
var velocity := Vector3.ZERO # ECEF m/s
var orientation := Vector3.ZERO # RPR psi, theta, phi (radians)
var received_ms := 0
var has_spatial := false


## Most specific qualified class name, e.g. "rpr.Aircraft".
func get_sen_class() -> String:
	return lineage[0] if not lineage.is_empty() else ""


## True if the entity is `qualified_class` or derives from it (e.g. "rpr.Platform").
func is_sen_class(qualified_class: String) -> bool:
	return qualified_class in lineage


## Latitude, longitude (degrees) and ellipsoid height (metres), in double precision.
func get_lla() -> PackedFloat64Array:
	return GeoViewCamera.ecef_to_lla(ecef[0], ecef[1], ecef[2])


## Stores an RPR spatial variant (any of the Spatial*Struct alternatives).
func set_spatial(spatial) -> void:
	if not spatial is Dictionary or not spatial.get("value") is Dictionary:
		return
	var value: Dictionary = spatial["value"]
	var location = value.get("worldLocation")
	if not location is Dictionary:
		return
	ecef = PackedFloat64Array([location.get("x", 0.0), location.get("y", 0.0), location.get("z", 0.0)])
	var v = value.get("velocityVector")
	if v is Dictionary and not value.get("isFrozen", false):
		velocity = Vector3(v.get("xVelocity", 0.0), v.get("yVelocity", 0.0), v.get("zVelocity", 0.0))
	else:
		velocity = Vector3.ZERO # static, frozen, or a model without velocity
	var o = value.get("orientation")
	if o is Dictionary:
		orientation = Vector3(o.get("psi", 0.0), o.get("theta", 0.0), o.get("phi", 0.0))
	received_ms = Time.get_ticks_msec()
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
