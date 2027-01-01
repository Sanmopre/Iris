shader_type spatial;
// Burning core of a decoy flare (FlareEffect): a camera-facing, additive sprite with a white-hot
// core, an orange glow and a wide halo of light scattered by the air. The core never gets smaller
// than `min_pixels` on screen, so flares far away still read as bright points.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, skip_vertex_transform, fog_disabled;

#include "res://addons/iris_ir/shaders/ir_seen.gdshaderinc"

// To infrared cameras: what burns is a body of this temperature
uniform float ir_kelvin = 2000.0;
varying flat float v_share; // of the drawn core that is the real one's: far away it is drawn larger than it is

// Core brightness (display units: already exposed; > 1 reaches the glow).
instance uniform float brightness = 30.0;
// Strength of the wide halo (display units).
instance uniform float halo = 0.5;

uniform float core_radius = 0.6;
uniform float min_pixels = 2.5;
// Half-size of the sprite, in core radii.
uniform float extent = 14.0;
uniform vec3 core_color : source_color = vec3(1.0, 0.97, 0.9);
uniform vec3 glow_color : source_color = vec3(1.0, 0.6, 0.22);

void vertex() {
	vec3 center = (MODELVIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float dist = length(center);
	float pixel_angle = 2.0 / (PROJECTION_MATRIX[1][1] * VIEWPORT_SIZE.y);
	float radius = max(core_radius, dist * min_pixels * pixel_angle);
	v_share = core_radius * core_radius / (radius * radius);
	// Pull the sprite a little towards the camera so it is not hidden in its own smoke puff
	vec3 towards = -normalize(center) * min(radius * 2.0, dist * 0.5);
	VERTEX = center + towards + vec3(VERTEX.xy * 2.0 * extent * radius, 0.0);
	NORMAL = vec3(0.0, 0.0, 1.0);
}

void fragment() {
	float r = length(UV * 2.0 - 1.0) * extent; // in core radii
	float edge = 1.0 - smoothstep(0.5 * extent, extent, r);
	float core = exp(-r * r * 1.2);
	float glow = exp(-r * 1.3);
	float wide = exp(-r * 0.28) * edge;
	ALBEDO = core_color * core * brightness + glow_color * (glow * brightness * 0.12 + wide * halo);
	INFRARED_FLAME(VERTEX, clamp(brightness, 0.0, 1.0) * v_share * (core + 0.02 * glow), ir_kelvin)
}
