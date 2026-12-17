extends SceneTree
## Test of the Sen interface version (IrisInterface, IrisControl.interfaceVersion), headless:
##   godot --headless --path project -s res://tests/test_interface_version.gd
## The interface's STL files must match IrisInterface.FINGERPRINT: when they change, bump IrisInterface.VERSION, add the
## change to docs/sen/interface-changelog.md, regenerate the interface reference (tools/gen_docs.sh) and paste the
## fingerprint printed here. The changelog must have a section for VERSION, and IrisControl must declare the property.

var _failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  ", "ok  " if ok else "FAIL", " ", what)
	if not ok:
		_failures += 1


func run() -> void:
	var version := IrisInterface.VERSION
	var parts := version.split(".")
	check(parts.size() == 2 and parts[0].is_valid_int() and parts[1].is_valid_int(), "VERSION is major.minor (%s)" % version)
	check(IrisInterface.major("3.7") == 3, "major() of 3.7")

	var now := IrisInterface.fingerprint()
	var same := now == IrisInterface.FINGERPRINT
	check(same, "the interface's STL files match FINGERPRINT")
	if not same:
		print("    The STL files of the interface changed. Bump IrisInterface.VERSION (major: a host may break; minor: only")
		print("    additions), describe it in docs/sen/interface-changelog.md, run tools/gen_docs.sh, then set")
		print("    const FINGERPRINT := \"%s\"" % now)

	var stl := FileAccess.get_file_as_string("res://types/stl/iris/iris.stl")
	check(stl.contains("var interfaceVersion") and stl.contains("[static]"), "IrisControl declares interfaceVersion")

	var changelog := ProjectSettings.globalize_path("res://").path_join("../docs/sen/interface-changelog.md").simplify_path()
	var text := FileAccess.get_file_as_string(changelog)
	check(not text.is_empty(), "docs/sen/interface-changelog.md exists")
	check(text.contains("## %s" % version), "the changelog has a section for %s" % version)

	print("test_interface_version: %s" % ("PASS" if _failures == 0 else "%d FAILED" % _failures))
	quit(0 if _failures == 0 else 1)
