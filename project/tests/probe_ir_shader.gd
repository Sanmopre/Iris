extends SceneTree
## Checks the rendering tricks the thermal twins rely on (iris_ir), on the real renderer:
##   godot --path project -s res://tests/probe_ir_shader.gd --resolution 640x480
## A plane (half in the shadow of a box) drawn with a shader that writes EMISSION = (base, 0.5, 0.25) and adds
## `delta` x ATTENUATION of the sun light (a fragment -> light varying) to red; the raw colour buffer is read back by
## a compositor effect. Expected: lit red = base + delta, shadowed red = base, green / blue exact; negative base kept;
## the layer bit seen through CAMERA_VISIBLE_LAYERS; a global uniform added at run time works.

const SHADER := """
shader_type spatial;
render_mode specular_disabled, ambient_light_disabled, fog_disabled, diffuse_lambert;
global uniform vec4 probe_global;
uniform float base = -0.75;
uniform float delta = 0.5;
varying float v_delta;
void fragment() {
	ALBEDO = vec3(1.0);
	ROUGHNESS = 0.3;
	float band = (CAMERA_VISIBLE_LAYERS & (1u << 25u)) != 0u ? 1.0 : 0.0;
	EMISSION = vec3(base, 0.5 + band * 0.125, probe_global.x);
	v_delta = delta;
}
void light() {
	if (LIGHT_IS_DIRECTIONAL) {
		DIFFUSE_LIGHT += vec3(v_delta * ATTENUATION, 0.0, 0.0);
	}
}
"""

const READ := """
#version 450
layout(local_size_x = 1, local_size_y = 1, local_size_z = 1) in;
layout(set = 0, binding = 0, rgba16f) uniform restrict readonly image2D color_image;
layout(set = 0, binding = 1, std430) restrict writeonly buffer Out { vec4 px[]; } o;
void main() {
	ivec2 size = imageSize(color_image);
	o.px[0] = imageLoad(color_image, ivec2(size.x / 4, size.y / 2));      // lit plane (west of the box)
	o.px[1] = imageLoad(color_image, ivec2(size.x * 9 / 20, size.y / 2)); // in the box's shadow
	o.px[2] = imageLoad(color_image, ivec2(size.x / 2 + size.x / 8, 2));  // the box itself (not drawn: layer 1)
}
"""


class ReadEffect extends CompositorEffect:
	var rd: RenderingDevice
	var shader := RID()
	var pipeline := RID()
	var buffer := RID()
	var values := PackedFloat32Array()
	var frames := 0

	func _init() -> void:
		effect_callback_type = EFFECT_CALLBACK_TYPE_POST_TRANSPARENT

	func _render_callback(_t: int, render_data: RenderData) -> void:
		if rd == null:
			rd = RenderingServer.get_rendering_device()
			var src := RDShaderSource.new()
			src.source_compute = READ
			var spirv := rd.shader_compile_spirv_from_source(src)
			shader = rd.shader_create_from_spirv(spirv)
			pipeline = rd.compute_pipeline_create(shader)
			buffer = rd.storage_buffer_create(48)
		var buffers := render_data.get_render_scene_buffers() as RenderSceneBuffersRD
		var u0 := RDUniform.new()
		u0.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
		u0.binding = 0
		u0.add_id(buffers.get_color_layer(0))
		var u1 := RDUniform.new()
		u1.uniform_type = RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
		u1.binding = 1
		u1.add_id(buffer)
		var set := UniformSetCacheRD.get_cache(shader, 0, [u0, u1])
		var list := rd.compute_list_begin()
		rd.compute_list_bind_compute_pipeline(list, pipeline)
		rd.compute_list_bind_uniform_set(list, set, 0)
		rd.compute_list_dispatch(list, 1, 1, 1)
		rd.compute_list_end()
		frames += 1
		if frames == 20:
			rd.buffer_get_data_async(buffer, func(d: PackedByteArray): values = d.to_float32_array())


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	RenderingServer.global_shader_parameter_add(&"probe_global", RenderingServer.GLOBAL_VAR_TYPE_VEC4, Vector4(0.25, 0, 0, 0))
	var world := Node3D.new()
	root.add_child(world)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0, 0, 0)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	var sun := DirectionalLight3D.new()
	sun.shadow_enabled = true
	sun.light_energy = 3.7 # any energy: the shader must not depend on it
	sun.layers = 1 | (1 << 24) # lights are culled by the camera's cull mask too
	sun.rotation_degrees = Vector3(-60, 90, 0) # light from +X, down
	world.add_child(sun)
	var material := ShaderMaterial.new()
	material.shader = Shader.new()
	material.shader.code = SHADER
	var plane := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(20, 20)
	plane.mesh = pm
	plane.material_override = material
	plane.layers = 1 << 24 # the twin layer: above the 20 editor layers
	world.add_child(plane)
	var box := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(1, 8, 20)
	box.mesh = bm
	box.position = Vector3(2.5, 4, 0)
	box.layers = 1 << 24 # a twin that casts: shadows only
	box.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	world.add_child(box)
	var cam := Camera3D.new()
	cam.environment = env
	cam.attributes = CameraAttributesPractical.new()
	cam.cull_mask = (1 << 24) | (1 << 25)
	cam.position = Vector3(0, 12, 0)
	cam.rotation_degrees = Vector3(-90, 0, 0)
	var effect := ReadEffect.new()
	var comp := Compositor.new()
	comp.compositor_effects = [effect]
	cam.compositor = comp
	world.add_child(cam)
	cam.make_current()
	for i in 40:
		await process_frame
	var v := effect.values
	print("lit      ", v.slice(0, 4), "   expected [-0.25, 0.625, 0.25]")
	print("shadowed ", v.slice(4, 8), "   [-0.75, ...] : casters on the twin layer cast shadows")
	print("box      ", v.slice(8, 12), "   the plane under the box (shadows-only caster)")
	quit(0)
