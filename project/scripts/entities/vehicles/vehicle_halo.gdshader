shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, skip_vertex_transform, shadows_disabled;
// The glare of a vehicle's lamps, and the lamps themselves once they are smaller than a pixel: a square per lamp that faces the
// camera, never smaller than a few pixels, as bright as the lamp's intensity spread over it.
#include "vehicle_move.gdshaderinc"
#include "vehicle_lamps.gdshaderinc"

varying flat vec3 light;

void vertex() {
	int kind = int(UV2.y * 255.0 + 0.5);
	vec2 corner = UV * 2.0 - 1.0;
	light = vec3(0.0);
	vec3 centre = VERTEX - vec3(corner * 0.02, 0.0);
	vec3 out_of = NORMAL;
	VERTEX = vec3(0.0, 0.0, 10.0);
	if (lamp_lit(kind) && stance.y < 0.5) {
		vehicle_move(centre, out_of, int(UV2.x * 255.0 + 0.5));
		vec3 at = (MODELVIEW_MATRIX * vec4(centre, 1.0)).xyz;
		vec3 way = normalize((MODELVIEW_MATRIX * vec4(out_of, 0.0)).xyz);
		vec2 power = LAMP_POWER[kind - 10];
		float d = length(at);
		float c = clamp(dot(way, -at / d), 0.0, 1.0);
		bool around = power.y > 0.9;
		float candela = power.x * (around ? 1.0 : max(pow(c, 5.0), power.y * step(0.02, c)));
		float pixel = 2.0 * d / (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y);
		float size = max(clamp(0.1 + 0.012 * sqrt(candela) * 0.35, 0.1, 0.55), 2.2 * pixel);
		float shown = candela * vehicle_light.x / (size * size);
		// Close by the lens shows its light itself, and only a little of it is scattered around it; as a point it is all there is.
		// Compressed: glare grows slowly with the light
		float point = 2.2 * pixel / size;
		shown *= mix(0.004, 1.0, point * point);
		float most = mix(0.7, 6.0, point);
		shown = most * shown / (shown + most);
		if (shown > 0.02) {
			light = LAMP_COLOUR[kind - 10] * shown;
			// In front of the lamp it belongs to
			VERTEX = at * (1.0 - min(0.25 / d, 0.5)) + vec3(corner * size, 0.0);
		}
	}
	NORMAL = vec3(0.0, 0.0, 1.0);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float core = exp(-r * r * 14.0);
	float glare = 0.1 * pow(clamp(1.0 - r, 0.0, 1.0), 2.0);
	ALBEDO = light * (core + glare);
}
