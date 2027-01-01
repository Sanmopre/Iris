shader_type spatial;
// The flame of a refinery's flare (GasFlares, on the surfaces of the tiles whose material is "flame"). The tile brings the body: one hull
// in another, UV.y from the burner (0) to the tip (1), UV.x once round, and a red that is a little different for every flare. Here it moves:
// the gas rolls upwards, the tip sways and tears off.
render_mode unshaded, blend_premul_alpha, depth_draw_never, cull_disabled, shadows_disabled;

#include "res://addons/iris_ir/shaders/ir_seen.gdshaderinc"

// Display units (already exposed).
uniform float brightness = 3.0;
uniform float level = 1.0;
// IrisTime.shader_time(): TIME is another one on every computer.
uniform float clock = 0.0;

varying float v_up;
varying flat float v_seed;
varying vec3 v_round;

float hash(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.x + p.y) * p.z);
}

float noise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash(i), hash(i + vec3(1, 0, 0)), f.x), mix(hash(i + vec3(0, 1, 0)), hash(i + vec3(1, 1, 0)), f.x), f.y),
			mix(mix(hash(i + vec3(0, 0, 1)), hash(i + vec3(1, 0, 1)), f.x), mix(hash(i + vec3(0, 1, 1)), hash(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

void vertex() {
	v_up = UV.y;
	v_seed = round((1.0 - COLOR.r) * 255.0);
	float a = UV.x * TAU;
	v_round = vec3(cos(a), sin(a), v_seed);
	float t = clock + v_seed * 7.3;
	float up = v_up * v_up;
	// It swells and shrinks along its length, and sways most at the tip
	float swell = noise(vec3(v_round.xy * 0.9, v_up * 3.0 - t * 2.6)) - 0.45;
	vec3 sway = vec3(noise(vec3(t * 0.9, v_up * 1.7 - t, 3.0)) - 0.5, 0.0, noise(vec3(t * 0.8, v_up * 1.7 - t, 9.0)) - 0.5);
	VERTEX += NORMAL * swell * 1.6 * sqrt(v_up) + sway * 4.5 * up;
}

void fragment() {
	float t = clock + v_seed * 7.3;
	float facing = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float gas = noise(vec3(v_round.xy * 1.6, v_up * 5.0 - t * 3.4)) * 0.65 + noise(vec3(v_round.xy * 3.7, v_up * 12.0 - t * 6.0)) * 0.35;
	// Torn towards the tip, thin where the view only grazes the hull
	float body = smoothstep(v_up * 1.05 - 0.32, v_up * 1.05 + 0.10, gas) * smoothstep(0.05, 0.55, facing);
	float hot = clamp(1.15 - v_up * 1.1 + (gas - 0.5) * 0.9, 0.0, 1.0);
	vec3 color = mix(vec3(0.75, 0.10, 0.012), vec3(1.0, 0.42, 0.07), smoothstep(0.0, 0.45, hot));
	color = mix(color, vec3(1.0, 0.80, 0.38), smoothstep(0.5, 1.0, hot));
	// Just over the burner the gas does not burn yet
	body *= smoothstep(0.0, 0.05, v_up) * level;
	ALBEDO = color * brightness * (0.35 + 0.65 * hot) * body;
	ALPHA = body * 0.55;
	INFRARED_FLAME_PREMUL(VERTEX, body * (ir_is_mwir(CAMERA_VISIBLE_LAYERS) ? 0.8 : 0.4), mix(1000.0, 1500.0, hot))
}
