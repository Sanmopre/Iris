class_name IrisNoise
extends RefCounted
## The noise pictures of the clouds and the water. They are made once, by tools/noise/make_noise.gd, and
## stored next to this script. Godot's NoiseTexture2D and NoiseTexture3D make theirs again at every start,
## on the main thread, which took several seconds before the first picture.
##
## After a change in the recipes below run the tool again. test_noise.gd compares the stored pictures with
## the recipes.

const FOLDER := "res://addons/iris_world/noise/"

## Side of the cloud volumes (texels). They are stored as one picture with the slices below each other.
const VOLUME := 128

## Cellular noise volumes of the clouds, from SunshineClouds2's noise settings.
const CLOUD_VOLUMES := {
	&"cloud_large": {seed = 2, frequency = 0.0382, invert = true, skirt = 0.487},
	&"cloud_medium": {seed = 1, frequency = 0.0306, invert = false, skirt = 0.2},
	&"cloud_small": {seed = 2, frequency = 0.0727, invert = false, skirt = 0.2},
}

## Two maps of ripples on still water, moved over each other (realistic_water_material.tres).
const WATER_NORMALS := {
	&"water_normal_1": {seed = 7, frequency = 0.02},
	&"water_normal_2": {seed = 31, frequency = 0.03},
}


## One of the CLOUD_VOLUMES as a texture.
static func cloud_volume(noise_name: StringName) -> ImageTexture3D:
	var strip := _stored(noise_name)
	var bytes := strip.get_data()
	var slice := VOLUME * VOLUME
	var slices: Array[Image] = []
	for z in VOLUME:
		slices.append(Image.create_from_data(VOLUME, VOLUME, false, Image.FORMAT_L8, bytes.slice(z * slice, (z + 1) * slice)))
	var texture := ImageTexture3D.new()
	texture.create(Image.FORMAT_L8, VOLUME, VOLUME, VOLUME, false, slices)
	return texture


## The map of where clouds are, on the scale of tens of kilometres.
static func cloud_coverage() -> ImageTexture:
	var image := _stored(&"cloud_coverage").duplicate() as Image
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)


static func names() -> Array[StringName]:
	var all: Array[StringName] = [&"cloud_coverage"]
	all.append_array(CLOUD_VOLUMES.keys())
	all.append_array(WATER_NORMALS.keys())
	return all


static func path_of(noise_name: StringName) -> String:
	return FOLDER + noise_name + ".png"


## Makes a noise picture from its recipe. Slow: only for the tool and the test.
static func make(noise_name: StringName) -> Image:
	var noise := FastNoiseLite.new()
	if CLOUD_VOLUMES.has(noise_name):
		var recipe: Dictionary = CLOUD_VOLUMES[noise_name]
		noise.noise_type = FastNoiseLite.TYPE_CELLULAR
		noise.seed = recipe.seed
		noise.frequency = recipe.frequency
		var bytes := PackedByteArray()
		for slice in noise.get_seamless_image_3d(VOLUME, VOLUME, VOLUME, recipe.invert, recipe.skirt, true):
			bytes.append_array(slice.get_data())
		return Image.create_from_data(VOLUME, VOLUME * VOLUME, false, Image.FORMAT_L8, bytes)
	if WATER_NORMALS.has(noise_name):
		var recipe: Dictionary = WATER_NORMALS[noise_name]
		noise.seed = recipe.seed
		noise.frequency = recipe.frequency
		var image := noise.get_seamless_image(512, 512, false, false, 0.1, true)
		image.bump_map_to_normal_map(6.0)
		image.convert(Image.FORMAT_RGB8)
		return image
	noise.frequency = 0.0039 # cloud_coverage
	return noise.get_seamless_image(1024, 1024, false, false, 0.3, true)


static func _stored(noise_name: StringName) -> Image:
	return load(path_of(noise_name)) as Image
