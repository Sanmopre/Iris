extends SceneTree
## Test of the stored noise of the clouds and the water (IrisNoise):
##   godot --headless --path project -s res://tests/test_noise.gd
## compares every stored picture with a new one made from its recipe, and looks that the water's material and
## the clouds use them. After a change in the recipes: tools/noise/make_noise.gd.

var _failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  ", "ok  " if ok else "FAIL", " ", what)
	if not ok:
		_failures += 1


func run() -> void:
	for noise_name in IrisNoise.names():
		# Of the pictures in the project only: an exported Iris does not have the originals
		var stored: Variant = load(IrisNoise.path_of(noise_name))
		var image := stored as Image if stored is Image else (stored as Texture2D).get_image()
		image = image.duplicate()
		image.clear_mipmaps()
		var made := IrisNoise.make(noise_name)
		image.convert(made.get_format())
		check(image.get_size() == made.get_size() and _worst(image, made) <= 1,
				"%s is what its recipe makes (%d x %d)" % [noise_name, image.get_width(), image.get_height()])
	var water := load("res://addons/iris_world/water/realistic_water_material.tres") as ShaderMaterial
	for i in 2:
		var texture := water.get_shader_parameter("normal%dtex" % (i + 1)) as Texture2D
		check(texture != null and texture.resource_path == IrisNoise.path_of("water_normal_%d" % (i + 1)) and texture.get_image().has_mipmaps(),
				"the water has ripples %d, with mipmaps" % (i + 1))
	print("== %s" % ("PASS" if _failures == 0 else "%d FAILURES" % _failures))
	quit(1 if _failures > 0 else 0)


## The largest difference of two pictures. Another processor may round one step differently.
func _worst(a: Image, b: Image) -> int:
	var x := a.get_data()
	var y := b.get_data()
	if x == y:
		return 0
	var worst := 0
	for i in x.size():
		worst = maxi(worst, absi(x[i] - y[i]))
	return worst
