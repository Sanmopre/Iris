class_name IrisFx
extends RefCounted
## Helpers shared by the entity and detonation effects (SmokeTrail, ExhaustEffect, EntityEffects, DetonationEffect):
## the clock particle birth times are measured on, the Atmosphere (exposure, wind), and ECEF <-> engine conversions
## through the georeference (positions kept in ECEF doubles so they stay put while the floating origin moves).

## Render layer of the effect particles (smoke, fire, explosion puffs), and only that one: the effects' own lights
## (explosion, afterburner, fire) leave it out of their cull mask, so a puff is not lit from inside by the fire it
## belongs to (it would turn white); the sun, the moon and the other lights still light it. Cameras see it (their
## default cull mask has every layer). Infrared.LAYER is 1 << 19, Infrared.ANNOTATION_LAYER 1 << 18.
const PARTICLE_LAYER := 1 << 17

## Exposure (display units per lux) without an Atmosphere in the scene: about noon.
const FALLBACK_EXPOSURE := 0.85 / 100000.0

static var _clock_start := Time.get_ticks_usec()
static var _atmosphere: Atmosphere
static var _atmosphere_searched := -1


## Seconds on the clock particle birth times are measured on (shared by every effect, so shaders can be given one
## `now`).
static func now() -> float:
	return float(Time.get_ticks_usec() - _clock_start) * 1e-6


## The scene's Atmosphere (exposure, wind), or null. Searched at most once a second.
static func atmosphere(tree: SceneTree) -> Atmosphere:
	if is_instance_valid(_atmosphere):
		return _atmosphere
	var frame := Engine.get_process_frames()
	if tree == null or (_atmosphere_searched >= 0 and frame - _atmosphere_searched < 60):
		return null
	_atmosphere_searched = frame
	for node in tree.root.find_children("*", "Node", true, false):
		if node is Atmosphere:
			_atmosphere = node
			return node
	return null


## Display units per lux: luminances times this are what the screen shows (the Atmosphere follows the sky).
static func exposure(tree: SceneTree) -> float:
	var atmo := atmosphere(tree)
	return atmo.exposure if atmo != null else FALLBACK_EXPOSURE


## The georeference entities are placed with: the BaseEntityManager's above `node`, else the first in the scene.
static func find_georeference(node: Node) -> CesiumGeoreference:
	var n := node.get_parent() if node != null else null
	while n != null:
		if n is BaseEntityManager and n.georeference != null:
			return n.georeference
		n = n.get_parent()
	if node == null or not node.is_inside_tree():
		return null
	var found := node.get_tree().root.find_children("*", "CesiumGeoreference", true, false)
	return found[0] if not found.is_empty() else null


## Engine position of an ECEF point (doubles until the offset from the floating origin).
static func ecef_to_engine(georeference: CesiumGeoreference, ecef: PackedFloat64Array) -> Vector3:
	var basis := georeference.get_tx_ecef_to_engine().basis
	return basis * Vector3(ecef[0] - georeference.get_ecef_x(), ecef[1] - georeference.get_ecef_y(),
			ecef[2] - georeference.get_ecef_z())


## ECEF of an engine position.
static func engine_to_ecef(georeference: CesiumGeoreference, p: Vector3) -> PackedFloat64Array:
	var d := georeference.get_tx_ecef_to_engine().basis.inverse() * p
	return PackedFloat64Array([georeference.get_ecef_x() + d.x, georeference.get_ecef_y() + d.y,
			georeference.get_ecef_z() + d.z])


## Local vertical (geodetic up) at an ECEF point, in ECEF.
static func up_ecef(ecef: PackedFloat64Array) -> Vector3:
	var lla := GeoViewCamera.ecef_to_lla(ecef[0], ecef[1], ecef[2])
	var lat := deg_to_rad(lla[0])
	var lon := deg_to_rad(lla[1])
	return Vector3(cos(lat) * cos(lon), cos(lat) * sin(lon), sin(lat))


## Wind (from the Atmosphere) at an ECEF point, in ECEF, m/s.
static func wind_ecef(tree: SceneTree, ecef: PackedFloat64Array) -> Vector3:
	var atmo := atmosphere(tree)
	if atmo == null or atmo.wind_speed <= 0.0:
		return Vector3.ZERO
	var lla := GeoViewCamera.ecef_to_lla(ecef[0], ecef[1], ecef[2])
	var lat := deg_to_rad(lla[0])
	var lon := deg_to_rad(lla[1])
	var east := Vector3(-sin(lon), cos(lon), 0.0)
	var north := Vector3(-sin(lat) * cos(lon), -sin(lat) * sin(lon), cos(lat))
	var from := deg_to_rad(atmo.wind_direction)
	return -(east * sin(from) + north * cos(from)) * atmo.wind_speed
