extends RefCounted
## Compute shaders of SunShade (sun_shade.gd): how high the shade of the mountains reaches, and where valleys are.
## All in the frame of the map: metres, x and z along its sides, y up, the middle of the map at (0, 0, 0).

## Texels of a side of the map of the ground and of the shade over it.
const MAP_SIZE := 1024
## Texels of a side of the map of the valleys.
const VALLEY_SIZE := 256
## Height where nothing is known of the ground: no tiles there.
const NOTHING := -100000.0

## Depth seen from straight above -> height of the ground.
const HEIGHTS := """
#version 450
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
layout(set = 0, binding = 0) uniform sampler2D depth_texture;
layout(set = 0, binding = 1, r32f) uniform restrict writeonly image2D heights;
layout(push_constant, std430) uniform Push {
	mat4 inv_projection;
	float eye;     // height of the camera
	float nothing;
	ivec2 unused;
} pc;

void main() {
	ivec2 id = ivec2(gl_GlobalInvocationID.xy);
	ivec2 size = imageSize(heights);
	if (id.x >= size.x || id.y >= size.y) {
		return;
	}
	vec2 uv = (vec2(id) + 0.5) / vec2(size);
	float depth = textureLod(depth_texture, uv, 0.0).r;
	vec4 v = pc.inv_projection * vec4(uv * 2.0 - 1.0, depth, 1.0);
	imageStore(heights, id, vec4(depth <= 0.0 ? pc.nothing : pc.eye + v.z / v.w));
}
"""

## The height below which a place is in the shade of the ground: the highest of all lines that come down from the ground
## towards the sun. Each step takes the map of the last one at twice the distance, so ten steps see a thousand texels.
const SHADE := """
#version 450
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
layout(set = 0, binding = 0) uniform sampler2D last;
layout(set = 0, binding = 1, r32f) uniform restrict writeonly image2D next;
layout(push_constant, std430) uniform Push {
	vec2 towards; // to the sun, in map coordinates (0..1)
	float lower;  // how much the line comes down over that distance (m)
	float nothing;
} pc;

void main() {
	ivec2 id = ivec2(gl_GlobalInvocationID.xy);
	ivec2 size = imageSize(next);
	if (id.x >= size.x || id.y >= size.y) {
		return;
	}
	vec2 uv = (vec2(id) + 0.5) / vec2(size);
	float here = texelFetch(last, id, 0).r;
	vec2 there = uv + pc.towards;
	if (all(greaterThan(there, vec2(0.0))) && all(lessThan(there, vec2(1.0)))) {
		// Between a texel with ground and one without, the mean would be a pit
		float high = textureLod(last, there, 0.0).r;
		if (high < -20000.0) {
			high = texelFetch(last, ivec2(there * vec2(size)), 0).r;
		}
		here = max(here, high - pc.lower);
	}
	imageStore(next, id, vec4(here));
}
"""

## The floor of the valleys (r) and the mean height of the land around them (g): the lowest ground nearby, smoothed.
const VALLEYS := """
#version 450
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
layout(set = 0, binding = 0) uniform sampler2D from;
layout(set = 0, binding = 1, rg32f) uniform restrict writeonly image2D to;
layout(push_constant, std430) uniform Push {
	ivec2 along;
	int step; // 0: lowest and mean ground of each texel, 1: lowest nearby, 2: smooth
	int reach;
} pc;

void main() {
	ivec2 id = ivec2(gl_GlobalInvocationID.xy);
	ivec2 size = imageSize(to);
	if (id.x >= size.x || id.y >= size.y) {
		return;
	}
	if (pc.step == 0) {
		int n = textureSize(from, 0).x / size.x;
		float low = 1e9;
		vec2 sum = vec2(0.0);
		for (int y = 0; y < n; y++) {
			for (int x = 0; x < n; x++) {
				float h = texelFetch(from, id * n + ivec2(x, y), 0).r;
				if (h > -50000.0) {
					low = min(low, h);
					sum += vec2(h, 1.0);
				}
			}
		}
		imageStore(to, id, sum.y > 0.0 ? vec4(low, sum.x / sum.y, 0.0, 0.0) : vec4(1e9, 1e9, 0.0, 0.0));
		return;
	}
	float low = 1e9;
	vec3 sum = vec3(0.0);
	for (int i = -pc.reach; i <= pc.reach; i++) {
		vec2 h = texelFetch(from, clamp(id + pc.along * i, ivec2(0), size - 1), 0).rg;
		if (h.x > 1e8) {
			continue;
		}
		low = min(low, h.x);
		float w = exp(-2.0 * float(i * i) / float(pc.reach * pc.reach));
		sum += vec3(h, 1.0) * w;
	}
	if (sum.z <= 0.0) {
		imageStore(to, id, vec4(1e9, 1e9, 0.0, 0.0));
	} else if (pc.step == 1) {
		imageStore(to, id, vec4(low, sum.y / sum.z, 0.0, 0.0));
	} else {
		imageStore(to, id, vec4(sum.xy / sum.z, 0.0, 0.0));
	}
}
"""

## For the shaders that light the air and distant surfaces: whether the sun gets to a point. SHADE_AT is the first of four
## bindings (SunShade.add_uniforms).
const LOOK_UP := """
layout(set = 0, binding = SHADE_AT, std430) restrict readonly buffer Shade {
	mat4 to_map;     // engine -> map of the ground (m)
	vec4 ground;     // x side of the map (m), y strength of the mountains' shade (0: none), z how soft its edge is (m)
	vec4 cloud_near; // the clouds' shadow maps: middle (engine, on the plane of the lowest base), w side (m)
	vec4 cloud_far;
	vec4 clouds;     // strength of the near and the far map (0: none), z strength of the shade in the air
	vec4 sun;        // direction to the sun
} sh;
layout(set = 0, binding = SHADE_AT + 1) uniform sampler2D shade_ground;
layout(set = 0, binding = SHADE_AT + 2) uniform sampler2D shade_cloud_near;
layout(set = 0, binding = SHADE_AT + 3) uniform sampler2D shade_cloud_far;

// The share of the sun's light that the ground leaves at W (engine, m). apart: how far towards the sun it starts to look (m),
// for points of the ground itself.
float light_past_ground(vec3 W, float apart) {
	if (sh.ground.y <= 0.0) {
		return 1.0;
	}
	vec3 m = (sh.to_map * vec4(W + sh.sun.xyz * apart, 1.0)).xyz;
	vec2 uv = m.xz / sh.ground.x + 0.5;
	float inside = min(min(uv.x, uv.y), min(1.0 - uv.x, 1.0 - uv.y));
	if (inside <= 0.0) {
		return 1.0;
	}
	float s = textureLod(shade_ground, uv, 0.0).r;
	return mix(1.0, smoothstep(-sh.ground.z, sh.ground.z, m.y - s), sh.ground.y * smoothstep(0.0, 0.06, inside));
}

float light_in_cloud_map(sampler2D map, vec4 frame, vec3 W, out float inside) {
	inside = 0.0;
	if (sh.sun.y < 0.02 || W.y > frame.y) {
		return 1.0;
	}
	vec2 Q = W.xz + sh.sun.xz * ((frame.y - W.y) / sh.sun.y);
	vec2 uv = (Q - frame.xz) / frame.w + 0.5;
	inside = smoothstep(0.0, 0.08, min(min(uv.x, uv.y), min(1.0 - uv.x, 1.0 - uv.y)));
	return inside > 0.0 ? textureLod(map, uv, 0.0).r : 1.0;
}

// The share that the clouds leave at W.
float light_past_clouds(vec3 W) {
	float inside;
	float t = 1.0;
	if (sh.clouds.y > 0.0) {
		float far = light_in_cloud_map(shade_cloud_far, sh.cloud_far, W, inside);
		t = mix(1.0, far, inside * sh.clouds.y);
	}
	if (sh.clouds.x > 0.0) {
		float near = light_in_cloud_map(shade_cloud_near, sh.cloud_near, W, inside);
		t = mix(t, mix(1.0, near, sh.clouds.x), inside);
	}
	return t;
}
"""

## The light that the air on a ray would scatter if no mountain and no cloud stood in the sun's way, but does not: to be
## taken from the evenly lit air. Needs AERIAL_SEGMENT and LOOK_UP. o: the ray's start (km, planet centre at the origin),
## W: the same in the engine (m), jitter: 0..1.
const SHADED_AIR := """
vec3 shaded_air(vec3 o, vec3 W, vec3 d, float t_max, vec3 sun, float jitter, int steps) {
	if (sh.clouds.z <= 0.0 || (sh.ground.y <= 0.0 && sh.clouds.x <= 0.0 && sh.clouds.y <= 0.0) || sun.y < -0.05) {
		return vec3(0.0);
	}
	float cos_theta = dot(sun, d);
	float phase_r = rayleigh_phase(cos_theta);
	float phase_m = cornette_shanks_phase(p.mie.z, cos_theta);
	vec3 missing = vec3(0.0);
	vec3 throughput = vec3(1.0);
	float t0 = 0.0;
	for (int i = 0; i < steps; i++) {
		float t1 = t_max * pow(float(i + 1) / float(steps), 1.7);
		float dt = t1 - t0;
		float t = mix(t0, t1, jitter);
		t0 = t1;
		vec3 P = o + t * d;
		float pr = length(P);
		Medium m = sample_medium(pr);
		vec3 sample_t = exp(-m.extinction * dt);
		vec3 at = W + d * (t * 1000.0);
		float ground = light_past_ground(at, 0.0);
		float clouds = light_past_clouds(at);
		if (ground * clouds < 0.998) {
			float mu = dot(sun, P / pr);
			vec3 S = vec3(0.0);
			if (ray_sphere(P, sun, p.radii.x) < 0.0) {
				S = transmittance_to_top(pr, mu) * (m.rayleigh_scattering * phase_r + m.mie_scattering * phase_m) * (1.0 - ground * clouds);
			}
			// Under clouds, less light comes from the sky too
			S += multiscattering(pr, mu) * m.scattering * (0.35 * (1.0 - clouds) + 0.15 * (1.0 - ground));
			missing += throughput * (S - S * sample_t) / max(m.extinction, vec3(1e-9));
		}
		throughput *= sample_t;
	}
	return missing * p.sun_color.xyz * sh.clouds.z;
}
"""
