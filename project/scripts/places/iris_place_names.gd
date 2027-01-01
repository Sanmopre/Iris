class_name IrisPlaceNames
extends Node
## What the places of the tileset are called: town, district, neighbourhood, street and house number of any point, from the folder
## names/ beside the tiles (PlaceDirectory). For
##
## - hosts, over Sen: iris.PlaceNames "places" on the publish bus (project/types/stl/iris/places.stl)
## - the names written over the picture, while `show_labels` is on (PlaceLabels), in the free view and the host's views
## - the debug panel's page Names

@export var tileset: Cesium3DTileset
@export var georeference: CesiumGeoreference
@export var hat_hot_service: HatHotService
@export var view_manager: IgViewManager
@export var geo_camera: Camera3D
@export var object_name := "places"
## Writes the names of streets, squares and parts of the town over the picture.
@export var show_labels := false:
	set(value):
		show_labels = value
		set_process(value)
		if not value:
			_remove_labels()
		if _object != null and bool(_object.showLabels) != value:
			_object.showLabels = value
## Size of the names (1: as designed).
@export_range(0.5, 3.0, 0.05) var label_scale := 1.0

signal loaded
var is_loaded := false
var directory := PlaceDirectory.new()

var _object: _Names
var _folder := ""
var _reading := {} # cells being read
var _layer: CanvasLayer
var _labels := {} # instance id of a camera -> PlaceLabels


func _ready() -> void:
	process_priority = IrisOrder.STREAMING - 1 # the cameras stand
	set_process(show_labels)
	_publish()
	_load.call_deferred()


func _exit_tree() -> void:
	if _object != null:
		_object.unpublish()


func _load() -> void:
	if tileset != null and not tileset.url.is_empty():
		_folder = tileset.url.get_base_dir().path_join("names")
		var index: Variant = await TilesetFiles.json(self, _folder.path_join("index.json"))
		if index != null:
			var wrong := directory.read_index(index)
			if wrong != "":
				push_warning("IrisPlaceNames: %s is not used: %s" % [_folder, wrong])
	is_loaded = true
	if _object != null:
		_object.available = not directory.is_empty()
		_object.attribution = directory.attribution
	loaded.emit()


## What the place at a point is called (PlaceDirectory.at()); {} when the tileset has no names. Waits for the file when it is on the web.
func place_at(latitude: float, longitude: float) -> Dictionary:
	if not is_loaded:
		await loaded
	if directory.is_empty():
		return {}
	var cell := directory.cell_of(latitude, longitude)
	while _reading.has(cell):
		await get_tree().process_frame
	if directory.wants(cell):
		await read(cell)
	return directory.at(latitude, longitude)


## The same without waiting: of the towns only, as long as the file of the place is not read (it is fetched then).
func place_now(latitude: float, longitude: float) -> Dictionary:
	if directory.is_empty():
		return {}
	var cell := directory.cell_of(latitude, longitude)
	if directory.wants(cell) and not _reading.has(cell):
		read(cell)
	return directory.at(latitude, longitude)


## Reads the file of a cell.
func read(cell: Vector2i) -> void:
	_reading[cell] = true
	var doc: Variant = await TilesetFiles.json(self, _folder.path_join(PlaceDirectory.file_of(cell)))
	directory.read_cell(cell, doc)
	_reading.erase(cell)


## The point of the ground in the centre of the free camera's view: [latitude, longitude, ellipsoid height], or empty.
func looked_at(distance := 20000.0) -> PackedFloat64Array:
	if geo_camera == null or hat_hot_service == null:
		return PackedFloat64Array()
	var from := geo_camera.global_position
	var hit := hat_hot_service.raycast_terrain(from, from - geo_camera.global_basis.z * distance)
	return PackedFloat64Array() if hit.is_empty() else CesiumGeoreference.ecef_to_lla(hit.ecef[0], hit.ecef[1], hit.ecef[2])


# --- Labels -----------------------------------------------------------------------------------------------------------

func _process(_delta: float) -> void:
	if directory.is_empty():
		return
	var wanted := {} # camera -> what its picture is drawn in
	if view_manager != null:
		for view in view_manager.get_views():
			if view.is_visible_in_tree() and view.status.is_empty():
				wanted[view.camera] = view.picture()
	if view_manager == null or view_manager.get_main_view() == null:
		if _layer == null:
			_layer = CanvasLayer.new()
			_layer.name = "PlaceLabels"
			_layer.layer = -2 # under the host's views
			add_child(_layer)
		if geo_camera != null:
			wanted[geo_camera] = _layer
	var there := {}
	for camera: Camera3D in wanted:
		var id := camera.get_instance_id()
		there[id] = true
		if not is_instance_valid(_labels.get(id)):
			var made := PlaceLabels.new()
			made.setup(self, camera)
			wanted[camera].add_child(made)
			_labels[id] = made
		_labels[id].update()
	for id in _labels.keys():
		if not there.has(id):
			if is_instance_valid(_labels[id]):
				_labels[id].queue_free()
			_labels.erase(id)


func _remove_labels() -> void:
	for id in _labels:
		if is_instance_valid(_labels[id]):
			_labels[id].queue_free()
	_labels.clear()


# --- Sen --------------------------------------------------------------------------------------------------------------

func _publish() -> void:
	var sen := get_node_or_null(^"/root/Sen")
	if sen == null or not sen.is_running():
		return # IrisSenControl says so
	var bus := IrisNodes.publish_bus()
	_object = _Names.new(object_name)
	_object.owner_node = weakref(self)
	_object.showLabels = show_labels
	_object.property_set_remotely.connect(func(property: StringName, value: Variant):
		if property == &"showLabels":
			show_labels = bool(value))
	_object.publish_failed.connect(func(error): push_error("IrisPlaceNames: cannot publish %s on %s: %s" % [object_name, bus, error]))
	if _object.publish(bus) != OK:
		push_error("IrisPlaceNames: cannot publish %s on %s" % [object_name, bus])


## A place (PlaceDirectory.at()) as iris.PlaceInfo; null for {}.
static func info(p: Dictionary) -> Variant:
	if p.is_empty():
		return null
	return {"description": PlaceDirectory.describe(p), "place": p.place, "placeKind": SenPlaces.PlaceKind.get(p.place_kind), "street": p.street, "streetDistance": p.street_distance,
		"houseNumber": p.house_number, "postcode": p.postcode, "neighbourhood": p.neighbourhood, "district": p.district, "town": p.town, "region": p.region, "country": p.country}


## The Sen object: forwards the calls to the node (weak reference: freed with the node).
class _Names extends SenPlaces.PlaceNamesBase:
	var owner_node: WeakRef

	func _getPlaceAt(position: SenCommon.GeodeticPosition):
		var node := owner_node.get_ref() as IrisPlaceNames if owner_node != null else null
		return IrisPlaceNames.info(await node.place_at(position.lat, position.lon)) if node != null else null
