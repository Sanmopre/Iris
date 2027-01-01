extends RefCounted
## Shaders of GroundWeather: the map of what is under the open sky, and the code that makes the materials of the scene
## wet and white.

const SurfaceShader := preload("res://addons/cesium_godot/atmosphere/surface_shader.gd")

## Side of the map: pixels and metres (25 cm a pixel).
const MAP_SIZE := 1024
const MAP_METRES := 256.0
## The camera of the map sees this layer only: tiles, no vehicles, no particles.
const MAP_LAYER := 1 << 26
## Period of the noise's coordinates (m): every size it is used in divides this.
const WRAP := 1024.0
## Height stored where there is nothing.
const NOTHING := -10000.0

const GLOBALS := {
	&"ground_weather": RenderingServer.GLOBAL_VAR_TYPE_VEC4,
	&"ground_weather_rain": RenderingServer.GLOBAL_VAR_TYPE_VEC4,
	&"ground_weather_frame": RenderingServer.GLOBAL_VAR_TYPE_MAT4,
	&"ground_weather_earth": RenderingServer.GLOBAL_VAR_TYPE_MAT4,
	&"ground_weather_map": RenderingServer.GLOBAL_VAR_TYPE_SAMPLER2D,
	&"ground_weather_places": RenderingServer.GLOBAL_VAR_TYPE_MAT4,
	&"ground_weather_stores": RenderingServer.GLOBAL_VAR_TYPE_MAT4,
	&"ground_weather_noise": RenderingServer.GLOBAL_VAR_TYPE_SAMPLER3D,
	&"ground_weather_snow": RenderingServer.GLOBAL_VAR_TYPE_VEC4,
	&"ground_weather_tracks": RenderingServer.GLOBAL_VAR_TYPE_SAMPLER2D,
	&"ground_weather_tracks_frame": RenderingServer.GLOBAL_VAR_TYPE_MAT4,
	&"ground_weather_line": RenderingServer.GLOBAL_VAR_TYPE_VEC4,
	&"ground_weather_place_lines": RenderingServer.GLOBAL_VAR_TYPE_MAT4,
	&"ground_weather_ice": RenderingServer.GLOBAL_VAR_TYPE_VEC4,
}

## The depth seen from above to heights (r), and how much lower each place lies than its surroundings (g, in metres):
## that is where water stays, along kerbs and in worn hollows.
const MAP := """#version 450
layout(local_size_x = 8, local_size_y = 8) in;
layout(set = 0, binding = 0) uniform sampler2D depth_texture;
layout(set = 0, binding = 1, rg32f) uniform image2D target;
layout(push_constant, std430) uniform Push {
	mat4 inv_projection;
	float eye; // height of the camera
	float nothing;
	int hollows; // 0: heights, 1: hollows
	int pad;
} pc;

float height(ivec2 id) {
	return imageLoad(target, clamp(id, ivec2(0), imageSize(target) - 1)).r;
}

void main() {
	ivec2 id = ivec2(gl_GlobalInvocationID.xy);
	ivec2 size = imageSize(target);
	if (any(greaterThanEqual(id, size))) {
		return;
	}
	if (pc.hollows == 0) {
		vec2 uv = (vec2(id) + 0.5) / vec2(size);
		float depth = textureLod(depth_texture, uv, 0.0).r;
		float h = pc.nothing;
		if (depth > 0.0) {
			vec4 p = pc.inv_projection * vec4(uv * 2.0 - 1.0, depth, 1.0);
			h = pc.eye + p.z / p.w;
		}
		imageStore(target, id, vec4(h, 0.0, 0.0, 0.0));
		return;
	}
	float h = height(id);
	float sum = 0.0;
	float slope = 0.0;
	const ivec2 PAIRS[8] = ivec2[8](ivec2(2, 0), ivec2(0, 2), ivec2(2, 2), ivec2(2, -2), ivec2(5, 1), ivec2(-1, 5), ivec2(4, 4), ivec2(4, -4));
	for (int i = 0; i < 8; i++) {
		float a = height(id + PAIRS[i]) - h;
		float b = height(id - PAIRS[i]) - h;
		// A wall, a car: not a slope. An edge down: the water runs off
		a = a > 0.3 ? min(max(-b, 0.0), 0.02) : max(a, -0.3);
		b = b > 0.3 ? min(max(-a, 0.0), 0.02) : max(b, -0.3);
		sum += (a + b) * 0.5;
		slope = max(slope, abs(a - b) / (length(vec2(PAIRS[i])) * 0.5));
	}
	float hollow = sum / 8.0;
	// Down a steep street it runs away
	hollow -= smoothstep(0.05, 0.14, slope) * 0.03;
	imageStore(target, id, vec4(h, hollow, 0.0, 0.0));
}
"""

## What every lit material of the scene gets: global uniforms and functions ...
const HEAD := """
global uniform vec4 ground_weather;       // film of water 0..1, puddles 0..1, snow (m), 1 = the map is there
global uniform vec4 ground_weather_rain;  // xyz: where the rain comes from (world), length: how hard; w: time (s)
global uniform mat4 ground_weather_frame; // world -> map (x, z: 0..1, y: height)
global uniform mat4 ground_weather_earth; // world -> coordinates fixed to the Earth, for the noise
global uniform mat4 ground_weather_places; // up to 4 places of their own: middle (world x, z), half sizes; 0: none
global uniform mat4 ground_weather_stores; // each: film, puddles, snow as above, width of the border (below 0: a rectangle)
global uniform sampler2D ground_weather_map : filter_linear, repeat_disable;
global uniform sampler3D ground_weather_noise : filter_linear, repeat_enable;
global uniform vec4 ground_weather_snow;  // x: share of its depth by which snow raises a surface; y: 1 = there are tracks
global uniform sampler2D ground_weather_tracks : filter_linear, repeat_disable; // pressed snow seen from above
global uniform mat4 ground_weather_tracks_frame; // world -> that picture (x, z: 0..1, y: height)

global uniform vec4 ground_weather_line;  // x height of the snow line (world y at the origin), y over how many metres the snow
                                          // begins there (0: no line), z how much lower it lies on north slopes (m)
global uniform mat4 ground_weather_place_lines; // the places' own: x and y as above, z ice
global uniform vec4 ground_weather_ice;   // x ice 0..1, y how much more snow lies on north slopes, less on south ones: 0..1

vec3 gw_up(vec3 p) {
	return normalize(p + vec3(0.0, 6371000.0, 0.0));
}

// Above the snow line: 0..1, with a ragged edge. n: how the ground lies there
float gw_above(vec2 line, vec3 p, vec3 n) {
	if (line.y <= 0.0) {
		return 1.0;
	}
	float high = p.y + dot(p.xz, p.xz) * 0.5 / 6371000.0 - line.x;
	high += ground_weather_line.z * clamp(-n.z * 2.0, -1.0, 1.0) * smoothstep(0.5, 0.75, n.y); // north is -z; slopes, not the sides of trees and houses
	if (abs(high) < line.y * 2.5) {
		vec3 e = (ground_weather_earth * vec4(p, 1.0)).xyz;
		high += line.y * ((textureLod(ground_weather_noise, e / 1024.0, 0.0).b - 0.5) * 1.4
				+ (textureLod(ground_weather_noise, e / 256.0, 0.0).r - 0.5) * 0.9 + (textureLod(ground_weather_noise, e / 64.0, 0.0).g - 0.5) * 0.5);
	}
	return smoothstep(-0.5 * line.y, 0.5 * line.y, high);
}

// Above the line the cold keeps the water away, and the snow gets deep only higher up: its first centimetres are white already
vec4 gw_lined(vec4 now, vec2 line, vec3 p, vec3 n) {
	if (line.y > 0.0 && now.z > 0.0) {
		float above = gw_above(line, p, n);
		now.xy *= 1.0 - 0.85 * above;
		now.z *= above * above * above;
	}
	return now;
}

// Film of water, puddles, snow (m) and ice at a place under the open sky. n: how the ground lies there
vec4 gw_all(vec3 p, vec3 n) {
	vec4 now = gw_lined(vec4(ground_weather.xyz, ground_weather_ice.x), ground_weather_line.xy, p, n);
	for (int i = 0; i < 4; i++) {
		vec4 place = ground_weather_places[i];
		if (place.z <= 0.0) {
			break;
		}
		vec4 store = ground_weather_stores[i];
		vec4 more = ground_weather_place_lines[i];
		vec2 q = abs(p.xz - place.xy);
		float inside = store.w > 0.0 ? (1.0 - length(q / place.zw)) * min(place.z, place.w) : min(place.z - q.x, place.w - q.y);
		float share = smoothstep(0.0, abs(store.w), inside);
		if (share > 0.0 && share < 1.0) {
			// An uneven border, kilometres wide. A little snow is as white as much of it: it has to end sooner.
			float uneven = textureLod(ground_weather_noise, vec3((p.xz - place.xy) / 9000.0, 0.5), 0.0).g;
			share = clamp(share + (uneven - 0.5) * 2.5 * share * (1.0 - share), 0.0, 1.0);
		}
		if (share > 0.0) {
			now = mix(now, gw_lined(vec4(store.xyz, more.z), more.xy, p, n), vec4(share, share, share * share * share * share, share));
		}
	}
	return now;
}

vec3 gw_here(vec3 p) {
	return gw_all(p, vec3(0.0, 1.0, 0.0)).xyz;
}

// Share of the open sky's rain and snow that falls on a place: what lies higher shelters it, with a soft edge
float gw_open(vec3 p, vec3 n, out float hollow) {
	hollow = 0.0;
	if (ground_weather.w < 0.5) {
		return 1.0;
	}
	// A wall is judged from in front of it, or its own eaves and cornice would always keep it dry
	vec3 at = (ground_weather_frame * vec4(p + vec3(n.x, 0.0, n.z) * 0.45, 1.0)).xyz;
	vec2 edge = min(at.xz, 1.0 - at.xz) * 256.0;
	float inside = clamp(min(edge.x, edge.y) / 8.0, 0.0, 1.0);
	if (inside <= 0.0) {
		return 1.0;
	}
	hollow = textureLod(ground_weather_map, at.xz, 0.0).g * inside;
	float open = 0.0;
	for (int i = 0; i < 4; i++) {
		vec2 o = vec2(float(i & 1) * 2.0 - 1.0, float(i >> 1) * 2.0 - 1.0) * (0.35 / 256.0);
		vec2 texel = (at.xz + o) * 1024.0 - 0.5;
		vec4 top = textureGather(ground_weather_map, (floor(texel) + 1.0) / 1024.0, 0);
		vec4 free = vec4(1.0) - smoothstep(vec4(at.y + 0.25), vec4(at.y + 0.6), top);
		vec2 f = fract(texel);
		open += mix(mix(free.w, free.z, f.x), mix(free.x, free.y, f.x), f.y) * 0.25;
	}
	return mix(1.0, open, inside);
}

// Puddles stand where a place is lower (gw_low) than their shore
float gw_low(float hollow, vec4 wide, vec4 mid, vec4 fine) {
	return clamp(hollow * 22.0, -0.6, 0.55) + (wide.r - 0.5) * 0.7 + (mid.g - 0.5) * 0.9 + (fine.r - 0.5) * 0.16;
}

float gw_shore(float puddles) {
	return mix(0.85, 0.38, sqrt(puddles));
}

// Snow on a place: 0..1. snow: its depth (m) under the open sky; noise: r wide, g small
float gw_snow(float snow, vec3 n, float up, float open, vec2 noise, float share) {
	float lies = smoothstep(0.35, 0.8, up + (noise.g - 0.5) * 0.25);
	float depth = snow * open * lies * share;
	// The first centimetres lie in patches
	return smoothstep(0.0, 0.16, depth / 0.009 - (noise.r * 0.55 + noise.g * 0.45) * 1.25);
}

// The highest thing around a place of the map (4 pixels)
float gw_highest(vec2 uv) {
	vec4 top = textureGather(ground_weather_map, uv, 0);
	return max(max(top.x, top.y), max(top.z, top.w));
}

// Snow has a thickness: how far up a vertex goes (m). most: more does not stay on this surface.
// A roof rises, and with it the upper edge of the wall under it, so that no gap opens between them
float gw_raise(vec3 p, vec3 n, float most) {
	float snow = min(max(gw_here(p).z - 0.008, 0.0), most) * ground_weather_snow.x;
	if (snow < 0.001 || ground_weather.w < 0.5) {
		return 0.0;
	}
	vec3 up = gw_up(p);
	float level = dot(n, up);
	vec2 at = (ground_weather_frame * vec4(p, 1.0)).xz;
	vec2 border = min(at, 1.0 - at) * 256.0;
	snow *= smoothstep(4.0, 40.0, min(border.x, border.y)); // farther away nobody sees it
	if (snow < 0.001 || level < -0.3) {
		return 0.0;
	}
	float hollow;
	float lies = smoothstep(0.30, 0.62, level);
	if (level < 0.62) {
		vec3 out_there = normalize(n - up * level) * 0.2;
		vec3 inside = (ground_weather_frame * vec4(p - out_there, 1.0)).xyz;
		float above = gw_highest(inside.xz) - inside.y;
		if (above > -0.06 && above < 0.16) {
			lies = 1.0;
			p -= out_there;
		}
	}
	if (lies <= 0.0) {
		return 0.0;
	}
	float uneven = textureLod(ground_weather_noise, (ground_weather_earth * vec4(p, 1.0)).xyz / 16.0, 0.0).r;
	return snow * lies * gw_open(p, up, hollow) * (0.75 + 0.5 * uneven);
}

// The same for a vertex of a mesh
float gw_raise_vertex(inout vec3 vertex, vec3 normal, mat4 model, float most) {
	vec3 p = (model * vec4(vertex, 1.0)).xyz;
	float by = gw_raise(p, normalize(mat3(model) * normal), most);
	if (by > 0.0) {
		vertex += inverse(mat3(model)) * (gw_up(p) * by);
	}
	return by;
}

// How far the snow is pressed down by wheels and feet: 0..1
float gw_pressed(vec3 p) {
	if (ground_weather_snow.y < 0.5) {
		return 0.0;
	}
	vec3 at = (ground_weather_tracks_frame * vec4(p, 1.0)).xyz;
	vec2 border = min(at.xz, 1.0 - at.xz) * 64.0;
	return textureLod(ground_weather_tracks, at.xz, 0.0).r * smoothstep(0.0, 3.0, min(border.x, border.y));
}
"""

const _FRAGMENT_HEAD := """
uniform vec4 ground_weather_kind = vec4(1.0, 1.0, 1.0, 0.0); // how much snow stays, puddles, film of water; w: sieve
uniform float ground_weather_most = 1.0; // the most snow that stays on it (m)
varying float gw_raised;

vec2 gw_hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	q += dot(q, q.yzx + 33.33);
	return fract((q.xx + q.yz) * q.zy);
}

// Slopes of the rings that drops make on a puddle
vec2 gw_rings(vec2 p, float t, float amount) {
	vec2 slope = vec2(0.0);
	for (int i = 0; i < 3; i++) {
		vec2 q = p * (3.2 + float(i) * 0.9) + float(i) * 17.3;
		vec2 cell = floor(q);
		vec2 h = gw_hash(cell + float(i) * 7.0);
		float clock = t * (1.1 + 0.3 * h.y) + h.x * 9.0;
		vec2 place = gw_hash(cell + floor(clock) * 13.7);
		if (place.x > amount) {
			continue;
		}
		float age = fract(clock);
		vec2 d = fract(q) - 0.3 - 0.4 * gw_hash(cell + floor(clock) * 5.1);
		float r = length(d);
		float w = (r - age * 0.45) * 38.0;
		slope += d / max(r, 1e-3) * sin(w) * exp(-w * w * 0.06) * (1.0 - age) * smoothstep(0.5, 0.35, r);
	}
	return slope;
}
"""

## ... this at the end of their vertex(); the map itself is taken without the snow ...
const _VERTEX := """
	gw_raised = 0.0;
	if ((CAMERA_VISIBLE_LAYERS & 67108864u) == 0u) {
		gw_raised = gw_raise_vertex(VERTEX, NORMAL, MODEL_MATRIX, ground_weather_most);
	}
"""

## ... and this at the end of their fragment(), before the bounced light looks at the result.
const _TAIL := """
	SIEVE
	{
		// Differences between pixels have to be taken outside of any branch
		vec3 gw_p = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
		float gw_pixel = max(length(dFdx(VERTEX)), length(dFdy(VERTEX)));
		vec3 gw_n = normalize(mat3(INV_VIEW_MATRIX) * NORMAL);
		vec4 gw_now = gw_all(gw_p, gw_n);
		if (max(max(gw_now.x, gw_now.w), max(gw_now.y, gw_now.z)) > 0.001) {
			mat3 gw_view = mat3(VIEW_MATRIX);
			// The sun clears the south slopes first
			gw_now.z *= 1.0 - ground_weather_ice.y * clamp(gw_n.z * 2.0, -0.8, 0.8);
			vec3 gw_top = gw_up(gw_p);
			float gw_level = dot(gw_n, gw_top);
			float gw_hollow;
			float gw_free = gw_open(gw_p, gw_n, gw_hollow);
			vec3 gw_e = (ground_weather_earth * vec4(gw_p, 1.0)).xyz;
			// Noise in three sizes; what is smaller than a pixel goes over into its mean
			vec4 gw_wide = textureLod(ground_weather_noise, gw_e / 128.0, 0.0);
			vec4 gw_mid = textureLod(ground_weather_noise, gw_e / 16.0, 0.0);
			vec4 gw_fine = textureLod(ground_weather_noise, gw_e / 2.0, 0.0);
			vec4 gw_grain = textureLod(ground_weather_noise, gw_e * 2.0, 0.0);
			gw_mid = mix(gw_mid, vec4(0.5), smoothstep(0.3, 2.0, gw_pixel));
			gw_fine = mix(gw_fine, vec4(0.5), smoothstep(0.04, 0.25, gw_pixel));
			gw_grain = mix(gw_grain, vec4(0.5), smoothstep(0.01, 0.06, gw_pixel));

			float gw_white = gw_snow(gw_now.z, gw_n, gw_level, gw_free, vec2(gw_mid.r * 0.6 + gw_wide.g * 0.4, gw_fine.g * 0.6 + gw_grain.g * 0.4), ground_weather_kind.x);
			// The side of the snow on a wall's upper edge
			if (gw_raised > 0.002 && gw_level < 0.62) {
				vec3 gw_in = (ground_weather_frame * vec4(gw_p - normalize(gw_n - gw_top * gw_level) * 0.2, 1.0)).xyz;
				float gw_over = gw_in.y - gw_highest(gw_in.xz) + (gw_grain.r - 0.5) * 0.02;
				gw_white = max(gw_white, smoothstep(-0.03, -0.01, gw_over) * (1.0 - smoothstep(0.02, 0.04, gw_over - gw_raised)));
			}
			float gw_press = gw_white > 0.0 && gw_level > 0.5 ? gw_pressed(gw_p) : 0.0;
			// Little snow is gone under a wheel, much of it stays as ice
			gw_white *= 1.0 - gw_press * (1.0 - 0.75 * smoothstep(0.015, 0.06, gw_now.z));

			// Water: a film on all that the rain reaches; walls get little of it, more on the side of the wind, in streaks
			vec3 gw_from = ground_weather_rain.xyz;
			float gw_beaten = clamp(dot(gw_n, gw_from) * 1.5, 0.0, 1.0);
			float gw_wall = mix(0.25, 1.0, gw_beaten) * smoothstep(-0.2, 0.05, gw_level);
			float gw_reach = mix(gw_wall, 1.0, smoothstep(0.1, 0.6, gw_level));
			// Splashes and drips carry some of it to the edge of dry places
			float gw_film = smoothstep(0.0, 0.7, gw_free) * gw_reach;
			gw_film = smoothstep(0.0, 1.0, gw_now.x * gw_film * 1.9 - (gw_mid.b * 0.5 + gw_fine.b * 0.4) * (1.0 - gw_now.x * gw_film * 0.8));
			// Drying ground stays dark longest where it is low
			gw_film = max(gw_film, smoothstep(0.0, 0.02, gw_hollow) * smoothstep(0.02, 0.3, gw_now.y) * gw_free * 0.8);
			gw_film *= ground_weather_kind.z;

			// Puddles: on flat ground, where it is lower than around, with ragged edges
			float gw_pool = 0.0;
			float gw_flat = smoothstep(0.985, 0.997, gw_level) * step(0.01, ground_weather_kind.y) * smoothstep(0.3, 0.9, gw_free);
			if (gw_now.y > 0.001 && gw_flat > 0.0) {
				float low = gw_low(gw_hollow, gw_wide, gw_mid, gw_fine);
				float shore = gw_shore(gw_now.y) + (1.0 - ground_weather_kind.y) * 0.25;
				gw_pool = smoothstep(shore, shore + 0.07 + gw_pixel * 0.2, low) * gw_flat;
				gw_film = max(gw_film, smoothstep(shore - 0.25, shore, low) * gw_flat);
			}
			gw_film *= 1.0 - gw_white;
			gw_pool *= 1.0 - gw_white;

			// Ice: puddles freeze over, and glaze lies in patches on roads and runways, thick where water stood
			if (gw_now.w > 0.001 && gw_level > 0.3) {
				float gw_even = smoothstep(0.95, 0.99, gw_level) * smoothstep(0.2, 0.8, gw_free) * step(0.01, ground_weather_kind.y);
				float gw_thick = clamp(gw_hollow * 16.0, -0.3, 0.4) + (gw_wide.b - 0.5) * 1.1 + (gw_mid.a - 0.5) * 1.1 + (gw_fine.r - 0.5) * 0.25;
				float gw_rim = mix(0.62, -0.45, gw_now.w) + (1.0 - ground_weather_kind.y) * 0.35;
				float gw_glaze = smoothstep(gw_rim, gw_rim + 0.1 + gw_pixel * 0.2, gw_thick) * gw_even;
				float gw_frozen = gw_pool * smoothstep(0.0, 0.25, gw_now.w);
				gw_pool -= gw_frozen;
				gw_glaze = max(gw_glaze * (1.0 - gw_white), gw_frozen);
				// Hoar on all else that looks up
				float gw_hoar = gw_now.w * smoothstep(0.3, 0.9, gw_level) * gw_free * (1.0 - gw_white) * (1.0 - gw_glaze) * (0.12 + 0.3 * gw_grain.b * gw_fine.a * 2.0);
				ALBEDO = mix(ALBEDO, vec3(0.80, 0.84, 0.88), gw_hoar);
				if (gw_glaze > 0.0) {
					// Clear at its rim, where the road shows dark through it, milky where it is thick; with cracks and air in it
					float gw_milk = smoothstep(0.1, 0.55, gw_thick - gw_rim) * (0.35 + 0.65 * gw_fine.g);
					float gw_near = 1.0 - smoothstep(0.02, 0.1, gw_pixel);
					float gw_crack = (1.0 - smoothstep(0.0, 0.012, abs(gw_mid.r - 0.5))) + (1.0 - smoothstep(0.0, 0.02, abs(gw_fine.b - 0.47))) * 0.6;
					vec3 gw_under = mix(ALBEDO * 0.62, vec3(0.50, 0.56, 0.61), gw_milk * 0.62);
					ALBEDO = mix(ALBEDO, mix(gw_under, vec3(0.72, 0.77, 0.80), min(gw_crack, 1.0) * gw_near * 0.45), gw_glaze);
					ROUGHNESS = mix(ROUGHNESS, 0.06 + 0.16 * gw_milk + 0.1 * gw_grain.r, gw_glaze);
					METALLIC *= 1.0 - gw_glaze;
					SPECULAR = mix(SPECULAR, 0.34, gw_glaze);
					vec3 gw_wavy = normalize(gw_top + vec3(gw_fine.r - 0.5, 0.0, gw_fine.a - 0.5) * 0.05);
					NORMAL = normalize(mix(NORMAL, gw_view * gw_wavy, gw_glaze * 0.9));
					gw_film *= 1.0 - gw_glaze;
				}
			}

			// Water in the pores darkens a rough surface and makes its colour deeper; it also smooths it
			float gw_porous = clamp((ROUGHNESS - 0.3) / 0.4, 0.0, 1.0) * (1.0 - METALLIC);
			vec3 gw_dark = pow(max(ALBEDO, vec3(0.0)), vec3(1.25)) * 0.64;
			ALBEDO = mix(ALBEDO, gw_dark, gw_film * gw_porous);
			float gw_gloss = mix(0.52, mix(0.34, 0.42, smoothstep(15.0, 60.0, -VERTEX.z)), smoothstep(0.7, 0.95, gw_level) * ground_weather_kind.y);
			ROUGHNESS = mix(ROUGHNESS, min(ROUGHNESS, gw_gloss + (gw_fine.a - 0.5) * 0.16), gw_film);

			if (gw_pool > 0.0) {
				vec3 gw_flow = gw_top;
				float gw_hard = length(gw_from);
				float gw_near = 1.0 - smoothstep(0.012, 0.05, gw_pixel);
				if (gw_hard > 0.0 && gw_near > 0.0) {
					vec2 rings = gw_rings((ground_weather_frame * vec4(gw_p, 1.0)).xz * 256.0, ground_weather_rain.w, clamp(gw_hard * 1.2, 0.0, 1.0));
					gw_flow = normalize(gw_top + vec3(rings.x, 0.0, rings.y) * 0.16 * gw_near);
				}
				ALBEDO *= mix(1.0, 0.55, gw_pool);
				ROUGHNESS = mix(ROUGHNESS, 0.03, gw_pool);
				METALLIC *= 1.0 - gw_pool;
				SPECULAR = mix(SPECULAR, 0.36, gw_pool);
				NORMAL = normalize(mix(NORMAL, gw_view * gw_flow, gw_pool));
				FLATTEN_POOL
			}
			FILM_ALPHA

			if (gw_white > 0.0) {
				// Settled, not even: it is a little lower here, a little higher there; and grey while it melts
				vec3 gw_bumps = (gw_mid.rgb - 0.5) * 0.35 + (gw_fine.rgb - 0.5) * 0.5 + (gw_grain.rgb - 0.5) * 0.5;
				vec3 gw_lying = normalize(gw_n + gw_bumps * min(gw_now.z * 20.0, 1.0));
				if (ground_weather_snow.y > 0.5 && gw_level > 0.5) {
					// The edges of the tracks
					float gw_e1 = gw_pressed(gw_p + vec3(0.05, 0.0, 0.0)) - gw_pressed(gw_p - vec3(0.05, 0.0, 0.0));
					float gw_e2 = gw_pressed(gw_p + vec3(0.0, 0.0, 0.05)) - gw_pressed(gw_p - vec3(0.0, 0.0, 0.05));
					gw_lying = normalize(gw_lying + vec3(gw_e1, 0.0, gw_e2) * min(gw_now.z, 0.08) * 12.0);
				}
				float gw_melting = gw_now.x * 0.7 + 0.3 * gw_now.y;
				vec3 gw_colour = mix(vec3(0.89, 0.90, 0.92), vec3(0.50, 0.52, 0.54), gw_melting * (0.45 + 0.55 * gw_fine.r)) * (0.87 + 0.12 * gw_mid.b + 0.08 * gw_fine.a + 0.06 * gw_grain.a);
				gw_colour *= 1.0 - 0.30 * gw_press;
				ALBEDO = mix(ALBEDO, gw_colour, gw_white);
				ROUGHNESS = mix(ROUGHNESS, mix(0.85, 0.45, gw_melting), gw_white);
				METALLIC *= 1.0 - gw_white;
				SPECULAR = mix(SPECULAR, 0.4, gw_white);
				NORMAL = normalize(mix(NORMAL, gw_view * gw_lying, gw_white * 0.8));
				FLATTEN_SNOW
				BACKLIGHT_SNOW
			}
		}
	}
"""


## The lines for a kind of lit material.
## picture: a blended picture on another surface (a stain, graffiti): snow hides it, and a puddle.
static func lines(k: SurfaceShader.Kind, picture: bool) -> SurfaceShader.Lines:
	return SurfaceShader.Lines.new(HEAD + _FRAGMENT_HEAD, _VERTEX,
			_TAIL.replace("FLATTEN_POOL", "NORMAL_MAP_DEPTH *= 1.0 - gw_pool;" if k.normal_map else "") \
			.replace("FLATTEN_SNOW", "NORMAL_MAP_DEPTH *= 1.0 - gw_white * 0.85;" if k.normal_map else "") \
			.replace("BACKLIGHT_SNOW", "BACKLIGHT *= 1.0 - gw_white;" if k.backlight else "") \
			.replace("FILM_ALPHA", "ALPHA *= (1.0 - gw_white) * (1.0 - 0.7 * gw_pool);" if picture else "") \
			.replace("SIEVE", """// Leaves let part of the rain and the snow through: the map sees them with holes
	if ((CAMERA_VISIBLE_LAYERS & 67108864u) != 0u && ground_weather_kind.w > 0.0) {
		vec3 gw_s = (ground_weather_earth * INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
		ALPHA *= step(ground_weather_kind.w, gw_hash(floor(gw_s.xy * 3.0) + floor(gw_s.z * 3.0) * 31.0).x);
	}""" if k.has_holes() else ""))
