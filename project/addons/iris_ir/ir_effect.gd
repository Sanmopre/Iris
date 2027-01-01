@tool
class_name IRCompositorEffect
extends SensorEffect
## The IR camera's image chain on the GPU (shaders/*.comp): radiance at the aperture from the thermal twins, optics,
## detector, AGC and display. Its settings come from IRSensor.set_frame() each frame (any thread may read them).

var _nearest := RID()
var _a := RID()
var _b := RID()
var _counts := RID()
var _low := RID()
var _history := RID()
var _tiles := RID()
var _linear := RID()
var _size := Vector2i.ZERO

var _flags := PackedInt32Array([0, 0, 0, 0])
var _seed := 1
var _out := {}

const FORMAT := RenderingDevice.DATA_FORMAT_R32G32B32A32_SFLOAT
const STATE_BYTES := (16 + 1024 + 1024) * 4
const PARAM_FLOATS := 16 + 16 + 16 + 4 + 4 + 4 + VALUE_FLOATS
## Params from `band` on: band, sky, up, air, heights, optics, detector, adc, agc, manual, view, reticle, turb, moving, around, shape
const VALUE_FLOATS := 16 * 4
const OPTICS := 2
const DDE := 11
const TURBULENCE := 14
const MOTION := 15
const LOCAL := 16
const TILES := 8 * 6


func _init() -> void:
	super()
	_short = "ir"


func _passes() -> Dictionary:
	return {
		"radiance": ["radiance", {}],
		"shake": ["shake", {}],
		"blur_h": ["blur", {"DIR": "ivec2(1, 0)", "SIGMA": "P.optics.x", "AIR": "1"}],
		"blur_v": ["blur", {"DIR": "ivec2(0, 1)", "SIGMA": "P.optics.x", "AIR": "1"}],
		"lp_h": ["blur", {"DIR": "ivec2(1, 0)", "SIGMA": "P.shape.y"}],
		"lp_v": ["blur", {"DIR": "ivec2(0, 1)", "SIGMA": "P.shape.y"}],
		"tiles": ["tiles", {}], "tile_lut": ["tile_lut", {}],
		"detector": ["detector", {}], "histogram": ["histogram", {}], "agc": ["agc", {}], "display": ["display", {}],
	}


func _make_buffers() -> void:
	_nearest = _sampler(RenderingDevice.SAMPLER_FILTER_NEAREST)
	_linear = _sampler(RenderingDevice.SAMPLER_FILTER_LINEAR)
	var none := PackedByteArray()
	none.resize(TILES * 64 * 2 * 4)
	_tiles = _own(_rd.storage_buffer_create(none.size(), none))
	_params = _own(_rd.storage_buffer_create(PARAM_FLOATS * 4))
	var zero := PackedByteArray()
	zero.resize(STATE_BYTES)
	_state = _own(_rd.storage_buffer_create(STATE_BYTES, zero))


## stages: bit mask (IRSensor.STAGES order); view 0 sensor, 1 temperature, 2 emissivity; hold: keep the last
## image (shutter closed, or between frames of a slow sensor); values: the Params from `band` on (VALUE_FLOATS);
## out: the settings of SensorVideo, with `line_on`, `codec_on` and `interlaced`.
func set_frame(stages: int, palette: int, view: int, hold: bool, seed: int, values: PackedFloat32Array, out := {}) -> void:
	_mutex.lock()
	_out = out
	_flags = PackedInt32Array([stages, palette, view, 1 if hold else 0])
	_seed = seed
	_values = values
	_mutex.unlock()


func _ensure_images(size: Vector2i) -> void:
	if size == _size and _a.is_valid():
		return
	for rid in [_a, _b, _counts, _low, _history]:
		_release(rid)
	_size = size
	_a = _image(size, "radiance", FORMAT)
	_b = _image(size, "temp", FORMAT)
	_counts = _image(size, "counts", FORMAT)
	_low = _image(size, "low", FORMAT)
	_history = _image(size, "history", FORMAT)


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
	var out := _out
	var reset := _reset
	_reset = false
	_mutex.unlock()
	if values.size() < VALUE_FLOATS:
		return
	_read_timestamps()
	_ensure_images(size)
	var fresh := video.ensure(size)
	var color := buffers.get_color_layer(0)
	if flags[3] != 0 and not fresh and not reset and _frame > 0:
		_begin_passes()
		video.again(color)
		_end_passes(16 * 4)
		return
	if reset:
		_rd.texture_clear(_history, Color(0, 0, 0, 0), 0, 1, 0, 1)
		var zero := PackedByteArray()
		zero.resize(STATE_BYTES)
		_rd.buffer_update(_state, 0, STATE_BYTES, zero)
		video.reset()
	var dt := _advance()

	var projection := scene_data.get_view_projection(0)
	var head := floats(projection.inverse())
	head.append_array(_to_previous(projection))
	var cam := scene_data.get_cam_transform()
	for v in [cam.basis.x, cam.basis.y, cam.basis.z]:
		head.append_array([v.x, v.y, v.z, 0.0])
	head.append_array([cam.origin.x, cam.origin.y, cam.origin.z, 1.0])
	head.append_array([size.x, size.y, 1.0 / size.x, 1.0 / size.y, _time, dt, _frame, seed])
	var bytes := head.to_byte_array() + flags.to_byte_array() + values.to_byte_array()
	bytes.resize(PARAM_FLOATS * 4)
	_rd.buffer_update(_params, 0, bytes.size(), bytes)

	var stages: int = flags[0]
	var depth := buffers.get_depth_layer(0)
	var full := _groups(size)
	var plan := video.prepare(out, out.get("line_on", true), out.get("codec_on", true), out.get("interlaced", false), 1.0 / maxf(dt, 1e-3), seed)
	_begin_passes()
	_dispatch("radiance", [_img(2, color), _sampled(3, _nearest, depth), _img(4, _a)], full)
	if stages & ((1 << TURBULENCE) | (1 << MOTION)):
		_dispatch("shake", [_sampled(2, _linear, _a), _img(3, _b)], full)
		var shaken := _b
		_b = _a
		_a = shaken
	if stages & (1 << OPTICS):
		_dispatch("blur_h", [_img(2, _a), _img(3, _b)], full)
		_dispatch("blur_v", [_img(2, _b), _img(3, _a)], full)
	_dispatch("detector", [_img(2, _a), _img(3, _history), _img(4, _counts)], full)
	if stages & (1 << DDE):
		_dispatch("lp_h", [_img(2, _counts), _img(3, _b)], full)
		_dispatch("lp_v", [_img(2, _b), _img(3, _low)], full)
	_dispatch("histogram", [_img(2, _counts)], Vector3i(ceili(size.x / 16.0), ceili(size.y / 16.0), 1))
	_dispatch("agc", [], Vector3i(1, 1, 1))
	if stages & (1 << LOCAL) and values[VALUE_FLOATS - 2] > 0.0:
		_dispatch("tiles", [_img(2, _counts), _buffer(3, _tiles)], Vector3i(ceili(size.x / 16.0), ceili(size.y / 16.0), 1))
		_dispatch("tile_lut", [_buffer(2, _tiles)], Vector3i(TILES, 1, 1))
	_dispatch("display", [_img(2, _counts), _img(3, _low), _buffer(4, _tiles), _img(5, video.picture)], full)
	video.run(plan, color)
	_end_passes(16 * 4)


func _read_state(f: PackedFloat32Array) -> void:
	if f.size() < 4:
		return
	status.agc_lo_counts = f[0]
	status.agc_hi_counts = f[1]
	status.frames = f[2]
	status.range = f[3] if f[3] < 1.0e6 else 0.0
