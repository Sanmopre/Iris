class_name RotorWash
extends MultiMeshInstance3D
## What the wind of a rotor or propeller raises from the ground: clouds of dust or powder snow, spray over water, and the grass,
## sand, flakes and drops that fly with them. Fed every frame by the entity's RotorDriver (blow()); it stays where it was raised
## and fades after the entity has gone (release()).
##
## The air of a rotor reaches the ground and runs outwards along it; over loose ground some of it goes round and round about the
## rotor, up, back in and down through the blades, and takes the pilot's view away. How much is raised depends on
## - the wind on the ground: the weight on the disc, its size and height over the ground, and how fast the aircraft moves on;
## - the ground (SURFACES): sand gives a lot, asphalt next to nothing; wet ground gives a little spray, snow lies over all.
##
## Every puff is worked out from its number and the entity's id, not from a run of random numbers, so computers that show one
## scene (IrisChannels) draw the same ones. Positions are kept in ECEF: the floating origin moves.

const SHADER := preload("res://scripts/entities/rotors/rotor_wash.gdshader")
const PUFFS := 1400
## The longest that a puff lives (s).
const LONGEST := 12.0
## A new place to measure from when it has moved so far (m).
const FAR := 4000.0

## What the ground gives: how much dust (0..1), its colour, and the grains that fly with it: share and colour.
const SURFACES := {
	"sand": [1.0, Color(0.93, 0.87, 0.76), 0.6, Color(0.62, 0.5, 0.34)],
	"soil": [0.8, Color(0.8, 0.72, 0.61), 0.4, Color(0.3, 0.23, 0.16)],
	"terrain": [0.55, Color(0.87, 0.81, 0.71), 0.4, Color(0.34, 0.3, 0.17)],
	"gravel": [0.45, Color(0.82, 0.78, 0.72), 0.5, Color(0.42, 0.4, 0.37)],
	"rock": [0.2, Color(0.8, 0.77, 0.72), 0.1, Color(0.42, 0.4, 0.37)],
	"grass": [0.22, Color(0.78, 0.72, 0.57), 1.0, Color(0.3, 0.36, 0.12)],
	"vegetation": [0.15, Color(0.75, 0.7, 0.56), 1.0, Color(0.24, 0.3, 0.1)],
	"stone_paving": [0.1, Color(0.8, 0.76, 0.7), 0.1, Color(0.4, 0.36, 0.3)],
	"asphalt": [0.07, Color(0.74, 0.71, 0.66), 0.1, Color(0.35, 0.32, 0.28)],
	"concrete": [0.07, Color(0.8, 0.78, 0.74), 0.1, Color(0.4, 0.37, 0.32)],
	"": [0.35, Color(0.86, 0.8, 0.7), 0.3, Color(0.34, 0.3, 0.2)],
}
const HARD := 0.06 # roofs, metal and the like
const SNOW := Color(0.93, 0.95, 0.98)
const SPRAY := Color(0.9, 0.93, 0.95)

enum Kind { DUST, SNOW, SPRAY }

## Which entity it belongs to (its Sen id).
var key := 0
var strength := 1.0
## How much is raised now (0..1), and what.
var amount := 0.0
var kind := Kind.DUST
## Puffs raised so far.
var raised := 0

var _georeference: CesiumGeoreference
var _anchor := PackedFloat64Array()
var _next := 0
var _slot := -1 # the number of the last puff
var _last_time := 0.0
var _last_puff := -1.0
var _released := false
var _wind_at := PackedFloat64Array()
var _wind_time := 0.0
var _wind_radius := 0.0
var _wind := 0.0
var _water := -1


## What a surface (a tileset's material id) gives in this weather (GroundWeather.ground_at: film of water, puddles, snow in m):
## {kind, amount, color, grains, grain_color}.
static func look_of(surface: String, weather := Vector3.ZERO) -> Dictionary:
	if surface == "water" or surface == "wetland":
		return {"kind": Kind.SPRAY, "amount": 1.0 if surface == "water" else 0.5, "color": SPRAY, "grains": 0.8, "grain_color": SPRAY,
			"water": surface == "water"}
	if weather.z > 0.004:
		var loose := 1.0 - 0.8 * weather.x # wet snow does not fly
		return {"kind": Kind.SNOW, "amount": clampf(weather.z / 0.04, 0.25, 1.0) * loose, "color": SNOW, "grains": 1.0, "grain_color": SNOW}
	var said: Array = SURFACES.get(surface, [HARD, Color(0.76, 0.73, 0.68), 0.05, Color(0.35, 0.32, 0.28)])
	var wet := clampf(weather.x, 0.0, 1.0)
	var dust: float = said[0] * (1.0 - wet) * (1.0 - wet)
	var spray := 0.12 * wet + 0.3 * clampf(weather.y, 0.0, 1.0)
	if spray > dust:
		return {"kind": Kind.SPRAY, "amount": spray, "color": SPRAY, "grains": 0.5, "grain_color": SPRAY}
	return {"kind": Kind.DUST, "amount": dust, "color": said[1], "grains": said[2] * (1.0 - 0.7 * wet), "grain_color": said[3]}


## Where the air of a disc of `radius` (m) at `disc` (m above the ground) reaches the ground, and how fast: `out`: its direction
## (unit), `air`: its speed (m/s), `velocity`: of the aircraft, all along `up`'s frame. {at: from the disc, wind: along the ground
## (m/s), share: 0 straight down, 1 along the ground}.
static func on_ground(disc: float, radius: float, out: Vector3, air: float, velocity: Vector3, up: Vector3) -> Dictionary:
	var falling := maxf(-out.dot(up), 0.0)
	var flat := out + up * falling
	if falling < 0.35:
		# A propeller: its air spreads and touches the ground some way behind it
		var away := maxf(disc, 0.1) * 3.0
		var still := air - maxf(velocity.dot(-flat), 0.0) * 0.6
		return {"at": flat.normalized() * away - up * disc, "wind": maxf(still, 0.0) * 0.8 * clampf(1.0 - (disc / radius - 1.0) / 4.0, 0.0, 1.0),
			"share": 1.0}
	# The air is left behind by an aircraft that moves on
	var path := out * air - velocity * 0.9
	var down := -path.dot(up)
	if down < air * 0.15:
		return {"at": -up * disc, "wind": 0.0, "share": 1.0}
	var at := path * (disc / down)
	var way := at.length() / (2.0 * radius)
	var level := velocity - up * velocity.dot(up)
	var left := 1.0 - smoothstep(0.35, 1.15, level.length() / maxf(air, 0.1)) # none in fast flight
	var wind := air * left * minf(1.0, 1.0 / maxf(way, 0.01)) * clampf(down / air, 0.0, 1.0) * clampf((5.0 - way) / 2.0, 0.0, 1.0)
	return {"at": at, "wind": wind, "share": clampf(1.0 - down / path.length(), 0.0, 1.0)}


func _init() -> void:
	process_priority = IrisOrder.TRAILS
	top_level = true
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	layers = IrisFx.EFFECT_LAYERS
	custom_aabb = AABB(Vector3.ONE * -6000.0, Vector3.ONE * 12000.0)
	visible = false


func _ready() -> void:
	_georeference = IrisFx.find_georeference(self)
	add_to_group(&"rotor_wash")


## The wind along the ground now, for the grass (GroundCover): {at (engine), radius (m), speed (m/s), time (s)}, {}: none.
func ground_wind() -> Dictionary:
	if _georeference == null or _wind_at.is_empty() or IrisFx.now() - _wind_time > 0.5:
		return {}
	return {"at": IrisFx.ecef_to_engine(_georeference, _wind_at), "radius": _wind_radius, "speed": _wind * minf(strength, 1.5), "time": fmod(_wind_time, 200.0 * PI)}


func _build() -> void:
	var material := ShaderMaterial.new()
	material.shader = SHADER
	IrisFx.cloud_mask(material)
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * 2.0
	quad.material = material
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_custom_data = true
	multimesh.use_colors = true
	multimesh.mesh = quad
	multimesh.instance_count = PUFFS
	_clear()


func _clear() -> void:
	for i in PUFFS:
		multimesh.set_instance_custom_data(i, Color(-1.0e6, 0.0, 0.0, 1.0))
	_last_puff = -1.0


## This frame: `ground` as RotorDriver found it, the disc's centre (engine), where its air goes (unit) and how fast (m/s) when it
## has left the disc, its radius (m) and the aircraft's velocity (m/s).
func blow(ground: Dictionary, centre: Vector3, out: Vector3, air: float, radius: float, velocity: Vector3) -> void:
	if _georeference == null:
		return
	var to_engine := _georeference.get_tx_ecef_to_engine().basis
	var up := (to_engine * (ground.up as Vector3)).normalized()
	var normal: Vector3 = ground.normal
	var below := IrisFx.ecef_to_engine(_georeference, ground.ecef)
	var disc := maxf((centre - below).dot(normal) / maxf(normal.dot(up), 0.3), 0.2)
	var reached := on_ground(disc, radius, out, air, velocity, up)
	var at: Vector3 = centre + (reached.at as Vector3)
	at -= normal * (at - below).dot(normal) # onto the slope
	var look: Dictionary = ground.look
	kind = look.kind
	var wind: float = reached.wind
	# Below its first speed nothing moves, at the second one all that is loose flies
	var limits: Vector2 = [Vector2(5.0, 17.0), Vector2(3.5, 13.0), Vector2(6.0, 18.0)][kind]
	amount = smoothstep(limits.x, limits.y, wind) * float(look.amount)
	if look.get("water", false):
		_water = WaterWash.put(_water, IrisFx.engine_to_ecef(_georeference, at), radius, smoothstep(4.0, 16.0, wind) * minf(strength, 1.5))
	else:
		_off_water()
	var now := IrisFx.now()
	_wind_at = IrisFx.engine_to_ecef(_georeference, at)
	_wind_time = now
	_wind_radius = radius
	_wind = wind
	if amount * strength < 0.02:
		_last_time = now
		return
	# The number of a puff is its moment: every computer raises the same ones
	var rate := (30.0 + 70.0 * amount) * minf(strength, 2.0) * (1.2 if kind == Kind.SPRAY else 1.0)
	rate = roundf(rate / 10.0) * 10.0
	var from := maxf(_last_time, now - 0.5)
	_last_time = now
	if multimesh == null:
		_build()
	var here := IrisFx.engine_to_ecef(_georeference, at)
	if _anchor.is_empty() or _away(here) > FAR:
		_anchor = here
		_clear()
	var to_ecef := to_engine.inverse()
	var origin := Vector3(here[0] - _anchor[0], here[1] - _anchor[1], here[2] - _anchor[2])
	var ahead := up.cross(Vector3.RIGHT if absf(up.x) < 0.9 else Vector3.BACK).normalized() # any direction, fixed to the Earth:
	var north := to_engine * Vector3(0, 0, 1)
	ahead = (north - up * north.dot(up)).normalized() if absf(north.dot(up)) < 0.99 else ahead
	ahead = (ahead - normal * ahead.dot(normal)).normalized()
	var side := normal.cross(ahead)
	var flat := out + up * maxf(-out.dot(up), 0.0) - velocity * 0.02
	flat = flat.normalized() * float(reached.share) if flat.length() > 0.01 else Vector3.ZERO
	var first := int(ceil(from * rate))
	var last := int(floor(now * rate))
	for number in range(maxi(first, last - 200), last + 1):
		var born := number / rate
		if born <= from:
			continue
		_raise(number, born, origin, to_ecef, normal, ahead, side, flat, wind, disc, radius, look)
	_last_puff = now


## Five numbers from 0 to 1 for a puff.
func _dice(number: int) -> Array[float]:
	var h := hash(Vector2i(key & 0x7fffffff, number))
	var out: Array[float] = []
	for i in 6:
		h = hash(h + i * 7919)
		out.append((h & 0xffffff) / 16777216.0)
	return out


func _raise(number: int, born: float, origin: Vector3, to_ecef: Basis, normal: Vector3, ahead: Vector3, side: Vector3, flat: Vector3,
		wind: float, disc: float, radius: float, look: Dictionary) -> void:
	var d := _dice(number)
	var a := d[0] * TAU
	var way := ahead * cos(a) + side * sin(a)
	way = (way + flat * 1.6).normalized() if flat.length() > 0.05 else way
	var start := way * radius * (0.45 + 0.65 * d[1]) + normal * radius * 0.05 * d[2]
	var speed := wind * (0.55 + 0.55 * d[2])
	var opacity := amount * minf(strength, 1.5)
	var color: Color = look.color
	var type := 0
	var rise := radius * (0.12 + 0.95 * d[3] * d[3])
	var reach := radius * (1.6 + 3.2 * d[4])
	var size := radius * (0.42 + 0.4 * d[5])
	var lifetime := 5.0 + 5.0 * d[2]
	var share := number % 10
	if share >= 8 and d[5] < float(look.grains):
		type = 2
		color = look.grain_color
		rise = wind * (0.12 + 0.3 * d[3])
		size = 0.025 + 0.04 * d[4] if kind != Kind.SPRAY else 0.02 + 0.035 * d[4]
		lifetime = 0.8 + 1.4 * d[1]
		opacity = 0.9
	elif share >= 5 and flat.length() < 0.5 and disc < radius * 3.0:
		type = 1
		rise = minf(disc * 0.55, radius * 0.75) * (0.55 + 0.45 * d[3])
		start = way * radius * (0.8 + 0.3 * d[1])
		reach = radius * (0.3 + 0.8 * d[4])
		size = radius * (0.35 + 0.3 * d[5])
		lifetime = 3.5 + 3.0 * d[2]
		opacity *= 0.45 * clampf(1.4 - disc / (radius * 2.2), 0.0, 1.0)
	else:
		opacity *= 0.6
	if kind == Kind.SPRAY and type != 2:
		lifetime *= 0.42
		rise *= 0.45
		reach *= 0.75
		size *= 0.75
		opacity *= 0.38
	elif kind == Kind.SNOW and type != 2:
		lifetime *= 0.8
	var i := _next
	_next = (_next + 1) % PUFFS
	raised += 1
	multimesh.set_instance_transform(i, Transform3D(Basis(to_ecef * way * maxf(speed, 0.5), to_ecef * normal * maxf(rise, 0.05),
			to_ecef * normal * reach), origin + to_ecef * start))
	multimesh.set_instance_color(i, Color(color.r, color.g, color.b, clampf(opacity, 0.0, 1.0)).srgb_to_linear())
	multimesh.set_instance_custom_data(i, Color(born, d[1] * 0.99 + 0.005, size, lifetime + 100.0 * type))


## Nothing is raised now: too high, too slow, too far.
func rest() -> void:
	amount = 0.0
	_last_time = IrisFx.now()
	_off_water()


func _off_water() -> void:
	WaterWash.take(_water)
	_water = -1


## The entity has gone: what is in the air fades, then this goes too.
func release() -> void:
	rest()
	_released = true


func _exit_tree() -> void:
	_off_water()


func _away(ecef: PackedFloat64Array) -> float:
	return Vector3(ecef[0] - _anchor[0], ecef[1] - _anchor[1], ecef[2] - _anchor[2]).length()


func _process(_delta: float) -> void:
	var now := IrisFx.now()
	var live := _last_puff >= 0.0 and now - _last_puff < LONGEST
	if not live:
		visible = false
		if _released:
			queue_free()
		return
	var to_engine := _georeference.get_tx_ecef_to_engine().basis
	global_transform = Transform3D(to_engine, IrisFx.ecef_to_engine(_georeference, _anchor))
	visible = true
	set_instance_shader_parameter(&"now", now)
	set_instance_shader_parameter(&"ir_water", 0.0 if kind == Kind.DUST else 1.0)
	set_instance_shader_parameter(&"up", to_engine * IrisFx.up_ecef(_anchor))
	set_instance_shader_parameter(&"wind", to_engine * IrisFx.wind_ecef(get_tree(), _anchor))
