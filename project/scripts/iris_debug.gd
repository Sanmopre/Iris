class_name IrisDebug
extends RefCounted
## Iris' debug mode (IrisConfig.debug_mode: sen_configuration.yaml's debugMode, IrisControl.debugMode at run time),
## for the UI that is shown only in it: entity and view labels, the debug panel, the loading screen, hints, the quit
## dialog.


## Whether Iris' own UI is shown (true without the IrisConfig autoload, e.g. in tool scripts).
static func on(tree: SceneTree) -> bool:
	var config := tree.root.get_node_or_null(^"IrisConfig") if tree != null else null
	return bool(config.get(&"debug_mode")) if config != null else true


## Calls `callable(on: bool)` now and whenever the debug mode changes.
static func watch(node: Node, callable: Callable) -> void:
	var config := node.get_tree().root.get_node_or_null(^"IrisConfig") if node.is_inside_tree() else null
	if config != null:
		config.connect(&"debug_mode_changed", callable)
	callable.call(bool(config.get(&"debug_mode")) if config != null else true)
