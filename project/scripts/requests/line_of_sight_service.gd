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
##   - entities (dynamicObject): the triangles of their models (ModelRays). Entities in front of the terrain hit are all
##     reported (nearest first), each where the ray meets it first; the source's own entity is skipped, and so is the
##     destination's unless Options.hit_destination_entity.
## Particles are not hit. Surfaces less opaque than Options.minimum_opacity do not count.
##
## With Options.all_surfaces the ray goes on to its end: every surface it meets is a hit, the far side of a building or an
## entity too (at most MAX_SURFACES). A crown of a tree counts once.
##
## The answer (ig_interface.LineOfSightResponseList, as dictionaries): one LineOfSight per hit, nearest first,
## with `visible` false; nothing hit: a single LineOfSight with `visible` true and nothing else set. Points are
## given in the requested coordinate system: geodetic, or the source entity's body axes (x forward, y right,
## z up; a geodetic source answers in geodetic), with their height above mean sea level (Geoid) and, on an entity, the
## point in that entity's axes. Extended answers add the colour (the surface material's albedo colour), opacity, normal and
## material of the surface hit.

const Material_ := SenBasicTypes.Material_
## Variant keys of ig_interface.RequestPosition
const GEODETIC := 0
const ENTITY := 1
## Surfaces of the tiles that a ray can pass (those the mask lets through). After so many it counts as blocked by the last
## one: a doubtful line of sight is not reported as a free one.
const MAX_PASSES := 64
## A segment ends this short of its destination, so that the surface the destination lies on does not hide it
const DESTINATION_MARGIN := 0.25
## Surfaces answered with Options.all_surfaces, at most.
const MAX_SURFACES := 100
## Two surfaces of a model closer than this along the ray are one: the two sides of a sheet.
const SHEET := 0.02


## What a request may ask for besides (ig_interface.LineOfSightOptions).
class Options:
	## What the heights of the points on the Earth are counted from (SenBasicTypes.HeightReference).
	var height_reference: int = SenBasicTypes.HeightReference.ellipsoid
	## Every surface along the line, not only up to the first that blocks it.
	var all_surfaces := false
	## Surfaces less opaque than this (0 to 1) do not count.
	var minimum_opacity := 0.0
	## The destination's own entity can block the line too.
	var hit_destination_entity := false


var service: HatHotService


func _init(hat_hot_service: HatHotService) -> void:
	service = hat_hot_service


## Line of sight between two points (ig_interface.RequestPosition variants as dictionaries). Returns
## {"response": Array (LineOfSightResponseList)} or {"error": String}.
func segment(source: Dictionary, destination: Dictionary, mask: Dictionary, coordinates: int, extended := false,
		key := "", options: Options = null) -> Dictionary:
	options = options if options != null else Options.new()
	var from := resolve(source, options.height_reference)
	if from.has("error"):
		return from
	var to := resolve(destination, options.height_reference)
	if to.has("error"):
		return to
	var a: PackedFloat64Array = from.ecef
	var b: PackedFloat64Array = to.ecef
	var d := Vector3(b[0] - a[0], b[1] - a[1], b[2] - a[2])
	var length := d.length()
	if length < 1e-3:
		return {"response": [_clear()]}
	return _cast(from, d / length, 0.0, maxf(length - DESTINATION_MARGIN, 0.0), length, mask, coordinates, extended,
		[from.entity, to.entity if not options.hit_destination_entity else null], key, options)


## Line of sight along a direction from a point: azimuth / elevation (degrees) from true north and the local
## horizon for a geodetic source, from the entity's forward axis and its horizontal plane for an entity source.
func vector(source: Dictionary, azimuth: float, elevation: float, min_range: float, max_range: float,
		mask: Dictionary, coordinates: int, extended := false, key := "", options: Options = null) -> Dictionary:
	options = options if options != null else Options.new()
	var from := resolve(source, options.height_reference)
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
	return _cast(from, dir.normalized(), min_range, max_range, max_range, mask, coordinates, extended, [entity], key, options)


## A RequestPosition variant ({key or type, value}) -> {ecef, entity (SenEntity or null), name} or {error}.
## `height_reference`: what the height of a place on the Earth is counted from.
func resolve(position: Dictionary, height_reference: int = SenBasicTypes.HeightReference.ellipsoid) -> Dictionary:
	var key := int(position.get("key", -1))
	if key < 0:
		var type_name := str(position.get("type", ""))
		key = GEODETIC if type_name.ends_with("GeodeticSituation") else ENTITY if type_name.ends_with("LineOfSightEntityPosition") else -1
	var value: Dictionary = position.get("value", {}) if position.get("value") is Dictionary else {}
	match key:
		GEODETIC:
			var p: Dictionary = value.get("position", {})
			var lat := float(p.get("lat", 0.0))
			var lon := float(p.get("lon", 0.0))
			var alt := Geoid.to_ellipsoid(lat, lon, float(p.get("alt", 0.0)), height_reference)
			return {"ecef": CesiumGeoreference.lla_to_ecef(lat, lon, alt), "entity": null, "name": ""}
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
## debug drawing ends it, and where entities still count when the destination's own does.
func _cast(from: Dictionary, dir: Vector3, start: float, end: float, drawn: float, mask: Dictionary,
		coordinates: int, extended: bool, skip: Array, key: String, options: Options) -> Dictionary:
	var o: PackedFloat64Array = from.ecef
	var direction := PackedFloat64Array([dir.x, dir.y, dir.z])
	var hits: Array[Dictionary] = [] # {range, ecef, normal (engine), entity, material, color, opacity}

	# Terrain: the first surface that stops the ray, or all
	if options.all_surfaces:
		hits = _surfaces(o, direction, start, end, mask, options.minimum_opacity)
	else:
		var hit := first_surface(o, direction, start, end, mask, [], -1.0, options.minimum_opacity)
		if not hit.is_empty():
			hits.append(hit)
	var limit: float = hits[0].range if not options.all_surfaces and not hits.is_empty() else drawn if options.hit_destination_entity else end

	# Entities: in front of it, or all
	if bool(mask.get("dynamicObject", false)) and service.entity_manager != null:
		for entity in service.entity_manager.get_entities():
			if not entity in skip and entity.has_spatial and entity.is_visible_in_tree():
				_cross(entity, o, dir, start, limit, options, hits)
	hits.sort_custom(func(x, y): return x.range < y.range)
	if hits.size() > MAX_SURFACES:
		hits.resize(MAX_SURFACES)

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


## Adds where the ray meets an entity's model: first, or everywhere.
func _cross(entity: SenEntity, origin: PackedFloat64Array, dir: Vector3, start: float, end: float, options: Options,
		hits: Array[Dictionary]) -> void:
	var box := _box(entity)
	if box.size == Vector3.ZERO or end <= start:
		return
	# In the entity's own frame: exact however far it is from the scene's origin
	var pose := CollisionService.Pose.new(entity.ecef, CollisionService.axes_of(entity))
	var inverse := pose.basis.transposed()
	var o := inverse * CollisionService.between(pose.ecef, origin)
	var d := inverse * dir
	# (only near the box: a ray of many kilometres loses the triangles in rounding. Limbs and parts that move leave the box
	# of the model as it came)
	var middle := box.get_center()
	var reach := box.size.length() * 0.625
	var along := (middle - o).dot(d)
	if (o + d * along).distance_to(middle) > reach:
		return
	start = maxf(start, along - reach)
	end = minf(end, along + reach)
	while end > start and hits.size() < MAX_SURFACES * 4:
		var hit := ModelRays.hit(entity, o + d * start, o + d * end, [], options.minimum_opacity)
		if hit.is_empty():
			return
		var at := ((hit.position as Vector3) - o).dot(d)
		hits.append({"range": at, "ecef": pose.point(hit.position), "entity": entity, "material": hit.material,
			"normal": service.georeference.get_tx_ecef_to_engine().basis * (pose.basis * CollisionService._against(hit.normal, d)),
			"color": hit.color, "opacity": hit.opacity})
		if not options.all_surfaces:
			return
		start = at + SHEET


## The first surface of the terrain, and of what stands on it, that stops a ray (ECEF) between `start` and `end` metres:
## HatHotService.cast_ray's keys, `material` (ig_interface.Material), `opacity` and `entity` (null), or {}. What the mask lets through is passed, and so
## is everything that is not one of `materials`, if there are any, or less opaque than `minimum_opacity`. `foliage`: see cast_ray.
func first_surface(origin: PackedFloat64Array, direction: PackedFloat64Array, start: float, end: float, mask: Dictionary,
		materials: Array = [], foliage := -1.0, minimum_opacity := 0.0) -> Dictionary:
	if not _any_terrain(mask):
		return {}
	var layer_mask := _layer_mask(mask)
	for pass_index in MAX_PASSES:
		var hit := service.cast_ray(origin, direction, start, end, layer_mask, foliage)
		if hit.is_empty():
			return {}
		hit.material = service._material_code(hit)
		hit.opacity = SurfaceMaterials.opacity_of(service._drawn_with(hit))
		hit.entity = null
		if hit.opacity < minimum_opacity:
			pass
		elif materials.is_empty() or hit.material in materials:
			# (a query layer has applied the mask)
			if hit.has("class") or _blocks(hit.material, mask) or (pass_index == MAX_PASSES - 1 and materials.is_empty()):
				return hit
		start = float(hit.range) + 0.05
	return {}


## Every surface of the terrain and of what stands on it along a ray, as first_surface gives them. The leaves of a crown, or
## of several that touch, count once.
func _surfaces(origin: PackedFloat64Array, direction: PackedFloat64Array, start: float, end: float, mask: Dictionary,
		minimum_opacity: float) -> Array[Dictionary]:
	const STEP := 0.05
	var out: Array[Dictionary] = []
	var foliage := maxf(service.foliage_depth, 0.5)
	var in_leaves := -INF
	while out.size() < MAX_SURFACES and start < end:
		var hit := first_surface(origin, direction, start, end, mask, [], foliage, minimum_opacity)
		if hit.is_empty():
			break
		start = float(hit.range) + STEP
		if int(hit.get("class", 0)) & (TerrainQueryLayer.MASK_TREE | TerrainQueryLayer.MASK_BUSH) != 0:
			var same: bool = hit.range - in_leaves <= foliage + STEP * 2.0
			in_leaves = hit.range
			if same:
				continue
		out.append(hit)
	return out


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
	var lla := CesiumGeoreference.ecef_to_lla(e[0], e[1], e[2])
	var out := {
		"entityCollided": _entity_name(entity) if entity != null else null,
		"visible": false,
		"intersection": _position(e, from, coordinates),
		"range": maxf(float(h.range), 0.0),
		"color": null,
		"normal": null,
		"material": null,
		"heightMeanSeaLevel": lla[2] - Geoid.height(lla[0], lla[1]),
		"pointOnEntity": _on_entity(e, entity, _entity_name(entity)) if entity != null else null,
		"opacity": null,
	}
	if extended:
		var n := service._normal_az_el(h.normal, lla[0], lla[1], entity == null)
		var c: Color = h.color if h.has("color") else SurfaceMaterials.color_of(service._drawn_with(h))
		out.color = {"red": int(c.r8), "green": int(c.g8), "blue": int(c.b8), "alpha": int(c.a8)}
		out.normal = {"azimuth": n.x, "elevation": n.y}
		out.material = int(h.material)
		out.opacity = float(h.opacity)
	return out


static func _clear() -> Dictionary:
	return {"entityCollided": null, "visible": true, "intersection": null, "range": null, "color": null,
		"normal": null, "material": null, "heightMeanSeaLevel": null, "pointOnEntity": null, "opacity": null}


## A point as a RequestPosition variant: geodetic, or in the source entity's body axes.
func _position(e: PackedFloat64Array, from: Dictionary, coordinates: int) -> Dictionary:
	var entity: SenEntity = from.entity
	if coordinates == SenBasicTypes.CoordinateSystemType.entity and entity != null:
		return {"key": ENTITY, "value": _on_entity(e, entity, from.name)}
	var lla := CesiumGeoreference.ecef_to_lla(e[0], e[1], e[2])
	return {"key": GEODETIC, "value": {"position": {"lat": lla[0], "lon": lla[1], "alt": lla[2]},
		"orientation": {"yaw": 0.0, "pitch": 0.0, "roll": 0.0}}}


## A point in an entity's axes: ig_interface.LineOfSightEntityPosition.
static func _on_entity(e: PackedFloat64Array, entity: SenEntity, entity_name: String) -> Dictionary:
	var axes := entity.body_axes_ecef()
	var d := CollisionService.between(entity.ecef, e)
	return {"name": entity_name, "offset": {"x": d.dot(axes[0]), "y": d.dot(axes[1]), "z": -d.dot(axes[2])}}


func _entity_name(entity: SenEntity) -> String:
	if entity.sen_object != null and not entity.sen_object.get_name().is_empty():
		return entity.sen_object.get_name()
	return entity.display_name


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


static func _add(e: PackedFloat64Array, d: Vector3) -> PackedFloat64Array:
	return PackedFloat64Array([e[0] + d.x, e[1] + d.y, e[2] + d.z])


## East, north, up unit vectors (ECEF) at a point.
static func _enu(e: PackedFloat64Array) -> Array[Vector3]:
	var lla := CesiumGeoreference.ecef_to_lla(e[0], e[1], e[2])
	var lat := deg_to_rad(lla[0])
	var lon := deg_to_rad(lla[1])
	return [Vector3(-sin(lon), cos(lon), 0.0), Vector3(-sin(lat) * cos(lon), -sin(lat) * sin(lon), cos(lat)),
		Vector3(cos(lat) * cos(lon), cos(lat) * sin(lon), sin(lat))]
