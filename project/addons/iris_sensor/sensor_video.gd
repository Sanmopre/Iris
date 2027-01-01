class_name SensorVideo
extends RefCounted
## The video that leaves a camera (shaders/video_common.comp): an old composite line, and a block codec with its decoder in the loop, as
## the pictures of real turrets and drones reach whoever watches them. Part of a SensorEffect, which runs it after the passes of its
## own. Its settings are a dictionary, the section `video` or `line` of a profile (see SETTINGS).

## The keys of a profile, with what they are when left out (nothing happens then).
##   bitrate_mbps   of the encoder; 0: the quantiser stays at `quantiser`, whatever it costs
##   quantiser      2 (fine) .. 62 (coarse); 0 with no bitrate: no codec
##   gop            frames from one complete one to the next (the picture "breathes" in this rhythm)
##   deblocking     0 (MPEG-2: the blocks show) .. 1 (H.264)
##   line_blur_px   bandwidth of an analogue line, as a blur along it (px, 1 sigma); 0: no line
##   line_ringing   echo after edges
##   line_jitter_px lines that start late (px, 1 sigma)
##   line_noise     noise of the line (of full scale)
const SETTINGS := {
	"bitrate_mbps": 0.0, "quantiser": 0.0, "gop": 15.0, "deblocking": 0.0,
	"line_blur_px": 0.0, "line_ringing": 0.0, "line_jitter_px": 0.0, "line_noise": 0.0,
}
const HALF := RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT
const PARAM_BYTES := 20 * 4
const STATE_BYTES := (6 + 2 * 33000) * 4

## The coded picture (gamma corrected, 0..1) that the sensor's chain writes and this reads.
var picture := RID()

var _fx: SensorEffect
var _params := RID()
var _state := RID()
var _linear := RID()
var _line := RID()
var _field := RID()
var _now := RID()
var _kept := RID()
var _decoded: Array[RID] = [RID(), RID()]
var _quarter: Array[RID] = [RID(), RID()]
var _turn := 0
var _since_whole := 0
var _frames := 0
var _first := true
var _size := Vector2i.ZERO


static func passes() -> Dictionary:
	var out := {}
	for pass_name: String in ["analog", "split", "search", "codec", "rate", "present", "again"]:
		out["video_" + pass_name] = ["res://addons/iris_sensor/shaders/" + pass_name, {}, "video"]
	out["video_present_coded"] = ["res://addons/iris_sensor/shaders/present", {"CODED": "1"}, "video"]
	return out


func make(fx: SensorEffect) -> void:
	_fx = fx
	_params = fx._own(fx._rd.storage_buffer_create(PARAM_BYTES))
	_state = fx._own(fx._rd.storage_buffer_create(STATE_BYTES))
	_linear = fx._sampler(RenderingDevice.SAMPLER_FILTER_LINEAR)
	fx.pass_buffers["video"] = [_params, _state]


## The next frame is coded by itself (a cut, a new profile).
func reset() -> void:
	_first = true


## Images for this size. True if they are new (there is nothing to hold yet).
func ensure(size: Vector2i) -> bool:
	if size == _size and picture.is_valid():
		return false
	for rid in [picture, _line, _field, _now, _kept] + _decoded + _quarter:
		if rid.is_valid():
			_fx._release(rid)
	_size = size
	picture = _fx._image(size, "picture", HALF)
	_line = _fx._image(size, "line", HALF)
	_field = _fx._image(size, "field", HALF)
	_now = _fx._image(size, "luma", HALF)
	_kept = _fx._image(size, "kept", HALF)
	var quarter := (size + Vector2i(3, 3)) / 4
	for i in 2:
		_decoded[i] = _fx._image(size, "decoded%d" % i, HALF)
		_quarter[i] = _fx._image(quarter, "quarter%d" % i, RenderingDevice.DATA_FORMAT_R32_SFLOAT)
	_first = true
	return true


## Before the compute list of the frame is begun. fps: of the camera's frames; interlaced: two fields.
func prepare(settings: Dictionary, line_on: bool, codec_on: bool, interlaced: bool, fps: float, seed: int) -> Dictionary:
	var s := func(key: String) -> float: return float(settings.get(key, SETTINGS[key]))
	var plan := {
		"line": line_on and (s.call("line_blur_px") > 0.0 or s.call("line_noise") > 0.0 or s.call("line_jitter_px") > 0.0) or interlaced,
		"codec": codec_on and (s.call("bitrate_mbps") > 0.0 or s.call("quantiser") > 0.0),
	}
	_frames += 1
	_since_whole += 1
	var whole: bool = _first or _since_whole >= int(s.call("gop"))
	if whole:
		_since_whole = 0
	if _first:
		var start := PackedByteArray()
		start.resize(STATE_BYTES)
		start.encode_float(0, maxf(s.call("quantiser"), 12.0))
		_fx._rd.buffer_update(_state, 0, STATE_BYTES, start)
	_first = false
	var q: float = s.call("quantiser")
	var k := 1.0 if line_on else 0.0
	var values := PackedFloat32Array([
		_size.x, _size.y, 1.0 / _size.x, 1.0 / _size.y,
		s.call("line_blur_px") * k, s.call("line_ringing") * k, s.call("line_jitter_px") * k, s.call("line_noise") * k,
		1.0 if interlaced else 0.0, float(_frames & 1), float(_frames % 65536), float(seed),
		s.call("bitrate_mbps") * 1.0e6 / maxf(fps, 1.0), q if q > 0.0 else 12.0, s.call("gop"), s.call("deblocking"),
		1.0 if whole else 0.0, 0.0, 0.0, 0.0,
	]).to_byte_array()
	_fx._rd.buffer_update(_params, 0, values.size(), values)
	return plan


## The picture, through the line and the codec, to `color`.
func run(plan: Dictionary, color: RID) -> void:
	var groups := SensorEffect._groups(_size)
	var from := picture
	if plan.line:
		_fx._dispatch("video_analog", [SensorEffect._sampled(2, _linear, from), SensorEffect._img(3, _field), SensorEffect._img(4, _line)], groups)
		from = _line
	if not plan.codec:
		_fx._dispatch("video_present", [SensorEffect._img(2, from), SensorEffect._img(3, _kept), SensorEffect._img(4, color)], groups)
		return
	var old := _turn
	_turn = 1 - _turn
	var blocks := Vector3i(ceili(_size.x / 16.0), ceili(_size.y / 16.0), 1)
	_fx._dispatch("video_split", [SensorEffect._img(2, from), SensorEffect._img(3, _now), SensorEffect._img(4, _quarter[_turn])], groups)
	_fx._dispatch("video_search", [SensorEffect._img(2, _now), SensorEffect._img(3, _decoded[old]), SensorEffect._img(4, _quarter[_turn]),
			SensorEffect._img(5, _quarter[old])], blocks)
	_fx._dispatch("video_codec", [SensorEffect._img(2, _now), SensorEffect._img(3, _decoded[old]), SensorEffect._img(4, _decoded[_turn])], blocks)
	_fx._dispatch("video_rate", [], Vector3i.ONE)
	_fx._dispatch("video_present_coded", [SensorEffect._img(2, _decoded[_turn]), SensorEffect._img(3, _kept), SensorEffect._img(4, color)], groups)


## The picture shown last, again (between the frames of a slow camera, behind a shutter).
func again(color: RID) -> void:
	_fx._dispatch("video_again", [SensorEffect._img(2, _kept), SensorEffect._img(3, color)], SensorEffect._groups(_size))
