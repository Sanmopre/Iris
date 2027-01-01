shader_type spatial;
render_mode blend_premul_alpha, depth_draw_never, cull_back, specular_schlick_ggx, shadows_disabled;
// Drawn over the materials of an aircraft, a ship or an external vehicle (material_overlay): snow on what looks up, water, dust.
// EntityWeatherLooks sets the instance value.
#include "wet_surface.gdshaderinc"
#include "res://addons/iris_ir/shaders/ir_seen.gdshaderinc"

instance uniform vec4 lying : instance_index(8) = vec4(0.0); // wet 0..1, rain now 0..1, dust 0..1, snow (m)
global uniform sampler3D ground_weather_noise : filter_linear, repeat_enable;

varying vec3 rest;

void vertex() {
	rest = VERTEX * vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	vec3 n = normalize(mat3(MODEL_MATRIX) * NORMAL);
	float lift = 0.004 + max(lying.w - 0.006, 0.0) * smoothstep(0.5, 0.85, n.y);
	VERTEX += inverse(mat3(MODEL_MATRIX)) * mix(n, vec3(0.0, 1.0, 0.0), smoothstep(0.5, 0.85, n.y)) * lift;
}

void fragment() {
	float pixel = length(fwidth(rest));
	vec3 n = normalize(mat3(INV_VIEW_MATRIX) * NORMAL);
	vec4 wide = textureLod(ground_weather_noise, rest / 7.0, 0.0);
	vec4 fine = mix(textureLod(ground_weather_noise, rest / 0.9, 0.0), vec4(0.5), smoothstep(0.02, 0.12, pixel));
	float grain = wide.r * 0.5 + fine.g * 0.5;

	// Dust: on all, more on top
	float dust = clamp(lying.z * (0.25 + 0.5 * smoothstep(-0.2, 0.8, n.y)) * (0.3 + 1.4 * grain), 0.0, 0.8);
	vec3 colour = vec3(0.34, 0.285, 0.215) * dust;
	float there = dust;
	float rough = 0.95;
	float shine = 0.15 * dust;

	// Water: a film that darkens and shines, with drops in it
	float wet = lying.x * (1.0 - 0.5 * dust) * smoothstep(-0.75, 0.0, n.y);
	vec4 drop = wet_drops(rest, n, wet, lying.y, pixel);
	float film = wet * mix(0.5, 1.0, smoothstep(0.3, 0.7, grain));
	float dark = film * 0.22 + drop.w * 0.06;
	colour *= 1.0 - dark;
	there = 1.0 - (1.0 - there) * (1.0 - dark);
	rough = mix(rough, mix(0.13, 0.04, drop.w), min(film * 1.5, 1.0));
	shine = mix(shine, 0.5, film);

	// Snow
	float lies = smoothstep(0.5, 0.82, n.y + (fine.r - 0.5) * 0.25);
	float snow = smoothstep(0.0, 0.25, lying.w * lies / 0.012 - grain * 0.9);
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
	INFRARED_NOTHING // (infrared cameras see the twin of what it lies on)
}
