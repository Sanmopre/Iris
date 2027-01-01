class_name ExhaustEffect
extends Node3D
## The flame of a jet engine on afterburner, or of a rocket motor, out of a nozzle along the node's -Z.
##
## Made of a flame cone (afterburner.gdshader: shock diamonds, orange tip, flicker), a glow sprite at the nozzle
## (flare_core.gdshader, kept a few pixels wide far away, so a fighter on afterburner reads as a bright point at
## night) and an orange light on the aircraft and the ground. `on` switches it; the flame lights up and dies down
## over `ramp_time`. Brightness follows the Atmosphere's exposure (vivid at night, softer at noon), like the flares.

const FLAME_SHADER := preload("res://scripts/entities/effects/afterburner.gdshader")
const GLOW_SHADER := preload("res://scripts/entities/effects/flare_core.gdshader")

## Nozzle radius and flame length, metres.
var radius := 0.45:
	set(value):
		radius = value
		_shape()
var length := 6.0:
	set(value):
		length = value
		_shape()
## Rocket motor look: no shock diamonds, a whiter, longer core.
var rocket := false
## Burning (the flame ramps to it).
var on := false:
	set(value):
		on = value
		if value:
			set_process(true)
var ramp_time := 0.25
## Luminance of the flame (cd/m2) and the brightness range it is shown with.
var luminance := 3.0e5
var brightness_range := Vector2(5.0, 16.0)
## Luminous intensity of the light on the surroundings (cd) and the cap on its energy.
var luminous_intensity := 60000.0
var max_light_energy := 400.0
var light_color := Color(1.0, 0.6, 0.3)

var _level := 0.0
var _flame: MeshInstance3D
var _glow: MeshInstance3D
var _light: OmniLight3D
## Phase of the flicker (0 .. 100), set before the effect enters the tree.
var flicker_seed := randf() * 100.0


func _init() -> void:
	process_priority = IrisOrder.TRAILS


func _ready() -> void:
	var cone := CylinderMesh.new()
	cone.top_radius = 1.0
	cone.bottom_radius = 0.25
	cone.height = 1.0
	cone.radial_segments = 20
	cone.rings = 12
	cone.cap_top = false
	cone.cap_bottom = false
	var flame_material := ShaderMaterial.new()
	flame_material.shader = FLAME_SHADER
	if rocket:
		flame_material.set_shader_parameter("diamond_strength", 0.0)
		flame_material.set_shader_parameter("core_color", Color(1.0, 0.95, 0.85))
		flame_material.set_shader_parameter("flame_color", Color(1.0, 0.7, 0.35))
	IrisFx.cloud_mask(flame_material)
	cone.material = flame_material
	_flame = MeshInstance3D.new()
	_flame.name = "Flame"
	_flame.mesh = cone
	_flame.layers = IrisFx.EFFECT_LAYERS
	_flame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_flame.set_instance_shader_parameter(&"seed", flicker_seed)
	add_child(_flame)

	var quad := QuadMesh.new()
	var glow_material := ShaderMaterial.new()
	glow_material.shader = GLOW_SHADER
	glow_material.set_shader_parameter("min_pixels", 1.5)
	glow_material.set_shader_parameter("extent", 8.0)
	glow_material.set_shader_parameter("glow_color", Color(1.0, 0.55, 0.25))
	IrisFx.cloud_mask(glow_material)
	quad.material = glow_material
	_glow = MeshInstance3D.new()
	_glow.name = "Glow"
	_glow.mesh = quad
	_glow.layers = IrisFx.EFFECT_LAYERS
	_glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_glow.custom_aabb = AABB(Vector3.ONE * -50.0, Vector3.ONE * 100.0)
	add_child(_glow)

	_light = OmniLight3D.new()
	_light.name = "Light"
	_light.light_color = light_color
	_light.omni_attenuation = 2.0
	_light.shadow_enabled = false
	_light.light_specular = 0.3
	_light.light_cull_mask = ~IrisFx.EFFECT_LAYERS
	add_child(_light)
	_shape()
	_apply(0.0)


## How lit the flame is now (0..1).
func get_level() -> float:
	return _level


func _process(delta: float) -> void:
	var target := 1.0 if on else 0.0
	if _level != target:
		_level = move_toward(_level, target, delta / maxf(ramp_time, 0.01))
	_apply(_level)
	if _level == 0.0 and not on:
		set_process(false) # until it is lit again


func _apply(level: float) -> void:
	if _flame == null:
		return
	var shown := level > 0.001 and is_visible_in_tree()
	_flame.visible = shown
	_glow.visible = shown
	_light.visible = shown
	if not shown:
		return
	var exposure := IrisFx.exposure(get_tree())
	var flicker := 0.9 + 0.1 * sin(fmod(IrisTime.now(), IrisTime.ROLLOVER) * 47.0 + flicker_seed)
	var brightness := clampf(luminance * exposure, brightness_range.x, brightness_range.y)
	_flame.set_instance_shader_parameter(&"brightness", brightness)
	_flame.set_instance_shader_parameter(&"level", level)
	_flame.set_instance_shader_parameter(&"clock", IrisTime.shader_time())
	_glow.set_instance_shader_parameter(&"brightness", brightness * 2.0 * level * flicker)
	_glow.set_instance_shader_parameter(&"halo", minf(luminance * 0.01 * exposure, 1.5) * level)
	var energy := minf(luminous_intensity * exposure, max_light_energy) * level * flicker
	_light.light_energy = energy
	_light.omni_range = clampf(sqrt(energy / 0.002), 3.0, 1500.0)


## Cone from the nozzle (z = 0) back along -Z to the tip (z = -length), `radius` wide at the nozzle.
func _shape() -> void:
	if _flame == null:
		return
	# The cylinder's +Y (top, the nozzle end) onto +Z, scaled, then moved so the top is at the origin
	var basis := Basis(Vector3.RIGHT, PI / 2.0) * Basis.from_scale(Vector3(radius, length, radius))
	_flame.transform = Transform3D(basis, Vector3(0.0, 0.0, -length * 0.5))
	_flame.custom_aabb = AABB(Vector3(-1.5, -0.6, -1.5), Vector3(3.0, 1.2, 3.0))
	var glow_material := (_glow.mesh as QuadMesh).material as ShaderMaterial
	glow_material.set_shader_parameter("core_radius", radius * 0.9)
	(glow_material.next_pass as ShaderMaterial).set_shader_parameter("core_radius", radius * 0.9)
	_light.position = Vector3(0.0, 0.0, -minf(length * 0.3, 3.0))
