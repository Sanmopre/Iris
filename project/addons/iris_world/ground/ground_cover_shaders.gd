extends RefCounted
## Shader code of GroundCover: the map from above, and whatever grows or lies on the ground.

const SurfaceShader := preload("res://addons/cesium_godot/atmosphere/surface_shader.gd")
const WindShaders := preload("res://addons/iris_world/atmosphere/plant_wind_shaders.gd")
const SeasonShaders := preload("seasons_shaders.gd")
const Detail := preload("ground_detail_shaders.gd")

## Pixels of a map, and the metres that the near and the far one cover.
const MAP_SIZE := 768
const NEAR := 192.0
const FAR := 1152.0
## Height where nothing can grow.
const NOTHING := -1e5

const GLOBALS := {
	&"ground_cover_rotors": RenderingServer.GLOBAL_VAR_TYPE_MAT4,
	&"ground_cover_winds": RenderingServer.GLOBAL_VAR_TYPE_MAT4,
}

## Turns the picture of the camera that looks down (GroundDetail draws whole numbers for it) into colour with the class, and
## height with the slope. Two steps: the second looks around for steep ground above a place.
const MAP := """#version 450
layout(local_size_x = 8, local_size_y = 8) in;
layout(set = 0, binding = 0) uniform sampler2D depth_texture;
layout(set = 0, binding = 1) uniform sampler2D colour_texture;
layout(set = 0, binding = 2, rgba16f) uniform image2D colour_map; // rgb, class + paleness * 0.9
layout(set = 0, binding = 3, rgba32f) uniform image2D shape_map;  // height, slope to the east and the south, steep above 0..1
layout(push_constant, std430) uniform Push {
	mat4 inv_projection;
	float eye;
	float nothing;
	int step;
	float metres; // of a pixel
} pc;

float height(ivec2 id) {
	return imageLoad(shape_map, clamp(id, ivec2(0), imageSize(shape_map) - 1)).r;
}

void main() {
	ivec2 id = ivec2(gl_GlobalInvocationID.xy);
	ivec2 size = imageSize(shape_map);
	if (any(greaterThanEqual(id, size))) {
		return;
	}
	if (pc.step == 0) {
		vec2 uv = (vec2(id) + 0.5) / vec2(size);
		float depth = textureLod(depth_texture, uv, 0.0).r;
		vec3 seen = texelFetch(colour_texture, id, 0).rgb;
		float h = pc.nothing;
		vec4 colour = vec4(0.1, 0.1, 0.1, -1.0);
		if (depth > 0.0) {
			vec4 p = pc.inv_projection * vec4(uv * 2.0 - 1.0, depth, 1.0);
			h = pc.eye + p.z / p.w;
			if (seen.r > 7.5 && seen.g > 7.5 && seen.b > 7.5) {
				ivec3 n = ivec3(seen + 0.5) - 8;
				vec3 c = vec3(n >> 3) / 254.0;
				ivec3 bits = n & 7;
				colour = vec4(c * c, float(bits.r | (bits.g << 3)) + float(bits.b) / 7.0 * 0.9);
			}
		}
		imageStore(colour_map, id, colour);
		imageStore(shape_map, id, vec4(h, 0.0, 0.0, 0.0));
		return;
	}
	float h = height(id);
	int d = max(int(0.75 / pc.metres + 0.5), 1);
	float east = height(id + ivec2(d, 0)) - height(id - ivec2(d, 0));
	float south = height(id + ivec2(0, d)) - height(id - ivec2(0, d));
	vec2 slope = vec2(east, south) / (2.0 * float(d) * pc.metres);
	float above = 0.0;
	for (int i = 0; i < 12; i++) {
		float a = float(i) * 0.5236;
		vec2 way = vec2(cos(a), sin(a));
		float near = height(id + ivec2(way * 3.0 / pc.metres));
		float far = height(id + ivec2(way * 9.0 / pc.metres));
		above = max(above, smoothstep(0.55, 1.1, min((far - near) / 6.0, 3.0)) * step(-1e4, near));
	}
	imageStore(shape_map, id, vec4(h, clamp(slope, vec2(-8.0), vec2(8.0)), above));
}
"""

## Lays out one level of a kind: goes through the candidates of the lattice cells around the camera, keeps those that the maps
## and the distance allow, and writes them into the instances of a MultiMesh that is drawn indirectly.
const PLACE := """#version 450
layout(local_size_x = 64) in;
layout(set = 0, binding = 0) uniform sampler2D colour_near;
layout(set = 0, binding = 1) uniform sampler2D shape_near;
layout(set = 0, binding = 2) uniform sampler2D colour_far;
layout(set = 0, binding = 3) uniform sampler2D shape_far;
layout(set = 0, binding = 4, std430) restrict writeonly buffer Instances { float data[]; };
layout(set = 0, binding = 5, std430) restrict buffer Commands { uint command[]; }; // of the only surface: indices, instances, 3 more
layout(set = 0, binding = 7, std430) restrict buffer Asked { uint asked[]; }; // how many want to stand, of each level
layout(set = 0, binding = 6, std140) uniform Kind {
	mat4 lattice;    // engine -> metres east, up, north on the Earth, wrapped
	mat4 to_near;    // engine -> map (xz: 0..1, y: height)
	mat4 to_far;
	mat4 from_near;  // map (metres) -> engine
	mat4 from_far;
	vec4 eye;        // the camera, w: how much of everything (0..1)
	vec4 share[4];   // of the instances that stand on each land-cover class
	vec4 likes;      // green, dark (shaded, bushes in the photo), pale (rock), warm (dry growth): -1..1
	vec4 groups;     // size of the groups (m), how strict (0: everywhere), steep ground above, share in the open
	vec4 slopes;     // rise: from where to where it begins and ends
	vec4 size;       // smallest, largest, share of the height that varies, sunk into the ground (share of the height)
	vec4 reach;      // of the last level (m), density falls off with the distance from .y (m), from and to where this level goes
	vec4 cells;      // first cell, east and north; how many each way; m of a cell
	vec4 more;       // candidates of a cell in this level, and in all; seed; height of the mesh (m)
	ivec4 how;       // stands on the slope 1, faces down the slope 2; room for instances; its place in `asked`
} k;

float hash1(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

vec4 hash4(vec2 p, float s) {
	return vec4(hash1(p + s), hash1(p * 1.7 + s + 11.3), hash1(p * 2.3 + s + 37.9), hash1(p * 3.1 + s + 71.7));
}

float noise(vec2 p, float period) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float s = k.more.z;
	return mix(mix(hash1(mod(i, period) + s), hash1(mod(i + vec2(1.0, 0.0), period) + s), f.x),
			mix(hash1(mod(i + vec2(0.0, 1.0), period) + s), hash1(mod(i + 1.0, period) + s), f.x), f.y);
}

mat3 turned(vec3 up, float angle) {
	vec3 side = normalize(cross(up, vec3(sin(angle), 0.0, cos(angle))));
	return mat3(side, up, cross(side, up));
}

void main() {
	uint each = uint(k.more.x);
	uint wide = uint(k.cells.z);
	uint id = gl_GlobalInvocationID.x;
	uint cell_id = id / each;
	if (cell_id >= wide * wide) {
		return;
	}
	float n = float(id % each);
	float cell = k.cells.w;
	// Cells count from the camera's; their numbers on the Earth start again after 1024 m
	vec2 c = vec2(cell_id % wide, cell_id / wide) + k.cells.xy;
	vec2 number = mod(c, 1024.0 / cell);
	vec4 moved = hash4(number, k.more.z);
	// Even over the cell: the R2 sequence, moved about
	vec2 local = fract(0.5 + vec2(0.7548776662, 0.5698402910) * n + moved.xy);
	vec4 mine = hash4(number * 3.0 + vec2(n * 0.37, n * 1.13), k.more.z + 5.0);
	local = fract(local + (mine.zw - 0.5) * 0.08);
	vec2 at = (c + local) * cell;
	vec3 here = (k.lattice * vec4(k.eye.xyz, 1.0)).xyz;
	vec2 off = at - here.xz;
	vec3 root = k.eye.xyz + vec3(off.x, 0.0, -off.y);
	// The farther away, the fewer: most candidates end here, before anything is looked up
	float rank = (n + 0.5) / k.more.y;
	if (length(off) > k.reach.w || rank >= min(1.0, k.reach.y / max(length(off), 0.1)) * k.eye.w) {
		return;
	}
	at = mod(at, 1024.0);

	vec3 uv = (k.to_near * vec4(root, 1.0)).xyz;
	vec4 colour; vec4 shape;
	bool near = all(lessThan(abs(uv.xz - 0.5), vec2(0.49)));
	if (near) {
		colour = texelFetch(colour_near, ivec2(uv.xz * vec2(textureSize(colour_near, 0))), 0);
		shape = textureLod(shape_near, uv.xz, 0.0);
	} else {
		uv = (k.to_far * vec4(root, 1.0)).xyz;
		if (any(greaterThan(abs(uv.xz - 0.5), vec2(0.495)))) {
			return;
		}
		colour = texelFetch(colour_far, ivec2(uv.xz * vec2(textureSize(colour_far, 0))), 0);
		shape = textureLod(shape_far, uv.xz, 0.0);
	}
	if (colour.a < -0.5 || shape.x < -1e4) {
		return;
	}
	root = near ? (k.from_near * vec4((uv.x - 0.5) * NEAR, shape.x, (uv.z - 0.5) * NEAR, 1.0)).xyz
			: (k.from_far * vec4((uv.x - 0.5) * FAR, shape.x, (uv.z - 0.5) * FAR, 1.0)).xyz;
	float away = distance(root, k.eye.xyz);
	if (away < k.reach.z || away >= k.reach.w) {
		return; // another level's
	}
	int kind = clamp(int(colour.a), 0, 15);
	float pale = fract(colour.a) / 0.9;
	vec3 soil = colour.rgb;
	float sum = soil.r + soil.g + soil.b + 0.004;
	float light = dot(soil, vec3(0.2126, 0.7152, 0.0722));
	float green = smoothstep(0.0, 0.14, (2.0 * soil.g - soil.r - soil.b) / sum);
	float dark = 1.0 - smoothstep(0.03, 0.09, light);
	float warm = smoothstep(0.04, 0.16, (soil.r - soil.b) / sum);
	float steep = length(shape.yz);
	float share = k.share[kind >> 2][kind & 3];
	float want = share;
	want *= mix(1.0, 0.0, clamp(pale * -k.likes.z, 0.0, 1.0)) * mix(1.0, pale, clamp(k.likes.z, 0.0, 1.0));
	want *= mix(1.0, max(green, dark), clamp(k.likes.x, 0.0, 1.0)) * mix(1.0, dark, clamp(k.likes.y, 0.0, 1.0));
	want *= mix(1.0, warm, clamp(k.likes.w, 0.0, 1.0));
	want *= smoothstep(k.slopes.x, k.slopes.y, steep) * (1.0 - smoothstep(k.slopes.z, k.slopes.w, steep));
	want = max(want, k.groups.z * shape.w * share);
	if (k.groups.y > 0.0) {
		float g = noise(at / k.groups.x, 1024.0 / k.groups.x) * 0.65 + noise(at / k.groups.x * 4.0 + 17.0, 4096.0 / k.groups.x) * 0.35;
		want *= mix(1.0, min(smoothstep(0.5, 0.62, g) + k.groups.w, 1.0), k.groups.y);
	}
	// The last ones shrink before they go
	float left = want * min(1.0, k.reach.y / max(away, 0.1)) * k.eye.w;
	float there = smoothstep(0.0, 0.12, (left - rank) / max(left, 0.02)) * (1.0 - smoothstep(k.reach.x * 0.8, k.reach.x, away));
	if (there <= 0.02) {
		return;
	}
	atomicAdd(asked[k.how.z], 1u);
	uint slot = atomicAdd(command[1], 1u);
	if (slot >= uint(k.how.y)) {
		atomicAdd(command[1], uint(-1));
		return;
	}
	mat3 stand;
	if ((k.how.x & 2) != 0) { // its face looks down the slope
		stand = turned(normalize(vec3(-shape.y * 0.4, 1.0, -shape.z * 0.4)), atan(shape.y, shape.z) + 3.14159 + (mine.x - 0.5) * 0.9);
	} else {
		stand = turned((k.how.x & 1) != 0 ? normalize(vec3(-shape.y, 1.0, -shape.z)) : vec3(0.0, 1.0, 0.0), mine.x * 6.28318);
	}
	float s = mix(k.size.x, k.size.y, mine.w * mine.w) * there;
	float high = s * (1.0 + (mine.y - 0.5) * k.size.z);
	if ((k.how.x & 1) != 0) {
		high *= 0.8; // stones lie on their broad side
	}
	root -= stand[1] * (k.size.w * k.more.w * high);
	mat3 b = mat3(stand[0] * s, stand[1] * high, stand[2] * s);
	uint o = slot * 20u;
	for (int row = 0; row < 3; row++) {
		data[o++] = b[0][row]; data[o++] = b[1][row]; data[o++] = b[2][row]; data[o++] = root[row];
	}
	data[o++] = soil.r; data[o++] = soil.g; data[o++] = soil.b; data[o++] = 1.0;
	data[o++] = mine.x; data[o++] = mine.y; data[o++] = mine.z; data[o++] = mine.w;
}
"""

## A thing on the ground. INSTANCE_CUSTOM: four random numbers, COLOR: the ground there (PLACE).
const CODE := """shader_type spatial;
render_mode skip_vertex_transform, CULLING, diffuse_burley;
DEFINES

SEASON_HEAD
WIND_HEAD
#define IR_SOLID
#include "res://addons/iris_ir/shaders/ir_seen.gdshaderinc"
#include "res://addons/iris_world/fire/fire_ground.gdshaderinc"
uniform ivec2 ir_rows = ivec2(0); // what it is made of, and snow (IRMaterials)
global uniform mat4 ground_detail_frame;
global uniform vec4 ground_weather;
global uniform vec4 ground_weather_line;
global uniform mat4 ground_cover_rotors;   // up to four places where a rotor's wind reaches the ground, and how wide it is
global uniform mat4 ground_cover_winds;    // each: speed (m/s), time (s), 0, 0
uniform vec4 gc_size = vec4(1.0, 1.0, 0.4, 0.0); // smallest, largest, share of the height that varies, sunk into the ground
uniform float gc_tall = 0.3;               // of the mesh (m)
uniform sampler2D gc_picture : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D gc_relief : hint_normal, filter_linear_mipmap_anisotropic, repeat_disable;
varying vec3 ground;                   // colour of the ground there
varying vec4 own;                      // random numbers of this thing
varying float up_plant;                // 0 at the foot, 1 at the top
varying vec3 tint;
varying float above_line;               // share of the snow there: the snow line
varying vec3 fire_here;                // burnt 0..1, what glows, hotter than the air (K)

float hash1(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

float noise(vec2 p, float period) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash1(mod(i, period)), hash1(mod(i + vec2(1.0, 0.0), period)), f.x),
			mix(hash1(mod(i + vec2(0.0, 1.0), period)), hash1(mod(i + 1.0, period)), f.x), f.y);
}

// A rotor lays the grass flat, in waves that run outwards
vec3 rotor_wind(vec3 root, float high, vec4 mine, out float flat_down) {
	vec3 push = vec3(0.0);
	flat_down = 0.0;
	for (int i = 0; i < 4; i++) {
		vec4 r = ground_cover_rotors[i];
		float speed = ground_cover_winds[i].x;
		if (r.w <= 0.0 || speed < 0.5) {
			continue;
		}
		vec3 way = root - r.xyz;
		way.y = 0.0;
		float d = length(way) / r.w;
		if (d > 6.0) {
			continue;
		}
		// Nothing right below the middle, most at the edge of the disc, then less with the distance
		float here = speed * smoothstep(0.0, 0.7, d) * min(1.0, 1.3 / max(d, 0.1)) * (1.0 - smoothstep(4.5, 6.0, d));
		float wave = 0.72 + 0.28 * sin(d * 7.0 - ground_cover_winds[i].y * 9.0 + mine.y * 2.0) + 0.12 * sin(ground_cover_winds[i].y * 31.0 + mine.x * 40.0);
		float lay = here * wave;
		lay = lay * lay / (lay * lay + 60.0);
		push += way / max(length(way), 0.01) * lay;
		flat_down = max(flat_down, lay);
	}
	return push * high;
}

void vertex() {
	own = INSTANCE_CUSTOM;
	ground = COLOR.rgb;
	tint = CUSTOM1.rgb;
	vec3 v = VERTEX;
	up_plant = clamp(v.y / gc_tall, 0.0, 1.0);
	vec3 root = MODEL_MATRIX[3].xyz;
	vec3 grown = vec3(1.0);
#ifdef GRASS
	// Its height is that of the season; far away fewer but wider blades cover the same
	float wider = clamp(distance(root, INV_VIEW_MATRIX[3].xyz) / 6.0, 1.0, 14.0);
	vec3 middle = vec3(CUSTOM0.x, v.y, CUSTOM0.y);
	v = middle + (v - middle) * vec3(wider, 1.0, wider);
	float patchy = noise((ground_detail_frame * vec4(root, 1.0)).xz / 8.0, 128.0);
	grown.y = (season_grass.w > 0.0 ? mix(0.35, 1.0, season_grass.y) : 0.7) * mix(0.45, 1.25, patchy);
	grown.xz *= 1.0 + 0.4 * own.z;
#endif
#ifdef SEASONAL
	grown *= SEASONAL;
#endif
	// Where a wildfire passed, stalks a hand high are left, black
	FireMark fire = fire_mark(root);
	fire_here = vec3(fire.burnt * smoothstep(1.0, 15.0, fire.age), 0.0, 0.0);
	if (fire.burnt > 0.0) {
		fire_here.yz = vec2(exp(-fire.age / 90.0) * step(0.6, own.y), fire_heat(fire) * 0.5);
#ifndef ROCK
		grown.y *= mix(1.0, 0.1 + 0.15 * own.z, fire_here.x);
#endif
	}
	vec3 arm = mat3(MODEL_MATRIX) * (v * grown);
	vec3 at = root + arm;
	above_line = ground_weather_line.y > 0.0 ? smoothstep(-0.5, 0.5, (root.y - ground_weather_line.x) / ground_weather_line.y) : 1.0;
	above_line *= above_line * above_line;
	vec3 n = mat3(MODEL_MATRIX) * NORMAL;
#ifdef BENDS
	float tall = max(gc_tall * grown.y * length(MODEL_MATRIX[1].xyz), 0.02); // (0: not there in this season)
	float high = max(arm.y, 0.0);
	float laid;
	vec3 push = rotor_wind(root, high, own, laid);
	vec3 turn;
	at += plant_wind_offset(at, root, BENDS * tall, LEAFY, turn) * (1.0 - laid) + push;
	at.y -= high * laid * 0.82;
#endif
#ifdef GRASS
	n = mix(normalize(n), vec3(0.0, 1.0, 0.0), 0.75); // lit as the meadow it belongs to
#endif
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
#ifdef ROCK
	TANGENT = normalize((VIEW_MATRIX * vec4(mat3(MODEL_MATRIX) * TANGENT, 0.0)).xyz);
	BINORMAL = normalize((VIEW_MATRIX * vec4(mat3(MODEL_MATRIX) * BINORMAL, 0.0)).xyz);
#endif
	VERTEX = (VIEW_MATRIX * vec4(at, 1.0)).xyz;
}

void fragment() {
	float snow = smoothstep(0.0, 0.05, ground_weather.z * above_line);
	float l = dot(ground, vec3(0.2126, 0.7152, 0.0722));
	SPECULAR = 0.25;
	ROUGHNESS = 0.9;
#ifndef ROCK
	LIGHT_VERTEX = VERTEX + (VIEW_MATRIX * vec4(0.0, 0.12, 0.0, 0.0)).xyz; // not in the shadow of the ground it stands on
#endif
#ifdef ROCK
	// The shape and the grain of the scan in the colour of the ground there: granite, limestone, slate
	vec4 c = texture(gc_picture, UV);
	vec3 hue = ground / max(l, 0.02);
	hue = mix(pow(hue, vec3(1.35)), vec3(1.05, 1.0, 0.92), smoothstep(-0.05, 0.2, hue.b - hue.r)); // (the shade in the photo is blue, rock is not)
	vec3 stone = hue * mix(clamp(l, 0.08, 0.5), 0.24, 0.25);
	ALBEDO = clamp(c.rgb / 0.2140 * stone * mix(0.8, 1.15, own.z), 0.0, 0.85);
	NORMAL_MAP = texture(gc_relief, UV).rgb;
	NORMAL_MAP_DEPTH = 1.2;
	// Lichen and earth at the foot
	ALBEDO *= mix(vec3(0.62, 0.58, 0.5), vec3(1.0), smoothstep(0.0, 0.25, up_plant - gc_size.w * 0.8));
	vec3 up = (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz;
	snow *= smoothstep(0.45, 0.75, up.y);
#endif
#ifdef PICTURE
	vec4 c = texture(gc_picture, UV);
	ALPHA = c.a;
	ALPHA_SCISSOR_THRESHOLD = 0.4;
	ALPHA_ANTIALIASING_EDGE = 0.3;
	ALPHA_TEXTURE_COORDINATE = UV * vec2(textureSize(gc_picture, 0));
	ALBEDO = c.rgb * PICTURE * mix(0.75, 1.25, own.z);
	float greens = smoothstep(0.02, 0.2, (c.g - c.b) / (c.g + c.b + 0.01));
	ALBEDO = mix(ALBEDO, ALBEDO * ground / max(l, 0.02) * 0.9, 0.35 * greens);
	BACKLIGHT = ALBEDO * 0.5;
	ALBEDO *= mix(0.55, 1.0, smoothstep(0.0, 0.5, up_plant));
#endif
#ifdef GRASS
	float dry = clamp((ground.r - ground.g) / max(l, 0.02) * 3.0 + 0.45, 0.0, 1.0);
	vec3 blade = ground * mix(vec3(1.0), mix(vec3(0.95, 1.12, 0.8), vec3(1.38, 1.22, 0.86), max(dry, step(0.8, own.z))), 0.8);
	ALBEDO = blade * mix(0.6, 1.45, sqrt(clamp(up_plant, 0.0, 1.0))) * mix(0.8, 1.25, own.y);
	BACKLIGHT = ALBEDO * 0.55;
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
	NORMAL = normalize(mix(NORMAL, (VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz, 0.7));
#endif
#ifdef PAINTED
	ALBEDO = PAINTED;
	BACKLIGHT = ALBEDO * 0.4;
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
#endif
#ifdef LEAF_LITTER
	vec2 q = UV * 2.0 - 1.0;
	float edge = abs(q.x) - 0.62 * sqrt(max(1.0 - q.y * q.y, 0.0)) * (0.75 + 0.25 * cos(q.y * (6.0 + 9.0 * own.y)));
	if (edge > 0.0) {
		discard;
	}
	vec3 fresh = mix(vec3(0.42, 0.20, 0.045), vec3(0.30, 0.10, 0.03), own.z);
	vec3 old = mix(vec3(0.13, 0.075, 0.04), vec3(0.21, 0.145, 0.09), own.z);
	ALBEDO = mix(old, fresh, season_leaves.y * step(0.3, own.y)) * (0.8 + 0.3 * smoothstep(0.0, 0.1, abs(q.x)));
#endif
	ALBEDO = mix(ALBEDO, vec3(0.82, 0.85, 0.9), snow * SNOWY);
	if (fire_here.x > 0.0) {
#ifdef ROCK
		ALBEDO *= 1.0 - 0.6 * fire_here.x * fire_light.w;
#else
		ALBEDO = mix(ALBEDO, vec3(0.02, 0.018, 0.016) * (0.6 + own.x), fire_here.x * fire_light.w);
		BACKLIGHT *= 1.0 - fire_here.x;
		EMISSION += fire_ember_light(fire_here.y * fire_here.x);
#endif
	}
	ROUGHNESS = mix(ROUGHNESS, 0.45, ground_weather.x * 0.6 * (1.0 - snow));
	ALBEDO *= mix(1.0, 0.78, ground_weather.x * (1.0 - snow));
	// Thin blades have the air's warmth rather than the ground's, most of all at their tips
#ifdef ROCK
	INFRARED_SURFACE(snow * SNOWY > 0.5 ? ir_rows.y : ir_rows.x, fire_here.z)
#else
	INFRARED_SURFACE(snow * SNOWY > 0.5 ? ir_rows.y : ir_rows.x, 0.8 * (0.5 - up_plant) + fire_here.z)
#endif
}
"""


## The shader of a kind: its own #defines before the common code.
static func code(defines: Dictionary, both_sides := true) -> String:
	var lines := ""
	for key in defines:
		lines += "#define %s %s\n" % [key, defines[key]]
	if not defines.has("SNOWY"):
		lines += "#define SNOWY 0.8\n"
	return CODE.replace("CULLING", "cull_disabled" if both_sides else "cull_back").replace("DEFINES", lines) \
			.replace("SEASON_HEAD", SeasonShaders.HEAD).replace("WIND_HEAD", WindShaders.HEAD)



static func place_code() -> String:
	return PLACE.replace("* NEAR", "* %.1f" % NEAR).replace("* FAR", "* %.1f" % FAR)
