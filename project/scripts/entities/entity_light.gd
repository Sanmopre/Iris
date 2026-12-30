class_name EntityLight
extends Node
## The bounced light and reflections of the place (BouncedLight) on what stands in it: the models of the entities get them the same way
## as the tiles do. A child of the BaseEntityManager.

var _light: BouncedLight
var _materials: TileMaterials
var _was_on := false


func _ready() -> void:
	_find.call_deferred()


func _find() -> void:
	var found := get_tree().root.find_children("*", "BouncedLight", true, false)
	set_process(not found.is_empty())
	if not found.is_empty():
		_light = found[0]
		_materials = TileMaterials.share(_light, get_parent(), 10)


func _process(_delta: float) -> void:
	if not is_instance_valid(_light) or not is_instance_valid(_materials):
		return
	if _light.is_active() != _was_on:
		_was_on = not _was_on
		_materials.update()


func _exit_tree() -> void:
	if is_instance_valid(_light) and is_instance_valid(_materials):
		_materials.leave(_light)
