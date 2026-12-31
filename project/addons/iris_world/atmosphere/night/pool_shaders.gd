extends RefCounted
## Shader code of the pools of light under the lamps (night/light_pools.gd).

const SurfaceShader := preload("res://addons/cesium_godot/atmosphere/surface_shader.gd")

## The map holds four squares around the camera, each four times as wide as the one before (half of the first one, m).
const LEVELS := 4
const FIRST_HALF := 384.0
const STEP := 4.0
## Heights in the map start this far below its middle (m).
const BASE := 400.0

const GLOBALS := {
	&"night_pools": RenderingServer.GLOBAL_VAR_TYPE_VEC4,
	&"night_pools_frame": RenderingServer.GLOBAL_VAR_TYPE_MAT4,
	&"night_pools_map": RenderingServer.GLOBAL_VAR_TYPE_SAMPLER2D,
}

const HEAD := """
global uniform vec4 night_pools;       // x: light under a lamp (display units, 0 = by day), y: size of the map (pixels)
global uniform mat4 night_pools_frame; // world -> metres from the middle of the map: x, height, z
global uniform sampler2D night_pools_map : filter_linear, repeat_disable; // rgb: light on level ground, a: that times the lamps' height

vec4 night_pools_level(vec2 at, float level, float half_size) {
	vec2 q = clamp(at / half_size * 0.5 + 0.5, vec2(1.5) / (night_pools.y * 0.5), vec2(1.0 - 1.5 / (night_pools.y * 0.5)));
	return textureLod(night_pools_map, (q + vec2(mod(level, 2.0), floor(level * 0.5))) * 0.5, 0.0);
}

// The light of the lamps around a point of a surface (world space)
vec3 night_pools_light(vec3 world, vec3 normal) {
	vec3 p = (night_pools_frame * vec4(world, 1.0)).xyz;
	float far = max(abs(p.x), abs(p.z));
	float half_size = FIRST_HALF;
	float level = 0.0;
	for (int i = 0; i < LEVELS - 1; i++) {
		if (far > half_size * 0.94) {
			half_size *= STEP;
			level += 1.0;
		}
	}
	float edge = far / half_size;
	if (edge > 0.98) {
		return vec3(0.0);
	}
	vec4 here = night_pools_level(p.xz, level, half_size);
	if (level < LAST) { // no line where the next, coarser square begins
		here = mix(here, night_pools_level(p.xz, level + 1.0, half_size * STEP), smoothstep(0.80, 0.94, edge));
	} else {
		here *= 1.0 - smoothstep(0.85, 0.98, edge);
	}
	float all = here.r + here.g + here.b;
	if (all < 0.002) {
		return vec3(0.0);
	}
	// Nothing above the lamps is lit: roofs stay dark
	float head = here.a / all - BASE;
	float below = smoothstep(0.3, 2.5, head - p.y);
	vec3 n = mat3(night_pools_frame) * normal;
	// Walls: the light comes from where the ground is brighter
	float texel = half_size * 4.0 / night_pools.y;
	vec2 step_to = vec2(max(texel, 1.5), 0.0);
	vec4 ax = night_pools_level(p.xz + step_to, level, half_size);
	vec4 az = night_pools_level(p.xz + step_to.yx, level, half_size);
	vec4 here_l = level < LAST ? night_pools_level(p.xz, level, half_size) : here;
	vec2 slope = vec2(ax.r + ax.g + ax.b, az.r + az.g + az.b) - vec2(here_l.r + here_l.g + here_l.b);
	vec2 towards = slope / (length(slope) + 0.02 * all + 1e-5);
	float wall = length(n.xz) * (0.35 + 0.65 * clamp(dot(n.xz, towards) + 0.25, 0.0, 1.0));
	float falls = max(n.y, 0.0) + wall * 0.8;
	return here.rgb * (falls * below * night_pools.x);
}
"""

const FRAGMENT := """
	if (night_pools.x > 0.0) { // light under the lamps
		EMISSION += ALBEDO * (1.0 - METALLIC) * night_pools_light((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz, normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz));
	}
"""


static func head() -> String:
	return HEAD.replace("FIRST_HALF", "%.1f" % FIRST_HALF).replace("LEVELS", str(LEVELS)).replace("STEP", "%.1f" % STEP) \
			.replace("LAST", "%.1f" % (LEVELS - 1)).replace("BASE", "%.1f" % BASE)


static func lines(kind: SurfaceShader.Kind) -> SurfaceShader.Lines:
	return SurfaceShader.Lines.new(head(), "", FRAGMENT) if kind.is_lit() else null
