shader_type spatial;
// The smoke column of a wildfire. WildfireSmoke bakes where the smoke is, how hot, and how much of the sun and the sky reaches
// it into a small volume (its cells grow with the distance from the fire); the fragment follows the ray through it, and adds the billows, which go with the air.
render_mode blend_mix, depth_draw_never, depth_test_disabled, cull_front, specular_disabled, skip_vertex_transform;

#include "res://addons/iris_ir/shaders/ir_seen.gdshaderinc"
#include "res://scripts/entities/effects/smoke_volume.gdshaderinc"

uniform sampler2D scene_depth : hint_depth_texture, filter_nearest, repeat_disable;
uniform sampler3D smoke : filter_linear, repeat_disable; // light lost per metre, K over the air, sun, sky
uniform vec3 box = vec3(6000.0, 3000.0, 3000.0); // length (from where it starts), height, width (m)
uniform vec3 corner = vec3(-500.0, -60.0, 0.0);  // where length and height start; the middle of the width
uniform vec3 drift = vec3(0.0);   // how far the air has gone (m), in the axes of the land
uniform vec2 heading = vec2(1.0, 0.0); // of the length, on the land (x east, z south)
uniform float glow = 1.0;         // display units: the light of the flames in the smoke
uniform vec3 colour : source_color = vec3(0.67, 0.65, 0.63);

// Times as long steps: the cloud mask of the smoke (WildfireSmoke) needs its place alone
const float COARSE = 1.0;

varying flat vec3 v_middle;
varying flat vec3 v_x;
varying flat vec3 v_y;
varying flat vec3 v_z;
varying float v_sun;
varying float v_cover;

void vertex() {
	mat3 axes = mat3(MODELVIEW_MATRIX);
	v_middle = MODELVIEW_MATRIX[3].xyz;
	v_x = axes * vec3(heading.x, 0.0, heading.y);
	v_y = axes[1];
	v_z = axes * vec3(-heading.y, 0.0, heading.x);
	vec3 p = corner + (VERTEX + vec3(0.5, 0.5, 0.0)) * box;
	VERTEX = v_middle + v_x * p.x + v_y * p.y + v_z * p.z;
	NORMAL = vec3(0.0, 0.0, 1.0);
}

vec3 in_cells(vec3 p) {
	vec3 u = (p - corner) / box;
	float w = u.z * 2.0;
	return vec3(sqrt(clamp(u.x, 0.0, 1.0)), pow(clamp(u.y, 0.0, 1.0), 1.0 / 1.6), 0.5 + 0.5 * asinh(clamp(w, -1.0, 1.0) * 3.0) / 1.8184465);
}

void fragment() {
	bool flat_view = PROJECTION_MATRIX[3][3] > 0.5;
	vec3 eye = flat_view ? vec3(VERTEX.xy, 0.0) : vec3(0.0);
	vec3 ray = flat_view ? vec3(0.0, 0.0, -1.0) : normalize(VERTEX);
	float to = free_way(scene_depth, SCREEN_UV, INV_PROJECTION_MATRIX, ray);
	vec3 e = eye - v_middle;
	e = vec3(dot(e, v_x), dot(e, v_y), dot(e, v_z));
	vec3 d = vec3(dot(ray, v_x), dot(ray, v_y), dot(ray, v_z));
	d = mix(d, vec3(1e-5), lessThan(abs(d), vec3(1e-5)));
	vec3 low = corner - vec3(0.0, 0.0, box.z * 0.5);
	vec3 a = (low - e) / d;
	vec3 b = (low + box - e) / d;
	vec3 near_side = min(a, b);
	vec3 far_side = max(a, b);
	float s = max(max(near_side.x, near_side.y), max(near_side.z, 0.05));
	to = min(to, min(far_side.x, min(far_side.y, far_side.z)));
	if (to <= s) {
		discard;
	}
	float rough = dither(FRAGCOORD.xy);
	float clear = 1.0;
	float weight = 0.0;
	float mean_s = 0.0;
	float sun = 0.0;
	float sky = 0.0;
	float warm = 0.0;
	float pale = 0.0;
	vec3 light = vec3(0.0);
	float stride = max(5.0, s * 0.011);
	s += stride * rough;
	float enough = IR_CAMERA ? 0.0005 : 0.01; // (what is left shows through in the infrared)
	for (int i = 0; i < 150; i++) {
		if (s >= to || clear < enough) {
			break;
		}
		vec3 p = e + d * s;
		stride = max(5.0, s * 0.011) * (1.0 + 0.0012 * max(p.x, 0.0)) * COARSE;
		vec4 c = textureLod(smoke, in_cells(p), 0.0);
		if (c.r < 1e-6) {
			s += stride * 2.2; // nothing here
			continue;
		}
		float size = clamp(7.0 + max(p.y, 0.0) * 0.17 + max(p.x, 0.0) * 0.035, 7.0, 190.0);
		vec3 there = vec3(p.x * heading.x - p.z * heading.y, p.y, p.x * heading.y + p.z * heading.x) - drift;
		if (COARSE < 2.0) {
			// Large folds move the whole column in and out: the volume alone is too coarse for its edge
			vec3 folds = vec3(grain_at(there / 38.0), grain_at(there / 38.0 + 9.7), grain_at(there / 38.0 + 21.3)) - 0.5;
			c = textureLod(smoke, in_cells(p + folds * min(size * 2.0, 50.0)), 0.0);
		}
		stride = min(stride, to - s + 0.5);
		// Billows as large as the column is wide there, cut out of it where it is thick, and streaks in the haze far away
		float n = billows(there, size);
		float thick = 1.0 - exp(-c.r * size * 2.2);
		float cut = smoothstep(0.0, 0.16, thick - (0.70 - n) * 3.0);
		float rho = c.r * mix(0.25 + 1.5 * smoothstep(0.35, 0.7, n), cut * 1.7, smoothstep(0.05, 0.3, thick));
		if (rho > 1e-5) {
			float met = 1.0 - exp(-rho * stride);
			float w = clear * met;
			// A fold lies in the shade of those around it
			float fold = smoothstep(0.4, 0.64, n);
			sun += w * c.b * mix(0.3, 1.2, fold);
			sky += w * c.a * mix(0.6, 1.1, fold);
			warm += w * c.g;
			pale += w * smoothstep(300.0, 3000.0, p.x + p.y);
			float fire = clamp(c.g / 260.0, 0.0, 1.0);
			light += w * mix(vec3(1.0, 0.16, 0.015), vec3(1.0, 0.45, 0.12), fire) * fire * fire * (0.35 + 1.3 * (1.0 - fold));
			mean_s += w * s;
			weight += w;
			clear *= 1.0 - met;
		}
		s += stride;
	}
	if (weight < 0.004) {
		discard;
	}
	mean_s /= weight;
	vec3 at = eye + ray * mean_s;
	v_sun = sun / weight;
	v_cover = weight;
	NORMAL = v_y;
	ALBEDO = mix(colour * vec3(0.76, 0.72, 0.68), min(colour * 1.15, vec3(0.95)), pale / weight);
	AO = clamp(sky / weight, 0.0, 1.0);
	AO_LIGHT_AFFECT = 0.0;
	EMISSION = light / weight * glow;
	ALPHA = min(weight, 1.0);
	LIGHT_VERTEX = at;
	vec4 clip = PROJECTION_MATRIX * vec4(at, 1.0);
	DEPTH = clip.z / clip.w;
	INFRARED(at, 0.06, 0.16, warm / weight)
}

void light() {
	float c = dot(-VIEW, LIGHT);
	float forward = 0.36 / pow(1.36 - 1.2 * c, 1.5);
	float lit = (0.10 + 0.95 * v_sun) * (0.85 + forward * mix(0.5, 0.1, v_cover)) / PI;
	DIFFUSE_LIGHT += lit * ATTENUATION * LIGHT_COLOR;
}
