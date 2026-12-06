extends Node
## Run-time settings for exported builds (autoload `IrisConfig`).
##
## The tileset in main.tscn points at a path on the development machine. A build run anywhere else picks
## its tileset from, in order of precedence:
##   1. the command line: `Iris -- --tileset=/path/to/tileset.json`
##   2. the environment variable IRIS_TILESET
##   3. `iris.cfg` next to the executable:
##        [tileset]
##        url="/path/to/tileset.json"
## Without any of them the scene's own path is kept.

const CONFIG_FILE := "iris.cfg"

var tileset_url := ""


func _enter_tree() -> void:
	tileset_url = _resolve_tileset_url()
	if tileset_url != "":
		print("IrisConfig: tileset ", tileset_url)
		# node_added fires when a node enters the tree, before its _ready, so the tileset never loads the
		# scene's path first.
		get_tree().node_added.connect(_on_node_added)


func _on_node_added(node: Node) -> void:
	if node.is_class("Cesium3DTileset"):
		node.set("url", tileset_url)


static func _resolve_tileset_url() -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--tileset="):
			return arg.trim_prefix("--tileset=")
	var env := OS.get_environment("IRIS_TILESET")
	if env != "":
		return env
	var cfg := ConfigFile.new()
	if cfg.load(OS.get_executable_path().get_base_dir().path_join(CONFIG_FILE)) == OK:
		return str(cfg.get_value("tileset", "url", ""))
	return ""
