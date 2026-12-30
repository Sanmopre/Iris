shader_type spatial;
render_mode cull_disabled, specular_schlick_ggx, depth_draw_never;
// Panes and lamp glasses of a vehicle of Iris' own.
#include "vehicle_move.gdshaderinc"
#include "vehicle_lamps.gdshaderinc"

varying flat int kind;

void vertex() {
	kind = int(UV2.y * 255.0 + 0.5);
	vehicle_move(VERTEX, NORMAL, int(UV2.x * 255.0 + 0.5));
}

void fragment() {
	vec3 colour = COLOR.rgb * COLOR.rgb;
	float fresnel = pow(1.0 - clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0), 4.0);
	float open = kind == KIND_GLASS ? max(COLOR.a, 0.42) : COLOR.a * 0.75;
	ALBEDO = kind == KIND_GLASS ? min(colour, vec3(0.02)) : colour;
	ALPHA = clamp(mix(open, 0.95, fresnel), 0.0, 1.0) * (kind == KIND_GLASS ? 1.0 - 0.9 * stance.y : 1.0);
	METALLIC = 0.0;
	ROUGHNESS = 0.03;
	SPECULAR = 0.6;
}
