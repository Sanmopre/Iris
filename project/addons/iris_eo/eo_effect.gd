@tool
class_name EOCompositorEffect
extends CompositorEffect
## The EO image pipeline (EOShaders) on the camera's linear HDR colour and depth, after the transparent pass and
## before tonemapping. Driven by an EOSensor, which hands it the frame's values (set_frame) from the main thread.
## GPU resources are made on the first frame it renders and kept (reused across enable / disable); a change of
## render size re-creates only the images. `enabled = false` skips everything.

## Read by the EOSensor (render thread writes, main thread reads).
var status := {}
var _status_mutex := Mutex.new()

var _rd: RenderingDevice
var _failed := false
var _shaders := {}   # name -> shader RID
var _pipelines := {} # name -> pipeline RID
var _linear := RID()
var _nearest := RID()
var _params := RID()
var _state := RID()
var _columns := RID()
var _t0 := RID()
var _t1 := RID()
var _history := RID()
var _flare := RID()
var _mips: Array[RID] = []
var _mip_sizes: Array[Vector2i] = []
var _size := Vector2i.ZERO

var _mutex := Mutex.new()
var _flags := PackedInt32Array([0, 0, 0, 0])
var _values := PackedFloat32Array()
var _reset := true
var _last_usec := 0
var _time := 0.0
var _frame := 0
var _readback_wait := 0
var _readback_pending := 0 # frames since the request in flight was made (0: none)
var _id := 0
var _list := 0
## Times each pass on the GPU (status.passes, ms): splits the work into one compute list per pass.
var profile_passes := false

const MIP_LEVELS := 6
const MAX_COLUMNS := 4096
const STATE_FLOATS := 16
## Stage bits (EOSensor.STAGES order)
const GEOMETRY := 1 << 0
const BLUR_STAGES := (1 << 3) | (1 << 4) | (1 << 5) # turbulence, blur, depth of field
const BLOOM := 1 << 10
const GHOSTS := 1 << 12
const SMEAR := 1 << 14


func _init() -> void:
	effect_callback_type = EFFECT_CALLBACK_TYPE_POST_TRANSPARENT
	access_resolved_color = true
	access_resolved_depth = true
	enabled = false
	_id = get_instance_id() % 100000


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _rd != null:
		var rids: Array = [_t0, _t1, _history, _flare, _linear, _nearest, _params, _state, _columns]
		rids.append_array(_mips)
		rids.append_array(_pipelines.values())
		rids.append_array(_shaders.values())
		for rid in rids:
			if rid is RID and rid.is_valid():
				_rd.free_rid(rid)


## Values for the next frames (EOSensor). flags: stage bits, seed, ghost count; values: Params from sun_view on.
func set_frame(flags: int, seed: int, ghost_count: int, values: PackedFloat32Array) -> void:
	_mutex.lock()
	_flags = PackedInt32Array([flags, seed, 0, ghost_count])
	_values = values
	_mutex.unlock()


## Starts the AGC, sun visibility and focus again from the given exposure (s * linear gain).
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
		push_error("EOCompositorEffect: %s shader failed to compile:\n%s" % [name, spirv.compile_error_compute])
		return false
	var shader := _rd.shader_create_from_spirv(spirv, "eo_" + name)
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
	var sources := {
		"probe": EOShaders.PROBE, "optics": EOShaders.OPTICS,
		"blur_h": EOShaders.BLUR.replace("DIR", "ivec2(1, 0)"), "blur_v": EOShaders.BLUR.replace("DIR", "ivec2(0, 1)"),
		"down": EOShaders.DOWN, "up": EOShaders.UP, "flare": EOShaders.FLARE, "columns": EOShaders.COLUMNS,
		"meter": EOShaders.METER, "sensor": EOShaders.SENSOR, "isp": EOShaders.ISP, "video": EOShaders.VIDEO,
	}
	for name in sources:
		if not _compile(name, sources[name]):
			_failed = true
			return false
	var s := RDSamplerState.new()
	s.mag_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	s.min_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	s.repeat_u = RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE
	s.repeat_v = RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE
	_linear = _rd.sampler_create(s)
	s.mag_filter = RenderingDevice.SAMPLER_FILTER_NEAREST
	s.min_filter = RenderingDevice.SAMPLER_FILTER_NEAREST
	_nearest = _rd.sampler_create(s)
	_params = _rd.storage_buffer_create(_params_bytes())
	_state = _rd.storage_buffer_create(STATE_FLOATS * 4)
	_columns = _rd.storage_buffer_create(MAX_COLUMNS * 4)
	return true


static func _params_bytes() -> int:
	# mat4 + size + frame + flags + 23 vec4 + 16 ghost vec4
	return (16 + 4 + 4 + 4 + (24 + 16) * 4) * 4


func _image(size: Vector2i, name: String) -> RID:
	var format := RDTextureFormat.new()
	format.format = RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT
	format.width = maxi(size.x, 1)
	format.height = maxi(size.y, 1)
	format.usage_bits = RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT \
			| RenderingDevice.TEXTURE_USAGE_CAN_UPDATE_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_TO_BIT
	var rid := _rd.texture_create(format, RDTextureView.new())
	_rd.set_resource_name(rid, "eo_" + name)
	_rd.texture_clear(rid, Color(0, 0, 0, 0), 0, 1, 0, 1)
	return rid


func _free_images() -> void:
	for rid in [_t0, _t1, _history, _flare] + _mips:
		if rid.is_valid():
			_rd.free_rid(rid)
	_mips.clear()
	_mip_sizes.clear()
	_t0 = RID()
	_t1 = RID()
	_history = RID()
	_flare = RID()


func _ensure_images(size: Vector2i) -> void:
	if size == _size and _t0.is_valid():
		return
	_free_images()
	_size = size
	_t0 = _image(size, "a")
	_t1 = _image(size, "b")
	_history = _image(size, "history")
	for i in MIP_LEVELS:
		var s := Vector2i(maxi(ceili(size.x / pow(2.0, i + 1)), 1), maxi(ceili(size.y / pow(2.0, i + 1)), 1))
		_mip_sizes.append(s)
		_mips.append(_image(s, "level%d" % (i + 1)))
	_flare = _image(_mip_sizes[1], "flare")


func _initial_state() -> PackedByteArray:
	var values := PackedFloat32Array()
	values.resize(STATE_FLOATS)
	values[0] = log(1.0 / 500.0) / log(2.0) # log2 exposure
	values[1] = 1.0                          # sun visibility
	values[2] = 0.38
	values[3] = 1000.0                       # focus
	values[4] = 1.0 / 500.0
	values[5] = 1.0
	values[6] = 0.0                          # frames
	values[7] = 0.2                          # ambient
	values[8] = 1.0                          # iris
	return values.to_byte_array()


func _render_callback(callback_type: int, render_data: RenderData) -> void:
	if callback_type != effect_callback_type or not _ensure_pipeline():
		return
	var buffers := render_data.get_render_scene_buffers() as RenderSceneBuffersRD
	var scene_data := render_data.get_render_scene_data() as RenderSceneDataRD
	if buffers == null or scene_data == null:
		return
	var size := buffers.get_internal_size()
	if size.x < 16 or size.y < 16:
		return
	_mutex.lock()
	var flags := _flags
	var values := _values
	var reset := _reset
	_reset = false
	_mutex.unlock()
	if values.is_empty():
		return
	_read_timestamps()
	_ensure_images(size)
	if reset:
		var init := _initial_state()
		_rd.buffer_update(_state, 0, init.size(), init)

	var now := Time.get_ticks_usec()
	var dt := clampf((now - _last_usec) * 1e-6, 0.0, 0.25) if _last_usec > 0 else 1.0 / 60.0
	_last_usec = now
	_time += dt
	_frame += 1
	var px_scale := float(size.y) / maxf(values[values.size() - 1], 1.0) # internal px per sensor px
	var projection := scene_data.get_view_projection(0)
	var inv := projection.inverse()
	var head := PackedFloat32Array()
	for c in 4:
		var column: Vector4 = inv[c]
		head.append_array([column.x, column.y, column.z, column.w])
	var tan_half_y := 1.0 / maxf(absf(projection.y.y), 1e-6)
	head.append_array([size.x, size.y, 1.0 / size.x, 1.0 / size.y, _time, dt, px_scale, tan_half_y])
	var stages: int = flags[0]
	var flag_bytes := PackedInt32Array([stages, flags[1], _frame, flags[3]]).to_byte_array()
	var body := values.slice(0, values.size() - 1)
	var bytes := head.to_byte_array() + flag_bytes + body.to_byte_array()
	if bytes.size() > _params_bytes():
		bytes.resize(_params_bytes())
	_rd.buffer_update(_params, 0, bytes.size(), bytes)

	var color := buffers.get_color_layer(0)
	var depth := buffers.get_depth_layer(0)
	var full := _groups(size)
	_rd.capture_timestamp("eo%d_begin" % _id)
	_list = _rd.compute_list_begin()
	_dispatch("probe", [_sampled(2, _nearest, depth)], Vector3i(1, 1, 1))
	_dispatch("optics", [_sampled(2, _linear, color), _sampled(3, _nearest, depth), _img(4, _t0)], full)
	if stages & BLUR_STAGES:
		_dispatch("blur_h", [_img(2, _t0), _img(3, _t1)], full)
		_dispatch("blur_v", [_img(2, _t1), _img(3, _t0)], full)
	var levels := MIP_LEVELS if stages & (BLOOM | GHOSTS) else 4
	for i in levels:
		var src := _t0 if i == 0 else _mips[i - 1]
		_dispatch("down", [_sampled(2, _linear, src), _img(3, _mips[i])], _groups(_mip_sizes[i]))
	_dispatch("flare", [_sampled(2, _linear, _mips[1]), _sampled(3, _linear, _mips[4]), _img(4, _flare)],
			_groups(_mip_sizes[1]))
	if stages & SMEAR:
		_dispatch("columns", [_sampled(2, _nearest, _mips[1]), _buffer(3, _columns)],
				Vector3i(ceili(_mip_sizes[1].x / 64.0), 1, 1))
	_dispatch("meter", [_sampled(2, _nearest, _mips[3])], Vector3i(1, 1, 1))
	if stages & BLOOM:
		for i in range(MIP_LEVELS - 1, 0, -1):
			_dispatch("up", [_sampled(2, _linear, _mips[i]), _img(3, _mips[i - 1])], _groups(_mip_sizes[i - 1]))
	_dispatch("sensor", [_img(2, _t0), _sampled(3, _linear, _mips[0]), _sampled(4, _linear, _flare),
			_sampled(5, _nearest, depth), _buffer(6, _columns), _img(7, _t1)], full)
	_dispatch("isp", [_img(2, _t1), _img(3, _t0)], full)
	_dispatch("video", [_img(2, _t0), _img(3, _history), _img(4, color)], full, false)
	_rd.compute_list_end()
	_rd.capture_timestamp("eo%d_end" % _id)

	# The GPU state (AGC, sun visibility, focus) for get_status(): one request in flight at a time (each one holds
	# staging memory until it is answered), every 10 frames; a request lost for a second is given up.
	_readback_wait -= 1
	if _readback_wait <= 0 and (_readback_pending <= 0 or _readback_pending > 120):
		_readback_wait = 10
		_readback_pending = 1
		_rd.buffer_get_data_async(_state, _on_state, 0, STATE_FLOATS * 4)
	elif _readback_pending > 0:
		_readback_pending += 1


func _on_state(data: PackedByteArray) -> void:
	_readback_pending = 0
	var f := data.to_float32_array()
	if f.size() < 8:
		return
	_status_mutex.lock()
	status.shutter = f[4]
	status.gain = f[5]
	status.sun_visibility = f[1]
	status.mean_level = f[2]
	status.focus = f[3]
	status.ambient = f[7]
	status.iris = f[8]
	_status_mutex.unlock()


func _read_timestamps() -> void:
	var begin := -1.0
	var finish := -1.0
	var b_name := "eo%d_begin" % _id
	var e_name := "eo%d_end" % _id
	for i in _rd.get_captured_timestamps_count():
		var n := _rd.get_captured_timestamp_name(i)
		if n == b_name:
			begin = _rd.get_captured_timestamp_gpu_time(i)
		elif n == e_name:
			finish = _rd.get_captured_timestamp_gpu_time(i)
	if profile_passes and begin >= 0.0:
		var passes := {}
		var last := begin
		var prefix := "eo%d_" % _id
		for i in _rd.get_captured_timestamps_count():
			var n := _rd.get_captured_timestamp_name(i)
			if n.begins_with(prefix) and n != b_name and n != e_name:
				var t := float(_rd.get_captured_timestamp_gpu_time(i))
				var key := n.substr(prefix.length())
				passes[key] = float(passes.get(key, 0.0)) + (t - last) * 1e-6
				last = t
		_status_mutex.lock()
		status.passes = passes
		_status_mutex.unlock()
	if begin >= 0.0 and finish >= begin:
		_status_mutex.lock()
		var ms := (finish - begin) * 1e-6 # ns
		status.gpu_ms = ms if not status.has("gpu_ms") else lerpf(status.gpu_ms, ms, 0.1)
		_status_mutex.unlock()


static func _groups(size: Vector2i) -> Vector3i:
	return Vector3i(ceili(size.x / 8.0), ceili(size.y / 8.0), 1)


func _dispatch(name: String, uniforms: Array, groups: Vector3i, barrier := true) -> void:
	var all: Array[RDUniform] = [_buffer(0, _params), _buffer(1, _state)]
	for u in uniforms:
		all.append(u)
	var shader: RID = _shaders[name]
	var uniform_set := UniformSetCacheRD.get_cache(shader, 0, all)
	_rd.compute_list_bind_compute_pipeline(_list, _pipelines[name])
	_rd.compute_list_bind_uniform_set(_list, uniform_set, 0)
	_rd.compute_list_dispatch(_list, groups.x, groups.y, groups.z)
	if profile_passes:
		_rd.compute_list_end()
		_rd.capture_timestamp("eo%d_%s" % [_id, name])
		_list = _rd.compute_list_begin()
	elif barrier:
		_rd.compute_list_add_barrier(_list)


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
