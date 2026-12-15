@tool
class_name IRCompositorEffect
extends CompositorEffect
## The IR camera's image chain on the GPU (IRShaders): radiance at the aperture from the thermal twins, optics,
## detector, AGC and display. Its settings come from IRSensor.set_frame() each frame (any thread may read them).

var status := {}
var _status_mutex := Mutex.new()

var _rd: RenderingDevice
var _failed := false
var _shaders := {}
var _pipelines := {}
var _linear := RID()
var _nearest := RID()
var _params := RID()
var _state := RID()
var _a := RID()
var _b := RID()
var _counts := RID()
var _low := RID()
var _history := RID()
var _hold := RID()
var _size := Vector2i.ZERO

var _mutex := Mutex.new()
var _flags := PackedInt32Array([0, 0, 0, 0])
var _values := PackedFloat32Array()
var _seed := 1
var _reset := true
var _readback_wait := 0
var _readback_pending := 0
var _frame := 0
var _time := 0.0
var _last_usec := 0
var _id := 0

const STATE_BYTES := (16 + 1024 + 1024) * 4
const PARAM_FLOATS := 16 + 16 + 4 + 4 + 4 + VALUE_FLOATS
## Params from `band` on: band, sky, up, air, heights, optics, detector, adc, agc, manual, view, reticle
const VALUE_FLOATS := 12 * 4
const OPTICS := 2
const DDE := 11


func _init() -> void:
	effect_callback_type = EFFECT_CALLBACK_TYPE_POST_TRANSPARENT
	access_resolved_color = true
	access_resolved_depth = true
	enabled = false
	_id = get_instance_id() % 100000


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _rd != null:
		for rid in [_a, _b, _counts, _low, _history, _hold, _linear, _nearest, _params, _state] \
				+ _pipelines.values() + _shaders.values():
			if rid is RID and rid.is_valid():
				_rd.free_rid(rid)


## stages: bit mask (IRSensor.STAGES order); view 0 sensor, 1 temperature, 2 emissivity; hold: keep the last
## image (shutter closed, or between frames of a slow sensor); values: the Params from `band` on (VALUE_FLOATS).
func set_frame(stages: int, palette: int, view: int, hold: bool, seed: int, values: PackedFloat32Array) -> void:
	_mutex.lock()
	_flags = PackedInt32Array([stages, palette, view, 1 if hold else 0])
	_seed = seed
	_values = values
	_mutex.unlock()


func reset_state() -> void:
	_mutex.lock()
	_reset = true
	_mutex.unlock()


func get_status() -> Dictionary:
	_status_mutex.lock()
	var s := status.duplicate()
	_status_mutex.unlock()
	return s


func _compile(name: String, code: String) -> bool:
	var source := RDShaderSource.new()
	source.language = RenderingDevice.SHADER_LANGUAGE_GLSL
	source.source_compute = code
	var spirv := _rd.shader_compile_spirv_from_source(source)
	if spirv.compile_error_compute != "":
		push_error("IRCompositorEffect: %s shader failed to compile:\n%s" % [name, spirv.compile_error_compute])
		return false
	var shader := _rd.shader_create_from_spirv(spirv, "ir_" + name)
	if not shader.is_valid():
		return false
	_shaders[name] = shader
	_pipelines[name] = _rd.compute_pipeline_create(shader)
	return true


func _ensure_pipeline() -> bool:
	if not _pipelines.is_empty():
		return true
	if _failed:
		return false
	_rd = RenderingServer.get_rendering_device()
	if _rd == null:
		_failed = true
		return false
	var c := IRShaders.COMMON
	var sources := {
		"radiance": c + IRShaders.RADIANCE,
		"blur_h": c + IRShaders.BLUR.replace("DIR", "ivec2(1, 0)").replace("SIGMA", "P.optics.x"),
		"blur_v": c + IRShaders.BLUR.replace("DIR", "ivec2(0, 1)").replace("SIGMA", "P.optics.x"),
		"lp_h": c + IRShaders.BLUR.replace("DIR", "ivec2(1, 0)").replace("SIGMA", "2.5"),
		"lp_v": c + IRShaders.BLUR.replace("DIR", "ivec2(0, 1)").replace("SIGMA", "2.5"),
		"detector": c + IRShaders.DETECTOR,
		"histogram": c + IRShaders.HISTOGRAM,
		"agc": c.replace("layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;", "") + IRShaders.AGC,
		"display": c + IRShaders.DISPLAY,
	}
	for name in sources:
		if not _compile(name, sources[name]):
			_failed = true
			return false
	var s := RDSamplerState.new()
	s.mag_filter = RenderingDevice.SAMPLER_FILTER_NEAREST
	s.min_filter = RenderingDevice.SAMPLER_FILTER_NEAREST
	s.repeat_u = RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE
	s.repeat_v = RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE
	_nearest = _rd.sampler_create(s)
	_params = _rd.storage_buffer_create(PARAM_FLOATS * 4)
	var zero := PackedByteArray()
	zero.resize(STATE_BYTES)
	_state = _rd.storage_buffer_create(STATE_BYTES, zero)
	return true


func _image(size: Vector2i, name: String) -> RID:
	var format := RDTextureFormat.new()
	format.format = RenderingDevice.DATA_FORMAT_R32G32B32A32_SFLOAT
	format.width = maxi(size.x, 1)
	format.height = maxi(size.y, 1)
	format.usage_bits = RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT \
			| RenderingDevice.TEXTURE_USAGE_CAN_UPDATE_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_TO_BIT
	var rid := _rd.texture_create(format, RDTextureView.new())
	_rd.set_resource_name(rid, "ir_" + name)
	_rd.texture_clear(rid, Color(0, 0, 0, 0), 0, 1, 0, 1)
	return rid


func _ensure_images(size: Vector2i) -> void:
	if size == _size and _a.is_valid():
		return
	for rid in [_a, _b, _counts, _low, _history, _hold]:
		if rid.is_valid():
			_rd.free_rid(rid)
	_size = size
	_a = _image(size, "radiance")
	_b = _image(size, "temp")
	_counts = _image(size, "counts")
	_low = _image(size, "low")
	_history = _image(size, "history")
	_hold = _image(size, "hold")


func _render_callback(callback_type: int, render_data: RenderData) -> void:
	if callback_type != effect_callback_type or not _ensure_pipeline():
		return
	var buffers := render_data.get_render_scene_buffers() as RenderSceneBuffersRD
	var scene_data := render_data.get_render_scene_data() as RenderSceneDataRD
	if buffers == null or scene_data == null:
		return
	var size := buffers.get_internal_size()
	if size.x < 8 or size.y < 8:
		return
	_mutex.lock()
	var flags := _flags
	var values := _values
	var seed := _seed
	var reset := _reset
	_reset = false
	_mutex.unlock()
	if values.size() < VALUE_FLOATS:
		return
	_read_timestamps()
	_ensure_images(size)
	if reset:
		_rd.texture_clear(_history, Color(0, 0, 0, 0), 0, 1, 0, 1)
		var zero := PackedByteArray()
		zero.resize(STATE_BYTES)
		_rd.buffer_update(_state, 0, STATE_BYTES, zero)
	var now := Time.get_ticks_usec()
	var dt := clampf((now - _last_usec) * 1e-6, 0.0, 0.25) if _last_usec > 0 else 1.0 / 60.0
	_last_usec = now
	_time += dt
	_frame += 1

	var head := PackedFloat32Array()
	var inv := scene_data.get_view_projection(0).inverse()
	for c in 4:
		var column: Vector4 = inv[c]
		head.append_array([column.x, column.y, column.z, column.w])
	var cam := scene_data.get_cam_transform()
	for v in [cam.basis.x, cam.basis.y, cam.basis.z]:
		head.append_array([v.x, v.y, v.z, 0.0])
	head.append_array([cam.origin.x, cam.origin.y, cam.origin.z, 1.0])
	head.append_array([size.x, size.y, 1.0 / size.x, 1.0 / size.y, _time, dt, _frame, seed])
	var bytes := head.to_byte_array() + flags.to_byte_array() + values.to_byte_array()
	bytes.resize(PARAM_FLOATS * 4)
	_rd.buffer_update(_params, 0, bytes.size(), bytes)

	var stages: int = flags[0]
	var color := buffers.get_color_layer(0)
	var depth := buffers.get_depth_layer(0)
	var full := Vector3i(ceili(size.x / 8.0), ceili(size.y / 8.0), 1)
	_rd.capture_timestamp("ir%d_begin" % _id)
	var list := _rd.compute_list_begin()
	_dispatch(list, "radiance", [_img(2, color), _sampled(3, _nearest, depth), _img(4, _a)], full)
	if stages & (1 << OPTICS):
		_dispatch(list, "blur_h", [_img(2, _a), _img(3, _b)], full)
		_dispatch(list, "blur_v", [_img(2, _b), _img(3, _a)], full)
	_dispatch(list, "detector", [_img(2, _a), _img(3, _history), _img(4, _counts)], full)
	if stages & (1 << DDE):
		_dispatch(list, "lp_h", [_img(2, _counts), _img(3, _b)], full)
		_dispatch(list, "lp_v", [_img(2, _b), _img(3, _low)], full)
	_dispatch(list, "histogram", [_img(2, _counts)], Vector3i(ceili(size.x / 16.0), ceili(size.y / 16.0), 1))
	_dispatch(list, "agc", [], Vector3i(1, 1, 1))
	_dispatch(list, "display", [_img(2, _counts), _img(3, _low), _img(4, _hold), _img(5, color)], full)
	_rd.compute_list_end()
	_rd.capture_timestamp("ir%d_end" % _id)

	_readback_wait -= 1
	if _readback_wait <= 0 and (_readback_pending <= 0 or _readback_pending > 120):
		_readback_wait = 10
		_readback_pending = 1
		_rd.buffer_get_data_async(_state, _on_state, 0, 16 * 4)
	elif _readback_pending > 0:
		_readback_pending += 1


func _dispatch(list: int, name: String, uniforms: Array, groups: Vector3i) -> void:
	var all: Array[RDUniform] = [_buffer(0, _params), _buffer(1, _state)]
	for u in uniforms:
		all.append(u)
	var shader: RID = _shaders[name]
	_rd.compute_list_bind_compute_pipeline(list, _pipelines[name])
	_rd.compute_list_bind_uniform_set(list, UniformSetCacheRD.get_cache(shader, 0, all), 0)
	_rd.compute_list_dispatch(list, groups.x, groups.y, groups.z)
	_rd.compute_list_add_barrier(list)


static func _img(binding: int, rid: RID) -> RDUniform:
	var u := RDUniform.new()
	u.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
	u.binding = binding
	u.add_id(rid)
	return u


static func _sampled(binding: int, sampler: RID, rid: RID) -> RDUniform:
	var u := RDUniform.new()
	u.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
	u.binding = binding
	u.add_id(sampler)
	u.add_id(rid)
	return u


static func _buffer(binding: int, rid: RID) -> RDUniform:
	var u := RDUniform.new()
	u.uniform_type = RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
	u.binding = binding
	u.add_id(rid)
	return u


func _on_state(data: PackedByteArray) -> void:
	_readback_pending = 0
	var f := data.to_float32_array()
	if f.size() < 4:
		return
	_status_mutex.lock()
	status.agc_lo_counts = f[0]
	status.agc_hi_counts = f[1]
	status.frames = f[2]
	_status_mutex.unlock()


func _read_timestamps() -> void:
	var begin := -1.0
	var finish := -1.0
	for i in _rd.get_captured_timestamps_count():
		var n := _rd.get_captured_timestamp_name(i)
		if n == "ir%d_begin" % _id:
			begin = _rd.get_captured_timestamp_gpu_time(i)
		elif n == "ir%d_end" % _id:
			finish = _rd.get_captured_timestamp_gpu_time(i)
	if begin >= 0.0 and finish >= begin:
		_status_mutex.lock()
		var ms := (finish - begin) * 1e-6
		status.gpu_ms = ms if not status.has("gpu_ms") else lerpf(status.gpu_ms, ms, 0.1)
		_status_mutex.unlock()
