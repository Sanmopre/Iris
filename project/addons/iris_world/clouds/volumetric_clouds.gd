class_name VolumetricClouds
extends Node
## Volumetric cloud layer around the globe, lit by the Atmosphere (sun, moon, sky) and
## hazed like the terrain. Add it next to the Atmosphere node; it puts a
## VolumetricCloudsEffect (and its composite half) on the same WorldEnvironment compositor, after
## the aerial perspective.
##
## The cloud shape and march follow SunshineClouds2 (MIT, see LICENSE_SunshineClouds2.txt);
## the layer is a spherical shell and the noise lives in Earth-fixed space (ECEF), so the
## clouds stay in place while the floating origin moves and drift with the wind in
## simulated time (CelestialClock).
##
## Layers: the Layer settings below are the main layer (cloud_type: cumulus by default); extra_layers add up to
## two more volumetric layers (CloudLayer) and a sheet of ice (cirrus, cirrocumulus or cirrostratus). Layers should not
## overlap in height. Places with a weather of their own (Atmosphere.areas) bring up to three layers each, and veils: the
## curtain of rain or snow below them, haze and fog. Those of the nearest areas are drawn. Each layer samples the noise at its own offset, so layers do not repeat each other.
##
## A cumulonimbus (CloudLayer.Type) is one storm in the middle of its area, or in the scene's own layers a storm here and
## there; storms_near() tells where they are, flashes lights them from within (Lightning). The air over towns, the mist in
## the valleys and scene-wide rain are veils too. The clouds are also drawn all around the camera into a small panorama
## (cloud_map) for the sky that lights and is mirrored in everything, and once more for the shade they throw into the air far
## away (SunShade).
##
## Two types belong to places: lens clouds stand still in the lee of the mountains around the camera, and sea fog lies over the
## sea and reaches a little over the coast. Where those are comes from two small maps (IrisRelief).

@export var atmosphere: Atmosphere
@export var georeference: CesiumGeoreference
@export var clock: CelestialClock

@export_group("Layer")
## Type of the main layer (CloudLayer.Type: cumulus, stratocumulus, stratus, cumulonimbus; cirrus draws it as a sheet at the floor).
@export var cloud_type := CloudLayer.Type.CUMULUS
## Height above the ellipsoid of the cloud base and top (m).
@export var cloud_floor := 1500.0
@export var cloud_ceiling := 6000.0
## Cloud coverage (SunshineClouds2's scale: ~0.7 scattered, ~0.85 broken, 1 overcast).
@export_range(0.0, 1.0) var coverage := 0.82
## Multiplier of the cloud density.
@export_range(0.0, 4.0) var density := 1.0
## Extinction coefficient of the densest cloud (1/m): ~0.02-0.1 for cumulus.
@export var extinction := 0.04
## Exponent on the density (higher = softer edges, crisper cores).
@export_range(0.25, 3.0) var sharpness := 1.0
## Wind at the clouds (m/s) towards east (x) and north (y), in simulated time.
@export var wind := Vector2(8.0, 2.0)

@export_group("More layers")
## Layers above or below the main one: up to MAX_LAYERS volumetric layers in all and one cirrus sheet.
@export var extra_layers: Array[CloudLayer] = []
## Opacity of the densest part of a cirrus sheet.
@export_range(0.0, 1.0) var cirrus_opacity := 0.55
## Size of the cirrus streaks (m).
@export var cirrus_scale := 40000.0

@export_group("Shape")
## Sizes of the noise tiles (m), after SunshineClouds2's defaults scaled to a 4.5 km layer.
@export var extra_large_scale := 320000.0
@export var large_scale := 60000.0
@export var medium_scale := 12000.0
@export var small_scale := 3500.0
@export_range(0.0, 3.0) var detail_power := 1.075

@export_group("Lighting")
## Forward-scattering of the phase function (silver lining).
@export_range(0.0, 0.95) var anisotropy := 0.6
## Dark edges facing the light ("powder" effect): 0 off, 1 full.
@export_range(0.0, 1.0) var powder := 0.5
## Strength of the sky's ambient light on the clouds.
@export_range(0.0, 4.0) var ambient_strength := 1.0
## Length of the shadow rays towards the sun and moon (m) and their sample count.
@export var shadow_ray_length := 4000.0
@export_range(2, 32) var shadow_steps := 6

@export_group("Light in ice and rain")
## Strength of the rings around the sun and the moon in cirrus, and of the rainbow in sunlit rain (1 = as on a good day).
@export_range(0.0, 3.0) var halo := 1.0
@export_range(0.0, 3.0) var rainbow := 1.0

@export_group("Shadows")
## Cloud shadows on the ground, entities and fog (darkens the sunlit part of each surface; 0 = off, 1 = full).
@export_range(0.0, 1.0) var shadow_strength := 0.9
## Side of the square around the camera the shadows cover (m), and the shadow map's resolution (texels).
@export var shadow_extent := 40000.0
@export_range(128, 2048) var shadow_map_size := 512
## The same for the shade in the distance (sunbeams, dark land under far clouds; 0 = none). Drawn every few frames.
@export var far_shadow_extent := 160000.0

@export_group("Quality")
## Cloud buffer resolution: 1 full, 2 half, 4 quarter.
@export_range(1, 4) var resolution_divider := 2
@export var min_step := 120.0
@export var max_step := 400.0
@export var max_steps := 160
## Width (texels) of the picture of the clouds for reflections and the light of the surroundings (0 = the plain sky), and
## in how many frames it is drawn anew.
@export_range(0, 1024) var reflection_size := 384
@export_range(1, 24) var reflection_frames := 8
## Clouds further than this (m) are not drawn.
@export var max_distance := 150000.0
## Step growth with distance: step *= 1 + distance / step_growth_distance.
@export var step_growth_distance := 20000.0
## Temporal accumulation (0 = off, 0.9 = smooth but slower to react).
@export_range(0.0, 0.95) var accumulation := 0.8

## Volumetric layers of the scene drawn at most (the main layer included), and of an area.
const MAX_LAYERS := 3
## Types that belong to places (mountains, the sea): they come on top of those layers.
const PLACED := [CloudLayer.Type.LENTICULAR, CloudLayer.Type.SEA_FOG]
## Layers and veils drawn at most, with those of the areas, and areas that push the scene's clouds aside (as in PARAMS).
const MAX_DRAWN := 14
const MAX_HOLES := 4
## Type of a veil in the shaders (after CloudLayer.Type).
const VEIL := 16
const VALLEY := 17
## Extinction of the densest cloud of each type (1/m), for extra layers (the main layer uses `extinction`).
const TYPE_EXTINCTION := [0.04, 0.03, 0.02, 0.0, 0.06, 0.011, 0.0015, 0.016, 0.022, 0.0, 0.0]
## Noise scales of each type relative to the Shape settings: large, medium, small, coverage map.
const TYPE_SCALES := [Vector4(1.0, 1.0, 1.0, 1.0), Vector4(0.45, 0.6, 0.8, 0.6), Vector4(1.5, 1.0, 1.0, 0.8),
		Vector4(1.0, 1.0, 1.0, 1.0), Vector4(0.24, 0.7, 0.6, 1.0), Vector4(1.0, 1.0, 1.0, 0.25), Vector4(1.0, 1.0, 1.0, 0.4),
		Vector4.ONE, Vector4.ONE, Vector4.ONE, Vector4.ONE]
## Size (m) of the puffs of an altocumulus and from one row to the next, and of the grains of a cirrocumulus.
const ALTOCUMULUS_PUFF := 420.0
const ALTOCUMULUS_ROWS := 1150.0
const CIRROCUMULUS_GRAIN := 150.0
## Lens clouds drawn at most, how far from the camera (m), and from one crest of the wave behind a mountain to the next (m).
const MAX_LENSES := 6
const LENS_REACH := 90000.0
const LENS_WAVE := 9000.0
## How far fog from the sea reaches over the coast (m), more or less by place.
const SEA_FOG_REACH := 2500.0
## Distance (m) between the storms of a cumulonimbus layer without an area, and the squares after which they repeat.
const STORM_DISTANCE := 48000.0
const STORM_SQUARES := 64
## Half size (m) from which an area has several storms instead of one in its middle.
const MANY_STORMS := 25000.0
## Radius of a storm's tower in its area, and how far its anvil reaches (as storm_at and MARCH have them).
const STORM_RADIUS := 0.7
const STORM_REACH := 3.2

## Floats of the parameters after the four camera matrices (CloudParams in cloud_shaders.gd).
const LAYER_OFFSET := 44
const LAYER_FLOATS := 32
const HOLES_OFFSET := LAYER_OFFSET + MAX_DRAWN * LAYER_FLOATS
const COAST_OFFSET := HOLES_OFFSET + MAX_HOLES * 8
const FLASHES_OFFSET := COAST_OFFSET + 8
const MAX_FLASHES := 4
const TAIL_FLOATS := FLASHES_OFFSET + MAX_FLASHES * 4

const CloudShaders := preload("cloud_shaders.gd")

## Lightning in the clouds now: where (engine, m) and its luminous intensity (cd). Set by whoever makes it (Lightning).
var flashes: Array[Vector4] = []
## Mountains and coasts, for lens clouds and fog over the sea. Read when the first of them is asked for.
var relief := IrisRelief.new()

var _effect: VolumetricCloudsEffect
var _composite_effect: VolumetricCloudsEffect
var _noise := {}            # name -> Texture
var _noise_ready := false
var _anchor_ecef := PackedFloat64Array()
var _anchor_east := Vector3.ZERO  # ECEF unit vectors at the anchor
var _anchor_north := Vector3.ZERO
var _start_jd := 0.0
var _east_north := Vector2.ZERO # travel of the pattern since then, as drawn
# Cloud shadow map (render thread resources)
var _rd: RenderingDevice
var _shadow_maps := {} # near and far: name -> {map, size, params}
var _shadow_map := RID() # the near one
var _far_centre_ecef := PackedFloat64Array()
var _shadow_shader := RID()
var _shadow_pipeline := RID()
var _shadow_repeat := RID()
var _shadow_clamp := RID()
var _shadow_failed := false
var _shadow_frame := 0
var _shadow_reading := false
var _sun_share_known := false
var _sun_here := -1.0 # the clouds' transmittance of the sunlight at the camera, as last read
var _shadow_centre_ecef := PackedFloat64Array()  # where the shadow map's square is (ECEF), moved in whole texels


func _ready() -> void:
	process_priority = 120 # after Atmosphere (110): uses its exposure and light directions
	if atmosphere == null:
		atmosphere = get_tree().get_first_node_in_group(&"atmosphere") as Atmosphere
	if clock == null:
		clock = get_tree().get_first_node_in_group(&"celestial_clock") as CelestialClock
	if georeference == null and atmosphere != null and atmosphere.celestial_lights != null:
		georeference = atmosphere.celestial_lights.georeference
	if atmosphere == null or georeference == null:
		push_warning("VolumetricClouds: needs an Atmosphere and a CesiumGeoreference, clouds disabled")
		return
	if RenderingServer.get_rendering_device() == null:
		return
	_build_noise()
	_install_effect.call_deferred()


func _exit_tree() -> void:
	if _rd != null:
		RenderingServer.call_on_render_thread(_free_shadow_resources)
	if atmosphere != null:
		atmosphere.set_cloud_map(null, 0.0)
		var shade := atmosphere.get_sun_shade()
		if is_instance_valid(shade):
			shade.cloud_near = RID()
			shade.cloud_far = RID()
	if atmosphere != null:
		atmosphere.cloud_sun_share = 1.0
		atmosphere.cloud_sun_nearness = 0.0
	if _effect != null:
		_effect.active = false
		if atmosphere != null and atmosphere.world_environment != null and atmosphere.world_environment.compositor != null:
			var compositor := atmosphere.world_environment.compositor
			var effects := compositor.compositor_effects
			effects.erase(_effect)
			effects.erase(_composite_effect)
			compositor.compositor_effects = effects


## Discards the temporal history (call after a camera jump).
func reset_history() -> void:
	if _effect != null:
		_effect.reset_history = true


## Where and when the clouds' pattern starts: ECEF of its anchor and the Julian date. Two scenes with the same start, clock
## and settings show the same clouds. Empty until the first frame with a sky.
func get_pattern_start() -> PackedFloat64Array:
	return _anchor_ecef + PackedFloat64Array([_start_jd]) if not _anchor_ecef.is_empty() else PackedFloat64Array()


func set_pattern_start(start: PackedFloat64Array) -> void:
	if start.size() != 4 or start == get_pattern_start():
		return
	_set_anchor(start.slice(0, 3))
	_start_jd = start[3]
	reset_history()


func _install_effect() -> void:
	var environment := atmosphere.world_environment
	if environment == null:
		return
	if environment.compositor == null:
		environment.compositor = Compositor.new()
	_effect = VolumetricCloudsEffect.new()
	var effects := environment.compositor.compositor_effects
	# Right after the aerial perspective: the scene behind is hazed, the clouds haze themselves
	var index := effects.find(atmosphere.get_aerial_perspective_effect())
	effects.insert(index + 1 if index >= 0 else effects.size(), _effect)
	_composite_effect = _effect.make_composite()
	effects.insert(effects.find(_effect) + 1, _composite_effect)
	environment.compositor.compositor_effects = effects


# --- Noise -------------------------------------------------------------------------------

func _build_noise() -> void:
	_noise[&"large"] = IrisNoise.cloud_volume(&"cloud_large")
	_noise[&"medium"] = IrisNoise.cloud_volume(&"cloud_medium")
	_noise[&"small"] = IrisNoise.cloud_volume(&"cloud_small")
	_noise[&"xl"] = IrisNoise.cloud_coverage()
	# Height profile (0 = cloud base, 1 = top): r large-shape weight, g small-noise weight,
	# b coverage-map weight. SunshineClouds2's HeightGradient.tres.
	var gradient := Gradient.new()
	gradient.interpolation_mode = Gradient.GRADIENT_INTERPOLATE_CUBIC
	gradient.offsets = PackedFloat32Array([0.0, 0.0707071, 0.179293, 0.560472, 0.876033, 1.0])
	gradient.colors = PackedColorArray([Color(0, 0.278431, 1, 0), Color(1, 0.847059, 1, 0.478431),
			Color(0.93, 1, 1, 0.917647), Color(0.866667, 1, 0.894118, 1), Color(0.8, 0.898039, 0.560784, 1),
			Color(0, 0.92549, 0.345098, 1)])
	var height := GradientTexture1D.new()
	height.gradient = gradient
	height.use_hdr = true
	_noise[&"height"] = height


## RenderingDevice RID of a texture, or an invalid RID while it is not there yet.
static func _rd_texture(texture: Texture) -> RID:
	if texture == null or not texture.get_rid().is_valid():
		return RID()
	return RenderingServer.texture_get_rd_texture(texture.get_rid())


# --- Per frame --------------------------------------------------------------------------

func _process(delta: float) -> void:
	if _effect == null or not atmosphere.is_active():
		return
	var gpu := atmosphere.get_gpu_resources()
	if gpu.is_empty():
		return
	if not _noise_ready:
		var rids := {}
		for key in _noise:
			var rid := _rd_texture(_noise[key])
			if not rid.is_valid():
				return
			rids[key] = rid
		_effect.noise_large = rids[&"large"]
		_effect.noise_medium = rids[&"medium"]
		_effect.noise_small = rids[&"small"]
		_effect.noise_xl = rids[&"xl"]
		_effect.height_gradient = rids[&"height"]
		_noise_ready = true
	_effect.atmosphere_params = gpu[&"params"]
	_effect.lut_sampler = gpu[&"sampler"]
	_effect.transmittance_lut = gpu[&"transmittance"]
	_effect.multiscattering_lut = gpu[&"multiscattering"]
	_effect.sky_view_lut = gpu[&"sky_view"]
	_effect.sky_view_moon_lut = gpu[&"sky_view_moon"]
	_effect.sun_shade = atmosphere.get_sun_shade()

	# Georeference origin in ECEF (double precision) and the engine -> ECEF rotation
	var origin := PackedFloat64Array([georeference.get_ecef_x(), georeference.get_ecef_y(), georeference.get_ecef_z()])
	var ecef_to_engine: Basis = georeference.get_ecef_to_engine_basis()
	var engine_to_ecef := ecef_to_engine.transposed()
	if _anchor_ecef.is_empty():
		_set_anchor(origin)
		_start_jd = clock.get_julian_date() if clock != null else 0.0
	var seconds := (clock.get_julian_date() - _start_jd) * 86400.0 if clock != null else Time.get_ticks_msec() * 0.001
	var wind_ecef := _anchor_east * wind.x + _anchor_north * wind.y
	# Noise space position of the engine origin: ECEF minus the wind's travel, wrapped per tile
	var shifted := PackedFloat64Array([
		origin[0] - wind_ecef.x * seconds, origin[1] - wind_ecef.y * seconds, origin[2] - wind_ecef.z * seconds])
	var from_anchor := Vector3(shifted[0] - _anchor_ecef[0], shifted[1] - _anchor_ecef[1], shifted[2] - _anchor_ecef[2])

	var east_north := Vector2(from_anchor.dot(_anchor_east), from_anchor.dot(_anchor_north))
	var layers := active_layers()
	var cirrus: Dictionary = {}
	var volumes: Array[Dictionary] = []
	var placed: Array[Dictionary] = []
	for l in layers:
		if CloudLayer.is_sheet(l.type):
			if cirrus.is_empty():
				cirrus = l
		elif l.type in PLACED:
			placed.append(l)
		elif volumes.size() < MAX_LAYERS:
			volumes.append(l)
	volumes.append_array(placed.slice(0, PLACED.size()))
	volumes.append_array(_scene_veils())
	var holes := _add_areas(volumes)
	volumes = _with_lenses(volumes, ecef_to_engine)

	var tail := PackedFloat32Array()
	tail.resize(TAIL_FLOATS)
	_put(tail, 0, ecef_to_engine * _anchor_east, float(cirrus.get("type", 0)))
	_put(tail, 4, ecef_to_engine * _anchor_north, roundf(cirrus_scale * 10.0 / CIRROCUMULUS_GRAIN))
	_effect.coast_map = _put_coast(tail) if volumes.any(func(l): return l.type == CloudLayer.Type.SEA_FOG) else RID()
	var radius := atmosphere.bottom_radius_km * 1000.0
	_put(tail, 8, Vector3(radius, georeference.altitude, float(volumes.size())), 1.0 / maxf(step_growth_distance, 1.0))
	_put(tail, 12, Vector3(min_step, max_step, float(max_steps)), max_distance)
	_put(tail, 16, Vector3(shadow_ray_length, float(shadow_steps), anisotropy), powder)
	var lights := atmosphere.celestial_lights
	_put(tail, 20, lights.sun_direction, 0.0) # w: frame index, set by the effect
	_put(tail, 24, lights.moon_direction, atmosphere.moon_illuminance_ratio)
	var glow := atmosphere.ground_glow_luminance / atmosphere.sun_illuminance_lux
	_put(tail, 28, Vector3(atmosphere.get_luminance_scale(), 0.0, glow), ambient_strength)
	# 32..35: sizes, set by the effect
	if not cirrus.is_empty():
		var s := cirrus_scale
		_put(tail, 36, Vector3(cirrus.base, cirrus.coverage, cirrus_opacity * minf(cirrus.density, 1.0)), s)
		_put(tail, 40, Vector3(fposmod(east_north.x + 31337.0, s * 10.0), fposmod(east_north.y + 7331.0, s * 10.0), 0.0), 0.0)
	tail[42] = float(holes.size())
	tail[43] = halo
	for i in mini(flashes.size(), MAX_FLASHES):
		_put(tail, FLASHES_OFFSET + i * 4, Vector3(flashes[i].x, flashes[i].y, flashes[i].z), flashes[i].w / atmosphere.sun_illuminance_lux)
	for i in holes.size():
		_put_area(tail, HOLES_OFFSET + i * 8, holes[i])
	for i in volumes.size():
		var l: Dictionary = volumes[i]
		if l.has("area"):
			_put_area(tail, LAYER_OFFSET + i * LAYER_FLOATS + 24, l.area, l.get("share", 1.0))
		if l.has("lens"):
			_put_lens(tail, LAYER_OFFSET + i * LAYER_FLOATS, l)
			continue
		if l.type >= VEIL:
			var veil_at := LAYER_OFFSET + i * LAYER_FLOATS
			_put(tail, veil_at, Vector3(l.base, maxf(l.top, l.base + 10.0), 1.0), 1.0)
			_put(tail, veil_at + 4, Vector3(float(l.type), l.extinction, l.sky), l.uneven)
			var slant: Vector2 = l.get("slant", Vector2.ZERO)
			_put(tail, veil_at + 8, Vector3(slant.x, slant.y, l.get("rainbow", 0.0)), l.get("thin_from", 0.85))
			_put(tail, veil_at + 12, l.get("colour", Vector3.ONE) if l.type == VEIL else Vector3(l.depth, 0.0, 0.0), 0.0)
			_put(tail, veil_at + 20, Vector3(fposmod(east_north.x, SHOWER_SIZE * 100.0), fposmod(east_north.y, SHOWER_SIZE * 100.0), SHOWER_SIZE), 0.0)
			continue
		var scales: Vector4 = TYPE_SCALES[l.type]
		# Each layer samples the noise somewhere else
		var n: float = l.get("pattern", i)
		var shift := PackedFloat64Array([shifted[0] + n * 7919.0, shifted[1] + n * 15485.0, shifted[2] + n * 3571.0])
		var at := LAYER_OFFSET + i * LAYER_FLOATS
		_put(tail, at, Vector3(l.base, maxf(l.top, l.base + 10.0), l.coverage), l.density)
		_put(tail, at + 4, Vector3(float(l.type), l.extinction, l.sharpness), detail_power)
		var sl := large_scale * scales.x
		var sm := medium_scale * scales.y
		var ss := small_scale * scales.z
		var sx := extra_large_scale * scales.w
		_put(tail, at + 8, _wrapped(shift, sl), sl)
		_put(tail, at + 12, _wrapped(shift, sm), sm)
		_put(tail, at + 16, _wrapped(shift, ss), ss)
		# 2D coverage map in the anchor's tangent plane (distortion negligible over a few 100 km)
		_put(tail, at + 20, Vector3(fposmod(east_north.x + n * 52361.0, sx), fposmod(east_north.y + n * 18913.0, sx), sx), 0.0)
		if l.type == CloudLayer.Type.CUMULONIMBUS:
			var span := STORM_DISTANCE * STORM_SQUARES
			_put(tail, at + 20, Vector3(fposmod(east_north.x, span), fposmod(east_north.y, span), STORM_DISTANCE), 0.0)
			var drift := _drift(ecef_to_engine)
			tail[at + 30] = drift.x
			tail[at + 31] = drift.y
		elif l.type == CloudLayer.Type.ALTOCUMULUS:
			# Whole numbers of puffs and rows over the distance after which the pattern repeats; the rows lie across the wind
			var rows := (wind.normalized() if wind.length() > 0.1 else Vector2.RIGHT) * sx / ALTOCUMULUS_ROWS
			_put(tail, at + 16, Vector3(roundf(rows.x), roundf(rows.y), 0.0), 1.0)
			tail[at + 23] = roundf(sx / ALTOCUMULUS_PUFF)
		elif l.type == CloudLayer.Type.SEA_FOG:
			var sea := _sea_level()
			tail[at] = sea - 30.0
			tail[at + 1] = sea + maxf(l.top, 20.0)
			_put(tail, at + 12, Vector3(SEA_FOG_REACH, sea, 0.0), 1.0)
	_east_north = east_north
	_effect.parameter_tail = tail
	_effect.panorama_size = Vector2i(reflection_size, reflection_size / 4)
	_effect.panorama_frames = reflection_frames
	atmosphere.set_cloud_map(_effect.panorama if reflection_size > 0 else null, 1.0)
	_update_shadows(tail, engine_to_ecef, volumes)
	_update_sun_share(delta)
	_effect.engine_to_ecef = engine_to_ecef
	_effect.origin_ecef = origin
	_effect.resolution_divider = resolution_divider
	_effect.accumulation = accumulation
	_effect.active = true


# --- Areas with a weather of their own -----------------------------------------------------

## Size (m) of the pattern of showers in a curtain of rain.
const SHOWER_SIZE := 45000.0


## The veils of the scene itself: rain, mist in the valleys and the air over towns.
func _scene_veils() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	# Around the camera the rain itself is drawn (Precipitation) and the visibility says how far one sees; with neither
	# haze nor fog told, the rain itself closes the view
	var falls := rain_extinction(atmosphere.precipitation, atmosphere.precipitation_intensity)
	if falls > 0.0 and atmosphere.visibility <= 0.0:
		var top := INF
		for l in active_layers():
			if not CloudLayer.is_sheet(l.type) and l.type != CloudLayer.Type.SEA_FOG:
				top = minf(top, l.base + 200.0)
		out.append(_rain_veil(falls, top if top < INF else 2500.0, atmosphere.precipitation, _wind_over_ground()))
	if atmosphere.valley_fog_visibility > 0.0:
		out.append({"type": VALLEY, "base": -500.0, "top": 5000.0, "extinction": 3.912 / atmosphere.valley_fog_visibility,
				"sky": 1.0, "uneven": 0.0, "depth": atmosphere.valley_fog_depth})
	var cam := get_viewport().get_camera_3d()
	var brown := atmosphere.town_haze_extinction()
	if brown > 0.0 and cam != null and atmosphere.celestial_lights != null:
		atmosphere.towns.look_around(atmosphere.celestial_lights.observer_latitude, atmosphere.celestial_lights.observer_longitude)
		for town in atmosphere.towns.near(georeference, cam.global_position, 3):
			out.append({"type": VEIL, "base": town.area.fog_base, "top": town.area.fog_top, "extinction": brown * town.strength,
					"sky": 1.0, "uneven": -1.0, "area": town.area, "thin_from": 0.05, "colour": Vector3(0.78, 0.66, 0.5)})
	return out


## Wind near the ground (m/s) to the east and north.
func _wind_over_ground() -> Vector2:
	var from := deg_to_rad(atmosphere.wind_direction)
	return -Vector2(sin(from), cos(from)) * atmosphere.wind_speed


func _rain_veil(falls: float, top: float, kind: int, towards: Vector2) -> Dictionary:
	var speed := 1.5 if kind == Precipitation.Type.SNOW else 7.5
	return {"type": VEIL, "base": -500.0, "top": top, "extinction": falls, "sky": 0.4, "uneven": 0.85,
			"slant": -(towards / speed).limit_length(2.5),
			"rainbow": rainbow if kind == Precipitation.Type.RAIN else 0.0}


## Where the anvils of storms drift: engine x, z; its length 1 at a usual wind in the clouds.
func _drift(ecef_to_engine: Basis) -> Vector2:
	var w := ecef_to_engine * (_anchor_east * wind.x + _anchor_north * wind.y)
	return Vector2(w.x, w.z).normalized() * clampf(wind.length() / 12.0, 0.25, 1.6)


## Same as storm_hash in cloud_shaders.gd.
static func storm_hash(x: int) -> int:
	x = (x * 747796405 + 2891336453) & 0xffffffff
	x = (((x >> ((x >> 28) + 4)) ^ x) * 277803737) & 0xffffffff
	return (x >> 22) ^ x


## The storms (cumulonimbus) within `reach` metres of the camera's ground point: dictionaries with id (int), position (engine,
## the middle of its tower at its base), radius, base and top (m above the ellipsoid). As drawn in this frame.
func storms_near(reach: float) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if georeference == null or _anchor_ecef.is_empty():
		return out
	var cam := get_viewport().get_camera_3d()
	var here := cam.global_position if cam != null else Vector3.ZERO
	for l in active_layers():
		if l.type == CloudLayer.Type.CUMULONIMBUS:
			_storms_in_squares(l, here, reach, null, 0, out)
	for area in atmosphere.areas:
		if not area.own_clouds:
			continue
		for l in area_layers(area):
			if l.type != CloudLayer.Type.CUMULONIMBUS:
				continue
			var id := hash([snappedf(area.latitude, 0.001), snappedf(area.longitude, 0.001)])
			if minf(area.half_size.x, area.half_size.y) >= MANY_STORMS:
				_storms_in_squares(l, here, reach, area, id, out)
				continue
			var c := area.centre_in_engine(georeference)
			if Vector2(c.x - here.x, c.z - here.z).length() < reach:
				out.append({"id": id, "position": Vector3(c.x, _at_height(c.x, c.z, l.base), c.z), "base": l.base, "top": l.top,
						"radius": STORM_RADIUS * minf(area.half_size.x, area.half_size.y)})
	return out


## Engine height of a height above the ellipsoid over (x, z): the ground curves away.
func _at_height(x: float, z: float, height: float) -> float:
	var r := atmosphere.bottom_radius_km * 1000.0
	return height - georeference.altitude - (x * x + z * z) / (2.0 * r)


func _storms_in_squares(l: Dictionary, here: Vector3, reach: float, area: WeatherArea, id: int, out: Array[Dictionary]) -> void:
	var turn := georeference.get_ecef_to_engine_basis()
	var east := turn * _anchor_east
	var north := turn * _anchor_north
	var span := STORM_DISTANCE * STORM_SQUARES
	var off := Vector2(fposmod(_east_north.x, span), fposmod(_east_north.y, span))
	var at := Vector2(here.dot(east), here.dot(north)) + off
	var n := ceili(reach / STORM_DISTANCE)
	var middle := Vector2i((at / STORM_DISTANCE).floor())
	for y in range(middle.y - n, middle.y + n + 1):
		for x in range(middle.x - n, middle.x + n + 1):
			var h := storm_hash((x & 63) + 64 * (y & 63))
			if (h & 1023) / 1023.0 > l.coverage:
				continue
			var m := (Vector2(x, y) + Vector2(0.5, 0.5) + 0.12 * (Vector2((h >> 10) & 1023, (h >> 20) & 1023) / 511.5 - Vector2.ONE)) * STORM_DISTANCE
			var d := m - at
			if d.length() > reach:
				continue
			var p := Vector3(here.x, 0.0, here.z) + east * d.x + north * d.y
			if area != null:
				var box := area.box_in_engine(georeference)
				if ((Vector2(p.x, p.z) - Vector2(box.x, box.y)) / Vector2(box.z, box.w)).length() > 0.95:
					continue
			out.append({"id": id + storm_hash(x * 73856093 ^ y * 19349663), "position": Vector3(p.x, _at_height(p.x, p.z, l.base), p.z),
					"radius": STORM_DISTANCE * lerpf(0.13, 0.19, (h >> 22) / 1023.0), "base": l.base, "top": l.top})


## Adds the layers and veils of the areas in view, nearest first, as far as there is room. Returns the areas that push the
## scene's clouds aside.
func _add_areas(volumes: Array[Dictionary]) -> Array[WeatherArea]:
	var near: Array[Array] = []
	for area in atmosphere.areas:
		var far := area.centre_in_engine(georeference).length() - maxf(area.half_size.x, area.half_size.y)
		if _has_storm(area):
			far -= maxf(area.half_size.x, area.half_size.y) * (STORM_REACH - 1.0)
		if far < max_distance:
			near.append([far, area])
	near.sort_custom(func(a, b): return a[0] < b[0])
	var holes: Array[WeatherArea] = []
	for pair in near:
		var area: WeatherArea = pair[1]
		var own := area_layers(area)
		if volumes.size() + own.size() > MAX_DRAWN or (area.own_clouds and holes.size() == MAX_HOLES):
			continue
		volumes.append_array(own)
		if area.own_clouds:
			holes.append(area)
	return holes


## The layers and veils of an area, as in active_layers().
func area_layers(area: WeatherArea) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if area.own_clouds:
		for l in area.clouds:
			if l != null and l.coverage > 0.0 and l.density > 0.0 and not CloudLayer.is_sheet(l.type) and out.size() < MAX_LAYERS:
				# Its pattern goes with the place, whichever areas there are
				var pattern := float(absi(hash([snappedf(area.latitude, 0.001), snappedf(area.longitude, 0.001), out.size()])) % 1000)
				out.append({"type": l.type, "base": l.base, "top": l.top, "coverage": l.coverage, "density": l.density,
						"extinction": TYPE_EXTINCTION[l.type], "sharpness": sharpness, "pattern": pattern, "area": area})
	var falls := rain_extinction(area.precipitation, area.precipitation_intensity)
	var towards := _wind_over_ground()
	if area.wind_speed >= 0.0:
		towards = -Vector2(sin(deg_to_rad(area.wind_direction)), cos(deg_to_rad(area.wind_direction))) * area.wind_speed
	var hazy := 3.912 / area.visibility if area.visibility > 0.0 else 0.0
	if maxf(falls, hazy) > 0.0:
		# Below the clouds less of the sky's light arrives
		var veil := {"type": VEIL, "base": -500.0, "top": area.rain_top, "extinction": hazy, "sky": 1.0, "uneven": 0.0,
				"colour": area.haze_colour}
		if falls > hazy * 0.5:
			var top := area.rain_top
			for l in out:
				# The rain hangs from the clouds
				top = maxf(top, l.base + 300.0) if l.type == CloudLayer.Type.CUMULONIMBUS else top
			veil = _rain_veil(maxf(falls, hazy), top, area.precipitation, towards)
		if falls > hazy * 0.5 and _has_storm(area) and minf(area.half_size.x, area.half_size.y) < MANY_STORMS:
			veil["share"] = STORM_RADIUS * 1.2 # under the tower, not under all of the anvil
			veil["extinction"] = veil.extinction * 0.6 # seen from outside its folds show
		veil["area"] = area
		out.append(veil)
	if area.fog_visibility > 0.0 and area.fog_top > area.fog_base:
		out.append({"type": VEIL, "base": area.fog_base, "top": area.fog_top, "extinction": 3.912 / area.fog_visibility,
				"sky": 1.0, "uneven": 0.0, "area": area})
	return out


func _has_storm(area: WeatherArea) -> bool:
	return area.own_clouds and area.clouds.any(func(l): return l != null and l.type == CloudLayer.Type.CUMULONIMBUS)


## Puts the single lenses in the place of each lenticular layer: over the lee of the mountains around, or of an area in its
## middle. They stand still; only the wind turns them.
func _with_lenses(volumes: Array[Dictionary], ecef_to_engine: Basis) -> Array[Dictionary]:
	if not volumes.any(func(l): return l.type == CloudLayer.Type.LENTICULAR):
		return volumes
	var out := volumes.filter(func(l): return l.type != CloudLayer.Type.LENTICULAR)
	var to := _drift(ecef_to_engine).normalized()
	if not to.is_normalized():
		to = Vector2.RIGHT
	for l in volumes:
		if l.type != CloudLayer.Type.LENTICULAR:
			continue
		var found: Array[Dictionary] = []
		if l.has("area"):
			var c: Vector3 = l.area.centre_in_engine(georeference)
			var id := hash([snappedf(l.area.latitude, 0.001), snappedf(l.area.longitude, 0.001)])
			found.append({"at": Vector2(c.x, c.z), "size": minf(l.area.half_size.x, l.area.half_size.y) * 0.8, "id": id, "up": 0.0})
		else:
			found = _lens_places(l, to)
		for place in found:
			if out.size() >= MAX_DRAWN:
				break
			var own: Dictionary = l.duplicate()
			own.erase("area")
			var h := storm_hash(place.id)
			var plates := 1 + (h & 1023) % 3
			var high := minf((l.top - l.base) / 3.0 * plates, place.size * 0.3)
			own.base = l.base + place.up + ((h >> 10) & 255) / 255.0 * (l.top - l.base) * 0.4
			own.top = own.base + high
			own["lens"] = place.at
			own["size"] = Vector2(place.size * lerpf(0.42, 0.62, ((h >> 18) & 255) / 255.0), place.size)
			own["along"] = to
			own["plates"] = float(plates)
			own["number"] = float(h & 255)
			out.append(own)
	return out


## Where the lenses of a layer stand: dictionaries with at (engine x, z), size (m, half its length across the wind), id, up (m).
func _lens_places(l: Dictionary, to: Vector2) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var wanted := roundi(remap(clampf(l.coverage, 0.55, 1.0), 0.55, 1.0, 2.0, MAX_LENSES))
	var cam := get_viewport().get_camera_3d()
	var here := Vector2(cam.global_position.x, cam.global_position.z) if cam != null else Vector2.ZERO
	var ecef := _to_ecef(Vector3(here.x, 0.0, here.y), georeference.get_ecef_to_engine_basis().transposed())
	var lla := GeoViewCamera.ecef_to_lla(ecef[0], ecef[1], ecef[2])
	for peak in relief.peaks_around(lla[0], lla[1]):
		var c := _engine_of(peak.latitude, peak.longitude)
		if c.distance_to(here) > LENS_REACH:
			continue
		var id := hash([snappedf(peak.latitude, 0.01), snappedf(peak.longitude, 0.01)])
		var size := lerpf(4500.0, 9000.0, clampf(peak.over / 1400.0, 0.0, 1.0)) * lerpf(0.8, 1.25, (storm_hash(id) & 255) / 255.0)
		out.append({"at": c + to * LENS_WAVE * 0.35, "size": size, "id": id, "up": 0.0})
		if peak.over > 700.0:
			# The wave goes on behind a high mountain, with a smaller cloud on the next crest
			out.append({"at": c + to * LENS_WAVE * 1.5 + Vector2(-to.y, to.x) * size * 0.3, "size": size * 0.6, "id": id + 1, "up": 300.0})
	return out.slice(0, wanted)


func _engine_of(latitude: float, longitude: float) -> Vector2:
	var lat := deg_to_rad(latitude)
	var lon := deg_to_rad(longitude)
	var n := 6378137.0 / sqrt(1.0 - 0.00669437999014 * sin(lat) * sin(lat))
	var d := Vector3(n * cos(lat) * cos(lon) - georeference.get_ecef_x(), n * cos(lat) * sin(lon) - georeference.get_ecef_y(),
			n * 0.99330562 * sin(lat) - georeference.get_ecef_z())
	var e: Vector3 = georeference.get_ecef_to_engine_basis() * d
	return Vector2(e.x, e.z)


func _put_lens(tail: PackedFloat32Array, at: int, l: Dictionary) -> void:
	_put(tail, at, Vector3(l.base, l.top, l.coverage), l.density)
	_put(tail, at + 4, Vector3(float(l.type), l.extinction, l.sharpness), 1.0)
	_put(tail, at + 12, Vector3(l.size.x, l.size.y, l.plates), l.number)
	var reach: float = maxf(l.size.x, l.size.y) * 1.25
	_put(tail, at + 24, Vector3(l.lens.x, l.lens.y, reach), reach)
	_put(tail, at + 28, Vector3(1.0, 1.0, l.along.x), l.along.y)


## Mean sea level at the camera (m above the ellipsoid).
func _sea_level() -> float:
	return Geoid.height(atmosphere.celestial_lights.observer_latitude, atmosphere.celestial_lights.observer_longitude)


## Where the map of the coasts lies, as cloud_shaders.gd reads it. Returns the map, an invalid RID while there is none.
func _put_coast(tail: PackedFloat32Array) -> RID:
	relief.look_around(atmosphere.celestial_lights.observer_latitude, atmosphere.celestial_lights.observer_longitude)
	if relief.window == null:
		return RID()
	var origin := GeoViewCamera.ecef_to_lla(georeference.get_ecef_x(), georeference.get_ecef_y(), georeference.get_ecef_z())
	var per_metre := relief.window_step / IrisRelief.METRES_PER_DEGREE / IrisRelief.WINDOW
	var lat := clampf(deg_to_rad(origin[0]), -1.45, 1.45)
	var corner := relief.window_corner
	_put(tail, COAST_OFFSET, Vector3(wrapf(origin[1] - corner.y, -180.0, 180.0) * relief.window_step / IrisRelief.WINDOW,
			(corner.x - origin[0]) * relief.window_step / IrisRelief.WINDOW, per_metre / cos(lat)), per_metre)
	_put(tail, COAST_OFFSET + 4, Vector3(relief.window_metres, tan(lat) / 6371000.0, 0.0), 0.0)
	return _rd_texture(relief.window)


## Extinction (1/m) of falling rain, hail or snow, from how much falls: rain after Carbonneau (1.076 R^0.67 dB/km), wet
## snow after Gebhart (3.79 S^0.72 dB/km).
static func rain_extinction(type: int, intensity: float) -> float:
	var mm_h := intensity * GroundWeather.HEAVY_MM_H
	match type:
		Precipitation.Type.RAIN, Precipitation.Type.HAIL: return 1.076 * pow(mm_h, 0.67) / 4343.0
		Precipitation.Type.SNOW: return 3.79 * pow(mm_h, 0.72) / 4343.0
	return 0.0


func _put_area(out: PackedFloat32Array, at: int, area: WeatherArea, share := 1.0) -> void:
	var box := area.box_in_engine(georeference)
	_put(out, at, Vector3(box.x, box.y, box.z * share), box.w * share)
	var border := area.border() if share >= 1.0 else maxf(area.border() * share, 0.6 * share * minf(area.half_size.x, area.half_size.y))
	_put(out, at + 4, Vector3(border, 1.0 if area.is_round else 0.0, 0.0), 0.0)


# --- Cloud shadows ------------------------------------------------------------------------

## Renders the shadow map for this frame (render thread) and hands it to the aerial perspective, which darkens the
## sunlit part of every surface under a cloud.
func _update_shadows(tail: PackedFloat32Array, engine_to_ecef: Basis, volumes: Array[Dictionary]) -> void:
	var ap := atmosphere.get_aerial_perspective_effect()
	var sun := atmosphere.celestial_lights.sun_direction
	if ap == null:
		return
	# What can shade the square around the camera
	var clouds := volumes.filter(func(l): return l.type < VEIL and l.type != CloudLayer.Type.SEA_FOG)
	var shading := clouds.filter(func(l): return not l.has("area") or (l.area.centre_in_engine(georeference).length()
			< maxf(l.area.half_size.x, l.area.half_size.y) * (STORM_REACH if l.type == CloudLayer.Type.CUMULONIMBUS else 1.0)
			+ shadow_extent * 1.5)).filter(func(l): return not l.has("lens") or l.lens.length() < shadow_extent * 1.5)
	_update_far_shadows(tail, engine_to_ecef, clouds)
	var shade := atmosphere.get_sun_shade()
	if shade != null:
		shade.cloud_near_strength = 0.0
	if shadow_strength <= 0.0 or shading.is_empty() or sun.y < 0.02 or _shadow_failed:
		ap.cloud_shadow_strength = 0.0
		atmosphere.cloud_sun_transmittance = 1.0
		_sun_here = 1.0
		return
	var lowest := INF
	for l in shading:
		lowest = minf(lowest, l.base)
	# The square on the plane of the lowest base, around the point the sun shines through onto the ground below the
	# camera (ground taken at the ellipsoid)
	var floor_y: float = lowest - georeference.altitude
	var cam := get_viewport().get_camera_3d()
	var cam_pos := cam.global_position if cam != null else Vector3.ZERO
	var ground_y: float = -georeference.altitude
	var centre := Vector3(cam_pos.x, floor_y, cam_pos.z) + Vector3(sun.x, 0.0, sun.z) * ((floor_y - ground_y) / sun.y)
	var size := shadow_map_size
	centre = _settled(centre, _shadow_centre_ecef, shadow_extent / size, engine_to_ecef)
	_shadow_centre_ecef = _to_ecef(centre, engine_to_ecef)
	var data := _shadow_data(tail, engine_to_ecef, centre, size, shadow_extent)
	var noise := [_effect.noise_large, _effect.noise_medium, _effect.noise_small, _effect.noise_xl, _effect.height_gradient]
	_shadow_frame += 1
	var read := _shadow_frame % 20 == 0 and not _shadow_reading
	if read:
		_shadow_reading = true
		# The camera's texel: where the sun's ray through the camera crosses the plane (below the plane only)
		var uv := Vector2(0.5, 0.5)
		if cam_pos.y < floor_y:
			var q := cam_pos + sun * ((floor_y - cam_pos.y) / sun.y)
			uv = Vector2((q.x - centre.x) / shadow_extent + 0.5, (q.z - centre.z) / shadow_extent + 0.5)
		RenderingServer.call_on_render_thread(_render_shadow.bind(&"near", data, noise, size, uv if cam_pos.y < floor_y else Vector2(-1, -1)))
	else:
		RenderingServer.call_on_render_thread(_render_shadow.bind(&"near", data, noise, size, Vector2(-2, -2)))
	ap.cloud_shadow_map = _shadow_map
	ap.cloud_shadow_sampler = _shadow_clamp
	ap.cloud_shadow_frame = PackedFloat32Array([centre.x, centre.y, centre.z, shadow_extent,
			1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0])
	ap.cloud_shadow_strength = shadow_strength if _shadow_map.is_valid() else 0.0
	if shade != null:
		shade.cloud_near = _shadow_map
		shade.cloud_near_frame = Vector4(centre.x, centre.y, centre.z, shadow_extent)
		shade.cloud_near_strength = ap.cloud_shadow_strength


## The square of a shadow map moves over the ground in whole texels from where it was (kept in ECEF: the engine origin follows
## the camera): sliding with the camera, the texels would resample the clouds somewhere else every frame and the shadow edges
## would crawl.
func _settled(centre: Vector3, before: PackedFloat64Array, texel: float, engine_to_ecef: Basis) -> Vector3:
	if before.size() != 3:
		return centre
	var prev := _from_ecef(before, engine_to_ecef)
	var d := centre - prev
	return prev + Vector3(roundf(d.x / texel) * texel, d.y, roundf(d.z / texel) * texel)


func _to_ecef(p: Vector3, engine_to_ecef: Basis) -> PackedFloat64Array:
	var e := engine_to_ecef * p
	return PackedFloat64Array([georeference.get_ecef_x() + e.x, georeference.get_ecef_y() + e.y, georeference.get_ecef_z() + e.z])


func _shadow_data(tail: PackedFloat32Array, engine_to_ecef: Basis, centre: Vector3, size: int, extent: float) -> PackedByteArray:
	var data := PackedFloat32Array()
	VolumetricCloudsEffect._append_projection(data, Projection.IDENTITY)
	VolumetricCloudsEffect._append_projection(data, Projection(Transform3D(Basis.IDENTITY, centre)))
	VolumetricCloudsEffect._append_projection(data, Projection.IDENTITY)
	VolumetricCloudsEffect._append_projection(data, Projection(Transform3D(engine_to_ecef, Vector3.ZERO)))
	var shadow_tail := tail.duplicate()
	shadow_tail[32] = float(size)
	shadow_tail[33] = extent
	data.append_array(shadow_tail)
	return data.to_byte_array()


## The clouds' shade over a much larger square, for the beams in the distance. The clouds drift slowly over its
## coarse texels: it is drawn every sixth frame, and at once after a jump.
func _update_far_shadows(tail: PackedFloat32Array, engine_to_ecef: Basis, clouds: Array) -> void:
	var shade := atmosphere.get_sun_shade()
	if shade == null:
		return
	var sun := atmosphere.celestial_lights.sun_direction
	if far_shadow_extent <= 0.0 or shadow_strength <= 0.0 or clouds.is_empty() or sun.y < 0.02 or _shadow_failed:
		shade.cloud_far_strength = 0.0
		_far_centre_ecef = PackedFloat64Array()
		return
	var lowest := INF
	for l in clouds:
		lowest = minf(lowest, l.base)
	var cam := get_viewport().get_camera_3d()
	var at := cam.global_position if cam != null else Vector3.ZERO
	# Low sun: the rays come from far, the square does not follow all the way
	var plane: float = lowest - georeference.altitude
	var push := Vector2(sun.x, sun.z) * (lowest / sun.y)
	push = push.limit_length(far_shadow_extent * 0.3)
	var centre := Vector3(at.x + push.x, plane, at.z + push.y)
	const SIZE := 512
	if _shadow_frame % 6 == 0 or _far_centre_ecef.is_empty():
		centre = _settled(centre, _far_centre_ecef, far_shadow_extent / SIZE, engine_to_ecef)
		_far_centre_ecef = _to_ecef(centre, engine_to_ecef)
		var noise := [_effect.noise_large, _effect.noise_medium, _effect.noise_small, _effect.noise_xl, _effect.height_gradient]
		RenderingServer.call_on_render_thread(_render_shadow.bind(&"far", _shadow_data(tail, engine_to_ecef, centre, SIZE, far_shadow_extent),
				noise, SIZE, Vector2(-2, -2)))
	else:
		centre = _from_ecef(_far_centre_ecef, engine_to_ecef)
	shade.cloud_far = _shadow_maps.get(&"far", {}).get("map", RID())
	shade.cloud_far_frame = Vector4(centre.x, centre.y, centre.z, far_shadow_extent)
	shade.cloud_far_strength = shadow_strength


func _from_ecef(e: PackedFloat64Array, engine_to_ecef: Basis) -> Vector3:
	return engine_to_ecef.inverse() * Vector3(e[0] - georeference.get_ecef_x(), e[1] - georeference.get_ecef_y(), e[2] - georeference.get_ecef_z())


## Near the ground the sun light itself takes the shadow of the clouds over the camera (see Atmosphere.cloud_sun_share).
func _update_sun_share(delta: float) -> void:
	var near := 1.0
	var cam := get_viewport().get_camera_3d()
	if cam != null and &"terrain_height" in cam and &"height" in cam and not is_nan(cam.get(&"terrain_height")):
		near = 1.0 - smoothstep(150.0, 600.0, float(cam.get(&"height")) - float(cam.get(&"terrain_height")))
	var share := 1.0 - (1.0 - _sun_here) * shadow_strength * near if _sun_here >= 0.0 else 1.0
	# The first reading at once, then softly
	atmosphere.cloud_sun_share = share if not _sun_share_known else lerpf(atmosphere.cloud_sun_share, share, 1.0 - exp(-delta * 2.0))
	atmosphere.cloud_sun_nearness = near
	_sun_share_known = _sun_here >= 0.0


## which: near or far, each with a map and a buffer of its own.
func _render_shadow(which: StringName, params: PackedByteArray, noise: Array, size: int, read_uv: Vector2) -> void:
	if _rd == null:
		_rd = RenderingServer.get_rendering_device()
	if _rd == null or _shadow_failed:
		return
	if not _shadow_pipeline.is_valid():
		var source := RDShaderSource.new()
		source.language = RenderingDevice.SHADER_LANGUAGE_GLSL
		source.source_compute = CloudShaders.SHADOW
		var spirv := _rd.shader_compile_spirv_from_source(source)
		if spirv.compile_error_compute != "":
			push_error("VolumetricClouds: shadow shader failed to compile:\n" + spirv.compile_error_compute)
			_shadow_failed = true
			return
		_shadow_shader = _rd.shader_create_from_spirv(spirv, "clouds_shadow")
		_shadow_pipeline = _rd.compute_pipeline_create(_shadow_shader)
		var s := RDSamplerState.new()
		s.mag_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
		s.min_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
		s.repeat_u = RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE
		s.repeat_v = RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE
		_shadow_clamp = _rd.sampler_create(s)
		s.repeat_u = RenderingDevice.SAMPLER_REPEAT_MODE_REPEAT
		s.repeat_v = RenderingDevice.SAMPLER_REPEAT_MODE_REPEAT
		s.repeat_w = RenderingDevice.SAMPLER_REPEAT_MODE_REPEAT
		_shadow_repeat = _rd.sampler_create(s)
	if not _shadow_maps.has(which):
		_shadow_maps[which] = {"map": RID(), "size": 0, "params": _rd.storage_buffer_create(VolumetricCloudsEffect.PARAMS_FLOATS * 4)}
	var own: Dictionary = _shadow_maps[which]
	if own.size != size:
		if own.map.is_valid():
			_rd.free_rid(own.map)
		var f := RDTextureFormat.new()
		f.width = size
		f.height = size
		f.format = RenderingDevice.DATA_FORMAT_R16_SFLOAT
		f.usage_bits = RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_STORAGE_BIT \
				| RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT
		own.map = _rd.texture_create(f, RDTextureView.new())
		own.size = size
		if which == &"near":
			_shadow_map = own.map
	_rd.buffer_update(own.params, 0, params.size(), params)
	var uniforms: Array[RDUniform] = [
		VolumetricCloudsEffect._u(RenderingDevice.UNIFORM_TYPE_IMAGE, 1, [own.map]),
		VolumetricCloudsEffect._u(RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER, 5, [own.params]),
		VolumetricCloudsEffect._u(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 6, [_shadow_repeat, noise[0]]),
		VolumetricCloudsEffect._u(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 7, [_shadow_repeat, noise[1]]),
		VolumetricCloudsEffect._u(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 8, [_shadow_repeat, noise[2]]),
		VolumetricCloudsEffect._u(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 9, [_shadow_repeat, noise[3]]),
		VolumetricCloudsEffect._u(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 10, [_shadow_clamp, noise[4]]),
	]
	var uniform_set := UniformSetCacheRD.get_cache(_shadow_shader, 0, uniforms)
	var list := _rd.compute_list_begin()
	_rd.compute_list_bind_compute_pipeline(list, _shadow_pipeline)
	_rd.compute_list_bind_uniform_set(list, uniform_set, 0)
	_rd.compute_list_dispatch(list, ceili(size / 8.0), ceili(size / 8.0), 1)
	_rd.compute_list_end()
	if read_uv.x > -1.5:
		_rd.texture_get_data_async(own.map, 0, _on_shadow_data.bind(size, read_uv))


## The clouds' transmittance of the sunlight at the camera, for the exposure.
func _on_shadow_data(data: PackedByteArray, size: int, uv: Vector2) -> void:
	_shadow_reading = false
	if uv.x < 0.0 or uv.y < 0.0 or uv.x >= 1.0 or uv.y >= 1.0 or data.size() < size * size * 2:
		atmosphere.cloud_sun_transmittance = 1.0
		_sun_here = 1.0
		return
	# At the camera, between four texels like the shader
	var at := uv * size - Vector2(0.5, 0.5)
	var from := Vector2i(at.floor())
	var here := 0.0
	for i in 4:
		var t := (from + Vector2i(i & 1, i >> 1)).clampi(0, size - 1)
		var w := Vector2.ONE - (at - Vector2(from + Vector2i(i & 1, i >> 1))).abs()
		here += data.decode_half((t.y * size + t.x) * 2) * w.x * w.y
	_sun_here = clampf(here, 0.0, 1.0)
	# Average over ~5 km around the camera's texel: the light of the scene, so the exposure does not pump with
	# every cloud shadow the camera crosses
	var cx := int(uv.x * size)
	var cy := int(uv.y * size)
	var r := maxi(int(2500.0 / shadow_extent * size), 1)
	var stride := maxi(r / 8, 1)
	var total := 0.0
	var n := 0
	for y in range(maxi(cy - r, 0), mini(cy + r + 1, size), stride):
		for x in range(maxi(cx - r, 0), mini(cx + r + 1, size), stride):
			total += data.decode_half((y * size + x) * 2)
			n += 1
	atmosphere.cloud_sun_transmittance = clampf(total / maxf(n, 1), 0.0, 1.0)


func _free_shadow_resources() -> void:
	for own in _shadow_maps.values():
		_rd.free_rid(own.map)
		_rd.free_rid(own.params)
	_shadow_maps.clear()
	for rid in [_shadow_pipeline, _shadow_shader, _shadow_repeat, _shadow_clamp]:
		if rid.is_valid():
			_rd.free_rid(rid)
	_shadow_map = RID()


## The layers drawn, main layer first: dictionaries with type, base, top, coverage, density, extinction (1/m),
## sharpness.
func active_layers() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if coverage > 0.0 and density > 0.0:
		out.append({"type": cloud_type, "base": cloud_floor, "top": cloud_ceiling, "coverage": coverage,
				"density": density, "extinction": extinction, "sharpness": sharpness})
	for l in extra_layers:
		if l == null or l.coverage <= 0.0 or l.density <= 0.0:
			continue
		out.append({"type": l.type, "base": l.base, "top": l.top, "coverage": l.coverage, "density": l.density,
				"extinction": TYPE_EXTINCTION[l.type], "sharpness": sharpness})
	return out


func _set_anchor(origin: PackedFloat64Array) -> void:
	_anchor_ecef = origin
	var lla := GeoViewCamera.ecef_to_lla(origin[0], origin[1], origin[2])
	var lat := deg_to_rad(lla[0])
	var lon := deg_to_rad(lla[1])
	_anchor_east = Vector3(-sin(lon), cos(lon), 0.0)
	_anchor_north = Vector3(-sin(lat) * cos(lon), -sin(lat) * sin(lon), cos(lat))


static func _wrapped(p: PackedFloat64Array, tile: float) -> Vector3:
	return Vector3(fposmod(p[0], tile), fposmod(p[1], tile), fposmod(p[2], tile))


static func _put(out: PackedFloat32Array, at: int, v: Vector3, w: float) -> void:
	out[at] = v.x
	out[at + 1] = v.y
	out[at + 2] = v.z
	out[at + 3] = w
