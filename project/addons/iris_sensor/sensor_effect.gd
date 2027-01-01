@tool
class_name SensorEffect
extends CompositorEffect
## What the image chains of Iris' cameras (EOCompositorEffect, IRCompositorEffect) have in common: compute passes on the
## camera's linear colour and depth, after the transparent pass and before tonemapping, with the same first two buffers
## in every pass (0: Params, written each frame; 1: State, which the GPU keeps and the camera reads back).
##
## A chain says which passes it has (_passes), makes its own images and dispatches the passes in _render_callback. The
## GLSL is in `shaders/*.comp` next to the chain's script: common.comp goes before every pass, and a line "#shared air" stands for
## shaders/air.glsl of this folder. What leaves the chain goes through SensorVideo. GPU resources are made on the first frame it renders
## and kept; `enabled = false` skips everything. What the main thread gives it goes through
## `_mutex`, what it answers through get_status().

## Frames after which a lost read-back of the state is asked for again.
const LOST_AFTER := 120
const READBACK_EVERY := 10

## Times each pass on the GPU (status.passes, ms): splits the work into one compute list per pass.
var profile_passes := false

## Read by the camera (render thread writes, main thread reads).
var status := {}
var _status_mutex := Mutex.new()

var _short := "sensor" # in the names of the GPU's resources and time stamps
var _rd: RenderingDevice
var _failed := false
var _shaders := {} # pass -> shader RID
var _pipelines := {} # pass -> pipeline RID
var _params := RID()
var _state := RID()
## Params and State of the passes of a group (the third word of a pass in _passes()).
var pass_buffers := {}
var video := SensorVideo.new()
var _owned: Array[RID] = [] # freed with the effect
var _list := 0

var _mutex := Mutex.new()
var _values := PackedFloat32Array()
var _reset := true
## The camera's movement since the frame before (its view space now to its view space then), and how long that took (s).
var _moved := Transform3D()
var _step := -1.0
var _old_projection := Projection()
var _last_usec := 0
var _time := 0.0
var _frame := 0
var _readback_wait := 0
var _readback_pending := 0 # frames since the request in flight was made (0: none)
var _id := 0


func _init() -> void:
	effect_callback_type = EFFECT_CALLBACK_TYPE_POST_TRANSPARENT
	access_resolved_color = true
	access_resolved_depth = true
	enabled = false
	_id = get_instance_id() % 100000


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _rd != null:
		for rid: RID in _owned + _pipelines.values() + _shaders.values():
			if rid.is_valid():
				_rd.free_rid(rid)


## The chain's passes: name -> [file in shaders/ or path (without .comp), its #defines ({} for none), group of buffers].
func _passes() -> Dictionary:
	return {}


## Makes the buffers and samplers, once the passes are compiled.
func _make_buffers() -> void:
	pass


## The state has come back from the GPU (`status` may be written: the mutex is held).
func _read_state(_values_now: PackedFloat32Array) -> void:
	pass


## Starts the GPU's state (gain control, history) again.
func reset_state() -> void:
	_mutex.lock()
	_reset = true
	_mutex.unlock()


## Before every frame, from the main thread. moved: from the camera's view space now to that of the frame before; step: seconds between.
func set_movement(moved: Transform3D, step: float) -> void:
	_mutex.lock()
	_moved = moved
	_step = step
	_mutex.unlock()


func get_status() -> Dictionary:
	_status_mutex.lock()
	var s := status.duplicate()
	_status_mutex.unlock()
	return s


# --- Passes -----------------------------------------------------------------------------------------------

## The GLSL of every pass: name -> source.
func get_sources() -> Dictionary:
	var dir := (get_script() as Script).resource_path.get_base_dir().path_join("shaders")
	var commons := {"": _read_glsl(dir, "common"), "video": _read_glsl(SHARED, "video_common")}
	var out := {}
	var passes := _passes()
	passes.merge(SensorVideo.passes())
	for name: String in passes:
		var defines := ""
		for key: String in passes[name][1]:
			defines += "#define %s %s\n" % [key, passes[name][1][key]]
		_group_of[name] = passes[name][2] if passes[name].size() > 2 else ""
		out[name] = commons[_group_of[name]] + defines + _read_glsl(dir, passes[name][0])
	return out


const SHARED := "res://addons/iris_sensor/shaders"
var _group_of := {}


static func _read_glsl(dir: String, file: String, extension := ".comp") -> String:
	var path := (file if file.begins_with("res://") else dir.path_join(file)) + extension
	var text := FileAccess.get_file_as_string(path).replace("\r\n", "\n") # git on Windows writes CRLF
	if text.is_empty():
		push_error("SensorEffect: cannot read %s" % path)
	for shared: String in ["air", "moved"]:
		if text.contains("#shared " + shared):
			text = text.replace("#shared " + shared, _read_glsl(SHARED, shared, ".glsl"))
	return text


func _compile(name: String, code: String) -> bool:
	var source := RDShaderSource.new()
	source.language = RenderingDevice.SHADER_LANGUAGE_GLSL
	source.source_compute = code
	var spirv := _rd.shader_compile_spirv_from_source(source)
	if spirv.compile_error_compute != "":
		push_error("SensorEffect: the pass %s_%s failed to compile:\n%s" % [_short, name, spirv.compile_error_compute])
		return false
	var shader := _rd.shader_create_from_spirv(spirv, "%s_%s" % [_short, name])
	if not shader.is_valid():
		return false
	_shaders[name] = shader
	_pipelines[name] = _rd.compute_pipeline_create(shader)
	return true


func _ensure_pipeline() -> bool:
	if _failed:
		return false
	if not _pipelines.is_empty():
		return true
	_rd = RenderingServer.get_rendering_device()
	if _rd == null:
		_failed = true
		return false
	var sources := get_sources()
	for name: String in sources:
		if not _compile(name, sources[name]):
			_failed = true
			return false
	_make_buffers()
	pass_buffers[""] = [_params, _state]
	video.make(self)
	return true


## Runs a pass over `groups`, in the compute list `_list`.
func _dispatch(name: String, uniforms: Array, groups: Vector3i, barrier := true) -> void:
	var first: Array = pass_buffers[_group_of[name]]
	var all: Array[RDUniform] = [_buffer(0, first[0]), _buffer(1, first[1])]
	for u: RDUniform in uniforms:
		all.append(u)
	var uniform_set := UniformSetCacheRD.get_cache(_shaders[name], 0, all)
	_rd.compute_list_bind_compute_pipeline(_list, _pipelines[name])
	_rd.compute_list_bind_uniform_set(_list, uniform_set, 0)
	_rd.compute_list_dispatch(_list, groups.x, groups.y, groups.z)
	if profile_passes:
		_rd.compute_list_end()
		_rd.capture_timestamp("%s%d_%s" % [_short, _id, name])
		_list = _rd.compute_list_begin()
	elif barrier:
		_rd.compute_list_add_barrier(_list)


func _begin_passes() -> void:
	_rd.capture_timestamp("%s%d_begin" % [_short, _id])
	_list = _rd.compute_list_begin()


## Ends the frame's passes, and asks for the first `state_bytes` of the state every few frames: one request in flight at a
## time (each one holds staging memory until it is answered); one lost for a second is given up.
func _end_passes(state_bytes: int) -> void:
	_rd.compute_list_end()
	_rd.capture_timestamp("%s%d_end" % [_short, _id])
	_readback_wait -= 1
	if _readback_wait <= 0 and (_readback_pending <= 0 or _readback_pending > LOST_AFTER):
		_readback_wait = READBACK_EVERY
		_readback_pending = 1
		_rd.buffer_get_data_async(_state, _on_state, 0, state_bytes)
	elif _readback_pending > 0:
		_readback_pending += 1


func _on_state(data: PackedByteArray) -> void:
	_readback_pending = 0
	_status_mutex.lock()
	_read_state(data.to_float32_array())
	_status_mutex.unlock()


## Counts the frame and its time; seconds since the one before.
func _advance() -> float:
	var now := Time.get_ticks_usec()
	var dt := clampf((now - _last_usec) * 1e-6, 0.0, 0.25) if _last_usec > 0 else 1.0 / 60.0
	if _step > 0.0:
		dt = minf(_step, 0.25) # (the sensor's own time: the same in a film whose frames take longer)
	_last_usec = now
	_time += dt
	_frame += 1
	return dt


## status.gpu_ms (and .passes) from the last frame whose times are known.
func _read_timestamps() -> void:
	var prefix := "%s%d_" % [_short, _id]
	var begin := -1
	var last := 0
	var passes := {}
	for i in _rd.get_captured_timestamps_count():
		var name := _rd.get_captured_timestamp_name(i)
		if not name.begins_with(prefix):
			continue
		var at := _rd.get_captured_timestamp_gpu_time(i)
		match name.substr(prefix.length()):
			"begin":
				begin = at
			"end":
				if begin >= 0 and at >= begin:
					_status_mutex.lock()
					var ms := (at - begin) * 1e-6 # ns
					status.gpu_ms = ms if not status.has("gpu_ms") else lerpf(status.gpu_ms, ms, 0.1)
					if not passes.is_empty():
						status.passes = passes
					_status_mutex.unlock()
			var step:
				passes[step] = float(passes.get(step, 0.0)) + (at - last) * 1e-6
		last = at


## From the view space of this frame to the clip space of the one before, as the 16 numbers of a mat4.
func _to_previous(projection: Projection) -> PackedFloat32Array:
	if _old_projection == Projection():
		_old_projection = projection
	var out := floats(_old_projection * Projection(_moved))
	_old_projection = projection
	return out


static func floats(m: Projection) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for c in 4:
		var column: Vector4 = m[c]
		out.append_array([column.x, column.y, column.z, column.w])
	return out


# --- Resources --------------------------------------------------------------------------------------------

func _own(rid: RID) -> RID:
	_owned.append(rid)
	return rid


func _release(rid: RID) -> void:
	_owned.erase(rid)
	if rid.is_valid():
		_rd.free_rid(rid)


func _sampler(filter: RenderingDevice.SamplerFilter) -> RID:
	var s := RDSamplerState.new()
	s.mag_filter = filter
	s.min_filter = filter
	s.repeat_u = RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE
	s.repeat_v = RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE
	return _own(_rd.sampler_create(s))


## A cleared image the passes read and write.
func _image(size: Vector2i, name: String, data_format: RenderingDevice.DataFormat) -> RID:
	var format := RDTextureFormat.new()
	format.format = data_format
	format.width = maxi(size.x, 1)
	format.height = maxi(size.y, 1)
	format.usage_bits = RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT \
			| RenderingDevice.TEXTURE_USAGE_CAN_UPDATE_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_TO_BIT
	var rid := _rd.texture_create(format, RDTextureView.new())
	_rd.set_resource_name(rid, "%s_%s" % [_short, name])
	_rd.texture_clear(rid, Color(0, 0, 0, 0), 0, 1, 0, 1)
	return _own(rid)


## Work groups of 8 x 8 for an image.
static func _groups(size: Vector2i) -> Vector3i:
	return Vector3i(ceili(size.x / 8.0), ceili(size.y / 8.0), 1)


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
