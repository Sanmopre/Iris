// Flood water (FloodWater): square rings around the camera, lifted to the height that the flood maps give. Opaque and brown: a flood
// carries so much soil that nothing shows through more than a few centimetres of it.
shader_type spatial;
render_mode cull_disabled;

uniform float shared_time = -1.0; // seconds on the clock that several computers share; negative: TIME
float clock() {
	return shared_time < 0.0 ? TIME : shared_time;
}

#define IR_SOLID
#include "res://addons/iris_ir/shaders/ir_seen.gdshaderinc"
uniform int ir_row = 0; // water (IRMaterials)

uniform sampler2D levels : filter_nearest, repeat_disable; // ellipsoid heights (m) of the 10, 100 and 500 year floods
uniform sampler2D flow_map : filter_linear, repeat_disable; // r east, g north: 0.5 still
uniform float fastest = 4.0;
uniform float flood = 1.0;
uniform float current = 1.0;
uniform vec2 wind = vec2(2.0, 0.0);
uniform sampler2D ripples : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D foam_texture : filter_linear_mipmap_anisotropic, repeat_enable, hint_default_black;
/// The water's colour: soil, lighter where it is churned.
uniform vec3 mud : source_color = vec3(0.34, 0.29, 0.22);
uniform vec3 silt : source_color = vec3(0.45, 0.39, 0.30);
uniform vec3 foam_colour : source_color = vec3(0.74, 0.70, 0.62);

group_uniforms place; // set by FloodWater every frame
uniform vec3 mesh_center = vec3(0.0);
uniform float mesh_height = 0.0;
uniform vec3 mesh_up = vec3(0.0, 1.0, 0.0);
uniform vec3 map_east = vec3(1.0, 0.0, 0.0);
uniform vec3 map_south = vec3(0.0, 0.0, 1.0);
uniform vec2 map_here = vec2(0.0); // the middle of the mesh, metres east and south of the map's middle
uniform vec2 map_size = vec2(1000.0);
uniform vec2 mesh_phase = vec2(0.0);
uniform float mesh_spacing = 1.0;

group_uniforms ships; // set by Ocean
uniform vec3 pattern_east = vec3(1.0, 0.0, 0.0);
uniform vec3 pattern_north = vec3(0.0, 0.0, -1.0);
#include "res://addons/iris_world/water/ocean/ships/ship_waves.gdshaderinc"
#include "res://addons/iris_world/water/ocean/wakes.gdshaderinc"
#include "res://addons/iris_world/water/water_wash.gdshaderinc"

varying vec2 metres; // on the map, east and south of its middle
varying vec3 world;

float height_of(vec3 h) {
	return mix(mix(h.x, h.y, clamp(flood - 1.0, 0.0, 1.0)), h.z, clamp(flood - 2.0, 0.0, 1.0)) - 4.0 * clamp(1.0 - flood, 0.0, 1.0);
}

float level_at(vec2 uv) {
	ivec2 size = textureSize(levels, 0);
	vec2 q = uv * vec2(size) - 0.5;
	ivec2 c = ivec2(floor(q));
	vec2 f = fract(q);
	ivec2 last = size - 1;
	float a = height_of(texelFetch(levels, clamp(c, ivec2(0), last), 0).rgb);
	float b = height_of(texelFetch(levels, clamp(c + ivec2(1, 0), ivec2(0), last), 0).rgb);
	float d = height_of(texelFetch(levels, clamp(c + ivec2(0, 1), ivec2(0), last), 0).rgb);
	float e = height_of(texelFetch(levels, clamp(c + ivec2(1, 1), ivec2(0), last), 0).rgb);
	return mix(mix(a, b, f.x), mix(d, e, f.x), f.y);
}

void vertex() {
	float s = mesh_spacing * exp2(UV.x);
	vec2 k = round(VERTEX.xz / s);
	vec2 local = (k - mod(k, 2.0) * UV.y) * s;
	vec2 step0 = floor(mesh_phase / (2.0 * s)) * 2.0 * s - mesh_phase;
	vec2 step1 = floor(mesh_phase / (4.0 * s)) * 4.0 * s - mesh_phase;
	vec2 pos = local + mix(step0, step1, UV.y); // metres east, south
	metres = map_here + pos;
	float h = level_at(metres / map_size + 0.5);
	VERTEX = mesh_center + map_east * pos.x + map_south * pos.y;
	// onto the plane that touches the Earth under the camera, then down with its curve
	VERTEX -= mesh_up * (dot(VERTEX - mesh_center, mesh_up) + dot(pos, pos) / (2.0 * 6371000.0) - (h - mesh_height));
	NORMAL = mesh_up;
	world = VERTEX;
}

/** Waves: slope (east, south) of one size of ripples that run with `speed`. t: the ages of two phases, w: the weight of the first. */
vec2 waves(vec2 p, float size, vec2 speed, vec2 t, float w, vec2 gx, vec2 gy) {
	vec2 a = textureGrad(ripples, (p - speed * t.x) / size, gx / size, gy / size).xy;
	vec2 b = textureGrad(ripples, (p - speed * t.y) / size + vec2(0.37, 0.61), gx / size, gy / size).xy;
	return (mix(b, a, w) * 2.0 - 1.0) * inversesqrt(w * w + (1.0 - w) * (1.0 - w));
}

void fragment() {
	vec2 gx = dFdx(metres), gy = dFdy(metres);
	vec2 uv = metres / map_size + 0.5;
	if (any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0))) || (ship_hull_count > 0 && in_a_hull(world, 0.0))) {
		discard;
	}
	float footprint = sqrt(length(gx) * length(gy));
	vec2 stream = (textureLod(flow_map, uv, 0.0).rg - 128.0 / 255.0) * 2.0 * fastest * current;
	stream.y = -stream.y; // south
	float speed = length(stream);
	stream *= smoothstep(0.02, 0.1, speed);
	float t0 = fract(clock() / 6.0), t1 = fract(clock() / 6.0 + 0.5);
	float w = 1.0 - abs(t0 * 2.0 - 1.0);
	vec2 ages = (vec2(t0, t1) - 0.5) * 6.0;
	vec2 blow = vec2(wind.x, -wind.y);
	float blows = length(blow);
	vec2 run = blows > 0.01 ? blow / blows : vec2(0.0);

	vec2 slope = vec2(0.0);
	float lost = 0.0;
	for (int i = 0; i < 3; i++) {
		float size = i == 0 ? 31.0 : i == 1 ? 9.7 : 2.6;
		// eddies of the current, and the wind's ripples
		float steep = (i == 0 ? 0.05 : i == 1 ? 0.10 : 0.08) * min(0.6 + 1.3 * speed, 2.6) + 0.006 * min(blows, 15.0);
		float kept = 1.0 - smoothstep(size * 0.012, size * 0.10, footprint);
		lost += steep * steep * 0.06 * (1.0 - kept);
		if (kept > 0.0) {
			slope += waves(metres, size, stream + run * (i == 0 ? 1.2 : 0.6), ages, w, gx, gy) * steep * kept;
		}
	}
	// foam and scum drift in long streaks with the current
	vec2 f0 = (metres - stream * ages.x), f1 = (metres - stream * ages.y) + 17.3;
	float patches = mix(textureGrad(foam_texture, f1 / 190.0, gx / 190.0, gy / 190.0).b, textureGrad(foam_texture, f0 / 190.0, gx / 190.0, gy / 190.0).b, w);
	float net = mix(textureGrad(foam_texture, f1 / 23.0, gx / 23.0, gy / 23.0).r, textureGrad(foam_texture, f0 / 23.0, gx / 23.0, gy / 23.0).r, w);
	float white = smoothstep(0.80, 1.15, net * 0.6 + patches * 0.5 + 0.10 * min(speed, 3.0)) * smoothstep(0.35, 0.7, patches) * mix(0.1, 0.7, smoothstep(0.4, 2.5, speed));

	WakeWater wake = wake_water(world, world, footprint);
	float near_ship = ship_cover(world);
	vec2 made = wake.slope * (1.0 - near_ship); // east, north
	float fresh = wake.foam;
	if (near_ship > 0.0) {
		ShipWater water = ship_water(world, footprint);
		made += water.slope;
		fresh = max(fresh, max(water.fresh, 0.5 * water.old));
	}
	slope += vec2(made.x, -made.y);
	white = max(white, smoothstep(0.35, 0.8, net + fresh - 0.4) * smoothstep(0.0, 0.2, fresh));
	vec3 n = normalize(mesh_up - map_east * slope.x - map_south * slope.y);
	if (wash_count > 0) {
		vec4 blown = rotor_wash(world, footprint);
		n = normalize(n - blown.xyz);
		white = max(white, blown.w);
	}
	vec3 up = normalize((VIEW_MATRIX * vec4(mesh_up, 0.0)).xyz);
	vec3 seen = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	// keep the mirror above the horizon
	vec3 mirrored = reflect(-VIEW, seen);
	float low = 0.05 - dot(mirrored, up);
	if (low > 0.0) {
		seen = normalize(normalize(mirrored + up * low * 1.1) + VIEW);
	}
	NORMAL = seen;
	float churned = clamp(patches * 0.9 + 0.25 * speed - 0.2, 0.0, 1.0);
	ALBEDO = mix(mix(mud, silt, churned), foam_colour, white);
	ROUGHNESS = mix(clamp(sqrt(sqrt(2.0 * lost + 0.00002)), 0.08, 0.4), 0.9, white);
	SPECULAR = 0.5;
	METALLIC = 0.0;
	float sun_seen;
	INFRARED_WATER(ir_row, max(white, 0.15), sun_seen) // (without the sun's glint)
}
