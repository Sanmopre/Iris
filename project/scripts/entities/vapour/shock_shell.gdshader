shader_type spatial;
// A shock wave of an aircraft faster than sound (AircraftVapour): a cone from the nose or the tail, as open as the Mach number says.
// The air behind it is denser and bends the light, so the eye sees it only edge-on, as a thin line that is bright outside and dark
// inside. It multiplies what is behind it: as faint by day as by night, over the sky as over the sea.
render_mode unshaded, blend_mul, depth_draw_never, cull_disabled, fog_disabled, shadows_disabled;

#include "res://addons/iris_ir/shaders/ir_seen.gdshaderinc"

// How far aft the cone goes for each metre outwards, its radius (m), how strong, and how far it stands before the nose (m).
instance uniform vec4 shell = vec4(1.0, 30.0, 0.1, 0.0);

varying float v_out;

void vertex() {
	// The mesh: a cylinder of radius 1; from its top (y = 0.5) to its bottom the cone goes outwards
	float t = 0.5 - VERTEX.y;
	vec2 around = normalize(vec2(VERTEX.x, VERTEX.z) + vec2(1e-6, 0.0));
	float r = t * t * shell.y;
	// Blunt at the tip: a bow wave stands a little before the nose
	float blunt = max(shell.w, 0.05);
	float back = shell.x * (sqrt(r * r + blunt * blunt) - blunt) - shell.w;
	VERTEX = vec3(around * r, back);
	float slope = shell.x * r / sqrt(r * r + blunt * blunt);
	NORMAL = normalize(vec3(around * slope, -1.0));
	v_out = t;
}

void fragment() {
	float edge = 1.0 - abs(dot(normalize(NORMAL), normalize(VIEW)));
	float bright = smoothstep(0.93, 0.985, edge);
	float dark = smoothstep(0.8, 0.9, edge) * (1.0 - smoothstep(0.9, 0.97, edge));
	float fade = smoothstep(0.0, 0.06, v_out) * pow(1.0 - v_out, 1.5);
	ALBEDO = vec3(1.0 + shell.z * fade * (bright - 0.7 * dark));
	INFRARED_NOTHING
}
