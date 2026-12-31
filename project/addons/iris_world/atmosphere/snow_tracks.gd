class_name SnowTracks
extends Node
## Tracks in the snow of GroundWeather: where wheels have rolled and feet have stepped, the snow is pressed down. New snow
## fills them again, and with the snow they go.
##
## Whoever moves over the ground tells GroundWeather.press_snow(). The newest marks (MOST) are kept with their place on the Earth;
## a picture from above of those within METRES / 2 of the camera (3 cm a pixel) is what the materials of the tiles read.

const SIZE := 2048
const METRES := 64.0
const MOST := 6144
## Snow that hides a track (m).
const FILLS := 0.05
## The camera moves so far (m) before the picture is taken around its new place.
const MOVES := 10.0

const SHADER := """shader_type spatial;
render_mode unshaded, blend_mix, depth_test_disabled, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
varying flat vec4 mark; // kind (0: a tyre, 1: a shoe), length and width (m), how deep it still is

void vertex() {
	mark = INSTANCE_CUSTOM;
}

void fragment() {
	vec2 p = (UV - 0.5) * mark.zy; // across, along (m)
	float pressed;
	if (mark.x < 0.5) {
		float side = abs(p.x) / (mark.z * 0.5);
		pressed = 1.0 - smoothstep(0.62, 0.95, side);
		// The blocks of the tread
		pressed *= 0.86 + 0.14 * smoothstep(-0.2, 0.2, sin((p.y + abs(p.x) * 0.8) * 70.0));
	} else {
		// Ball and heel of a shoe
		vec2 q = p / vec2(mark.z, mark.y);
		float ball = length((q - vec2(0.0, -0.16)) / vec2(0.46, 0.32));
		float heel = length((q - vec2(0.0, 0.30)) / vec2(0.36, 0.18));
		pressed = 1.0 - smoothstep(0.75, 1.0, min(ball, heel));
	}
	ALBEDO = vec3(1.0);
	ALPHA = pressed * mark.w;
}
"""

var _marks: Array[Dictionary] = [] # the newest last: e (ECEF), x (along, ECEF axes), l, w, kind, snow (fallen when it was made)
var _multi: MultiMesh
var _viewport: SubViewport
var _shown := 0 # how many of the instances stand for marks around `_middle`
var _middle := PackedFloat64Array() # Earth-centred
var _axes := Basis.IDENTITY # of the picture, in Earth-centred axes
var _fallen_drawn := 0.0
static var _mesh: PlaneMesh


func _ready() -> void:
	_viewport = SubViewport.new()
	_viewport.name = "Tracks"
	_viewport.size = Vector2i(SIZE, SIZE)
	_viewport.own_world_3d = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_viewport.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	_viewport.positional_shadow_atlas_size = 0
	_viewport.gui_disable_input = true
	_viewport.set_meta(&"own_render_settings", true)
	var eye := Camera3D.new()
	eye.projection = Camera3D.PROJECTION_ORTHOGONAL
	eye.size = METRES
	eye.near = 0.1
	eye.far = 20.0
	eye.transform = Transform3D(Basis(Vector3.RIGHT, Vector3.FORWARD, Vector3.UP), Vector3(0, 10, 0))
	eye.environment = Environment.new()
	eye.environment.background_mode = Environment.BG_COLOR
	eye.environment.background_color = Color.BLACK
	eye.environment.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	_viewport.add_child(eye)
	_multi = MultiMesh.new()
	_multi.transform_format = MultiMesh.TRANSFORM_3D
	_multi.use_custom_data = true
	if _mesh == null:
		_mesh = PlaneMesh.new()
		_mesh.size = Vector2.ONE
		var material := ShaderMaterial.new()
		material.shader = Shader.new()
		material.shader.code = SHADER
		_mesh.material = material
	_multi.mesh = _mesh
	_multi.instance_count = MOST
	_multi.visible_instance_count = 0
	var all := MultiMeshInstance3D.new()
	all.multimesh = _multi
	all.custom_aabb = AABB(Vector3(-METRES, -5, -METRES), Vector3(METRES, 5, METRES) * 2.0)
	_viewport.add_child(all)
	add_child(_viewport)
	eye.current = true


func is_empty() -> bool:
	return _marks.is_empty()


func clear() -> void:
	_marks.clear()
	_middle = PackedFloat64Array()
	_multi.visible_instance_count = 0
	_shown = 0


## A mark in the snow. `at` (ECEF) its middle, `along` its direction (ECEF axes), `fallen` the snow that has fallen so far (m).
func add(at: PackedFloat64Array, along: Vector3, length: float, width: float, shoe: bool, fallen: float) -> void:
	if _marks.size() >= MOST:
		_marks = _marks.slice(MOST / 8)
		_middle = PackedFloat64Array() # all again
	_marks.append({"e": at, "x": along, "l": length, "w": width, "shoe": shoe, "snow": fallen})
	if not _middle.is_empty() and _put(_shown, _marks[-1], fallen):
		_shown += 1
		_multi.visible_instance_count = _shown
		_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


## Draws what is missing around the eye (ECEF). Returns whether there is a picture.
func update(eye: PackedFloat64Array, up_turn: Basis, fallen: float) -> bool:
	if _marks.is_empty():
		return false
	var moved := INF
	if not _middle.is_empty():
		moved = Vector3(eye[0] - _middle[0], eye[1] - _middle[1], eye[2] - _middle[2]).length()
	if moved > MOVES or fallen - _fallen_drawn > FILLS / 20.0 or fallen < _fallen_drawn:
		_middle = eye.duplicate()
		_axes = up_turn
		_fallen_drawn = fallen
		while not _marks.is_empty() and fallen - float(_marks[0].snow) > FILLS:
			_marks.pop_front()
		_shown = 0
		for mark in _marks:
			if _put(_shown, mark, fallen):
				_shown += 1
		_multi.visible_instance_count = _shown
		_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	return true


func _put(i: int, mark: Dictionary, fallen: float) -> bool:
	var e: PackedFloat64Array = mark.e
	var to_picture := _axes.inverse()
	var p := to_picture * Vector3(e[0] - _middle[0], e[1] - _middle[1], e[2] - _middle[2])
	if absf(p.x) > METRES * 0.5 or absf(p.z) > METRES * 0.5 or absf(p.y) > 60.0:
		return false
	var along := to_picture * (mark.x as Vector3)
	along.y = 0.0
	along = along.normalized() if along.length_squared() > 1e-6 else Vector3.FORWARD
	_multi.set_instance_transform(i, Transform3D(Basis(along.cross(Vector3.UP) * float(mark.w), Vector3.UP, -along * float(mark.l)), Vector3(p.x, 0.0, p.z)))
	_multi.set_instance_custom_data(i, Color(1.0 if mark.shoe else 0.0, mark.l, mark.w, clampf(1.0 - (fallen - float(mark.snow)) / FILLS, 0.0, 1.0)))
	return true


## The middle (ECEF) and the axes of the picture.
func place() -> Dictionary:
	return {"ecef": _middle, "axes": _axes}


func picture() -> RID:
	return RenderingServer.viewport_get_texture(_viewport.get_viewport_rid())
