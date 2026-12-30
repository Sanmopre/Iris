class_name IrisBuildings
extends Node
## The single buildings of the tileset's detailed districts in Iris: what is known about each one, and whether it stands
## intact, damaged or collapsed. The work is TileBuildings' (cesium_godot); here are its users:
##
## - hosts, over Sen: iris.BuildingManager "buildings" on the publish bus (project/types/stl/iris/buildings.stl)
## - explosions (BaseEntityManager.detonation_shown), while `detonation_damage` is on: see damage_of()
## - the debug panel's Buildings page: the building in the centre of the view (looked_at())
##
## The tilesets of changed buildings join HatHotService's, so heights and lines of sight meet the ruins too.

const States := SenBuildings.BuildingState
const STATE_NAMES: PackedStringArray = ["intact", "damaged", "collapsed"] # by States value
## getBuildingsNear answers at most this many.
const MOST_NEAR := 1000
## Smaller explosions (fireball radius, m) leave buildings alone: grenades and cannon shells.
const SMALLEST_BLAST := 5.0
## From this size on an explosion at a building brings it down.
const COLLAPSE_BLAST := 12.0

signal building_changed(ref: String, state: String, previous: String)

@export var tileset: Cesium3DTileset
@export var georeference: CesiumGeoreference
@export var hat_hot_service: HatHotService
@export var entity_manager: BaseEntityManager
@export var geo_camera: Camera3D
@export var object_name := "buildings"
## Explosions damage the buildings they reach.
@export var detonation_damage := true:
	set(value):
		detonation_damage = value
		if _object != null and bool(_object.detonationDamage) != value:
			_object.detonationDamage = value

var buildings := TileBuildings.new()
var _object: _Manager
var _publish_changes := false


func _ready() -> void:
	buildings.name = "TileBuildings"
	buildings.tileset = tileset
	buildings.state_changed.connect(_on_state_changed)
	buildings.companion_added.connect(_on_companion_added)
	buildings.companion_removed.connect(_on_companion_removed)
	buildings.loaded.connect(_on_loaded)
	add_child(buildings)
	if entity_manager != null:
		entity_manager.detonation_shown.connect(_on_detonation)
	_publish()


func _exit_tree() -> void:
	if _object != null:
		_object.unpublish()


func _process(_delta: float) -> void:
	if _publish_changes and _object != null: # once for all the changes of a frame
		_publish_changes = false
		var changed := []
		var now := buildings.get_changed()
		for ref in now:
			changed.append({"ref": ref, "state": STATE_NAMES.find(now[ref])})
		_object.changedBuildings = changed


## Gives a building another state (STATE_NAMES). Returns "" or what is wrong.
func set_state(ref: String, state: String) -> String:
	return buildings.set_state(ref, state)


## The building the free-fly camera looks at (centre of the view): {building, hit}; building is {} for anything else, hit too
## when nothing is there.
func looked_at(distance := 20000.0) -> Dictionary:
	var camera := geo_camera
	if camera == null or hat_hot_service == null:
		return {"building": {}, "hit": {}}
	var from := camera.global_position
	var hit := hat_hot_service.raycast_terrain(from, from - camera.global_basis.z * distance)
	return {"building": buildings.get_building(TileBuildings.ref_of_hit(hit)), "hit": hit}


## The first thing between two ECEF points, if it is a building (else {}).
func on_line(source: PackedFloat64Array, destination: PackedFloat64Array) -> Dictionary:
	if hat_hot_service == null or georeference == null:
		return {}
	var hit := hat_hot_service.raycast_terrain(hat_hot_service._ecef_to_engine(source), hat_hot_service._ecef_to_engine(destination))
	return buildings.get_building(TileBuildings.ref_of_hit(hit))


# --- Explosions -------------------------------------------------------------------------------------------------------

## What an explosion of a fireball radius `size` at `distance` metres makes of a building in `state`: hit by the fireball it is damaged,
## and it comes down when the explosion is large and close, or when it was damaged already.
static func damage_of(size: float, distance: float, state: String) -> String:
	if size < SMALLEST_BLAST or distance > size or state == "collapsed":
		return state
	if state == "damaged" or (size >= COLLAPSE_BLAST and distance <= size * 0.6):
		return "collapsed"
	return "damaged"


func _on_detonation(ecef: PackedFloat64Array, size: float, _kind: int) -> void:
	if not detonation_damage or size < SMALLEST_BLAST or ecef.size() < 3:
		return
	var lla := CesiumGeoreference.ecef_to_lla(ecef[0], ecef[1], ecef[2])
	for near in buildings.buildings_near(lla[0], lla[1], size, lla[2]):
		var state := damage_of(size, near.distance, buildings.get_state(near.ref))
		buildings.set_state(near.ref, state) # a building without other states stays as it is


# --- Tilesets of the changed buildings --------------------------------------------------------------------------------

func _on_companion_added(companion: Cesium3DTileset) -> void:
	if hat_hot_service != null and not companion in hat_hot_service.tilesets:
		hat_hot_service.tilesets.append(companion)


func _on_companion_removed(companion: Cesium3DTileset) -> void:
	if hat_hot_service != null:
		hat_hot_service.tilesets.erase(companion)


# --- Sen --------------------------------------------------------------------------------------------------------------

func _publish() -> void:
	var sen := get_node_or_null(^"/root/Sen")
	if sen == null or not sen.is_running():
		return # IrisSenControl says so
	var config := get_node_or_null(^"/root/IrisConfig")
	var bus: String = config.get_publish_bus() if config != null else "ig.control"
	_object = _Manager.new(object_name)
	_object.owner_node = weakref(self)
	_object.detonationDamage = detonation_damage
	_object.buildingCount = buildings.count()
	_object.property_set_remotely.connect(func(property: StringName, value: Variant):
		if property == &"detonationDamage":
			detonation_damage = bool(value))
	_object.publish_failed.connect(func(error): push_error("IrisBuildings: cannot publish %s on %s: %s" % [object_name, bus, error]))
	if _object.publish(bus) != OK:
		push_error("IrisBuildings: cannot publish %s on %s" % [object_name, bus])


func _on_loaded() -> void:
	if _object != null:
		_object.buildingCount = buildings.count()


func _on_state_changed(ref: String, state: String, previous: String) -> void:
	_publish_changes = true
	if _object != null:
		_object.emit_buildingChanged(ref, STATE_NAMES.find(state), STATE_NAMES.find(previous))
	_tell_query_layer(ref, state)
	building_changed.emit(ref, state, previous)


## Heights and lines of sight away from the cameras come from a layer of their own, where a building is a block: a collapsed one is
## as low there as its heap of rubble (scripts/damage.py of the generator).
func _tell_query_layer(ref: String, state: String) -> void:
	if hat_hot_service == null or not hat_hot_service.has_method(&"set_building_top"):
		return
	if state == "collapsed":
		var b := buildings.get_building(ref)
		hat_hot_service.call(&"set_building_top", ref, float(b.ground) + clampf(float(b.height) * 0.25, 1.1, 5.0))
	else:
		hat_hot_service.call(&"clear_building_top", ref)


## A TileBuildings building as iris.BuildingInfo; null for {}.
static func info(b: Dictionary) -> Variant:
	if b.is_empty():
		return null
	var states := []
	for state in b.states:
		if STATE_NAMES.has(state):
			states.append(STATE_NAMES.find(state))
	states.sort()
	return {"ref": b.ref, "district": b.district, "name": b.name, "use": b.use,
		"position": {"lat": b.latitude, "lon": b.longitude, "alt": b.ground}, "height": b.height, "levels": b.levels,
		"yearBuilt": b.year_built, "state": STATE_NAMES.find(b.state), "availableStates": states}


## The Sen object: forwards the calls to the node (weak reference: freed with the node).
class _Manager extends SenBuildings.BuildingManagerBase:
	var owner_node: WeakRef

	func _node() -> IrisBuildings:
		return owner_node.get_ref() as IrisBuildings if owner_node != null else null

	func _getBuilding(ref: String):
		var node := _node()
		return IrisBuildings.info(node.buildings.get_building(ref)) if node != null else null

	func _getBuildingAt(position: SenCommon.GeodeticPosition):
		var node := _node()
		return IrisBuildings.info(node.buildings.get_building(node.buildings.building_at(position.lat, position.lon))) if node != null else null

	func _getBuildingOnLine(source: SenCommon.GeodeticPosition, destination: SenCommon.GeodeticPosition):
		var node := _node()
		if node == null:
			return null
		return IrisBuildings.info(node.on_line(CesiumGeoreference.lla_to_ecef(source.lat, source.lon, source.alt),
				CesiumGeoreference.lla_to_ecef(destination.lat, destination.lon, destination.alt)))

	func _getBuildingsNear(position: SenCommon.GeodeticPosition, radius: float):
		var node := _node()
		var out := []
		if node != null:
			for near in node.buildings.buildings_near(position.lat, position.lon, clampf(radius, 0.0, 100000.0)).slice(0, IrisBuildings.MOST_NEAR):
				out.append(IrisBuildings.info(node.buildings.get_building(near.ref)))
		return out

	func _setBuildingState(ref: String, state: SenBuildings.BuildingState):
		var node := _node()
		if node == null:
			return "Iris is shutting down"
		var error := node.set_state(ref, IrisBuildings.STATE_NAMES[clampi(state, 0, 2)])
		return error if not error.is_empty() else null

	func _resetBuildings():
		var node := _node()
		if node != null:
			node.buildings.reset()
