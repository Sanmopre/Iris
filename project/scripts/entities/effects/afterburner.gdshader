shader_type spatial;
// Exhaust flame of a jet engine or rocket motor (ExhaustEffect): an additive cone from the nozzle (top of the
// cylinder, t = 0) to its tip (t = 1). A blue-white core with shock diamonds near the nozzle, turning orange and
// fading towards the tip; soft edges from the view angle, so the cone reads as a glowing volume, and a flicker.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, fog_disabled, shadows_disabled;

#include "res://addons/iris_ir/shaders/ir_seen.gdshaderinc"

// Brightness (display units: already exposed) and how much of the flame shows (0 off .. 1 full afterburner).
instance uniform float brightness = 8.0;
instance uniform float level = 1.0;
instance uniform float seed = 0.0;
// IrisTime.shader_time(): TIME is another one on every computer.
instance uniform float clock = 0.0;

uniform vec3 core_color : source_color = vec3(0.75, 0.85, 1.0);
uniform vec3 flame_color : source_color = vec3(1.0, 0.55, 0.2);
uniform vec3 tip_color : source_color = vec3(0.9, 0.25, 0.08);
// Shock diamonds along the flame, and how strong they are (0: none, rocket motors).
uniform float diamonds = 5.0;
uniform float diamond_strength = 0.6;

varying float v_t;

float hash(float n) {
	return fract(sin(n) * 43758.5453);
}

void vertex() {
	v_t = clamp(0.5 - VERTEX.y, 0.0, 1.0);
	// Flicker of the length: the tip shortens and stretches
	float f = 0.92 + 0.08 * sin(clock * 37.0 + seed * 11.0) + 0.05 * sin(clock * 91.0 + seed * 3.0);
	VERTEX.y = 0.5 - v_t * f * mix(0.2, 1.0, level);
}

void fragment() {
	float t = v_t;
	// Soft edges: bright where the view crosses the most flame
	float facing = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float body = pow(facing, 1.6);
	// Core: bright near the nozzle, with diamonds
	float diamond = 0.5 + 0.5 * cos(t * diamonds * 6.2832);
	diamond = pow(diamond, 6.0) * diamond_strength * smoothstep(0.75, 0.05, t);
	float core = exp(-t * 5.0) + diamond;
	vec3 color = mix(flame_color, tip_color, smoothstep(0.3, 1.0, t));
	color = mix(color, core_color, clamp(core * 0.8, 0.0, 1.0));
	float fade = (1.0 - smoothstep(0.55, 1.0, t)) * smoothstep(0.0, 0.03, t + 0.02);
	float flicker = 0.85 + 0.15 * hash(floor(clock * 40.0) + seed * 17.0);
	ALBEDO = color * (body * (0.35 + core)) * fade * brightness * level * flicker;
	// Hot gas: bright in the band of carbon dioxide, thin between 8 and 12 um
	INFRARED_FLAME(VERTEX, body * (0.35 + core) * fade * level * (ir_is_mwir(CAMERA_VISIBLE_LAYERS) ? 0.7 : 0.25), mix(1900.0, 1000.0, t))
}
