class_name IrisModelRegistry
extends RefCounted
## External models (README.md, "External models"): glTF files with a YAML descriptor, loaded at run time from the models
## folders: the models that come with Iris (res://models: see its CREDITS.md), then the configuration's folder
## (IrisConfig.models_dir, sen_configuration.yaml: modelsPath), whose models win over Iris' own of the same name.
##
## A model is either
##   <models>/<name>/model.yaml          (one folder per model; the folder name is the model name)
##   <models>/<name>.model.yaml          (descriptors side by side, e.g. next to the .glb files)
## and `name:` in the descriptor overrides the name. entity_mappings.yaml maps DIS entity types to these names.
## <models>/sets.yaml names groups of models (`car_sedan: [corolla, ...]`): a DIS type mapped to a set shows one of them,
## chosen from the entity's name, so an entity keeps its model on every computer and in every run (resolve()).
##
## Descriptors are read when the folder is scanned; a glTF is loaded the first time an entity needs it (or at scan
## time with `preload: true`), on a worker thread: GLTFDocument -> scene -> PackedScene, cached and instantiated once
## per entity. A model under res:// (its `file` a glTF or a .tscn) is a scene Godot has imported: compressed textures,
## mipmaps and levels of detail, loaded one after the other on a thread of its own. Problems (a descriptor that does not validate, a
## glTF that does not load) are reported and the model is left out: the entity keeps its built-in visual.

## A model finished loading (`ok`: it can be instantiated now).
signal model_loaded(model_name: String, ok: bool)

## Meshes of fewer triangles are drawn as they are at any distance.
const SIMPLIFY_FROM := 500
## Degrees between two faces that count as one smooth surface, and as an edge (Godot's import uses the same).
const MERGE_ANGLE := 25.0
const SPLIT_ANGLE := 60.0
const DESCRIPTOR := "model.yaml"
const FLAT_SUFFIX := ".model.yaml"
const SETS := "sets.yaml"
## The models that come with Iris.
const BUILT_IN_DIR := "res://models"
const NO_TASK := -1
## Meta of a model's root: its rotors, measured (Array[RotorBlades.Measured]).
const ROTORS := &"iris_rotors"

static var _shared: IrisModelRegistry

var models_dir := ""
## Load glTF files on a worker thread (false: on the calling thread, as tests do).
var threaded := true
var verbose := true

var _definitions := {} # name -> IrisModelDefinition
var _sets := {} # name -> PackedStringArray of model names (sets.yaml)
var _scenes := {} # name -> PackedScene
var _failed := {} # name -> error text
var _loading := {} # name -> WorkerThreadPool task id (NO_TASK: an imported scene waiting for its turn)
var _imported: Array[String] = [] # imported scenes to load, in order
var _thread: Thread # loads the first of _imported
var _problems_reported := {} # name -> true, so binding problems are printed once per model


## The registry of Iris' own models and the configuration's models folder (IrisConfig.models_dir), scanned on first use.
static func shared() -> IrisModelRegistry:
	if _shared == null:
		_shared = IrisModelRegistry.new()
		_shared.add_dir(BUILT_IN_DIR)
		var tree := Engine.get_main_loop() as SceneTree
		var config := tree.root.get_node_or_null(^"IrisConfig") if tree != null else null
		if config != null and not str(config.get("models_dir")).is_empty():
			_shared.add_dir(str(config.get("models_dir")))
	return _shared


## Reads every descriptor of `dir` (replacing what was read before).
func scan(dir: String) -> void:
	models_dir = dir
	_definitions.clear()
	_sets.clear()
	_scenes.clear()
	_failed.clear()
	add_dir(dir)


## Reads every descriptor of `dir`, over those read before: a model of the same name takes the place of the older one.
func add_dir(dir: String) -> void:
	if dir.is_empty():
		return
	if not DirAccess.dir_exists_absolute(dir):
		if dir != BUILT_IN_DIR:
			push_warning("IrisModelRegistry: the models folder %s does not exist: no external models" % dir)
		return
	models_dir = dir
	var descriptors := {} # path -> default name
	for sub in DirAccess.get_directories_at(dir):
		var path := dir.path_join(sub).path_join(DESCRIPTOR)
		if FileAccess.file_exists(path):
			descriptors[path] = sub
	for file_name in DirAccess.get_files_at(dir):
		if file_name.to_lower().ends_with(FLAT_SUFFIX):
			descriptors[dir.path_join(file_name)] = file_name.substr(0, file_name.length() - FLAT_SUFFIX.length())
	var found := {}
	for path in descriptors:
		var definition := IrisModelDefinition.from_file(path, descriptors[path])
		for warning in definition.warnings:
			push_warning("IrisModelRegistry: " + warning)
		if not definition.is_valid():
			for error in definition.errors:
				push_error("IrisModelRegistry: " + error)
			continue
		if found.has(definition.name):
			push_warning("IrisModelRegistry: model '%s' is defined twice; %s wins" % [definition.name, path])
		found[definition.name] = definition
	for model_name in found:
		_definitions[model_name] = found[model_name]
		_scenes.erase(model_name)
		_failed.erase(model_name)
	_read_sets(dir.path_join(SETS))
	if verbose:
		print("IrisModelRegistry: %d model(s) in %s: %s" % [found.size(), dir, ", ".join(found.keys())])
	for model_name in found:
		if found[model_name].preload_model:
			request(model_name)


func _read_sets(path: String) -> void:
	if not FileAccess.file_exists(path):
		return
	var values = IrisModelDefinition.read_yaml(path)
	if not values is Dictionary:
		push_error("IrisModelRegistry: %s: not a YAML map" % path)
		return
	for set_name in values:
		var members := PackedStringArray()
		if values[set_name] is Array:
			for member in values[set_name]:
				if _definitions.has(str(member)):
					members.append(str(member))
				else:
					push_warning("IrisModelRegistry: %s: %s: there is no model '%s'" % [path, set_name, member])
		if not members.is_empty():
			_sets[str(set_name)] = members


## The model to show for `model_name`: itself, or if it names a set, the member chosen by `key` (the entity's name).
func resolve(model_name: String, key: String) -> String:
	if _definitions.has(model_name) or not _sets.has(model_name):
		return model_name
	return pick(_sets[model_name], key)


## One of `names`, always the same for the same `key`, on every computer.
static func pick(names: PackedStringArray, key: String) -> String:
	return names[IrisFx.random([key, "model"]).randi() % names.size()] if not names.is_empty() else ""


func get_sets() -> Dictionary:
	return _sets


func has_model(model_name: String) -> bool:
	return _definitions.has(model_name)


func get_model_names() -> PackedStringArray:
	return PackedStringArray(_definitions.keys())


func get_definition(model_name: String) -> IrisModelDefinition:
	return _definitions.get(model_name)


func is_loaded(model_name: String) -> bool:
	return _scenes.has(model_name)


func is_loading(model_name: String) -> bool:
	return _loading.has(model_name)


## Why a model could not be loaded ("" if it did not fail).
func get_error(model_name: String) -> String:
	return _failed.get(model_name, "")


## Starts loading a model if it is not loaded, loading or failed. Returns true if the model is (now) loaded.
func request(model_name: String) -> bool:
	if _scenes.has(model_name):
		return true
	if not _definitions.has(model_name) or _failed.has(model_name) or _loading.has(model_name):
		return false
	var definition: IrisModelDefinition = _definitions[model_name]
	if verbose:
		print("IrisModelRegistry: loading %s (%s)" % [model_name, definition.file])
	if not threaded:
		_finish(model_name, _load_scene(definition))
		return _scenes.has(model_name)
	if definition.file.begins_with("res://"):
		_loading[model_name] = NO_TASK
		_imported.append(model_name)
		if _imported.size() == 1:
			var tree := Engine.get_main_loop() as SceneTree
			tree.process_frame.connect(_load_imported)
			tree.root.tree_exiting.connect(_stop_loading)
		return false
	_loading[model_name] = WorkerThreadPool.add_task(_load_task.bind(model_name, definition), false,
		"Iris model " + model_name)
	return false


## A new instance of a loaded model: a Node3D (the model root, placed in the body frame by the descriptor's
## transform) with the glTF scene and an ArticulationDriver ("Articulations") under it. Null if not loaded.
func instantiate(model_name: String) -> Node3D:
	var packed: PackedScene = _scenes.get(model_name)
	if packed == null:
		return null
	var definition: IrisModelDefinition = _definitions[model_name]
	var root := Node3D.new()
	root.name = "Model_" + model_name.validate_node_name()
	root.set_meta(&"iris_model", model_name)
	root.transform = definition.placement()
	root.set_meta(&"iris_light_places", packed.get_meta(&"iris_light_places", {}))
	root.set_meta(WingShape.META, packed.get_meta(WingShape.META, {}))
	root.set_meta(ROTORS, packed.get_meta(ROTORS, []))
	var scene := packed.instantiate() as Node3D
	root.add_child(scene)
	if not definition.articulations.is_empty():
		var driver := ArticulationDriver.new()
		driver.name = "Articulations"
		root.add_child(driver)
		var problems := driver.setup(definition, scene)
		if not problems.is_empty() and not _problems_reported.has(model_name):
			_problems_reported[model_name] = true
			for problem in problems:
				push_warning("IrisModelRegistry: %s: %s" % [model_name, problem])
		driver.apply_pose()
	return root


## The driver of an instance made by instantiate() (null if the model has no articulations).
static func get_driver(instance: Node) -> ArticulationDriver:
	return instance.get_node_or_null(^"Articulations") as ArticulationDriver if instance != null else null


## Imported scenes: one after the other on a thread of its own, looked at once per frame. Not on Godot's worker threads: loading
## a scene waits for shaders, which those threads compile. Several at once, while the terrain loads as well, held them all, and
## Iris locked up for good (seen with Godot 4.7 and 4.8).
func _load_imported() -> void:
	if _thread != null:
		if _thread.is_alive():
			return
		var result: Variant = _thread.wait_to_finish()
		_thread = null
		var loaded: String = _imported.pop_front()
		if _definitions.has(loaded):
			_finish(loaded, result)
	while not _imported.is_empty() and not _definitions.has(_imported[0]):
		_loading.erase(_imported.pop_front()) # scan() has forgotten it
	var tree := Engine.get_main_loop() as SceneTree
	if _imported.is_empty():
		tree.process_frame.disconnect(_load_imported)
		tree.root.tree_exiting.disconnect(_stop_loading)
		return
	_thread = Thread.new()
	_thread.start(_load_scene.bind(_definitions[_imported[0]]))


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _thread != null:
		_thread.wait_to_finish()


## Iris closes: a thread must not outlive what it works with.
func _stop_loading() -> void:
	_imported.clear()
	if _thread != null:
		_thread.wait_to_finish()
		_thread = null


func _load_task(model_name: String, definition: IrisModelDefinition) -> void:
	var result: Variant = _load_scene(definition)
	_finish.call_deferred(model_name, result)


func _finish(model_name: String, result: Variant) -> void:
	if _loading.has(model_name):
		if _loading[model_name] != NO_TASK:
			WorkerThreadPool.wait_for_task_completion(_loading[model_name])
		_loading.erase(model_name)
	if result is PackedScene:
		_scenes[model_name] = result
		if verbose:
			print("IrisModelRegistry: %s loaded" % model_name)
		model_loaded.emit(model_name, true)
	else:
		_failed[model_name] = str(result)
		push_error("IrisModelRegistry: %s: %s" % [model_name, result])
		model_loaded.emit(model_name, false)


## The model's file -> PackedScene with its rotors measured (meta ROTORS), or the error text. Runs on a worker thread.
static func _load_scene(definition: IrisModelDefinition) -> Variant:
	var start := Time.get_ticks_msec()
	var file := definition.file
	var scene: Node3D
	if file.begins_with("res://"):
		var imported := ResourceLoader.load(file) as PackedScene
		if imported == null:
			return "cannot load the scene %s" % file
		if definition.rotors.is_empty():
			if definition.effects.any(func(e): return e.kind in ["vortex", "contrail"]): # an aircraft: its wings are wanted
				var aircraft := imported.instantiate()
				imported.set_meta(WingShape.META, WingShape.measure(aircraft, definition.placement()))
				aircraft.free()
			return imported
		scene = imported.instantiate() as Node3D
	else:
		var document := GLTFDocument.new()
		var state := GLTFState.new()
		# Textures stay in memory (no import step at run time to extract or compress them)
		state.handle_binary_image = GLTFState.HANDLE_BINARY_IMAGE_MODE_EMBED_AS_UNCOMPRESSED
		var error := document.append_from_file(file, state)
		if error != OK:
			return "cannot read %s (%s)" % [file, error_string(error)]
		scene = document.generate_scene(state) as Node3D
	if scene == null:
		return "%s has no scene" % file
	_prepare(scene, scene)
	var rotors := RotorBlades.prepare(scene, definition)
	_simplify(scene)
	var packed := PackedScene.new()
	var packing := packed.pack(scene)
	packed.set_meta(&"iris_light_places", AircraftLights.find_places(scene, definition.placement()))
	packed.set_meta(WingShape.META, WingShape.measure(scene, definition.placement()))
	packed.set_meta(ROTORS, rotors)
	scene.free()
	if packing != OK:
		return "cannot pack the scene of %s (%s)" % [file, error_string(packing)]
	print("IrisModelRegistry: %s read in %d ms" % [file.get_file(), Time.get_ticks_msec() - start])
	return packed


## Simpler versions of the larger meshes, which Godot draws when the model covers few pixels. Imported scenes have them; glTF
## files read at run time come without. Meshes used by several nodes stay shared.
static func _simplify(scene: Node) -> void:
	var done := {}
	for node: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
		var mesh := node.mesh as ArrayMesh
		if mesh == null:
			continue
		if not done.has(mesh):
			done[mesh] = _with_levels(mesh)
		node.mesh = done[mesh]


static func _with_levels(mesh: ArrayMesh) -> ArrayMesh:
	var triangles := 0
	for surface in mesh.get_surface_count():
		if mesh.surface_get_primitive_type(surface) != Mesh.PRIMITIVE_TRIANGLES:
			return mesh
		triangles += mesh.surface_get_array_index_len(surface) / 3
	if triangles < SIMPLIFY_FROM or mesh.get_blend_shape_count() > 0:
		return mesh
	var levels := ImporterMesh.from_mesh(mesh)
	levels.generate_lods(MERGE_ANGLE, SPLIT_ANGLE, [])
	var out := levels.get_mesh()
	out.resource_name = mesh.resource_name
	return out


## Owners for packing; mipmaps for the textures (runtime glTF textures have none: they shimmer at distance);
## animation players never play on their own.
static func _prepare(node: Node, root: Node) -> void:
	if node != root and node.owner == null:
		node.owner = root
	if node is MeshInstance3D and node.mesh != null:
		var mesh: Mesh = node.mesh
		for surface in mesh.get_surface_count():
			var material := mesh.surface_get_material(surface) as BaseMaterial3D
			if material == null:
				continue
			var holes := material.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
			for texture_param in [BaseMaterial3D.TEXTURE_ALBEDO, BaseMaterial3D.TEXTURE_NORMAL,
					BaseMaterial3D.TEXTURE_ORM, BaseMaterial3D.TEXTURE_ROUGHNESS, BaseMaterial3D.TEXTURE_METALLIC,
					BaseMaterial3D.TEXTURE_EMISSION, BaseMaterial3D.TEXTURE_AMBIENT_OCCLUSION]:
				var texture := material.get_texture(texture_param) as ImageTexture
				if texture == null or texture.has_meta(&"iris_mipmaps"):
					continue
				var image := texture.get_image()
				if image != null and not image.has_mipmaps() and not image.is_compressed():
					# holes (leaves, hair, fences) keep their share of the picture in the distance
					image.generate_mipmaps(false, holes and texture_param == BaseMaterial3D.TEXTURE_ALBEDO, material.alpha_scissor_threshold)
					texture.set_image(image)
				texture.set_meta(&"iris_mipmaps", true)
	if node is AnimationPlayer:
		node.autoplay = ""
		node.active = false
	for child in node.get_children():
		_prepare(child, root)
