shader_type spatial;
// Particles of a detonation (DetonationEffect): fireball, smoke, sparks, dust and spray, one MultiMesh per group.
// The script writes each particle once: its start position (instance origin, relative to the anchor), its start
// velocity (instance basis column 0, so MODEL_MATRIX[0] is the velocity in the engine frame), its birth time and a
// random seed (INSTANCE_CUSTOM). Motion is computed here: drag slows the velocity down exponentially, gravity pulls,
// hot gas rises, the wind carries; size, glow (hot -> smoke) and fade follow the age.
render_mode blend_mix, depth_draw_never, cull_disabled, diffuse_lambert_wrap, specular_disabled,
		skip_vertex_transform;

#include "res://addons/iris_ir/shaders/ir_seen.gdshaderinc"

// To infrared cameras: how thick the smoke is (LWIR, MWIR; 1: as to the eye), how much warmer than the air (K)
uniform vec3 ir_look = vec3(0.12, 0.3, 30.0);

// Clock (seconds) the birth times are measured on.
instance uniform float now = 0.0;
// Local vertical (engine frame) and the wind (engine frame, m/s).
instance uniform vec3 up = vec3(0.0, 1.0, 0.0);
instance uniform vec3 wind = vec3(0.0);
// Emission of the hottest particles (display units: already exposed).
instance uniform float fire_brightness = 12.0;

uniform float lifetime = 3.0;
uniform float start_size = 2.0;
uniform float end_size = 8.0;
// 1/s: the velocity decays as exp(-drag t).
uniform float drag = 2.0;
// m/s2 down, and m/s up (buoyancy of hot gas).
uniform float gravity = 0.0;
uniform float rise = 0.0;
uniform float heat_time = 0.5;
uniform vec3 smoke_color : source_color = vec3(0.2, 0.19, 0.18);
uniform vec3 fire_color : source_color = vec3(1.0, 0.45, 0.1);
uniform vec3 white_hot : source_color = vec3(1.0, 0.9, 0.7);
uniform float opacity : hint_range(0.0, 1.0) = 0.8;
// Stretch along the motion (sparks: streaks), 0 = round puffs.
uniform float stretch = 0.0;
// Fully emissive (sparks), no lit smoke.
uniform bool glow_only = false;
// Age (fraction of the lifetime) the particle is fully grown at.
uniform float growth = 0.25;

varying float v_age;
varying float v_seed;
varying float v_heat;
varying vec2 v_rot;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
			mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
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
	float scale = INSTANCE_CUSTOM.z;
	v_age = age;
	v_seed = seed;
	float a = max(age, 0.0);
	float t = clamp(age / lifetime, 0.0, 1.0);
	vec3 velocity = MODEL_MATRIX[0].xyz;
	vec3 travel = drag > 0.0 ? velocity * (1.0 - exp(-drag * a)) / drag : velocity * a;
	vec3 world = MODEL_MATRIX[3].xyz + travel + up * (rise * a - 0.5 * gravity * a * a) + wind * a;
	float grown = smoothstep(0.0, growth, t);
	float size = mix(start_size, end_size, sqrt(grown)) * scale * (0.7 + 0.6 * fract(seed * 13.17));
	size *= step(0.0, age) * step(age, lifetime);
	v_heat = exp(-a / max(heat_time, 0.001));
	vec3 center = (VIEW_MATRIX * vec4(world, 1.0)).xyz;
	vec2 corner = VERTEX.xy * size;
	if (stretch > 0.0) {
		// Streak along the screen-space direction of the current velocity
		vec3 v_now = velocity * exp(-drag * a) - up * gravity * a;
		vec2 dir = (VIEW_MATRIX * vec4(v_now, 0.0)).xy;
		float len = length(dir);
		dir = len > 1e-4 ? dir / len : vec2(1.0, 0.0);
		vec2 side = vec2(-dir.y, dir.x);
		corner = dir * VERTEX.y * size * (1.0 + stretch * min(len, 200.0) * 0.05) + side * VERTEX.x * size * 0.35;
		v_rot = vec2(1.0, 0.0);
	} else {
		float rot = seed * 6.2832 + a * (fract(seed * 7.31) - 0.5) * 0.6;
		v_rot = vec2(cos(rot), sin(rot));
		corner = vec2(corner.x * v_rot.x - corner.y * v_rot.y, corner.x * v_rot.y + corner.y * v_rot.x);
	}
	VERTEX = center + vec3(corner, 0.0);
	NORMAL = vec3(0.0, 0.0, 1.0);
	TANGENT = vec3(1.0, 0.0, 0.0);
	BINORMAL = vec3(0.0, 1.0, 0.0);
}

void fragment() {
	vec2 c = UV * 2.0 - 1.0;
	float r = length(c);
	float t = clamp(v_age / lifetime, 0.0, 1.0);
	float heat = v_heat;
	if (glow_only) {
		float core = smoothstep(1.0, 0.0, r);
		ALPHA = core * opacity * (1.0 - t);
		ALBEDO = vec3(0.0);
		EMISSION = mix(fire_color, white_hot, heat) * fire_brightness * core * (1.0 - t);
	} else {
		float n = fbm(UV * 2.4 + v_seed * 41.0 + vec2(v_age * 0.08));
		float density = smoothstep(1.0, 0.15, r + (n - 0.5) * 0.9);
		float fade = pow(1.0 - t, 1.3) * smoothstep(0.0, 0.02, v_age);
		ALPHA = clamp(density * opacity * fade * (1.0 + heat), 0.0, 1.0);
		ALBEDO = smoke_color * mix(0.55, 1.1, n) * (1.0 - 0.9 * heat);
		// White-hot only for an instant, then orange flames with darker streaks, then smoke
		vec3 fire = mix(fire_color, white_hot, heat * heat * heat);
		float flames = smoothstep(0.95, 0.05, r + (0.5 - n) * 0.6) * (0.4 + 1.2 * n);
		EMISSION = fire * pow(heat, 1.5) * fire_brightness * flames;
		// Sphere-like normal in view space following the puff's rotation (UV y points down)
		vec2 q = vec2(c.x, -c.y);
		vec2 v = vec2(q.x * v_rot.x - q.y * v_rot.y, q.x * v_rot.y + q.y * v_rot.x);
		NORMAL = normalize(vec3(v * 0.85, max(0.0, 1.0 - dot(v, v)) + 0.35));
	}
	float ir_hot = glow_only ? 1.0 : smoothstep(0.01, 0.5, pow(heat, 1.5));
	INFRARED(VERTEX, mix(ir_look.x, 1.0, ir_hot), mix(ir_look.y, 1.0, ir_hot), glow_only ? 1100.0 * sqrt(heat) : 1700.0 * pow(heat, 1.5) + ir_look.z / (1.0 + v_age * v_age))
}
