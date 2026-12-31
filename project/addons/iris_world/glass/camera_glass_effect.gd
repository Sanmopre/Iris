class_name CameraGlassEffect
extends CompositorEffect
## Draws the glass of CameraGlass over the finished light of an image, before it is exposed: the camera behind it sees the
## drops, so its flares and its grain come after them. Runs after the transparent objects, before EyeMeter.
##
## The views of a scene share the compositor: `glasses` says what stands before each of them, by its render target.
## A view that is not in it has no glass and costs nothing.

const Shaders := preload("camera_glass_shaders.gd")
const PARAMS := 40 # numbers in the shader's Params

## Render target -> what stands before that view: `values` (the shader's water, phases, wipers and dirt: 16 numbers), `body`
## (Basis of what the windscreen is fixed to, engine axes; null: the camera itself). Set as a whole every frame.
var glasses := {}
## Direction to the sun (engine axes) and its light on what it shines on (picture units).
var sun_direction := Vector3.UP
var sun_light := 0.0

var _rd: RenderingDevice
var _failed := false
var _shaders: Array[RID] = [] # copies, glass
var _pipelines: Array[RID] = []
var _sampler := RID()
var _params := {} # render target -> buffer


func _init() -> void:
	effect_callback_type = EFFECT_CALLBACK_TYPE_POST_TRANSPARENT
	access_resolved_color = true


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _rd != null:
		for rid: RID in _pipelines + _shaders + _params.values() + [_sampler]:
			if rid.is_valid():
				_rd.free_rid(rid)


func _ensure_pipelines() -> bool:
	if _failed or not _pipelines.is_empty():
		return not _failed
	_rd = RenderingServer.get_rendering_device()
	for code: String in [Shaders.DOWN, Shaders.GLASS]:
		var source := RDShaderSource.new()
		source.source_compute = code
		var spirv := _rd.shader_compile_spirv_from_source(source)
		if spirv.compile_error_compute != "":
			push_error("CameraGlass: shader failed to compile:\n" + spirv.compile_error_compute)
			_failed = true
			return false
		_shaders.append(_rd.shader_create_from_spirv(spirv, "camera_glass"))
		_pipelines.append(_rd.compute_pipeline_create(_shaders[-1]))
	var state := RDSamplerState.new()
	state.mag_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	state.min_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	_sampler = _rd.sampler_create(state)
	return true


func _render_callback(callback_type: int, render_data: RenderData) -> void:
	var now := glasses
	if callback_type != effect_callback_type:
		return
	for target: RID in _params.keys(): # views that are gone
		if not now.has(target):
			_rd.free_rid(_params[target])
			_params.erase(target)
	var buffers := render_data.get_render_scene_buffers() as RenderSceneBuffersRD
	var scene := render_data.get_render_scene_data() as RenderSceneDataRD
	if buffers == null or scene == null:
		return
	var target := buffers.get_render_target()
	var size := buffers.get_internal_size()
	if not now.has(target) or size.x < 64 or size.y < 64 or not _ensure_pipelines():
		return
	var glass: Dictionary = now[target]
	var camera := scene.get_cam_transform().basis.orthonormalized()
	var to_glass: Basis = (glass.body as Basis).inverse() * camera if glass.body != null else Basis.IDENTITY
	var data := PackedFloat32Array()
	for axis in [to_glass.x, to_glass.y, to_glass.z, Vector3.ZERO]:
		data.append_array([axis.x, axis.y, axis.z, 0.0])
	# The direction (x, y, -1) of the image's first corner (above, left), and from there to the other one
	var p := scene.get_cam_projection()
	var first := Vector2((-1.0 + p.z.x) / p.x.x, (1.0 + p.z.y) / absf(p.y.y))
	data.append_array([first.x, first.y, 2.0 / p.x.x, -2.0 / absf(p.y.y)])
	data.append_array(glass.values)
	var sun := camera.inverse() * sun_direction
	data.append_array([sun.x, sun.y, sun.z, sun_light])
	var bytes := data.to_byte_array()
	if not _params.has(target):
		_params[target] = _rd.storage_buffer_create(PARAMS * 4, bytes)
	else:
		_rd.buffer_update(_params[target], 0, bytes.size(), bytes)

	# Smaller and smaller copies: the drops show the world small, and what is out of focus is soft
	var picture := buffers.get_color_layer(0)
	var copies: Array[RID] = []
	var usage := RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT
	var list := _rd.compute_list_begin()
	_rd.compute_list_bind_compute_pipeline(list, _pipelines[0])
	for i in Shaders.LEVELS:
		var smaller := Vector2i(maxi(size.x >> (i + 1), 1), maxi(size.y >> (i + 1), 1))
		copies.append(buffers.create_texture(&"camera_glass", StringName("copy%d" % i), RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT,
				usage, RenderingDevice.TEXTURE_SAMPLES_1, smaller, 1, 1, true, false))
		var pass_set := UniformSetCacheRD.get_cache(_shaders[0], 0, [
			_uniform(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 0, [_sampler, picture if i == 0 else copies[i - 1]]),
			_uniform(RenderingDevice.UNIFORM_TYPE_IMAGE, 1, [copies[i]]),
		])
		_rd.compute_list_bind_uniform_set(list, pass_set, 0)
		_rd.compute_list_dispatch(list, ceili(smaller.x / 8.0), ceili(smaller.y / 8.0), 1)
		_rd.compute_list_add_barrier(list)
	_rd.compute_list_end()
	var source := buffers.create_texture(&"camera_glass", &"source", RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT,
			usage | RenderingDevice.TEXTURE_USAGE_CAN_COPY_TO_BIT, RenderingDevice.TEXTURE_SAMPLES_1, size, 1, 1, true, false)
	list = _rd.compute_list_begin()
	_rd.compute_list_bind_compute_pipeline(list, _pipelines[0])
	_rd.compute_list_bind_uniform_set(list, UniformSetCacheRD.get_cache(_shaders[0], 0, [
		_uniform(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 0, [_sampler, picture]),
		_uniform(RenderingDevice.UNIFORM_TYPE_IMAGE, 1, [source]),
	]), 0)
	_rd.compute_list_dispatch(list, ceili(size.x / 8.0), ceili(size.y / 8.0), 1)
	_rd.compute_list_add_barrier(list)
	var pictures: Array = []
	for copy in copies:
		pictures.append_array([_sampler, copy])
	_rd.compute_list_bind_compute_pipeline(list, _pipelines[1])
	_rd.compute_list_bind_uniform_set(list, UniformSetCacheRD.get_cache(_shaders[1], 0, [
		_uniform(RenderingDevice.UNIFORM_TYPE_IMAGE, 0, [picture]),
		_uniform(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 1, pictures),
		_uniform(RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER, 2, [_params[target]]),
		_uniform(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 3, [_sampler, source]),
	]), 0)
	_rd.compute_list_dispatch(list, ceili(size.x / 8.0), ceili(size.y / 8.0), 1)
	_rd.compute_list_end()


static func _uniform(type: int, binding: int, ids: Array) -> RDUniform:
	var u := RDUniform.new()
	u.uniform_type = type
	u.binding = binding
	for id in ids:
		u.add_id(id)
	return u
