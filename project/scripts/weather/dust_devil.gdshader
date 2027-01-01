shader_type spatial;
// A dust devil (DustDevils): puffs that circle upwards around its axis, thick and low at its foot, thin and wide above.
// Every puff's way follows from its number and the time.
render_mode blend_mix, depth_draw_never, cull_disabled, diffuse_lambert_wrap, specular_disabled, skip_vertex_transform, shadows_disabled;

#include "res://addons/iris_ir/shaders/ir_seen.gdshaderinc"

uniform sampler2D scene_depth : hint_depth_texture, filter_nearest, repeat_disable;
uniform float tall = 80.0;   // m
uniform float radius = 4.0;  // of the column above its foot (m)
uniform float seed = 0.0;
uniform float turns = 1.0;   // which way round
uniform vec3 dust : source_color = vec3(0.76, 0.68, 0.57);
instance uniform float now = 0.0;
instance uniform float opacity = 0.0;

varying flat vec4 v_puff; // height (share), number (0..1), size, opacity
varying flat vec2 v_turn;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

float fbm(vec2 p) {
	return value_noise(p) * 0.55 + value_noise(p * 2.1) * 0.28 + value_noise(p * 4.3) * 0.17;
}

void vertex() {
	float n = hash(vec2(float(INSTANCE_ID), seed * 91.0));
	float m = hash(vec2(seed * 37.0, float(INSTANCE_ID) + 0.5));
	float k = hash(vec2(float(INSTANCE_ID) * 0.37, seed * 11.0));
	bool skirt = k < 0.22; // the cloud around its foot
	float speed = skirt ? 0.10 : mix(0.05, 0.09, m);
	float h = fract(n + now * speed); // its height, again and again
	float up = skirt ? 0.07 * h : pow(h, 1.25);
	float around = skirt ? radius * (1.2 + 3.2 * h) : radius * (0.55 + 2.6 * up * up + 0.35 * (m - 0.5));
	float angle = m * 6.2832 + turns * now * mix(9.0, 2.6, sqrt(up)) / (skirt ? 2.5 : 1.0) * 0.55;
	vec3 at = vec3(cos(angle) * around, up * tall, sin(angle) * around);
	// The column bends and sways
	at.xz += vec2(sin(up * 2.6 + now * 0.35 + seed * 9.0), cos(up * 2.1 + now * 0.27 + seed * 5.0)) * tall * 0.07 * up;
	float size = skirt ? radius * (0.9 + 1.6 * h) : radius * (0.8 + 2.4 * up + 0.4 * k);
	vec3 centre = (MODELVIEW_MATRIX * vec4(at, 1.0)).xyz;
	float turn = m * 6.2832 + now * (k - 0.5);
	v_turn = vec2(cos(turn), sin(turn));
	vec2 corner = VERTEX.xy * 2.0 * size;
	VERTEX = centre + vec3(corner.x * v_turn.x - corner.y * v_turn.y, corner.x * v_turn.y + corner.y * v_turn.x, 0.0);
	float shown = smoothstep(0.0, 0.08, h) * smoothstep(1.0, 0.6, h);
	v_puff = vec4(up, n, size, shown * (skirt ? 0.30 : mix(0.30, 0.07, sqrt(up))));
	NORMAL = vec3(0.0, 0.0, 1.0);
}

void fragment() {
	vec2 c = UV * 2.0 - 1.0;
	float r2 = dot(c, c);
	float n = fbm(UV * 2.4 + v_puff.y * 57.0 + vec2(now * 0.12));
	float density = smoothstep(1.0, 0.1, sqrt(r2) + (0.5 - n) * 1.1);
	float behind = texture(scene_depth, SCREEN_UV).r;
	vec4 there = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, behind, 1.0);
	float soft = clamp((VERTEX.z - there.z / there.w) / (0.6 * v_puff.z), 0.0, 1.0) * smoothstep(0.5, 6.0, -VERTEX.z);
	vec2 q = vec2(c.x, -c.y);
	q = vec2(q.x * v_turn.x - q.y * v_turn.y, q.x * v_turn.y + q.y * v_turn.x);
	NORMAL = normalize(vec3(q * 0.8, max(0.0, 1.0 - r2) + 0.35));
	ALPHA = density * v_puff.w * soft * opacity;
	ALBEDO = dust * mix(0.8, 1.15, n);
	BACKLIGHT = vec3(0.5);
	INFRARED(VERTEX, 0.55, 0.65, 0.6 * ir_ground_warmth())
}
