class_name IRMaterials
extends RefCounted
## Physical surface materials for the thermal model: what each surface is made of, by the ids of the tileset's
## materials.json (spain_tileset_generator: every glTF material names one in extras.surface_material; terrain pixels
## through landcover_classes.json). The built-in table below is the same catalogue (version 2, with the thermal
## properties); a tileset's own materials.json and landcover_classes.json override it when loaded.
##
## Per material:
##   eps_lw, eps_mw   emissivity in the 8-14 um and 3-5 um bands
##   albedo           broadband solar reflectance
##   k, rho, c        conductivity W/(m K), density kg/m3, specific heat J/(kg K) of the outer layer
##   thickness        m; 0 = a half-space (ground)
##   backing          "ground" | "indoor" | "air" | "water" | "body" | "skin" | "lined" (sheet with a lining behind it: cars) | "fire" (burning gas, always FLAME_K): what is
##                    behind the layer
##   evap             fraction of potential evaporation (0 dry .. 1 open water)
##   tau              solar transmittance (glass, greenhouse film: the sun they let through is not absorbed)
##   roughness        0 (mirror) .. 1 (diffuse), for reflections of the sky and the sun
##   flags            WATER: angle-dependent emissivity (Fresnel); METAL: a specular reflector

## How uneven a surface is, in kelvin (1 sigma) at night; more in the sun. Nothing in the open has one temperature: soil is damp in places,
## sand is loose or pressed, asphalt is patched, grass is thick or thin. The twins draw it from patches of 80 m down to 6 cm.
const UNEVEN := {
	"sand": 1.1, "soil": 1.0, "gravel": 0.7, "rock": 1.0, "terrain": 0.65, "grass": 0.55, "vegetation": 0.55, "wetland": 1.0, "snow": 0.6,
	"asphalt": 0.55, "concrete": 0.5, "stone_paving": 0.5, "road_paint": 0.5, "roof_tile": 0.5, "brick": 0.35, "stone": 0.5, "plaster": 0.35,
	"water": 0.12,
}
## How little it matters which way a leaf points (0..1).
const LEAVES := {"vegetation": 0.93}
const WATER := 1
const METAL := 2

## id: [eps_lw, eps_mw, albedo, k, rho, c, thickness, backing, evap, roughness, flags]
const BUILT_IN := {
	"asphalt": [0.93, 0.92, 0.10, 0.75, 2300.0, 920.0, 0.0, "ground", 0.0, 0.8, 0],
	"concrete": [0.92, 0.90, 0.35, 1.40, 2300.0, 880.0, 0.0, "ground", 0.02, 0.8, 0],
	"road_paint": [0.90, 0.88, 0.60, 0.75, 2300.0, 920.0, 0.0, "ground", 0.0, 0.7, 0],
	"stone_paving": [0.92, 0.90, 0.25, 2.00, 2500.0, 850.0, 0.0, "ground", 0.02, 0.8, 0],
	"gravel": [0.92, 0.90, 0.25, 1.30, 2000.0, 900.0, 0.0, "ground", 0.05, 0.9, 0],
	"soil": [0.93, 0.90, 0.20, 0.90, 1500.0, 1300.0, 0.0, "ground", 0.25, 0.9, 0],
	"sand": [0.90, 0.85, 0.35, 0.30, 1600.0, 800.0, 0.0, "ground", 0.03, 0.9, 0],
	"rock": [0.92, 0.88, 0.25, 2.50, 2600.0, 800.0, 0.0, "ground", 0.01, 0.9, 0],
	"vegetation": [0.97, 0.95, 0.15, 0.50, 700.0, 3000.0, 0.003, "air", 0.80, 0.9, 0],
	"grass": [0.97, 0.95, 0.20, 0.40, 1200.0, 1500.0, 0.0, "ground", 0.55, 0.9, 0],
	"wetland": [0.97, 0.96, 0.12, 1.00, 1600.0, 2500.0, 0.0, "ground", 0.90, 0.6, 0],
	"water": [0.98, 0.97, 0.06, 0.60, 1000.0, 4186.0, 0.0, "water", 1.0, 0.05, WATER],
	"falling_water": [0.97, 0.96, 0.60, 0.60, 1000.0, 4186.0, 0.0, "water", 1.0, 0.9, 0],
	"snow": [0.99, 0.98, 0.80, 0.20, 300.0, 2090.0, 0.0, "ground", 0.30, 0.6, 0],
	"brick": [0.93, 0.90, 0.30, 0.70, 1800.0, 840.0, 0.24, "indoor", 0.0, 0.8, 0],
	"stone": [0.92, 0.88, 0.30, 2.30, 2600.0, 850.0, 0.40, "indoor", 0.0, 0.8, 0],
	"plaster": [0.91, 0.88, 0.55, 0.80, 1700.0, 900.0, 0.25, "indoor", 0.0, 0.8, 0],
	"roof_tile": [0.91, 0.88, 0.30, 1.00, 1900.0, 800.0, 0.02, "air", 0.0, 0.7, 0],
	"metal_sheet": [0.30, 0.25, 0.45, 50.0, 7850.0, 470.0, 0.001, "air", 0.0, 0.3, METAL],
	"painted_metal": [0.90, 0.85, 0.35, 50.0, 7850.0, 470.0, 0.002, "air", 0.0, 0.5, METAL],
	"steel": [0.40, 0.35, 0.40, 50.0, 7850.0, 470.0, 0.010, "air", 0.0, 0.4, METAL],
	"wire_mesh": [0.40, 0.35, 0.15, 50.0, 7850.0, 470.0, 0.003, "air", 0.0, 0.6, METAL],
	"aluminium": [0.10, 0.09, 0.65, 200.0, 2700.0, 900.0, 0.002, "air", 0.0, 0.2, METAL],
	"glass": [0.92, 0.85, 0.08, 1.00, 2500.0, 840.0, 0.006, "indoor", 0.0, 0.05, 0, 0.75],
	"porcelain": [0.92, 0.90, 0.40, 1.50, 2400.0, 1000.0, 0.020, "air", 0.0, 0.1, 0],
	"wood": [0.90, 0.88, 0.30, 0.15, 600.0, 1700.0, 0.10, "air", 0.0, 0.9, 0],
	"plastic_film": [0.40, 0.35, 0.10, 0.33, 950.0, 1900.0, 0.0002, "indoor", 0.0, 0.3, 0, 0.80],
	"plastic": [0.92, 0.90, 0.40, 0.20, 1200.0, 1500.0, 0.003, "air", 0.0, 0.5, 0],
	"solar_panel": [0.88, 0.85, 0.10, 1.00, 2400.0, 800.0, 0.040, "air", 0.0, 0.05, 0],
	"rubber": [0.90, 0.88, 0.20, 0.20, 1200.0, 1500.0, 0.020, "air", 0.0, 0.8, 0],
	"light": [0.92, 0.90, 0.10, 1.00, 2500.0, 840.0, 0.005, "air", 0.0, 0.1, 0],
	"skin": [0.98, 0.97, 0.35, 0.37, 1100.0, 3400.0, 0.002, "skin", 0.0, 0.9, 0],
	"flame": [0.25, 0.35, 0.10, 0.02, 0.3, 1200.0, 0.002, "fire", 0.0, 1.0, 0],
	"clothing": [0.95, 0.90, 0.35, 0.05, 300.0, 1400.0, 0.004, "body", 0.0, 0.9, 0],
	"terrain": [0.94, 0.90, 0.20, 1.00, 1600.0, 1100.0, 0.0, "ground", 0.15, 0.9, 0],
	"generic": [0.90, 0.88, 0.30, 1.00, 1800.0, 900.0, 0.0, "ground", 0.05, 0.8, 0],
	# Not in the tileset: the surfaces of entities (models), for IRSignature
	"vehicle_paint": [0.90, 0.85, 0.30, 200.0, 2700.0, 900.0, 0.0015, "lined", 0.0, 0.5, 0],
	"body": [0.98, 0.97, 0.35, 0.20, 1100.0, 3400.0, 0.004, "body", 0.0, 0.9, 0],
}

## Land-cover class id -> material id (classes.yaml of the tileset generator), overridden by landcover_classes.json.
const BUILT_IN_CLASSES := {
	0: "terrain", 1: "water", 2: "wetland", 3: "vegetation", 4: "vegetation", 5: "grass", 6: "soil",
	7: "concrete", 8: "asphalt", 9: "rock", 10: "sand", 11: "snow",
}

## Ordered material ids: the row of each in the model's tables (IRThermalModel, the state texture).
var ids := PackedStringArray()
## id -> Dictionary of the properties above (named).
var table := {}
## Land-cover class id -> material row.
var class_rows := PackedInt32Array()
var _rows := {}


func _init() -> void:
	for id in BUILT_IN:
		_put(id, BUILT_IN[id])
	set_classes(BUILT_IN_CLASSES)


func _put(id: String, v: Array) -> void:
	table[id] = {
		"eps_lw": float(v[0]), "eps_mw": float(v[1]), "albedo": float(v[2]), "k": float(v[3]), "rho": float(v[4]),
		"c": float(v[5]), "thickness": float(v[6]), "backing": str(v[7]), "evap": float(v[8]),
		"roughness": float(v[9]), "flags": int(v[10]), "tau": float(v[11]) if v.size() > 11 else 0.0,
	}
	if not _rows.has(id):
		_rows[id] = ids.size()
		ids.append(id)


## The row of a material id (unknown ids: "generic").
func row(id: String) -> int:
	return int(_rows.get(id, _rows["generic"]))


## The row of a built-in material in every table: a tileset's catalogue only adds rows.
static func row_of(id: String) -> int:
	return BUILT_IN.keys().find(id)


func has(id: String) -> bool:
	return _rows.has(id)


func get_material(id: String) -> Dictionary:
	return table.get(id, table["generic"])


func count() -> int:
	return ids.size()


func set_classes(classes: Dictionary) -> void:
	class_rows.resize(256)
	class_rows.fill(row("terrain"))
	for cls in classes:
		var c := int(cls)
		if c >= 0 and c < 256:
			class_rows[c] = row(str(classes[cls]))


## Reads a tileset's materials.json: its values override the built-in ones; new ids are added. Returns false when
## the file is missing or unreadable (the built-in table stays).
func load_catalogue(path: String) -> bool:
	if not FileAccess.file_exists(path):
		return false
	var doc = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not doc is Dictionary or not doc.get("materials") is Dictionary:
		push_warning("IRMaterials: %s is not a materials catalogue" % path)
		return false
	for id in doc.materials:
		var m: Dictionary = doc.materials[id]
		var base: Dictionary = (table.get(id, table["generic"]) as Dictionary).duplicate()
		var v := [
			float(m.get("thermal_emissivity", base.eps_lw)), float(m.get("thermal_emissivity_mwir", base.eps_mw)),
			float(m.get("solar_albedo", base.albedo)), float(m.get("thermal_conductivity_w_mk", base.k)),
			float(m.get("density_kg_m3", base.rho)), float(m.get("specific_heat_j_kgk", base.c)),
			float(m.get("thermal_thickness_m", base.thickness)), str(m.get("thermal_backing", base.backing)),
			float(m.get("evaporation_factor", base.evap)), base.roughness,
			base.flags | (METAL if bool(m.get("radar_conductor", false)) else 0),
			float(m.get("solar_transmittance", base.tau)),
		]
		if id == "gravel": # the tiles' name for dirt roads: pressed by wheels, they hold the day's warmth longer than loose stones
			v[3] = maxf(v[3], 1.3)
			v[4] = maxf(v[4], 2000.0)
		_put(str(id), v)
	return true


## Reads a tileset's landcover_classes.json (class id -> material).
func load_classes(path: String) -> bool:
	if not FileAccess.file_exists(path):
		return false
	var doc = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not doc is Dictionary or not doc.get("classes") is Array:
		return false
	var classes := {}
	for c in doc.classes:
		if c is Dictionary and c.has("id"):
			classes[int(c.id)] = str(c.get("material", "terrain"))
	set_classes(classes)
	return true
