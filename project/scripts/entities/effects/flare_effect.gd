class_name FlareEffect
extends Node3D
## Visual of an RPR Expendables entity: a burning decoy flare with a fire and smoke trail.
##
## Used as BaseEntityManager.class_scenes["rpr.Expendables"] (flare.tscn). Made of:
##   - Core: an additive sprite (flare_core.gdshader), white-hot with a glow and a halo, kept a
##     few pixels wide when far away.
##   - Light: a flickering OmniLight3D with inverse-square falloff. Its energy is the flare's
##     luminous intensity times the Atmosphere's exposure, so a flare lights the smoke, the
##     aircraft and the ground at night and barely matters at noon.
##   - Trail: puffs left in the air along the path (flare_smoke.gdshader, one MultiMesh). Their
##     birth positions are kept in ECEF relative to an anchor, so they stay put while the
##     floating origin follows the camera; the first fraction of a second they burn (the flame
##     tail), then turn to smoke that grows, drifts with the wind, rises and fades.
## When the entity is removed (the flare burnt out) BaseEntityManager calls release(): the flare
## goes out and the trail stays until its smoke has faded.

const CORE_SHADER := preload("res://scripts/entities/effects/flare_core.gdshader")
const SMOKE_SHADER := preload("res://scripts/entities/effects/flare_smoke.gdshader")
## Exposure (display units per lux) without an Atmosphere in the scene: about noon.
const FALLBACK_EXPOSURE := 0.85 / 100000.0

@export_group("Flare")
## Luminous intensity (cd): drives the light on the surroundings.
@export var luminous_intensity := 20000.0
## Cap on the light's energy (display units): the exposure follows the sky, not the flares, so
## at night a physical flare (and a salvo of them) would wash the scene out.
@export var max_light_energy := 1500.0
## Luminance of the burning core (cd/m2) and the brightness range it is shown with.
@export var core_luminance := 3.0e7
@export var core_brightness_range := Vector2(14.0, 40.0)
## Luminance of the halo of light scattered around the flare (cd/m2), and its maximum.
@export var halo_luminance := 3.0e3
@export var max_halo := 2.5
@export var core_radius := 0.6
## Smallest core radius on screen (pixels).
@export var core_min_pixels := 3.0
@export var light_color := Color(1.0, 0.8, 0.55)
## Seconds after appearing the flare burns out (0 = until the entity is removed).
@export var burn_time := 0.0
## Brightness variation (0..1).
@export_range(0.0, 1.0) var flicker := 0.25

@export_group("Trail")
## A puff every `puff_spacing` metres travelled, at least `min_puff_rate` per second.
@export var puff_spacing := 1.8
@export var min_puff_rate := 15.0
@export var max_puffs := 1024
@export var smoke_lifetime := 12.0
@export var smoke_start_size := 0.8
@export var smoke_end_size := 12.0
@export_range(0.0, 1.0) var smoke_opacity := 0.6
@export var smoke_color := Color(0.8, 0.8, 0.82)
## Seconds a puff glows as flame before it turns to smoke.
@export var heat_time := 0.3
## Luminance of the flame tail (cd/m2), and the brightness range it is shown with.
@export var fire_luminance := 2.0e6
@export var fire_brightness_range := Vector2(3.0, 16.0)
## Rise of the hot smoke (m/s), added to the Atmosphere's wind.
@export var smoke_rise := 0.6

static var _atmosphere: Atmosphere

var _entity: SenEntity
var _georeference: CesiumGeoreference
var _core: MeshInstance3D
var _light: OmniLight3D
var _trail: MultiMeshInstance3D
var _multimesh: MultiMesh
var _next_puff := 0
var _anchor := PackedFloat64Array() # ECEF the puff positions are relative to
var _last := PackedFloat64Array() # ECEF of the last puff
var _last_time := 0.0
var _born := -1.0
var _released := false
var _out_since := -1.0 # clock time the flare went out
var _phase := Vector3.ZERO
var _rng: RandomNumberGenerator # the same flare on every computer


func _init() -> void:
	process_priority = 61 # after BaseEntityManager has placed the entity (GeoViews, 50, or itself at 60)


func _ready() -> void:
	_core = MeshInstance3D.new()
	_core.name = "Core"
	var quad := QuadMesh.new()
	var core_material := ShaderMaterial.new()
	core_material.shader = CORE_SHADER
	core_material.set_shader_parameter("core_radius", core_radius)
	core_material.set_shader_parameter("min_pixels", core_min_pixels)
	IrisFx.cloud_mask(core_material)
	quad.material = core_material
	_core.mesh = quad
	_core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_core.custom_aabb = AABB(Vector3.ONE * -50.0, Vector3.ONE * 100.0)
	add_child(_core)

	_light = OmniLight3D.new()
	_light.name = "Light"
	_light.light_color = light_color
	_light.omni_attenuation = 2.0 # inverse square: energy is the intensity
	_light.shadow_enabled = false
	_light.light_specular = 0.4
	add_child(_light)

	_multimesh = MultiMesh.new()
	_multimesh.transform_format = MultiMesh.TRANSFORM_3D
	_multimesh.use_custom_data = true
	_multimesh.mesh = _smoke_mesh()
	_multimesh.instance_count = max_puffs
	for i in max_puffs:
		_multimesh.set_instance_custom_data(i, Color(-1.0e6, 0.0, 0.0, 0.0)) # long dead
	_trail = MultiMeshInstance3D.new()
	_trail.name = "Trail"
	_trail.multimesh = _multimesh
	_trail.top_level = true
	_trail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_trail.custom_aabb = AABB(Vector3.ONE * -20000.0, Vector3.ONE * 40000.0)
	_trail.visible = false
	add_child(_trail)

	_entity = _find_entity()
	_rng = IrisFx.random(_entity.sen_object.id if _entity != null and _entity.sen_object != null else randi())
	_phase = Vector3(_rng.randf(), _rng.randf(), _rng.randf()) * TAU
	_georeference = _find_georeference()
	_find_atmosphere(get_tree())


## The entity is gone: the flare goes out, the trail stays (re-parented under `keeper`) until
## its smoke has faded, then this node frees itself.
func release(keeper: Node) -> void:
	if _released:
		return
	_released = true
	_entity = null
	if _out_since < 0.0:
		_out_since = now()
	if keeper != null and keeper.is_inside_tree():
		reparent(keeper, true)


## Seconds on the clock puff birth times are measured on.
static func now() -> float:
	return IrisFx.now()


func _process(_delta: float) -> void:
	if _georeference == null:
		return
	var t := now()
	var burning := _update_burning(t)
	var exposure := _exposure()

	# Core and light
	var f := 1.0 + flicker * (0.5 * sin(t * 31.0 + _phase.x) + 0.3 * sin(t * 17.3 + _phase.y)
			+ 0.2 * sin(t * 53.0 + _phase.z))
	var level := _level(t) * f
	_core.visible = level > 0.0
	_light.visible = level > 0.0
	if level > 0.0:
		var core_brightness := clampf(core_luminance * exposure, core_brightness_range.x, core_brightness_range.y)
		_core.set_instance_shader_parameter(&"brightness", core_brightness * level)
		_core.set_instance_shader_parameter(&"halo", minf(halo_luminance * exposure, max_halo) * level)
		var energy := minf(luminous_intensity * exposure, max_light_energy) * level
		_light.light_energy = energy
		# Range where the light falls to ~0.002 display units
		_light.omni_range = clampf(sqrt(energy / 0.002), 5.0, 4000.0)

	# Trail
	if burning and _entity != null and _entity.has_spatial:
		_spawn_puffs(_entity.ecef, t)
	if _anchor.is_empty():
		return
	var to_engine := _georeference.get_tx_ecef_to_engine().basis
	var offset := Vector3(_anchor[0] - _georeference.get_ecef_x(), _anchor[1] - _georeference.get_ecef_y(),
			_anchor[2] - _georeference.get_ecef_z())
	_trail.global_transform = Transform3D(to_engine, to_engine * offset)
	_trail.visible = true
	_trail.set_instance_shader_parameter(&"now", t)
	_trail.set_instance_shader_parameter(&"drift", _drift(to_engine))
	_trail.set_instance_shader_parameter(&"fire_brightness",
			clampf(fire_luminance * exposure, fire_brightness_range.x, fire_brightness_range.y))

	if _out_since >= 0.0 and t - _out_since > smoke_lifetime + 0.5 and _released:
		queue_free()


## False once the flare has burnt out (burn_time) or been released.
func _update_burning(t: float) -> bool:
	if _born < 0.0 and _entity != null and _entity.has_spatial:
		_born = t
	if _out_since < 0.0 and burn_time > 0.0 and _born >= 0.0 and t - _born > burn_time:
		_out_since = t
	return _out_since < 0.0


## 0..1 brightness: a quick ignition, then a short fade when it goes out.
func _level(t: float) -> float:
	if _born < 0.0:
		return 0.0
	var level := smoothstep(0.0, 0.12, t - _born)
	if _out_since >= 0.0:
		level *= 1.0 - smoothstep(0.0, 0.35, t - _out_since)
	return level


func _spawn_puffs(ecef: PackedFloat64Array, t: float) -> void:
	if _anchor.is_empty():
		_anchor = ecef.duplicate()
		_last = ecef.duplicate()
		_last_time = t
		_add_puff(Vector3.ZERO, t)
		return
	var step := Vector3(ecef[0] - _last[0], ecef[1] - _last[1], ecef[2] - _last[2])
	var distance := step.length()
	var elapsed := t - _last_time
	if distance > 2000.0:
		# A jump (late update, restarted recording): no trail across it, and a new anchor so
		# the puff offsets stay small
		_anchor = ecef.duplicate()
		_last = ecef.duplicate()
		_last_time = t
		for i in max_puffs:
			_multimesh.set_instance_custom_data(i, Color(-1.0e6, 0.0, 0.0, 0.0))
		return
	var count := floori(distance / puff_spacing)
	if count == 0 and elapsed * min_puff_rate >= 1.0:
		count = 1
	if count == 0:
		return
	count = mini(count, max_puffs / 4)
	var start := Vector3(_last[0] - _anchor[0], _last[1] - _anchor[1], _last[2] - _anchor[2])
	for i in range(1, count + 1):
		var k := float(i) / float(count)
		_add_puff(start + step * k, _last_time + elapsed * k)
	_last = ecef.duplicate()
	_last_time = t


func _add_puff(position_from_anchor: Vector3, birth: float) -> void:
	_multimesh.set_instance_transform(_next_puff, Transform3D(Basis.IDENTITY, position_from_anchor))
	_multimesh.set_instance_custom_data(_next_puff, Color(birth, _rng.randf(), 0.0, 0.0))
	_next_puff = (_next_puff + 1) % max_puffs


## Wind (from the Atmosphere's weather) plus the rise of the smoke, in the engine frame.
func _drift(to_engine: Basis) -> Vector3:
	var lla := GeoViewCamera.ecef_to_lla(_anchor[0], _anchor[1], _anchor[2])
	var lat := deg_to_rad(lla[0])
	var lon := deg_to_rad(lla[1])
	var up := (to_engine * Vector3(cos(lat) * cos(lon), cos(lat) * sin(lon), sin(lat))).normalized()
	var drift := up * smoke_rise
	if is_instance_valid(_atmosphere) and _atmosphere.wind_speed > 0.0:
		var east := (to_engine * Vector3(-sin(lon), cos(lon), 0.0)).normalized()
		var north := (to_engine * Vector3(-sin(lat) * cos(lon), -sin(lat) * sin(lon), cos(lat))).normalized()
		var from := deg_to_rad(_atmosphere.wind_direction)
		drift -= (east * sin(from) + north * cos(from)) * _atmosphere.wind_speed
	return drift


func _exposure() -> float:
	if is_instance_valid(_atmosphere):
		return _atmosphere.exposure
	return FALLBACK_EXPOSURE


func _smoke_mesh() -> QuadMesh:
	var quad := QuadMesh.new()
	var material := ShaderMaterial.new()
	material.shader = SMOKE_SHADER
	material.set_shader_parameter("lifetime", smoke_lifetime)
	material.set_shader_parameter("start_size", smoke_start_size)
	material.set_shader_parameter("end_size", smoke_end_size)
	material.set_shader_parameter("heat_time", heat_time)
	material.set_shader_parameter("smoke_color", smoke_color)
	material.set_shader_parameter("opacity", smoke_opacity)
	IrisFx.cloud_mask(material)
	quad.material = material
	return quad


func _find_entity() -> SenEntity:
	var node := get_parent()
	while node != null and not node is SenEntity:
		node = node.get_parent()
	return node as SenEntity


func _find_georeference() -> CesiumGeoreference:
	var node := get_parent()
	while node != null:
		if node is BaseEntityManager and node.georeference != null:
			return node.georeference
		node = node.get_parent()
	var found := get_tree().root.find_children("*", "CesiumGeoreference", true, false)
	return found[0] if not found.is_empty() else null


static func _find_atmosphere(tree: SceneTree) -> void:
	if is_instance_valid(_atmosphere) or tree == null:
		return
	_atmosphere = null
	for node in tree.root.find_children("*", "Node", true, false):
		if node is Atmosphere:
			_atmosphere = node
			return
