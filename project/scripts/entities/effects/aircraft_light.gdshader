shader_type spatial;
// The lamps of an aircraft (AircraftLights): one MultiMesh per aircraft, one instance per lamp. A lamp is a camera-facing
// sprite as bright as its luminous intensity makes it: near, the lamp's own size; far, at least min_pixels wide and dimmer by
// as much as it is wider, so it fades with the square of the distance as a real one does.
//
// The instance's axes are the lamp's: +Z where it shines, +Y up, +X along a strip. Each camera gets the lamp's light in its own
// direction. COLOR: colour x intensity (cd / 100), a: radius (m). INSTANCE_CUSTOM: x half angle (rad; > 0: a horizontal
// sector as of navigation lights; < 0: a beam that wide, with a little stray light), y flash (Flash in aircraft_lights.gd), z phase
// (0..1), w half length of a strip (m).
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, skip_vertex_transform, fog_disabled, shadows_disabled;

#include "res://addons/iris_ir/shaders/ir_seen.gdshaderinc"

// Display units per cd/m2, and seconds on the shared clock (IrisTime.shader_time()): the same for all aircraft.
uniform float exposure = 0.0000085;
uniform float clock = 0.0;
// Haze and fog in front (1/m).
uniform float extinction = 0.0;
uniform float brightness_scale = 1.0;
uniform float min_pixels = 1.1;
// Display value that very bright lamps approach: they grow instead.
uniform float brightest = 7.0;
// Half-size of the sprite, in radii.
const float EXTENT = 5.0;

varying flat vec3 v_color;
varying vec2 v_at; // from the lamp, in radii
varying flat float v_half; // half length of the strip on screen, in radii

// The same as AircraftLights.flash_level().
float flash_level(float kind, float phase) {
	if (kind < 0.5) {
		return 1.0;
	}
	if (kind < 1.5) { // beacon
		float t = fract(clock / 1.2 + phase) * 1.2;
		return smoothstep(0.0, 0.05, t) * (1.0 - smoothstep(0.13, 0.25, t));
	}
	float t = fract(clock / 1.1 + phase) * 1.1; // strobe: a double flash
	return max(step(t, 0.06), step(0.18, t) * step(t, 0.24));
}

void vertex() {
	mat3 axes = mat3(normalize(MODEL_MATRIX[0].xyz), normalize(MODEL_MATRIX[1].xyz), normalize(MODEL_MATRIX[2].xyz));
	vec3 centre = (MODELVIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float dist = max(length(centre), 0.01);
	vec3 to_camera = normalize(CAMERA_POSITION_WORLD - MODEL_MATRIX[3].xyz) * axes; // in the lamp's axes

	float edge = INSTANCE_CUSTOM.x;
	float shown;
	if (edge > 0.0) {
		float angle = abs(atan(to_camera.x, to_camera.z));
		shown = 1.0 - smoothstep(edge - 0.05, edge + 0.05, angle);
	} else {
		float angle = acos(clamp(to_camera.z, -1.0, 1.0)) / -edge;
		shown = exp(-1.4 * angle * angle) + 0.0015 * smoothstep(-0.1, 0.3, to_camera.z);
	}
	shown *= flash_level(INSTANCE_CUSTOM.y, INSTANCE_CUSTOM.z) * exp(-extinction * dist) * brightness_scale;

	float metres_per_pixel = 2.0 * dist / (PROJECTION_MATRIX[1][1] * VIEWPORT_SIZE.y);
	float radius = COLOR.a;
	float widest = min_pixels * metres_per_pixel;
	radius = sqrt(radius * radius + widest * widest);
	vec3 strip = (VIEW_MATRIX * vec4(axes[0] * INSTANCE_CUSTOM.w, 0.0)).xyz;
	float half_length = length(strip.xy);

	float peak = max(COLOR.r, max(COLOR.g, COLOR.b));
	float level = peak * 100.0 * exposure * shown / (3.1416 * radius * radius + 4.0 * radius * half_length);
	float display = level / (1.0 + level / brightest);
	radius *= 1.0 + 0.16 * log2(1.0 + level / brightest); // the glare of a bright lamp
	v_color = peak > 0.0 ? COLOR.rgb / peak * display : vec3(0.0);
	v_half = half_length / radius;

	vec2 along = half_length > 1e-4 ? strip.xy / half_length : vec2(1.0, 0.0);
	v_at = VERTEX.xy * 2.0 * vec2(EXTENT + v_half, EXTENT);
	vec2 corner = (along * v_at.x + vec2(-along.y, along.x) * v_at.y) * radius;
	// A little towards the camera: the lamp stands out of the skin it is mounted on
	vec3 towards = -normalize(centre) * min(0.12, dist * 0.3);
	VERTEX = display > 0.0005 ? centre + towards + vec3(corner, 0.0) : vec3(0.0, 0.0, 1.0);
	NORMAL = vec3(0.0, 0.0, 1.0);
}

void fragment() {
	float r = length(vec2(max(abs(v_at.x) - v_half, 0.0), v_at.y));
	float edge = 1.0 - smoothstep(0.6 * EXTENT, EXTENT, r);
	// The lamp turns white in its middle when it is brighter than the screen
	float white = clamp((max(v_color.r, max(v_color.g, v_color.b)) - 2.0) * 0.1, 0.0, 0.35);
	float core = exp(-r * r);
	ALBEDO = mix(v_color, vec3(dot(v_color, vec3(0.6))), white * core) * (core + 0.06 * exp(-r)) * edge;
	INFRARED_NOTHING
}
