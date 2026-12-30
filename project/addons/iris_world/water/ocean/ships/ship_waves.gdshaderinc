// The waves that ships make (ShipWaves), for the sea's and other water's shaders, and the insides of hulls, which stay dry.
// Needs pattern_east, pattern_north (engine axes of the sea around the camera).
uniform int ship_count = 0; // patches in use
uniform vec4 ship_patches[4]; // engine position of the middle, metres along a side (0: not used)
uniform sampler2DArray ship_displacement : filter_linear, repeat_disable; // east, up, north (m), fresh foam
uniform sampler2DArray ship_slope : filter_linear, repeat_disable; // slope east, north, old foam
uniform int ship_hull_count = 0;
uniform vec4 ship_hull_at[8]; // engine position of the middle on the still water, radius (0: not used)
uniform vec4 ship_hull_turn[8]; // heading, height over the still water, sine of roll and pitch
uniform vec4 ship_hull_area[8]; // the map's corner (starboard, bow) and size (m)
uniform sampler2DArray ship_hulls : filter_linear, repeat_disable; // underside, side (m over the waterline)

struct ShipWater {
	vec3 move; // east, up, north
	vec2 slope;
	float fresh; // foam
	float old;
	float calm; // 0..1: how much a hull shelters or its wake smooths the small waves
};

vec2 ship_place(vec3 world, vec3 at) {
	vec3 d = world - at;
	return vec2(dot(d, pattern_east), dot(d, pattern_north));
}

/** 1 inside a ship's own patch of waves, 0 outside: there the waves of its wake go on. */
float ship_cover(vec3 world) {
	float cover = 0.0;
	for (int i = 0; i < 4 && ship_count > 0; i++) {
		float extent = ship_patches[i].w;
		if (extent > 0.0) {
			vec2 en = abs(ship_place(world, ship_patches[i].xyz)) / extent * 2.0;
			cover = max(cover, 1.0 - smoothstep(0.78, 0.97, max(en.x, en.y)));
		}
	}
	return cover;
}

vec3 ship_moves(vec3 world, float spacing) {
	vec3 sum = vec3(0.0);
	for (int i = 0; i < 4 && ship_count > 0; i++) {
		float extent = ship_patches[i].w;
		if (extent <= 0.0) {
			continue;
		}
		vec2 uv = ship_place(world, ship_patches[i].xyz) / extent + 0.5;
		if (all(greaterThan(uv, vec2(0.0))) && all(lessThan(uv, vec2(1.0)))) {
			sum += textureLod(ship_displacement, vec3(uv, float(i)), 0.0).xyz * (1.0 - smoothstep(0.012, 0.035, spacing / extent));
		}
	}
	return sum;
}

vec4 ship_smooth(sampler2DArray s, vec3 uvw) { // B-spline of 4 linear samples
	vec2 size = vec2(textureSize(s, 0).xy);
	vec2 p = uvw.xy * size - 0.5;
	vec2 f = fract(p);
	p -= f;
	vec2 w0 = (1.0 - f) * (1.0 - f) * (1.0 - f) / 6.0;
	vec2 w1 = 2.0 / 3.0 - f * f * (1.0 - 0.5 * f);
	vec2 w3 = f * f * f / 6.0;
	vec2 w2 = 1.0 - w0 - w1 - w3;
	vec2 g0 = w0 + w1;
	vec2 a = (p + w1 / g0 - 0.5) / size;
	vec2 b = (p + w3 / (1.0 - g0) + 1.5) / size;
	return mix(mix(textureLod(s, vec3(b, uvw.z), 0.0), textureLod(s, vec3(a.x, b.y, uvw.z), 0.0), g0.x),
			mix(textureLod(s, vec3(b.x, a.y, uvw.z), 0.0), textureLod(s, vec3(a, uvw.z), 0.0), g0.x), g0.y);
}

// footprint: metres per pixel
ShipWater ship_water(vec3 world, float footprint) {
	ShipWater o = ShipWater(vec3(0.0), vec2(0.0), 0.0, 0.0, 0.0);
	for (int i = 0; i < 4 && ship_count > 0; i++) {
		float extent = ship_patches[i].w;
		if (extent <= 0.0) {
			continue;
		}
		vec2 uv = ship_place(world, ship_patches[i].xyz) / extent + 0.5;
		if (any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0)))) {
			continue;
		}
		vec4 a = ship_smooth(ship_displacement, vec3(uv, float(i)));
		vec4 b = ship_smooth(ship_slope, vec3(uv, float(i)));
		float cells = footprint * float(textureSize(ship_slope, 0).x) / extent;
		o.move += a.xyz;
		o.slope += b.xy * (1.0 - smoothstep(1.0, 5.0, cells));
		o.fresh = max(o.fresh, a.w);
		o.old = max(o.old, b.z);
	}
	return o;
}

// True inside a hull, for a point of the water `height` (m) over the still water: no water there.
bool in_a_hull(vec3 world, float height) {
	for (int i = 0; i < 8 && ship_hull_count > 0; i++) {
		vec4 at = ship_hull_at[i];
		if (at.w <= 0.0) {
			continue;
		}
		vec2 d = ship_place(world, at.xyz);
		if (dot(d, d) > at.w * at.w) {
			continue;
		}
		vec4 turn = ship_hull_turn[i];
		float c = cos(turn.x), s = sin(turn.x);
		vec2 p = vec2(d.x * c - d.y * s, d.x * s + d.y * c); // starboard, bow
		vec2 uv = (p - ship_hull_area[i].xy) / ship_hull_area[i].zw;
		if (any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0)))) {
			continue;
		}
		vec2 hull = textureLod(ship_hulls, vec3(uv, float(i)), 0.0).rg;
		float up = height - (turn.y - p.x * turn.z + p.y * turn.w);
		if (up > hull.x + 0.02 && up < hull.y) {
			return true;
		}
	}
	return false;
}
