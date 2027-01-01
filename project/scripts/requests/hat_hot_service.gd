class_name HatHotService
extends Node
## Answers HAT/HOT queries (height above terrain / height of terrain) against the terrain, the Godot side
## of ig_interface's RequestManager.requestHatHot (see ig_interface/terrain_requests.stl). Sen is not involved
## here: a later RequestManager implementation only has to turn the Sen request into one of these calls and
## HatHotResult.to_response_body() into the HatHotResponseBody it returns.
##
## How: a ray along the local vertical (the WGS84 ellipsoid normal) at the query's latitude / longitude, from
## `ray_top` down to `ray_bottom` (ellipsoid heights). A tileset with a query layer (the folder query/ next to its
## tileset.json, made by `tiler query` of spain_tileset_generator; TerrainQueryLayer) answers from that: anywhere in
## the tileset, whatever the cameras have loaded, always the same for the same point. Other tilesets answer from the
## tiles shown now: Cesium3DTileset.raycast with build_ray_data (built on the load workers, no main-thread cost), else
## the tile colliders (create_physics_meshes). The first terrain hit gives:
##   hot      = ellipsoid height of the hit point
##   hat      = query height - hot (the query point may be below the terrain: negative)
##   normal   = hit normal as azimuth (deg, clockwise from north, 0..360) / elevation (deg above the horizon)
##   material = what the tileset says the surface is made of (SurfaceMaterials), water for surfaces drawn with its water
##              material, else `default_material` (or what `material_resolver` says)
## Heights are ellipsoid heights, like the tileset geometry and SenEntity positions; HatHotResult.hot_sea_level is the one above
## mean sea level (Geoid), and a request may give its point that way.
##
## Line of sight queries go through `line_of_sight` (LineOfSightService), on the same terrain.
##
## In Iris' debug mode a HatHotDebugDraw child shows the latest queries: the query point or line of sight source
## (green), the ray (white) and the hits (red).
##
## Without a query layer only terrain that is loaded can be queried: points far from the camera may have no tiles
## (result not valid, "no terrain loaded under the point") or only coarse ones (less accurate heights).

const RequestType := SenTerrainRequests.HatHotRequestType
const MaterialCode := SenBasicTypes.Material_

## What answers for a tileset: its query layer if it has one, else the tiles shown (AUTO); only the tiles; only layers.
enum Source { AUTO, TILES, LAYER }

@export var georeference: CesiumGeoreference
## Tilesets whose colliders count as terrain. Empty = any collider (used by tests).
@export var tilesets: Array[Cesium3DTileset] = []
## Where entity requests look up entities by Sen object name.
@export var entity_manager: BaseEntityManager
## The ray runs from this ellipsoid height (or 100 m above the query point, if higher) ...
@export var ray_top := 9000.0
## A surface up to this far above a point (m) still counts as the one below it: a wheel stands in the road by a few
## centimetres, and an entity on a slope or on coarse tiles by more.
@export var headroom := 2.0
## Over a ship the heights count from its deck (the first surface of its model under the point), as Iris shows the ship: on the
## waves that is not where the host has it. The entity that asks is never its own ground. Off: the sea under the ship.
@export var ship_decks := true
## ... down to this one.
@export var ray_bottom := -500.0
@export_flags_3d_physics var collision_mask := 0xFFFFFFFF
## Where answers come from (TILES and LAYER are for comparisons and tests).
@export var source: Source = Source.AUTO
## Metres of leaves a line of sight goes through before they hide what is behind (query layers only; trunks always do).
@export_range(0.0, 20.0, 0.1, "suffix:m") var foliage_depth := 1.5
## Memory for the files of a query layer. They are read ahead at the start, nearest first, up to this.
@export_range(16, 8192, 16, "suffix:MB") var layer_memory := 512
## Material code for terrain that does not say what it is made of (an ig_interface.Material value).
@export var default_material: MaterialCode = MaterialCode.unknown
## Optional: func(node: MeshInstance3D, surface: int, material: Material) -> int (Material_ code) or null to
## fall back to the default rules. For classifying terrain from tile metadata or material names later.
var material_resolver: Callable

## Every query answered: `key` names the queried point (the entity and offset, or the latitude / longitude /
## height), so a point queried again replaces its last answer (HatHotDebugDraw).
signal queried(key: String, result: HatHotResult)
## Every line of sight answered (LineOfSightService): `source` and `end` (ECEF) of the ray as drawn, `hits` the ECEF
## points hit (PackedFloat64Array each), nearest first.
signal line_of_sight_queried(key: String, source: PackedFloat64Array, end: PackedFloat64Array, hits: Array)

## Line of sight queries on the same terrain.
var line_of_sight := LineOfSightService.new(self)

var _layers := {} # tileset instance id -> [url, TerrainQueryLayer or null]


func _ready() -> void:
	var draw := HatHotDebugDraw.new()
	draw.name = "DebugDraw"
	draw.service = self
	add_child(draw)
	for tileset in tilesets:
		if tileset == null:
			continue
		if not tileset.create_physics_meshes and not tileset.build_ray_data:
			push_warning("HatHotService: tileset %s has neither build_ray_data nor create_physics_meshes: its terrain cannot be queried" % tileset.name)
		query_layer(tileset) # opened now, not at the first query


# -------------------------------------------------------------------------------------------------
# Query layers

## The query layer of a tileset: the folder query/ next to its tileset.json. Null when it has none (or the tileset
## comes from a web server).
func query_layer(tileset: Cesium3DTileset) -> TerrainQueryLayer:
	var id := tileset.get_instance_id()
	var url: String = tileset.url
	var known: Array = _layers.get(id, [])
	if not known.is_empty() and known[0] == url:
		return known[1]
	var layer: TerrainQueryLayer = null
	var folder := url.trim_prefix("file://").get_base_dir().path_join("query")
	if not url.is_empty() and not url.begins_with("http") and FileAccess.file_exists(folder.path_join("index.json")):
		layer = TerrainQueryLayer.new()
		layer.memory_limit = layer_memory
		if layer.open(folder):
			print("HatHotService: terrain queries anywhere from %s (%d files)" % [folder, layer.get_stats().tiles])
			if georeference != null:
				var o := CesiumGeoreference.ecef_to_lla(georeference.get_ecef_x(), georeference.get_ecef_y(), georeference.get_ecef_z())
				layer.preload(o[0], o[1], layer_memory)
		else:
			push_warning("HatHotService: cannot use the query layer %s: only loaded terrain is queried" % folder)
			layer = null
	_layers[id] = [url, layer]
	return layer


## A building that lost its upper part: queries go through what was above `ellipsoid_height` (-INF: all of it).
## `building`: its reference in the tileset ("name" of a hit). Query layers only.
func set_building_top(building: String, ellipsoid_height: float) -> void:
	for known in _layers.values():
		if known[1] != null:
			known[1].set_building_top(building, ellipsoid_height)


## The building is whole again.
func clear_building_top(building: String) -> void:
	for known in _layers.values():
		if known[1] != null:
			known[1].clear_building_top(building)


# -------------------------------------------------------------------------------------------------
# Queries

## HAT/HOT at a geodetic point (latitude, longitude in degrees, height in metres).
## ig_interface.GeodeticHatHotRequest.
func query_geodetic(lat: float, lon: float, alt: float, type: int = RequestType.extended) -> HatHotResult:
	return _query(lat, lon, alt, type)


## Height of the terrain (HOT) at a point, without telling the debug drawing (Iris' own questions).
func query_quietly(lat: float, lon: float, alt: float) -> HatHotResult:
	return _query_terrain(lat, lon, alt, RequestType.hot)


## HAT/HOT at a point of an entity: `offset` in the entity body frame, metres (x right, y forward, z up),
## from the entity's position. ig_interface.EntityHatHotRequest.
func query_entity(entity_name: String, offset := Vector3.ZERO, type: int = RequestType.extended) -> HatHotResult:
	var entity := find_entity(entity_name)
	if entity == null:
		return HatHotResult.invalid("unknown entity '%s'" % entity_name)
	if not entity.has_spatial:
		return HatHotResult.invalid("entity '%s' has no position yet" % entity_name)
	var e := entity_point_ecef(entity, offset)
	var lla := CesiumGeoreference.ecef_to_lla(e[0], e[1], e[2])
	return _query(lla[0], lla[1], lla[2], type, "%s %s" % [entity_name, offset], entity)


## One result per model point ({name, x, y, z} dictionaries, as ig_interface.HatHotModelPoint), for
## EntityHatHotExtendedResponse.contactPointsVal.
func query_entity_points(entity_name: String, points: Array, type: int = RequestType.extended) -> Array[HatHotResult]:
	var out: Array[HatHotResult] = []
	for p in points:
		out.append(query_entity(entity_name, Vector3(p.get("x", 0.0), p.get("y", 0.0), p.get("z", 0.0)), type))
	return out


## Answers an ig_interface.HatHotRequest variant as a dictionary ({"type": "GeodeticHatHotRequest" or
## "EntityHatHotRequest" (qualified or not), "value": {...}}), the shape the Sen layer receives. The variant
## "key", when present, decides (0 = geodetic, 1 = entity, as SenTerrainRequests.HatHotRequest.make()).
func query_request(request: Dictionary) -> HatHotResult:
	var type_name := str(request.get("type", ""))
	if request.has("key"):
		type_name = str(SenTerrainRequests.HatHotRequest.KEYS.get(int(request["key"]), type_name))
	var kind := type_name.get_slice(".", type_name.get_slice_count(".") - 1)
	var v: Dictionary = request.get("value", {})
	var type: int = int(v.get("type", RequestType.extended))
	match kind:
		"GeodeticHatHotRequest":
			var s: Dictionary = v.get("source", {})
			var reference: Variant = v.get("heightReference")
			var alt := Geoid.to_ellipsoid(s.get("lat", 0.0), s.get("lon", 0.0), s.get("alt", 0.0), int(reference) if reference != null else 0)
			return query_geodetic(s.get("lat", 0.0), s.get("lon", 0.0), alt, type)
		"EntityHatHotRequest":
			var o: Dictionary = v.get("offset", {})
			return query_entity(v.get("entityName", ""), Vector3(o.get("x", 0.0), o.get("y", 0.0), o.get("z", 0.0)), type)
	return HatHotResult.invalid("unknown HatHot request type '%s'" % request.get("type", ""))


# -------------------------------------------------------------------------------------------------
# Entities

## The entity of that name (BaseEntityManager.find_entity), or null.
func find_entity(entity_name: String) -> SenEntity:
	return entity_manager.find_entity(entity_name) if entity_manager != null else null


## ECEF of a point given in the entity body frame (x right, y forward, z up, metres).
static func entity_point_ecef(entity: SenEntity, offset: Vector3) -> PackedFloat64Array:
	var axes := entity.body_axes_ecef()  # forward, right, down
	var d: Vector3 = axes[1] * offset.x + axes[0] * offset.y - axes[2] * offset.z
	return PackedFloat64Array([entity.ecef[0] + d.x, entity.ecef[1] + d.y, entity.ecef[2] + d.z])


# -------------------------------------------------------------------------------------------------
# Implementation

func _query(lat: float, lon: float, alt: float, type: int, key := "", asking: SenEntity = null) -> HatHotResult:
	var r := _query_terrain(lat, lon, alt, type)
	if ship_decks and entity_manager != null:
		_look_for_deck(r, lat, lon, alt, type, asking)
	queried.emit(key if not key.is_empty() else "%.7f %.7f %.2f" % [lat, lon, alt], r)
	return r


var _ships: Array[SenEntity] = []
var _ships_frame := -1

## A ship under the point: its deck in place of the water (or of nothing, far out at sea).
func _look_for_deck(r: HatHotResult, lat: float, lon: float, alt: float, type: int, asking: SenEntity) -> void:
	var frame := Engine.get_process_frames()
	if frame != _ships_frame:
		_ships_frame = frame
		_ships = entity_manager.get_entities("rpr.SurfaceVessel")
	if _ships.is_empty():
		return
	var from := CesiumGeoreference.lla_to_ecef(lat, lon, alt + headroom)
	var down := _down(lat, lon)
	var dir := Vector3(down[0], down[1], down[2])
	var reach := alt + headroom - (r.terrain_lla[2] if r.valid else ray_bottom)
	var hits: Array[Dictionary] = []
	for ship in _ships:
		if ship == asking or not is_instance_valid(ship) or not ship.has_spatial or absf(ship.ecef[0] - from[0]) > 600.0 \
				or absf(ship.ecef[1] - from[1]) > 600.0 or absf(ship.ecef[2] - from[2]) > 600.0:
			continue
		line_of_sight._cross(ship, from, dir, 0.0, reach, LineOfSightService.Options.new(), hits)
	if hits.is_empty():
		return
	hits.sort_custom(func(a, b): return a.range < b.range)
	var hit := hits[0]
	if asking == null and is_instance_valid(hit.entity) and hit.entity.behaviour is ShipDriver:
		(hit.entity.behaviour as ShipDriver).deck_was_asked() # the host places things by this answer: nothing has to be lifted for it
	var e: PackedFloat64Array = hit.ecef
	var deck := CesiumGeoreference.ecef_to_lla(e[0], e[1], e[2])
	r.valid = true
	r.error = ""
	r.query_lla = PackedFloat64Array([lat, lon, alt])
	r.terrain_lla = deck
	r.terrain_ecef = e
	r.hit_node = null
	if type == RequestType.hat or type == RequestType.extended:
		r.hat = alt - deck[2]
	if type == RequestType.hot or type == RequestType.extended:
		r.hot = deck[2]
		r.hot_sea_level = deck[2] - Geoid.height(deck[0], deck[1])
	if type == RequestType.extended:
		var n := _normal_az_el(hit.normal, deck[0], deck[1])
		r.normal_azimuth = n.x
		r.normal_elevation = n.y
		r.material = int(hit.material)


func _query_terrain(lat: float, lon: float, alt: float, type: int) -> HatHotResult:
	if georeference == null or not georeference.is_inside_tree():
		return HatHotResult.invalid("no georeference")
	# The first surface below the point itself: under a bridge the road there, not the deck. A point with nothing below it is
	# under the terrain (or has no height, only a place): then the highest surface
	var down := _down(lat, lon)
	var top := maxf(ray_top, alt + 100.0)
	var hit := {}
	if alt + headroom > ray_bottom:
		hit = cast_ray(CesiumGeoreference.lla_to_ecef(lat, lon, alt + headroom), down, 0.0, alt + headroom - ray_bottom)
	if hit.is_empty():
		hit = cast_ray(CesiumGeoreference.lla_to_ecef(lat, lon, top), down, 0.0, top - ray_bottom)
	if hit.is_empty():
		var r := HatHotResult.invalid("no terrain under the point" if _covered(lat, lon) else "no terrain loaded under the point")
		r.query_lla = PackedFloat64Array([lat, lon, alt])
		return r

	var e: PackedFloat64Array = hit.ecef
	var terrain := CesiumGeoreference.ecef_to_lla(e[0], e[1], e[2])
	var r := HatHotResult.new()
	r.valid = true
	r.query_lla = PackedFloat64Array([lat, lon, alt])
	r.terrain_lla = terrain
	r.terrain_ecef = e
	r.hit_node = hit.get("node")
	if type == RequestType.hat or type == RequestType.extended:
		r.hat = alt - terrain[2]
	if type == RequestType.hot or type == RequestType.extended:
		r.hot = terrain[2]
		r.hot_sea_level = terrain[2] - Geoid.height(terrain[0], terrain[1])
	if type == RequestType.extended:
		var n := _normal_az_el(hit.normal, terrain[0], terrain[1])
		r.normal_azimuth = n.x
		r.normal_elevation = n.y
		r.material = _material_code(hit)
	return r


## First terrain hit between two engine points (e.g. along a camera's view): the keys of cast_ray, or {}.
func raycast_terrain(from: Vector3, to: Vector3) -> Dictionary:
	return _raycast_terrain(from, to)


func _raycast_terrain(from: Vector3, to: Vector3) -> Dictionary:
	var a := _engine_to_ecef(from)
	var b := _engine_to_ecef(to)
	var d := PackedFloat64Array([b[0] - a[0], b[1] - a[1], b[2] - a[2]])
	return cast_ray(a, d, 0.0, sqrt(d[0] * d[0] + d[1] * d[1] + d[2] * d[2]))


## First terrain hit from `start` to `end` metres along a ray (`origin` and `direction` in ECEF; the direction of any
## length): {} or
##   range, ecef (PackedFloat64Array), position and normal (engine)
##   node, surface, collider: what was hit of the tiles shown (null, -1, null for a hit in a query layer)
## and what is known about the surface:
##   surface_material, uv, feature: as in Cesium3DTileset.raycast (from a query layer no uv, and of the feature only a building's ref)
##   class (a TerrainQueryLayer.Mask bit), color, name (the building's reference or ""), landcover: from a query layer only
## `mask` (TerrainQueryLayer.Mask bits) chooses what stops the ray in query layers; tiles stop it whatever they are.
## `foliage`: metres of leaves that stop it (0: the outside of a crown); below 0: `foliage_depth`.
## The sea is where the tide has it now, and flood water where it stands, as they are drawn. (The strip of beach that high tide covers
## still answers with its sand.)
func cast_ray(origin: PackedFloat64Array, direction: PackedFloat64Array, start: float, end: float,
		mask: int = TerrainQueryLayer.MASK_SURFACES, foliage := -1.0) -> Dictionary:
	var hit := _cast_still(origin, direction, start, end, mask, foliage)
	if mask & TerrainQueryLayer.MASK_WATER == 0 or not is_inside_tree():
		return hit
	var ocean := get_tree().get_first_node_in_group(&"ocean") as Ocean
	if ocean != null and absf(ocean.tide_now) > 0.005:
		hit = _with_tide(hit, ocean.tide_now, origin, direction, start, end, mask, foliage)
	var water := get_tree().get_first_node_in_group(&"flood_water") as FloodWater
	if water != null and water.flood > 0.0 and water.is_known():
		hit = _with_flood(hit, water, origin, direction, start, end)
	return hit


## Whether a hit is the sea: one of its tiles, or water of a query layer as high as the sea is there.
func is_sea(hit: Dictionary) -> bool:
	if hit.has("tide"):
		return true
	var node: MeshInstance3D = hit.get("node")
	if node != null:
		return node.material_override != null and node.material_override.has_meta(&"sea")
	if int(hit.get("class", 0)) != TerrainQueryLayer.MASK_WATER or hit.has("flood"):
		return false
	var e: PackedFloat64Array = hit.ecef
	var at := CesiumGeoreference.ecef_to_lla(e[0], e[1], e[2])
	return absf(at[2] - Geoid.height(at[0], at[1])) < 0.75


## How many metres a ray sinks with each of its own.
static func _sinks(direction: PackedFloat64Array, at: PackedFloat64Array) -> float:
	var d := Vector3(direction[0], direction[1], direction[2]).normalized()
	return -d.dot(Vector3(at[0], at[1], at[2]).normalized())


## The sea's surface higher or lower than its tiles. Low tide: the ray goes on, and may meet the ground that lies dry.
func _with_tide(hit: Dictionary, tide: float, origin: PackedFloat64Array, direction: PackedFloat64Array, start: float, end: float,
		mask: int, foliage: float) -> Dictionary:
	if hit.is_empty() or not is_sea(hit):
		return hit
	var sinks := _sinks(direction, hit.ecef)
	if sinks < 0.01:
		return hit
	var range_now := maxf(float(hit.range) - tide / sinks, start)
	if tide < 0.0:
		var ground := _cast_still(origin, direction, float(hit.range) + 0.02, minf(range_now, end), mask, foliage)
		if not ground.is_empty():
			return ground
		if range_now > end:
			return {}
	hit = _moved(hit, range_now, origin, direction)
	hit["tide"] = tide
	return hit


func _with_flood(hit: Dictionary, water: FloodWater, origin: PackedFloat64Array, direction: PackedFloat64Array, start: float, end: float) -> Dictionary:
	var length := sqrt(direction[0] * direction[0] + direction[1] * direction[1] + direction[2] * direction[2])
	var far: float = hit.range if not hit.is_empty() else end
	var at := far
	for attempt in 3: # the surface is nearly level: where it is under the last point, then there
		var e := _along(origin, direction, at / length)
		var lla := CesiumGeoreference.ecef_to_lla(e[0], e[1], e[2])
		var level := water.level_at(lla[0], lla[1])
		var sinks := _sinks(direction, e)
		if is_nan(level) or sinks < 0.01 or (attempt == 0 and level <= lla[2]):
			return hit
		at -= (level - lla[2]) / sinks
	if at < start or at > far:
		return hit
	var top := _along(origin, direction, at / length)
	return _moved({"node": null, "surface": -1, "collider": null, "class": TerrainQueryLayer.MASK_WATER, "surface_material": "water",
			"color": Color(0.37, 0.28, 0.18), "name": "", "landcover": 0, "flood": true,
			"normal": georeference.get_tx_ecef_to_engine().basis * Vector3(top[0], top[1], top[2]).normalized()}, at, origin, direction)


func _moved(hit: Dictionary, to: float, origin: PackedFloat64Array, direction: PackedFloat64Array) -> Dictionary:
	var length := sqrt(direction[0] * direction[0] + direction[1] * direction[1] + direction[2] * direction[2])
	hit.range = to
	hit.ecef = _along(origin, direction, to / length)
	hit.position = _ecef_to_engine(hit.ecef)
	return hit


## cast_ray on the sea at its mean height, without a flood.
func _cast_still(origin: PackedFloat64Array, direction: PackedFloat64Array, start: float, end: float, mask: int, foliage: float) -> Dictionary:
	var length := sqrt(direction[0] * direction[0] + direction[1] * direction[1] + direction[2] * direction[2])
	if length <= 0.0 or end <= start:
		return {}
	var best := {}
	var in_tiles: Array[Cesium3DTileset] = []
	for tileset in tilesets:
		if tileset == null:
			continue
		var layer: TerrainQueryLayer = query_layer(tileset) if source != Source.TILES else null
		if layer == null:
			if source != Source.LAYER:
				in_tiles.append(tileset)
			continue
		var h := layer.raycast(origin, direction, start, end, mask, foliage if foliage >= 0.0 else foliage_depth)
		if not h.is_empty():
			end = h.range # anything else must be nearer
			best = {"range": h.range, "ecef": h.position, "position": _ecef_to_engine(h.position),
					"normal": georeference.get_tx_ecef_to_engine().basis * (h.normal as Vector3), "node": null, "surface": -1,
					"collider": null, "class": h["class"], "surface_material": h.surface_material, "color": h.color,
					"name": h.name, "landcover": h.landcover}
			if h["class"] == TerrainQueryLayer.MASK_BUILDING and not str(h.name).is_empty():
				best.feature = {"ref": h.name} # which building it is, as the tiles say it (TileBuildings.ref_of_hit)
		elif not layer.get_missing_files().is_empty():
			in_tiles.append(tileset)
	if source == Source.LAYER or mask & TerrainQueryLayer.MASK_SURFACES == 0 or (in_tiles.is_empty() and not tilesets.is_empty()):
		return best

	# The tiles shown, in engine coordinates: those with build_ray_data directly, others through physics colliders
	var from := _ecef_to_engine(_along(origin, direction, start / length))
	var to := _ecef_to_engine(_along(origin, direction, end / length))
	var hit := {}
	for tileset in in_tiles:
		if tileset.build_ray_data:
			var h: Dictionary = tileset.raycast(from, to)
			if not h.is_empty():
				hit = h
				hit.collider = null
				to = h.position
	var phys := _raycast_colliders(from, to)
	if not phys.is_empty():
		hit = phys
	if hit.is_empty():
		return best
	hit.ecef = _engine_to_ecef(hit.position)
	hit.range = start + from.distance_to(hit.position)
	return hit


static func _along(origin: PackedFloat64Array, direction: PackedFloat64Array, t: float) -> PackedFloat64Array:
	return PackedFloat64Array([origin[0] + direction[0] * t, origin[1] + direction[1] * t, origin[2] + direction[2] * t])


## The local vertical at a point, downwards (ECEF, in doubles).
static func _down(lat: float, lon: float) -> PackedFloat64Array:
	var la := deg_to_rad(lat)
	var lo := deg_to_rad(lon)
	return PackedFloat64Array([-cos(la) * cos(lo), -cos(la) * sin(lo), -sin(la)])


## Whether a query layer has the ground at a point (nothing needs to be loaded there).
func _covered(lat: float, lon: float) -> bool:
	if source == Source.TILES:
		return false
	for tileset in tilesets:
		var layer: TerrainQueryLayer = query_layer(tileset) if tileset else null
		if layer != null and layer.covers(lat, lon):
			return true
	return false


func _raycast_colliders(from: Vector3, to: Vector3) -> Dictionary:
	if from.is_equal_approx(to):
		return {}
	var space := georeference.get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(from, to, collision_mask)
	query.hit_back_faces = true
	var exclude: Array[RID] = []
	for attempt in 16:
		query.exclude = exclude
		var hit := space.intersect_ray(query)
		if hit.is_empty():
			return {}
		var collider: Object = hit.collider
		if _is_terrain(collider):
			var node := (collider as Node).get_parent() as MeshInstance3D
			return {"position": hit.position, "normal": hit.normal, "node": node,
					"surface": _surface_of_face(node, int(hit.get("face_index", -1))), "collider": collider}
		exclude.append(hit.rid)
	return {}


func _is_terrain(collider: Object) -> bool:
	if not collider is Node:
		return false
	if tilesets.is_empty():
		return true
	for tileset in tilesets:
		if tileset and tileset.is_ancestor_of(collider):
			return true
	return false


## The ig_interface.Material code for a hit of cast_ray().
func _material_code(hit: Dictionary) -> int:
	if int(hit.get("class", 0)) == TerrainQueryLayer.MASK_WATER:
		return MaterialCode.water
	return _material_of(hit)


## The tileset's own name for what a surface is made of ("asphalt", "roof_tile"...: SurfaceMaterials), "" when not known:
## `hit` as raycast_terrain() gives it.
func surface_id_of(hit: Dictionary) -> String:
	var mat := _drawn_with(hit)
	var water := int(hit.get("class", 0)) == TerrainQueryLayer.MASK_WATER or (mat != null and _is_water_material(mat))
	return "water" if water else SurfaceMaterials.id_of(hit, mat)


func _drawn_with(hit: Dictionary) -> Material:
	var node: MeshInstance3D = hit.get("node")
	var surface: int = hit.get("surface", -1)
	if node and surface >= 0 and node.mesh and surface < node.mesh.get_surface_count():
		return node.get_active_material(surface)
	return null


func _material_of(hit: Dictionary) -> int:
	var node: MeshInstance3D = hit.get("node")
	var surface: int = hit.get("surface", -1)
	var mat := _drawn_with(hit)
	if material_resolver.is_valid():
		var code = material_resolver.call(node, surface, mat)
		if code != null:
			return int(code)
	if mat != null and _is_water_material(mat):
		return MaterialCode.water
	var said = SurfaceMaterials.code_of(SurfaceMaterials.id_of(hit, mat))
	return int(said) if said != null else default_material


func _is_water_material(mat: Material) -> bool:
	for tileset in tilesets:
		if tileset and tileset.water_material == mat:
			return true
	# "water": set by materials that are water (e.g. the addon's Ocean); "hat_hot_water": tests and hand-made meshes
	return mat.has_meta(&"water") or mat.has_meta(&"hat_hot_water")


## The mesh surface that holds triangle `face` of Mesh.get_faces() (what the tile trimesh is built from).
static func _surface_of_face(node: MeshInstance3D, face: int) -> int:
	if node == null or node.mesh == null:
		return -1
	var mesh := node.mesh
	if mesh.get_surface_count() == 1 or face < 0:
		return 0 if mesh.get_surface_count() > 0 else -1
	var first := 0
	for s in mesh.get_surface_count():
		var triangles := _surface_triangles(mesh, s)
		if face < first + triangles:
			return s
		first += triangles
	return -1


static func _surface_triangles(mesh: Mesh, surface: int) -> int:
	if mesh is ArrayMesh:
		var am := mesh as ArrayMesh
		if am.surface_get_primitive_type(surface) != Mesh.PRIMITIVE_TRIANGLES:
			return 0
		var n := am.surface_get_array_index_len(surface)
		return (n if n > 0 else am.surface_get_array_len(surface)) / 3
	var arrays := mesh.surface_get_arrays(surface)
	var indices = arrays[Mesh.ARRAY_INDEX]
	return (indices.size() if indices != null and indices.size() > 0 else arrays[Mesh.ARRAY_VERTEX].size()) / 3


## Azimuth (0..360, clockwise from north) and elevation (degrees above the local horizontal) of an engine-space
## normal at a geodetic point. `upright`: points the normal up first (tile trimeshes have an inverted winding).
func _normal_az_el(engine_normal: Vector3, lat: float, lon: float, upright := true) -> Vector2:
	var n := (_engine_to_ecef_basis() * engine_normal).normalized()
	var la := deg_to_rad(lat)
	var lo := deg_to_rad(lon)
	var east := Vector3(-sin(lo), cos(lo), 0.0)
	var north := Vector3(-sin(la) * cos(lo), -sin(la) * sin(lo), cos(la))
	var up := Vector3(cos(la) * cos(lo), cos(la) * sin(lo), sin(la))
	if upright and n.dot(up) < 0.0:
		n = -n
	var elevation := rad_to_deg(asin(clampf(n.dot(up), -1.0, 1.0)))
	var horizontal := Vector2(n.dot(east), n.dot(north))
	var azimuth := 0.0 if horizontal.length() < 1e-6 else fposmod(rad_to_deg(atan2(horizontal.x, horizontal.y)), 360.0)
	azimuth = fposmod(snappedf(azimuth, 0.0001), 360.0)  # float32 noise: 359.99999 -> 0
	return Vector2(azimuth, elevation)


# Engine <-> ECEF, as BaseEntityManager places entities: engine = basis * (ecef - origin), in doubles until the
# offset from the origin.
func _ecef_to_engine(e: PackedFloat64Array) -> Vector3:
	var basis := georeference.get_tx_ecef_to_engine().basis
	return basis * Vector3(e[0] - georeference.get_ecef_x(), e[1] - georeference.get_ecef_y(), e[2] - georeference.get_ecef_z())


func _engine_to_ecef(p: Vector3) -> PackedFloat64Array:
	var d := _engine_to_ecef_basis() * p
	return PackedFloat64Array([georeference.get_ecef_x() + d.x, georeference.get_ecef_y() + d.y, georeference.get_ecef_z() + d.z])


func _engine_to_ecef_basis() -> Basis:
	return georeference.get_tx_ecef_to_engine().basis.inverse()
