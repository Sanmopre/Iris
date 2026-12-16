class_name IrisGimbal
extends Node
## Gimbals on Iris' cameras: the glue to the optional iris_gimbal module (res://addons/iris_gimbal, Gimbal; see its
## README). Without the module this node does nothing: no Gimbal page in the debug panel, iris.GimbalView objects
## look along their mount.
##
## - Every host iris.GimbalView gets a gimbal (by the view's name), driven by the view object (IrisGimbalSen: function,
##   joystick, configuration). Its mount is where IgView places it: `position` on the entity, the entity's axes.
## - The free-fly GeoCamera ("free") can get one too, from the keys and the debug panel: its mount is the local level
##   frame facing north. While that gimbal is off the camera is the user's again. (Other host views can get one from
##   code with gimbal_for(); their mount is their own placement.)
## - Gimbals step in GeoViews' placement step, after the entities and the views were placed
##   (IgViewManager.views_placed), so a tracked entity is seen where it is drawn this frame.
## - Targets are entities by Sen object name or marking (BaseEntityManager.find_entity), followed while placed.
## - Keys (free-fly camera): `track_key` (F8) tracks the next entity (the focus candidates, by name); Shift+F8 holds the
##   ground point at the centre of the image; Ctrl+F8 releases the camera. Looking around with the mouse while the
##   gimbal is on holds the new direction.
## - Sen: the host's iris.GimbalView objects (project/types/stl/iris/gimbal.stl); what each gimbal does goes back in
##   the view's iris.ViewFeedback (IrisViewFeedback, IrisGimbalSen.feedback()).
## - Profiles: the module's (addons/iris_gimbal/profiles) and the configuration folder's gimbal_profiles/*.json. A
##   GimbalView without a configuration gets `default_profile`; with one, that profile with the view's values.
## The module's classes are only reached through `load` and duck typing, so deleting addons/iris_gimbal leaves Iris
## working.

const MODULE := "res://addons/iris_gimbal/camera_gimbal.gd"
const PROFILE_MODULE := "res://addons/iris_gimbal/gimbal_profile.gd"
## Name of the free-fly camera's gimbal.
const FREE_CAMERA := "free"
## CameraGimbal.Mode.OFF
const MODE_OFF := 0

signal gimbals_changed

@export var geo_camera: Camera3D
@export var entity_manager: Node
## Host views (found in the tree when empty).
@export var view_manager: Node
@export var track_key := KEY_F8
## Profile of new gimbals ("" = the first one).
@export var default_profile := "Airborne turret (15 in)"
@export var verbose := true

var _gimbals := {} # camera name -> Gimbal
var _profiles := {} # profile name -> path
var _sen: IrisGimbalSen
var _placed_frame := -1
var _track_index := -1


## True when the iris_gimbal module is installed.
static func available() -> bool:
	return ResourceLoader.exists(MODULE)


static func find(tree: SceneTree) -> IrisGimbal:
	return tree.get_first_node_in_group(&"iris_gimbal") as IrisGimbal if tree != null else null


func _ready() -> void:
	add_to_group(&"iris_gimbal")
	if not available():
		return
	if geo_camera == null:
		geo_camera = IrisEo._find_type(get_tree().root, "GeoCamera") as Camera3D
	if entity_manager == null:
		entity_manager = get_tree().get_first_node_in_group(&"entity_manager")
		if entity_manager == null:
			entity_manager = IrisEo._find_type(get_tree().root, "BaseEntityManager")
	if view_manager == null:
		view_manager = get_tree().get_first_node_in_group(&"ig_view_manager")
		if view_manager == null:
			view_manager = IrisEo._find_type(get_tree().root, "IgViewManager")
	if view_manager != null and view_manager.has_signal(&"views_placed"):
		view_manager.connect(&"views_placed", _step_all)
	if view_manager != null and view_manager.has_signal(&"views_changed"):
		view_manager.connect(&"views_changed", prune)
	add_to_group(GeoViews.PLACERS)
	scan_profiles()
	_sen = IrisGimbalSen.new(self)


## Finds the profiles again: the module's and <configuration folder>/gimbal_profiles.
func scan_profiles() -> void:
	var dirs := PackedStringArray()
	var config := get_node_or_null(^"/root/IrisConfig")
	if config != null and not str(config.get(&"config_dir")).is_empty():
		var dir := str(config.get(&"config_dir")).path_join("gimbal_profiles")
		if DirAccess.dir_exists_absolute(dir):
			dirs.append(dir)
	_profiles = load(PROFILE_MODULE).scan(dirs) if available() else {}


func available_profiles() -> PackedStringArray:
	return PackedStringArray(_profiles.keys())


## A profile by name (a GimbalProfile), or null.
func load_profile(profile_name: String) -> RefCounted:
	if not _profiles.has(profile_name):
		return null
	return load(PROFILE_MODULE).from_file(_profiles[profile_name])


## The camera a name stands for: FREE_CAMERA or a host view's name.
func camera_of(camera_name: String) -> Camera3D:
	if camera_name == FREE_CAMERA:
		return geo_camera
	var view := _view(camera_name)
	return view.get(&"camera") if view != null else null


func _view(camera_name: String) -> Node:
	if view_manager == null or camera_name == FREE_CAMERA:
		return null
	var view: Node = view_manager.call(&"get_view", camera_name)
	if view == null:
		for v in view_manager.call(&"get_views"):
			if str(v.view_name) == camera_name:
				return v
	return view


## Names of the cameras a gimbal can be put on: FREE_CAMERA and the host views.
func camera_names() -> PackedStringArray:
	var names := PackedStringArray()
	if geo_camera != null:
		names.append(FREE_CAMERA)
	if view_manager != null:
		for v in view_manager.call(&"get_views"):
			names.append(str(v.view_name))
	return names


## The gimbal of a camera (made, off, when `create`), or null (or without the module).
func gimbal_for(camera_name: String, create := true) -> RefCounted:
	var g: RefCounted = _gimbals.get(camera_name)
	if g != null:
		if g.call(&"get_camera") == camera_of(camera_name):
			return g
		g.call(&"set_camera", camera_of(camera_name)) # the view's camera was made again
		return g
	if not create or not available():
		return null
	var camera := camera_of(camera_name)
	if camera == null:
		return null
	g = (load(MODULE) as GDScript).new(camera)
	if _profiles.is_empty():
		scan_profiles() # asked before _ready (the debug panel builds its pages first)
	var p := load_profile(default_profile)
	if p == null and not _profiles.is_empty():
		p = load_profile(_profiles.keys()[0])
	if p != null:
		g.call(&"set_profile", p)
	g.set(&"target_resolver", _resolve_target)
	g.connect(&"mode_changed", _on_mode_changed.bind(camera_name))
	_gimbals[camera_name] = g
	gimbals_changed.emit()
	return g


## Gimbals now: camera name -> Gimbal.
func get_gimbals() -> Dictionary:
	return _gimbals


## Forgets the gimbals of views that are gone.
func prune() -> void:
	var names := {}
	for n in camera_names():
		names[n] = true
	if _sen != null:
		_sen.prune(names)
	for camera_name in _gimbals.keys():
		if not names.has(camera_name):
			_gimbals[camera_name].call(&"release")
			_gimbals.erase(camera_name)
			gimbals_changed.emit()


func _resolve_target(target_name: String) -> Node3D:
	if entity_manager == null:
		return null
	var entity: Node = entity_manager.call(&"find_entity", target_name)
	if entity == null or not is_instance_valid(entity) or entity.is_queued_for_deletion():
		return null
	if not bool(entity.get(&"has_spatial")):
		return null
	return entity as Node3D


func _on_mode_changed(mode: int, camera_name: String) -> void:
	if verbose:
		var g: RefCounted = _gimbals.get(camera_name)
		var names: Array = (load(MODULE) as GDScript).get_script_constant_map().get("MODE_NAMES", [])
		var what: String = names[mode] if mode < names.size() else str(mode)
		if g != null and not str(g.get(&"target_name")).is_empty():
			what += " " + str(g.get(&"target_name"))
		print("IrisGimbal: %s: %s" % [camera_name, what])


# ---------------------------------------------------------------------------------------------------- placement

## GeoViews.PLACERS: without host views, the gimbals step here (with them, once the views are placed).
func place_on_origin() -> void:
	if view_manager == null or not view_manager.has_signal(&"views_placed"):
		if entity_manager != null:
			entity_manager.call(&"ensure_placed")
		_step_all()


## Moves every gimbal that is on and points its camera. Once per frame.
func _step_all() -> void:
	var frame := Engine.get_process_frames()
	if frame == _placed_frame:
		return
	_placed_frame = frame
	var delta := get_process_delta_time()
	# Every GimbalView has a gimbal
	if view_manager != null:
		for view in view_manager.call(&"get_views"):
			if int(view.get(&"kind")) == IgView.Kind.GIMBAL and not _gimbals.has(str(view.view_name)):
				gimbal_for(str(view.view_name))
	for camera_name in _gimbals:
		var g: RefCounted = _gimbals[camera_name]
		if int(g.get(&"mode")) == MODE_OFF and not _is_gimbal_view(camera_name):
			continue
		var camera := camera_of(camera_name)
		if camera == null:
			continue
		if g.call(&"get_camera") != camera:
			g.call(&"set_camera", camera)
		if camera_name != FREE_CAMERA:
			var view := _view(camera_name)
			if view == null or not str(view.get(&"status")).is_empty():
				continue # waiting for its entity: nothing to point
			# The view placed its camera this frame: its angles are the mount's
			g.set(&"mount_angles", Vector3(camera.get(&"heading"), camera.get(&"pitch"), camera.get(&"roll")))
			if int(view.get(&"kind")) == IgView.Kind.GIMBAL and _sen != null:
				_sen.update(camera_name, view.get(&"sen_object"), g, delta)
		g.call(&"step", delta)


func _is_gimbal_view(camera_name: String) -> bool:
	var view := _view(camera_name)
	return view != null and int(view.get(&"kind")) == IgView.Kind.GIMBAL


## What the gimbal of a GimbalView does (iris.GimbalFeedback as a Dictionary), or {} without one.
func feedback(view_name: String) -> Dictionary:
	var g: RefCounted = _gimbals.get(view_name)
	if g == null or _sen == null:
		return {}
	return _sen.feedback(view_name, g)


# ---------------------------------------------------------------------------------------------------- keys

func _unhandled_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo or event.keycode != track_key:
		return
	if geo_camera == null:
		return
	if not available():
		push_warning("IrisGimbal: the gimbal module is not installed (addons/iris_gimbal)")
		return
	get_viewport().set_input_as_handled()
	var g := gimbal_for(FREE_CAMERA)
	if g == null:
		return
	if event.ctrl_pressed:
		g.call(&"release")
	elif event.shift_pressed:
		var err: String = g.call(&"lock_point")
		if not err.is_empty():
			push_warning("IrisGimbal: " + err)
	else:
		track_next(g)


## Tracks the next of the entity manager's focus candidates (by name) with the free-fly camera's gimbal.
func track_next(g: RefCounted = null) -> String:
	g = g if g != null else gimbal_for(FREE_CAMERA)
	if g == null or entity_manager == null or not entity_manager.has_method(&"get_focus_candidates"):
		return "no entities"
	var candidates: Array = entity_manager.call(&"get_focus_candidates")
	if candidates.is_empty():
		return "no entities"
	_track_index = (_track_index + 1) % candidates.size()
	var entity: Node = candidates[_track_index]
	var entity_name := str(entity.get(&"sen_object").get_name()) if entity.get(&"sen_object") != null else str(entity.name)
	return g.call(&"track", entity_name)


func _exit_tree() -> void:
	_sen = null
