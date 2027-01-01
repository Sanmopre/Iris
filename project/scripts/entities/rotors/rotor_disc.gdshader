shader_type spatial;
// The blades of a turning rotor, blurred over the angle they sweep while a frame is shown (RotorDriver). The mesh is a disc
// about its y axis, UV.x: radius (0..1), UV.y: angle (share of a turn, from x towards -z).
//
// `profile` has the model's own blades seen from above, one row for each ring, summed up along the turn (RotorBlades): what a
// blade covers of the arc that passed over a point is the difference of two of its pixels. So a slow rotor shows smeared
// blades, a fast one a thin even veil, stripes on the tips become rings, and all of it from the shape of the model.
render_mode blend_mix, depth_draw_never, cull_disabled, shadows_disabled, diffuse_lambert_wrap;

#include "res://addons/iris_ir/shaders/ir_seen.gdshaderinc"

uniform sampler2D profile : filter_linear, repeat_disable;
// Blades catch the eye more than the light they take away: they flicker.
uniform float strength = 2.1;
// Turn of the rotor (share of a turn), and what it sweeps in a frame (share of a turn, positive).
instance uniform float turn = 0.0;
instance uniform float sweep = 0.1;
// 0: the blades are seen as they are, 1: only blurred.
instance uniform float blur = 1.0;

// Colour (times coverage) and coverage between angle 0 and x, over any number of turns.
vec4 covered(float x, float ring) {
	float whole = floor(x);
	vec2 size = vec2(textureSize(profile, 0));
	float u = ((x - whole) * (size.x - 1.0) + 0.5) / size.x;
	return textureLod(profile, vec2(u, ring), 0.0) + whole * textureLod(profile, vec2(1.0 - 0.5 / size.x, ring), 0.0);
}

void fragment() {
	float rings = float(textureSize(profile, 0).y);
	float ring = clamp(UV.x, 0.5 / rings, 1.0 - 0.5 / rings);
	float width = max(sweep, 0.002);
	float at = UV.y - turn;
	vec4 seen = (covered(at + width * 0.5, ring) - covered(at - width * 0.5, ring)) / width;
	float share = clamp(seen.a, 0.0, 1.0);
	// Seen at a flat angle, the eye looks through more of the blades' thickness
	float facing = max(abs(dot(NORMAL, VIEW)), 0.08);
	float alpha = 1.0 - pow(1.0 - min(share * strength, 0.98), min(1.0 / facing, 4.0));
	ALPHA = clamp(alpha * blur * smoothstep(1.0, 0.985, UV.x), 0.0, 1.0);
	ALBEDO = seen.rgb / max(seen.a, 1e-4);
	ROUGHNESS = 0.55;
	SPECULAR = 0.3;
	if (IR_CAMERA) { SPECULAR = 0.0; }
	INFRARED(VERTEX, 1.0, 1.0, 4.0)
}
