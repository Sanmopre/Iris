shader_type spatial;
// What a rotor blows up (RotorWash): one camera-facing puff for each MultiMesh instance, written once; its whole way is worked
// out here from its age.
//
// Instance: origin = where it leaves the ground; basis x = its speed along the ground (m/s), y = up, as long as it rises (m),
// z = up, as long as the way it is carried (m). COLOR: colour and opacity. INSTANCE_CUSTOM: x birth, y seed, z size (m),
// w lifetime (s) + 100 * kind:
//   0 cloud   runs outwards along the ground, slows down, curls up and spreads
//   1 ring    goes round in the ring of air about the rotor: out along the ground, up, back in above and down through the blades
//             (y: radius of the ring's section)
//   2 grain   grass, sand, flakes, drops: thrown up and falling (y: speed upwards)
render_mode blend_mix, depth_draw_never, cull_disabled, diffuse_lambert_wrap, specular_disabled, skip_vertex_transform;

#include "res://addons/iris_ir/shaders/ir_seen.gdshaderinc"

instance uniform float ir_water = 0.0; // 1: drops or flakes, 0: dust (for infrared cameras)

uniform sampler2D scene_depth : hint_depth_texture, filter_nearest, repeat_disable;
instance uniform float now = 0.0;
instance uniform vec3 up = vec3(0.0, 1.0, 0.0);
instance uniform vec3 wind = vec3(0.0);

varying flat vec4 v_puff; // age (share), seed, size, kind
varying flat vec4 v_look;
varying vec2 v_turn;
varying float v_height; // over the ground (m)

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
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		v += a * value_noise(p);
		p *= 2.03;
		a *= 0.5;
	}
	return v;
}

void vertex() {
	float age = now - INSTANCE_CUSTOM.x;
	float seed = INSTANCE_CUSTOM.y;
	float kind = floor(INSTANCE_CUSTOM.w / 100.0);
	float lifetime = max(INSTANCE_CUSTOM.w - kind * 100.0, 0.01);
	float t = age / lifetime;
	float a = max(age, 0.0);
	vec3 velocity = MODEL_MATRIX[0].xyz;
	float speed = max(length(velocity), 0.01);
	vec3 out_dir = velocity / speed;
	float rise = length(MODEL_MATRIX[1].xyz);
	float reach = max(length(MODEL_MATRIX[2].xyz), 0.1);
	vec3 at = MODEL_MATRIX[3].xyz;
	float size = INSTANCE_CUSTOM.z;
	float gone = 1.0 - exp(-speed * a / reach); // share of its way
	if (kind < 0.5) {
		float wobble = sin(a * (0.7 + seed) + seed * 40.0) * 0.12 * rise * gone;
		at += out_dir * reach * gone + up * (rise * gone * gone * gone + wobble) + wind * a * gone * 0.8;
		size *= 0.45 + 1.0 * sqrt(clamp(t, 0.0, 1.0));
	} else if (kind < 1.5) {
		float phi = -1.5708 + 0.8 * speed * a / max(rise, 0.5);
		float section = rise * (1.0 - 0.35 * exp(-a));
		at += out_dir * (reach * gone + section * cos(phi)) + up * (section * 1.05 + section * sin(phi)) + wind * a * 0.5;
		size *= 0.55 + 0.7 * sqrt(clamp(t, 0.0, 1.0));
	} else {
		at += out_dir * reach * gone + up * max(rise * a - 4.9 * a * a * 0.6, -0.5) + wind * a * 0.3;
	}
	size *= step(0.0, age) * step(age, lifetime);
	vec3 centre = (VIEW_MATRIX * vec4(at, 1.0)).xyz;
	if (kind > 1.5) {
		size = max(size, -centre.z * 0.0006) * step(-centre.z, 160.0);
	}
	float turn = seed * 6.2832 + a * (fract(seed * 7.31) - 0.5) * (kind > 1.5 ? 14.0 : 0.9);
	v_turn = vec2(cos(turn), sin(turn));
	vec2 corner = VERTEX.xy * size;
	corner = vec2(corner.x * v_turn.x - corner.y * v_turn.y, corner.x * v_turn.y + corner.y * v_turn.x);
	v_puff = vec4(clamp(t, 0.0, 1.0), seed, size, kind);
	v_look = COLOR;
	VERTEX = centre + vec3(corner, 0.0);
	vec3 ground_up = normalize(MODEL_MATRIX[1].xyz);
	v_height = dot(at - MODEL_MATRIX[3].xyz, ground_up) + dot((VIEW_MATRIX * vec4(ground_up, 0.0)).xy, corner);
	NORMAL = vec3(0.0, 0.0, 1.0);
	TANGENT = vec3(1.0, 0.0, 0.0);
	BINORMAL = vec3(0.0, 1.0, 0.0);
}

void fragment() {
	vec2 c = UV * 2.0 - 1.0;
	float r = length(c);
	float t = v_puff.x;
	vec2 q = vec2(c.x, -c.y);
	vec2 v = vec2(q.x * v_turn.x - q.y * v_turn.y, q.x * v_turn.y + q.y * v_turn.x);
	if (v_puff.w > 1.5) {
		NORMAL = normalize(vec3(v * 0.8, 0.8));
		ALPHA = v_look.a * smoothstep(0.4, 3.0, -VERTEX.z) * step(abs(c.x) * 1.6 + abs(c.y), 1.0) * (1.0 - t * t);
		ALBEDO = v_look.rgb * (0.7 + 0.6 * fract(v_puff.y * 91.7));
	} else {
		// Billows: noise that eats into the edge, and lights and shades the inside
		vec2 p = UV * 2.6 + v_puff.y * 53.0 + vec2(t * 0.6, -t * 0.4);
		float n = fbm(p);
		vec2 slope = vec2(n - fbm(p + vec2(0.22, 0.0)), fbm(p + vec2(0.0, 0.22)) - n);
		slope = vec2(slope.x * v_turn.x - slope.y * v_turn.y, slope.x * v_turn.y + slope.y * v_turn.x);
		NORMAL = normalize(vec3(v * 0.7 + slope * 2.2, max(0.0, 1.0 - dot(v, v)) + 0.4));
		float density = smoothstep(1.0, 0.15, r * 0.95 + (0.48 - n) * 1.7) * (1.0 - smoothstep(0.35, 1.0, r));
		float fade = smoothstep(0.0, 0.12, t) * pow(1.0 - t, 1.3);
		// Soft where it meets the ground, the fuselage or the eye
		float behind = texture(scene_depth, SCREEN_UV).r;
		vec4 there = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, behind, 1.0);
		float gap = VERTEX.z - there.z / there.w;
		float soft = clamp(gap / (0.7 * v_puff.z + 0.05), 0.0, 1.0) * smoothstep(0.3, 0.3 + 0.5 * v_puff.z, -VERTEX.z);
		// The depth texture has no rivers and lakes: they are seen through
		soft *= smoothstep(0.0, 0.35 * v_puff.z, v_height);
		ALPHA = clamp(density * v_look.a * fade * soft, 0.0, 1.0);
		ALBEDO = v_look.rgb * mix(0.8, 1.15, n);
		BACKLIGHT = vec3(0.6); // it glows against the sun
	}
	// Dust has the warmth of the ground it comes from, snow and drops are cold
	float ir_thick = v_puff.w > 1.5 ? 1.0 : mix(0.55, 0.9, ir_water);
	INFRARED(VERTEX, ir_thick, ir_thick, mix(0.7 * ir_ground_warmth() * (1.0 - 0.6 * t), -1.5, ir_water))
}
