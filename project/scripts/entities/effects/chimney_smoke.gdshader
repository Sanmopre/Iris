shader_type spatial;
// Smoke of a chimney or steam of a cooling tower (ChimneySmoke): the whole plume in one box. It rises as warm air does (Briggs:
// height with the time to the power of 2/3), goes with the wind and widens; the fragment follows the ray through it. Its
// billows go with the air, so it streams, and it is a function of the time alone.
render_mode blend_mix, depth_draw_never, depth_test_disabled, cull_front, specular_disabled, skip_vertex_transform;

#include "res://addons/iris_ir/shaders/ir_seen.gdshaderinc"

#include "res://scripts/entities/effects/smoke_volume.gdshaderinc"

uniform sampler2D scene_depth : hint_depth_texture, filter_nearest, repeat_disable;
uniform float now = 0.0;
// x: radius of the mouth (m), y: how fast it rises (K of K t^2/3), z: seconds that a part of it is seen, w: its own number
instance uniform vec4 plume = vec4(1.0, 4.0, 40.0, 0.0);
// xyz: way of the wind (engine frame, level), w: its speed (m/s)
instance uniform vec4 wind = vec4(1.0, 0.0, 0.0, 2.0);
// rgb: colour, a: how much light is lost through the mouth (optical depth)
instance uniform vec4 body : source_color = vec4(0.7, 0.7, 0.7, 1.0);
// 1: steam, whose drops stay together until they dry; 0: smoke, which thins out
instance uniform float steam = 0.0;

const float REACH = 1.45; // nothing of the plume is farther from its middle than this (its radius)

varying flat vec3 v_mouth; // view space
varying flat vec3 v_to;
varying flat vec3 v_up;
varying float v_cover;

void vertex() {
	v_mouth = (VIEW_MATRIX * vec4(NODE_POSITION_WORLD, 1.0)).xyz;
	v_to = (VIEW_MATRIX * vec4(wind.xyz, 0.0)).xyz;
	v_up = (VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz;
	// The box, made around the plume: x with the wind, y up
	float far = wind.w * plume.z;
	float high = plume.y * pow(plume.z, 2.0 / 3.0);
	float wide = plume.x + 0.36 * high + 0.05 * far;
	float reach = wide * REACH;
	vec3 low = vec3(-plume.x * REACH - max(reach - far, 0.0), -plume.x * 0.2, -reach);
	vec3 top = vec3(far + reach, high + reach, reach);
	vec3 p = mix(low, top, VERTEX + 0.5);
	VERTEX = v_mouth + v_to * p.x + v_up * p.y + cross(v_to, v_up) * p.z;
	NORMAL = vec3(0.0, 0.0, 1.0);
}

vec2 middle(float t) {
	return vec2(wind.w * t, plume.y * pow(t, 2.0 / 3.0));
}

float radius_at(float t) {
	return plume.x + 0.36 * plume.y * pow(t, 2.0 / 3.0) + 0.05 * wind.w * t;
}

// The age of the part of the plume whose middle is nearest to a place (x with the wind, y up).
float age_at(vec2 p) {
	float by_height = pow(max(p.y, 0.0) / plume.y, 1.5);
	float by_way = max(p.x, 0.0) / wind.w;
	float t = clamp(distance(middle(by_height), p) < distance(middle(by_way), p) ? by_height : by_way, 0.02, plume.z);
	for (int i = 0; i < 3; i++) {
		vec2 off = p - middle(t);
		vec2 way = vec2(wind.w, plume.y * 0.66667 * pow(t, -1.0 / 3.0));
		t = clamp(t + dot(off, way) / dot(way, way), 0.02, plume.z);
	}
	return t;
}

// Billows go with the air: with the wind, and up as fast as the plume rises in the middle of its life.
vec3 in_air(vec3 p) {
	return p - vec3(wind.w, plume.y * 0.8 * pow(plume.z * 0.4, -1.0 / 3.0), 0.0) * now + plume.w * 7.31;
}

const float TORN = 2.0; // how far billows stand out of the round plume, and holes go into it (its radius)

float ragged_at(float t) {
	return mix(0.35, 1.0, smoothstep(0.0, 0.25, t / plume.z));
}

// off: from the middle of the plume, 1 at its edge; n: the billows there
float density(vec3 p, out vec3 off, out float t, out float n, float size_of_step) {
	t = age_at(p.xy);
	vec2 m = middle(t);
	off = vec3(p.xy - m, p.z);
	float radius = radius_at(t);
	off /= radius;
	n = 0.5;
	float r = length(off);
	if (r > REACH || p.y < -plume.x * 0.2) {
		return 0.0;
	}
	n = billows(in_air(p), max(radius * 0.8, size_of_step));
	float edge = smoothstep(1.0, 0.35, r + (0.5 - n) * TORN * ragged_at(t));
	float thin = plume.x / radius;
	thin = mix(thin * thin, pow(thin, 1.15), steam);
	float dries = 1.0 - smoothstep(mix(0.55, 0.35, steam), 1.0, t / plume.z + (0.5 - n) * 0.9 * steam);
	return body.a * 0.5 / plume.x * thin * edge * smoothstep(REACH, 1.05, r) * dries * smoothstep(-plume.x * 0.2, 0.05, p.y);
}

// Where the surface of the plume looks to at a place inside of it.
vec3 surface_at(vec3 p, vec3 off, float t, float n, float size_of_step) {
	float size = max(radius_at(t) * 0.8, size_of_step);
	float h = size * 0.2;
	vec3 q = in_air(p);
	vec3 slope = (vec3(billows(q + vec3(h, 0.0, 0.0), size), billows(q + vec3(0.0, h, 0.0), size), billows(q + vec3(0.0, 0.0, h), size)) - n) * 5.0;
	vec3 out_there = off / max(length(off), 0.05) - slope * TORN * ragged_at(t);
	return out_there / max(length(out_there), 0.2);
}

vec3 in_plume(vec3 at) {
	vec3 d = at - v_mouth;
	return vec3(dot(d, v_to), dot(d, v_up), dot(d, cross(v_to, v_up)));
}

void fragment() {
	bool flat_view = PROJECTION_MATRIX[3][3] > 0.5;
	vec3 eye = flat_view ? vec3(VERTEX.xy, 0.0) : vec3(0.0);
	vec3 ray = flat_view ? vec3(0.0, 0.0, -1.0) : normalize(VERTEX);
	float to = free_way(scene_depth, SCREEN_UV, INV_PROJECTION_MATRIX, ray);
	// Through the box
	float far = wind.w * plume.z;
	float high = plume.y * pow(plume.z, 2.0 / 3.0);
	float wide = plume.x + 0.36 * high + 0.05 * far;
	float reach = wide * REACH;
	vec3 low = vec3(-plume.x * REACH - max(reach - far, 0.0), -plume.x * 0.2, -reach);
	vec3 top = vec3(far + reach, high + reach, reach);
	vec3 e = in_plume(eye);
	vec3 d = vec3(dot(ray, v_to), dot(ray, v_up), dot(ray, cross(v_to, v_up)));
	d = mix(d, vec3(1e-5), lessThan(abs(d), vec3(1e-5)));
	vec3 a = (low - e) / d;
	vec3 b = (top - e) / d;
	vec3 near_side = min(a, b);
	vec3 far_side = max(a, b);
	float from = max(max(near_side.x, near_side.y), max(near_side.z, 0.05));
	to = min(to, min(far_side.x, min(far_side.y, far_side.z)));
	if (to <= from) {
		discard;
	}
	float pixels = wide / (max(from, 0.1) * 2.0 / (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y));
	int steps = int(clamp(12.0 + pixels * 0.32, 14.0, 84.0));
	float step_long = (to - from) / float(steps);
	float s = from + step_long * dither(FRAGCOORD.xy);
	float clear = 1.0;
	float weight = 0.0;
	float mean_s = 0.0;
	vec3 outwards = vec3(0.0);
	float hollow = 0.0;
	float warmth = 0.0;
	vec3 off;
	float t;
	float n;
	for (int i = 0; i < steps; i++) {
		vec3 p = e + d * s;
		float rho = density(p, off, t, n, step_long * 0.5);
		if (rho > 0.0) {
			float met = 1.0 - exp(-rho * step_long);
			float w = clear * met;
			outwards += w * (w > 0.01 ? surface_at(p, off, t, n, step_long * 0.5) : off);
			hollow += w * n;
			mean_s += w * s;
			float mixed = plume.x / radius_at(t);
			warmth += w * mixed * mixed;
			weight += w;
			clear *= 1.0 - met;
			if (clear < (IR_CAMERA ? 0.0005 : 0.01)) { break; }
		}
		s += step_long;
	}
	if (weight < 0.003) {
		discard;
	}
	mean_s /= weight;
	outwards /= weight;
	vec3 at = eye + ray * mean_s;
	vec3 normal = outwards;
	float shade = mix(0.72, 1.0, smoothstep(0.35, 0.62, hollow / weight)); // less light comes into the hollows
	NORMAL = normalize(v_to * normal.x + v_up * normal.y + cross(v_to, v_up) * normal.z - ray * 0.3);
	v_cover = weight;
	ALPHA = weight;
	ALBEDO = body.rgb * shade;
	LIGHT_VERTEX = at;
	vec4 clip = PROJECTION_MATRIX * vec4(at, 1.0);
	DEPTH = clip.z / clip.w;
	// The gas comes out at 100 degrees over the air (steam: 13), and mixes with the air around it
	INFRARED(at, mix(0.08, 0.9, steam), mix(0.22, 1.0, steam), mix(100.0, 13.0, steam) * warmth / weight)
}

void light() {
	float shadow = LIGHT_IS_DIRECTIONAL ? mix(0.4, 1.0, ATTENUATION) : ATTENUATION;
	DIFFUSE_LIGHT += scattered(NORMAL, LIGHT, VIEW, v_cover) * shadow * LIGHT_COLOR;
}
