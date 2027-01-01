shader_type spatial;
// Water thrown up by a ship's bow (ShipSpray): one camera-facing puff of drops for each MultiMesh instance, written once; its way is
// worked out here from its age: up, slowed by the air, down again, and off with the wind.
//
// Instance: origin = where it leaves the water; basis x = its velocity (m/s), y = up. COLOR.a: opacity. INSTANCE_CUSTOM: x birth, y seed,
// z size (m), w lifetime (s), + 100: a lump of water that keeps together, in place of mist.
render_mode blend_mix, depth_draw_never, cull_disabled, diffuse_lambert_wrap, specular_disabled, skip_vertex_transform;

#include "res://addons/iris_ir/shaders/ir_seen.gdshaderinc"

uniform sampler2D scene_depth : hint_depth_texture, filter_nearest, repeat_disable;
uniform sampler2D drops : filter_linear_mipmap, repeat_enable, hint_default_white; // the sea's foam.png
instance uniform float now = 0.0;
instance uniform vec3 wind = vec3(0.0);

varying flat vec4 v_puff; // age (share), seed, size, lump
varying flat float v_alpha;
varying flat vec3 v_up;

void vertex() {
	float age = now - INSTANCE_CUSTOM.x;
	float lump = floor(INSTANCE_CUSTOM.w / 100.0);
	float lifetime = max(INSTANCE_CUSTOM.w - lump * 100.0, 0.01);
	float t = age / lifetime;
	float a = max(age, 0.0);
	vec3 velocity = MODEL_MATRIX[0].xyz;
	vec3 up = normalize(MODEL_MATRIX[1].xyz);
	float drag = mix(1.6, 0.35, lump);
	float gone = (1.0 - exp(-drag * a)) / drag;
	// mist falls slowly, lumps as fast as anything
	float fall = 9.81 / drag * (a - gone) * mix(0.55, 1.0, lump);
	vec3 at = MODEL_MATRIX[3].xyz + velocity * gone - up * fall + wind * (a - gone) * mix(0.7, 0.1, lump);
	float size = INSTANCE_CUSTOM.z * mix(0.35 + 1.25 * sqrt(clamp(t, 0.0, 1.0)), 0.6 + 0.6 * t, lump) * step(0.0, age) * step(age, lifetime);
	vec3 moving = (VIEW_MATRIX * vec4(velocity * exp(-drag * a) - up * 9.81 * a * 0.7, 0.0)).xyz;
	vec2 along = length(moving.xy) > 0.01 ? normalize(moving.xy) : vec2(0.0, 1.0);
	float stretch = 1.0 + 0.09 * length(moving.xy);
	vec2 corner = VERTEX.xy * size;
	corner = along * corner.y * stretch + vec2(along.y, -along.x) * corner.x;
	v_puff = vec4(clamp(t, 0.0, 1.0), INSTANCE_CUSTOM.y, size, lump);
	v_alpha = COLOR.a;
	v_up = (VIEW_MATRIX * vec4(up, 0.0)).xyz;
	VERTEX = (VIEW_MATRIX * vec4(at, 1.0)).xyz + vec3(corner, 0.0);
	NORMAL = vec3(0.0, 0.0, 1.0);
}

void fragment() {
	vec2 c = UV * 2.0 - 1.0;
	float r = length(c);
	float t = v_puff.x;
	vec2 turned = mat2(vec2(cos(v_puff.y * 40.0), sin(v_puff.y * 40.0)), vec2(-sin(v_puff.y * 40.0), cos(v_puff.y * 40.0))) * c;
	vec3 torn = texture(drops, turned * 0.10 + v_puff.y * vec2(7.31, 3.17)).rgb;
	float fine = texture(drops, turned * mix(0.30, 0.42, v_puff.w) + v_puff.y * vec2(5.7, 9.1)).g;
	float round = smoothstep(1.0, 0.1, r);
	// dense at first, then only drops are left of it
	float left = mix(0.92, 0.32, sqrt(t)) * round;
	float cover = smoothstep(1.0 - left, 1.35 - left, torn.r * 0.45 + fine * 0.62);
	// mist between the drops
	float mist = round * round * (0.3 + 0.7 * torn.r) * mix(0.30, 0.12, v_puff.w);
	cover = 1.0 - (1.0 - cover) * (1.0 - mist);
	float behind = texture(scene_depth, SCREEN_UV).r;
	vec4 there = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, behind, 1.0);
	float soft = clamp((VERTEX.z - there.z / there.w) / (0.3 * v_puff.z + 0.05), 0.0, 1.0) * smoothstep(0.3, 1.2, -VERTEX.z);
	ALPHA = clamp(cover * v_alpha * smoothstep(0.0, 0.06, t) * pow(1.0 - t, 0.9) * soft, 0.0, 1.0);
	ALBEDO = vec3(0.93, 0.95, 0.96) * (0.88 + 0.12 * fine);
	// light goes through it from everywhere: mostly lit as the foam on the water is
	NORMAL = normalize(v_up + 0.35 * vec3(c.x, -c.y, 0.8));
	BACKLIGHT = vec3(0.5);
	INFRARED(VERTEX, 0.8, 0.9, -1.0)
}
