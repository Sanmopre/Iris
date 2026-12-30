class_name ShipSpray
extends MultiMeshInstance3D
## The water that a ship's bow throws up when it falls into a wave or cuts through it. Fed every frame by the ship's ShipDriver (throw()):
## how fast the hull and the water close at each side of the bow. It stays where it was thrown up; the drift comes from the wind.
##
## Every puff is worked out from its number and the entity's id, so computers that show one scene draw the same ones. Positions are
## kept in ECEF: the floating origin moves.

const SHADER := preload("res://scripts/entities/ships/ship_spray.gdshader")
const PUFFS := 2400
const LONGEST := 4.0
const FAR := 4000.0
## Puffs a second at the most, for each side.
const RATE := 260.0

## Which entity it belongs to (its Sen id).
var key := 0
## Puffs thrown up so far.
var thrown := 0

var _georeference: CesiumGeoreference
var _anchor := PackedFloat64Array()
var _next := 0
var _last_time := -1.0
var _last_puff := -1.0
var _released := false


func _init() -> void:
	process_priority = IrisOrder.TRAILS
	top_level = true
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	layers = IrisFx.PARTICLE_LAYER
	custom_aabb = AABB(Vector3.ONE * -6000.0, Vector3.ONE * 12000.0)
	visible = false


func _ready() -> void:
	_georeference = IrisFx.find_georeference(self)


## How much water goes up, 0..1, when hull and water close at `closing` m/s in a ship that makes `speed` m/s.
static func amount_of(closing: float, speed: float) -> float:
	return smoothstep(1.4, 5.0, maxf(closing, 0.0) + 0.16 * maxf(speed, 0.0))


## This frame: `sides`: for port and starboard {ecef: where the bow meets the water, out: away from the hull (ECEF unit), amount: 0..1};
## the ship's way (ECEF, m/s), its up, and how large it is (m, about half its beam); strength: 1 as in reality.
func throw(sides: Array[Dictionary], way: Vector3, up: Vector3, size: float, strength: float) -> void:
	var now := IrisFx.now()
	var from := maxf(_last_time, now - 0.25)
	_last_time = now
	if _georeference == null or strength <= 0.0:
		return
	for s in sides.size():
		var side: Dictionary = sides[s]
		var amount: float = side.amount
		if amount < 0.03:
			continue
		if multimesh == null:
			_build()
		var here: PackedFloat64Array = side.ecef
		if _anchor.is_empty() or Vector3(here[0] - _anchor[0], here[1] - _anchor[1], here[2] - _anchor[2]).length() > FAR:
			_anchor = here.duplicate()
			_clear()
		var at := Vector3(here[0] - _anchor[0], here[1] - _anchor[1], here[2] - _anchor[2])
		for number in range(int(ceil(from * RATE)), int(floor(now * RATE)) + 1):
			var dice := _dice(number * 2 + s)
			if number / RATE <= from or dice[0] > amount * minf(strength, 1.5) * 2.0:
				continue
			_put(number / RATE, at, side.out, way, up, size, amount, strength, dice)
			_last_puff = now


func _put(born: float, at: Vector3, out: Vector3, way: Vector3, up: Vector3, size: float, amount: float, strength: float, dice: Array[float]) -> void:
	var lump := dice[1] < 0.4
	var high := (1.8 + 5.5 * amount) * (0.45 + 0.75 * dice[2]) * clampf(sqrt(size / 3.0), 0.5, 1.7) # m/s
	var flung := dice[5] > 0.8 # a few drops fly much further than the rest
	if flung:
		high *= 1.35
	var velocity := up * high + out * high * (0.35 + 1.0 * dice[3] * dice[3] + (0.4 if flung else 0.0)) + way * (0.55 + 0.35 * dice[4])
	var ahead := way.normalized() if way.length() > 0.1 else Vector3.ZERO
	var start := at + ahead * (dice[4] - 0.75) * size * 1.6 + out * size * 0.12 * dice[5]
	var wide := (0.32 + 0.6 * dice[5]) * clampf(size / 3.0, 0.35, 2.6) * (0.55 if lump else 1.0) * (0.6 + 0.6 * amount) * (0.6 if flung else 1.0)
	var lifetime := clampf((1.0 if lump else 1.4) * (0.6 + 0.8 * dice[3]) * high / 4.0 + 0.4, 0.5, LONGEST - 0.2)
	var i := _next
	_next = (_next + 1) % PUFFS
	thrown += 1
	multimesh.set_instance_transform(i, Transform3D(Basis(velocity, up, velocity.cross(up).normalized() * 0.1 + up * 1e-3), start))
	multimesh.set_instance_color(i, Color(1, 1, 1, clampf((0.95 if lump else 0.6) * (0.22 + 0.85 * amount) * minf(strength, 1.3), 0.0, 1.0)))
	multimesh.set_instance_custom_data(i, Color(born, dice[2] * 0.99 + 0.005, wide, lifetime + (100.0 if lump else 0.0)))


func _dice(number: int) -> Array[float]:
	var h := hash(Vector2i(key & 0x7fffffff, number))
	var out: Array[float] = []
	for i in 6:
		h = hash(h + i * 7919)
		out.append((h & 0xffffff) / 16777216.0)
	return out


func _build() -> void:
	var material := ShaderMaterial.new()
	material.shader = SHADER
	material.set_shader_parameter(&"drops", load("res://addons/iris_world/water/ocean/foam.png"))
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


## The ship has gone: what is in the air falls, then this goes too.
func release() -> void:
	_released = true


func _process(_delta: float) -> void:
	var now := IrisFx.now()
	if _last_puff < 0.0 or now - _last_puff > LONGEST or now < _last_puff:
		visible = false
		if _released:
			queue_free()
		return
	var to_engine := _georeference.get_tx_ecef_to_engine().basis
	global_transform = Transform3D(to_engine, IrisFx.ecef_to_engine(_georeference, _anchor))
	visible = true
	set_instance_shader_parameter(&"now", now)
	set_instance_shader_parameter(&"wind", to_engine * IrisFx.wind_ecef(get_tree(), _anchor))
