class_name EntityViews
extends CanvasLayer
## Extra views attached to Sen entities: one SubViewport per entity (up to `max_views`), each with
## a GeoViewCamera anchored to the entity (a chase camera by default), laid out in a strip along
## the bottom of the window over the main view. The views share the main World3D, so every
## entity, the terrain, the sky and the clouds appear in all of them.
##
## Entities of `classes` get a view in the order of their names (marking), so "F-18 1" is always
## the first view. A view whose entity goes away waits for the next one.

## Entities come from this manager (default: the first BaseEntityManager in the scene).
@export var manager: BaseEntityManager
## Classes that get a view (an entity of a derived class also matches).
@export var classes := PackedStringArray(["rpr.Aircraft"])
@export_range(1, 8) var max_views := 3
## Camera position in the entity's frame (metres: x right, y up, z forward; negative z = behind).
@export var camera_offset := Vector3(0.0, 8.0, -60.0)
## Camera angles relative to the entity (degrees).
@export var camera_heading := 0.0
@export var camera_pitch := -5.0
@export var camera_fov := 50.0
## Height of the strip of views, as a fraction of the window.
@export_range(0.1, 1.0) var strip_height := 0.34
@export var margin := 6.0

var _views: Array[Dictionary] = [] # {container, viewport, camera, label, entity}


func _ready() -> void:
	if manager == null:
		for node in get_tree().root.find_children("*", "Node3D", true, false):
			if node is BaseEntityManager:
				manager = node
				break
	if manager == null:
		push_error("EntityViews: no BaseEntityManager")
		return
	for i in max_views:
		_views.append(_create_view(i))
	_layout()
	get_viewport().size_changed.connect(_layout)
	manager.entity_added.connect(func(_e): _assign.call_deferred())
	manager.entity_removed.connect(func(_e): _assign.call_deferred())
	_assign()


## The camera of each view (index = view), for tests and other scripts.
func get_cameras() -> Array[GeoViewCamera]:
	var cameras: Array[GeoViewCamera] = []
	for view in _views:
		cameras.append(view.camera)
	return cameras


## The entity each view follows (null for an empty view).
func get_entities() -> Array:
	return _views.map(func(view): return view.entity if is_instance_valid(view.entity) else null)


func _create_view(index: int) -> Dictionary:
	var container := SubViewportContainer.new()
	container.name = "View%d" % (index + 1)
	container.stretch = true
	container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(container)
	var viewport := SubViewport.new()
	viewport.name = "Viewport"
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	viewport.msaa_3d = get_viewport().msaa_3d
	viewport.screen_space_aa = get_viewport().screen_space_aa
	viewport.scaling_3d_mode = get_viewport().scaling_3d_mode
	viewport.scaling_3d_scale = get_viewport().scaling_3d_scale
	viewport.anisotropic_filtering_level = get_viewport().anisotropic_filtering_level
	container.add_child(viewport)
	var camera := GeoViewCamera.new()
	camera.name = "Camera"
	camera.fov = camera_fov
	camera.anchor_offset = camera_offset
	camera.set_view(camera_heading, camera_pitch)
	viewport.add_child(camera)
	camera.current = true
	var label := Label.new()
	label.name = "Label"
	label.position = Vector2(8.0, 4.0)
	label.theme_type_variation = &"TalosHeading"
	label.add_theme_constant_override(&"outline_size", 6)
	label.add_theme_color_override(&"font_outline_color", TalosTokens.BACK)
	container.add_child(label)
	var frame := ReferenceRect.new()
	frame.name = "Frame"
	frame.editor_only = false
	frame.border_color = TalosTokens.LINE
	frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	container.add_child(frame)
	return {container = container, viewport = viewport, camera = camera, label = label, entity = null}


func _layout() -> void:
	var size := get_viewport().get_visible_rect().size
	var count := _views.size()
	var height := size.y * strip_height
	var width := (size.x - margin * (count + 1)) / count
	for i in count:
		var container: SubViewportContainer = _views[i].container
		container.position = Vector2(margin + i * (width + margin), size.y - height - margin)
		container.size = Vector2(width, height)


## Gives each view an entity: the matching ones, sorted by name.
func _assign() -> void:
	if manager == null:
		return
	var candidates: Array[SenEntity] = []
	for entity in manager.get_entities():
		if not entity.is_queued_for_deletion() and _matches(entity):
			candidates.append(entity)
	candidates.sort_custom(func(a, b): return a.display_name.naturalnocasecmp_to(b.display_name) < 0)
	for i in _views.size():
		var view: Dictionary = _views[i]
		var entity: SenEntity = candidates[i] if i < candidates.size() else null
		view.entity = entity
		view.camera.anchor = entity
		view.container.visible = entity != null
		view.label.text = entity.display_name if entity != null else ""


func _matches(entity: SenEntity) -> bool:
	if classes.is_empty():
		return true
	for qualified_class in classes:
		if entity.is_sen_class(qualified_class):
			return true
	return false
