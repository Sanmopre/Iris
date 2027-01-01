shader_type spatial;
render_mode blend_premul_alpha, depth_draw_never, cull_back, specular_schlick_ggx, shadows_disabled;
// Drawn over the materials of an aircraft, a ship or an external vehicle (material_overlay): snow on what looks up, water, dust.
// EntityWeatherLooks sets the instance value.
#include "wet_surface.gdshaderinc"
#include "res://addons/iris_ir/shaders/ir_seen.gdshaderinc"

#include "entity_lying.gdshaderinc"

varying vec3 rest;

void vertex() {
	rest = entity_rest(VERTEX, MODEL_MATRIX);
	entity_lift(VERTEX, NORMAL, MODEL_MATRIX, 0.004);
}

void fragment() {
	float pixel = length(fwidth(rest));
	vec3 n = normalize(mat3(INV_VIEW_MATRIX) * NORMAL);
	vec4 fine = entity_fine(rest, pixel);
	float grain = entity_grain(rest, fine);

	// Dust: on all, more on top
	float dust = entity_dust(n, grain);
	vec3 colour = vec3(0.34, 0.285, 0.215) * dust;
	float there = dust;
	float rough = 0.95;
	float shine = 0.15 * dust;

	// Water: a film that darkens and shines, with drops in it
	float wet = entity_wet(n, dust);
	vec4 drop = wet_drops(rest, n, wet, lying.y, pixel);
	float film = wet * mix(0.5, 1.0, smoothstep(0.3, 0.7, grain));
	float dark = film * 0.22 + drop.w * 0.06;
	colour *= 1.0 - dark;
	there = 1.0 - (1.0 - there) * (1.0 - dark);
	rough = mix(rough, mix(0.13, 0.04, drop.w), min(film * 1.5, 1.0));
	shine = mix(shine, 0.5, film);

	// Snow
	float snow = entity_snow(n, grain, fine);
	colour = mix(colour, vec3(0.87, 0.885, 0.91) * (0.92 + 0.12 * fine.b), snow);
	there = mix(there, 1.0, snow);
	rough = mix(rough, 0.88, snow);
	shine = mix(shine, 0.4, snow);

	NORMAL = normalize(NORMAL + (VIEW_MATRIX * vec4(mat3(MODEL_MATRIX) * (drop.xyz * (1.0 - snow)), 0.0)).xyz + (VIEW_MATRIX * vec4((fine.rgb - 0.5) * 0.45 * snow, 0.0)).xyz);
	ALBEDO = colour;
	ALPHA = there;
	PREMUL_ALPHA_FACTOR = 1.0;
	ROUGHNESS = rough;
	SPECULAR = shine;
	INFRARED_NOTHING // (infrared cameras see it on the twin of what it lies on: entity_lying.gdshaderinc)
}
