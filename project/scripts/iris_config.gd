extends Node
## Run-time settings for exported builds (autoload `IrisConfig`, listed before `Sen`).
##
## The YAML files are Iris' only configuration. The tileset is `tileset` in sen_configuration.yaml (absolute, or
## relative to the configuration folder; "" loads no terrain; "auto" looks for it nearby); it replaces the url of every Cesium3DTileset, and
## IrisControl publishes it as its static `tileset`.
## External models (glTF + YAML descriptors, see IrisModelRegistry and README.md, "External models") are read from
## `modelsPath` in sen_configuration.yaml (absolute, or relative to the configuration folder; default: `models` in the
## configuration folder when it exists); IrisControl publishes it as its static `modelsPath`. Iris ships no models.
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
##                   channel_configuration (a scene on several computers, IrisChannels)
##   extensions.yaml iris.EntityExtension objects published at start (see IrisSenControl)

const CONFIG_DIR := "config"
## tileset and modelsPath can be "auto": find_near() looks for these.
const AUTO := "auto"
const AUTO_TILESET := "spain_tileset_generator/tiles/world/tileset.json"
const AUTO_MODELS := "iris_models"

## The tileset Iris loads (sen_configuration.yaml: tileset, made absolute).
var tileset_url := ""

## The disk cache of a tileset from the web (tilesetCachePath, tilesetCacheMegabytes, tilesetCacheCheckHours).
var tileset_cache_dir := "user://tile_cache"
var tileset_cache_megabytes := 10240
var tileset_cache_check_hours := 24.0
## The folder of external models (sen_configuration.yaml: modelsPath, made absolute; "" if none).
var models_dir := ""
## Tileset nodes left without a url (tileset: ""), kept out of the cameras' lists.
var _unused_tilesets: Array = []
## Absolute path of the configuration folder ("" if there is none).
var config_dir := ""
## Debug mode (sen_configuration.yaml: debugMode; a host changes it with IrisControl.debugMode): Iris' own UI on
## screen (entity and view labels, the debug panel, the loading screen, hints, the quit dialog). Off: only the
## viewports and what they show.
var debug_mode := false
signal debug_mode_changed(on: bool)
## config.yaml with its includes, as plain values. Scalars may arrive as strings (Sen's YAML loader does not type
## them): fill Sen objects with fill_object(), which converts each value to its property's type.
var config := {}
## This computer's part in a scene shown on several (multiChannel).
var channels := IrisChannelSettings.new()
## This run's crash marker (IrisCrashReport.arm); "" when crash reports are off.
var _crash_marker := ""


func _init() -> void:
	IrisProfiler.milestone("Engine started")
	config_dir = _resolve_config_dir()
	var performance_host := IrisPerformanceHost.arm()
	if _has_arg("--check-config"):
		_check_only()
		return
	if not performance_host:
		_arm_crash_reports()
	if config_dir.is_empty():
		push_warning("IrisConfig: no configuration folder (res://config is missing)")
		return
	print("IrisConfig: configuration ", config_dir)
	# The configuration against the schemas generated from the STL: problems go to the log, Iris starts anyway
	var check := IrisConfigCheck.new()
	check.check(config_dir)
	for line in check.report():
		push_warning("IrisConfig: " + line)
	if check.error_count() > 0:
		push_warning("IrisConfig: %d configuration error(s); values that do not fit keep their defaults (Iris --check-config)" % check.error_count())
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
	channels = IrisChannelSettings.read(config)
	debug_mode = str(config.get("debugMode", "false")).strip_edges().to_lower() in ["true", "1", "yes", "on"]
	var given = IrisSpeedTest.option("--tileset")
	tileset_url = _absolute(str(given).replace("\\", "/")) if given else _resolve_tileset_url(str(config.get("tileset", "")).strip_edges())
	var cache := str(config.get("tilesetCachePath", "")).strip_edges()
	if not cache.is_empty():
		tileset_cache_dir = cache if cache.is_absolute_path() else config_dir.path_join(cache).simplify_path()
	tileset_cache_megabytes = maxi(_number("tilesetCacheMegabytes", tileset_cache_megabytes), 0)
	tileset_cache_check_hours = maxf(_number("tilesetCacheCheckHours", tileset_cache_check_hours), 0.0)
	models_dir = _resolve_models_dir(str(config.get("modelsPath", "")).strip_edges())
	IrisProfiler.milestone("Configuration read")


## Crash reports (IrisCrashReport): runs before this one that did not end cleanly are zipped into the log folder, and
## this run is marked as running until it quits. Exported builds only (the editor's Stop kills the game, which would
## look like a crash), or with IRIS_CRASH_REPORTS=1.
func _arm_crash_reports() -> void:
	if not (OS.has_feature("template") or OS.get_environment("IRIS_CRASH_REPORTS") == "1"):
		return
	for report in IrisCrashReport.collect():
		push_warning("IrisConfig: a run of Iris did not end cleanly; crash report: %s" % report)
	_crash_marker = IrisCrashReport.arm(config_dir)


func _exit_tree() -> void:
	if not _crash_marker.is_empty():
		IrisCrashReport.disarm()
		_crash_marker = ""


func _enter_tree() -> void:
	if config_dir.is_empty():
		return
	print("IrisConfig: tileset ", get_public_tileset_url() if not tileset_url.is_empty() else "(none)")
	print("IrisConfig: models ", models_dir if not models_dir.is_empty() else "(none)")
	# node_added fires when a node enters the tree, before its _ready: the tileset of the scene has its url from the start.
	get_tree().node_added.connect(_on_node_added)
	if IrisSpeedTest.wanted():
		add_child(IrisSpeedTest.new())
	if IrisPerformanceTest.wanted():
		add_child(IrisPerformanceTest.new())
	if IrisPerformanceHost.wanted_port > 0:
		add_child(IrisPerformanceHost.new())


func _on_node_added(node: Node) -> void:
	if node is SenClient:
		node.ready.connect(IrisProfiler.milestone.bind("Sen started"), CONNECT_ONE_SHOT)
	if node is Cesium3DTileset and node.url.is_empty(): # (who makes a tileset with a url, such as TileBuildings, means that one)
		node.disk_cache_path = tileset_cache_dir
		node.disk_cache_megabytes = tileset_cache_megabytes
		node.disk_cache_check_hours = tileset_cache_check_hours
		node.url = tileset_url
		if tileset_url != IrisTilesetFormat.last.get("url", ""):
			var said := IrisTilesetFormat.look_at(tileset_url)
			if not tileset_url.is_empty():
				print("IrisConfig: tileset format %s%s" % [str(said.format) if said.format > 0 else "not given",
						" (%s)" % said.generator if said.generator != "" else ""])
			for warning in said.warnings:
				print("IrisConfig: warning: " + warning)
				push_warning("IrisConfig: " + warning)
		if tileset_url.is_empty():
			# No terrain: the cameras would ask a tileset without a url to load every frame
			node.visible = false
			_unused_tilesets.append(node)
	if not _unused_tilesets.is_empty() and "tilesets" in node:
		_drop_tilesets.call_deferred(node)


## Takes the tilesets with no url out of a node's `tilesets` list (cameras, views, HAT/HOT) once it is set up.
func _drop_tilesets(node: Node) -> void:
	if not is_instance_valid(node):
		return
	var list = node.get("tilesets")
	if list is Array:
		for tileset in _unused_tilesets:
			if is_instance_valid(tileset):
				list.erase(tileset)


## Absolute path of a file of the configuration folder.
func config_path(file_name: String) -> String:
	return config_dir.path_join(file_name) if not config_dir.is_empty() else ""


## A top-level entry of config.yaml (e.g. "displayConfiguration").
func get_section(key: String, default: Variant = null) -> Variant:
	return config.get(key, default)


func set_debug_mode(on: bool) -> void:
	if on == debug_mode:
		return
	debug_mode = on
	debug_mode_changed.emit(on)


## The bus Iris publishes its own objects on (sen_configuration.yaml: publishBus; a channel's is its own).
func get_publish_bus() -> String:
	var bus := str(config.get("publishBus", "")).strip_edges()
	return channels.publish_bus(bus if not bus.is_empty() else IrisInterface.DEFAULT_BUS)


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
	var path := dir.path_join("%s_%d.yaml" % [object.get_object_name().validate_filename(), OS.get_process_id()])
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(JSON.stringify(own)) # JSON is YAML
	f.close()
	var err := object.load_yaml(path)
	DirAccess.remove_absolute(path)
	return err


## A top-level number of the configuration; `default` where there is none (IrisConfigCheck reports what does not fit).
func _number(key: String, default: float) -> float:
	var text := str(config.get(key, default))
	return text.to_float() if text.is_valid_float() else default


## The tileset for others to see (the log, IrisControl): without the user name and password of a web address.
func get_public_tileset_url() -> String:
	var scheme := tileset_url.find("://")
	if scheme < 0:
		return tileset_url
	var host := tileset_url.substr(scheme + 3).get_slice("/", 0)
	return tileset_url.replace("://" + host, "://" + host.substr(host.rfind("@") + 1))


## A relative tileset path is relative to the configuration folder; URLs (http://...) are kept as they are.
func _resolve_tileset_url(path: String) -> String:
	if path == AUTO:
		return find_near(config_dir, AUTO_TILESET)
	if path.is_empty() or path.contains("://") or path.is_absolute_path():
		return path
	return config_dir.path_join(path).simplify_path()


## A relative models path is relative to the configuration folder; without one, `models` in that folder if it exists.
func _resolve_models_dir(path: String) -> String:
	if path == AUTO:
		return find_near(config_dir, AUTO_MODELS)
	if path.is_empty():
		var default := config_dir.path_join("models")
		return default if DirAccess.dir_exists_absolute(default) else ""
	if path.is_absolute_path():
		return path.simplify_path()
	return config_dir.path_join(path).simplify_path()


## What "auto" stands for in the configuration: the file or folder `what` in `from`, in a folder above it, in the folder
## Repos of the drive or of the user, or on the desktop. "" when it is nowhere.
static func find_near(from: String, what: String) -> String:
	var folders := PackedStringArray()
	var folder := from.simplify_path()
	while not folder.is_empty() and not folder in folders:
		folders.append(folder)
		folder = folder.get_base_dir()
	if not folders.is_empty():
		folders.append(folders[-1].path_join("Repos"))
	var home := OS.get_environment("USERPROFILE" if OS.get_name() == "Windows" else "HOME")
	if not home.is_empty():
		home = home.replace("\\", "/")
		folders.append(home.path_join("Repos"))
		folders.append(home.get_slice("/", 0) + "/Repos") # the user's drive, when Iris is on another one
	folders.append(OS.get_system_dir(OS.SYSTEM_DIR_DESKTOP))
	for f in folders:
		var path := f.path_join(what)
		if not f.is_empty() and (FileAccess.file_exists(path) or DirAccess.dir_exists_absolute(path)):
			return path
	return ""


## `Iris --check-config` (or `-- --check-config`): checks the configuration folder (IrisConfigCheck), prints what is
## wrong and exits with 0 (no errors; warnings allowed), 1 (errors) or 2 (no configuration folder). Sen does not start.
func _check_only() -> void:
	ProjectSettings.set_setting("sen/config/auto_start", false)
	var code := 2
	if config_dir.is_empty():
		printerr("Iris --check-config: no configuration folder (--config=<folder>, IRIS_CONFIG or config/ next to Iris)")
	else:
		var check := IrisConfigCheck.new()
		check.check(config_dir)
		print("Iris --check-config: ", config_dir)
		for line in check.report():
			print("  ", line)
		var errors := check.error_count()
		var warnings := check.problems.size() - errors
		print("Iris --check-config: %d error(s), %d warning(s)" % [errors, warnings])
		code = 1 if errors > 0 else 0
	# Godot still loads the main scene (it read which one before the autoloads) and quits after its first frame:
	# without Sen, and silent, so the report is the whole output
	Engine.print_to_stdout = false
	Engine.print_error_messages = false
	(Engine.get_main_loop() as SceneTree).quit(code)


static func _has_arg(arg: String) -> bool:
	return arg in OS.get_cmdline_args() or arg in OS.get_cmdline_user_args()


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
