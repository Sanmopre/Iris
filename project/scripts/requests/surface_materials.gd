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


## The tileset's id for the surface a ray hit (the result of Cesium3DTileset.raycast, `landcover_class` is the class of the
## ground; `material` is what the surface is drawn with) or a hit in a query layer (there it is `landcover`), or "" when the
## tileset does not say.
static func id_of(hit: Dictionary, material: Material = null) -> String:
	var land := int(hit.get("landcover", hit.get("landcover_class", -1)))
	if CLASSES.has(land):
		return CLASSES[land]
	var id := str(hit.get("surface_material", ""))
	if id.is_empty() and material != null:
		id = str(material.get_meta(&"surface_material", ""))
	return id


## The ig_interface.Material code of an id; null when it has none.
static func code_of(id: String) -> Variant:
	return CODES.get(id)


## The colour a surface is drawn with (its material's, without the picture on it); grey when not known.
static func color_of(material: Material) -> Color:
	if material is BaseMaterial3D:
		return (material as BaseMaterial3D).albedo_color
	if material is ShaderMaterial: # (the tiles')
		var said: Variant = (material as ShaderMaterial).get_shader_parameter(&"albedo")
		if said is Color:
			return said
	return Color(0.5, 0.5, 0.5)


## How opaque a surface is drawn, 0 to 1: its material's alpha. A picture's own holes are not looked at.
static func opacity_of(material: Material) -> float:
	if material is BaseMaterial3D and (material as BaseMaterial3D).transparency == BaseMaterial3D.TRANSPARENCY_DISABLED:
		return 1.0
	if material is ShaderMaterial and ((material as ShaderMaterial).shader == null or not (material as ShaderMaterial).shader.code.contains("ALPHA")):
		return 1.0
	return clampf(color_of(material).a, 0.0, 1.0) if material != null else 1.0
