shader_type spatial;
// The cloud that hangs on an aircraft (AircraftVapour): over its wings in a hard turn, and the cone around it near the speed of
// sound. A box around the aircraft; the fragment marches through it in the aircraft's own metres (-z ahead, x right, y up).
render_mode blend_mix, depth_draw_never, depth_test_disabled, cull_front, specular_disabled, skip_vertex_transform;

#include "res://addons/iris_ir/shaders/ir_seen.gdshaderinc"

#include "res://scripts/entities/effects/smoke_volume.gdshaderinc"

uniform sampler2D scene_depth : hint_depth_texture, filter_nearest, repeat_disable;

instance uniform vec3 box_from = vec3(-10.0);
instance uniform vec3 box_to = vec3(10.0);
// Half the span, where the wing leaves the body, height of its upper side at the middle and its change outwards.
instance uniform vec4 wing = vec4(5.0, 1.0, 0.0, 0.0);
// z of the front and back edges at the middle, and their change outwards.
instance uniform vec4 edges = vec4(-2.0, 0.5, 2.0, 0.0);
// Over the wings (below 0: under them), in the vortices of the wing roots, whiteness, time (s).
instance uniform vec4 amounts = vec4(0.0);
// The cones, at the wing and at the tail: z of the shock wave that ends it, radius, length ahead of it, amount.
instance uniform vec4 cone_a = vec4(0.0);
instance uniform vec4 cone_b = vec4(0.0);
// The height of the body's axis.
instance uniform float axis_y = 0.0;

varying vec3 v_eye;
varying vec3 v_body;
varying float v_cover;

void vertex() {
	vec3 size = box_to - box_from;
	v_body = box_from + (VERTEX + 0.5) * size;
	vec4 world = MODEL_MATRIX * vec4(VERTEX, 1.0);
	vec3 view = (VIEW_MATRIX * world).xyz;
	// The eye's place in the aircraft; without perspective every pixel has its own
	vec3 eye_view = PROJECTION_MATRIX[3][3] > 0.5 ? vec3(view.xy, 0.0) : vec3(0.0);
	vec3 local = (inverse(VIEW_MATRIX * MODEL_MATRIX) * vec4(eye_view, 1.0)).xyz;
	v_eye = box_from + (local + 0.5) * size;
	VERTEX = view;
	NORMAL = vec3(0.0, 0.0, 1.0);
}

float over_wings(vec3 p) {
	float out_x = abs(p.x);
	float front = edges.x + edges.y * out_x;
	float chord = max(edges.z + edges.w * out_x - front, 0.05);
	float c = (p.z - front) / chord;
	if (c < 0.0 || c > 1.7 || out_x > wing.x * 1.02) {
		return 0.0;
	}
	float amount = abs(amounts.x);
	float side = sign(amounts.x);
	float h = (p.y - wing.z - wing.w * out_x) * side;
	float root_chord = max(edges.z - edges.x + (edges.w - edges.y) * wing.y, 0.3);
	float puffed = billows(vec3(p.x * 1.0, p.y * 1.3, (p.z - amounts.w * 38.0) * 0.5) + vec3(0.0, amounts.w * 2.0, 0.0), root_chord * 0.22);
	// Thickest over the second half of the wing, torn off behind it
	float high = mix(chord, root_chord, 0.5) * (0.035 + 0.17 * smoothstep(0.05, 0.9, c)) * (0.55 + 0.75 * amount) * (0.55 + 0.9 * puffed);
	float along = smoothstep(0.04, 0.3, c) * (1.0 - smoothstep(0.8 + 0.25 * amount, 1.1 + 0.6 * amount, c + (puffed - 0.5) * 0.5));
	float body = smoothstep(high, high * 0.45, h) * smoothstep(-0.04 - 0.35 * max(c - 1.0, 0.0) * chord, 0.03, h);
	float outwards = smoothstep(wing.x * 1.02, wing.x * mix(0.72, 0.93, amount), out_x) * smoothstep(wing.y * 0.4, wing.y * 0.9, out_x);
	// At first only the middle of the wing shows, in patches
	float patches = smoothstep(0.72 - 0.75 * amount, 0.95 - 0.7 * amount, puffed + 0.25 * (1.0 - out_x / wing.x));
	return along * body * outwards * patches * (1.0 + amount) * 2.6 / root_chord;
}

// The two vortices that roll up from the roots of a slender wing and run aft over the body.
float root_vortices(vec3 p) {
	float start = edges.x + edges.y * wing.y - (edges.z - edges.x) * 0.25;
	float chord = max(edges.z - edges.x, 0.5);
	float along = (p.z - start) / chord;
	if (along < 0.0 || along > 1.5) {
		return 0.0;
	}
	vec2 middle = vec2(wing.y * (0.85 + 0.2 * along), wing.z + wing.w * wing.y + chord * (0.04 + 0.1 * along));
	vec2 q = vec2(abs(p.x), p.y) - middle;
	float radius = chord * (0.02 + 0.05 * along);
	float r = length(q) / radius;
	float turn = grain_at(vec3(atan(q.y, q.x) * 2.0 + along * 9.0 - amounts.w * 40.0, along * 5.0 - amounts.w * 25.0, r));
	return exp(-r * r * 1.6) * smoothstep(0.0, 0.15, along) * (1.0 - smoothstep(0.7, 1.5, along)) * (0.55 + 0.8 * turn) * amounts.y * 0.8 / radius;
}

// The cloud at the speed of sound: it swells aft from a point on the body and ends as if cut off, at the shock wave.
float cone(vec3 p, vec4 k) {
	vec2 q = vec2(p.x, p.y - axis_y);
	float r = length(q);
	if (r > k.y * 1.25 || p.z > k.x + 0.3 || p.z < k.x - k.z * 1.1) {
		return 0.0;
	}
	vec2 way = q / max(r, 0.01);
	float ragged = grain_at(vec3(way * 2.6, amounts.w * 5.0)) * 0.6 + grain_at(vec3(way * 7.0, amounts.w * 11.0 + 9.0)) * 0.4;
	float edge = k.y * (0.8 + 0.4 * ragged);
	float share = r / edge;
	if (share > 1.0) {
		return 0.0;
	}
	float back = k.x + 0.05 * r;
	float front = back - k.z * pow(1.0 - share, 0.75) * (0.9 + 0.2 * ragged);
	float s = (p.z - front) / max(back - front, 0.02);
	if (s < 0.0 || s > 1.0) {
		return 0.0;
	}
	float streaks = 0.78 * billows(vec3(way * r, (p.z - amounts.w * 60.0) * 0.3), k.y * 0.2) + 0.22 * grain_at(vec3(way * 14.0, p.z * 0.5 - amounts.w * 30.0));
	float cut = smoothstep(0.0, 0.015 * k.y + 0.02, back - p.z);
	// Most of it is near the outer face: the inside is stretched less
	float shell = mix(1.0, 0.45, smoothstep(0.15, 0.8, s) * (1.0 - share));
	return pow(s, 0.7) * cut * shell * smoothstep(1.0, 0.8, share) * (0.45 + 1.1 * streaks) * k.w * 2.6 / k.y;
}

float vapour(vec3 p) {
	float d = 0.0;
	if (abs(amounts.x) > 0.005) { d += over_wings(p); }
	if (amounts.y > 0.005) { d += root_vortices(p); }
	if (cone_a.w > 0.005) { d += cone(p, cone_a); }
	if (cone_b.w > 0.005) { d += cone(p, cone_b); }
	return d;
}

void fragment() {
	vec3 way = v_body - v_eye; // to this place of the box's far side: 1
	vec3 ray = PROJECTION_MATRIX[3][3] > 0.5 ? vec3(0.0, 0.0, -1.0) : normalize(VERTEX);
	float long = PROJECTION_MATRIX[3][3] > 0.5 ? -VERTEX.z : length(VERTEX); // m
	float to = min(1.0, free_way(scene_depth, SCREEN_UV, INV_PROJECTION_MATRIX, ray) / max(long, 0.01));
	vec3 safe = mix(way, vec3(1e-5), lessThan(abs(way), vec3(1e-5)));
	vec3 one = (box_from - v_eye) / safe;
	vec3 two = (box_to - v_eye) / safe;
	vec3 nearer = min(one, two);
	float from = max(max(nearer.x, max(nearer.y, nearer.z)), 0.05 / max(long, 0.01));
	if (to <= from) { discard; }
	const int STEPS = 40;
	float step_share = (to - from) / float(STEPS);
	float step_long = step_share * long;
	float s = from + step_share * mix(0.2, 0.8, dither(FRAGCOORD.xy));
	float clear = 1.0;
	float mean = 0.0;
	for (int i = 0; i < STEPS; i++) {
		float d = vapour(v_eye + way * s) * amounts.z;
		if (d > 0.0) {
			float met = 1.0 - exp(-d * step_long);
			mean += clear * met * s;
			clear *= 1.0 - met;
			if (clear < 0.02) { break; }
		}
		s += step_share;
	}
	float cover = 1.0 - clear;
	if (cover < 0.004) { discard; }
	mean /= cover;
	vec3 at = v_eye + way * mean;
	// The side the cloud gets thinner to is its outside
	float e = max(step_long * 0.7, (box_to.x - box_from.x) * 0.012);
	vec3 slope = vec3(vapour(at - vec3(e, 0.0, 0.0)) - vapour(at + vec3(e, 0.0, 0.0)), vapour(at - vec3(0.0, e, 0.0)) - vapour(at + vec3(0.0, e, 0.0)),
			vapour(at - vec3(0.0, 0.0, e)) - vapour(at + vec3(0.0, 0.0, e)));
	vec3 size = box_to - box_from;
	vec3 outside = (VIEW_MATRIX * MODEL_MATRIX * vec4(slope / size / size, 0.0)).xyz * size.x; // the box's axes are as long as its sides
	NORMAL = normalize(normalize(outside + vec3(0.0, 0.0, 1e-5)) * 0.75 - ray * 0.8);
	v_cover = cover;
	ALPHA = clamp(cover, 0.0, 1.0);
	ALBEDO = vec3(0.95, 0.96, 0.98);
	vec3 seen_at = ray * long * mean + (PROJECTION_MATRIX[3][3] > 0.5 ? vec3(VERTEX.xy, 0.0) : vec3(0.0));
	LIGHT_VERTEX = seen_at; // the shadows that fall on the cloud, not on the box
	vec4 clip = PROJECTION_MATRIX * vec4(seen_at, 1.0);
	DEPTH = clip.z / clip.w;
	INFRARED(seen_at, 0.5, 0.6, -2.0)
}

void light() {
	// A shadow of the sun is filled by the light from the rest of the cloud
	float shadow = LIGHT_IS_DIRECTIONAL ? mix(0.4, 1.0, ATTENUATION) : ATTENUATION;
	DIFFUSE_LIGHT += scattered(NORMAL, LIGHT, VIEW, v_cover) * shadow * LIGHT_COLOR;
}
