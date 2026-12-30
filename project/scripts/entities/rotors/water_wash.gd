class_name WaterWash
## The marks that rotors press into water: ripples and streaks of foam that run outwards. RotorWash says where; the shaders of the
## sea and of rivers and lakes draw them (water_wash.gdshaderinc).

const MOST := 8

static var _places := {} # id -> [ecef, radius, strength]
static var _next_id := 0
static var _shown := 0


## A mark at a place; `id` as the last call returned it, -1: a new one.
static func put(id: int, ecef: PackedFloat64Array, radius: float, strength: float) -> int:
	if id < 0:
		_next_id += 1
		id = _next_id
	_places[id] = [ecef, radius, strength]
	return id


static func take(id: int) -> void:
	_places.erase(id)


static func count() -> int:
	return _places.size()


## Tells the shaders, once per frame when everything stands (BaseEntityManager).
static func show(tree: SceneTree, georeference: CesiumGeoreference) -> void:
	if _places.is_empty() and _shown == 0:
		return
	var at := PackedVector4Array()
	var up := PackedVector4Array()
	for id in _places:
		if at.size() == MOST:
			break
		var place: Array = _places[id]
		if place[2] <= 0.01:
			continue
		var p := IrisFx.ecef_to_engine(georeference, place[0])
		var u := georeference.get_tx_ecef_to_engine().basis * IrisFx.up_ecef(place[0])
		at.append(Vector4(p.x, p.y, p.z, place[1]))
		up.append(Vector4(u.x, u.y, u.z, place[2]))
	_shown = at.size()
	at.resize(MOST)
	up.resize(MOST)
	var ocean := IrisNodes.find(tree, &"Ocean") as Ocean
	if ocean == null:
		return
	for material in [ocean.material, ocean.tileset.water_material if ocean.tileset != null else null]:
		if material is ShaderMaterial:
			material.set_shader_parameter(&"wash_count", _shown)
			if _shown > 0:
				material.set_shader_parameter(&"wash_at", at)
				material.set_shader_parameter(&"wash_up", up)
				material.set_shader_parameter(&"wash_time", IrisTime.shader_time())
