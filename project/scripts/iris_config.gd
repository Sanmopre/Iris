extends Node
## Run-time settings for exported builds (autoload `IrisConfig`, listed before `Sen`).
##
## Tileset. The tileset in main.tscn points at a path on the development machine. A build run anywhere else picks
## its tileset from, in order of precedence:
##   1. the command line: `Iris -- --tileset=/path/to/tileset.json`
##   2. the environment variable IRIS_TILESET
##   3. `iris.cfg` next to the executable:
##        [tileset]
##        url="/path/to/tileset.json"
## Without any of them the scene's own path is kept.
##
## Configuration folder (YAML, the same layout as the Unreal IG's Config folder). Taken from, in order:
##   1. the command line: `Iris -- --config=/path/to/config`
##   2. the environment variable IRIS_CONFIG
##   3. `config/` next to the executable (exported builds ship one)
##   4. the project's `res://config` (in an exported game without 3., a copy extracted to user://config)
## Files:
##   boot.yaml       Sen kernel configuration (the Sen autoload starts its kernel with it)
##   config.yaml     includes the rest: sen_configuration (publish bus, queries, status), global_configuration,
##                   dead_reckoning_configuration, entity_mappings, display_configuration. Read into `config`.
##   extensions.yaml iris.EntityExtension objects published at start (see IrisSenControl)

const CONFIG_FILE := "iris.cfg"
const CONFIG_DIR := "config"
## The publish bus when the configuration names none.
const DEFAULT_PUBLISH_BUS := "ig.control"

var tileset_url := ""
## Absolute path of the configuration folder ("" if there is none).
var config_dir := ""
## config.yaml with its includes, as plain values. Scalars may arrive as strings (Sen's YAML loader does not type
## them): fill Sen objects with fill_object(), which converts each value to its property's type.
var config := {}


func _init() -> void:
	config_dir = _resolve_config_dir()
	if config_dir.is_empty():
		push_warning("IrisConfig: no configuration folder (res://config is missing)")
		return
	print("IrisConfig: configuration ", config_dir)
	# Runs before the Sen autoload's _init (IrisConfig is listed first), which reads this setting.
	var boot := config_dir.path_join("boot.yaml")
	if FileAccess.file_exists(boot) and str(ProjectSettings.get_setting("sen/config/kernel_yaml", "")).is_empty():
		ProjectSettings.set_setting("sen/config/kernel_yaml", boot)
	var main := config_dir.path_join("config.yaml")
	if FileAccess.file_exists(main):
		var values = SenLocalObject.read_yaml(main)
		if values is Dictionary:
			config = values
		else:
			push_error("IrisConfig: cannot read %s" % main)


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


## Absolute path of a file of the configuration folder.
func config_path(file_name: String) -> String:
	return config_dir.path_join(file_name) if not config_dir.is_empty() else ""


## A top-level entry of config.yaml (e.g. "displayConfiguration").
func get_section(key: String, default: Variant = null) -> Variant:
	return config.get(key, default)


## The bus Iris publishes its own objects on (sen_configuration.yaml: publishBus).
func get_publish_bus() -> String:
	var bus := str(config.get("publishBus", "")).strip_edges()
	return bus if not bus.is_empty() else DEFAULT_PUBLISH_BUS


## Fills a Sen object that is not published yet with `values` (property -> value, as YAML gives them), converted to
## the property types by Sen's YAML loader (enumerators by name, structs as maps, "true"/"1920" to bool/int...).
## Keys that are not properties of the object are left out. Nothing changes if a value does not fit.
static func fill_object(object: SenLocalObjectBase, values: Dictionary, property_names: PackedStringArray) -> Error:
	var own := {}
	for key in values:
		if str(key) in property_names:
			own[key] = values[key]
	if own.is_empty():
		return OK
	var dir := "user://iris_objects"
	DirAccess.make_dir_recursive_absolute(dir)
	var path := dir.path_join("%s.yaml" % object.get_object_name().validate_filename())
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(JSON.stringify(own)) # JSON is YAML
	f.close()
	return object.load_yaml(path)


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


static func _resolve_config_dir() -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--config="):
			return _absolute(arg.trim_prefix("--config="))
	var env := OS.get_environment("IRIS_CONFIG")
	if env != "":
		return _absolute(env)
	if OS.has_feature("template"):
		var next_to_exe := OS.get_executable_path().get_base_dir().path_join(CONFIG_DIR)
		if FileAccess.file_exists(next_to_exe.path_join("config.yaml")):
			return next_to_exe
		return _extract_bundled()
	if DirAccess.dir_exists_absolute("res://" + CONFIG_DIR):
		return ProjectSettings.globalize_path("res://" + CONFIG_DIR)
	return ""


## An exported game's res://config is inside the .pck, where Sen's YAML loader cannot follow includes: copy it out.
static func _extract_bundled() -> String:
	var source := "res://" + CONFIG_DIR
	var files := DirAccess.get_files_at(source)
	if files.is_empty():
		return ""
	var target := "user://" + CONFIG_DIR
	DirAccess.make_dir_recursive_absolute(target)
	for file_name in files:
		if file_name.get_extension() != "yaml":
			continue
		var f := FileAccess.open(target.path_join(file_name), FileAccess.WRITE)
		if f != null:
			f.store_buffer(FileAccess.get_file_as_bytes(source.path_join(file_name)))
			f.close()
	return ProjectSettings.globalize_path(target)


static func _absolute(path: String) -> String:
	return ProjectSettings.globalize_path(path) if path.begins_with("res://") or path.begins_with("user://") else path
