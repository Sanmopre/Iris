class_name IgView
extends Control
## One ig_interface.View (or SensorView; or the same classes of the earlier sen_ig_gateway package) defined by the
## host on Sen, rendered by Iris: a GeoViewCamera in its own
## SubViewport, shown in the screen area (slot) IgViewManager gives it. All of View is applied:
##
##   viewType  FreeCamera      geodetic position (lat, lon, alt: metres above the WGS84 ellipsoid) and
##                             orientation (yaw from north, pitch up, roll right side down, degrees).
##             AttachedCamera  follows the entity named `entity` (Sen object name, or marking):
##                             Situation: position in the entity frame (x forward, y right, z up, metres) and
##                                        yaw / pitch / roll relative to the entity;
##                             ViewPoint: a viewpoint of the entity's model (IgViewManager.viewpoint_for()).
##             OrbitCamera     on a sphere around the entity (azimuth clockwise from the nose, elevation up,
##                             radius), looking at `pointToFocus` (entity frame, as Situation). lockYaw /
##                             lockPitch / lockRoll: the orbit ignores that angle of the entity (lockYaw keeps
##                             it north-referenced, lockPitch and lockRoll keep it level).
##   fov       null = the IG default (IgViewManager.default_vertical_fov). Set: left / right / bottom / top
##             are the edge positions in degrees from the view axis, as CIGI (left and bottom negative for a
##             centred view); if right <= left (or top <= bottom) they are read as half-angles instead. The
##             image is letterboxed to the frustum's aspect, so all four angles are exact.
##   clip      null = automatic near / far (from the height); set = those distances.
##   projection           perspective or orthographicParallel (vertical extent: the vertical field of view
##                        at the orbit radius, or IgViewManager.orthographic_distance).
##   pixelReplicationMode none, 1x2, 2x1, 2x2 (horizontal x vertical): rendered at 1/n and enlarged.
##   mirror               horizontal / vertical flips of the image.
##   reorder              bringToTop: drawn above the other insets (IgViewManager).
##   SensorView           sensorType ir: a thermal camera (Infrared / ThermalEffect: a fake but plausible
##                        thermal image), params gain / bright its gain and level. eo / nvg / sar / blank:
##                        image effects on the visible scene (sensor_view.gdshader).
##
## While the entity of an attached or orbit view is missing, the view shows why and does not render.

enum Kind { NONE = -1, FREE = 0, ATTACHED = 1, ORBIT = 2 }
const REPLICATION := [Vector2i(1, 1), Vector2i(1, 2), Vector2i(2, 1), Vector2i(2, 2)]
const SENSOR_SHADER := preload("res://scripts/ig/sensor_view.gdshader")
## SensorType (eo, nvg, ir, sar, blank) -> shader mode
const SENSOR_MODES := [0, 1, 2, 3, 4]
const SENSOR_LABELS := ["EO", "NVG", "IR", "SAR", "blank"]
const SENSOR_IR := 2
const SENSOR_EO := 0

## The host's View object.
var sen_object: SenObject
var view_name := ""
var manager: IgViewManager
var camera: GeoViewCamera
var viewport: SubViewport
## Placed every frame for orbit views; the camera follows it.
var rig: Node3D

## What the view shows (parsed from the properties)
var kind := Kind.NONE
var entity_name := ""
var entity: SenEntity
var viewpoint := -1 # ig_interface.ViewPoint, or -1 for a Situation
var situation_offset := Vector3.ZERO # x forward, y right, z up (metres)
var situation_angles := Vector3.ZERO # yaw, pitch, roll (degrees)
var free_angles := Vector3.ZERO # FreeCamera: yaw, pitch, roll (degrees)
var orbit := {}
var fov = null # Dictionary or null
var clip = null # Dictionary or null
var replication := 0
var projection := 0
var reorder := 0
var mirror := 0
var sensor_type := -1 # -1: not a SensorView
var sensor_gain := 1.0
var sensor_bright := 0.0

## Screen area given by IgViewManager; is_main: the main window.
var slot := Rect2()
var is_main := false
## "" when the view renders, else why not (shown in the view).
var status := ""

var _image: TextureRect
var _background: ColorRect
var _label: Label
var _material: ShaderMaterial
var _frame: ReferenceRect
var _thermal: ThermalEffect
var _eo: Node # EOSensor (IrisEo), for SensorViews of type eo
var _ir: Node # IRSensor (IrisIr), for SensorViews of type ir


func setup(obj: SenObject, owner_manager: IgViewManager) -> void:
	sen_object = obj
	manager = owner_manager
	view_name = obj.get_name() if not obj.get_name().is_empty() else obj.get_local_name()
	name = view_name.validate_node_name()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true

	_background = ColorRect.new()
	_background.name = "Background"
	_background.color = Color.BLACK
	_background.set_anchors_preset(Control.PRESET_FULL_RECT)
	_background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_background)

	viewport = SubViewport.new()
	viewport.name = "Viewport"
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var root_viewport := manager.get_tree().root
	viewport.msaa_3d = root_viewport.msaa_3d
	viewport.screen_space_aa = root_viewport.screen_space_aa
	viewport.scaling_3d_mode = root_viewport.scaling_3d_mode
	viewport.scaling_3d_scale = root_viewport.scaling_3d_scale
	viewport.use_debanding = root_viewport.use_debanding
	add_child(viewport)
	camera = GeoViewCamera.new()
	camera.name = "Camera"
	camera.fov = manager.default_vertical_fov
	viewport.add_child(camera)
	camera.current = true
	rig = Node3D.new()
	rig.name = "OrbitRig"
	viewport.add_child(rig)

	_image = TextureRect.new()
	_image.name = "Image"
	_image.texture = viewport.get_texture()
	_image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_image.stretch_mode = TextureRect.STRETCH_SCALE
	_image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_material = ShaderMaterial.new()
	_material.shader = SENSOR_SHADER
	_image.material = _material
	add_child(_image)

	_frame = ReferenceRect.new()
	_frame.name = "Frame"
	_frame.editor_only = false
	_frame.border_color = Color(1, 1, 1, 0.6)
	_frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_frame)

	_label = Label.new()
	_label.name = "Label"
	_label.position = Vector2(8.0, 4.0)
	_label.add_theme_font_size_override(&"font_size", 15)
	_label.add_theme_constant_override(&"outline_size", 6)
	_label.add_theme_color_override(&"font_outline_color", Color.BLACK)
	add_child(_label)

	for property in obj.get_property_names():
		_apply(property, obj.get_property(property))
	obj.property_changed.connect(_on_property_changed)
	_configure_camera()


func _on_property_changed(property: StringName, value: Variant) -> void:
	_apply(property, value)
	_configure_camera()
	_layout_image()
	if property == &"reorder":
		manager.request_layout()


func _apply(property: StringName, value: Variant) -> void:
	match property:
		&"viewType":
			_parse_view_type(value)
		&"fov":
			fov = _enabled(value)
		&"clip":
			clip = _enabled(value)
		&"pixelReplicationMode":
			replication = clampi(int(value), 0, REPLICATION.size() - 1)
		&"projection":
			projection = int(value)
		&"reorder":
			reorder = int(value)
		&"mirror":
			mirror = int(value)
		&"sensorType":
			sensor_type = clampi(int(value), 0, SENSOR_MODES.size() - 1)
		&"params":
			if value is Dictionary:
				sensor_gain = float(value.get("gain", 1.0))
				sensor_bright = float(value.get("bright", 0.0))


## An optional struct: the value or null. The earlier sen_ig_gateway interface has the struct always, with an
## `enable` flag instead.
static func _enabled(value: Variant) -> Variant:
	if not value is Dictionary:
		return null
	if value.has("enable") and not bool(value["enable"]):
		return null
	return value


func _parse_view_type(v: Variant) -> void:
	kind = Kind.NONE
	entity = null
	entity_name = ""
	if not v is Dictionary:
		return
	var value: Dictionary = v.get("value", {}) if v.get("value") is Dictionary else {}
	match int(v.get("key", -1)):
		0:
			kind = Kind.FREE
			var p: Dictionary = value.get("position", {})
			var o: Dictionary = value.get("orientation", {})
			camera.anchor = null
			camera.set_lla(float(p.get("lat", 0.0)), float(p.get("lon", 0.0)), float(p.get("alt", 0.0)))
			free_angles = Vector3(float(o.get("yaw", 0.0)), float(o.get("pitch", 0.0)), float(o.get("roll", 0.0)))
			camera.set_view(free_angles.x, free_angles.y, free_angles.z)
		1:
			kind = Kind.ATTACHED
			entity_name = str(value.get("entity", ""))
			var s: Variant = value.get("situation", {})
			viewpoint = -1
			situation_offset = Vector3.ZERO
			situation_angles = Vector3.ZERO
			if s is Dictionary and int(s.get("key", -1)) == 0:
				viewpoint = int(s.get("value", 0))
			elif s is Dictionary and s.get("value") is Dictionary:
				var p: Dictionary = s.value.get("position", {})
				var o: Dictionary = s.value.get("orientation", {})
				situation_offset = Vector3(p.get("x", 0.0), p.get("y", 0.0), p.get("z", 0.0))
				situation_angles = Vector3(o.get("yaw", 0.0), o.get("pitch", 0.0), o.get("roll", 0.0))
		2:
			kind = Kind.ORBIT
			entity_name = str(value.get("entity", ""))
			var p: Dictionary = value.get("position", {})
			var f: Dictionary = value.get("pointToFocus", {})
			orbit = {
				azimuth = float(p.get("azimuth", 0.0)), elevation = float(p.get("elevation", 0.0)),
				radius = float(p.get("radius", 100.0)),
				focus = Vector3(f.get("x", 0.0), f.get("y", 0.0), f.get("z", 0.0)),
				lock_roll = bool(value.get("lockRoll", false)), lock_pitch = bool(value.get("lockPitch", false)),
				lock_yaw = bool(value.get("lockYaw", false)),
			}


## Camera projection, frustum, clip planes and sensor effect from the properties.
func _configure_camera() -> void:
	if clip is Dictionary:
		camera.auto_clip_planes = false
		camera.near = maxf(float(clip.get("near", 1.0)), 0.01)
		camera.far = maxf(float(clip.get("far", 1.0e5)), camera.near + 1.0)
	else:
		camera.auto_clip_planes = true
	camera.keep_aspect = Camera3D.KEEP_HEIGHT
	var angles := frustum_angles()
	if projection == 1: # orthographicParallel
		camera.frustum_mode = GeoViewCamera.FrustumMode.SYMMETRIC
		camera.projection = Camera3D.PROJECTION_ORTHOGONAL
		_update_orthographic_size()
	elif fov is Dictionary and angles != Vector4.ZERO and slot.size != Vector2.ZERO: # off-axis once sized
		camera.set_frustum_angles(angles.x, angles.y, angles.z, angles.w)
	else:
		camera.frustum_mode = GeoViewCamera.FrustumMode.SYMMETRIC
		camera.projection = Camera3D.PROJECTION_PERSPECTIVE
		camera.fov = manager.default_vertical_fov
	_update_thermal()
	_update_eo()
	if sensor_type >= 0 and (_thermal != null or _eo != null or _ir != null):
		# IR: the thermal camera makes the image (gain and level are applied there); EO: the EO camera (IrisEo)
		if _thermal != null:
			_thermal.gain = 1.6 * (sensor_gain if sensor_gain > 0.0 else 1.0)
			_thermal.level = sensor_bright
		_material.set_shader_parameter(&"mode", 0)
		_material.set_shader_parameter(&"gain", 1.0)
		_material.set_shader_parameter(&"level", 0.0)
		_material.set_shader_parameter(&"noise", 0.0)
	elif sensor_type >= 0:
		_material.set_shader_parameter(&"mode", SENSOR_MODES[sensor_type])
		_material.set_shader_parameter(&"gain", maxf(sensor_gain, 0.0) if sensor_gain != 0.0 else 1.0)
		_material.set_shader_parameter(&"level", sensor_bright)
		_material.set_shader_parameter(&"noise", 0.12 if SENSOR_MODES[sensor_type] == 1 else 0.0)
	else:
		_material.set_shader_parameter(&"mode", 0)
		_material.set_shader_parameter(&"gain", 1.0)
		_material.set_shader_parameter(&"level", 0.0)
	_update_label()


## SensorView ir: an IR camera (IrisIr, the optional iris_ir module), else Iris' simple thermal look (Infrared).
func _update_thermal() -> void:
	var ir := IrisIr.find(manager.get_tree())
	var wants_ir := sensor_type == SENSOR_IR and ir != null and IrisIr.available()
	if wants_ir:
		_ir = ir.attach_view(camera, view_name, sensor_gain, sensor_bright)
	elif _ir != null:
		if ir != null:
			ir.detach_view(camera)
		_ir = null
	var infrared := Infrared.find(manager.get_tree())
	var wants := sensor_type == SENSOR_IR and infrared != null and _ir == null
	if wants and _thermal == null:
		_thermal = infrared.make_thermal(camera)
	elif not wants and _thermal != null:
		if infrared != null:
			infrared.restore(camera)
		_thermal = null


## SensorView eo: an EO camera (IrisEo, the optional iris_eo module), else the plain image.
func _update_eo() -> void:
	var eo := IrisEo.find(manager.get_tree())
	var wants := sensor_type == SENSOR_EO and eo != null and IrisEo.available()
	if wants:
		_eo = eo.attach_view(camera, view_name, sensor_gain, sensor_bright)
	elif _eo != null:
		if eo != null:
			eo.detach_view(camera)
		_eo = null


## Edge angles in GeoViewCamera's convention (left, right, bottom, top: degrees from the axis to each edge,
## positive outwards), or Vector4.ZERO without a usable fov.
func frustum_angles() -> Vector4:
	if not fov is Dictionary:
		return Vector4.ZERO
	var l := float(fov.get("left", 0.0))
	var r := float(fov.get("right", 0.0))
	var b := float(fov.get("bottom", 0.0))
	var t := float(fov.get("top", 0.0))
	var h := Vector2(-l, r) if r > l else Vector2(l, r) # signed edge positions, else half-angles
	var v := Vector2(-b, t) if t > b else Vector2(b, t)
	var out := Vector4(clampf(h.x, -89.0, 89.0), clampf(h.y, -89.0, 89.0), clampf(v.x, -89.0, 89.0), clampf(v.y, -89.0, 89.0))
	if tan(deg_to_rad(out.x)) + tan(deg_to_rad(out.y)) <= 1e-4 or tan(deg_to_rad(out.z)) + tan(deg_to_rad(out.w)) <= 1e-4:
		return Vector4.ZERO
	return out


## Width / height of the image the view wants (0 = any: fill the slot).
func wanted_aspect() -> float:
	var a := frustum_angles()
	if a == Vector4.ZERO:
		return 0.0
	return (tan(deg_to_rad(a.x)) + tan(deg_to_rad(a.y))) / (tan(deg_to_rad(a.z)) + tan(deg_to_rad(a.w)))


func _update_orthographic_size() -> void:
	if projection != 1:
		return
	var a := frustum_angles()
	var vertical := tan(deg_to_rad(a.z)) + tan(deg_to_rad(a.w)) if a != Vector4.ZERO \
			else 2.0 * tan(deg_to_rad(manager.default_vertical_fov * 0.5))
	var distance: float = orbit.get("radius", manager.orthographic_distance) if kind == Kind.ORBIT else manager.orthographic_distance
	camera.size = maxf(absf(distance) * vertical, 1.0)


## Gives the view its screen area (and whether it fills the main window).
func set_slot(rect: Rect2, main: bool) -> void:
	slot = rect
	is_main = main
	position = rect.position
	size = rect.size
	_frame.visible = not main
	_layout_image()
	_configure_camera()
	_update_label()


func _layout_image() -> void:
	if _image == null:
		return
	var area := slot.size
	var img := area
	var aspect := wanted_aspect()
	if aspect > 0.0 and area.y > 0.0:
		if area.x / area.y > aspect:
			img = Vector2(area.y * aspect, area.y)
		else:
			img = Vector2(area.x, area.x / aspect)
	img = img.floor()
	_image.position = ((area - img) * 0.5).floor()
	_image.size = img
	var rep: Vector2i = REPLICATION[replication]
	var target := Vector2i(maxi(int(img.x) / rep.x, 1), maxi(int(img.y) / rep.y, 1))
	if viewport.size != target:
		viewport.size = target
	_image.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST if rep != Vector2i.ONE else CanvasItem.TEXTURE_FILTER_LINEAR
	_image.flip_h = mirror == 1 or mirror == 3
	_image.flip_v = mirror == 2 or mirror == 3


## Turns rendering on or off (hidden views, or views waiting for their entity, cost nothing).
func set_rendering(on: bool) -> void:
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if on else SubViewport.UPDATE_DISABLED
	_image.visible = on


## Places the camera for this frame, from the entities as just placed. Called by IgViewManager during
## GeoViews' placement step (after the origin moved and the entities were placed, before the cameras).
func update_placement(visible_now: bool) -> void:
	var reason := ""
	if kind == Kind.NONE:
		reason = "no viewType"
	elif kind != Kind.FREE:
		if entity == null or not is_instance_valid(entity) or entity.is_queued_for_deletion():
			entity = manager.entity_manager.find_entity(entity_name) if manager.entity_manager != null else null
		if entity == null:
			reason = "waiting for entity '%s'" % entity_name
		elif not entity.has_spatial or not entity.visible:
			reason = "entity '%s' has no position yet" % entity_name
	if reason.is_empty() and kind == Kind.ATTACHED:
		var offset := situation_offset
		var angles := situation_angles
		if viewpoint >= 0:
			var vp: PackedFloat64Array = manager.viewpoint_for(entity, viewpoint)
			offset = Vector3(vp[0], vp[1], vp[2])
			angles = Vector3(vp[3], vp[4], vp[5])
		camera.anchor = entity
		camera.anchor_offset = Vector3(offset.y, offset.z, offset.x) # GeoViewCamera: x right, y up, z forward
		camera.set_view(angles.x, angles.y, angles.z)
	elif reason.is_empty() and kind == Kind.ORBIT:
		_place_rig()
		camera.anchor = rig
		camera.anchor_offset = Vector3.ZERO
		camera.set_view(0.0, 0.0, 0.0)
		_update_orthographic_size()
	elif reason.is_empty():
		camera.anchor = null
		# Every frame: a gimbal (IrisGimbal) turns the camera from here
		camera.set_view(free_angles.x, free_angles.y, free_angles.z)
	if not reason.is_empty():
		camera.anchor = null
	if reason != status:
		status = reason
		_update_label()
	set_rendering(visible_now and status.is_empty() and not (sensor_type >= 0 and SENSOR_MODES[sensor_type] == 4))
	if sensor_type >= 0:
		_material.set_shader_parameter(&"time", Time.get_ticks_msec() * 0.001)


## Orbit: the rig at the camera's place, looking at the focus point.
func _place_rig() -> void:
	var georeference := camera.georeference
	if georeference == null:
		return
	var lla := entity.get_lla()
	var lat := deg_to_rad(lla[0])
	var lon := deg_to_rad(lla[1])
	var b := georeference.get_tx_ecef_to_engine().basis
	var east := (b * Vector3(-sin(lon), cos(lon), 0.0)).normalized()
	var north := (b * Vector3(-sin(lat) * cos(lon), -sin(lat) * sin(lon), cos(lat))).normalized()
	var up := (b * Vector3(cos(lat) * cos(lon), cos(lat) * sin(lon), sin(lat))).normalized()
	var e := entity.global_transform.orthonormalized()
	# The entity's yaw / pitch / roll in the local level frame (NED angles)
	var f := -e.basis.z
	var yaw := atan2(f.dot(east), f.dot(north))
	var pitch := asin(clampf(f.dot(up), -1.0, 1.0))
	var side := f.cross(up)
	side = side.normalized() if side.length() > 1e-6 else e.basis.x
	var level_up := side.cross(f).normalized()
	var roll := atan2(e.basis.y.dot(side), e.basis.y.dot(level_up))
	# Reference frame: the entity's, without the locked angles
	if orbit.lock_yaw: yaw = 0.0
	if orbit.lock_pitch: pitch = 0.0
	if orbit.lock_roll: roll = 0.0
	var fr := (east * sin(yaw) + north * cos(yaw)) * cos(pitch) + up * sin(pitch)
	var hr := fr.cross(up)
	hr = hr.normalized() if hr.length() > 1e-6 else (east * cos(yaw) - north * sin(yaw))
	var u0 := hr.cross(fr).normalized()
	var rr := hr * cos(roll) - u0 * sin(roll)
	var ur := u0 * cos(roll) + hr * sin(roll)
	var az := deg_to_rad(orbit.azimuth)
	var el := deg_to_rad(orbit.elevation)
	var pos := e.origin + (fr * cos(el) * cos(az) + rr * cos(el) * sin(az) + ur * sin(el)) * float(orbit.radius)
	var focus: Vector3 = orbit.focus
	var target := e.origin + fr * focus.x + rr * focus.y + ur * focus.z
	var dir := target - pos
	if dir.length() < 1e-3:
		dir = fr
	var cam_up := ur if absf(dir.normalized().dot(ur)) < 0.999 else fr
	rig.global_transform = Transform3D(Basis.looking_at(dir, cam_up), pos)


func _update_label() -> void:
	if _label == null:
		return
	var text := view_name
	if sensor_type >= 0:
		text += "  [%s]" % SENSOR_LABELS[sensor_type]
	if not status.is_empty():
		text += "\n" + status
	_label.text = text
	_label.visible = not is_main or not status.is_empty() or manager.show_main_label
