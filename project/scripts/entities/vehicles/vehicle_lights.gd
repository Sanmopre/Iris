class_name VehicleLights
extends Node3D
## The light that vehicles throw on the street. The lamps themselves glow in the vehicle's own shaders, on every vehicle; real light
## sources are for the nearest ones only (BaseEntityManager.vehicle_light_sources): one spot per vehicle for its pair of low or
## high beams, with the pattern of a European head lamp, and a blue lamp above vehicles with blue lights. One node per manager.

## Beams are not worth a light source further away than this (m).
const REACH := 220.0
const LOW_CANDELA := 14000.0
const HIGH_CANDELA := 45000.0
const BLUE_CANDELA := 30.0
## The sharpest of what the picture can take: the street lamps of the tiles are weaker than real ones as well.
const MAX_LOW := 800.0
const MAX_HIGH := 2200.0
const MAX_BLUE := 5.0
const ANGLE := 42.0
const PLAIN_ANGLE := 20.0

static var _low: ImageTexture
static var _high: ImageTexture

var manager: BaseEntityManager
var _drivers: Array[GroundVehicleDriver] = []
var _spots: Array[SpotLight3D] = []
var _blues: Array[OmniLight3D] = []


static func join(driver: GroundVehicleDriver) -> void:
	var node := driver.manager.get_node_or_null(^"VehicleLights") as VehicleLights
	if node == null:
		node = VehicleLights.new()
		node.name = "VehicleLights"
		node.manager = driver.manager
		driver.manager.add_child(node)
	node._drivers.append(driver)


static func leave(driver: GroundVehicleDriver) -> void:
	var node := driver.manager.get_node_or_null(^"VehicleLights") as VehicleLights if is_instance_valid(driver.manager) else null
	if node != null:
		node._drivers.erase(driver)


func _init() -> void:
	process_priority = 61 # after the entities are placed


func _process(_delta: float) -> void:
	IrisProfiler.begin(&"Vehicles: light sources")
	var exposure := IrisFx.exposure(get_tree())
	RenderingServer.global_shader_parameter_set(&"vehicle_light", Vector4(exposure, 0.0, 0.0, 0.0))
	var beams: Array[GroundVehicleDriver] = []
	var blues: Array[GroundVehicleDriver] = []
	# By day a beam cannot be seen on the ground: below a hundredth of white at 10 m
	var wanted := manager.vehicle_light_sources if HIGH_CANDELA * exposure / 100.0 > 0.02 else 0
	if wanted > 0:
		for driver in _drivers:
			if driver.distance > REACH or driver.model == null:
				continue
			if driver.lamps & 3:
				beams.append(driver)
			if driver.lamps & (3 << 11):
				blues.append(driver)
		# The nearest first: they get the shadows, and with them the pattern
		beams.sort_custom(func(a, b): return a.distance < b.distance)
		if beams.size() > wanted:
			beams.resize(wanted)
		if blues.size() > 4:
			blues.sort_custom(func(a, b): return a.distance < b.distance)
			blues.resize(4)
	while _spots.size() < beams.size():
		_spots.append(_make_spot())
	while _blues.size() < blues.size():
		_blues.append(_make_blue())
	for i in _spots.size():
		var light := _spots[i]
		light.visible = i < beams.size()
		if light.visible:
			_aim(light, beams[i], exposure, i)
	for i in _blues.size():
		var light := _blues[i]
		light.visible = i < blues.size()
		if light.visible:
			var driver := blues[i]
			var side := 1.0 if driver.lamps & (1 << 11) else -1.0
			light.global_position = driver.entity.global_transform * Vector3(-side * 0.35, driver.model.height + 0.3, 0.0)
			light.light_energy = minf(BLUE_CANDELA * exposure, MAX_BLUE)
	IrisProfiler.end()


func _aim(light: SpotLight3D, driver: GroundVehicleDriver, exposure: float, order: int) -> void:
	var high := driver.lamps & 2 != 0
	var at := Vector3(0.0, 0.7, driver.model.length * 0.5)
	for lamp: Vector3 in driver.model.lamps.get("low", driver.model.lamps.get("high", [])):
		at.y = lamp.y
		at.z = maxf(at.z, lamp.z + 0.05)
	# The visual is in the body's axes: -Z forward; so is a spot
	var pose := driver.entity.global_transform * driver.entity.visual.transform * driver._placement.affine_inverse()
	# The renderer throws a pattern only for lights with shadows. The others are a plain cone, held low so that it stays on the road
	var pattern := order < manager.vehicle_light_shadows
	light.shadow_enabled = pattern
	light.light_projector = _pattern(high) if pattern else null
	light.spot_angle = ANGLE if pattern else PLAIN_ANGLE
	light.spot_angle_attenuation = 0.05 if pattern else 1.2
	var down := 0.0 if pattern else deg_to_rad(PLAIN_ANGLE * (0.3 if high else 0.75))
	light.global_transform = pose * Transform3D(Basis(Vector3.RIGHT, -driver._springs.x - down), Vector3(0.0, at.y, -at.z))
	light.spot_range = 160.0 if high else 75.0
	var energy := minf(HIGH_CANDELA * exposure, MAX_HIGH) if high else minf(LOW_CANDELA * exposure, MAX_LOW)
	light.light_energy = energy * (1.0 if pattern else 0.4)


func _make_spot() -> SpotLight3D:
	var light := SpotLight3D.new()
	light.spot_angle = ANGLE
	light.spot_angle_attenuation = 0.05
	light.spot_attenuation = 1.6 # a little less steep than the square: the eye sees the far road better than a camera
	light.light_color = Color(1.0, 0.88, 0.72)
	light.light_specular = 0.4
	light.light_volumetric_fog_energy = 0.6
	light.distance_fade_enabled = true
	light.distance_fade_begin = REACH - 60.0
	light.distance_fade_length = 60.0
	light.light_cull_mask &= ~IrisFx.PARTICLE_LAYER
	add_child(light)
	return light


func _make_blue() -> OmniLight3D:
	var light := OmniLight3D.new()
	light.light_color = Color(0.08, 0.22, 1.0)
	light.omni_range = 30.0
	light.omni_attenuation = 1.4
	add_child(light)
	return light


## What a pair of head lamps throws: brightest just below the horizon, dark above it, for the low beam with the step up to the
## right-hand kerb.
static func _pattern(high: bool) -> ImageTexture:
	var known := _high if high else _low
	if known != null:
		return known
	const SIZE := 256
	var image := Image.create(SIZE, SIZE, true, Image.FORMAT_RGB8)
	var reach := tan(deg_to_rad(ANGLE))
	for y in SIZE:
		for x in SIZE:
			var right := rad_to_deg(atan((2.0 * (x + 0.5) / SIZE - 1.0) * reach))
			var up := rad_to_deg(atan((1.0 - 2.0 * (y + 0.5) / SIZE) * reach))
			var v := 0.0
			if high:
				v = exp(-right * right / 90.0 - up * up / 14.0) + 0.12 * exp(-right * right / 500.0 - up * up / 60.0)
			else:
				var edge := -0.7 + clampf(right * 0.27, 0.0, 1.9)
				var below := edge - up
				var cut := smoothstep(-0.35, 0.5, below)
				v = cut * (exp(-right * right / 160.0 - below * below / 9.0) + 0.24 * exp(-right * right / 700.0 - below * below / 160.0)) + 0.004
			# Fades out before the edge of the cone, and right in front of the bumper
			v *= (1.0 - smoothstep(0.6, 0.97, Vector2(x + 0.5, y + 0.5).distance_to(Vector2.ONE * SIZE * 0.5) / (SIZE * 0.5))) * (1.0 - 0.8 * smoothstep(8.0, 24.0, -up))
			var c := clampf(v, 0.0, 1.0)
			image.set_pixel(x, y, Color(c, c, c).linear_to_srgb())
	image.generate_mipmaps()
	var texture := ImageTexture.create_from_image(image)
	if high:
		_high = texture
	else:
		_low = texture
	return texture
