// Water and dust on the paint and the glass of vehicles, aircraft and ships. Lengths in metres.
global uniform vec4 ground_weather_rain; // w: time (s), the same on every computer (GroundWeather)

vec4 wet_hash(vec2 p) {
	vec4 q = fract(vec4(p.xyxy) * vec4(0.1031, 0.1030, 0.0973, 0.1099));
	q += dot(q, q.wzxy + 33.33);
	return fract((q.xxyz + q.yzzw) * q.zywx);
}

float wet_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = p - i;
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(wet_hash(i).x, wet_hash(i + vec2(1.0, 0.0)).x, f.x), mix(wet_hash(i + vec2(0.0, 1.0)).x, wet_hash(i + vec2(1.0, 1.0)).x, f.x), f.y);
}

// Beads of water, `cells` of them on a metre: xy how the surface leans, z 1 on a bead. In rain they come and go.
vec3 wet_beads(vec2 p, float cells, float amount, float rain) {
	vec2 at = p * cells;
	vec2 cell = floor(at);
	vec4 h = wet_hash(cell + cells);
	if (rain > 0.0) {
		h = wet_hash(cell + cells + 71.0 * floor(ground_weather_rain.w * 0.35 * (0.5 + rain) + h.w * 5.0));
	}
	if (h.x > amount) {
		return vec3(0.0);
	}
	vec2 d = (at - cell - 0.5 - (h.yz - 0.5) * 0.45) / mix(0.13, 0.3, h.w * h.w);
	d.x *= 1.0 + 0.35 * (h.y - 0.5);
	float r = dot(d, d);
	return r < 1.0 ? vec3(d * 0.85, smoothstep(1.0, 0.75, r)) : vec3(0.0);
}

// Drops that run down a wall: p.y is up
vec3 wet_runs(vec2 p, float amount) {
	float column = floor(p.x * 26.0);
	vec4 h = wet_hash(vec2(column, 7.0));
	float way = p.y * 1.4 + ground_weather_rain.w * (0.12 + 0.3 * h.y) + h.z;
	vec4 k = wet_hash(vec2(column, floor(way)));
	if (k.x > amount) {
		return vec3(0.0);
	}
	float along = fract(way);
	float x = (fract(p.x * 26.0) - 0.5 - (k.y - 0.5) * 0.5 - 0.12 * sin(p.y * 31.0 + k.z * 6.0)) / mix(0.07, 0.16, smoothstep(0.1, 0.0, along));
	float there = smoothstep(1.0, 0.6, abs(x)) * smoothstep(0.75, 0.1, along);
	return vec3(x * 0.7 * there, 0.0, there);
}

// All the water on a surface. rest: its place on the vehicle, n: how it looks there (y up), pixel: size of a pixel there. xyz: what to
// add to the normal (the axes of `rest`), w: 1 on a drop
vec4 wet_drops(vec3 rest, vec3 n, float wet, float rain, float pixel) {
	float near = 1.0 - smoothstep(0.0025, 0.011, pixel);
	if (wet <= 0.02 || near <= 0.0) {
		return vec4(0.0);
	}
	vec3 a = abs(n);
	bool top = a.y > 0.72;
	bool side = a.x > a.z;
	vec2 p = top ? rest.xz : (side ? rest.zy : rest.xy);
	vec3 s = wet_beads(p, 34.0, wet * 0.5, rain);
	if (s.z <= 0.0) {
		s = wet_beads(p + 0.37, 61.0, wet * 0.62, rain);
	}
	if (s.z <= 0.0) {
		s = wet_beads(p + 0.71, 118.0, wet * 0.6, rain);
	}
	if (!top && rain > 0.0) {
		vec3 run = wet_runs(p, rain * 0.75);
		s = mix(s, run, step(0.05, run.z));
	}
	s *= near;
	return vec4(top ? vec3(s.x, 0.0, s.y) : (side ? vec3(0.0, s.y, s.x) : vec3(s.x, s.y, 0.0)), s.z);
}
