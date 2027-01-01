class_name SunShade
extends Node
## Where the sun does not get to: the shade of mountains and clouds in the air (beams of light, dark valleys at sunrise) and
## on the land beyond the sun's shadow map. Made and fed by Atmosphere.
##
## The land is drawn from straight above, `EXTENT` metres wide, into a map of heights (again when the camera has moved on or
## new tiles are there). From it and the sun follows, for each place, the height below which it is in the shade of the
## ground; a point in the air is lit when it is above. With the shadow maps of VolumetricClouds this answers
## for any point whether the sun reaches it (sun_shade_shaders.gd, LOOK_UP). AerialPerspectiveEffect and the clouds take
## the light that is missing out of the evenly lit air (SHADED_AIR).
##
## A second, coarse map holds the floor of the valleys: mist lies there (VolumetricClouds, Atmosphere.valley_fog_visibility).

const Shaders := preload("sun_shade_shaders.gd")
const MapEffect := preload("sun_shade_map.gd")

## Side of the maps (m).
const EXTENT := 64000.0
## The camera of the map is so far above the engine's origin (the main camera): over all mountains.
const ABOVE := 9000.0
## Floats of the buffer (Shade in LOOK_UP).
const FLOATS := 16 + 6 * 4
## The camera has to move so far for a new map (m).
const STEP := 4000.0
## A jump: the map is of no use any more, and the tiles of the new place are still too coarse for another.
const JUMP := 16000.0
## Cotangent of half the field of view from which on a lens is a long one (19 degrees).
const LONG_LENS := 6.0
## The sun has to move so far for new shade (degrees).
const SUN_STEP := 0.1

## Set by Atmosphere.
var georeference: CesiumGeoreference
var tileset: Node3D
var enabled := true
## Strength of the shade in the air and of the mountains' shade.
var beams := 1.0
var mountains := 1.0
var sun_direction := Vector3.UP
## Set by VolumetricClouds: textures, frames (middle and side) and strength of the clouds' shadow maps.
var cloud_near := RID()
var cloud_near_frame := Vector4(0, 0, 0, 1)
var cloud_near_strength := 0.0
var cloud_far := RID()
var cloud_far_frame := Vector4(0, 0, 0, 1)
var cloud_far_strength := 0.0

## Maps drawn so far, for tests.
var map_updates := 0

var _rd: RenderingDevice
var _buffer := RID()
var _sampler := RID()
var _white := RID()
var _heights := RID()
var _shade: Array[RID] = [RID(), RID()]
var _valleys: Array[RID] = [RID(), RID()]
var _shown := 0 # which of _shade is the result (render thread)
var _pipelines := {}
var _viewport: SubViewport
var _eye: Camera3D
var _tile_view: SubViewport
var _tile_eye: Camera3D
var _effect: MapEffect
var _place := {} # ECEF of the middle and the axes of the map
var _next_place := {}
var _has_map := false
var _drawing := 0
var _tiles := -1
var _quiet := 0.0
var _since := 0.0
var _wanted := true
var _shade_sun := Vector3.ZERO # in the frame of the map
var _failed := false


func _ready() -> void:
	name = "SunShade"
	process_priority = 125 # after VolumetricClouds (120)
	_rd = RenderingServer.get_rendering_device()
	if _rd == null:
		set_process(false)
		return
	RenderingServer.call_on_render_thread(_create_gpu_resources)
	_make_cameras()


func _exit_tree() -> void:
	if _rd != null:
		RenderingServer.call_on_render_thread(_free_gpu_resources)


## Whether the shaders can ask (the resources exist).
func is_ready() -> bool:
	return _buffer.is_valid()


## Whether the maps of the ground are there.
func has_ground() -> bool:
	return _has_map


## The floor of the valleys, or a texture without any (render thread resource).
func valley_map() -> RID:
	return _valleys[0] if _has_map else _white


func sampler() -> RID:
	return _sampler


## Engine -> map of the ground.
func to_map() -> Transform3D:
	return _in_engine(_place).affine_inverse() if not _place.is_empty() else Transform3D.IDENTITY


## The uniforms of LOOK_UP from binding `at` on. Render thread.
func add_uniforms(uniforms: Array[RDUniform], at: int) -> void:
	var u := func(type: int, binding: int, ids: Array) -> void:
		uniforms.append(AerialPerspectiveEffect._uniform(type, binding, ids))
	var tex := RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
	u.call(RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER, at, [_buffer])
	u.call(tex, at + 1, [_sampler, _shade[_shown]])
	u.call(tex, at + 2, [_sampler, cloud_near if cloud_near.is_valid() else _white])
	u.call(tex, at + 3, [_sampler, cloud_far if cloud_far.is_valid() else _white])


## Draws the map again at the next occasion.
func refresh() -> void:
	_wanted = true
	_since = 1e9


func _process(delta: float) -> void:
	if _failed or not is_ready():
		return
	_update_map(delta)
	var ground := mountains if enabled and _has_map else 0.0
	var data := PackedFloat32Array()
	VolumetricCloudsEffect._append_projection(data, Projection(to_map()))
	data.append_array([EXTENT, ground, 45.0, 0.0,
		cloud_near_frame.x, cloud_near_frame.y, cloud_near_frame.z, cloud_near_frame.w,
		cloud_far_frame.x, cloud_far_frame.y, cloud_far_frame.z, cloud_far_frame.w,
		cloud_near_strength if cloud_near.is_valid() else 0.0, cloud_far_strength if cloud_far.is_valid() else 0.0,
		beams if enabled else 0.0, 0.0,
		sun_direction.x, sun_direction.y, sun_direction.z, 0.0])
	var bytes := data.to_byte_array()
	RenderingServer.call_on_render_thread(func(): if _buffer.is_valid(): _rd.buffer_update(_buffer, 0, bytes.size(), bytes))
	if _has_map and _drawing == 0:
		var sun := (to_map().basis * sun_direction).normalized()
		if sun.angle_to(_shade_sun) > deg_to_rad(SUN_STEP):
			_shade_sun = sun
			RenderingServer.call_on_render_thread(_run_shade.bind(sun))


# --- The map of the ground ------------------------------------------------------------------

func _make_cameras() -> void:
	_viewport = SubViewport.new()
	_viewport.name = "LandFromAbove"
	_viewport.size = Vector2i(Shaders.MAP_SIZE, Shaders.MAP_SIZE)
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_viewport.positional_shadow_atlas_size = 0
	_viewport.gui_disable_input = true
	_viewport.debug_draw = Viewport.DEBUG_DRAW_UNSHADED # only its depth is used
	_viewport.set_meta(&"own_render_settings", true)
	_effect = MapEffect.new()
	_eye = _from_above()
	_eye.compositor = Compositor.new()
	_eye.compositor.compositor_effects = [_effect]
	_eye.environment = Environment.new()
	_viewport.add_child(_eye)
	add_child(_viewport)
	_eye.current = true
	# Never drawn: it only chooses tiles, also behind the camera, fine enough for the shape of the mountains
	_tile_view = SubViewport.new()
	_tile_view.name = "LandAround"
	_tile_view.size = Vector2i(1024, 1024)
	_tile_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_tile_view.set_meta(&"own_render_settings", true)
	_tile_eye = _from_above()
	_tile_view.add_child(_tile_eye)
	add_child(_tile_view)
	_tile_eye.current = true
	add_to_group(GeoViews.TILE_VIEWS)


func _from_above() -> Camera3D:
	var eye := Camera3D.new()
	eye.projection = Camera3D.PROJECTION_ORTHOGONAL
	eye.size = EXTENT
	eye.near = 10.0
	eye.far = 40000.0
	return eye


## For GeoViews: the tiles that the map needs.
func tile_views() -> Dictionary:
	if not enabled or tileset == null or not is_instance_valid(tileset) or _tile_eye == null or through_a_long_lens(get_tree()):
		return {}
	var at := _in_engine(_place) if not _place.is_empty() else Transform3D.IDENTITY
	_tile_eye.global_transform = Transform3D(Basis(Vector3.RIGHT, Vector3.FORWARD, Vector3.UP), at.origin + Vector3.UP * _above())
	return {tileset: [_tile_eye]}


## The tiles that one view sees are refined as far as any other view would need them where they are. With a lens of 1 degree among the views
## that would be all the land around in its finest detail, many thousands of tiles: then the map stays as it is until the lens is wide again.
static func through_a_long_lens(tree: SceneTree) -> bool:
	for node in tree.get_nodes_in_group(&"geo_cameras"):
		if node is Camera3D and node.current and node.get_camera_projection().y.y > LONG_LENS:
			return true
	return false


## Height of the map's camera over the engine's origin (which flies with the main camera).
func _above() -> float:
	return maxf(ABOVE - (georeference.altitude if georeference != null else 0.0), 100.0)


func _update_map(delta: float) -> void:
	_since += delta
	if _drawing > 0:
		_drawing -= 1
		if _drawing == 0:
			_place = _next_place
			_has_map = true
			_shade_sun = Vector3.ZERO
			map_updates += 1
			RenderingServer.call_on_render_thread(_run_valleys)
		return
	if not enabled or georeference == null or not RenderingServer.render_loop_enabled or through_a_long_lens(get_tree()):
		return
	# Where tiles are still coming in, not every one is worth a new map
	var tiles := int(tileset.get_frame_stats().get("tiles_rendered", 0)) if tileset != null and tileset.has_method(&"get_frame_stats") else 1
	_quiet = _quiet + delta if tiles == _tiles else 0.0
	if tiles != _tiles:
		_wanted = _wanted or absi(tiles - _tiles) > maxi(_tiles / 20, 2)
		_tiles = tiles
	if tiles == 0:
		return
	var moved := Vector2(_in_engine(_place).origin.x, _in_engine(_place).origin.z).length() if not _place.is_empty() else INF
	if moved > JUMP and _has_map:
		_has_map = false
		_wanted = true
		_quiet = 0.0
		_since = 0.0
	if (moved > STEP and moved <= JUMP) or (_wanted and (_quiet > 1.0 or _since > 10.0)):
		_draw_map()


func _draw_map() -> void:
	_wanted = false
	_since = 0.0
	_drawing = 2 # drawn at the end of this frame, there in the next one
	var here := _ecef()
	_next_place = {"ecef": here, "axes": _turn().inverse()}
	_eye.global_transform = Transform3D(Basis(Vector3.RIGHT, Vector3.FORWARD, Vector3.UP), Vector3.UP * _above())
	RenderingServer.call_on_render_thread(_effect.set_target.bind(_heights, _above()))
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


## The middle and the axes of a map in the engine now.
func _in_engine(map: Dictionary) -> Transform3D:
	if map.is_empty():
		return Transform3D.IDENTITY
	var here := _ecef()
	var turn := _turn()
	var e: PackedFloat64Array = map.ecef
	return Transform3D((turn * (map.axes as Basis)).orthonormalized(), turn * Vector3(e[0] - here[0], e[1] - here[1], e[2] - here[2]))


func _ecef() -> PackedFloat64Array:
	return PackedFloat64Array([georeference.get_ecef_x(), georeference.get_ecef_y(), georeference.get_ecef_z()])


func _turn() -> Basis:
	return georeference.get_tx_ecef_to_engine().basis.orthonormalized()


# --- Render thread --------------------------------------------------------------------------

func _create_gpu_resources() -> void:
	_sampler = _linear_sampler()
	var white := RDTextureFormat.new()
	white.format = RenderingDevice.DATA_FORMAT_R32G32_SFLOAT
	white.usage_bits = RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT
	_white = _rd.texture_create(white, RDTextureView.new(), [PackedFloat32Array([1.0, 1.0]).to_byte_array()])
	_heights = _map(Shaders.MAP_SIZE, RenderingDevice.DATA_FORMAT_R32_SFLOAT)
	for i in 2:
		_shade[i] = _map(Shaders.MAP_SIZE, RenderingDevice.DATA_FORMAT_R32_SFLOAT)
		_valleys[i] = _map(Shaders.VALLEY_SIZE, RenderingDevice.DATA_FORMAT_R32G32_SFLOAT)
	for texture in [_heights, _shade[0], _shade[1]]:
		_rd.texture_clear(texture, Color(Shaders.NOTHING, 0, 0, 0), 0, 1, 0, 1)
	for shader_name in [&"shade", &"valleys"]:
		var source := RDShaderSource.new()
		source.source_compute = Shaders.SHADE if shader_name == &"shade" else Shaders.VALLEYS
		var spirv := _rd.shader_compile_spirv_from_source(source)
		if spirv.compile_error_compute != "":
			push_error("SunShade: %s failed to compile:\n%s" % [shader_name, spirv.compile_error_compute])
			_failed = true
			return
		var shader := _rd.shader_create_from_spirv(spirv, "sun_shade_" + shader_name)
		_pipelines[shader_name] = [shader, _rd.compute_pipeline_create(shader)]
	_buffer = _rd.storage_buffer_create(FLOATS * 4)


func _linear_sampler() -> RID:
	var s := RDSamplerState.new()
	s.mag_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	s.min_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	s.repeat_u = RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE
	s.repeat_v = RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE
	return _rd.sampler_create(s)


func _map(size: int, format: int) -> RID:
	var f := RDTextureFormat.new()
	f.format = format
	f.width = size
	f.height = size
	f.usage_bits = RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_STORAGE_BIT \
			| RenderingDevice.TEXTURE_USAGE_CAN_UPDATE_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT \
			| RenderingDevice.TEXTURE_USAGE_CAN_COPY_TO_BIT
	return _rd.texture_create(f, RDTextureView.new())


## sun: direction to it in the frame of the map.
func _run_shade(sun: Vector3) -> void:
	if not _pipelines.has(&"shade"):
		return
	var level := Vector2(sun.x, sun.z)
	if level.length() < 1e-4:
		level = Vector2(1e-4, 0.0)
	var texel := EXTENT / Shaders.MAP_SIZE
	var slope := maxf(sun.y, 0.001) / level.length()
	level = level.normalized()
	var from := _heights
	var to := 0
	for i in 10:
		var far := texel * (1 << i)
		var push := PackedFloat32Array([level.x * far / EXTENT, level.y * far / EXTENT, far * slope, Shaders.NOTHING]).to_byte_array()
		_dispatch(&"shade", from, _shade[to], push, Shaders.MAP_SIZE)
		from = _shade[to]
		_shown = to
		to = 1 - to
		if far * slope > 5000.0:
			break # no mountain is that high


func _run_valleys() -> void:
	if not _pipelines.has(&"valleys"):
		return
	var step := func(along: Vector2i, what: int, reach: int, from: RID, to: RID) -> void:
		_dispatch(&"valleys", from, to, PackedInt32Array([along.x, along.y, what, reach]).to_byte_array(), Shaders.VALLEY_SIZE)
	step.call(Vector2i.ZERO, 0, 0, _heights, _valleys[0])
	step.call(Vector2i(1, 0), 1, 5, _valleys[0], _valleys[1])
	step.call(Vector2i(0, 1), 1, 5, _valleys[1], _valleys[0])
	step.call(Vector2i(1, 0), 2, 8, _valleys[0], _valleys[1])
	step.call(Vector2i(0, 1), 2, 8, _valleys[1], _valleys[0])


func _dispatch(shader_name: StringName, from: RID, to: RID, push: PackedByteArray, size: int) -> void:
	var uniforms: Array[RDUniform] = [
		AerialPerspectiveEffect._uniform(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 0, [_sampler, from]),
		AerialPerspectiveEffect._uniform(RenderingDevice.UNIFORM_TYPE_IMAGE, 1, [to])]
	var list := _rd.compute_list_begin()
	_rd.compute_list_bind_compute_pipeline(list, _pipelines[shader_name][1])
	_rd.compute_list_bind_uniform_set(list, UniformSetCacheRD.get_cache(_pipelines[shader_name][0], 0, uniforms), 0)
	_rd.compute_list_set_push_constant(list, push, push.size())
	_rd.compute_list_dispatch(list, ceili(size / 8.0), ceili(size / 8.0), 1)
	_rd.compute_list_end()


func _free_gpu_resources() -> void:
	for pair in _pipelines.values():
		_rd.free_rid(pair[1])
		_rd.free_rid(pair[0])
	_pipelines.clear()
	for rid in [_heights, _shade[0], _shade[1], _valleys[0], _valleys[1], _white, _buffer, _sampler]:
		if rid.is_valid():
			_rd.free_rid(rid)
	_buffer = RID()
	_heights = RID()
