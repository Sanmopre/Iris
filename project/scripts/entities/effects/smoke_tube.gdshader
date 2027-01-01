shader_type spatial;
// A trail without gaps (SmokeTube): the smoke behind a moving point as a bent tube, cut into pieces that touch exactly. Every
// piece is a closed shape around its stretch of the tube; the fragment follows the ray through it, between its two end planes, and
// adds up what smoke it meets. Neighbours share their end plane, radius, age and noise, so no seam shows; and because each ray
// passes every piece only once, the trail looks right from the side as well as from right behind.
//
// Instance: origin = where the piece begins (when it was born there); basis x = the way of the trail there, y = the whole piece (m),
// z = the way at its end. INSTANCE_CUSTOM: birth of both ends, strength of both. COLOR: life of both ends as a share of `lifetime`.
render_mode blend_mix, depth_draw_never, depth_test_disabled, cull_front, specular_disabled, skip_vertex_transform;

#include "res://addons/iris_ir/shaders/ir_seen.gdshaderinc"

// To infrared cameras: how thick it is (LWIR, MWIR; 1: as to the eye), how much warmer than the air it leaves (K), seconds in which it
// has mixed with as much air again (negative: dust, half as warm as the ground)
uniform vec4 ir_look = vec4(0.08, 0.22, 60.0, 2.0);

float ir_warmth(float age) {
	return ir_look.w < 0.0 ? 0.5 * ir_ground_warmth() : ir_look.z / pow(1.0 + max(age, 0.0) / ir_look.w, 2.0);
}

#include "res://scripts/entities/effects/smoke_volume.gdshaderinc"

uniform sampler2D scene_depth : hint_depth_texture, filter_nearest, repeat_disable;
instance uniform float now = 0.0;
// Wind and rise, engine frame (m/s).
instance uniform vec3 drift = vec3(0.0);
instance uniform float fire_brightness = 0.0;
// Where the trail's own axes are in the engine: the noise is fixed to them.
instance uniform vec3 home = vec3(0.0);
instance uniform vec3 home_x = vec3(1.0, 0.0, 0.0);
instance uniform vec3 home_y = vec3(0.0, 1.0, 0.0);

uniform float lifetime = 12.0;
// Diameters (m) at birth and at the end of the life, and how fast it widens: 0.5 fast at first, 1 evenly.
uniform float start_size = 0.8;
uniform float end_size = 12.0;
uniform float widening = 0.5;
uniform float heat_time = 0.001;
uniform vec3 smoke_color : source_color = vec3(0.84, 0.84, 0.86);
uniform float opacity : hint_range(0.0, 1.0) = 0.55;
uniform vec3 fire_color : source_color = vec3(1.0, 0.5, 0.15);
uniform vec3 white_hot : source_color = vec3(1.0, 0.92, 0.75);
// Seconds until it is seen (water that must freeze first), how much it is torn (0..1), and how far it wanders (m/s2).
uniform float appears = 0.0;
uniform float torn = 0.8;
uniform float wander = 0.0;

varying flat vec4 v_a; // begin (view), radius drawn
varying flat vec4 v_b; // end
varying flat vec4 v_na; // way at the begin, density for the radius drawn
varying flat vec4 v_nb;
varying flat vec4 v_ages; // age of both ends (s), share of their life
varying flat vec2 v_strength;
varying flat float v_reach; // radius around the straight line
varying float v_cover;

vec3 wandered(float birth, float age, vec3 way) {
	vec3 one = normalize(cross(way, abs(way.y) < 0.9 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0)));
	float bend = wander * (0.12 * age + age * age);
	return (one * sin(birth * 21.0) + cross(way, one) * cos(birth * 17.4 + 1.0)) * bend * (0.55 + 0.45 * sin(birth * 5.3));
}

float radius_at(float t) {
	return 0.5 * mix(start_size, end_size, pow(max(t, 0.0), widening));
}

void vertex() {
	vec2 births = INSTANCE_CUSTOM.xy;
	vec2 ages = max(vec2(now) - births, vec2(0.0));
	vec2 share = clamp(ages / max(COLOR.rg * lifetime, vec2(0.01)), vec2(0.0), vec2(1.0));
	vec3 way_a = normalize(MODEL_MATRIX[0].xyz);
	vec3 way_b = normalize(MODEL_MATRIX[2].xyz);
	vec3 a = MODEL_MATRIX[3].xyz + drift * ages.x;
	vec3 b = MODEL_MATRIX[3].xyz + MODEL_MATRIX[1].xyz + drift * ages.y;
	if (wander > 0.0) {
		a += wandered(births.x, ages.x, way_a);
		b += wandered(births.y, ages.y, way_b);
	}
	a = (VIEW_MATRIX * vec4(a, 1.0)).xyz;
	b = (VIEW_MATRIX * vec4(b, 1.0)).xyz;
	way_a = normalize((VIEW_MATRIX * vec4(way_a, 0.0)).xyz);
	way_b = normalize((VIEW_MATRIX * vec4(way_b, 0.0)).xyz);
	// A thin trail far away is drawn a pixel wide, and fainter
	bool flat_view = PROJECTION_MATRIX[3][3] > 0.5;
	float pixel = 2.0 / (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y);
	vec2 real = vec2(radius_at(share.x), radius_at(share.y));
	vec2 least = flat_view ? vec2(pixel) : vec2(length(a), length(b)) * pixel;
	vec2 drawn = max(real, least * 0.9);
	v_a = vec4(a, drawn.x);
	v_b = vec4(b, drawn.y);
	v_na = vec4(way_a, real.x / drawn.x);
	v_nb = vec4(way_b, real.y / drawn.y);
	v_ages = vec4(ages, share);
	v_strength = INSTANCE_CUSTOM.zw;
	float bulge = length(b - a) * length(way_b - way_a) * 0.2;
	v_reach = max(drawn.x, drawn.y) + bulge;
	// The shape: eight sides, a little larger than the tube
	float at_end = step(0.0, VERTEX.y);
	vec3 way = at_end > 0.5 ? way_b : way_a;
	vec3 one = normalize(cross(way, abs(way.y) < 0.9 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0)));
	vec3 other = cross(way, one);
	float wide = v_reach * 1.09;
	VERTEX = mix(a, b, at_end) + (one * VERTEX.x + other * VERTEX.z) * wide + way * (at_end * 2.0 - 1.0) * wide * 0.06;
	if (share.y >= 1.0 && share.x >= 1.0 || max(v_strength.x, v_strength.y) <= 0.0) {
		VERTEX = vec3(0.0); // gone
	}
	NORMAL = vec3(0.0, 0.0, 1.0);
}

// Where the smoke of a place of the tube is on the noise, which stays where it was born.
vec3 noise_place(vec3 at, float age, mat4 to_world) {
	vec3 p = (to_world * vec4(at, 1.0)).xyz - home - drift * age;
	return vec3(dot(p, home_x), dot(p, home_y), dot(p, cross(home_x, home_y))) + vec3(0.0, 0.12, 0.07) * age;
}

void fragment() {
	bool flat_view = PROJECTION_MATRIX[3][3] > 0.5;
	vec3 eye = flat_view ? vec3(VERTEX.xy, 0.0) : vec3(0.0);
	vec3 ray = flat_view ? vec3(0.0, 0.0, -1.0) : normalize(VERTEX);
	vec3 a = v_a.xyz;
	vec3 b = v_b.xyz;
	float from = 0.05;
	float to = free_way(scene_depth, SCREEN_UV, INV_PROJECTION_MATRIX, ray);
	// Between the end planes
	float da = dot(ray, v_na.xyz);
	float ta = dot(a - eye, v_na.xyz) / (abs(da) > 1e-5 ? da : 1e-5);
	if (da > 0.0) { from = max(from, ta); } else { to = min(to, ta); }
	float db = dot(ray, v_nb.xyz);
	float tb = dot(b - eye, v_nb.xyz) / (abs(db) > 1e-5 ? db : 1e-5);
	if (db > 0.0) { to = min(to, tb); } else { from = max(from, tb); }
	// In the cylinder around the straight line
	vec3 line = (b - a) / max(length(b - a), 1e-5);
	vec3 across = ray - line * dot(ray, line);
	vec3 off = (eye - a) - line * dot(eye - a, line);
	float qa = dot(across, across);
	float qb = dot(across, off);
	float qc = dot(off, off) - v_reach * v_reach;
	float root = qb * qb - qa * qc;
	float whole = 1000.0; // way through the tube, without the end planes
	if (qa > 1e-8) {
		if (root <= 0.0) { discard; }
		root = sqrt(root);
		from = max(from, (-qb - root) / qa);
		to = min(to, (-qb + root) / qa);
		whole = 2.0 * root / qa;
	} else if (qc > 0.0) {
		discard;
	}
	if (to <= from) { discard; }

	float pixels = v_reach / (max(from, 0.1) * 2.0 / (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y));
	int steps = flat_view ? 7 : int(clamp(5.0 + pixels * 0.3, 7.0, 18.0));
	float step_long = (to - from) / float(steps);
	float s = from + step_long * mix(0.35, 0.65, dither(FRAGCOORD.xy));
	float clear = 1.0;
	vec3 out_from_axis = vec3(0.0);
	float weight = 0.0;
	float mean_s = 0.0;
	float mean_heat = 0.0;
	float mean_age = 0.0;
	float mean_radius = 0.0;
	float long = length(b - a);
	for (int i = 0; i < steps; i++) {
		vec3 p = eye + ray * s;
		float pa = max(dot(p - a, v_na.xyz), 0.0);
		float pb = max(dot(b - p, v_nb.xyz), 0.0);
		float u = pa / max(pa + pb, 1e-5);
		// The axis bends from one way into the other
		float u2 = u * u;
		float u3 = u2 * u;
		vec3 axis = a * (2.0 * u3 - 3.0 * u2 + 1.0) + b * (3.0 * u2 - 2.0 * u3) + (v_na.xyz * (u3 - 2.0 * u2 + u) + v_nb.xyz * (u3 - u2)) * long;
		vec3 q = p - axis;
		float radius = mix(v_a.w, v_b.w, u);
		float r = length(q) / radius;
		if (r < 1.0) {
			float age = mix(v_ages.x, v_ages.y, u);
			float t = mix(v_ages.z, v_ages.w, u);
			float n = 0.5;
			if (pixels > 2.0) {
				n = billows(noise_place(p, age, INV_VIEW_MATRIX), radius * 0.75);
			}
			float ragged = torn * (0.35 + 0.65 * smoothstep(0.0, 0.1, t));
			float body = smoothstep(1.0, 0.25, r + (0.52 - n) * 2.4 * ragged * smoothstep(0.0, 0.5, r + t)) * (1.0 - smoothstep(0.8, 1.0, r));
			float seen = (1.0 - smoothstep(0.35, 1.0, t)) * smoothstep(0.0, max(appears, 0.001), age);
			float cover = clamp(opacity * seen * mix(v_strength.x, v_strength.y, u), 0.0, 0.995);
			float thin = mix(v_na.w, v_nb.w, u);
			float met = 1.0 - exp(log(1.0 - cover) * body * step_long * thin / (1.1 * radius));
			float w = clear * met;
			out_from_axis += w * q / radius;
			mean_s += w * s;
			mean_heat += w * exp(-age / heat_time);
			mean_age += w * age;
			mean_radius += w * radius;
			weight += w;
			clear *= 1.0 - met;
			if (clear < (IR_CAMERA ? 0.0005 : 0.01)) { break; }
		}
		s += step_long;
	}
	if (weight < 0.002) { discard; }
	mean_s /= weight;
	float heat = mean_heat / weight;
	vec3 at = eye + ray * mean_s;
	vec3 bump = vec3(0.0);
	float shade = 1.0;
	if (pixels > 4.0) {
		float age = mean_age / weight;
		float size = mean_radius / weight * 0.75;
		float e = size * 0.35;
		float n0 = billows(noise_place(at, age, INV_VIEW_MATRIX), size);
		bump = vec3(n0 - billows(noise_place(at + vec3(e, 0.0, 0.0), age, INV_VIEW_MATRIX), size),
				n0 - billows(noise_place(at + vec3(0.0, e, 0.0), age, INV_VIEW_MATRIX), size), 0.0) * 2.6 * torn;
		shade = mix(0.8, 1.08, n0);
	}
	vec3 outwards = out_from_axis / weight;
	float away = dot(outwards, ray);
	outwards -= ray * 0.5 * (away + sqrt(away * away + 0.12)); // a sliver at an end plane may hold only the far side of the tube
	NORMAL = normalize(outwards * 1.3 + bump - ray * 0.35);
	// The light asks how thick the smoke is here, not how much of it lies in this piece
	v_cover = 1.0 - pow(1.0 - min(weight, 0.999), clamp(whole / (to - from), 1.0, 30.0));
	ALPHA = weight;
	ALBEDO = smoke_color * shade * (1.0 - 0.85 * heat);
	EMISSION = mix(fire_color, white_hot, heat * heat) * heat * heat * fire_brightness;
	LIGHT_VERTEX = at;
	vec4 clip = PROJECTION_MATRIX * vec4(at, 1.0);
	DEPTH = clip.z / clip.w;
	float ir_hot = smoothstep(0.02, 0.6, heat * heat);
	INFRARED(at, mix(ir_look.x, 0.7, ir_hot), mix(ir_look.y, 1.0, ir_hot), ir_warmth(mean_age / weight) + 1000.0 * heat * heat)
}

void light() {
	// A shadow of the sun is filled by the light from the rest of the cloud
	float shadow = LIGHT_IS_DIRECTIONAL ? mix(0.4, 1.0, ATTENUATION) : ATTENUATION;
	DIFFUSE_LIGHT += scattered(NORMAL, LIGHT, VIEW, v_cover) * shadow * LIGHT_COLOR;
}
