class_name DetonationEffect
extends Node3D
## A munition detonation at an ECEF point: flash, fireball, sparks, smoke and, on the ground, a ring of dust (or a
## column of spray on water). Spawned by BaseEntityManager for each MunitionDetonation event (or spawn_detonation())
## and freed when its smoke has faded.
##
## `size` is the fireball radius in metres (2: a cannon shell or a small rocket, 6: an air-to-air missile, 12: a
## 500 lb bomb, 25: a 2000 lb bomb); everything scales with it. `kind`:
##   AIR     air burst (proximity fuse, air hit): fireball, sparks and a dark puff of smoke that hangs in the air
##   GROUND  ground impact: fireball, debris and dirt thrown up, a ring of dust, a rising column of smoke
##   WATER   water impact: a white column of spray and mist, a small flash
## Placed relative to the floating origin every frame (top level), particles written once (explosion.gdshader).

enum Kind { AIR, GROUND, WATER }

const PUFF_SHADER := preload("res://scripts/entities/effects/explosion.gdshader")
const FLASH_SHADER := preload("res://scripts/entities/effects/flare_core.gdshader")

## ECEF of the detonation (set before adding to the tree).
var ecef := PackedFloat64Array([0.0, 0.0, 0.0])
var size := 6.0
var kind := Kind.AIR
## Luminous intensity of the flash per square metre of fireball cross-section (cd), and the cap on the light.
var flash_intensity := 4.0e5
var max_light_energy := 6000.0
## Luminance of the fireball (cd/m2) and its brightness range on screen.
var fire_luminance := 4.0e6
var fire_brightness_range := Vector2(1.0, 2.2)

var _georeference: CesiumGeoreference
var _born := 0.0
var _groups: Array[MultiMeshInstance3D] = []
var _flash: MeshInstance3D
var _light: OmniLight3D
var _lifetime := 0.0
var _up := Vector3.UP # ECEF
var _wind := Vector3.ZERO # ECEF
var _rng: RandomNumberGenerator # from the place: the same explosion on every computer


func _init() -> void:
	process_priority = IrisOrder.TRAILS
	top_level = true


func _ready() -> void:
	_georeference = IrisFx.find_georeference(self)
	_born = IrisFx.now()
	_rng = IrisFx.random(ecef)
	_up = IrisFx.up_ecef(ecef)
	_wind = IrisFx.wind_ecef(get_tree(), ecef)
	var s := maxf(size, 0.3)
	match kind:
		Kind.AIR:
			_fireball(s, 26, 0.0)
			_sparks(s, 40, 0.0)
			_smoke(s, 16, Color(0.12, 0.115, 0.11), 2.0, 0.6, 18.0)
		Kind.GROUND:
			_fireball(s, 30, 1.0)
			_sparks(s, 36, 0.6)
			_debris(s, 30)
			_dust_ring(s, 22)
			_smoke(s, 18, Color(0.16, 0.15, 0.14), 6.0, 0.4, 30.0)
		Kind.WATER:
			_spray(s, 40)
			_mist(s, 18)
	_flash_and_light(s if kind != Kind.WATER else s * 0.4)
	_process(0.0)


## Seconds since the detonation.
func age() -> float:
	return IrisFx.now() - _born


func _process(_delta: float) -> void:
	if _georeference == null:
		return
	var t := IrisFx.now()
	var a := t - _born
	var to_engine := _georeference.get_tx_ecef_to_engine().basis
	global_transform = Transform3D(to_engine, IrisFx.ecef_to_engine(_georeference, ecef))
	var exposure := IrisFx.exposure(get_tree())
	var fire := clampf(fire_luminance * exposure, fire_brightness_range.x, fire_brightness_range.y)
	var up := to_engine * _up
	var wind := to_engine * _wind
	for group in _groups:
		group.set_instance_shader_parameter(&"now", t)
		group.set_instance_shader_parameter(&"up", up)
		group.set_instance_shader_parameter(&"wind", wind)
		group.set_instance_shader_parameter(&"fire_brightness", fire)
	# Flash: a blinding instant, then the glow of the fireball for a moment
	var flash := exp(-a / 0.04) + 0.2 * exp(-a / 0.15)
	var glow := exp(-a / 0.6) # the fireball's light on the surroundings
	if _flash != null:
		_flash.visible = flash > 0.01
		_flash.set_instance_shader_parameter(&"brightness", fire * 2.0 * flash)
		_flash.set_instance_shader_parameter(&"halo", minf(1.5, 2.0e4 * exposure) * flash)
	if _light != null:
		var level := maxf(flash, glow * 0.4)
		_light.visible = level > 0.01
		var energy := minf(flash_intensity * size * size * exposure, max_light_energy) * level
		_light.light_energy = energy
		_light.omni_range = clampf(sqrt(energy / 0.002), 10.0, 8000.0)
	if a > _lifetime + 0.5:
		queue_free()


# ------------------------------------------------------------------------------------------- groups

func _flash_and_light(s: float) -> void:
	var quad := QuadMesh.new()
	var m := ShaderMaterial.new()
	m.shader = FLASH_SHADER
	m.set_shader_parameter("core_radius", s * 0.35)
	m.set_shader_parameter("min_pixels", 3.0)
	m.set_shader_parameter("extent", 5.0)
	IrisFx.cloud_mask(m)
	quad.material = m
	_flash = MeshInstance3D.new()
	_flash.name = "Flash"
	_flash.mesh = quad
	_flash.layers = IrisFx.EFFECT_LAYERS
	_flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_flash.custom_aabb = AABB(Vector3.ONE * -200.0, Vector3.ONE * 400.0)
	add_child(_flash)
	_light = OmniLight3D.new()
	_light.name = "Light"
	_light.light_color = Color(1.0, 0.7, 0.4)
	_light.omni_attenuation = 2.0
	_light.shadow_enabled = false
	_light.light_cull_mask = ~IrisFx.EFFECT_LAYERS
	add_child(_light)


## Hot gas: fast out, braked by the air, glowing white-orange then dark grey. `upward`: on the ground the blast is
## thrown up (a hemisphere leaning up, rising faster) instead of a sphere.
func _fireball(s: float, n: int, upward: float) -> void:
	var g := _group("Fireball", n, {
		"lifetime": 3.5, "start_size": s * 1.0, "end_size": s * 2.8, "drag": 3.0, "rise": 2.0 + s * (0.2 + 0.6 * upward),
		"heat_time": 0.6, "smoke_color": Color(0.13, 0.12, 0.11), "opacity": 1.0, "growth": 0.12,
		"fire_color": Color(1.0, 0.36, 0.05), "white_hot": Color(1.0, 0.75, 0.4)})
	for i in n:
		var d := _random_dir()
		if upward > 0.0:
			d = (d + _up * (absf(d.dot(_up)) + upward)).normalized()
		_particle(g, i, d * s * 0.15 + _up * s * 0.3 * upward, d * s * _rng.randf_range(2.0, 5.0) * (1.0 + 0.5 * upward),
				_rng.randf() * 0.08, _rng.randf_range(0.7, 1.3))
	_lifetime = maxf(_lifetime, 3.5)


## Glowing fragments: streaks flying out, falling.
func _sparks(s: float, n: int, upward: float) -> void:
	var g := _group("Sparks", n, {
		"lifetime": 1.8, "start_size": 0.8 + s * 0.08, "end_size": 0.5 + s * 0.05, "drag": 0.9, "gravity": 9.8,
		"heat_time": 1.2, "opacity": 1.0, "stretch": 1.0, "glow_only": true, "growth": 0.01,
		"fire_color": Color(1.0, 0.55, 0.15)})
	for i in n:
		var d := (_random_dir() + _up * upward).normalized()
		_particle(g, i, Vector3.ZERO, d * _rng.randf_range(25.0, 60.0) * sqrt(s / 6.0 + 0.3), _rng.randf() * 0.05,
				_rng.randf_range(0.6, 1.4))
	_lifetime = maxf(_lifetime, 1.8)


## Dark clods and dirt thrown up and falling back (ground impacts).
func _debris(s: float, n: int) -> void:
	var g := _group("Debris", n, {
		"lifetime": 3.5, "start_size": s * 0.25, "end_size": s * 0.5, "drag": 0.4, "gravity": 9.8,
		"heat_time": 0.05, "smoke_color": Color(0.22, 0.18, 0.13), "opacity": 1.0, "growth": 0.02, "ir_look": Vector3(1.0, 1.0, 40.0)})
	for i in n:
		var d := (_random_dir() * 0.6 + _up).normalized()
		_particle(g, i, Vector3.ZERO, d * _rng.randf_range(10.0, 30.0) * sqrt(s / 6.0 + 0.2), 0.0, _rng.randf_range(0.5, 1.5))
	_lifetime = maxf(_lifetime, 3.5)


## Dust pushed out along the ground by the blast, lingering.
func _dust_ring(s: float, n: int) -> void:
	var g := _group("Dust", n, {
		"lifetime": 14.0, "start_size": s * 1.0, "end_size": s * 4.0, "drag": 1.6, "rise": 0.6,
		"heat_time": 0.01, "smoke_color": Color(0.55, 0.47, 0.37), "opacity": 0.3, "growth": 0.3, "ir_look": Vector3(0.55, 0.65, 10.0)})
	var east := _up.cross(Vector3(0, 0, 1)).normalized()
	if east.length() < 0.1:
		east = Vector3(1, 0, 0)
	var north := _up.cross(east)
	for i in n:
		var a := TAU * (float(i) + _rng.randf() * 0.5) / float(n)
		var d := east * cos(a) + north * sin(a)
		_particle(g, i, d * s * 0.3 + _up * s * 0.2, d * s * _rng.randf_range(3.0, 5.0) + _up * _rng.randf(), _rng.randf() * 0.15,
				_rng.randf_range(0.8, 1.2))
	_lifetime = maxf(_lifetime, 14.0)


## The smoke the fireball leaves: rising and spreading, carried by the wind.
func _smoke(s: float, n: int, color: Color, rise: float, spread: float, lifetime: float, infrared := Vector3(0.12, 0.3, 120.0)) -> void:
	var g := _group("Smoke", n, {
		"lifetime": lifetime, "start_size": s * 1.6, "end_size": s * 7.0, "drag": 1.5, "rise": rise,
		"heat_time": 0.01, "smoke_color": color, "opacity": 0.6, "growth": 0.5, "ir_look": infrared})
	for i in n:
		_particle(g, i, _random_dir() * s * spread, _random_dir() * s * 0.8 + _up * _rng.randf() * s * 0.3,
				0.4 + _rng.randf() * 1.2, _rng.randf_range(0.7, 1.3))
	_lifetime = maxf(_lifetime, lifetime)


## A column of water thrown up, falling back.
func _spray(s: float, n: int) -> void:
	var g := _group("Spray", n, {
		"lifetime": 4.5, "start_size": s * 0.8, "end_size": s * 2.6, "drag": 0.5, "gravity": 9.8,
		"heat_time": 0.01, "smoke_color": Color(0.92, 0.94, 0.96), "opacity": 0.85, "growth": 0.2, "ir_look": Vector3(0.9, 1.0, -1.0)})
	for i in n:
		var d := (_random_dir() * 0.25 + _up).normalized()
		_particle(g, i, _random_dir() * s * 0.2, d * _rng.randf_range(15.0, 35.0) * sqrt(s / 6.0 + 0.3), _rng.randf() * 0.1,
				_rng.randf_range(0.7, 1.3))
	_lifetime = maxf(_lifetime, 4.5)


func _mist(s: float, n: int) -> void:
	_smoke(s, n, Color(0.9, 0.92, 0.94), 0.5, 0.8, 10.0, Vector3(0.8, 0.9, -1.0))


func _group(group_name: String, n: int, params: Dictionary) -> MultiMesh:
	var m := ShaderMaterial.new()
	m.shader = PUFF_SHADER
	for key in params:
		m.set_shader_parameter(key, params[key])
	IrisFx.cloud_mask(m)
	var quad := QuadMesh.new()
	quad.material = m
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = quad
	mm.instance_count = n
	var node := MultiMeshInstance3D.new()
	node.name = group_name
	node.multimesh = mm
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.layers = IrisFx.EFFECT_LAYERS
	node.custom_aabb = AABB(Vector3.ONE * -2000.0, Vector3.ONE * 4000.0)
	add_child(node)
	_groups.append(node)
	return mm


## One particle: start offset and velocity in ECEF axes, birth delay (s), size scale.
func _particle(mm: MultiMesh, i: int, offset: Vector3, velocity: Vector3, delay: float, scale: float) -> void:
	if velocity.length() < 1e-3:
		velocity = _up * 1e-3
	mm.set_instance_transform(i, Transform3D(Basis(velocity, Vector3(0, 1, 0), Vector3(0, 0, 1)), offset))
	mm.set_instance_custom_data(i, Color(_born + delay, _rng.randf(), scale, 0.0))


func _random_dir() -> Vector3:
	var z := _rng.randf_range(-1.0, 1.0)
	var a := _rng.randf() * TAU
	var r := sqrt(1.0 - z * z)
	return Vector3(r * cos(a), r * sin(a), z)


## Fireball radius (m) and kind for a MunitionDetonation: from the result code when it says the size or the
## surface, else from the munition type (DIS kind 2: category 1 guided, 2 ballistic; small calibres by subcategory)
## and where it went off. `scale` multiplies the size.
static func classify(result_code: int, munition_type: Dictionary, height_above_ground := INF,
		scale := 1.0) -> Dictionary:
	var size := 6.0
	var category := int(munition_type.get("category", 0))
	var kind_ := int(munition_type.get("entityKind", 0))
	if kind_ == 2:
		match category:
			1: size = 6.0 # guided: missiles, guided bombs
			2: size = 10.0 # ballistic: bombs, shells
			3: size = 2.0 # fixed: mines...
	var where := Kind.AIR
	# Result codes that say the size (small, medium, large) and the surface
	const SIZED := {7: [2.0, -1], 8: [6.0, -1], 9: [14.0, -1], 10: [1.5, -1],
		11: [2.0, Kind.GROUND], 12: [6.0, Kind.GROUND], 13: [14.0, Kind.GROUND],
		14: [2.0, Kind.WATER], 15: [6.0, Kind.WATER], 16: [14.0, Kind.WATER],
		18: [3.0, Kind.GROUND], 19: [7.0, Kind.GROUND], 20: [14.0, Kind.GROUND]}
	if SIZED.has(result_code):
		size = SIZED[result_code][0]
		if SIZED[result_code][1] >= 0:
			where = SIZED[result_code][1]
	elif result_code in [3, 4, 22]: # ground impact / proximate, environment object
		where = Kind.GROUND
	elif result_code == 24: # water impact
		where = Kind.WATER
	elif result_code == 1: # entity impact
		where = Kind.GROUND if height_above_ground < 20.0 else Kind.AIR
	if where == Kind.AIR and height_above_ground < 8.0 and not result_code in [17, 25]:
		where = Kind.GROUND
	return {"size": size * scale, "kind": where}
