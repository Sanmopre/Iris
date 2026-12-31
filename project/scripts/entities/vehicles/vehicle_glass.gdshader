shader_type spatial;
render_mode cull_disabled, specular_schlick_ggx, depth_draw_never;
// Panes and lamp glasses of a vehicle of Iris' own.
#include "vehicle_move.gdshaderinc"
#include "vehicle_lamps.gdshaderinc"

varying flat int kind;
varying vec3 rest;
varying float looks_up;

void vertex() {
	kind = int(UV2.y * 255.0 + 0.5);
	rest = VERTEX;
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
	float snow = vehicle_snow(rest, looks_up, snowed);
	ALBEDO = mix(ALBEDO, vec3(0.86, 0.875, 0.9), snow);
	ALPHA = mix(ALPHA, 1.0, snow);
	METALLIC = 0.0;
	ROUGHNESS = mix(0.03, 0.85, snow);
	SPECULAR = 0.6;
}
