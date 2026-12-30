class_name LineOfSightService
extends RefCounted
## Answers line of sight queries (ig_interface's requestSegmentLineOfSight / requestVectorLineOfSight and the
## persistent LineOfSightSegmentRequest / LineOfSightVectorRequest, see line_of_sight_requests.stl) against the
## terrain and the entities. Made by HatHotService (HatHotService.line_of_sight), whose terrain raycasts it uses.
##
## A line of sight runs from its source to its destination (segment) or along a direction from minRange to
## maxRange (vector), and stops at the first surface that blocks it:
##   - the terrain. A tileset with a query layer (see HatHotService) tells apart, wherever the ray is: the ground
##     (solidGround or softGround), water (water), buildings (building), other built things such as barriers, pylons and
##     railways (object or streamedObject), trees (biomeTree) and bushes (biomeBush). Leaves let the ray through until
##     it has crossed HatHotService.foliage_depth metres of them; trunks do not.
##     Of other tilesets only the tiles loaded now are seen, as one kind: they block when the mask has solidGround,
##     softGround, building, object or streamedObject, and their water surfaces when it has water; no trees.
##     A surface the mask lets through is passed and the ray goes on.
##   - entities (dynamicObject): the box around the entity's model. Entities in front of the terrain hit are all
##     reported (nearest first); the source's and the destination's own entities are skipped.
## Particles are not hit.
##
## The answer (ig_interface.LineOfSightResponseList, as dictionaries): one LineOfSight per hit, nearest first,
## with `visible` false; nothing hit: a single LineOfSight with `visible` true and nothing else set. Points are
## given in the requested coordinate system: geodetic, or the source entity's body axes (x forward, y right,
## z up; a geodetic source answers in geodetic). Extended answers add the colour (the surface material's albedo
## colour), normal and material of the surface hit (entities: their box's face, material unknown).

const Material_ := SenBasicTypes.Material_
## Variant keys of ig_interface.RequestPosition
const GEODETIC := 0
const ENTITY := 1
## Surfaces of the tiles that a ray can pass (those the mask lets through). After so many it counts as blocked by the last
## one: a doubtful line of sight is not reported as a free one.
const MAX_PASSES := 64
## A segment ends this short of its destination, so that the surface the destination lies on does not hide it
const DESTINATION_MARGIN := 0.25

var service: HatHotService


func _init(hat_hot_service: HatHotService) -> void:
	service = hat_hot_service


## Line of sight between two points (ig_interface.RequestPosition variants as dictionaries). Returns
## {"response": Array (LineOfSightResponseList)} or {"error": String}.
func segment(source: Dictionary, destination: Dictionary, mask: Dictionary, coordinates: int, extended := false,
		key := "") -> Dictionary:
	var from := resolve(source)
	if from.has("error"):
		return from
	var to := resolve(destination)
	if to.has("error"):
		return to
	var a: PackedFloat64Array = from.ecef
	var b: PackedFloat64Array = to.ecef
	var d := Vector3(b[0] - a[0], b[1] - a[1], b[2] - a[2])
	var length := d.length()
	if length < 1e-3:
		return {"response": [_clear()]}
	return _cast(from, d / length, 0.0, maxf(length - DESTINATION_MARGIN, 0.0), length, mask, coordinates, extended,
		[from.entity, to.entity], key)


## Line of sight along a direction from a point: azimuth / elevation (degrees) from true north and the local
## horizon for a geodetic source, from the entity's forward axis and its horizontal plane for an entity source.
func vector(source: Dictionary, azimuth: float, elevation: float, min_range: float, max_range: float,
		mask: Dictionary, coordinates: int, extended := false, key := "") -> Dictionary:
	var from := resolve(source)
	if from.has("error"):
		return from
	var az := deg_to_rad(azimuth)
	var el := deg_to_rad(elevation)
	var dir: Vector3
	var entity: SenEntity = from.entity
	if entity != null:
		var axes := entity.body_axes_ecef() # forward, right, down
		dir = (axes[0] * cos(az) + axes[1] * sin(az)) * cos(el) - axes[2] * sin(el)
	else:
		var e: PackedFloat64Array = from.ecef
		var enu := _enu(e)
		dir = (enu[0] * sin(az) + enu[1] * cos(az)) * cos(el) + enu[2] * sin(el)
	min_range = maxf(min_range, 0.0)
	max_range = maxf(max_range, min_range)
	return _cast(from, dir.normalized(), min_range, max_range, max_range, mask, coordinates, extended, [entity], key)


## A RequestPosition variant ({key or type, value}) -> {ecef, entity (SenEntity or null), name} or {error}.
func resolve(position: Dictionary) -> Dictionary:
	var key := int(position.get("key", -1))
	if key < 0:
		var type_name := str(position.get("type", ""))
		key = GEODETIC if type_name.ends_with("GeodeticSituation") else ENTITY if type_name.ends_with("LineOfSightEntityPosition") else -1
	var value: Dictionary = position.get("value", {}) if position.get("value") is Dictionary else {}
	match key:
		GEODETIC:
			var p: Dictionary = value.get("position", {})
			return {"ecef": CesiumGeoreference.lla_to_ecef(float(p.get("lat", 0.0)), float(p.get("lon", 0.0)),
				float(p.get("alt", 0.0))), "entity": null, "name": ""}
		ENTITY:
			var entity_name := str(value.get("name", ""))
			var entity := service.find_entity(entity_name)
			if entity == null:
				return {"error": "unknown entity '%s'" % entity_name}
			if not entity.has_spatial:
				return {"error": "entity '%s' has no position yet" % entity_name}
			var o: Dictionary = value.get("offset", {})
			var axes := entity.body_axes_ecef()
			var d: Vector3 = axes[0] * float(o.get("x", 0.0)) + axes[1] * float(o.get("y", 0.0)) - axes[2] * float(o.get("z", 0.0))
			return {"ecef": PackedFloat64Array([entity.ecef[0] + d.x, entity.ecef[1] + d.y, entity.ecef[2] + d.z]),
				"entity": entity, "name": entity_name}
	return {"error": "unknown RequestPosition (variant key %d)" % key}


# -------------------------------------------------------------------------------------------------

## The ray from `from` along `dir` (ECEF unit vector), counted from `start` to `end` metres; `drawn` is where the
## debug drawing ends it.
func _cast(from: Dictionary, dir: Vector3, start: float, end: float, drawn: float, mask: Dictionary,
		coordinates: int, extended: bool, skip: Array, key: String) -> Dictionary:
	var o: PackedFloat64Array = from.ecef
	var direction := PackedFloat64Array([dir.x, dir.y, dir.z])
	var origin := service._ecef_to_engine(o)
	var engine_dir := (service.georeference.get_tx_ecef_to_engine().basis * dir).normalized()
	var hits: Array[Dictionary] = [] # {range, ecef, normal (engine), entity, terrain hit}

	# Terrain: the first surface the mask does not let through
	var terrain_range := INF
	var hit := first_surface(o, direction, start, end, mask)
	if not hit.is_empty():
		terrain_range = hit.range
		hits.append({"range": hit.range, "ecef": hit.ecef, "normal": hit.normal, "entity": null, "hit": hit,
			"material": hit.material})

	# Entities in front of it
	if bool(mask.get("dynamicObject", false)) and service.entity_manager != null:
		var limit := minf(end, terrain_range)
		var a_engine := origin + engine_dir * start
		var b_engine := origin + engine_dir * limit
		for entity in service.entity_manager.get_entities():
			if entity in skip or not entity.has_spatial or not entity.is_visible_in_tree():
				continue
			var box := _box(entity)
			if box.size == Vector3.ZERO:
				continue
			var inv := entity.global_transform.affine_inverse()
			var p = box.intersects_segment(inv * a_engine, inv * b_engine)
			if p == null:
				continue
			var position: Vector3 = entity.global_transform * (p as Vector3)
			var normal := (entity.global_transform.basis * _box_normal(box, p)).normalized()
			hits.append({"range": (position - origin).dot(engine_dir), "ecef": service._engine_to_ecef(position), "normal": normal,
				"entity": entity, "hit": {}, "material": Material_.unknown})
	hits.sort_custom(func(x, y): return x.range < y.range)

	var response := []
	var hit_ecef := []
	for h in hits:
		var e: PackedFloat64Array = h.ecef
		hit_ecef.append(e)
		response.append(_line_of_sight(h, e, from, coordinates, extended))
	if response.is_empty():
		response.append(_clear())
	service.line_of_sight_queried.emit(key if not key.is_empty() else "los %s %s" % [o, dir], o, _add(o, dir * drawn),
		hit_ecef)
	return {"response": response}


## The first surface of the terrain, and of what stands on it, that stops a ray (ECEF) between `start` and `end` metres:
## HatHotService.cast_ray's keys and `material` (ig_interface.Material), or {}. What the mask lets through is passed, and so
## is everything that is not one of `materials`, if there are any. `foliage`: see cast_ray.
func first_surface(origin: PackedFloat64Array, direction: PackedFloat64Array, start: float, end: float, mask: Dictionary,
		materials: Array = [], foliage := -1.0) -> Dictionary:
	if not _any_terrain(mask):
		return {}
	var layer_mask := _layer_mask(mask)
	for pass_index in MAX_PASSES:
		var hit := service.cast_ray(origin, direction, start, end, layer_mask, foliage)
		if hit.is_empty():
			return {}
		hit.material = service._material_code(hit)
		if materials.is_empty() or hit.material in materials:
			# (a query layer has applied the mask)
			if hit.has("class") or _blocks(hit.material, mask) or (pass_index == MAX_PASSES - 1 and materials.is_empty()):
				return hit
		start = float(hit.range) + 0.05
	return {}


## The material mask as TerrainQueryLayer.Mask bits.
static func _layer_mask(mask: Dictionary) -> int:
	const BITS := {
		"solidGround": TerrainQueryLayer.MASK_GROUND, "softGround": TerrainQueryLayer.MASK_GROUND,
		"water": TerrainQueryLayer.MASK_WATER, "building": TerrainQueryLayer.MASK_BUILDING,
		"object": TerrainQueryLayer.MASK_OBJECT, "streamedObject": TerrainQueryLayer.MASK_OBJECT,
		"biomeTree": TerrainQueryLayer.MASK_TREE, "biomeBush": TerrainQueryLayer.MASK_BUSH,
	}
	var bits := 0
	for flag in BITS:
		if bool(mask.get(flag, false)):
			bits |= BITS[flag]
	return bits


## Whether the mask has anything that stands still.
static func _any_terrain(mask: Dictionary) -> bool:
	for flag in ["solidGround", "softGround", "water", "building", "object", "streamedObject", "biomeTree", "biomeBush"]:
		if bool(mask.get(flag, false)):
			return true
	return false


## Whether a surface of the tiles shown stops the ray.
func _blocks(material: int, mask: Dictionary) -> bool:
	if material == Material_.water:
		return bool(mask.get("water", false))
	for flag in ["solidGround", "softGround", "building", "object", "streamedObject"]:
		if bool(mask.get(flag, false)):
			return true
	return false


func _line_of_sight(h: Dictionary, e: PackedFloat64Array, from: Dictionary, coordinates: int, extended: bool) -> Dictionary:
	var entity: SenEntity = h.entity
	var out := {
		"entityCollided": _entity_name(entity) if entity != null else null,
		"visible": false,
		"intersection": _position(e, from, coordinates),
		"range": maxf(float(h.range), 0.0),
		"color": null,
		"normal": null,
		"material": null,
	}
	if extended:
		var lla := CesiumGeoreference.ecef_to_lla(e[0], e[1], e[2])
		var n := service._normal_az_el(h.normal, lla[0], lla[1])
		var c: Color = h.hit.color if h.hit.has("color") else _color_of(h.hit)
		out.color = {"red": int(c.r8), "green": int(c.g8), "blue": int(c.b8), "alpha": int(c.a8)}
		out.normal = {"azimuth": n.x, "elevation": n.y}
		out.material = int(h.material)
	return out


static func _clear() -> Dictionary:
	return {"entityCollided": null, "visible": true, "intersection": null, "range": null, "color": null,
		"normal": null, "material": null}


## A point as a RequestPosition variant: geodetic, or in the source entity's body axes.
func _position(e: PackedFloat64Array, from: Dictionary, coordinates: int) -> Dictionary:
	var entity: SenEntity = from.entity
	if coordinates == SenBasicTypes.CoordinateSystemType.entity and entity != null:
		var axes := entity.body_axes_ecef()
		var d := Vector3(e[0] - entity.ecef[0], e[1] - entity.ecef[1], e[2] - entity.ecef[2])
		return {"key": ENTITY, "value": {"name": from.name, "offset": {"x": d.dot(axes[0]), "y": d.dot(axes[1]),
			"z": -d.dot(axes[2])}}}
	var lla := CesiumGeoreference.ecef_to_lla(e[0], e[1], e[2])
	return {"key": GEODETIC, "value": {"position": {"lat": lla[0], "lon": lla[1], "alt": lla[2]},
		"orientation": {"yaw": 0.0, "pitch": 0.0, "roll": 0.0}}}


func _entity_name(entity: SenEntity) -> String:
	if entity.sen_object != null and not entity.sen_object.get_name().is_empty():
		return entity.sen_object.get_name()
	return entity.display_name


## The colour of the surface hit: its material's albedo colour (grey for entities and other materials).
static func _color_of(hit: Dictionary) -> Color:
	var node: MeshInstance3D = hit.get("node")
	var surface: int = hit.get("surface", -1)
	if node != null and node.mesh != null and surface >= 0 and surface < node.mesh.get_surface_count():
		var mat := node.get_active_material(surface)
		if mat is BaseMaterial3D:
			return (mat as BaseMaterial3D).albedo_color
	return Color(0.5, 0.5, 0.5)


## The box around an entity's model, in the entity's frame. Kept with the visual itself: an entity shows a cube until its
## model has loaded, and gets another visual then.
func _box(entity: SenEntity) -> AABB:
	if not is_instance_valid(entity.visual):
		return AABB()
	if entity.visual.has_meta(&"los_box"):
		return entity.visual.get_meta(&"los_box")
	var box := AABB()
	var first := true
	var inv := entity.global_transform.affine_inverse()
	for mi in [entity.visual] + entity.visual.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if m == null or m.mesh == null:
			continue
		var b := (inv * m.global_transform) * m.get_aabb()
		box = b if first else box.merge(b)
		first = false
	if not first:
		entity.visual.set_meta(&"los_box", box)
	return box


static func _box_normal(box: AABB, p: Vector3) -> Vector3:
	var best := Vector3.UP
	var best_d := INF
	for axis in 3:
		for side in [box.position[axis], box.end[axis]]:
			var d := absf(p[axis] - side)
			if d < best_d:
				best_d = d
				best = Vector3.ZERO
				best[axis] = 1.0 if side == box.end[axis] else -1.0
	return best


static func _add(e: PackedFloat64Array, d: Vector3) -> PackedFloat64Array:
	return PackedFloat64Array([e[0] + d.x, e[1] + d.y, e[2] + d.z])


## East, north, up unit vectors (ECEF) at a point.
static func _enu(e: PackedFloat64Array) -> Array[Vector3]:
	var lla := CesiumGeoreference.ecef_to_lla(e[0], e[1], e[2])
	var lat := deg_to_rad(lla[0])
	var lon := deg_to_rad(lla[1])
	return [Vector3(-sin(lon), cos(lon), 0.0), Vector3(-sin(lat) * cos(lon), -sin(lat) * sin(lon), cos(lat)),
		Vector3(cos(lat) * cos(lon), cos(lat) * sin(lon), sin(lat))]
