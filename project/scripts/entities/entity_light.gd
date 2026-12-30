class_name EntityLight
extends TileMaterials
## The bounced light and reflections of the place (BouncedLight) on what stands in it: the materials of the entities get them the
## way those of the tiles do. A child of the BaseEntityManager; not shared, so what else changes the tiles (rain, snow) stays off
## the entities.

var _light: BouncedLight
var _was_on := false


func _ready() -> void:
	tileset = get_parent()
	super()
	_find.call_deferred()


func _find() -> void:
	var found := get_tree().root.find_children("*", "BouncedLight", true, false)
	if found.is_empty():
		return
	_light = found[0]
	_users.append(_light)
	_orders[_light.get_instance_id()] = 10


func _process(delta: float) -> void:
	if not is_instance_valid(_light):
		return
	if _light.is_active() != _was_on:
		_was_on = not _was_on
		update()
	super(delta)


func _on_node_added(node: Node) -> void:
	if (node is MeshInstance3D or node is MultiMeshInstance3D) and tileset.is_ancestor_of(node):
		_add_materials.call_deferred(node)


## Godot gives the answer to every TileMaterials, and each takes it for its own oldest question. So the questions of the
## entities hold a place (0: no material) in the queues of the tiles, and those of the tiles in this one.
func _ask_shader(m: BaseMaterial3D, entry: Dictionary) -> void:
	var others := _all.map(func(ref): return ref.get_ref()).filter(func(n): return n != null and n.is_inside_tree())
	for other: TileMaterials in others:
		while _asked.size() < other._asked.size():
			_asked.append(0)
	for other: TileMaterials in others:
		other._asked.append(0)
	super(m, entry)
