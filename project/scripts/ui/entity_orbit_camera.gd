class_name EntityOrbitCamera
extends Node
## Orbit camera around an entity, on the free-fly GeoCamera (key F).
##
## F attaches the GeoCamera to an entity (the one nearest to the view's centre, else the first): the camera orbits
## a centre point that moves with the entity. The orbit keeps the horizon level: heading and pitch are measured in
## the local East-North-Up frame of the centre, not in the entity's body frame, so the view does not roll or pitch
## with the aircraft. F again goes back to free flight from where the camera is.
##
## While orbiting:
##   right mouse + mouse   turn around the centre (heading, pitch)
##   mouse wheel           closer / farther
##   W A S D               move the centre forward / left / back / right (horizontally, along the view's heading)
##   Q / E                 move the centre down / up; Shift = 5x faster
##   R                     centre back on the entity
##   Left / Right arrows   previous / next entity (Up / Down too), of BaseEntityManager.focus_classes, by name
##
## The camera never goes below the terrain (GeoCamera.terrain_height_now()). If a host view fills the window, F
## switches the window to the free-fly camera first (IgViewManager.set_free_fly).
##
## Timing: runs at process priority 45, after the view manager (40) and before GeoViews (50). It takes the entities'
## dead-reckoned situation for this frame (BaseEntityManager.advance_entities()), moves the floating origin with the
## GeoCamera, and GeoViews then places the entities relative to it: the entity and the camera use the same
## situation, so the entity does not jitter in the view.

signal target_changed(entity: SenEntity)

@export var entity_manager: BaseEntityManager
@export var geo_camera: GeoCamera
## Optional: gives the window to the free-fly camera while orbiting, and keeps its own controls off.
@export var view_manager: IgViewManager
@export var toggle_key := KEY_F
@export var reset_key := KEY_R

@export_group("Orbit")
## Start heading (degrees clockwise from north, relative to the entity's heading) and pitch (degrees, negative
## looks down) of the view when an entity is picked.
@export var start_heading := 30.0
@export var start_pitch := -15.0
## Start distance, in units of the entity's size (the longest edge of its visual); at least `min_distance`.
@export var start_distance_sizes := 2.5
@export var min_distance := 3.0
@export var max_distance := 50000.0
## Distance change per wheel notch.
@export_range(1.01, 2.0) var zoom_step := 1.15
## Degrees per pixel of mouse movement.
@export var mouse_sensitivity := 0.25
## Speed of the centre with WASD / QE, in distances per second (so it is the same on screen at any distance).
@export var centre_speed := 0.6
## Metres the camera keeps above the terrain.
@export var terrain_clearance := 2.0
## Show the target's name and the keys at the top of the window.
@export var show_hint := true

var target: SenEntity
## Heading and pitch of the view (degrees), distance from the centre (metres).
var heading := 0.0
var pitch := -15.0
var distance := 50.0
## The centre, relative to the entity's reference point: metres east, north, up.
var centre_offset := Vector3.ZERO

var _active := false
var _hint: Label
var _hint_layer: CanvasLayer


func _init() -> void:
	process_priority = IrisOrder.ORBIT_CAMERA


func _ready() -> void:
	if entity_manager == null:
		entity_manager = get_tree().root.find_child("BaseEntityManager", true, false) as BaseEntityManager
	if geo_camera == null:
		geo_camera = get_tree().root.find_child("GeoCamera", true, false) as GeoCamera
	if view_manager == null:
		view_manager = get_tree().root.find_child("IgViewManager", true, false) as IgViewManager
	if entity_manager != null:
		entity_manager.entity_removed.connect(_on_entity_removed)
	_hint_layer = CanvasLayer.new()
	_hint_layer.layer = 5
	add_child(_hint_layer)
	_hint = Label.new()
	_hint.theme_type_variation = &"TalosHeading"
	_hint.add_theme_color_override(&"font_outline_color", TalosTokens.BACK)
	_hint.add_theme_constant_override(&"outline_size", 5)
	_hint.position = Vector2(12, 8)
	_hint.visible = false
	_hint_layer.add_child(_hint)
	IrisDebug.watch(self, func(on: bool): _hint_layer.visible = on)
	set_process(false)


func is_active() -> bool:
	return _active


## Starts orbiting `entity` (null: the entity nearest to the centre of the view).
func start(entity: SenEntity = null) -> void:
	if entity_manager == null or geo_camera == null:
		return
	if entity == null:
		entity = _pick_start_entity()
	if entity == null:
		return
	if not _active:
		_active = true
		if view_manager != null:
			if view_manager.get_main_view() != null:
				view_manager.set_free_fly(true)
			view_manager.camera_controls_blocked = true
		geo_camera.fly_controls = false
		set_process(true)
	_set_target(entity, true)


## Back to free flight, from where the camera is.
func stop() -> void:
	if not _active:
		return
	_active = false
	target = null
	set_process(false)
	_hint.visible = false
	if view_manager != null:
		view_manager.camera_controls_blocked = false # the view manager gives the controls back
	else:
		geo_camera.fly_controls = true
	target_changed.emit(null)


## The next (`step` 1) or previous (-1) entity of the focus list.
func cycle(step: int) -> void:
	var list := entity_manager.get_focus_candidates()
	if list.is_empty():
		return
	var index := list.find(target)
	index = (index + step + list.size()) % list.size() if index >= 0 else (0 if step > 0 else list.size() - 1)
	_set_target(list[index], false)


func _set_target(entity: SenEntity, fresh: bool) -> void:
	target = entity
	centre_offset = Vector3.ZERO
	var size := _entity_size(entity)
	if fresh or distance <= 0.0:
		heading = fposmod(_entity_heading(entity) + start_heading, 360.0) # behind the entity, a little aside
		pitch = start_pitch
	distance = clampf(size * start_distance_sizes, min_distance, max_distance)
	_update_hint()
	target_changed.emit(entity)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == toggle_key:
			if _active:
				stop()
			else:
				start()
			get_viewport().set_input_as_handled()
			return
		if not _active:
			return
		match event.keycode:
			KEY_RIGHT, KEY_DOWN:
				cycle(1)
				get_viewport().set_input_as_handled()
			KEY_LEFT, KEY_UP:
				cycle(-1)
				get_viewport().set_input_as_handled()
			_:
				if event.keycode == reset_key:
					centre_offset = Vector3.ZERO
					get_viewport().set_input_as_handled()
		return
	if not _active:
		return
	if event is InputEventMouseMotion and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
		heading = fposmod(heading + event.relative.x * mouse_sensitivity, 360.0)
		pitch = clampf(pitch - event.relative.y * mouse_sensitivity, -89.0, 89.0)
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed \
			and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		var notches: float = event.factor if event.factor > 0.0 else 1.0
		var closer: bool = event.button_index == MOUSE_BUTTON_WHEEL_UP
		distance = clampf(distance * pow(zoom_step, -notches if closer else notches), min_distance, max_distance)
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if not _active:
		return
	if target == null or not is_instance_valid(target) or target.is_queued_for_deletion():
		_retarget_or_stop()
		if not _active:
			return
	geo_camera.fly_controls = false
	_move_centre(delta)
	entity_manager.advance_entities()
	_place_camera()


## WASD / QE move the centre, in the horizontal frame of the view's heading.
func _move_centre(delta: float) -> void:
	if get_viewport().gui_get_focus_owner() is LineEdit:
		return
	var move := Vector3.ZERO # x right, y forward, z up
	if Input.is_key_pressed(KEY_W): move.y += 1
	if Input.is_key_pressed(KEY_S): move.y -= 1
	if Input.is_key_pressed(KEY_D): move.x += 1
	if Input.is_key_pressed(KEY_A): move.x -= 1
	if Input.is_key_pressed(KEY_E): move.z += 1
	if Input.is_key_pressed(KEY_Q): move.z -= 1
	if move == Vector3.ZERO:
		return
	var speed := distance * centre_speed * (5.0 if Input.is_key_pressed(KEY_SHIFT) else 1.0)
	move = move.normalized() * speed * delta
	var h := deg_to_rad(heading)
	# east, north, up
	centre_offset += Vector3(move.y * sin(h) + move.x * cos(h), move.y * cos(h) - move.x * sin(h), move.z)


## The camera on the orbit sphere around the centre, looking at it. All in ECEF doubles (GDScript floats).
func _place_camera() -> void:
	var e := target.ecef
	var lla := CesiumGeoreference.ecef_to_lla(e[0], e[1], e[2])
	var enu := _enu(lla[0], lla[1])
	var cx: float = e[0] + enu[0] * centre_offset.x + enu[3] * centre_offset.y + enu[6] * centre_offset.z
	var cy: float = e[1] + enu[1] * centre_offset.x + enu[4] * centre_offset.y + enu[7] * centre_offset.z
	var cz: float = e[2] + enu[2] * centre_offset.x + enu[5] * centre_offset.y + enu[8] * centre_offset.z
	var h := deg_to_rad(heading)
	var p := deg_to_rad(pitch)
	# View direction (from the camera to the centre) in ENU at the centre
	var de := sin(h) * cos(p)
	var dn := cos(h) * cos(p)
	var du := sin(p)
	var px: float = cx - distance * (enu[0] * de + enu[3] * dn + enu[6] * du)
	var py: float = cy - distance * (enu[1] * de + enu[4] * dn + enu[7] * du)
	var pz: float = cz - distance * (enu[2] * de + enu[5] * dn + enu[8] * du)
	var cam := CesiumGeoreference.ecef_to_lla(px, py, pz)
	geo_camera.set_lla(cam[0], cam[1], cam[2])
	var ground := geo_camera.terrain_height_now()
	if not is_nan(ground) and cam[2] < ground + terrain_clearance:
		geo_camera.set_lla(cam[0], cam[1], ground + terrain_clearance)
		var up := CesiumGeoreference.lla_to_ecef(cam[0], cam[1], ground + terrain_clearance)
		px = up[0]
		py = up[1]
		pz = up[2]
	# Heading and pitch of the line of sight, in the camera's own ENU (the frames differ far from the centre)
	var cam_enu := _enu(cam[0], cam[1])
	var vx: float = cx - px
	var vy: float = cy - py
	var vz: float = cz - pz
	var ve: float = vx * cam_enu[0] + vy * cam_enu[1] + vz * cam_enu[2]
	var vn: float = vx * cam_enu[3] + vy * cam_enu[4] + vz * cam_enu[5]
	var vu: float = vx * cam_enu[6] + vy * cam_enu[7] + vz * cam_enu[8]
	var length := sqrt(ve * ve + vn * vn + vu * vu)
	if length > 1e-6:
		geo_camera.set_view(rad_to_deg(atan2(ve, vn)), rad_to_deg(asin(clampf(vu / length, -1.0, 1.0))))


## East, North, Up unit vectors in ECEF at a latitude / longitude (degrees): [ex, ey, ez, nx, ny, nz, ux, uy, uz].
static func _enu(lat_deg: float, lon_deg: float) -> PackedFloat64Array:
	var lat := deg_to_rad(lat_deg)
	var lon := deg_to_rad(lon_deg)
	return PackedFloat64Array([
		-sin(lon), cos(lon), 0.0,
		-sin(lat) * cos(lon), -sin(lat) * sin(lon), cos(lat),
		cos(lat) * cos(lon), cos(lat) * sin(lon), sin(lat)])


## The entity's heading over the ground (degrees clockwise from north), from its body forward axis.
static func _entity_heading(entity: SenEntity) -> float:
	var e := entity.ecef
	var lla := CesiumGeoreference.ecef_to_lla(e[0], e[1], e[2])
	var enu := _enu(lla[0], lla[1])
	var forward: Vector3 = entity.body_axes_ecef()[0]
	var east := forward.x * enu[0] + forward.y * enu[1] + forward.z * enu[2]
	var north := forward.x * enu[3] + forward.y * enu[4] + forward.z * enu[5]
	return rad_to_deg(atan2(east, north)) if absf(east) + absf(north) > 1e-6 else 0.0


## The candidate nearest to the centre of the view (smallest angle from the line of sight), else the first.
func _pick_start_entity() -> SenEntity:
	var list := entity_manager.get_focus_candidates()
	if list.is_empty():
		return null
	var forward := -geo_camera.global_transform.basis.z
	var best: SenEntity = null
	var best_dot := 0.5 # within about 60 degrees of the line of sight
	for entity in list:
		var to := entity.global_position - geo_camera.global_position
		if not entity.visible or to.length() < 1e-3:
			continue
		var dot := forward.dot(to.normalized())
		if dot > best_dot:
			best_dot = dot
			best = entity
	return best if best != null else list[0]


## The longest edge of the entity's visual (metres), or the manager's size for its class.
func _entity_size(entity: SenEntity) -> float:
	var box := AABB()
	var found := false
	if entity.visual != null:
		var meshes: Array[Node] = entity.visual.find_children("*", "MeshInstance3D", true, false)
		if entity.visual is MeshInstance3D:
			meshes.append(entity.visual)
		for mesh in meshes:
			var aabb: AABB = (entity.global_transform.affine_inverse() * mesh.global_transform) * mesh.get_aabb()
			box = aabb if not found else box.merge(aabb)
			found = true
	return box.get_longest_axis_size() if found and box.get_longest_axis_size() > 0.1 \
		else entity_manager.get_entity_size(entity)


func _on_entity_removed(entity: SenEntity) -> void:
	if _active and entity == target:
		target = null


func _retarget_or_stop() -> void:
	var list := entity_manager.get_focus_candidates()
	if list.is_empty():
		stop()
	else:
		_set_target(list[0], false)


func _update_hint() -> void:
	_hint.visible = show_hint and _active and target != null
	if _hint.visible:
		_hint.text = "Orbit: %s   ←/→ entity · right mouse turn · wheel distance · WASD/QE move centre · R recentre · F free camera" \
			% target.display_name
