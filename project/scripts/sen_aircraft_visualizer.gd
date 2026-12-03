class_name SenAircraftVisualizer
extends Node3D
## Shows the RPR aircraft published on a Sen bus as cubes on the georeferenced globe.
##
## Subscribes to `bus` through the Sen autoload, keeps every object that is an rpr.Aircraft
## (recognised with the generated SenFomTypeRegistry), and draws each one as a cube with a
## label (its marking) that stays readable from far away.
##
## Positions: RPR `spatial` is a variant (SpatialStatic / FP / RV / FV ... structs). All of
## them carry worldLocation (ECEF metres) and orientation (psi / theta / phi: Tait-Bryan angles
## from the ECEF axes to the body axes, x forward, y right, z down). The ECEF position is kept
## in double precision and turned into engine coordinates every frame, after the floating
## origin has moved (process priority 60, after GeoViews). Between Sen updates the position is
## extrapolated with the velocity vector (the RPR dead-reckoning models with a velocity).
##
## Press `focus_key` to move the camera next to the first aircraft.

## Sen bus to read entities from.
@export var bus := "ig.result"
@export var georeference: CesiumGeoreference
## Camera moved next to the aircraft when `focus_key` is pressed (optional).
@export var focus_camera: GeoCamera
@export var focus_key := KEY_F
## Cube edge, metres (an A400M is about 45 m long).
@export var cube_size := 40.0
@export var cube_color := Color(1.0, 0.35, 0.1)
## Seconds of dead-reckoning past the last update (0 = no extrapolation).
@export var max_extrapolation := 1.0
## Print each aircraft discovered or removed.
@export var verbose := true

const REGISTRY := preload("res://sen_types/fom/sen_type_registry.gd")


class Track:
	var proxy # SenRprPhysicalV20.Aircraft (generated typed proxy)
	var node: Node3D
	var label: Label3D
	var ecef := PackedFloat64Array([0.0, 0.0, 0.0])
	var velocity := Vector3.ZERO # ECEF m/s
	var orientation := Vector3.ZERO # psi, theta, phi (radians)
	var received_ms := 0
	var valid := false


var _subscription: SenSubscription
var _tracks := {} # SenObject id -> Track
var _material: StandardMaterial3D
var _mesh: BoxMesh


func _init() -> void:
	process_priority = 60


func _ready() -> void:
	if georeference == null:
		var found := get_tree().root.find_children("*", "CesiumGeoreference", true, false)
		if not found.is_empty():
			georeference = found[0]
	_material = StandardMaterial3D.new()
	_material.albedo_color = cube_color
	_material.emission_enabled = true
	_material.emission = cube_color * 0.4
	_mesh = BoxMesh.new()
	_mesh.size = Vector3.ONE * cube_size
	_mesh.material = _material

	var sen := get_node_or_null(^"/root/Sen") as SenClient
	if sen == null:
		push_error("SenAircraftVisualizer: no Sen autoload (enable the Godot Sen plugin)")
		return
	_subscription = sen.open("SELECT * FROM %s" % bus)
	_subscription.object_added.connect(_on_object_added)
	_subscription.object_removed.connect(_on_object_removed)
	_subscription.error.connect(func(message): push_error("SenAircraftVisualizer: %s" % message))
	for obj in _subscription.get_objects():
		_on_object_added(obj)


func _exit_tree() -> void:
	if _subscription != null and _subscription.is_open():
		_subscription.close()


## Number of aircraft being shown.
func get_aircraft_count() -> int:
	return _tracks.size()


## Latitude, longitude (degrees) and height (metres) of the first aircraft, or empty.
func get_first_aircraft_lla() -> PackedFloat64Array:
	for id in _tracks:
		var track: Track = _tracks[id]
		if track.valid:
			return GeoViewCamera.ecef_to_lla(track.ecef[0], track.ecef[1], track.ecef[2])
	return PackedFloat64Array()


func _on_object_added(obj: SenObject) -> void:
	if _tracks.has(obj.id):
		return
	var proxy = REGISTRY.wrap(obj)
	if not proxy is SenRprPhysicalV20.Aircraft:
		return
	var track := Track.new()
	track.proxy = proxy
	track.node = MeshInstance3D.new()
	track.node.name = "Aircraft_%d" % obj.id
	(track.node as MeshInstance3D).mesh = _mesh
	track.label = Label3D.new()
	track.label.text = _marking_text(obj)
	track.label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	track.label.fixed_size = true
	track.label.no_depth_test = true
	track.label.pixel_size = 0.0015
	track.label.font_size = 24
	track.label.outline_size = 8
	track.label.position = Vector3(0.0, cube_size, 0.0)
	track.node.add_child(track.label)
	track.node.visible = false
	add_child(track.node)
	_tracks[obj.id] = track
	_update_spatial(track, obj.get_property("spatial"))
	proxy.spatial_changed.connect(func(value): _update_spatial(track, value))
	if verbose:
		print("[SenAircraft] + %s (%s, id %d)" % [track.label.text, obj.sen_class, obj.id])


func _on_object_removed(obj: SenObject) -> void:
	var track: Track = _tracks.get(obj.id)
	if track == null:
		return
	track.node.queue_free()
	_tracks.erase(obj.id)
	if verbose:
		print("[SenAircraft] - %s (id %d)" % [track.label.text, obj.id])


## Stores the ECEF position, velocity and orientation of an RPR spatial variant.
func _update_spatial(track: Track, spatial) -> void:
	if not spatial is Dictionary or not spatial.get("value") is Dictionary:
		return
	var value: Dictionary = spatial["value"]
	var location = value.get("worldLocation")
	if not location is Dictionary:
		return
	track.ecef = PackedFloat64Array([location.get("x", 0.0), location.get("y", 0.0), location.get("z", 0.0)])
	var velocity = value.get("velocityVector")
	if velocity is Dictionary and not value.get("isFrozen", false):
		track.velocity = Vector3(velocity.get("xVelocity", 0.0), velocity.get("yVelocity", 0.0), velocity.get("zVelocity", 0.0))
	else:
		track.velocity = Vector3.ZERO
	var orientation = value.get("orientation")
	if orientation is Dictionary:
		track.orientation = Vector3(orientation.get("psi", 0.0), orientation.get("theta", 0.0), orientation.get("phi", 0.0))
	track.received_ms = Time.get_ticks_msec()
	track.valid = true


func _process(_delta: float) -> void:
	if georeference == null:
		return
	var ecef_to_engine := georeference.get_tx_ecef_to_engine().basis
	var origin := PackedFloat64Array([georeference.get_ecef_x(), georeference.get_ecef_y(), georeference.get_ecef_z()])
	var now := Time.get_ticks_msec()
	for id in _tracks:
		var track: Track = _tracks[id]
		if not track.valid:
			continue
		var dt := minf((now - track.received_ms) / 1000.0, max_extrapolation)
		# Offset from the origin in double precision, then into the engine frame
		var delta := Vector3(track.ecef[0] + track.velocity.x * dt - origin[0],
				track.ecef[1] + track.velocity.y * dt - origin[1],
				track.ecef[2] + track.velocity.z * dt - origin[2])
		var body := _body_axes_ecef(track.orientation)
		var forward := (ecef_to_engine * body[0]).normalized()
		var right := (ecef_to_engine * body[1]).normalized()
		var down := (ecef_to_engine * body[2]).normalized()
		# Godot axes: +X right, +Y up, -Z forward
		track.node.global_transform = Transform3D(Basis(right, -down, -forward), ecef_to_engine * delta)
		track.node.visible = true


func _unhandled_input(event: InputEvent) -> void:
	if focus_camera == null or not event is InputEventKey or not event.pressed or event.echo:
		return
	if event.keycode != focus_key:
		return
	var lla := get_first_aircraft_lla()
	if lla.is_empty():
		return
	# 400 m south of the aircraft, 150 m above it, looking north and down at it
	focus_camera.set_lla(lla[0] - 400.0 / 111000.0, lla[1], lla[2] + 150.0)
	focus_camera.set_view(0.0, -20.0)


## Body axes (forward, right, down) in ECEF from the RPR / DIS Euler angles: rotate the ECEF
## axes by psi about Z, then theta about the new Y, then phi about the new X.
static func _body_axes_ecef(angles: Vector3) -> Array[Vector3]:
	var cpsi := cos(angles.x)
	var spsi := sin(angles.x)
	var cth := cos(angles.y)
	var sth := sin(angles.y)
	var cphi := cos(angles.z)
	var sphi := sin(angles.z)
	var forward := Vector3(cth * cpsi, cth * spsi, -sth)
	var right := Vector3(sphi * sth * cpsi - cphi * spsi, sphi * sth * spsi + cphi * cpsi, sphi * cth)
	var down := Vector3(cphi * sth * cpsi + sphi * spsi, cphi * sth * spsi - sphi * cpsi, cphi * cth)
	return [forward, right, down]


## The RPR marking (ASCII bytes) as text, or the object name.
static func _marking_text(obj: SenObject) -> String:
	var marking = obj.get_property("marking")
	if marking is Dictionary and marking.get("markingData") is Array:
		var bytes := PackedByteArray()
		for b in marking["markingData"]:
			if int(b) > 0:
				bytes.append(int(b))
		var text := bytes.get_string_from_ascii().strip_edges()
		if not text.is_empty():
			return text
	return obj.name
