class_name SurfaceMaterials
## What the terrain is made of, as an ig_interface.Material code, for the answers to HAT/HOT and line of sight requests.
##
## The tileset says it itself (spain_tileset_generator, materials.json): every material carries an id such as "asphalt"
## or "roof_tile" (glTF extras.surface_material), and terrain has a map of land-cover classes (landcover_classes.json).
## ig_interface.Material names fewer, and other, things than the ids; CODES has the nearest one.

const Code := SenBasicTypes.Material_

const CODES := {
	"aluminium": Code.aluminium, "asphalt": Code.asphalt, "brick": Code.brick, "clothing": Code.fabric,
	"concrete": Code.concrete, "glass": Code.glass, "grass": Code.grass, "gravel": Code.gravel, "light": Code.glass,
	"metal_sheet": Code.metal, "painted_metal": Code.metalPainted, "plaster": Code.cement, "plastic": Code.plastic,
	"plastic_film": Code.plastic, "porcelain": Code.clay, "road_paint": Code.paint, "rock": Code.rock,
	"roof_tile": Code.clay, "rubber": Code.rubber, "sand": Code.sand, "skin": Code.skin, "snow": Code.snow,
	"soil": Code.soil, "solar_panel": Code.glass, "steel": Code.steel, "stone": Code.rock, "stone_paving": Code.rock,
	"terrain": Code.soil, "vegetation": Code.vegetationGeneric, "water": Code.water, "wetland": Code.mud,
	"wire_mesh": Code.steel, "wood": Code.wood,
}
## Land-cover class (landcover_classes.json) -> id. Class 0 is land of which nothing is known.
const CLASSES := {1: "water", 2: "wetland", 3: "vegetation", 4: "vegetation", 5: "grass", 6: "soil", 7: "concrete",
	8: "asphalt", 9: "rock", 10: "sand", 11: "snow"}

static var _class_maps := {} # Texture2D instance id -> [WeakRef, Image]


## The tileset's id for the surface a ray hit (the result of Cesium3DTileset.raycast; `material` is what the surface
## is drawn with) or a hit in a query layer (its `landcover` is the class of the ground), or "" when the tileset does not say.
static func id_of(hit: Dictionary, material: Material = null) -> String:
	var land := int(hit.get("landcover", -1))
	if CLASSES.has(land):
		return CLASSES[land]
	if hit.has("uv") and material != null and material.has_meta(&"landcover_class_texture"):
		var id := _class_at(material.get_meta(&"landcover_class_texture") as Texture2D, hit.uv)
		if not id.is_empty():
			return id
	var id := str(hit.get("surface_material", ""))
	if id.is_empty() and material != null:
		id = str(material.get_meta(&"surface_material", ""))
	return id


## The ig_interface.Material code of an id; null when it has none.
static func code_of(id: String) -> Variant:
	return CODES.get(id)


static func _class_at(texture: Texture2D, uv: Vector2) -> String:
	if texture == null:
		return ""
	var key := texture.get_instance_id()
	var known: Array = _class_maps.get(key, [])
	if known.is_empty() or known[0].get_ref() != texture:
		for old in _class_maps.keys(): # tiles come and go
			if _class_maps[old][0].get_ref() == null:
				_class_maps.erase(old)
		var image := texture.get_image()
		if image != null and image.is_compressed():
			image.decompress()
		known = [weakref(texture), image]
		_class_maps[key] = known
	var image: Image = known[1]
	if image == null or image.is_empty():
		return ""
	var x := clampi(int(uv.x * image.get_width()), 0, image.get_width() - 1)
	var y := clampi(int(uv.y * image.get_height()), 0, image.get_height() - 1)
	return CLASSES.get(roundi(image.get_pixel(x, y).r * 255.0), "")
