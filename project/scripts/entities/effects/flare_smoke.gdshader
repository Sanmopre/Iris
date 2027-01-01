shader_type spatial;
// Smoke trail of a decoy flare (FlareEffect): one camera-facing puff per MultiMesh instance.
// The instance transform only gives the puff's birth position; its age (from the shared clock
// `now` and INSTANCE_CUSTOM.x) drives size, drift, fade and the fire -> smoke transition, so the
// script never rewrites live puffs. Lit (sun, moon and the flare's own light) with a soft
// sphere-like normal; the first `heat_time` seconds glow as the flame tail.
render_mode blend_mix, depth_draw_never, cull_disabled, diffuse_lambert_wrap, specular_disabled,
		skip_vertex_transform;

#include "res://addons/iris_ir/shaders/ir_seen.gdshaderinc"

// To infrared cameras: how thick it is (LWIR, MWIR; 1: as to the eye), how much warmer than the air it leaves (K), seconds in which it
// has mixed with as much air again (negative: dust, half as warm as the ground)
uniform vec4 ir_look = vec4(0.08, 0.22, 60.0, 2.0);

float ir_warmth(float age) {
	return ir_look.w < 0.0 ? 0.5 * ir_ground_warmth() : ir_look.z / pow(1.0 + max(age, 0.0) / ir_look.w, 2.0);
}

// Clock (seconds) the birth times are measured on.
instance uniform float now = 0.0;
// Wind + buoyancy, engine frame (m/s).
instance uniform vec3 drift = vec3(0.0, 0.5, 0.0);
// Emission of the hottest puffs (display units: already exposed).
instance uniform float fire_brightness = 12.0;

// INSTANCE_CUSTOM: x = birth time on the `now` clock, y = random seed (0..1).
uniform float lifetime = 12.0;
uniform float start_size = 0.8;
uniform float end_size = 12.0;
uniform float heat_time = 0.35;
uniform vec3 smoke_color : source_color = vec3(0.84, 0.84, 0.86);
uniform float opacity : hint_range(0.0, 1.0) = 0.55;
uniform vec3 fire_color : source_color = vec3(1.0, 0.5, 0.15);
uniform vec3 white_hot : source_color = vec3(1.0, 0.92, 0.75);

varying float v_age;
varying float v_seed;
varying float v_rot;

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
	v_age = age;
	v_seed = seed;
	float t = clamp(age / lifetime, 0.0, 1.0);
	float size = mix(start_size, end_size, sqrt(t)) * (0.75 + 0.5 * fract(seed * 13.17));
	// Unborn or dead puffs collapse to a point
	size *= step(0.0, age) * step(age, lifetime);
	float rot = seed * TAU + age * (fract(seed * 7.31) - 0.5) * 0.8;
	v_rot = rot;
	vec2 cs = vec2(cos(rot), sin(rot));
	vec2 corner = vec2(VERTEX.x * cs.x - VERTEX.y * cs.y, VERTEX.x * cs.y + VERTEX.y * cs.x) * size;
	// Puffs are left at rest in the air, then carried by the wind and rise
	vec3 world = MODEL_MATRIX[3].xyz + drift * age;
	VERTEX = (VIEW_MATRIX * vec4(world, 1.0)).xyz + vec3(corner, 0.0);
	NORMAL = vec3(0.0, 0.0, 1.0);
	TANGENT = vec3(1.0, 0.0, 0.0);
	BINORMAL = vec3(0.0, 1.0, 0.0);
}

void fragment() {
	vec2 c = UV * 2.0 - 1.0;
	float r = length(c);
	float n = fbm(UV * 2.6 + v_seed * 37.0 + vec2(v_age * 0.04));
	float density = smoothstep(1.0, 0.2, r + (n - 0.5) * 0.8);
	float t = clamp(v_age / lifetime, 0.0, 1.0);
	float fade = pow(1.0 - t, 1.5) * smoothstep(0.0, 0.03, v_age);
	float heat = exp(-max(v_age, 0.0) / heat_time);

	ALPHA = clamp(density * opacity * fade * (1.0 + 0.8 * heat), 0.0, 1.0);
	ALBEDO = smoke_color * mix(0.6, 1.0, n) * (1.0 - 0.85 * heat);
	vec3 fire = mix(fire_color, white_hot, heat * heat);
	EMISSION = fire * heat * heat * fire_brightness * smoothstep(0.9, 0.1, r);

	// Sphere-like normal in view space, following the quad's rotation (UV y points down)
	vec2 cs = vec2(cos(v_rot), sin(v_rot));
	vec2 q = vec2(c.x, -c.y);
	vec2 v = vec2(q.x * cs.x - q.y * cs.y, q.x * cs.y + q.y * cs.x);
	NORMAL = normalize(vec3(v * 0.85, max(0.0, 1.0 - dot(v, v)) + 0.35));
	float ir_hot = smoothstep(0.02, 0.6, heat * heat);
	INFRARED(VERTEX, mix(ir_look.x, 0.7, ir_hot), mix(ir_look.y, 1.0, ir_hot), ir_warmth(v_age) + 1000.0 * heat * heat)
}
