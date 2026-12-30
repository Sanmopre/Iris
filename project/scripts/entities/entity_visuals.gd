class_name EntityVisuals
extends RefCounted
## What an entity is shown with: its model, or its class' scene, or a cube, and the label over it. The settings are those of the
## BaseEntityManager (the groups "Visuals" and below).

var manager: BaseEntityManager
var _materials := {} # Color -> StandardMaterial3D


func _init(entity_manager: BaseEntityManager) -> void:
	manager = entity_manager


## The visual for a model and lineage: the external model of that name (when loaded; the load starts here), the
## model's built-in scene, the most specific class with a scene, else a cube.
func create(lineage: PackedStringArray, model := "") -> Node3D:
	if not model.is_empty() and manager.model_registry != null and manager.model_registry.has_model(model):
		if manager.model_registry.request(model):
			var instance := manager.model_registry.instantiate(model)
			if instance != null:
				return instance
	if manager.model_scenes.has(model) and manager.model_scenes[model] != null:
		return manager.model_scenes[model].instantiate()
	for qualified_class in lineage:
		if manager.class_scenes.has(qualified_class) and manager.class_scenes[qualified_class] != null:
			return manager.class_scenes[qualified_class].instantiate()
	var cube := MeshInstance3D.new()
	cube.name = "Cube"
	var mesh := BoxMesh.new()
	mesh.size = Vector3.ONE * cube_size(lineage)
	mesh.material = _material(for_lineage(lineage, manager.class_colors, manager.default_color))
	cube.mesh = mesh
	return cube


static func is_model(visual: Node, model_name: String) -> bool:
	return visual != null and visual.get_meta(&"iris_model", "") == model_name


func cube_size(lineage: PackedStringArray) -> float:
	return for_lineage(lineage, manager.class_cube_sizes, manager.default_cube_size)


func _material(color: Color) -> StandardMaterial3D:
	if not _materials.has(color):
		var material := StandardMaterial3D.new()
		material.albedo_color = color
		material.emission_enabled = true
		material.emission = color * 0.4
		_materials[color] = material
	return _materials[color]


## Bounds of the meshes under `node`, in the frame `node` is placed in by `to_parent` (computed from the local
## transforms: the visual may not be in the tree yet).
static func bounds(node: Node, to_parent: Transform3D) -> AABB:
	var all := AABB()
	var xform: Transform3D = to_parent * (node as Node3D).transform if node is Node3D else to_parent
	if node is VisualInstance3D and not node is Label3D:
		var box: AABB = xform * (node as VisualInstance3D).get_aabb()
		if box.size != Vector3.ZERO:
			all = box
	for child in node.get_children():
		var box := bounds(child, xform)
		if box.size == Vector3.ZERO:
			continue
		all = box if all.size == Vector3.ZERO else all.merge(box)
	return all


func create_label(text: String) -> Label3D:
	var label := Label3D.new()
	label.name = "Label"
	label.text = text
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.fixed_size = true
	# Occluded: the label is depth tested and, drawn in the opaque pass (opaque prepass), writes depth, so the
	# cloud composite (which cuts clouds by scene depth) covers it only when a cloud is in front of it
	label.no_depth_test = not manager.labels_occluded
	if manager.labels_occluded:
		label.alpha_cut = Label3D.ALPHA_CUT_OPAQUE_PREPASS
	if manager.label_max_distance > 0.0:
		label.visibility_range_end = manager.label_max_distance
		label.visibility_range_end_margin = manager.label_max_distance * 0.1
		label.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	label.pixel_size = 0.0015
	label.font_size = 24
	label.outline_size = 8
	label.layers = IrisFx.ANNOTATION_LAYER # not drawn by sensor cameras
	return label


## The label floats just above the visual whatever its attitude: half its largest extent (the radius it sweeps when
## rolling or pitching) plus a margin. Placed along the local vertical every frame (place_on_origin), so it stays
## above the entity in a bank or upside down, instead of following the body's up axis.
func place_label(entity: SenEntity) -> void:
	if entity.label == null or not is_instance_valid(entity.visual):
		return
	var box := bounds(entity.visual, Transform3D.IDENTITY)
	var radius := box.get_longest_axis_size() * 0.5 if box.size != Vector3.ZERO else 0.0
	if radius <= 0.0:
		radius = cube_size(entity.lineage) * 0.5
	entity.label_height = box.get_center().length() + radius + 1.0


## The value of the most specific class of `lineage` present in `table`.
static func for_lineage(lineage: PackedStringArray, table: Dictionary, fallback):
	for qualified_class in lineage:
		if table.has(qualified_class):
			return table[qualified_class]
	return fallback


static func lineage_matches(lineage: PackedStringArray, classes: PackedStringArray) -> bool:
	for qualified_class in classes:
		if qualified_class in lineage:
			return true
	return false
