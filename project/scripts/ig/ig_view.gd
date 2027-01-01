class_name IgView
extends Control
## One view the host defines on Sen (iris.AttachView, iris.FreeView or iris.GimbalView, project/types/stl/iris/view.stl
## and gimbal.stl), rendered by Iris: a GeoViewCamera in its own SubViewport, shown in the screen area (slot)
## IgViewManager gives it. All of the view is applied:
##
##   FreeView     position (lat, lon, alt: metres above the WGS84 ellipsoid) and orientation (yaw from north, pitch up,
##                roll right side down, degrees). Carried on between the host's updates (HostCameraMotion).
##   AttachView   follows the entity named `entity` (Sen object name, or marking): situation is the position in the
##                entity frame (x forward, y right, z up, metres) and yaw / pitch / roll relative to the entity.
##   GimbalView   the mount follows the entity at `position` (entity frame), its axes the entity's; IrisGimbal turns
##                the camera from there (function, joystick, configuration).
##   fov          null = the sensor's own field of view (EO focal length, IR optics), else
##                IgViewManager.default_vertical_fov. Set: left / right / bottom / top are the edge positions in
##                degrees from the view axis, as CIGI (left and bottom negative for a centred view); if right <= left
##                (or top <= bottom) they are read as half-angles instead. The image is letterboxed to the frustum's
##                aspect, so all four angles are exact.
##   clip         null = automatic near / far (from the height); set = those distances.
##   mirror       horizontal / vertical flips of the image.
##   sensorObject the Sen name of a sensor object (IgViewManager.find_sensor): an iris.ElectroOpticSensor makes the
##                image an EO camera's (IrisEo, IrisEoSen applies its settings), an iris.InfraredSensor a thermal
##                camera's (IrisIr and IrisIrSen).
##   glass        what stands before the view, for the rain to fall on (CameraGlass): a lens, a windscreen, or nothing.
##
## A view without a host object (setup_channel) is this computer's part of a scene shown on several (IrisChannels): it sees
## from the manager's eye (IgViewManager.get_eye), turned by `angles`, through `fov`.
##
## While the entity of an attached or gimbal view, or the named sensor object, is missing, the view shows why and does
## not render (`status`).

## A channel is drawn larger than its screen by this part of the height on every side, and the rest cut off: contact shadows,
## glow and the sea are worked out from the image and end differently at its edge, which would show between two screens.
const CHANNEL_MARGIN := 0.025
enum Kind { NONE = -1, FREE = 0, ATTACHED = 1, GIMBAL = 2, CHANNEL = 3 }
## Sensor kinds (`sensor_kind`)
enum Sensor { NONE, EO, IR }
const SENSOR_LABELS := ["", "EO", "IR"]

## The host's view object.
var sen_object: SenObject
var view_name := ""
var manager: IgViewManager
var camera: GeoViewCamera
var viewport: SubViewport

## What the view shows (parsed from the properties)
var kind := Kind.NONE
var entity_name := ""
var entity: SenEntity
var offset := Vector3.ZERO # AttachView / GimbalView: x forward, y right, z up (metres) in the entity frame
var angles := Vector3.ZERO # AttachView: yaw, pitch, roll relative to the entity; FreeView: in the local level frame
var fov = null # Dictionary or null
var clip = null # Dictionary or null
var mirror := 0
var glass := {} # kind, wipers, ice, dirt (CameraGlass); {}: as set there
## Sen name of the sensor object, and the object once found (null while missing)
var sensor_name := ""
var sensor_object: SenObject
var sensor_kind := Sensor.NONE

## Screen area given by IgViewManager; is_main: the main window.
var slot := Rect2()
var is_main := false
## "" when the view renders, else why not (shown in the view).
var status := ""

var _motion: HostCameraMotion # FreeView: between the host's updates
var _given_lla := PackedFloat64Array([0.0, 0.0, 0.0]) # FreeView: as the host has it

var _image: TextureRect
var _margin := 0 # pixels drawn beyond the screen on every side (channels)
var _background: ColorRect
var _label: Label
var _frame: ReferenceRect
var _sensor_host: IrisSensorHost # who put a sensor's camera on this view, or null


func setup(obj: SenObject, owner_manager: IgViewManager) -> void:
	sen_object = obj
	manager = owner_manager
	view_name = obj.get_name() if not obj.get_name().is_empty() else obj.get_local_name()
	if obj.is_a("iris.GimbalView"):
		kind = Kind.GIMBAL
	elif obj.is_a("iris.AttachView"):
		kind = Kind.ATTACHED
	elif obj.is_a("iris.FreeView"):
		kind = Kind.FREE
	_build()
	for property in obj.get_property_names():
		_apply(property, obj.get_property(property))
	obj.property_changed.connect(_on_property_changed)
	manager.sensors_changed.connect(_resolve_sensor)
	_resolve_sensor()
	_configure_camera()


## Makes it this computer's channel: `orientation` is yaw, pitch and roll (degrees) from where the eye looks, `edges` an
## iris.FoV as a Dictionary.
func setup_channel(channel_name: String, owner_manager: IgViewManager, orientation: Vector3, edges: Dictionary) -> void:
	manager = owner_manager
	view_name = channel_name
	kind = Kind.CHANNEL
	angles = orientation
	fov = edges
	_build()
	_configure_camera()


func _build() -> void:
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
	viewport.anisotropic_filtering_level = root_viewport.anisotropic_filtering_level
	add_child(viewport)
	camera = GeoViewCamera.new()
	camera.name = "Camera"
	camera.fov = manager.default_vertical_fov
	viewport.add_child(camera)
	camera.current = true

	_image = TextureRect.new()
	_image.name = "Image"
	_image.texture = viewport.get_texture()
	_image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_image.stretch_mode = TextureRect.STRETCH_SCALE
	_image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_image)

	_frame = ReferenceRect.new()
	_frame.name = "Frame"
	_frame.editor_only = false
	_frame.border_color = TalosTokens.LINE
	_frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_frame)

	_label = Label.new()
	_label.name = "Label"
	_label.position = Vector2(8.0, 4.0)
	_label.theme_type_variation = &"TalosHeading"
	_label.add_theme_constant_override(&"outline_size", 6)
	_label.add_theme_color_override(&"font_outline_color", TalosTokens.BACK)
	add_child(_label)


func _exit_tree() -> void:
	_set_sensor(null)
	if kind != Kind.NONE and manager.is_inside_tree():
		_place_glass(false)


func _on_property_changed(property: StringName, value: Variant) -> void:
	_apply(property, value)
	if property == &"sensorObject":
		_resolve_sensor()
	_configure_camera()
	_layout_image()


func _apply(property: StringName, value: Variant) -> void:
	var v: Variant = SenStruct._as_dict(value) if value is SenStruct else value
	match property:
		&"fov":
			fov = v if v is Dictionary else null
		&"clip":
			clip = v if v is Dictionary else null
		&"mirror":
			mirror = int(v)
		&"sensorObject":
			sensor_name = str(v)
		&"glass":
			glass = _glass_settings(v)
		&"entity":
			if str(v) != entity_name:
				entity_name = str(v)
				entity = null
		&"situation":
			if v is Dictionary:
				var p: Dictionary = _dict(v.get("position"))
				var o: Dictionary = _dict(v.get("orientation"))
				offset = Vector3(float(p.get("x", 0.0)), float(p.get("y", 0.0)), float(p.get("z", 0.0)))
				angles = Vector3(float(o.get("yaw", 0.0)), float(o.get("pitch", 0.0)), float(o.get("roll", 0.0)))
		&"position":
			if not v is Dictionary:
				return
			if kind == Kind.FREE:
				_given_lla = PackedFloat64Array([float(v.get("lat", 0.0)), float(v.get("lon", 0.0)), float(v.get("alt", 0.0))])
				camera.anchor = null
				if _motion == null:
					camera.set_lla(_given_lla[0], _given_lla[1], _given_lla[2])
				_take_free(property)
			else:
				offset = Vector3(float(v.get("x", 0.0)), float(v.get("y", 0.0)), float(v.get("z", 0.0)))
		&"orientation":
			if v is Dictionary and kind == Kind.FREE:
				angles = Vector3(float(v.get("yaw", 0.0)), float(v.get("pitch", 0.0)), float(v.get("roll", 0.0)))
				if _motion == null:
					camera.set_view(angles.x, angles.y, angles.z)
				_take_free(property)


## An iris.ViewGlass as CameraGlass has it.
static func _glass_settings(v: Variant) -> Dictionary:
	if not v is Dictionary:
		return {}
	const WIPERS := [CameraGlass.Wipers.AUTOMATIC, CameraGlass.Wipers.OFF, CameraGlass.Wipers.INTERMITTENT, CameraGlass.Wipers.SLOW,
			CameraGlass.Wipers.FAST] # iris.WiperMode
	return {"kind": clampi(int(v.get("kind", 0)), 0, 2) as CameraGlass.Kind, "wipers": WIPERS[clampi(int(v.get("wipers", 0)), 0, 4)],
			"ice": clampf(float(v.get("ice", 0.0)), 0.0, 1.0), "dirt": clampf(float(v.get("dirt", 0.0)), 0.0, 1.0)}


## Tells CameraGlass about this view: its own glass, or a part of the main image's.
func _place_glass(drawn: bool) -> void:
	var node := IrisNodes.find(manager.get_tree(), &"CameraGlass") as CameraGlass
	if node == null:
		return
	if not drawn or sensor_kind == Sensor.IR:
		node.leave(viewport, camera)
	elif kind == Kind.CHANNEL:
		var eye := manager.get_eye() as Camera3D
		node.show_main_on(viewport, null, CameraGlass.body_of(eye))
	elif is_main and sensor_kind == Sensor.NONE:
		node.host_glass = glass
		node.show_main_on(viewport, camera, entity)
	else:
		var settings := glass
		if settings.is_empty() and sensor_kind != Sensor.NONE:
			settings = {"kind": CameraGlass.Kind.LENS} # a sensor looks through its own lens, not through the windscreen
		node.show_on(viewport, camera, settings, entity)


static func _dict(v: Variant) -> Dictionary:
	if v is SenStruct:
		return SenStruct._as_dict(v)
	return v if v is Dictionary else {}


## Finds the sensor object the view names (again when sensors come and go) and puts its camera on the view.
func _resolve_sensor() -> void:
	var obj: SenObject = manager.find_sensor(sensor_name) if not sensor_name.is_empty() else null
	if obj != sensor_object:
		_set_sensor(obj)
		_configure_camera()


func _set_sensor(obj: SenObject) -> void:
	if sensor_object != null and is_instance_valid(sensor_object) \
			and sensor_object.property_changed.is_connected(_on_sensor_changed):
		sensor_object.property_changed.disconnect(_on_sensor_changed)
	sensor_object = obj
	var wanted := Sensor.NONE
	if obj != null:
		if obj.is_a("iris.ElectroOpticSensor"):
			wanted = Sensor.EO
		elif obj.is_a("iris.InfraredSensor"):
			wanted = Sensor.IR
		obj.property_changed.connect(_on_sensor_changed)
	if wanted != sensor_kind:
		_detach_sensor()
		sensor_kind = wanted
	if is_inside_tree():
		_attach_sensor()
		_set_detail()
	_update_label()


func _on_sensor_changed(_property: StringName, _value: Variant) -> void:
	_apply_sensor_settings()


## Puts the sensor's camera on this view (IrisEo, IrisIr) and applies its settings.
func _attach_sensor() -> void:
	var tree := manager.get_tree()
	match sensor_kind:
		Sensor.EO:
			_sensor_host = IrisEo.find(tree)
		Sensor.IR:
			_sensor_host = IrisIr.find(tree)
	if _sensor_host != null:
		_sensor_host.attach_view(camera, view_name)
	_apply_sensor_settings()


func _detach_sensor() -> void:
	if is_instance_valid(_sensor_host) and _sensor_host.is_inside_tree():
		_sensor_host.detach_view(camera)
	_sensor_host = null


func _apply_sensor_settings() -> void:
	if sensor_object == null:
		return
	var s := get_sensor()
	if s is EOSensor:
		IrisEoSen.apply(s, sensor_object, fov is Dictionary)
	elif s is IRSensor:
		IrisIrSen.apply(s, sensor_object, fov is Dictionary)


## The EO or IR camera of this view, or null.
func get_sensor() -> SensorCamera:
	return _sensor_host.sensor_for(camera, false) if is_instance_valid(_sensor_host) else null


## Camera frustum and clip planes from the properties.
func _configure_camera() -> void:
	if clip is Dictionary:
		camera.auto_clip_planes = false
		camera.near = maxf(float(clip.get("near", 1.0)), 0.01)
		camera.far = maxf(float(clip.get("far", 1.0e5)), camera.near + 1.0)
	else:
		camera.auto_clip_planes = true
	camera.keep_aspect = Camera3D.KEEP_HEIGHT
	camera.projection = Camera3D.PROJECTION_PERSPECTIVE
	var a := frustum_angles()
	if fov is Dictionary and a != Vector4.ZERO and slot.size != Vector2.ZERO: # off-axis once sized
		if _margin > 0: # the edges of the larger image
			var w := (tan(deg_to_rad(a.x)) + tan(deg_to_rad(a.y))) * _margin / slot.size.x
			var h := (tan(deg_to_rad(a.z)) + tan(deg_to_rad(a.w))) * _margin / slot.size.y
			a = Vector4(_widened(a.x, w), _widened(a.y, w), _widened(a.z, h), _widened(a.w, h))
		camera.set_frustum_angles(a.x, a.y, a.z, a.w)
	else:
		camera.frustum_mode = GeoViewCamera.FrustumMode.SYMMETRIC
		if get_sensor() == null: # else the sensor's optics set it
			camera.fov = manager.default_vertical_fov
	_apply_sensor_settings()
	_update_label()


static func _widened(edge: float, by: float) -> float:
	return rad_to_deg(atan(tan(deg_to_rad(edge)) + by))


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


## Gives the view its screen area (and whether it fills the main window).
func set_slot(rect: Rect2, main: bool) -> void:
	slot = rect
	is_main = main
	position = rect.position
	size = rect.size
	_frame.visible = not main
	_set_detail()
	_layout_image()
	_configure_camera()
	_update_label()


## Small views draw simpler meshes: each one draws the whole scene again, shadows included.
func _set_detail() -> void:
	var window := manager.get_viewport()
	var small := slot.size.x < window.get_visible_rect().size.x * 0.5 and sensor_kind == Sensor.NONE
	viewport.mesh_lod_threshold = window.mesh_lod_threshold * (manager.small_view_coarseness if small else 1.0)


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
	if absf(area.x - img.x) < 2.0 and absf(area.y - img.y) < 2.0:
		img = area.floor() # the same shape but for the rounding of the angles: no black line along the edge
	_margin = ceili(area.y * CHANNEL_MARGIN) if kind == Kind.CHANNEL and img == area.floor() else 0
	_image.position = ((area - img) * 0.5).floor() - Vector2(_margin, _margin)
	img += Vector2(_margin, _margin) * 2.0
	_image.size = img
	var target := Vector2i(maxi(int(img.x), 1), maxi(int(img.y), 1))
	if viewport.size != target:
		viewport.size = target
	_image.flip_h = mirror == 1 or mirror == 3
	_image.flip_v = mirror == 2 or mirror == 3


## What the view's picture is drawn in: things written over it are its children (PlaceLabels).
func picture() -> TextureRect:
	return _image


## Turns rendering on or off (hidden views, or views waiting for their entity, cost nothing).
func set_rendering(on: bool) -> void:
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if on else SubViewport.UPDATE_DISABLED
	_image.visible = on


## Places the camera for this frame, from the entities as just placed. Called by IgViewManager during
## GeoViews' placement step (after the origin moved and the entities were placed, before the cameras).
func update_placement(visible_now: bool) -> void:
	var reason := ""
	if kind == Kind.NONE:
		reason = "not a view class"
	elif kind == Kind.CHANNEL:
		var eye := manager.get_eye()
		if eye != null:
			camera.anchor = eye
			camera.set_view(angles.x, angles.y, angles.z)
		else:
			reason = "waiting for the main computer"
	elif kind != Kind.FREE:
		if entity == null or not is_instance_valid(entity) or entity.is_queued_for_deletion():
			entity = manager.entity_manager.find_entity(entity_name) if manager.entity_manager != null else null
		if entity == null:
			reason = "waiting for entity '%s'" % entity_name
		elif not entity.has_spatial or not entity.visible:
			reason = "entity '%s' has no position yet" % entity_name
	if reason.is_empty() and not sensor_name.is_empty() and sensor_object == null:
		reason = "waiting for sensor '%s'" % sensor_name
	if reason.is_empty() and kind == Kind.CHANNEL:
		pass
	elif reason.is_empty() and kind != Kind.FREE:
		camera.anchor = entity
		camera.anchor_offset = Vector3(offset.y, offset.z, offset.x) # GeoViewCamera: x right, y up, z forward
		# A gimbal's mount has the entity's axes: IrisGimbal turns the camera from there
		if kind == Kind.GIMBAL:
			camera.set_view(0.0, 0.0, 0.0)
		else:
			camera.set_view(angles.x, angles.y, angles.z)
	elif reason.is_empty():
		camera.anchor = null
		_place_free()
	if not reason.is_empty():
		camera.anchor = null
	if reason != status:
		status = reason
		_update_label()
	set_rendering(visible_now and status.is_empty())
	_place_glass(visible_now and status.is_empty())


## An update of a FreeView's place. Each one counts, also when several come in one frame; Sen's age is in real seconds.
func _take_free(property: StringName) -> void:
	if not manager.smooth_free_views:
		return
	if _motion == null:
		_motion = HostCameraMotion.new()
	if manager.entity_manager != null:
		_motion.configure(manager.entity_manager)
	_motion.update(_given_lla, angles, sen_object.get_property_commit_time(property),
		sen_object.get_property_age(property) * Engine.time_scale, IrisTime.steady())


## A FreeView where the host has it in this frame.
func _place_free() -> void:
	if not manager.smooth_free_views:
		if _motion != null: # switched off
			_motion = null
			camera.set_lla(_given_lla[0], _given_lla[1], _given_lla[2])
		# Every frame: a gimbal (IrisGimbal) turns the camera from here
		camera.set_view(angles.x, angles.y, angles.z)
		return
	if _motion == null: # switched on
		_take_free(&"position")
	_motion.situation(IrisTime.steady())
	camera.set_lla(_motion.lla[0], _motion.lla[1], _motion.lla[2])
	camera.set_view(_motion.angles.x, _motion.angles.y, _motion.angles.z)


func _update_label() -> void:
	if _label == null:
		return
	var text := view_name
	if sensor_kind != Sensor.NONE:
		text += "  [%s]" % SENSOR_LABELS[sensor_kind]
	if kind == Kind.GIMBAL:
		text += "  (gimbal)"
	if not status.is_empty():
		text += "\n" + status
	_label.text = text
	_label.visible = manager.show_ui and (not is_main or not status.is_empty() or manager.show_main_label)
