class_name CameraGlass
extends Node
## The glass between the eye and the world: the front lens of a camera, or the windscreen of a cockpit. Rain falls on it and
## runs down, or is driven off by the airflow; wipers sweep it; ice grows in from its edges; dirt shines against the sun.
##
## - By itself it is as wet as the rain at the camera makes it, and dries afterwards. `wetness` can be fixed instead.
## - Drops fall down the glass while it stands still. From about 15 m/s the air pushes them, from 40 m/s it drives them
##   away from where it meets the glass, and tears the large ones off. Above 100 m/s little stays.
## - A lens turns with its camera. A windscreen belongs to what carries the camera (the axes of its anchor): the look turns
##   behind it, and several screens (IrisChannels) show parts of one glass.
## - The main image and the channels have the glass that is set here, or the one that the host gives (`host_glass`). Other views
##   (show_on) have water of their own. Infrared cameras have no glass: their compositor does not know this effect.
## - Everything that moves is a function of the time and of two ways that the water has come (`run_down`, `blown`), which a main
##   computer sends to its channels: all of them show the same drops.

const Effect := preload("camera_glass_effect.gd")

enum Kind { NONE, LENS, WINDSCREEN }
enum Wipers { OFF, INTERMITTENT, SLOW, FAST, AUTOMATIC }

## Seconds from one sweep to the next, and of a sweep to and fro.
const ROUNDS := {Wipers.INTERMITTENT: [5.0, 1.3], Wipers.SLOW: [1.35, 1.35], Wipers.FAST: [0.85, 0.85]}
## How fast water runs down a glass (m/s) in light and in heavy rain, and the most that the air drives it.
const RUNS := Vector2(0.03, 0.10)
const MOST_DRIVEN := 1.6
## The ways of the water begin again after so many metres: a shader's numbers have 7 digits.
const ROLLOVER := 200.0
## A glass dries in this time (s), without wind and at 30 m/s.
const DRIES := Vector2(90.0, 12.0)

@export var atmosphere: Atmosphere
@export var georeference: Node3D
## The camera of the main image.
@export var camera: Camera3D
@export var enabled := true
## What stands before the main image: nothing, the lens of a camera, or a windscreen.
@export var kind := Kind.LENS

@export_group("Water")
## Water on the glass: 0 dry, 1 all it can hold. Follows the rain while `automatic` is on.
@export_range(0.0, 1.0) var wetness := 0.0
## The rain at the camera wets the glass; off: `wetness` stays as it is set.
@export var automatic := true
## Speed of the air at the glass (m/s); below 0: that of the camera, against the wind.
@export_range(-1.0, 300.0, 0.1, "suffix:m/s") var fixed_airspeed := -1.0

@export_group("Wipers")
## Of a windscreen. Automatic: as fast as the rain needs.
@export var wipers := Wipers.AUTOMATIC

@export_group("Ice and dirt")
## Ice that has grown in from the edges: 1 covers the glass.
@export_range(0.0, 1.0) var ice := 0.0
## Dust, specks and streaks.
@export_range(0.0, 1.0) var dirt := 0.0

## Seconds on a clock that several computers share, set every frame before this node's _process. NAN: a clock of its own.
var shared_time := NAN
## How far water has run down the glass, and how far the air has driven it (m); the speed of that air (m/s).
var run_down := 0.0
var blown := 0.0
var airspeed := 0.0
## What a host says about the glass of the main image: any of kind, wipers, ice, dirt; {}: the settings above.
var host_glass := {}

## What a view has of its own: the settings above, and its water.
class Glass:
	var kind := Kind.LENS
	var wipers := Wipers.AUTOMATIC
	var ice := 0.0
	var dirt := 0.0
	var wetness := 0.0
	var run_down := 0.0
	var blown := 0.0
	var camera: Camera3D
	var body: Node3D # what a windscreen is fixed to
	var last := Vector3.INF # Earth-centred place of the camera (relative to `last_origin`)
	var last_origin := PackedFloat64Array()
	var airspeed := 0.0

var _time := 0.0
var _started := false
var _main := Glass.new()
var _views := {} # Viewport -> Glass: views with water of their own
var _parts := {} # Viewport -> what a windscreen is fixed to: parts of the main image
var _main_camera: Camera3D # of the view that is the main image, if a view is
var _effect: CameraGlassEffect
var _compositor: Compositor


func _ready() -> void:
	add_to_group(&"camera_glass")
	process_priority = 112 # after the cameras (50) and the Atmosphere (110), before EyeAdaptation (115), whose meter comes last
	if atmosphere == null:
		atmosphere = get_tree().get_first_node_in_group(&"atmosphere") as Atmosphere
	if RenderingServer.get_rendering_device() != null:
		_effect = Effect.new()


func _exit_tree() -> void:
	_leave_compositor()


func _leave_compositor() -> void:
	if _compositor != null and _effect != null:
		var effects := _compositor.compositor_effects
		effects.erase(_effect)
		_compositor.compositor_effects = effects
	_compositor = null


func _join_compositor() -> void:
	var wanted: Compositor = atmosphere.world_environment.compositor if atmosphere != null and atmosphere.world_environment != null else null
	if wanted == _compositor and (wanted == null or _effect in wanted.compositor_effects):
		return
	_leave_compositor()
	if wanted != null:
		# Before the meter of EyeAdaptation, which stays last by itself
		var effects := wanted.compositor_effects
		effects.append(_effect)
		wanted.compositor_effects = effects
	_compositor = wanted


## Puts a glass before a view. `settings`: kind, wipers, ice, dirt, as the host gives them; what is missing is as set on
## this node. `body`: what a windscreen is fixed to.
func show_on(viewport: Viewport, view_camera: Camera3D, settings: Dictionary, body: Node3D) -> void:
	_parts.erase(viewport)
	if not _views.has(viewport):
		_views[viewport] = Glass.new()
		(_views[viewport] as Glass).wetness = wetness
	var glass: Glass = _views[viewport]
	glass.camera = view_camera
	glass.body = body
	_set_up(glass, settings)


## The view is the main image, or one of the screens that it is shown on (IrisChannels): one glass for all of them.
## `view_camera`: the camera whose way counts, where it is the main image itself.
func show_main_on(viewport: Viewport, view_camera: Camera3D, body: Node3D) -> void:
	_views.erase(viewport)
	_parts[viewport] = body
	if view_camera != null:
		_main_camera = view_camera


## The view is gone, or does not draw.
func leave(viewport: Viewport, view_camera: Camera3D) -> void:
	_views.erase(viewport)
	_parts.erase(viewport)
	if _main_camera == view_camera:
		_main_camera = null
		host_glass = {}


func _set_up(glass: Glass, settings: Dictionary) -> void:
	glass.kind = settings.get("kind", kind)
	glass.wipers = settings.get("wipers", wipers)
	glass.ice = settings.get("ice", ice)
	glass.dirt = settings.get("dirt", dirt)


func _process(delta: float) -> void:
	if not is_nan(shared_time):
		delta = clampf(shared_time - _time, 0.0, 1.0)
		_time = shared_time
	else:
		_time += delta
	var own := camera if camera != null and is_instance_valid(camera) else get_viewport().get_camera_3d()
	_main.camera = _main_camera if is_instance_valid(_main_camera) else own
	_set_up(_main, host_glass)
	_main.wetness = wetness
	_main.run_down = run_down
	_main.blown = blown
	_main.airspeed = airspeed
	_advance(_main, delta)
	wetness = _main.wetness
	run_down = _main.run_down
	blown = _main.blown
	airspeed = _main.airspeed
	for viewport: Variant in _views.keys():
		if is_instance_valid(viewport):
			_advance(_views[viewport], delta)
		else:
			_views.erase(viewport)
	_started = true
	if _effect != null:
		_join_compositor()
		_publish(own)


## What a camera is fastened to: the anchor of a GeoViewCamera.
static func body_of(of: Camera3D) -> Node3D:
	return of.get(&"anchor") as Node3D if of != null and &"anchor" in of else null


## What falls where the engine's origin is.
func _falls() -> Dictionary:
	if atmosphere == null:
		return {"type": Precipitation.Type.NONE, "intensity": 0.0, "wind_speed": 0.0, "wind_direction": 0.0}
	if georeference == null:
		return atmosphere.precipitation_at(0.0, 0.0, 0.0)
	var lla := GeoViewCamera.ecef_to_lla(georeference.get(&"ecefX"), georeference.get(&"ecefY"), georeference.get(&"ecefZ"))
	return atmosphere.precipitation_at(lla[0], lla[1], lla[2])


## The water and the airflow of a glass after `delta` seconds.
func _advance(glass: Glass, delta: float) -> void:
	var falls := _falls()
	var rain := 0.0
	if falls.type != Precipitation.Type.NONE:
		# Snow melts on the glass and hail bounces off it: less water
		rain = float(falls.intensity) * {Precipitation.Type.RAIN: 1.0, Precipitation.Type.HAIL: 0.5, Precipitation.Type.SNOW: 0.35}[falls.type]
	glass.airspeed = fixed_airspeed if fixed_airspeed >= 0.0 else _speed_of(glass, falls, delta)
	if automatic:
		# Whoever drives into the rain gets more of it
		var wanted := clampf(pow(rain, 0.6) * (1.0 + glass.airspeed / 60.0), 0.0, 1.0)
		if not _started and rain > 0.0:
			glass.wetness = wanted
		elif wanted > glass.wetness:
			glass.wetness = wanted + (glass.wetness - wanted) * exp(-delta * (0.12 + rain * 0.5))
		else:
			glass.wetness = move_toward(glass.wetness, wanted, delta / lerpf(DRIES.x, DRIES.y, clampf(glass.airspeed / 30.0, 0.0, 1.0)))
	glass.run_down = fposmod(glass.run_down + delta * lerpf(RUNS.x, RUNS.y, glass.wetness), ROLLOVER)
	glass.blown = fposmod(glass.blown + delta * minf(glass.airspeed * 0.012, MOST_DRIVEN), ROLLOVER)


## Speed of the air at the camera: its own way over the Earth, against the wind.
func _speed_of(glass: Glass, falls: Dictionary, delta: float) -> float:
	if glass.camera == null or not is_instance_valid(glass.camera) or not glass.camera.is_inside_tree() or delta <= 0.0:
		return glass.airspeed
	var origin := PackedFloat64Array([0.0, 0.0, 0.0])
	var turn := Basis.IDENTITY
	if georeference != null:
		origin = PackedFloat64Array([georeference.get(&"ecefX"), georeference.get(&"ecefY"), georeference.get(&"ecefZ")])
		turn = georeference.get_tx_ecef_to_engine().basis.orthonormalized()
	var at := turn.inverse() * glass.camera.global_position
	var before := glass.last
	var from := glass.last_origin
	glass.last = at
	glass.last_origin = origin
	if not before.is_finite():
		return 0.0
	var way := Vector3(origin[0] - from[0], origin[1] - from[1], origin[2] - from[2]) + at - before
	var velocity := turn * way / delta
	if velocity.length() > 1500.0: # a jump to somewhere else
		return glass.airspeed
	var to := deg_to_rad(falls.wind_direction)
	velocity -= Vector3(-sin(to), 0.0, cos(to)) * float(falls.wind_speed)
	# Only what blows on the glass counts, not from behind
	var speed := maxf(velocity.dot(-glass.camera.global_basis.z), 0.0)
	return glass.airspeed + (speed - glass.airspeed) * (1.0 - exp(-delta * 1.5))


## How fast the wipers go: the mode itself, or for AUTOMATIC the one that the water needs.
static func wipers_for(mode: Wipers, wet: float) -> Wipers:
	if mode != Wipers.AUTOMATIC:
		return mode
	return Wipers.OFF if wet < 0.05 else Wipers.INTERMITTENT if wet < 0.35 else Wipers.SLOW if wet < 0.75 else Wipers.FAST


## The shader's numbers for a glass at a time: water, phases, wipers, dirt.
static func values_of(glass: Glass, time: float) -> PackedFloat32Array:
	var wet := glass.wetness
	var driven := smoothstep(15.0, 40.0, glass.airspeed)
	var torn := 1.0 - 0.75 * smoothstep(60.0, 140.0, glass.airspeed)
	var windscreen := glass.kind == Kind.WINDSCREEN
	var round: Array = [1.0, 0.0]
	var mode := wipers_for(glass.wipers, wet)
	if windscreen and ROUNDS.has(mode):
		round = ROUNDS[mode]
	return PackedFloat32Array([
		wet * torn, smoothstep(0.15, 0.7, wet) * lerpf(1.0, torn, 0.5), driven, smoothstep(0.55, 1.0, wet) * (0.8 if windscreen else 0.35),
		glass.run_down, glass.blown, fposmod(time, 3600.0), lerpf(6.0, 0.9, sqrt(wet)),
		round[0], round[1], fposmod(time, round[0]), 1.0 if windscreen else 0.0,
		glass.dirt, glass.ice, 0.0 if windscreen else 1.0, 0.0011 if windscreen else 0.00035,
	])


static func _is_clear(glass: Glass) -> bool:
	return glass.kind == Kind.NONE or (glass.kind == Kind.LENS and maxf(glass.wetness, maxf(glass.ice, glass.dirt)) <= 0.002)


## `own`: the scene's camera, which draws the main image where no view does.
func _publish(own: Camera3D) -> void:
	var out := {}
	if enabled:
		if not _is_clear(_main):
			var values := values_of(_main, _time)
			var windscreen := _main.kind == Kind.WINDSCREEN
			if own != null:
				_add(out, own.get_viewport(), values, body_of(own) if windscreen else null)
			for viewport: Variant in _parts.keys():
				if is_instance_valid(viewport):
					_add(out, viewport, values, _parts[viewport] if windscreen else null)
				else:
					_parts.erase(viewport)
		for viewport: Viewport in _views:
			var glass: Glass = _views[viewport]
			if not _is_clear(glass):
				_add(out, viewport, values_of(glass, _time), glass.body if glass.kind == Kind.WINDSCREEN else null)
	_effect.enabled = not out.is_empty()
	_effect.glasses = out
	if atmosphere != null and atmosphere.celestial_lights != null:
		var lights := atmosphere.celestial_lights
		_effect.sun_direction = lights.sun_direction
		var sun: DirectionalLight3D = lights.sun_light
		_effect.sun_light = sun.light_energy * smoothstep(-0.02, 0.05, lights.sun_direction.y) if sun != null and sun.visible else 0.0


static func _add(out: Dictionary, viewport: Viewport, values: PackedFloat32Array, body: Variant) -> void:
	var axes: Variant = null
	if body != null and is_instance_valid(body):
		axes = (body as Node3D).global_basis.orthonormalized()
	out[RenderingServer.viewport_get_render_target(viewport.get_viewport_rid())] = {"values": values, "body": axes}
