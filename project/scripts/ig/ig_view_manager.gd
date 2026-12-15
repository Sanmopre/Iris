class_name IgViewManager
extends CanvasLayer
## Renders the views the host defines on Sen (ig_interface.View and derived classes such as SensorView, or the
## Unreal IG's mirror.CinematicCamera) on `bus`. Each View becomes an IgView: a GeoViewCamera in a SubViewport
## that applies everything the View says (see ig_view.gd).
##
## Screen: one view (`main_view`, else the first by name) fills the window; the others are insets in a column
## on the right. While a host view fills the window, the free-fly GeoCamera does not render: it only follows that
## view (within `recenter_distance`), so the floating origin and the sky stay where the host looks.
## Keys: `toggle_key` (F2) switches the window between the host view and the free-fly GeoCamera (the host views
## then all become insets); `cycle_key` (F4) puts the next view in the main window.
##
## Layout from the host (iris.DisplayConfiguration, see set_viewports()): each viewport puts the view named by its
## `camera` at a pixel rectangle of the window (scaled when the window is not `windowSize`); views in no viewport are
## hidden. Without viewports, or when none of their cameras exists, the automatic layout above is used.
##
## Views are placed during GeoViews' placement step (group GeoViews.PLACERS), right after the entities, so a
## view attached to an entity sees the entity where it is drawn this frame: no lag, no jitter.

signal views_changed
## Every frame, once the views were placed (GeoViews' placement step, before the cameras): what turns their cameras
## (IrisGimbal) does it here.
signal views_placed

## Entities the views attach to (default: the first BaseEntityManager in the scene).
@export var entity_manager: BaseEntityManager
## The free-fly camera (default: the first GeoCamera in the scene).
@export var geo_camera: GeoCamera
## Sen bus the host publishes its views on.
@export var bus := "ig.env"
## Classes rendered as views (and the classes derived from them).
@export var view_classes := PackedStringArray(["ig_interface.View", "sen_ig_gateway.View"])
## Only these views (object names); empty = every View on the bus.
@export var view_names := PackedStringArray()
## View shown in the main window ("" = the first by name).
@export var main_view := ""
## Show a host view in the main window (off: host views are insets over the free-fly view).
@export var use_main_window := true
@export var toggle_key := KEY_F2
@export var cycle_key := KEY_F4
## The floating origin (the GeoCamera) is moved to the main view when the view is farther than this from it
## (metres). Moving it re-places every tile, so not every frame; engine coordinates stay precise to ~1 mm at 10 km.
@export var recenter_distance := 2000.0
## Show the view's name in the main window too.
@export var show_main_label := true
@export var verbose := true

@export_group("Insets")
## Width of an inset, as a fraction of the window; its height follows the window's aspect.
@export_range(0.05, 0.5) var inset_width := 0.24
@export var margin := 8.0

@export_group("Defaults")
## Vertical field of view (degrees) of views without `fov`.
@export var default_vertical_fov := 50.0
## Distance (metres) that sets the extent of orthographic views that are not orbit views.
@export var orthographic_distance := 1000.0
## Viewpoints of the entity models (AttachedCamera with a ViewPoint), by class, most specific first:
## class -> {viewpoint name (otw, cockpit, backView, flc, payload, tipLeftWing, tipRightWing) ->
## [x forward, y right, z up (metres), yaw, pitch, roll (degrees)]}. Missing ones come from
## `default_viewpoints`, scaled by the size of the entity's visual.
@export var class_viewpoints: Dictionary[String, Dictionary] = {}
## Viewpoints of any model, positions in units of the entity's size: [x, y, z, yaw, pitch, roll]. The defaults
## stay outside the placeholder cubes (half a size from the centre), e.g. otw / cockpit just ahead of the nose.
@export var default_viewpoints: Dictionary[String, PackedFloat64Array] = {
	"otw": PackedFloat64Array([0.55, 0.0, 0.1, 0.0, 0.0, 0.0]),
	"cockpit": PackedFloat64Array([0.55, 0.0, 0.1, 0.0, -3.0, 0.0]),
	"backView": PackedFloat64Array([-1.5, 0.0, 0.35, 0.0, -8.0, 0.0]),
	"flc": PackedFloat64Array([0.52, 0.0, -0.05, 0.0, -3.0, 0.0]),
	"payload": PackedFloat64Array([0.0, 0.0, -0.3, 0.0, -90.0, 0.0]),
	"tipLeftWing": PackedFloat64Array([0.0, -0.55, 0.0, 0.0, 0.0, 0.0]),
	"tipRightWing": PackedFloat64Array([0.0, 0.55, 0.0, 0.0, 0.0, 0.0]),
}

var _subscription: SenSubscription
var _views := {} # SenObject id -> IgView
var _free_fly := false
## While true, the free-fly GeoCamera's own controls stay off (another node drives it, e.g. EntityOrbitCamera).
var camera_controls_blocked := false:
	set(value):
		camera_controls_blocked = value
		request_layout()
var _main: IgView
var _layout_pending := false
var _geo_camera_controls := true
var _external := false
## iris.Viewport dictionaries {camera, position {x, y}, size {width, height}} and the window size they refer to
var _viewports: Array = []
var _viewports_window := Vector2.ZERO


func _init() -> void:
	layer = -1 # under the other UI layers
	process_priority = 40 # before GeoViews (50): the origin follows the main view


func _ready() -> void:
	if entity_manager == null:
		entity_manager = _find(get_tree().root, "BaseEntityManager") as BaseEntityManager
	if geo_camera == null:
		geo_camera = _find(get_tree().root, "GeoCamera") as GeoCamera
	if geo_camera != null:
		_geo_camera_controls = geo_camera.fly_controls
	add_to_group(GeoViews.PLACERS)
	get_viewport().size_changed.connect(request_layout)
	if entity_manager != null:
		entity_manager.entity_added.connect(func(_e): request_layout())
	if not _external:
		_open()


func _open() -> void:
	var sen := get_node_or_null(^"/root/Sen") as SenClient
	if sen == null:
		push_error("IgViewManager: no Sen autoload (enable the Godot Sen plugin)")
		return
	_subscription = sen.open("SELECT * FROM %s" % bus)
	_subscription.object_added.connect(_on_object_added)
	_subscription.object_removed.connect(_on_object_removed)
	_subscription.error.connect(func(message): push_error("IgViewManager: %s" % message))
	for obj in _subscription.get_objects():
		_on_object_added(obj)


func _exit_tree() -> void:
	_close()
	_set_root_3d(true)


func _close() -> void:
	if _subscription != null:
		_subscription.object_added.disconnect(_on_object_added)
		_subscription.object_removed.disconnect(_on_object_removed)
		for obj in _subscription.get_objects():
			_on_object_removed(obj)
		if _subscription.is_open():
			_subscription.close()
	_subscription = null


## Stops subscribing to `bus` on its own: the objects come from add_object() / remove_object() (IrisSenControl
## routes the objects of its queries here).
func set_external_feed(on: bool) -> void:
	if on == _external:
		return
	_external = on
	_close()
	if not on and is_node_ready():
		_open()


## An object from an external feed (ignored unless it is a view).
func add_object(obj: SenObject) -> void:
	_on_object_added(obj)


func remove_object(obj: SenObject) -> void:
	_on_object_removed(obj)


## The host's layout: iris.Viewport dictionaries ({camera, position: {x, y}, size: {width, height}}, pixels of a
## window of `window_size`). Empty: the automatic layout.
func set_viewports(viewports: Array, window_size := Vector2.ZERO) -> void:
	_viewports = viewports.duplicate(true)
	_viewports_window = window_size
	request_layout()


## The views in the host's layout now: view name -> Rect2 in the window (empty with the automatic layout).
func get_viewport_slots() -> Dictionary:
	var out := {}
	if _free_fly:
		return out
	var window := get_viewport().get_visible_rect().size
	var scale := Vector2.ONE
	if _viewports_window.x > 0 and _viewports_window.y > 0:
		scale = window / _viewports_window
	for vp in _viewports:
		if not vp is Dictionary:
			continue
		var view := get_view(str(vp.get("camera", "")))
		if view == null or out.has(view.view_name):
			continue
		var pos: Dictionary = vp.get("position", {})
		var size: Dictionary = vp.get("size", {})
		out[view.view_name] = Rect2(Vector2(float(pos.get("x", 0)), float(pos.get("y", 0))) * scale,
			Vector2(float(size.get("width", 1)), float(size.get("height", 1))) * scale)
	return out


## The views, sorted by name.
func get_views() -> Array[IgView]:
	var out: Array[IgView] = []
	for id in _views:
		out.append(_views[id])
	out.sort_custom(func(a, b): return a.view_name.naturalnocasecmp_to(b.view_name) < 0)
	return out


func get_view(view_object_name: String) -> IgView:
	for id in _views:
		if _views[id].view_name == view_object_name:
			return _views[id]
	return null


## The view in the main window, or null (free-fly mode, or no views).
func get_main_view() -> IgView:
	return _main if _host_owns_window() else null


## Switches the main window between the host view and the free-fly GeoCamera.
func set_free_fly(on: bool) -> void:
	if on and _host_owns_window() and geo_camera != null and _main.status.is_empty():
		_sync_geo_camera(_main) # free flight starts where the host view was
	_free_fly = on
	request_layout()


## Puts `view` in the main window.
func set_main(view_object_name: String) -> void:
	main_view = view_object_name
	request_layout()


func request_layout() -> void:
	if not _layout_pending:
		_layout_pending = true
		_layout.call_deferred()


## Viewpoint `viewpoint` (ig_interface.ViewPoint) of the entity's model: [x forward, y right, z up, yaw, pitch,
## roll], metres and degrees.
func viewpoint_for(entity: SenEntity, viewpoint: int) -> PackedFloat64Array:
	var key: String = str(SenBasicTypes.ViewPoint.find_key(viewpoint)) if SenBasicTypes.ViewPoint.values().has(viewpoint) else "otw"
	for qualified_class in entity.lineage:
		if class_viewpoints.has(qualified_class) and class_viewpoints[qualified_class].has(key):
			return PackedFloat64Array(class_viewpoints[qualified_class][key])
	var v: PackedFloat64Array = default_viewpoints.get(key, PackedFloat64Array([0, 0, 0, 0, 0, 0])).duplicate()
	var scale := entity_manager.get_entity_size(entity) if entity_manager != null else 10.0
	for i in 3:
		v[i] *= scale
	return v


func _on_object_added(obj: SenObject) -> void:
	if _views.has(obj.get_id()) or not _is_view(obj):
		return
	if not view_names.is_empty() and not (obj.get_local_name() in view_names or obj.get_name() in view_names):
		return
	var view := IgView.new()
	add_child(view)
	view.setup(obj, self)
	_views[obj.get_id()] = view
	if verbose:
		print("[IgViewManager] + view %s (%s)" % [view.view_name, obj.get_sen_class()])
	request_layout()
	views_changed.emit()


func _is_view(obj: SenObject) -> bool:
	for qualified_class in view_classes:
		if obj.is_a(qualified_class):
			return true
	return false


func _on_object_removed(obj: SenObject) -> void:
	var view: IgView = _views.get(obj.get_id())
	if view == null:
		return
	_views.erase(obj.get_id())
	if verbose:
		print("[IgViewManager] - view %s" % view.view_name)
	if view == _main:
		_main = null
	view.queue_free()
	request_layout()
	views_changed.emit()


func _host_owns_window() -> bool:
	return use_main_window and not _free_fly and _main != null and is_instance_valid(_main)


func _layout() -> void:
	_layout_pending = false
	var views := get_views()
	var slots := get_viewport_slots()
	if not slots.is_empty():
		_layout_viewports(views, slots)
		return
	_main = null
	if use_main_window:
		for view in views:
			if view.view_name == main_view:
				_main = view
		if _main == null and not views.is_empty():
			_main = views[0]
	var window := get_viewport().get_visible_rect().size
	var insets: Array[IgView] = []
	for view in views:
		if view != _main or not _host_owns_window():
			insets.append(view)
	# bringToTop first (top of the column, drawn above the others)
	insets.sort_custom(func(a, b):
		if a.reorder != b.reorder:
			return a.reorder > b.reorder
		return a.view_name.naturalnocasecmp_to(b.view_name) < 0)
	if _host_owns_window():
		_main.visible = true
		_main.set_slot(Rect2(Vector2.ZERO, window), true)
		move_child(_main, 0)
	var w := window.x * inset_width
	var h := w * window.y / maxf(window.x, 1.0)
	var y := margin
	for view in insets:
		var fits := y + h <= window.y - margin + 0.5
		view.visible = fits # views that do not fit are hidden and do not render
		if fits:
			view.set_slot(Rect2(Vector2(window.x - w - margin, y), Vector2(w, h)), false)
			y += h + margin
	# Drawing order: the main view first, then the insets, bringToTop ones last (on top)
	for i in range(insets.size() - 1, -1, -1):
		move_child(insets[i], -1)
	_set_root_3d(not _host_owns_window())
	if geo_camera != null:
		geo_camera.fly_controls = _geo_camera_controls and not camera_controls_blocked if not _host_owns_window() \
			else false


## The host's layout: the views of `slots` at their rectangles, the others hidden. The first viewport's view counts as
## the main one (the floating origin follows it).
func _layout_viewports(views: Array[IgView], slots: Dictionary) -> void:
	var window := get_viewport().get_visible_rect().size
	_main = null
	for vp in _viewports:
		var view := get_view(str(vp.get("camera", ""))) if vp is Dictionary else null
		if view != null and slots.has(view.view_name):
			_main = view
			break
	for view in views:
		view.visible = slots.has(view.view_name)
		if view.visible:
			var rect: Rect2 = slots[view.view_name]
			view.set_slot(rect, rect.size.is_equal_approx(window))
	for vp in _viewports: # drawing order: the order of the viewports, the last on top
		var view := get_view(str(vp.get("camera", ""))) if vp is Dictionary else null
		if view != null and view.visible:
			move_child(view, -1)
	_set_root_3d(false)
	if geo_camera != null:
		geo_camera.fly_controls = false


## The window's own 3D rendering (the GeoCamera view): off while a host view fills the window.
func _set_root_3d(on: bool) -> void:
	var root := get_tree().root if is_inside_tree() else null
	if root == null:
		return
	root.disable_3d = not on
	if geo_camera != null and is_instance_valid(geo_camera):
		geo_camera.current = on


func _process(_delta: float) -> void:
	# The floating origin (GeoCamera) follows the host's main view, from where the view was placed last frame
	# (all placement is relative to the origin, in double precision, so the origin need not be exactly there).
	if not _host_owns_window() or geo_camera == null or not _main.status.is_empty():
		return
	if _main.camera.global_position.length() > recenter_distance:
		_sync_geo_camera(_main)


## Moves the GeoCamera (and the floating origin) to the view's camera, looking the same way.
func _sync_geo_camera(view: IgView) -> void:
	var lla := view.camera.get_lla()
	geo_camera.set_lla(lla[0], lla[1], lla[2])
	var enu := geo_camera.get_enu_basis()
	var f := -view.camera.global_transform.basis.z
	geo_camera.set_view(rad_to_deg(atan2(f.dot(enu[0]), f.dot(enu[1]))), rad_to_deg(asin(clampf(f.dot(enu[2]), -1.0, 1.0))))


## GeoViews.PLACERS: the entities are placed, then the views attached to them; then views_placed.
func place_on_origin() -> void:
	if entity_manager != null:
		entity_manager.ensure_placed()
	for id in _views:
		var view: IgView = _views[id]
		view.update_placement(view.visible)
	views_placed.emit()


func _unhandled_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	if event.keycode == toggle_key and not _views.is_empty():
		set_free_fly(not _free_fly)
		if verbose:
			print("[IgViewManager] main window: %s" % ("free-fly camera" if _free_fly else "host view"))
	elif event.keycode == cycle_key and _views.size() > 1:
		var views := get_views()
		var index := views.find(_main)
		set_main(views[(index + 1) % views.size()].view_name)
		_free_fly = false
		if verbose:
			print("[IgViewManager] main window: %s" % main_view)


static func _find(node: Node, type_name: String) -> Node:
	for child in node.find_children("*", "", true, false):
		if child.get_script() != null and child.get_script().get_global_name() == type_name:
			return child
	return null
