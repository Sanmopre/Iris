@tool
class_name EOCompositorEffect
extends SensorEffect
## The EO image pipeline (shaders/*.comp) on the camera's linear HDR colour and depth. Driven by an EOSensor, which hands
## it the frame's values (set_frame) from the main thread. A change of render size re-creates only the images.

var _linear := RID()
var _nearest := RID()
var _columns := RID()
var _t0 := RID()
var _t1 := RID()
var _flare := RID()
var _mips: Array[RID] = []
var _mip_sizes: Array[Vector2i] = []
var _size := Vector2i.ZERO

var _flags := PackedInt32Array([0, 0, 0, 0])
var _out := {}

const FORMAT := RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT
const MIP_LEVELS := 6
const MAX_COLUMNS := 4096
const STATE_FLOATS := 16
## Stage bits (EOSensor.STAGES order)
const GEOMETRY := 1 << 0
const COMPRESSION := 1 << 24
const INTERLACING := 1 << 25
const ANALOGUE := 1 << 27
const BLUR_STAGES := (1 << 3) | (1 << 4) | (1 << 5) # turbulence, blur, depth of field
const BLOOM := 1 << 10
const GHOSTS := 1 << 12
const SMEAR := 1 << 14


func _init() -> void:
	super()
	_short = "eo"


func _passes() -> Dictionary:
	return {
		"probe": ["probe", {}], "optics": ["optics", {}],
		"blur_h": ["blur", {"DIR": "ivec2(1, 0)"}], "blur_v": ["blur", {"DIR": "ivec2(0, 1)"}],
		"down": ["down", {}], "up": ["up", {}], "flare": ["flare", {}], "columns": ["columns", {}],
		"meter": ["meter", {}], "sensor": ["sensor", {}], "isp": ["isp", {}], "video": ["video", {}],
	}


func _make_buffers() -> void:
	_linear = _sampler(RenderingDevice.SAMPLER_FILTER_LINEAR)
	_nearest = _sampler(RenderingDevice.SAMPLER_FILTER_NEAREST)
	_params = _own(_rd.storage_buffer_create(_params_bytes()))
	_state = _own(_rd.storage_buffer_create(STATE_FLOATS * 4))
	_columns = _own(_rd.storage_buffer_create(MAX_COLUMNS * 4))


## Values for the next frames (EOSensor). flags: stage bits, seed, ghost count; values: Params from sun_view on; out: the settings of
## SensorVideo.
func set_frame(flags: int, seed: int, ghost_count: int, values: PackedFloat32Array, out := {}) -> void:
	_mutex.lock()
	_out = out
	_flags = PackedInt32Array([flags, seed, 0, ghost_count])
	_values = values
	_mutex.unlock()


static func _params_bytes() -> int:
	# 2 mat4 + size + frame + flags + 23 vec4 + 16 ghost vec4
	return (16 + 16 + 4 + 4 + 4 + (24 + 16) * 4) * 4


func _free_images() -> void:
	for rid in [_t0, _t1, _flare] + _mips:
		_release(rid)
	_mips.clear()
	_mip_sizes.clear()
	_t0 = RID()
	_t1 = RID()
	_flare = RID()


func _ensure_images(size: Vector2i) -> void:
	if size == _size and _t0.is_valid():
		return
	_free_images()
	_size = size
	_t0 = _image(size, "a", FORMAT)
	_t1 = _image(size, "b", FORMAT)
	for i in MIP_LEVELS:
		var s := Vector2i(maxi(ceili(size.x / pow(2.0, i + 1)), 1), maxi(ceili(size.y / pow(2.0, i + 1)), 1))
		_mip_sizes.append(s)
		_mips.append(_image(s, "level%d" % (i + 1), FORMAT))
	_flare = _image(_mip_sizes[1], "flare", FORMAT)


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
	var out := _out
	var reset := _reset
	_reset = false
	_mutex.unlock()
	if values.is_empty():
		return
	_read_timestamps()
	_ensure_images(size)
	video.ensure(size)
	if reset:
		video.reset()
		var init := _initial_state()
		_rd.buffer_update(_state, 0, init.size(), init)

	var dt := _advance()
	var px_scale := float(size.y) / maxf(values[values.size() - 1], 1.0) # internal px per sensor px
	var projection := scene_data.get_view_projection(0)
	var head := floats(projection.inverse())
	head.append_array(_to_previous(projection))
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
	var plan := video.prepare(out, stages & ANALOGUE, stages & COMPRESSION, stages & INTERLACING, 1.0 / maxf(dt, 1e-3), flags[1])
	_begin_passes()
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
	_dispatch("video", [_img(2, _t0), _img(3, video.picture)], full)
	video.run(plan, color)
	_end_passes(STATE_FLOATS * 4)


func _read_state(f: PackedFloat32Array) -> void:
	if f.size() < 9:
		return
	status.shutter = f[4]
	status.gain = f[5]
	status.sun_visibility = f[1]
	status.mean_level = f[2]
	status.focus = f[3]
	status.range = f[3]
	status.ambient = f[7]
	status.iris = f[8]
