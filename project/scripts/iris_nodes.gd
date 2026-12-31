class_name IrisNodes
## Finds the parts of the scene that exist once (the entities' manager, the atmosphere, the terrain's heights...), by class.
## The tree is searched once: what was found is remembered while it is in the tree. What is not there is
## looked for again when nodes came or went, or half a second later, so asking every frame costs nothing.
## Parts that know each other from the start are linked in main.tscn; this is for parts that other scenes and tests leave out.

const RETRY_MS := 500

static var _found := {} # class name -> Node
static var _missed := {} # class name -> [number of nodes in the tree, ticks] of the last search in vain


## The first node of a class (class_name or the engine's own; classes that extend it count), or null.
static func find(tree: SceneTree, type_name: StringName) -> Node:
	if tree == null:
		return null
	var known: Variant = _found.get(type_name)
	if is_instance_valid(known) and known.is_inside_tree() and known.get_tree() == tree:
		return known
	_found.erase(type_name)
	var now := Time.get_ticks_msec()
	var missed: Array = _missed.get(type_name, [])
	if not missed.is_empty() and missed[0] == tree.get_node_count() and now - missed[1] < RETRY_MS:
		return null
	for node in tree.root.find_children("*", "", true, false):
		if is_type(node, type_name):
			_found[type_name] = node
			_missed.erase(type_name)
			return node
	_missed[type_name] = [tree.get_node_count(), now]
	return null


static func is_type(node: Node, type_name: StringName) -> bool:
	var script := node.get_script() as Script
	while script != null:
		if script.get_global_name() == type_name:
			return true
		script = script.get_base_script()
	return node.is_class(type_name)


static func atmosphere(tree: SceneTree) -> Atmosphere:
	return find(tree, &"Atmosphere") as Atmosphere


static func georeference(tree: SceneTree) -> CesiumGeoreference:
	return find(tree, &"CesiumGeoreference") as CesiumGeoreference


static func hat_hot(tree: SceneTree) -> HatHotService:
	return find(tree, &"HatHotService") as HatHotService


static func entity_manager(tree: SceneTree) -> BaseEntityManager:
	return find(tree, &"BaseEntityManager") as BaseEntityManager


static func request_manager(tree: SceneTree) -> IgRequestManager:
	return find(tree, &"IgRequestManager") as IgRequestManager


## The bus Iris publishes its own objects on: the configuration's, or the default without one (scenes of tests).
static func publish_bus() -> String:
	var config := (Engine.get_main_loop() as SceneTree).root.get_node_or_null(^"IrisConfig")
	return config.get_publish_bus() if config != null else IrisInterface.DEFAULT_BUS
