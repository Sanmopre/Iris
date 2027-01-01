shader_type spatial;
// The flames of a wildfire (Wildfire): each instance is one tongue on a square of the land that burns now. It knows when the front comes
// there and how long it burns, and grows and dies by itself. It faces the camera, and leans with the wind.
render_mode unshaded, blend_premul_alpha, depth_draw_never, cull_disabled, shadows_disabled, skip_vertex_transform, fog_disabled;

#include "res://addons/iris_ir/shaders/ir_seen.gdshaderinc"
#include "res://scripts/entities/effects/smoke_volume.gdshaderinc"

uniform float now = 0.0;         // seconds since the fire started
uniform float put_out = 1e9;
uniform float clock = 0.0;       // IrisTime.shader_time()
uniform vec3 wind = vec3(0.0);   // m/s, in the node's axes
uniform float brightness = 2.0;  // display units

// INSTANCE_CUSTOM: seconds until the front comes, seconds it burns, height (m), its own number
varying vec2 v_at;       // x: -1 to 1, y: 0 at the foot, 1 at the tip
varying flat vec4 v_own; // strength, its own number, height, width (m)

void vertex() {
	float age = now - INSTANCE_CUSTOM.x;
	float x = age / INSTANCE_CUSTOM.y;
	float seed = INSTANCE_CUSTOM.w;
	float strong = smoothstep(0.0, 0.10, x) * (1.0 - smoothstep(0.45, 1.0, x)) * (1.0 - smoothstep(0.0, 14.0, now - put_out));
	strong *= 0.62 + 0.5 * sin(clock * (0.9 + seed) + seed * 40.0) * sin(clock * 0.37 + seed * 91.0);
	v_at = vec2(UV.x * 2.0 - 1.0, 1.0 - UV.y);
	if (strong < 0.03 || INSTANCE_CUSTOM.x > put_out) {
		VERTEX = vec3(0.0, 0.0, 1.0);
		v_own = vec4(0.0);
	} else {
		float tall = INSTANCE_CUSTOM.z * (0.35 + 0.9 * strong);
		float wide = max(tall * 0.62, INSTANCE_CUSTOM.z * 0.45);
		v_own = vec4(strong, seed, tall, wide);
		vec3 up = (MODELVIEW_MATRIX * vec4(normalize(vec3(0.0, 1.0, 0.0) + wind * 0.085), 0.0)).xyz;
		vec3 foot = (MODELVIEW_MATRIX * vec4(0.0, -0.06 * tall, 0.0, 1.0)).xyz;
		vec3 to = PROJECTION_MATRIX[3][3] > 0.5 ? vec3(0.0, 0.0, -1.0) : normalize(foot);
		vec3 side = cross(to, up);
		float flat_on = length(side);
		side = flat_on > 0.05 ? side / flat_on : vec3(1.0, 0.0, 0.0);
		// From above the tongues are seen from their tips: round
		up = normalize(up + cross(side, to) * (1.0 - flat_on) * 0.6);
		VERTEX = foot + side * v_at.x * wide + up * v_at.y * tall * 1.25;
	}
	NORMAL = vec3(0.0, 0.0, 1.0);
}

void fragment() {
	if (v_own.x <= 0.0) {
		discard;
	}
	float t = clock + v_own.y * 53.0;
	vec2 p = v_at;
	float size = v_own.w * 2.0;
	// Gas that rolls upwards: large folds bend the tongue, small ones tear it
	vec3 q = vec3(p.x * v_own.w, p.y * v_own.z - t * (2.5 + 1.1 * sqrt(v_own.z)), t * 0.7 + v_own.y * 31.0) / size;
	float fold = grain_at(q * 2.6);
	p.x += (fold - 0.5) * 1.1 * p.y;
	float tear = grain_at(q * 5.5 + 9.1) * 0.55 + grain_at(q * 12.0 + 4.7) * 0.3 + grain_at(q * 26.0) * 0.15;
	float across = 1.0 - abs(p.x) / (0.22 + 0.62 * pow(max(1.0 - p.y, 0.0), 0.75));
	float body = across * 0.95 + (tear - 0.5) * 2.3 - p.y * 0.55 + 0.12;
	float cover = smoothstep(0.02, 0.42, body) * smoothstep(0.0, 0.07, p.y) * (1.0 - smoothstep(0.82, 1.0, p.y)) * smoothstep(1.0, 0.85, abs(v_at.x));
	if (cover < 0.004) {
		discard;
	}
	float hot = clamp(body * 0.85 - p.y * 0.35 + 0.12, 0.0, 1.0);
	vec3 colour = mix(vec3(0.72, 0.085, 0.008), vec3(1.0, 0.33, 0.04), smoothstep(0.0, 0.4, hot));
	colour = mix(colour, vec3(1.0, 0.68, 0.24), smoothstep(0.4, 0.95, hot));
	cover *= sqrt(v_own.x);
	ALBEDO = colour * brightness * (0.3 + 0.9 * hot) * cover;
	ALPHA = cover * 0.7;
	INFRARED_FLAME_PREMUL(VERTEX, cover * (ir_is_mwir(CAMERA_VISIBLE_LAYERS) ? 0.75 : 0.5), mix(850.0, 1200.0, hot))
}
