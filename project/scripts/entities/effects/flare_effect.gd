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
##   - Trail: its way as one tube of smoke (SmokeTube), which burns for the first fraction of a second (the flame tail), then
##     grows, drifts with the wind, rises and fades.
## When the entity is removed (the flare burnt out) BaseEntityManager calls release(): the flare
## goes out and the trail stays until its smoke has faded.

const CORE_SHADER := preload("res://scripts/entities/effects/flare_core.gdshader")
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
@export var smoke_lifetime := 12.0
@export var smoke_start_size := 0.8
@export var smoke_end_size := 12.0
@export_range(0.0, 1.0) var smoke_opacity := 0.6
@export var smoke_color := Color(0.8, 0.8, 0.82)
## Seconds the smoke glows as flame before it turns to smoke.
@export var heat_time := 0.3
## Luminance of the flame tail (cd/m2), and the brightness range it is shown with.
@export var fire_luminance := 2.0e6
@export var fire_brightness_range := Vector2(3.0, 16.0)
## Rise of the hot smoke (m/s), added to the Atmosphere's wind.
@export var smoke_rise := 0.6

var _atmosphere: Atmosphere

var _entity: SenEntity
var _georeference: CesiumGeoreference
var _core: MeshInstance3D
var _light: OmniLight3D
var _trail: SmokeTube
var _born := -1.0
var _released := false
var _out_since := -1.0 # clock time the flare went out
var _phase := Vector3.ZERO
var _rng: RandomNumberGenerator # the same flare on every computer


func _init() -> void:
	process_priority = IrisOrder.ON_ENTITIES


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
	_core.layers = IrisFx.EFFECT_LAYERS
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

	_entity = _find_entity()
	_rng = IrisFx.random(_entity.sen_object.id if _entity != null and _entity.sen_object != null else randi())
	_phase = Vector3(_rng.randf(), _rng.randf(), _rng.randf()) * TAU
	_georeference = IrisFx.find_georeference(self)
	_atmosphere = IrisNodes.atmosphere(get_tree())

	_trail = SmokeTube.new()
	_trail.name = "Trail"
	_trail.piece = 4.0
	_trail.max_puffs = 512
	_trail.lifetime = smoke_lifetime
	_trail.start_size = smoke_start_size
	_trail.end_size = smoke_end_size
	_trail.opacity = smoke_opacity
	_trail.color = smoke_color
	_trail.heat_time = heat_time
	_trail.fire_luminance = fire_luminance
	_trail.fire_brightness_range = fire_brightness_range
	_trail.rise = smoke_rise
	_trail.emitting = false
	add_child(_trail)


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

	_trail.emitting = burning and _entity != null and _entity.has_spatial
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


func _exposure() -> float:
	if is_instance_valid(_atmosphere):
		return _atmosphere.exposure
	return FALLBACK_EXPOSURE


func _find_entity() -> SenEntity:
	var node := get_parent()
	while node != null and not node is SenEntity:
		node = node.get_parent()
	return node as SenEntity
