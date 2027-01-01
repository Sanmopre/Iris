class_name SeaColours
extends RefCounted
## What a tileset knows of its sea (sea/sea.json beside its tileset.json, made by spain_tileset_generator): a picture of the water's own
## colour (sand, rock and seagrass through the shallows, brown water off a river's mouth), and whether its sea floor rises to the beach, so
## that the tide can fall. Ocean puts it into the sea's material. Without that file the sea has the material's one colour and no tide of its own.

const FILE := "sea/sea.json"

var _url := ""
var _said := {}
var _texture: Texture2D
var _ecef := PackedFloat64Array()
var _axes: Basis
var _size := Vector2.ONE


## Takes what belongs to the tileset that is shown (a folder: not over the web).
func look_for(tileset: Node, material: ShaderMaterial) -> void:
	var url := str(tileset.get(&"url")) if tileset != null and &"url" in tileset else ""
	if url == _url:
		return
	_url = url
	_said = {}
	_texture = null
	var file := url.get_base_dir().path_join(FILE)
	if url != "" and not url.begins_with("http") and FileAccess.file_exists(file):
		_read(file)
	material.set_shader_parameter(&"sea_colours", _texture)
	material.set_shader_parameter(&"sea_colours_known", _texture != null)
	material.set_shader_parameter(&"foreshore", has_foreshore())
	if _texture != null:
		var far: Array = _said.get("far_color", [0.1, 0.15, 0.18])
		material.set_shader_parameter(&"sea_far_color", Color(far[0], far[1], far[2]))


func _read(file: String) -> void:
	var said: Variant = JSON.parse_string(FileAccess.get_file_as_string(file))
	if not said is Dictionary or int(said.get("version", 0)) != 1 or not said.has("middle") or not said.has("size_m"):
		push_warning("SeaColours: %s is not of version 1" % file)
		return
	_said = said
	var lat := float(said.middle[1])
	var lon := float(said.middle[0])
	_ecef = GeoViewCamera.lla_to_ecef(lat, lon, 0.0)
	_axes = Seasons._axes(lat, lon)
	_size = Vector2(said.size_m[0], said.size_m[1])
	var picture := str(said.get("colours", ""))
	if picture == "":
		return
	var image := Image.load_from_file(file.get_base_dir().path_join(picture))
	if image == null:
		push_warning("SeaColours: cannot read %s" % picture)
		return
	image.generate_mipmaps()
	_texture = ImageTexture.create_from_image(image)


## Whether the sea floor rises to the beach: what the tide leaves dry is there.
func has_foreshore() -> bool:
	return bool(_said.get("foreshore", false))


## The middle of the area (longitude, latitude).
func middle() -> Vector2:
	return Vector2(_said.middle[0], _said.middle[1]) if _said.has("middle") else Vector2.ZERO


## Before drawing: where the picture lies in the scene, whose origin moves with the camera.
func place(material: ShaderMaterial, georeference: CesiumGeoreference) -> void:
	if _texture == null:
		return
	var turn := georeference.get_tx_ecef_to_engine().basis.orthonormalized()
	var at := turn * Vector3(_ecef[0] - georeference.get_ecef_x(), _ecef[1] - georeference.get_ecef_y(), _ecef[2] - georeference.get_ecef_z())
	var axes := (turn * _axes).orthonormalized()
	material.set_shader_parameter(&"sea_colours_middle", at)
	material.set_shader_parameter(&"sea_colours_across", axes.x / _size.x)
	material.set_shader_parameter(&"sea_colours_down", axes.z / _size.y)
