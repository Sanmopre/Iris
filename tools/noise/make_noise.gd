extends SceneTree
## Makes the stored noise pictures of the clouds and the water again. Run it after a change in the recipes
## of project/addons/iris_world/noise/iris_noise.gd:
##
##   godot --headless --path project -s ../tools/noise/make_noise.gd


func _initialize() -> void:
	for noise_name in IrisNoise.names():
		var image := IrisNoise.make(noise_name)
		var error := image.save_png(ProjectSettings.globalize_path(IrisNoise.path_of(noise_name)))
		print("%s: %d x %d, %s" % [noise_name, image.get_width(), image.get_height(), error_string(error)])
	quit()
