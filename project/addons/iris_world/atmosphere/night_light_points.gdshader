shader_type spatial;
// The lamps of a town as points of light: the light sprites of the loader (a quad for each lamp, its four corners at one place, UV
// says which) drawn as NightLights wants them. A lamp of `size` metres near; far away a few pixels that hold the light which
// reaches the camera, at most `brightest` (a lamp 10 km away is still brighter than anything the night's exposure can show).
// The glow falls to exactly 0 inside the quad. It writes no depth: thousands of them lie over each other.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled, skip_vertex_transform;

#include "night_light_areas.gdshaderinc"

uniform vec3 color = vec3(1.0, 0.78, 0.52);
uniform float energy = 0.0;     // display value of a sprite of `size`, not limited
uniform float brightest = 4.0;  // display value
uniform float size = 0.9;
uniform vec2 pixels = vec2(4.0, 2.2); // least width of a sprite near (to 500 m) and far (from 6 km)
uniform vec2 fade = vec2(20000.0, 40000.0);
uniform float extinction = 0.0;
uniform vec2 appear = vec2(-2.0, -1.0); // nearer than this there are none (m)
uniform vec4 earth = vec4(0.0); // its centre (world) and radius: hides what is behind the horizon (radius 0: no)

varying vec3 v_color;
varying float v_near; // 1 = close by: a small bright middle in a faint halo, not a ball of light

void vertex() {
	vec3 centre = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float dist = length(centre);
	bool flat_view = PROJECTION_MATRIX[3][3] > 0.5; // an orthogonal camera (the pictures of BouncedLight)
	float metres_per_pixel = 2.0 * (flat_view ? 1.0 : dist) / (PROJECTION_MATRIX[1][1] * VIEWPORT_SIZE.y);
	float px = mix(pixels.x, pixels.y, smoothstep(500.0, 6000.0, dist)) * metres_per_pixel;
	float s = sqrt(size * size + px * px);
	float strength = max(COLOR.r, max(COLOR.g, COLOR.b)); // (of the lights of far towns)
	float light = energy * strength * (size * size) / (s * s);
	// Far lamps get weaker as the eye sees it, not cut off at one brightness
	float shown = brightest * pow(light / (light + brightest * 6.0), 0.5) * exp(-extinction * dist) * (1.0 - smoothstep(fade.x, fade.y, dist))
			* light_area_level((MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz);
	shown *= smoothstep(appear.x, appear.y, dist);
	if (earth.w > 0.0) {
		vec3 way = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz - CAMERA_POSITION_WORLD;
		vec3 to_middle = earth.xyz - CAMERA_POSITION_WORLD;
		float along = clamp(dot(to_middle, way) / dot(way, way), 0.0, 1.0);
		// (in two steps: the squares of these lengths have too few digits)
		float gap = length(to_middle - way * along) - earth.w;
		shown *= along < 0.999 ? smoothstep(-40.0, 0.0, gap) : 1.0;
	}
	v_near = 1.0 - smoothstep(40.0, 250.0, dist);
	v_color = color * COLOR.rgb / max(strength, 1e-4) * shown;
	vec3 towards = -normalize(centre) * min(0.6 + dist * 0.002, dist * 0.3);
	VERTEX = centre + towards + vec3((UV * 2.0 - 1.0) * (shown > 0.0 && !flat_view ? s : 0.0), 0.0);
}

void fragment() {
	float r2 = dot(UV * 2.0 - 1.0, UV * 2.0 - 1.0);
	ALBEDO = v_color;
	ALPHA = mix(exp(-12.0 * r2) * 0.8 + exp(-3.0 * r2) * 0.2, exp(-60.0 * r2) * 0.93 + exp(-5.0 * r2) * 0.07, v_near) * smoothstep(1.0, 0.6, r2);
}
