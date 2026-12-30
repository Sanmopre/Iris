extends SceneTree
## Test of the configuration check (IrisConfigCheck, `Iris --check-config`), headless:
##   godot --headless --path project -s res://tests/test_config_check.gd
## The shipped configuration has no problem; a folder with one mistake of each kind reports each of them, in the file
## and at the key where it is; the schemas are the ones tools/gen_schemas.sh generates from the STL.

var _failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  ", "ok  " if ok else "FAIL", " ", what)
	if not ok:
		_failures += 1


func _write(dir: String, file_name: String, text: String) -> void:
	var f := FileAccess.open(dir.path_join(file_name), FileAccess.WRITE)
	f.store_string(text)
	f.close()


func _has(lines: PackedStringArray, parts: Array) -> bool:
	for line in lines:
		var all := true
		for part in parts:
			all = all and line.contains(part)
		if all:
			return true
	return false


func run() -> void:
	var shipped := IrisConfigCheck.new()
	shipped.check(ProjectSettings.globalize_path("res://config"))
	for line in shipped.report():
		print("    ", line)
	check(shipped.error_count() == 0, "the shipped configuration has no errors")

	var dir := ProjectSettings.globalize_path("user://config_check_test")
	DirAccess.make_dir_recursive_absolute(dir)
	var near: Callable = load("res://scripts/iris_config.gd").find_near
	DirAccess.make_dir_recursive_absolute(dir.path_join("work/iris_things"))
	DirAccess.make_dir_recursive_absolute(dir.path_join("work/Iris/project/config"))
	check(near.call(dir.path_join("work/Iris/project/config"), "iris_things") == dir.path_join("work/iris_things"),
			"auto: a folder next to Iris is found from its configuration folder")
	check(near.call(dir.path_join("work/Iris"), "no_such_folder").is_empty(), "auto: nothing found, nothing made up")
	_write(dir, "config.yaml", "include:\n  - settings.yaml\n  - missing.yaml\npublishBus: iris.control\n")
	_write(dir, "settings.yaml", """
debugMode: maybe
enableStatus: true
enableStatus: false
tileset: no/such/tileset.json
globalConfiguration:
  general:
    maxFPS: 60
    vsnc: true
  scalability:
    shadowQuality: ultra
  superResolution:
    screenPercentage: 500
displayConfiguration:
  windowSize:
    width: 1920
    height: abc
  viewports:
    - camera: camera_1
      size:
        width: 0
        height: 540
deadReckoningConfiguration:
  algorithm: drXYZ
  maxDeltaTimeMilliseconds: 1.5
streaming:
  - source: free
    codec: hevc
    fps: 30
  - source: window
    codek: h264
entityMapings:
  - disCodeList: ["1:2:225:1:3:0:0"]
    model: f16
""")
	_write(dir, "boot.yaml", "load:\n  - name: ether\n    group: 5\n    grup: 3\n  - name: nosuch\n")
	_write(dir, "extensions.yaml", """
objects:
  - name: one
    class: iris.EntityExtension
    bus: iris.extensions
    entity: F-16
    entiti: F-18
  - name: two
    class: iris.NoSuchClass
  - name: one
    class: iris.EntityExtension
    entity: F-16
""")
	var broken := IrisConfigCheck.new()
	broken.check(dir)
	var lines := broken.report()
	for line in lines:
		print("    ", line)
	check(_has(lines, ["error: config.yaml", "missing.yaml does not exist"]), "a missing include")
	check(_has(lines, ["settings.yaml: debugMode", "true or false"]), "a boolean that is not one")
	check(_has(lines, ["settings.yaml: line 4", "enableStatus is given twice"]), "a key given twice")
	check(_has(lines, ["warning: settings.yaml: tileset", "does not exist"]), "a tileset that is not there (warning)")
	check(_has(lines, ["globalConfiguration.general.vsnc", "unknown key", "did you mean vsync"]), "a misspelled key, with the right one")
	check(_has(lines, ["globalConfiguration.scalability.shadowQuality", "\"ultra\" is not one of", "epic"]), "an enumerator that does not exist")
	check(_has(lines, ["superResolution.screenPercentage", "above the maximum"]), "a number above its maximum")
	check(_has(lines, ["displayConfiguration.windowSize.height", "whole number"]), "text where a number goes")
	check(_has(lines, ["displayConfiguration.viewports[0].size.width", "below the minimum"]), "a number below its minimum, in a list")
	check(_has(lines, ["deadReckoningConfiguration.algorithm", "drXYZ"]), "a dead reckoning algorithm that does not exist")
	check(_has(lines, ["maxDeltaTimeMilliseconds", "whole number (ms)"]), "a fraction where whole milliseconds go")
	check(not _has(lines, ["streaming[0]"]), "a correct stream has no problem")
	check(_has(lines, ["streaming[1].codek", "did you mean codec"]), "a misspelled key of a stream")
	check(_has(lines, ["settings.yaml: entityMapings", "did you mean entityMappings"]), "a misspelled top-level key")
	check(_has(lines, ["boot.yaml: load[0].grup", "did you mean group"]), "a misspelled key of a Sen component")
	check(_has(lines, ["boot.yaml: load[1].name", "nosuch"]), "a Sen component that does not exist")
	check(_has(lines, ["extensions.yaml: objects[0].entiti", "did you mean entity"]), "a misspelled property of an object")
	check(_has(lines, ["extensions.yaml: objects[1].class", "iris.NoSuchClass"]), "a class that does not exist")
	check(_has(lines, ["extensions.yaml: objects[2].name", "one is used twice"]), "two objects with one name")
	check(broken.error_count() >= 17, "errors counted (%d)" % broken.error_count())

	print("test_config_check: %s" % ("PASS" if _failures == 0 else "%d FAILED" % _failures))
	quit(0 if _failures == 0 else 1)
