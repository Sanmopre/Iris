extends SceneTree
## IrisNodes: the scene's parts by class, found again when they are replaced.
##   godot --headless --path project -s res://tests/test_nodes.gd

var failures := 0


class Other extends HatHotService:
	pass


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, text: String) -> void:
	print("  ", "ok   " if ok else "FAIL ", text)
	failures += 0 if ok else 1


func run() -> void:
	print("== nodes by class")
	check(IrisNodes.georeference(self) == null, "nothing there: null")
	var a := CesiumGeoreference.new()
	root.add_child(a)
	check(IrisNodes.georeference(self) == a, "found as soon as it is added")
	var b := CesiumGeoreference.new()
	root.add_child(b)
	check(IrisNodes.georeference(self) == a, "a second one does not take its place")
	root.remove_child(a)
	check(IrisNodes.georeference(self) == b, "one that left the tree is not returned")
	a.free()
	b.free()
	check(IrisNodes.georeference(self) == null, "nor one that was freed")
	var other := Other.new()
	root.add_child(other)
	check(IrisNodes.hat_hot(self) == other, "a script that extends the class counts")
	other.free()
	check(IrisNodes.find(null, &"HatHotService") == null, "no tree: null")
	var start := Time.get_ticks_usec()
	for i in 1000:
		IrisNodes.atmosphere(self)
	check(Time.get_ticks_usec() - start < 50000, "asking 1000 times for what is not there takes %.1f ms" % ((Time.get_ticks_usec() - start) / 1000.0))
	print("== done, failures: ", failures)
	quit(failures)
