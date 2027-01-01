class_name EntityWeather
extends RefCounted
## What the weather leaves on one vehicle, aircraft or ship: water, dust, mud and snow. It follows GroundWeather and the rain that
## falls (Atmosphere.precipitation_at) where the entity is, how fast it goes, over what ground, and whether it stands under a roof.

## The deepest snow that stays (m); on the way it is blown off, half of it in so many metres at speed.
const MOST_SNOW := 0.14
const SNOW_LOST_IN := 900.0
## Ground that leaves mud when it is wet and dust when it is dry.
const SOFT: Array[String] = ["soil", "gravel", "grass", "sand", "terrain", "rock", "vegetation"]
## Something over it no higher than this keeps it dry (m).
const ROOF := 14.0

var wet := 0.0 ## film and drops, 0..1
var rain := 0.0 ## that falls on it now, 0..1
var dust := 0.0
var mud := 0.0
var snow := 0.0 ## m

var _dirt := 0.0 # how dirty it was before this: 0..1
var _luck := 0.0
var _known := false
var _snow_lies := 0.0
var _roof := GroundHeight.new()
var _age := 0.0


## key: its name, for the same dirt on every computer. most: of a thing of this kind, 0..1. height: of the entity (m).
func _init(key: String, most: float, height: float) -> void:
	var random := IrisFx.random([key, "dirt"])
	_dirt = pow(random.randf(), 2.0) * most
	_luck = random.randf()
	dust = _dirt * 0.7
	mud = _dirt
	# The probe looks down: from ROOF above it to just over its top
	_roof.above = ROOF + height
	_roof.below = -(height + 0.4)
	_roof.step = 2.0


## position, up: in the engine, for the roof; position NAN: not looked for (in the air). ground: the surface material under it. flying: no mud, and the wind
## takes the water and the snow.
func advance(dt: float, weather: GroundWeather, air: Atmosphere, lla: PackedFloat64Array, speed: float, ground: String, position: Vector3, up: Vector3, flying: bool) -> void:
	speed = absf(speed)
	_age += dt
	var lies := weather.ground_at(lla[0], lla[1], lla[2]) if weather != null and weather.enabled else Vector3.ZERO
	var falls := {}
	if air != null:
		falls = air.precipitation_at(lla[0], lla[1], lla[2])
	var covered := false
	if position.is_finite() and not flying and (not falls.is_empty() and falls.type != Precipitation.Type.NONE or lies.length_squared() > 0.0):
		_roof.ask(position, up)
		covered = _roof.found
	rain = 0.0
	if not covered and not falls.is_empty() and falls.type in [Precipitation.Type.RAIN, Precipitation.Type.HAIL]:
		rain = clampf(falls.intensity, 0.0, 1.0)
	var faster := weather.speed if weather != null else 1.0
	if not _known or _age < 3.0 and _roof.found:
		# It has been here for a while
		_known = true
		wet = 0.0 if covered else maxf(1.0 if rain > 0.02 else 0.0, smoothstep(0.3, 1.0, lies.x) if not flying else 0.0)
		snow = 0.0 if covered or flying else minf(lies.z, MOST_SNOW) * (1.0 if speed < 1.0 else 0.4)
		mud = _dirt
		dust = _dirt * 0.7
		if lies.x > 0.5 and not flying:
			mud = clampf(_dirt + (0.25 + 0.4 * _luck) * (1.0 if speed > 1.0 or _dirt > 0.1 else 0.5), 0.0, 1.0)
			dust *= 0.3
		_snow_lies = lies.z
	var soft := ground in SOFT
	var way := speed * dt
	if rain > 0.02:
		wet = minf(wet + rain * dt * faster / 25.0, 1.0)
		dust = maxf(dust - rain * dt * faster / 1500.0, minf(dust, 0.06))
		mud = maxf(mud - rain * dt * faster / 9000.0, minf(mud, 0.1))
	else:
		wet = maxf(wet - dt * faster / 1500.0 * (1.0 + speed / 8.0), 0.0)
	if flying:
		snow *= exp(-way / 300.0)
		_snow_lies = lies.z
		return
	if lies.x > 0.3 and lies.z < 0.02:
		# The wheels throw up what lies on the road
		mud = minf(mud + way / (350.0 if soft else 9000.0), 1.0 if soft else maxf(mud, 0.55))
		if speed > 8.0:
			wet = maxf(wet, lies.x * 0.6)
	elif lies.x < 0.1 and soft and lies.z < 0.01:
		dust = minf(dust + way / 1800.0, 1.0)
	if not covered:
		snow += maxf(lies.z - _snow_lies, 0.0)
	_snow_lies = lies.z
	snow *= exp(-way / SNOW_LOST_IN * smoothstep(3.0, 14.0, speed))
	snow = clampf(snow, 0.0, minf(MOST_SNOW, lies.z * 1.5) if not covered else MOST_SNOW)
	if snow > 0.01:
		wet = 0.0
