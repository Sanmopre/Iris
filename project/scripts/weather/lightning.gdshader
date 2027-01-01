shader_type spatial;
// The channel of a lightning stroke (Lightning): ribbons turned to the camera, at least two pixels wide, with a glow around them.
// NORMAL: the way of the channel, UV.x: side of the ribbon, UV.y: its strength (branches are fainter).
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, skip_vertex_transform, shadows_disabled;

#include "res://addons/iris_ir/shaders/ir_seen.gdshaderinc"

uniform float luminance = 1.0; // display units, of a channel 6 m wide
uniform float air = 0.00001;   // extinction on the way (1/m)

varying float v_light;

void vertex() {
	vec3 at = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 along = normalize(mat3(VIEW_MATRIX) * mat3(MODEL_MATRIX) * NORMAL);
	vec3 side = cross(along, normalize(at));
	side = length(side) > 1e-3 ? normalize(side) : vec3(1.0, 0.0, 0.0);
	float far = length(at);
	float pixel = far * 2.0 / (PROJECTION_MATRIX[1][1] * VIEWPORT_SIZE.y);
	float wide = 6.0 * sqrt(UV.y);
	float drawn = max(wide, pixel * 2.2) * 5.0; // the core is a fifth of the ribbon
	VERTEX = at + side * UV.x * drawn * 0.5;
	NORMAL = vec3(0.0, 0.0, 1.0);
	v_light = luminance * UV.y * min(wide / max(pixel * 2.2, 1e-3), 1.0) * exp(-air * far);
}

void fragment() {
	float x = abs(UV.x);
	float core = 1.0 - smoothstep(0.12, 0.26, x);
	float glow = 0.03 * (1.0 - x) * (1.0 - x);
	ALBEDO = vec3(0.78, 0.86, 1.0) * min(v_light * (core + glow), 4000.0);
	INFRARED_FLAME(VERTEX, clamp(v_light, 0.0, 1.0) * core, 6000.0)
}
