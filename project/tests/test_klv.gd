extends SceneTree
## Headless checks of IrisKlv, the MISB ST 0601 packets of the video streams (no tileset, no Sen):
##   godot --headless --path project -s res://tests/test_klv.gd
## The packet's bytes against the examples of the standard, the checksum, and the camera's items over flat ground with
## known answers: free and attached to a turned entity, tilted, zoomed, off-axis, above the horizon.

const LAT := 37.252
const LON := -6.934
const GROUND := 50.0

var failures := 0
var georef: CesiumGeoreference


func check(ok: bool, what: String) -> void:
	print("  %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func near(a: Variant, b: float, tol: float) -> bool:
	return (a is float or a is int) and absf(float(a) - b) <= tol


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	test_packet()
	await test_camera()
	print("== %s" % ("all passed" if failures == 0 else "%d failures" % failures))
	quit(1 if failures > 0 else 0)


func test_packet() -> void:
	print("== the packet")
	# Values and bytes of the examples in MISB ST 0601
	for example in [["platformHeading", 159.974365, "71c2"], ["platformPitch", -0.431531724, "fd3d"],
			["platformRoll", 3.40586566, "08b8"], ["latitude", 60.1768229669783, "5595b66d"],
			["longitude", 128.426759042045, "5b5360c4"], ["horizontalFov", 144.571298, "cd9c"],
			["verticalFov", 152.643626, "d917"], ["relativeAzimuth", 160.719211474396, "724a0a20"],
			["relativeElevation", -168.792324833941, "87f84b86"], ["relativeRoll", 176.865437690572, "7dc55ece"],
			["slantRange", 68590.9832987444, "03830926"], ["targetWidth", 722.819867, "1281"],
			["ellipsoidHeight", 14190.7195, "c221"], ["platform", "MQ1-B", "4d51312d42"]]:
		var bytes := IrisKlv._value_bytes(IrisKlv.ITEMS[example[0]], example[1])
		check(bytes.hex_encode() == example[2], "%s %s = %s (%s)" % [example[0], example[1], example[2], bytes.hex_encode()])
	var items := {"timestamp": 1798561539123456, "latitude": -37.25, "longitude": 179.99999, "platform": "ñ".repeat(100),
			"callSign": "", "platformPitchFull": -90.0, "platformRollFull": 120.0, "version": 19}
	var packet := IrisKlv.encode(items)
	check(packet.slice(0, 16).hex_encode() == "060e2b34020b01010e01030101000000", "starts with the key of ST 0601")
	var back := IrisKlv.decode(packet)
	check(back.get("timestamp") == items.timestamp and near(back.get("latitude"), -37.25, 1e-7)
			and near(back.get("longitude"), 179.99999, 1e-7) and near(back.get("platformPitchFull"), -90.0, 1e-6), "read back")
	check(str(back.platform) == "ñ".repeat(63) and not back.has("callSign"), "long texts are cut between letters, empty ones left out")
	check(is_nan(back.platformRollFull), "a value out of its range says so")
	packet[40] ^= 1
	check(IrisKlv.decode(packet).is_empty(), "the checksum finds a damaged packet")


func test_camera() -> void:
	print("== the camera")
	var world := Node3D.new()
	root.add_child(world)
	georef = CesiumGeoreference.new()
	world.add_child(georef)
	georef.set_origin_lla(LAT, LON, 0.0)
	var terrain := HatHotService.new()
	terrain.georeference = georef
	world.add_child(terrain)
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(8000, 8000)
	ground.mesh = plane
	world.add_child(ground)
	ground.global_transform = Transform3D(level_basis(), engine_at(LAT, LON, GROUND))
	ground.create_trimesh_collision()
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1600, 900)
	world.add_child(viewport)
	var camera := GeoViewCamera.new()
	camera.georeference = georef
	camera.fov = 30.0
	viewport.add_child(camera)
	camera.current = true
	await physics_frame
	await physics_frame

	# Free, 30 degrees down to the north east
	camera.set_lla(LAT, LON, GROUND + 1000.0)
	camera.set_view(45.0, -30.0, 10.0)
	camera.place()
	var i := through(camera, null, terrain)
	check(near(i.latitude, LAT, 1e-6) and near(i.longitude, LON, 1e-6) and near(i.ellipsoidHeight, 1050.0, 0.5), "position")
	check(near(i.platformHeading, 0.0, 0.01) and near(i.relativeAzimuth, 45.0, 0.01) and near(i.relativeElevation, -30.0, 0.01)
			and near(i.relativeRoll, 10.0, 0.01), "a free camera's angles are the true ones (%.3f %.3f %.3f)" % [i.relativeAzimuth, i.relativeElevation, i.relativeRoll])
	check(near(i.verticalFov, 30.0, 0.01) and near(i.horizontalFov, 50.94, 0.01), "field of view (%.2f x %.2f)" % [i.horizontalFov, i.verticalFov])
	check(near(i.slantRange, 2000.0, 1.0), "slant range 2000 m (%.1f)" % i.slantRange)
	check(near(i.targetWidth, 2.0 * 2000.0 * tan(deg_to_rad(15.0)) * 16.0 / 9.0, 2.0), "the picture's width there (%.1f m)" % i.targetWidth)
	var side := 2000.0 * cos(deg_to_rad(30.0)) * sqrt(0.5)
	check(near(north_of(i.centerLatitude), side, 3.0) and near(east_of(i.centerLongitude), side, 3.0)
			and near(i.centerEllipsoidHeight, GROUND, 1.0), "the picture's centre on the ground")

	# Straight ahead of a camera without roll the corners are symmetrical: upper left, upper right, lower right, lower left
	camera.set_view(0.0, -60.0, 0.0)
	camera.place()
	i = through(camera, null, terrain)
	var corners := []
	for n in range(1, 5):
		corners.append(Vector2(east_of(i["cornerLongitude%d" % n]), north_of(i["cornerLatitude%d" % n])))
	check(corners[0].x < 0.0 and corners[1].x > 0.0 and near(corners[0].x, -corners[1].x, 2.0) and near(corners[2].x, -corners[3].x, 2.0),
			"corners left and right (%s)" % [corners])
	check(near(corners[0].y, 1000.0, 3.0) and near(corners[2].y, 1000.0 / tan(deg_to_rad(75.0)), 3.0) and near(corners[0].y, corners[1].y, 2.0),
			"upper corners far, lower corners near")

	# Up to the horizon there is a centre but no footprint, above it neither
	camera.set_view(0.0, -14.9, 0.0)
	camera.place()
	i = through(camera, null, terrain)
	check(i.has("centerLatitude") and not i.has("cornerLatitude1"), "no footprint when a corner looks past the ground")
	camera.set_view(0.0, 10.0, 0.0)
	camera.place()
	i = through(camera, null, terrain)
	check(not i.has("centerLatitude") and not i.has("slantRange") and i.has("latitude"), "no ground point above the horizon")

	# Another shape than the viewport's (the free camera is drawn again for its stream)
	i = IrisKlv.describe(IrisKlv.sample(camera, null, 1.0))
	check(near(i.horizontalFov, 30.0, 0.01) and near(i.verticalFov, 30.0, 0.01), "the field of view of a square stream")

	# Off-axis: 10 degrees left to 30 right
	camera.set_view(0.0, 0.0, 0.0)
	var tall := rad_to_deg(atan((tan(deg_to_rad(30.0)) + tan(deg_to_rad(10.0))) * 9.0 / 32.0))
	camera.set_frustum_angles(10.0, 30.0, tall, tall)
	camera.place()
	i = through(camera, null, null)
	check(near(i.horizontalFov, 40.0, 0.01) and near(i.relativeAzimuth, rad_to_deg(atan((tan(deg_to_rad(30.0)) - tan(deg_to_rad(10.0))) / 2.0)), 0.01),
			"off-axis: the line of sight is the picture's centre (%.2f, %.2f)" % [i.horizontalFov, i.relativeAzimuth])

	# On an entity that flies east, climbs and banks; the camera looks 90 degrees to its right and 20 down
	var entity := SenEntity.new()
	world.add_child(entity)
	entity.display_name = "VIPER1"
	entity.model = "f16"
	var view := IgView.new()
	view.kind = IgView.Kind.ATTACHED
	view.entity = entity
	view.sensor_kind = IgView.Sensor.IR
	camera.frustum_mode = GeoViewCamera.FrustumMode.SYMMETRIC
	for bank in [15.0, 70.0]:
		turn(entity, 90.0, 5.0, bank)
		camera.anchor = entity
		camera.set_view(90.0, -20.0, 0.0)
		camera.place()
		i = through(camera, view, terrain)
		var roll: Variant = i.get("platformRoll", i.get("platformRollFull"))
		var pitch: Variant = i.get("platformPitch", i.get("platformPitchFull"))
		check(near(i.platformHeading, 90.0, 0.01) and near(pitch, 5.0, 0.01) and near(roll, bank, 0.01),
				"attitude of the entity, banked %.0f (%.2f %.2f %.2f)" % [bank, i.platformHeading, pitch, roll])
		check(i.has("platformRoll") == (bank < 50.0), "in the short tags only as far as they reach")
		check(near(i.relativeAzimuth, 90.0, 0.01) and near(i.relativeElevation, -20.0, 0.01), "the camera from the entity's axes (%.2f %.2f)" % [i.relativeAzimuth, i.relativeElevation])
	check(i.callSign == "VIPER1" and i.platform == "f16" and i.sensor == "IR", "names")
	var true_angles := IrisKlv.attitude(IrisKlv.sample(camera, view))
	check(true_angles.y < -60.0, "the true angles have the entity's bank in them (%s)" % true_angles)
	var t0 := Time.get_ticks_usec()
	for n in 200:
		IrisKlv.encode(IrisKlv.describe(IrisKlv.sample(camera, view), terrain))
	print("       %.3f ms and %d bytes a packet" % [(Time.get_ticks_usec() - t0) / 200000.0, IrisKlv.encode(IrisKlv.describe(IrisKlv.sample(camera, view), terrain)).size()])
	view.free()
	world.queue_free()
	await process_frame


## What a receiver gets.
func through(camera: Camera3D, view: IgView, terrain: HatHotService) -> Dictionary:
	return IrisKlv.decode(IrisKlv.encode(IrisKlv.describe(IrisKlv.sample(camera, view), terrain)))


func north_of(lat: float) -> float:
	return (lat - LAT) * 110990.0 # metres per degree at 37 degrees north


func east_of(lon: float) -> float:
	return (lon - LON) * 88710.0


func engine_at(lat: float, lon: float, h: float) -> Vector3:
	var e := CesiumGeoreference.lla_to_ecef(lat, lon, h)
	return georef.get_tx_ecef_to_engine().basis * Vector3(e[0] - georef.get_ecef_x(), e[1] - georef.get_ecef_y(), e[2] - georef.get_ecef_z())


## East, up and south at the origin (engine axes).
func level_basis() -> Basis:
	var level := IrisKlv._level(PackedFloat64Array([LAT, LON, 0.0]))
	var b := georef.get_tx_ecef_to_engine().basis
	return Basis((b * level[1]).normalized(), (b * -level[2]).normalized(), (b * -level[0]).normalized())


## Puts the entity 1000 m above the ground with this heading, pitch and roll, as RPR says it (Euler angles from ECEF).
func turn(entity: SenEntity, heading: float, pitch: float, roll: float) -> void:
	var level := IrisKlv._level(PackedFloat64Array([LAT, LON, 0.0]))
	var local := Basis(Vector3(0, 0, 1), deg_to_rad(heading)) * Basis(Vector3(0, 1, 0), deg_to_rad(pitch)) * Basis(Vector3(1, 0, 0), deg_to_rad(roll))
	var body := Basis(level[0], level[1], level[2]) * local # forward, right, down in ECEF
	entity.orientation = Vector3(atan2(body.x.y, body.x.x), -asin(body.x.z), atan2(body.y.z, body.z.z))
	entity.ecef = CesiumGeoreference.lla_to_ecef(LAT, LON, GROUND + 1000.0)
	var b := georef.get_tx_ecef_to_engine().basis
	entity.global_transform = Transform3D(Basis(b * body.y, b * -body.z, b * -body.x).orthonormalized(), engine_at(LAT, LON, GROUND + 1000.0))
