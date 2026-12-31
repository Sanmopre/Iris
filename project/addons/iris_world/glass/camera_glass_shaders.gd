extends RefCounted
## Shaders of CameraGlass: smaller and smaller copies of the picture, and the glass with its drops, wipers, ice and dirt.

const LEVELS := 6

## One level of the smaller copies (0: the picture itself, half as large).
const DOWN := """#version 450
layout(local_size_x = 8, local_size_y = 8) in;
layout(set = 0, binding = 0) uniform sampler2D source;
layout(set = 0, binding = 1, rgba16f) uniform restrict writeonly image2D target;

void main() {
	ivec2 id = ivec2(gl_GlobalInvocationID.xy);
	ivec2 size = imageSize(target);
	if (any(greaterThanEqual(id, size))) {
		return;
	}
	if (size == textureSize(source, 0)) { // the picture itself, which the glass then writes over
		imageStore(target, id, texelFetch(source, id, 0));
		return;
	}
	vec2 px = 1.0 / vec2(size);
	vec2 uv = (vec2(id) + 0.5) * px;
	vec3 sum = textureLod(source, uv, 0.0).rgb * 2.0;
	for (int i = 0; i < 4; i++) {
		vec2 o = vec2(float(i & 1) - 0.5, float(i >> 1) - 0.5) * px;
		sum += min(textureLod(source, uv + o, 0.0).rgb, vec3(4000.0));
	}
	imageStore(target, id, vec4(max(sum / 6.0, vec3(0.0)), 1.0));
}
"""

const GLASS := """#version 450
layout(local_size_x = 8, local_size_y = 8) in;
layout(set = 0, binding = 0, rgba16f) uniform restrict writeonly image2D picture;
layout(set = 0, binding = 1) uniform sampler2D copies[6]; // the picture at 1/2, 1/4 ... of its size
layout(set = 0, binding = 2, std430) restrict readonly buffer Params {
	mat4 to_glass;  // directions of the view -> of the eye the glass stands in front of
	vec4 frustum;   // direction (x, y, -1) of a pixel: xy + uv * zw
	vec4 water;     // drops 0..1, running water 0..1, share of it that the air drives 0..1, film 0..1
	vec4 phases;    // how far water has run down, how far the air has driven it (m), time (s), seconds until a wiped place is full again
	vec4 wipers;    // seconds of a round, of the sweep to and fro in it, seconds into the round, 1 = there are wipers
	vec4 dirt;      // dirt, ice 0..1, 1 = the glass of a lens (0: a windscreen), how unsharp the glass is seen (m)
	vec4 sun;       // direction to the sun (view), w: its light (picture units)
} P;
layout(set = 0, binding = 3) uniform sampler2D source; // the picture

const float PI = 3.14159265;
const float AWAY = 0.75;         // from the eye to the windscreen (m)
const float LENS = 0.11;         // height of the picture on the glass of a lens, as large as the drops see it (m)
const vec2 BLOWN_FROM = vec2(0.0, -0.62); // where the air meets the windscreen: water runs away from here
const vec2 PIVOTS[2] = vec2[2](vec2(-0.50, -0.56), vec2(0.06, -0.56));
const vec2 BLADE = vec2(0.13, 0.66); // begin and end of a wiper blade from its pivot (m)
const vec2 SWEEP = vec2(0.05, 1.72); // angles of its way (rad)

vec3 hash3(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	q += dot(q, q.yxz + 33.33);
	return fract((q.xxy + q.yzz) * q.zyx);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = p - i;
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash3(i).x, hash3(i + vec2(1, 0)).x, f.x), mix(hash3(i + vec2(0, 1)).x, hash3(i + vec2(1, 1)).x, f.x), f.y);
}

float fbm(vec2 p) {
	return noise(p) * 0.5 + noise(p * 2.03 + 7.1) * 0.25 + noise(p * 4.1 + 3.7) * 0.125 + noise(p * 8.3 + 1.9) * 0.0625;
}

// Where a wiper is, as a share of its way, at a time of the round
float wiper_at(float t) {
	return t < P.wipers.y ? 0.5 - 0.5 * cos(2.0 * PI * t / P.wipers.y) : 0.0;
}

// Seconds since a wiper passed a place of the glass; large where none does. edge: 0..1 how far inside the swept part
float since_wiped(vec2 g, out float edge) {
	float least = 1e4;
	edge = 0.0;
	if (P.wipers.w < 0.5 || P.dirt.z > 0.5) {
		return least;
	}
	for (int i = 0; i < 2; i++) {
		vec2 d = g - PIVOTS[i];
		float r = length(d);
		float f = (atan(d.y, d.x) - SWEEP.x) / (SWEEP.y - SWEEP.x);
		if (r < BLADE.x || r > BLADE.y || f < 0.0 || f > 1.0) {
			continue;
		}
		edge = max(edge, min(min(r - BLADE.x, BLADE.y - r) / 0.02, 1.0));
		if (P.wipers.y <= 0.0) {
			continue; // they stand still
		}
		float there = acos(1.0 - 2.0 * f) / (2.0 * PI) * P.wipers.y;
		float back = P.wipers.y - there;
		least = min(least, min(mod(P.wipers.z - there, P.wipers.x), mod(P.wipers.z - back, P.wipers.x)));
	}
	return least;
}

float filled(vec2 g) {
	float edge;
	return 1.0 - exp(-since_wiped(g, edge) / P.phases.w);
}

struct Water {
	vec2 slope;  // 0 in the middle of a drop, 1 at its edge
	float cover; // 0..1
	float size;  // radius of the drop (m)
};

void add_drop(inout Water w, vec2 d, float size, float strength) {
	float r = length(d);
	float cover = (1.0 - smoothstep(0.86, 1.0, r)) * strength;
	if (cover > 0.0) {
		w.slope = mix(w.slope, d, cover);
		w.size = mix(w.size, size, cover);
		w.cover = max(w.cover, cover);
	}
}

// Drops that sit where they fell, until they are full or gone. cell: their distance (m); amount: share of the cells with one
void beads(inout Water w, vec2 g, float cell, float amount, float seed) {
	vec2 at = g / cell + seed * 17.0;
	vec2 id = floor(at);
	vec3 h = hash3(id + seed * 31.0);
	float clock = P.phases.z / (7.0 + 9.0 * h.y) + h.z;
	vec3 now = hash3(id + floor(clock) * 3.7 + seed);
	float radius = 0.13 + 0.27 * now.x * now.x;
	vec2 middle = vec2(0.5) + (now.yz - 0.5) * (1.0 - 2.0 * radius);
	vec2 d = at - id - middle;
	// Uneven outlines: water clings to the glass
	float a = atan(d.y, d.x);
	float wobble = 1.0 + 0.16 * sin(a * 2.0 + h.x * 40.0) + 0.09 * sin(a * 3.0 + h.y * 40.0);
	float full = amount * filled((id + middle - seed * 17.0) * cell);
	float grown = smoothstep(h.x, h.x + 0.12, full * 1.12) * smoothstep(0.0, 0.03, fract(clock)) * (1.0 - smoothstep(0.93, 1.0, fract(clock)));
	if (grown > 0.02) {
		radius *= 0.45 + 0.55 * grown;
		add_drop(w, d / (radius * wobble), radius * cell, 1.0);
	}
}

// Drops that run towards -y of `g` and leave small ones behind. way: how far they have come (m)
void runners(inout Water w, vec2 g, float wide, float amount, float way, float seed, vec2 place) {
	float column = floor(g.x / wide);
	vec3 h = hash3(vec2(column, seed));
	float tall = wide * (7.0 + 6.0 * h.x);
	// In fits and starts, never backwards
	float own = way * (0.55 + 0.9 * h.y) + h.z * 9.0;
	float moved = own + tall * 0.10 * sin(own / tall * 6.2831853);
	float y = g.y + moved;
	float row = floor(y / tall);
	vec3 k = hash3(vec2(column * 1.7 + seed, row));
	if (k.x > amount) {
		return;
	}
	float head = (0.12 + 0.25 * k.y) * tall;
	float path = wide * (0.5 + 0.16 * sin(g.y / wide * 0.9 + h.x * 30.0) + 0.10 * sin(g.y / wide * 2.3 + h.y * 30.0));
	float x = g.x - column * wide - path;
	float up = y - row * tall - head;
	float radius = wide * (0.13 + 0.10 * k.z);
	float there = filled(place);
	// The trail: a thin wet strip that breaks up into drops
	float far = up / (tall * 0.75);
	if (up > 0.0 && far < 1.0) {
		float cell = radius * 1.5;
		float n = floor(g.y / cell);
		vec3 t = hash3(vec2(column + seed, n));
		float small = radius * (0.22 + 0.33 * t.x) * (1.0 - far * 0.7);
		vec2 d = vec2(x + (t.y - 0.5) * radius * 0.5, (fract(g.y / cell) - 0.3 - 0.4 * t.z) * cell);
		add_drop(w, d / small, small, step(0.25, t.y) * there);
		float strip = (1.0 - smoothstep(0.35, 0.8, abs(x) / radius)) * (1.0 - smoothstep(0.0, 0.35, far));
		if (strip * there > w.cover) {
			w.slope = vec2(clamp(x / radius, -1.0, 1.0) * 0.55, 0.0);
			w.size = radius;
			w.cover = strip * 0.8 * there;
		}
	}
	vec2 d = vec2(x, up > 0.0 ? up / 1.7 : up) / radius;
	d.x *= 1.0 + 0.35 * clamp(d.y, 0.0, 1.0);
	add_drop(w, d, radius, there);
}

Water water_on(vec2 g) {
	Water w = Water(vec2(0.0), 0.0, 0.001);
	float big = 1.0 - 0.75 * P.water.z; // a fast airflow takes the large ones along
	beads(w, g, 0.0042, P.water.x * 0.75, 1.0);
	beads(w, g, 0.0075, P.water.x * 0.60 * mix(1.0, 0.7, P.water.z), 2.0);
	beads(w, g, 0.0140, P.water.x * 0.42 * big, 3.0);
	float falling = P.water.y * (1.0 - P.water.z);
	if (falling > 0.01) {
		runners(w, g, 0.026, falling * 0.7, P.phases.x, 5.0, g);
		runners(w, g + vec2(0.011, 0.0), 0.040, falling * 0.6, P.phases.x * 1.35, 6.0, g);
	}
	float driven = P.water.y * P.water.z;
	if (driven > 0.01) {
		// Away from where the air meets the glass. The map keeps angles, so the drops keep their shape
		vec2 p = g - BLOWN_FROM;
		float r = max(length(p), 0.02);
		vec2 away = p / r;
		vec2 q = vec2(atan(p.x, p.y), -log(r / 0.6)) * 0.6;
		Water s = Water(vec2(0.0), 0.0, 0.001);
		runners(s, q, 0.015, driven, P.phases.y, 7.0, g);
		runners(s, q + vec2(0.009, 0.0), 0.024, driven * 0.9, P.phases.y * 1.4, 8.0, g);
		runners(s, q + vec2(0.004, 0.0), 0.010, driven * 0.9, P.phases.y * 0.8, 9.0, g);
		if (s.cover > 0.0) {
			vec2 slope = vec2(away.y, -away.x) * s.slope.x - away * s.slope.y;
			w.slope = mix(w.slope, slope, s.cover);
			w.size = mix(w.size, s.size * r / 0.6, s.cover);
			w.cover = max(w.cover, s.cover);
		}
	}
	return w;
}

vec3 seen(vec2 uv, float level) {
	uv = abs(uv);
	uv = 1.0 - abs(1.0 - uv); // what lies outside of the picture: mirrored
	uv = clamp(uv, vec2(0.002), vec2(0.998));
	if (level < 0.5) {
		return textureLod(source, uv, 0.0).rgb;
	}
	float l = clamp(level - 1.0, 0.0, 5.0);
	int a = int(floor(l));
	vec3 fine = vec3(0.0);
	vec3 coarse = vec3(0.0);
	for (int i = 0; i < 6; i++) { // (an index has to be the same for all pixels)
		if (i == a) { fine = textureLod(copies[i], uv, 0.0).rgb; }
		if (i == min(a + 1, 5)) { coarse = textureLod(copies[i], uv, 0.0).rgb; }
	}
	return mix(fine, coarse, fract(l));
}

// Crystals that grow in from the edge: feathers across feathers
float crystals(vec2 g) {
	vec2 bent = g + 0.010 * vec2(fbm(g * 24.0), fbm(g * 24.0 + 9.0));
	float sum = 0.0;
	for (int i = 0; i < 3; i++) {
		float a = 0.6 + float(i) * 1.05;
		vec2 q = mat2(cos(a), sin(a), -sin(a), cos(a)) * bent;
		float needles = 1.0 - abs(2.0 * noise(q * vec2(40.0, 330.0) + float(i) * 13.0) - 1.0);
		needles = max(needles, 0.8 * (1.0 - abs(2.0 * noise(q * vec2(120.0, 760.0) + float(i) * 5.0) - 1.0)));
		sum = max(sum, needles * needles * smoothstep(0.25, 0.7, fbm(q * 14.0 + float(i) * 5.0)));
	}
	return sum;
}

void main() {
	ivec2 id = ivec2(gl_GlobalInvocationID.xy);
	ivec2 size = imageSize(picture);
	if (any(greaterThanEqual(id, size))) {
		return;
	}
	vec2 uv = (vec2(id) + 0.5) / vec2(size);
	vec3 way = vec3(P.frustum.xy + uv * P.frustum.zw, -1.0);
	vec2 to_uv = 1.0 / P.frustum.zw;  // a step on the glass (tangent) -> on the picture
	vec2 g;
	float metre; // of the glass, in pictures' heights
	if (P.dirt.z > 0.5) {
		g = vec2((uv.x - 0.5) * float(size.x) / float(size.y), 0.5 - uv.y) * LENS;
		metre = 1.0 / LENS;
	} else {
		vec3 d = mat3(P.to_glass) * way;
		g = AWAY * vec2(atan(d.x, -d.z), d.y / max(length(d.xz), 0.05));
		metre = abs(to_uv.y) / AWAY;
	}
	float aspect = float(size.x) / float(size.y);
	vec3 sum = vec3(0.0);
	const int N = 5;
	float turn = fract(52.9829189 * fract(dot(vec2(id), vec2(0.06711056, 0.00583715)))) * 2.0 * PI;
	for (int s = 0; s < N; s++) {
		float a = turn + float(s) * 2.39996;
		vec2 at = g + vec2(cos(a), sin(a)) * sqrt((float(s) + 0.5) / float(N)) * P.dirt.w;
		vec2 from = uv;
		float level = 0.0;
		float light = 1.0;

		// A film of running water bends the picture gently
		float edge;
		float since = since_wiped(at, edge);
		float film = P.water.w * (1.0 - exp(-since / (P.phases.w * 0.7)));
		// ... and what a blade has just left behind: fine streaks along its way
		float streaks = edge * exp(-since * 5.0) * min(P.water.x * 2.0, 1.0);
		if (film > 0.01) {
			vec2 f = at * vec2(26.0, 15.0) + vec2(0.0, mix(P.phases.x, -P.phases.y, P.water.z) * 9.0);
			vec2 wave = vec2(noise(f) - noise(f + vec2(0.35, 0.0)), noise(f + 5.0) - noise(f + vec2(5.0, 5.35)));
			from += wave * film * mix(0.085, 0.05, P.water.z) * vec2(1.0 / aspect, 1.0);
			level = film * 1.6;
		}
		if (streaks > 0.01) {
			float r = min(length(at - PIVOTS[0]), 9.0);
			from += (noise(vec2(r * 420.0, 1.0)) - 0.5) * streaks * 0.010 * vec2(1.0 / aspect, 1.0);
			level = max(level, streaks * 1.4);
		}

		if (P.water.x > 0.001) {
			Water w = water_on(at);
			if (w.cover > 0.0) {
				float r2 = dot(w.slope, w.slope);
				// A drop is a small wide lens: the world in it stands on its head
				vec2 bend = -w.slope * (0.16 + 0.34 * r2);
				vec2 through = from + vec2(bend.x / aspect, -bend.y);
				float pixels = max(w.size * metre * float(size.y), 0.5);
				float l = clamp(log2(0.34 * float(size.y) / pixels) - 1.0, 0.0, 5.0);
				vec3 drop = seen(through, l + 0.5);
				drop *= 1.12 - 0.72 * smoothstep(0.40, 1.0, r2);
				// The sky in its upper edge
				drop += seen(vec2(uv.x, 0.06), 5.0) * 0.35 * smoothstep(0.12, 0.0, dot(w.slope - vec2(-0.25, 0.52), w.slope - vec2(-0.25, 0.52)));
				vec3 past = seen(from, level) * light;
				sum += mix(past, drop, w.cover);
				continue;
			}
		}
		sum += seen(from, level) * light;
	}
	vec3 c = sum / float(N);

	// Dirt: dust that shines against the sun, specks, and what the wipers left at the end of their way
	if (P.dirt.x > 0.001) {
		float edge;
		since_wiped(g, edge);
		float clean = edge * step(0.5, P.wipers.w);
		float much = P.dirt.x * (1.0 - 0.82 * clean);
		much += P.dirt.x * 0.5 * clean * smoothstep(0.86, 1.0, 1.0 - abs(edge - 0.5)) ;
		float cloudy = fbm(g * 9.0) * 0.7 + fbm(g * 60.0) * 0.5;
		float dust = clamp(much * cloudy * 0.95, 0.0, 0.85);
		float c_sun = dot(normalize(way), P.sun.xyz);
		float forward = 0.36 / pow(max(1.36 - 1.2 * c_sun, 0.05), 1.5) * 0.10;
		vec3 around = seen(uv, 6.0);
		vec3 tint = vec3(0.60, 0.53, 0.43);
		c = mix(c, around * tint * 0.75, dust * 0.55) + P.sun.w * tint * forward * dust * 0.30;
		for (int i = 0; i < 4; i++) {
			float cell = 0.005 * pow(2.1, float(i));
			vec2 q = g / cell + float(i) * 9.0;
			vec3 h = hash3(floor(q) + float(i) * 41.0);
			vec3 k = hash3(floor(q) + float(i) * 23.0 + 5.0);
			float r = 0.04 + 0.16 * k.x * k.x;
			vec2 d = fract(q) - 0.25 - 0.5 * h.xy;
			// Splashes and crumbs: an edge as uneven as the place wants it
			float uneven = noise(d / r * 1.4 + h.xy * 50.0) - 0.5 + 0.5 * (noise(d / r * 4.0 + h.yx * 50.0) - 0.5);
			float soft = 0.15 + P.dirt.w / (cell * r);
			float spot = 1.0 - smoothstep(1.0 - soft, 1.0 + soft * 0.5, length(d) / r + uneven * 0.9);
			spot /= 1.0 + soft * soft * 0.6;
			c = mix(c, mix(around * vec3(0.16, 0.13, 0.09), c, 0.15), spot * step(h.z, much * 0.45) * (0.35 + 0.5 * k.y));
		}
	}

	// Ice
	if (P.dirt.y > 0.001) {
		vec2 span = P.dirt.z > 0.5 ? vec2(0.5 * aspect, 0.5) * LENS : vec2(0.95, 0.56);
		vec2 o = abs(g) / span;
		float out_there = pow(pow(o.x, 4.0) + pow(o.y, 4.0), 0.25);
		vec2 q = P.dirt.z > 0.5 ? g * 5.0 : g;
		float grain = crystals(q);
		float wide = fbm(q * 7.0) * 1.07;
		float ice = smoothstep(0.0, 0.34, out_there * 0.95 + wide * 0.75 + grain * 0.22 - mix(1.70, 0.10, P.dirt.y));
		if (ice > 0.0) {
			float e = 0.0012;
			vec2 tilt = vec2(crystals(q + vec2(e, 0.0)) - grain, crystals(q + vec2(0.0, e)) - grain);
			vec3 behind = seen(uv + tilt * 0.03 * vec2(1.0 / aspect, -1.0), 1.5 + ice * 3.5);
			vec3 white = seen(uv, 6.0) * vec3(0.95, 1.0, 1.06) * (0.65 + 0.45 * grain) + seen(vec2(uv.x, 0.1), 6.0) * (0.34 + 0.30 * grain);
			float c_sun = max(dot(normalize(way), P.sun.xyz), 0.0);
			white += P.sun.w * vec3(1.0, 0.95, 0.85) * (0.02 + 0.10 * pow(c_sun, 6.0)) * (0.4 + grain);
			c = mix(c, mix(behind, white, 0.30 + 0.62 * ice * (0.80 + 0.20 * grain)), ice);
		}
	}

	// The wipers themselves
	if (P.wipers.w > 0.5 && P.dirt.z < 0.5) {
		float now = mix(SWEEP.x, SWEEP.y, wiper_at(P.wipers.z));
		for (int i = 0; i < 2; i++) {
			vec2 d = g - PIVOTS[i];
			vec2 along = vec2(cos(now), sin(now));
			float l = dot(d, along);
			float side = dot(d, vec2(-along.y, along.x));
			float soft = 0.0015 + P.dirt.w;
			float blade = (1.0 - smoothstep(0.0045 - soft, 0.0045 + soft, abs(side))) * smoothstep(BLADE.x - soft, BLADE.x + soft, l) * (1.0 - smoothstep(BLADE.y - soft, BLADE.y + soft, l));
			float bow = 0.014 + 0.010 * cos(clamp((l - 0.05) / 0.34, 0.0, 1.0) * PI);
			float arm = (1.0 - smoothstep(0.006 - soft, 0.006 + soft, abs(side + bow))) * step(0.0, l) * (1.0 - smoothstep(0.39, 0.40, l));
			c = mix(c, seen(vec2(uv.x, 0.1), 6.0) * 0.035, max(blade, arm) * 0.97);
		}
	}
	imageStore(picture, id, vec4(c, texelFetch(source, id, 0).a));
}
"""
