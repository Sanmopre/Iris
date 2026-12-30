extends SceneTree
## Headless checks of HatHotService against synthetic terrain with known answers (no tileset, no Sen):
## flat ground, a 20 degree slope, a two-surface tile with land and water, entity points, the request variant.
##   godot --headless --path project -s res://tests/test_hat_hot.gd

const LAT := 37.252
const LON := -6.934
const RT := SenTerrainRequests.HatHotRequestType
const MAT := SenBasicTypes.Material_

var failures := 0
var georef: CesiumGeoreference
var service: HatHotService


func check(ok: bool, what: String) -> void:
	print("  %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func near(a, b: float, tol: float) -> bool:
	return a != null and absf(float(a) - b) <= tol


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	print("== HatHotService")
	var world := Node3D.new()
	root.add_child(world)
	georef = CesiumGeoreference.new()
	world.add_child(georef)
	georef.set_origin_lla(LAT, LON, 0.0)

	service = HatHotService.new()
	service.georeference = georef
	world.add_child(service)

	# 1. flat ground, 50 m ellipsoid height, at the origin
	var land := StandardMaterial3D.new()
	add_ground(world, LAT, LON, 50.0, 0.0, land)
	# 2. a 20 degree slope rising towards the south (its normal leans north), 300 m, 0.05 deg north
	add_ground(world, LAT + 0.05, LON, 300.0, 20.0, land)
	# 3. one mesh with two surfaces: land (surface 0, 120 m) and water (surface 1, 10 m), ~30 km east
	var water := StandardMaterial3D.new()
	water.set_meta(&"hat_hot_water", true)
	add_two_surface_tile(world, LAT, LON + 0.33, land, water)
	await physics_frame
	await physics_frame

	# flat ground
	var r := service.query_geodetic(LAT, LON, 1050.0, RT.extended)
	check(r.valid, "flat: valid (%s)" % r)
	check(near(r.hot, 50.0, 0.05), "flat: HOT = 50 (%s)" % r.hot)
	check(near(r.hat, 1000.0, 0.05), "flat: HAT = 1000 (%s)" % r.hat)
	check(near(r.normal_elevation, 90.0, 0.05), "flat: normal elevation 90 (%s)" % r.normal_elevation)
	check(r.material == MAT.unknown, "flat: material unknown (default) (%s)" % r.material)
	var body := r.to_response_body()
	check(body.valid and body.normal is Dictionary and body.normal.has("azimuth"), "to_response_body() shape %s" % body)

	# request types fill only their fields
	r = service.query_geodetic(LAT, LON, 1050.0, RT.hat)
	check(near(r.hat, 1000.0, 0.05) and r.hot == null and r.material == null and r.normal_azimuth == null, "type hat: only HAT")
	r = service.query_geodetic(LAT, LON, 1050.0, RT.hot)
	check(near(r.hot, 50.0, 0.05) and r.hat == null, "type hot: only HOT")

	# below the terrain: negative HAT
	r = service.query_geodetic(LAT, LON, 20.0, RT.hat)
	check(near(r.hat, -30.0, 0.05), "point under the terrain: HAT = -30 (%s)" % r.hat)

	# slope
	r = service.query_geodetic(LAT + 0.05, LON, 500.0, RT.extended)
	check(near(r.hot, 300.0, 0.1), "slope: HOT = 300 (%s)" % r.hot)
	check(near(r.normal_elevation, 70.0, 0.1), "slope: normal elevation 70 (%s)" % r.normal_elevation)
	check(near(r.normal_azimuth, 0.0, 0.1), "slope: normal azimuth 0 (north) (%s)" % r.normal_azimuth)

	# two surfaces: the face index picks the right surface and material, 30 km from the origin
	r = service.query_geodetic(LAT, LON + 0.33 - 0.002, 500.0, RT.extended)
	check(near(r.hot, 120.0, 0.1) and r.material == MAT.unknown, "tile land surface: HOT 120, not water (%s, %s)" % [r.hot, r.material])
	r = service.query_geodetic(LAT, LON + 0.33 + 0.002, 500.0, RT.extended)
	check(near(r.hot, 10.0, 0.1) and r.material == MAT.water, "tile water surface: HOT 10, water (%s, %s)" % [r.hot, r.material])

	# nothing loaded there
	r = service.query_geodetic(LAT + 1.0, LON + 1.0, 500.0)
	check(not r.valid and "no terrain" in r.error, "no terrain: not valid (%s)" % r.error)

	# entities: a fake manager with one entity 200 m above the flat ground, heading east
	var manager := BaseEntityManager.new()
	var entity := SenEntity.new()
	entity.display_name = "plane1"
	var e := CesiumGeoreference.lla_to_ecef(LAT, LON, 250.0)
	entity.ecef = e
	entity.has_spatial = true
	entity.orientation = heading_east_orientation(LAT, LON)
	manager._entities[1] = entity
	service.entity_manager = manager
	r = service.query_entity("plane1", Vector3.ZERO, RT.extended)
	check(near(r.hat, 200.0, 0.05), "entity: HAT = 200 (%s)" % r.hat)
	r = service.query_entity("plane1", Vector3(0, 0, -10), RT.hat)
	check(near(r.hat, 190.0, 0.05), "entity offset z = -10 (down): HAT = 190 (%s)" % r.hat)
	var p := HatHotService.entity_point_ecef(entity, Vector3(0, 100, 0))
	var lla := CesiumGeoreference.ecef_to_lla(p[0], p[1], p[2])
	check(lla[1] > LON and absf(lla[0] - LAT) < 1e-5, "entity offset y = 100 (forward) goes east (lon %.6f)" % lla[1])
	var pts := service.query_entity_points("plane1", [{"name": "nose", "x": 0.0, "y": 5.0, "z": -2.0},
			{"name": "tail", "x": 0.0, "y": -5.0, "z": -1.0}], RT.hat)
	check(pts.size() == 2 and near(pts[0].hat, 198.0, 0.05) and near(pts[1].hat, 199.0, 0.05),
			"entity model points: HAT 198 / 199 (%s)" % [pts])
	r = service.query_entity("nobody")
	check(not r.valid and "unknown entity" in r.error, "unknown entity: not valid (%s)" % r.error)

	# the request variant, as the Sen layer will receive it
	r = service.query_request({"type": "ig_interface.GeodeticHatHotRequest",
			"value": {"source": {"lat": LAT, "lon": LON, "alt": 150.0}, "type": RT.hot}})
	check(near(r.hot, 50.0, 0.05) and r.hat == null, "query_request(GeodeticHatHotRequest) (%s)" % r)
	r = service.query_request({"type": "EntityHatHotRequest",
			"value": {"entityName": "plane1", "offset": {"x": 0.0, "y": 0.0, "z": 0.0}, "type": RT.hat}})
	check(near(r.hat, 200.0, 0.05), "query_request(EntityHatHotRequest) (%s)" % r)

	manager.free()
	entity.free()
	print("== done, failures: ", failures)
	quit(failures)


## Engine-space basis whose +Y is the local up tilted `tilt_deg` towards north, +X east.
func local_basis(lat: float, lon: float, tilt_deg: float) -> Basis:
	var la := deg_to_rad(lat)
	var lo := deg_to_rad(lon)
	var east := Vector3(-sin(lo), cos(lo), 0.0)
	var north := Vector3(-sin(la) * cos(lo), -sin(la) * sin(lo), cos(la))
	var up := Vector3(cos(la) * cos(lo), cos(la) * sin(lo), sin(la))
	var t := deg_to_rad(tilt_deg)
	var n := up * cos(t) + north * sin(t)
	var b := georef.get_tx_ecef_to_engine().basis
	var x := (b * east).normalized()
	var y := (b * n).normalized()
	return Basis(x, y, x.cross(y))


func engine_at(lat: float, lon: float, h: float) -> Vector3:
	var e := CesiumGeoreference.lla_to_ecef(lat, lon, h)
	return georef.get_tx_ecef_to_engine().basis * Vector3(e[0] - georef.get_ecef_x(), e[1] - georef.get_ecef_y(), e[2] - georef.get_ecef_z())


func add_ground(parent: Node3D, lat: float, lon: float, h: float, tilt_deg: float, mat: Material) -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(3000, 3000)
	var mi := MeshInstance3D.new()
	mi.mesh = plane
	mi.material_override = mat
	parent.add_child(mi)
	mi.global_transform = Transform3D(local_basis(lat, lon, tilt_deg), engine_at(lat, lon, h))
	add_collider(mi)


## Two quads in one ArrayMesh: west half land at 120 m (surface 0), east half water at 10 m (surface 1).
func add_two_surface_tile(parent: Node3D, lat: float, lon: float, land: Material, water: Material) -> void:
	var mesh := ArrayMesh.new()
	for s in 2:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var y := 120.0 if s == 0 else 10.0
		var x0 := -2000.0 if s == 0 else 0.0
		var x1 := 0.0 if s == 0 else 2000.0
		for v in [Vector3(x0, y, -2000), Vector3(x1, y, -2000), Vector3(x1, y, 2000),
				Vector3(x0, y, -2000), Vector3(x1, y, 2000), Vector3(x0, y, 2000)]:
			st.add_vertex(v)
		st.set_material(land if s == 0 else water)
		st.commit(mesh)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	parent.add_child(mi)
	mi.global_transform = Transform3D(local_basis(lat, lon, 0.0), engine_at(lat, lon, 0.0))
	add_collider(mi)


func add_collider(mi: MeshInstance3D) -> void:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = mi.mesh.create_trimesh_shape()
	body.add_child(shape)
	mi.add_child(body)


## RPR Euler angles (psi, theta, phi) of a level body heading east at lat/lon: forward = east, down = -up.
func heading_east_orientation(lat: float, lon: float) -> Vector3:
	var la := deg_to_rad(lat)
	var lo := deg_to_rad(lon)
	var fwd := Vector3(-sin(lo), cos(lo), 0.0)
	var up := Vector3(cos(la) * cos(lo), cos(la) * sin(lo), sin(la))
	var psi := atan2(fwd.y, fwd.x)
	var theta := -asin(clampf(fwd.z, -1.0, 1.0))
	# phi: roll that makes the body down axis = -up
	var best := 0.0
	var best_err := INF
	var probe := SenEntity.new()
	for i in 3600:
		var phi := deg_to_rad(i * 0.1 - 180.0)
		probe.orientation = Vector3(psi, theta, phi)
		var err := (probe.body_axes_ecef()[2] + up).length()
		if err < best_err:
			best_err = err
			best = phi
	probe.free()
	return Vector3(psi, theta, best)
