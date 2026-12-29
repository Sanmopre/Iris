class_name HatHotService
extends Node
## Answers HAT/HOT queries (height above terrain / height of terrain) against the loaded terrain, the Godot side
## of ig_interface's RequestManager.requestHatHot (see ig_interface/terrain_requests.stl). Sen is not involved
## here: a later RequestManager implementation only has to turn the Sen request into one of these calls and
## HatHotResult.to_response_body() into the HatHotResponseBody it returns.
##
## How: a ray along the local vertical (the WGS84 ellipsoid normal) at the query's latitude / longitude, from
## `ray_top` down to `ray_bottom` (ellipsoid heights), against the tiles shown now: Cesium3DTileset.raycast for
## tilesets with build_ray_data (built on the load workers, no main-thread cost), else the tile colliders
## (create_physics_meshes). The first terrain hit gives:
##   hot      = ellipsoid height of the hit point
##   hat      = query height - hot (the query point may be below the terrain: negative)
##   normal   = hit normal as azimuth (deg, clockwise from north, 0..360) / elevation (deg above the horizon)
##   material = what the tileset says the surface is made of (SurfaceMaterials), water for surfaces drawn with its water
##              material, else `default_material` (or what `material_resolver` says)
## Heights are ellipsoid heights, like the tileset geometry and SenEntity positions (not mean sea level).
##
## Line of sight queries go through `line_of_sight` (LineOfSightService), on the same terrain.
##
## In Iris' debug mode a HatHotDebugDraw child shows the latest queries: the query point or line of sight source
## (green), the ray (white) and the hits (red).
##
## Only terrain that is loaded can be queried: points far from the camera may have no tiles (result not valid,
## "no terrain loaded under the point") or only coarse ones (less accurate heights).

const RequestType := SenTerrainRequests.HatHotRequestType
const MaterialCode := SenBasicTypes.Material_

@export var georeference: CesiumGeoreference
## Tilesets whose colliders count as terrain. Empty = any collider (used by tests).
@export var tilesets: Array[Cesium3DTileset] = []
## Where entity requests look up entities by Sen object name.
@export var entity_manager: BaseEntityManager
## The ray runs from this ellipsoid height (or 100 m above the query point, if higher) ...
@export var ray_top := 9000.0
## ... down to this one.
@export var ray_bottom := -500.0
@export_flags_3d_physics var collision_mask := 0xFFFFFFFF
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


func _enter_tree() -> void:
	get_tree().node_added.connect(_on_node_added)


func _exit_tree() -> void:
	get_tree().node_added.disconnect(_on_node_added)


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
		for shape in tileset.find_children("*", "CollisionShape3D", true, false):
			_make_rays_hit(shape)


## Cesium3DTile builds its collider with an inverted winding (Cesium3DTile::create_trimesh_shape_inverse_winding),
## so its faces point down and ray queries pass through them (PhysicsRayQueryParameters3D.hit_back_faces does
## not help). Both sides of tile colliders are made solid as they are created.
func _on_node_added(node: Node) -> void:
	if node is CollisionShape3D and _in_tileset(node):
		_make_rays_hit(node)


func _in_tileset(node: Node) -> bool:
	for tileset in tilesets:
		if tileset and tileset.is_ancestor_of(node):
			return true
	return false


static func _make_rays_hit(shape: CollisionShape3D) -> void:
	var concave := shape.shape as ConcavePolygonShape3D
	if concave and not concave.backface_collision:
		concave.backface_collision = true


# -------------------------------------------------------------------------------------------------
# Queries

## HAT/HOT at a geodetic point (latitude, longitude in degrees, height in metres).
## ig_interface.GeodeticHatHotRequest.
func query_geodetic(lat: float, lon: float, alt: float, type: int = RequestType.extended) -> HatHotResult:
	return _query(lat, lon, alt, type)


## HAT/HOT at a point of an entity: `offset` in the entity body frame, metres (x right, y forward, z up),
## from the entity's position. ig_interface.EntityHatHotRequest.
func query_entity(entity_name: String, offset := Vector3.ZERO, type: int = RequestType.extended) -> HatHotResult:
	var entity := find_entity(entity_name)
	if entity == null:
		return HatHotResult.invalid("unknown entity '%s'" % entity_name)
	if not entity.has_spatial:
		return HatHotResult.invalid("entity '%s' has no position yet" % entity_name)
	var e := entity_point_ecef(entity, offset)
	var lla := GeoViewCamera.ecef_to_lla(e[0], e[1], e[2])
	return _query(lla[0], lla[1], lla[2], type, "%s %s" % [entity_name, offset])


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
			return query_geodetic(s.get("lat", 0.0), s.get("lon", 0.0), s.get("alt", 0.0), type)
		"EntityHatHotRequest":
			var o: Dictionary = v.get("offset", {})
			return query_entity(v.get("entityName", ""), Vector3(o.get("x", 0.0), o.get("y", 0.0), o.get("z", 0.0)), type)
	return HatHotResult.invalid("unknown HatHot request type '%s'" % request.get("type", ""))


# -------------------------------------------------------------------------------------------------
# Entities

## The entity whose Sen object (or display) name is `entity_name`, or null.
func find_entity(entity_name: String) -> SenEntity:
	if entity_manager == null:
		return null
	for entity in entity_manager.get_entities():
		if entity.display_name == entity_name:
			return entity
		if entity.sen_object and (entity.sen_object.get_name() == entity_name or entity.sen_object.get_local_name() == entity_name):
			return entity
	return null


## ECEF of a point given in the entity body frame (x right, y forward, z up, metres).
static func entity_point_ecef(entity: SenEntity, offset: Vector3) -> PackedFloat64Array:
	var axes := entity.body_axes_ecef()  # forward, right, down
	var d: Vector3 = axes[1] * offset.x + axes[0] * offset.y - axes[2] * offset.z
	return PackedFloat64Array([entity.ecef[0] + d.x, entity.ecef[1] + d.y, entity.ecef[2] + d.z])


# -------------------------------------------------------------------------------------------------
# Implementation

func _query(lat: float, lon: float, alt: float, type: int, key := "") -> HatHotResult:
	var r := _query_terrain(lat, lon, alt, type)
	queried.emit(key if not key.is_empty() else "%.7f %.7f %.2f" % [lat, lon, alt], r)
	return r


func _query_terrain(lat: float, lon: float, alt: float, type: int) -> HatHotResult:
	if georeference == null or not georeference.is_inside_tree():
		return HatHotResult.invalid("no georeference")
	var top := maxf(ray_top, alt + 100.0)
	var from := _ecef_to_engine(GeoViewCamera.lla_to_ecef(lat, lon, top))
	var to := _ecef_to_engine(GeoViewCamera.lla_to_ecef(lat, lon, ray_bottom))
	var hit := _raycast_terrain(from, to)
	if hit.is_empty():
		var r := HatHotResult.invalid("no terrain loaded under the point")
		r.query_lla = PackedFloat64Array([lat, lon, alt])
		return r

	var e := _engine_to_ecef(hit.position)
	var terrain := GeoViewCamera.ecef_to_lla(e[0], e[1], e[2])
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
	if type == RequestType.extended:
		var n := _normal_az_el(hit.normal, terrain[0], terrain[1])
		r.normal_azimuth = n.x
		r.normal_elevation = n.y
		r.material = _material_of(hit)
	return r


## First terrain hit between two engine points (e.g. along a camera's view): {position, normal, node, surface,
## collider} or {} (no loaded terrain on the segment).
func raycast_terrain(from: Vector3, to: Vector3) -> Dictionary:
	return _raycast_terrain(from, to)


## First terrain hit between two engine points: {position, normal, node, surface, collider} or {}, with the
## surface_material, uv and feature of Cesium3DTileset.raycast where it gives them.
## Tilesets with build_ray_data are queried directly (no physics); other terrain through physics colliders.
func _raycast_terrain(from: Vector3, to: Vector3) -> Dictionary:
	var best := {}
	for tileset in tilesets:
		if tileset and tileset.build_ray_data:
			var h: Dictionary = tileset.raycast(from, to)
			if not h.is_empty():
				best = {"position": h.position, "normal": h.normal, "node": h.node, "surface": h.surface, "collider": null}
				for key in ["surface_material", "uv", "feature"]:
					if h.has(key):
						best[key] = h[key]
				to = h.position  # anything else must be nearer
	var phys := _raycast_colliders(from, to)
	return phys if not phys.is_empty() else best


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


## The tileset's own name for what a surface is made of ("asphalt", "roof_tile"...: SurfaceMaterials), "" when not known:
## `hit` as raycast_terrain() gives it.
func surface_id_of(hit: Dictionary) -> String:
	var mat := _drawn_with(hit)
	return "water" if mat != null and _is_water_material(mat) else SurfaceMaterials.id_of(hit, mat)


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
## normal at a geodetic point. Points the normal up first (tile trimeshes have an inverted winding).
func _normal_az_el(engine_normal: Vector3, lat: float, lon: float) -> Vector2:
	var n := (_engine_to_ecef_basis() * engine_normal).normalized()
	var la := deg_to_rad(lat)
	var lo := deg_to_rad(lon)
	var east := Vector3(-sin(lo), cos(lo), 0.0)
	var north := Vector3(-sin(la) * cos(lo), -sin(la) * sin(lo), cos(la))
	var up := Vector3(cos(la) * cos(lo), cos(la) * sin(lo), sin(la))
	if n.dot(up) < 0.0:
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
