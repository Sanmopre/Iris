shader_type spatial;
render_mode cull_disabled, specular_schlick_ggx, depth_draw_never;
// Panes and lamp glasses of a vehicle of Iris' own.
#include "vehicle_move.gdshaderinc"
#include "vehicle_lamps.gdshaderinc"
#include "../effects/wet_surface.gdshaderinc"

uniform vec2 body_size = vec2(4.5, 1.5); // length, height

varying flat int kind;
varying vec3 rest;
varying vec3 rest_normal;
varying float looks_up;

void vertex() {
	kind = int(UV2.y * 255.0 + 0.5);
	rest = VERTEX;
	rest_normal = NORMAL;
	vehicle_move(VERTEX, NORMAL, int(UV2.x * 255.0 + 0.5));
	looks_up = NORMAL.y + 0.12; // it slides off a pane later than off a wall
	VERTEX.y += vehicle_snow_height(looks_up, snowed);
}

void fragment() {
	vec3 colour = COLOR.rgb * COLOR.rgb;
	float fresnel = pow(1.0 - clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0), 4.0);
	float open = kind == KIND_GLASS ? max(COLOR.a, 0.42) : COLOR.a * 0.75;
	ALBEDO = kind == KIND_GLASS ? min(colour, vec3(0.02)) : colour;
	ALPHA = clamp(mix(open, 0.95, fresnel), 0.0, 1.0) * (kind == KIND_GLASS ? 1.0 - 0.9 * stance.y : 1.0);
	float rough = 0.03;
	float pixel = length(fwidth(rest));
	if (weathered.z > 0.02 || stance.w > 0.1) {
		// Dust on the panes, but where the wipers went over the windscreen; a muddy rear window
		float n = wet_noise(rest.zy * 9.0 + rest.x * 5.0) * 0.6 + wet_noise(rest.xy * 27.0 + rest.z * 13.0) * 0.4;
		float veil = weathered.z * (1.0 - 0.75 * weathered.x);
		veil += 0.5 * stance.w * smoothstep(0.4, 0.8, abs(rest_normal.z)) * step(rest.z, 0.0) + 0.3 * stance.w * smoothstep(body_size.y * 0.75, body_size.y * 0.5, rest.y);
		if (abs(rest_normal.z) > 0.25 && rest.z > 0.0) {
			vec2 from = vec2(rest.x, rest.y - body_size.y * 0.6);
			float a = length(from - vec2(0.52, 0.0));
			float b = length(from - vec2(-0.12, 0.0));
			float wiped = min(smoothstep(0.6, 0.57, a) + smoothstep(0.6, 0.57, b), 1.0);
			veil *= 1.0 - 0.88 * wiped;
		}
		veil = clamp(veil * (0.15 + 0.55 * n), 0.0, 0.55);
		ALBEDO = mix(ALBEDO, vec3(0.27, 0.225, 0.165), veil / max(veil + ALPHA * (1.0 - veil), 0.01));
		ALPHA = 1.0 - (1.0 - ALPHA) * (1.0 - veil);
		rough = mix(rough, 0.75, veil);
	}
	if (weathered.x > 0.02) {
		vec4 drop = wet_drops(rest, rest_normal, weathered.x, weathered.y, pixel);
		if (drop.w > 0.0) {
			NORMAL = normalize(NORMAL + (VIEW_MATRIX * vec4(mat3(MODEL_MATRIX) * drop.xyz * 1.3, 0.0)).xyz);
			ALPHA = max(ALPHA, 0.35 + 0.3 * drop.w);
			ALBEDO = mix(ALBEDO, vec3(0.16, 0.17, 0.18), 0.35 * drop.w);
		}
	}
	float snow = vehicle_snow(rest, looks_up, snowed);
	ALBEDO = mix(ALBEDO, vec3(0.86, 0.875, 0.9), snow);
	ALPHA = mix(ALPHA, 1.0, snow);
	METALLIC = 0.0;
	ROUGHNESS = mix(rough, 0.85, snow);
	SPECULAR = 0.6;
}
