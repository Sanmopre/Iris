class_name EntityLight
extends Node
## The bounced light and reflections of the place (BouncedLight) on what stands in it: the materials of the entities get them the
## way those of the tiles do. A child of the BaseEntityManager, with TileMaterials of its own, so what else changes the tiles
## (rain, snow) stays off the entities.

var _light: BouncedLight
var _materials: TileMaterials
var _was_on := false


func _ready() -> void:
	_find.call_deferred()


func _find() -> void:
	var found := get_tree().root.find_children("*", "BouncedLight", true, false)
	if found.is_empty():
		return
	_light = found[0]
	_was_on = _light.is_active()
	_materials = TileMaterials.new()
	_materials.name = "TileMaterials"
	_materials.tileset = get_parent()
	_materials.join(_light, 10)
	add_child(_materials)


func _process(_delta: float) -> void:
	if is_instance_valid(_light) and _light.is_active() != _was_on:
		_was_on = not _was_on
		_materials.update()
