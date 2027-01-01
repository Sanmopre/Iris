extends SceneTree
## Smoke, steam, dust, flames and grass in infrared cameras (addons/iris_ir/shaders/ir_seen.gdshaderinc):
##   godot --path project -s res://tests/test_ir_effects.gd
## Every shader of an effect says what infrared cameras see of it. With a window (a software renderer is enough) also what they do
## see: warm smoke over the wall and the sky behind it, how clear smoke is, flames, all effect shaders compiled.

## Where effects live. A shader there that is translucent needs a line with INFRARED.
const FOLDERS := ["res://scripts/entities", "res://scripts/weather", "res://addons/iris_world/water"]
## Without one, and why not.
const WITHOUT := {
	"ocean.gdshader": "opaque: a twin", "realistic_water.gdshader": "opaque: a twin", "realistic_water_far.gdshader": "opaque: a twin",
	"wake.gdshader": "draws the height of the waves, in no camera",
	"vehicle.gdshader": "opaque: a twin", "vehicle_glass.gdshader": "a pane: a twin", "vehicle_contact.gdshader": "a shadow: ir_ignore",
	"vehicle_halo.gdshader": "glare: ir_ignore",
}

const TEST := """shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, specular_disabled;
#include "res://addons/iris_ir/shaders/ir_seen.gdshaderinc"
uniform vec2 look = vec2(1.0, 0.0);
uniform float cover = 0.8;
void fragment() {
	ALPHA = cover;
	ALBEDO = vec3(0.5);
	INFRARED(VERTEX, look.x, look.x, look.y)
}
"""
const FLAME := """shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled;
#include "res://addons/iris_ir/shaders/ir_seen.gdshaderinc"
void fragment() {
	ALBEDO = vec3(0.1);
	INFRARED_FLAME(VERTEX, 0.5, 1200.0)
}
"""

class Errors extends Logger:
	var count := 0
	func _log_error(_function: String, _file: String, _line: int, _code: String, _rationale: String, _editor_notify: bool, type: int, _backtraces: Array[ScriptBacktrace]) -> void:
		if type != ERROR_TYPE_WARNING:
			count += 1

var _failures := 0


func check(ok: bool, what: String) -> void:
	print("  ", "ok  " if ok else "FAIL", " ", what)
	if not ok:
		_failures += 1


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var shaders := _said()
	if DisplayServer.get_name() != "headless":
		await _seen(shaders)
	print("%s: %d failure(s)" % ["PASSED" if _failures == 0 else "FAILED", _failures])
	quit(1 if _failures > 0 else 0)


## Every shader of an effect says it. Returns those.
func _said() -> PackedStringArray:
	var silent := PackedStringArray()
	var found := PackedStringArray()
	for folder in FOLDERS:
		for path in _shaders_in(folder):
			var code := FileAccess.get_file_as_string(path)
			if WITHOUT.has(path.get_file()):
				continue
			if RegEx.create_from_string("\\n\\s*INFRARED(_\\w+)?\\b").search(code) == null:
				silent.append(path.get_file())
			else:
				found.append(path)
	check(found.size() >= 14, "%d shaders of effects say what infrared cameras see" % found.size())
	check(silent.is_empty(), "none is left out%s" % ("" if silent.is_empty() else ": " + ", ".join(silent) + " (see ir_seen.gdshaderinc)"))
	check(IRMaterials.row_of("snow") == IRMaterials.new().row("snow"), "rows of materials")
	check(IrisFx.EFFECT_LAYERS == IrisFx.PARTICLE_LAYER | IRScene.TWIN_LAYER, "the layer infrared cameras draw")
	return found


func _shaders_in(folder: String) -> PackedStringArray:
	var out := PackedStringArray()
	for file in ResourceLoader.list_directory(folder):
		if file.ends_with("/"):
			out.append_array(_shaders_in(folder.path_join(file)))
		elif file.ends_with(".gdshader"):
			out.append(folder.path_join(file))
	return out


func _seen(shaders: PackedStringArray) -> void:
	# A wall fills the left half; on the right there is sky
	var wall := MeshInstance3D.new()
	wall.mesh = BoxMesh.new()
	wall.mesh.size = Vector3(20.0, 40.0, 0.5)
	wall.position = Vector3(-10.0, 0.0, -12.0)
	root.add_child(wall)
	var cloud := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(40.0, 40.0)
	cloud.mesh = quad
	cloud.position = Vector3(0.0, 0.0, -6.0)
	cloud.layers = IrisFx.EFFECT_LAYERS
	cloud.visible = false
	root.add_child(cloud)
	var smoke := ShaderMaterial.new()
	smoke.shader = Shader.new()
	smoke.shader.code = TEST
	var flame := ShaderMaterial.new()
	flame.shader = Shader.new()
	flame.shader.code = FLAME
	var c := _camera("lwir_uncooled_640")
	var none := await _picture(c, 40)
	cloud.visible = true
	cloud.material_override = smoke
	smoke.set_shader_parameter(&"look", Vector2(1.0, 15.0))
	var warm := await _picture(c)
	smoke.set_shader_parameter(&"look", Vector2(1.0, 0.0))
	var cool := await _picture(c)
	smoke.set_shader_parameter(&"look", Vector2(0.08, 0.0))
	var thin := await _picture(c)
	cloud.material_override = flame
	var burning := await _picture(c)
	print("  wall, sky: %s, warm smoke %s, smoke like the air %s, thin %s, flames %s" % [none, warm, cool, thin, burning])
	check(none.x > none.y + 0.05, "the wall is brighter than the sky")
	check(warm.x > none.x + 0.02 and warm.y > none.y + 0.05, "warm smoke shows in front of both")
	check(absf(warm.x - warm.y) < absf(none.x - none.y) * 0.5, "  and hides most of the difference between them")
	check(cool.y > none.y + 0.03 and cool.y < warm.y, "smoke of the air's temperature still shows before the cold sky")
	check(thin.y - none.y < (cool.y - none.y) * 0.4, "fine smoke is nearly clear there")
	check(burning.x > 0.95 and burning.y > 0.95, "flames are white")
	# Flood water, stood on its edge in front of both
	cloud.visible = false
	var flood := ShaderMaterial.new()
	flood.shader = load("res://addons/iris_world/water/flood/flood_water.gdshader")
	flood.set_shader_parameter(&"levels", ImageTexture.create_from_image(Image.create_empty(4, 4, false, Image.FORMAT_RGBF)))
	for p: Array in [[&"mesh_center", Vector3(0.0, 0.0, -6.0)], [&"mesh_up", Vector3.BACK], [&"map_south", Vector3.DOWN], [&"ir_row", IRMaterials.row_of("water")]]:
		flood.set_shader_parameter(p[0], p[1])
	var job := {m = 32, levels = 2, spacing = 1.0}
	Ocean._ring_job(job)
	var water := Ocean.ring_mesh(job, flood)
	water.layers = FloodWater.IR_LAYERS
	water.visible = true
	root.add_child(water)
	var wet := await _picture(c)
	water.free()
	print("  flood water %s" % wet)
	check(wet.y > none.y + 0.05 and absf(wet.x - wet.y) < 0.05, "flood water hides the wall and the sky")
	# All of them compile
	var log := Errors.new()
	OS.add_logger(log)
	for path in shaders:
		log.count = 0
		var material := ShaderMaterial.new()
		material.shader = load(path)
		cloud.material_override = material
		for i in 2:
			await process_frame
		check(log.count == 0, "%s compiles" % path.get_file())
	OS.remove_logger(log)
	cloud.free()
	wall.free()


func _camera(profile: String) -> Dictionary:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(160, 128)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var camera := Camera3D.new()
	viewport.add_child(camera)
	camera.rotation_degrees.x = 12.0
	var sensor := IRSensor.new()
	sensor.camera = camera
	root.add_child(sensor)
	sensor.load_profile(profile)
	for stage in ["clouds", "noise", "fixed_pattern", "drift", "column_noise", "defects", "agc", "dde", "nuc", "frame_rate", "lag"]:
		sensor.set_stage(stage, false)
	sensor.gain_mode = 1
	sensor.manual_gain = 1.2
	sensor.manual_level = 0.3
	sensor.enable()
	return {sensor = sensor, viewport = viewport}


## The mean brightness of the left and of the right of the picture.
func _picture(c: Dictionary, frames := 8) -> Vector2:
	for i in frames:
		await process_frame
	var image: Image = c.viewport.get_texture().get_image()
	var out := Vector2.ZERO
	for y in range(44, 84):
		for x in 40:
			out.x += image.get_pixel(10 + x, y).r / 1600.0
			out.y += image.get_pixel(110 + x, y).r / 1600.0
	return out
