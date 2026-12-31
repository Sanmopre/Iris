class_name DustDevils
extends Node3D
## Dust devils: columns of dust that turn over dry bare ground on hot, sunny days with little wind.
##
## The land around the camera is cut into squares and the time into pieces; whether a dust devil rises in a square, where,
## how big it is and how it wanders follows from both (IrisFx.random), so every computer that shows the scene has the
## same ones. The land has to be bare soil there (HatHotService: what the surface is made of).
##
## Each is a MultiMesh of soft puffs that dust_devil.gdshader puts on their way around and up from the time alone.

## How often they rise (0: never, 1: the most on a day in July).
@export_range(0.0, 1.0) var amount := 0.4
## The air has to be so warm (degrees Celsius).
@export var warm := 22.0
## The most wind (m/s).
@export var most_wind := 8.0

## Squares (degrees of latitude, about 1.1 km), how far they are drawn (squares), and pieces of time (s).
const SQUARE := 0.01
const AROUND := 5
const PIECE := 90.0
const MOST := 5
const PUFFS := 260

@export var atmosphere: Atmosphere
@export var georeference: CesiumGeoreference
@export var ground_weather: GroundWeather
@export var hat_hot_service: HatHotService
@export var camera: Camera3D

## Those standing now: square and piece of time -> {node, ...}.
var standing := {}
var _bare := {} # square and piece -> height of the ground there, or NAN where none can rise
var _wait := 0.0


func _ready() -> void:
	process_priority = IrisOrder.TRAILS


## Whether the weather makes them (0 to 1).
func weather_share() -> float:
	if atmosphere == null or amount <= 0.0 or atmosphere.celestial_lights == null:
		return 0.0
	var share := smoothstep(0.35, 0.7, atmosphere.celestial_lights.sun_direction.y)
	share *= smoothstep(warm - 4.0, warm + 6.0, atmosphere.air_temperature)
	share *= 1.0 - smoothstep(most_wind * 0.6, most_wind, atmosphere.wind_speed)
	share *= smoothstep(0.3, 0.7, atmosphere.cloud_sun_transmittance)
	if atmosphere.precipitation != Precipitation.Type.NONE:
		return 0.0
	if ground_weather != null and (ground_weather.wetness > 0.1 or ground_weather.snow_depth > 0.0):
		return 0.0
	return share * amount


func _process(delta: float) -> void:
	_wait -= delta
	if _wait <= 0.0:
		_wait = 1.0
		_look_around()
	var now := IrisTime.now()
	for key in standing.keys():
		var one: Dictionary = standing[key]
		var age: float = now - one.start
		if age < 0.0 or age > one.life:
			one.node.queue_free()
			standing.erase(key)
			continue
		_place(one, age)


## Which rise around the camera in this piece of time.
func _look_around() -> void:
	if georeference == null or camera == null or hat_hot_service == null:
		return
	var share := weather_share()
	var here := CesiumGeoreference.ecef_to_lla(georeference.get_ecef_x(), georeference.get_ecef_y(), georeference.get_ecef_z())
	var piece := floori(IrisTime.now() / PIECE)
	var middle := Vector2i(floori(here[1] / SQUARE), floori(here[0] / SQUARE))
	var asked := 0
	for y in range(-AROUND, AROUND + 1):
		for x in range(-AROUND, AROUND + 1):
			var key := Vector3i(middle.x + x, middle.y + y, piece)
			if standing.has(key) or standing.size() >= MOST:
				continue
			var one := devil_of(key)
			if one.luck > share * 0.35 or IrisTime.now() > one.start + one.life - 5.0 or IrisTime.now() < one.start:
				continue
			if not _bare.has(key):
				if asked >= 2:
					continue # the ground is asked for a few at a time
				asked += 1
				_bare[key] = _bare_ground(one)
			if is_nan(_bare[key]):
				continue
			one["height"] = _bare[key]
			_raise(one)
			standing[key] = one
	for key in _bare.keys():
		if key.z < piece - 1:
			_bare.erase(key)


## The dust devil of a square and a piece of time, if the weather is good enough for its `luck`.
static func devil_of(key: Vector3i) -> Dictionary:
	var rng := IrisFx.random(["dust devil", key])
	var tall := 25.0 + 170.0 * pow(rng.randf(), 2.2)
	var life := clampf(tall * 0.6, 25.0, 75.0)
	return {"luck": rng.randf(), "longitude": (key.x + rng.randf()) * SQUARE, "latitude": (key.y + rng.randf()) * SQUARE,
			"tall": tall, "radius": tall * rng.randf_range(0.035, 0.06), "life": life,
			"start": key.z * PIECE + rng.randf() * (PIECE - life), "seed": rng.randf(), "way": rng.randf() * TAU,
			"turns": 1.0 if rng.randf() < 0.5 else -1.0}


## Height of the ground (ellipsoid) if it is bare soil, else NAN.
func _bare_ground(one: Dictionary) -> float:
	var r := hat_hot_service.query_quietly(one.latitude, one.longitude, 5000.0)
	const DRY := [SenBasicTypes.Material_.soil, SenBasicTypes.Material_.sand, SenBasicTypes.Material_.gravel]
	return float(r.hot) if r.valid and r.hot != null and r.material != null and int(r.material) in DRY else NAN


func _raise(one: Dictionary) -> void:
	var node := MultiMeshInstance3D.new()
	var mesh := MultiMesh.new()
	mesh.transform_format = MultiMesh.TRANSFORM_3D
	mesh.mesh = QuadMesh.new()
	mesh.instance_count = PUFFS
	for i in PUFFS:
		mesh.set_instance_transform(i, Transform3D.IDENTITY)
	mesh.custom_aabb = AABB(Vector3(-60, -5, -60), Vector3(120, 260, 120))
	node.multimesh = mesh
	var material := ShaderMaterial.new()
	material.shader = preload("dust_devil.gdshader")
	for key in ["tall", "radius", "seed", "turns"]:
		material.set_shader_parameter(key, one[key])
	IrisFx.cloud_mask(material)
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.layers = IrisFx.PARTICLE_LAYER
	node.set_meta(&"ir_ignore", true)
	add_child(node)
	one["node"] = node


## It wanders with the wind and in loops of its own.
func _place(one: Dictionary, age: float) -> void:
	var from := deg_to_rad(atmosphere.wind_direction)
	var drift := -Vector2(sin(from), cos(from)) * atmosphere.wind_speed * 0.8 * age
	drift += Vector2(sin(age * 0.13 + one.way), cos(age * 0.09 + one.way * 2.0)) * 12.0 + Vector2.from_angle(one.way) * 1.5 * age
	var latitude: float = one.latitude + drift.y / 111320.0
	var longitude: float = one.longitude + drift.x / (111320.0 * cos(deg_to_rad(one.latitude)))
	var ecef := CesiumGeoreference.lla_to_ecef(latitude, longitude, one.height)
	var node: MultiMeshInstance3D = one.node
	var up := (georeference.get_tx_ecef_to_engine().basis * IrisFx.up_ecef(ecef)).normalized()
	node.position = IrisFx.ecef_to_engine(georeference, ecef)
	node.basis = Basis(Quaternion(Vector3.UP, up))
	var opacity := smoothstep(0.0, 8.0, age) * (1.0 - smoothstep(one.life - 12.0, one.life, age))
	node.set_instance_shader_parameter(&"now", age)
	node.set_instance_shader_parameter(&"opacity", opacity)
