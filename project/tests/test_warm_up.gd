extends SceneTree
## Test of the warm-up (IrisWarmUp):
##   godot --headless --path project -s res://tests/test_warm_up.gd
## checks that every shader of the effects is on its list. With a graphics card (windowed, not in the automated
## checks) it also shows effects, a person and a ship for the first time and checks that no pipeline was missing:
##   godot --path project -s res://tests/test_warm_up.gd --resolution 640x360

const FOLDER := "res://scripts/entities"
## Shaders that come with something else: on the models that are warmed up, and on tiles.
const ELSEWHERE := ["vehicle.gdshader", "vehicle_glass.gdshader", "vehicle_halo.gdshader", "gas_flare.gdshader"]

var _failures := 0
var _manager: BaseEntityManager
var _at := Vector3.ZERO


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  ", "ok  " if ok else "FAIL", " ", what)
	if not ok:
		_failures += 1


func run() -> void:
	_check_list()
	if DisplayServer.get_name() != "headless" and RenderingServer.get_rendering_device() != null:
		await _check_pipelines()
	print("== %s" % ("PASS" if _failures == 0 else "%d FAILURES" % _failures))
	quit(1 if _failures > 0 else 0)


func _check_list() -> void:
	print("== shaders")
	var listed := {}
	for entry: Array in IrisWarmUp.SHAPES:
		listed[entry[0]] = true
		check(ResourceLoader.exists(entry[0]), "%s exists" % entry[0].get_file())
	for path in _shaders(FOLDER):
		if not path.get_file() in ELSEWHERE:
			check(listed.has(path), "%s is warmed up" % path.get_file())
	var registry := IrisModelRegistry.shared()
	for model_name: String in IrisWarmUp.MODELS:
		check(registry.has_model(model_name), "there is a model %s" % model_name)


func _shaders(folder: String) -> PackedStringArray:
	var found := PackedStringArray()
	for file in DirAccess.get_files_at(folder):
		if file.ends_with(".gdshader"):
			found.append(folder.path_join(file))
	for sub in DirAccess.get_directories_at(folder):
		found.append_array(_shaders(folder.path_join(sub)))
	return found


func _check_pipelines() -> void:
	print("== first use")
	var main := (load("res://main.tscn") as PackedScene).instantiate()
	for part in ["VolumetricClouds", "BouncedLight", "Ocean"]: # slow without a real graphics card, and not needed here
		main.get_node(part).free()
	root.add_child(main)
	_manager = main.get_node("BaseEntityManager")
	var start := Time.get_ticks_msec()
	var warm_up := main.get_node(^"IrisWarmUp") as IrisWarmUp
	while not warm_up.is_done() and Time.get_ticks_msec() - start < 60000:
		await process_frame
	check(warm_up.is_done(), "warmed up in %.1f s" % ((Time.get_ticks_msec() - start) / 1000.0))
	var camera := main.get_node("GeoCamera") as Camera3D
	_at = camera.global_transform * Vector3(0, 0, -60)
	var ecef := IrisFx.engine_to_ecef(main.get_node("CesiumGeoreference"), _at)
	for kind in [DetonationEffect.Kind.AIR, DetonationEffect.Kind.GROUND, DetonationEffect.Kind.WATER]:
		await _first("explosion %d" % kind, func(): _manager.spawn_detonation(ecef, 8.0, kind); return null)
	var source := Node3D.new()
	_manager.add_child(source)
	source.global_position = _at
	await _first("exhaust", func(): var e := ExhaustEffect.new(); e.on = true; return e)
	await _first("smoke trail", func(): var t := SmokeTrail.new(); t.source = source; return t)
	await _first("smoke tube", func(): var t := SmokeTube.new(); t.source = source; return t)
	await _first("flare", func(): return load("res://scripts/entities/effects/flare.tscn").instantiate())
	var registry := IrisModelRegistry.shared()
	for model_name in ["woman_02", "taxi_madrid", "yacht"]:
		var before := _pipelines()
		registry.request(model_name)
		while registry.is_loading(model_name):
			await process_frame
		await _first(model_name, func(): return registry.instantiate(model_name), before)


func _pipelines() -> int:
	return int(Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_MESH) + Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_SURFACE)
			+ Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_DRAW))


## Shows what `make` makes for the first time.
func _first(what: String, make: Callable, before := -1) -> void:
	if before < 0:
		before = _pipelines()
	var node: Node3D = make.call()
	if node != null:
		_manager.add_child(node)
		node.global_position = _at
	for i in 4:
		await process_frame
	check(_pipelines() == before, "%s: no pipeline was missing (%d)" % [what, _pipelines() - before])
	if node != null:
		node.queue_free()
