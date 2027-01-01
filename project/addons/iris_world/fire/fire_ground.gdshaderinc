// What wildfires (Wildfires) leave on the land: where it burnt, how long ago, what still glows, and the shade of their smoke. Read by the
// materials of the tiles (WildfireShaders), by the grass (GroundCover) and by the thermal twins (IRTwinShader).
#ifndef FIRE_GROUND
#define FIRE_GROUND

global uniform sampler2DArray fire_maps : filter_linear, repeat_disable; // by fire: seconds from its start until it gets there; whether it burns
global uniform mat4 fire_places;       // by fire: its middle (world x and z), 1 / side of its map (0: no fire), seconds since its start
global uniform vec4 fire_outs;         // by fire: seconds after its start at which it was put out
global uniform vec4 fire_light;        // x: brightness of embers (display units), y: clock, z: 1 = there is a fire, w: how black the land is
global uniform sampler2DArray fire_shades : filter_linear, repeat_disable; // by fire: sunlight that its smoke lets through
global uniform mat4 fire_shade_places; // by fire: middle of that picture (world x and z), 1 / its side, height of its plane
global uniform vec4 fire_sun;          // the way to the sun, w: how much of the light is the sun's

float fire_hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

float fire_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(fire_hash(i), fire_hash(i + vec2(1.0, 0.0)), f.x), mix(fire_hash(i + vec2(0.0, 1.0)), fire_hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

struct FireMark {
	float burnt; // 0 to 1
	float age;   // seconds since the front came
	vec2 at;     // metres from the middle of the fire
};

// The newest fire at a place (world).
FireMark fire_mark(vec3 world) {
	FireMark mark = FireMark(0.0, 1e9, vec2(0.0));
	if (fire_light.z < 0.5) {
		return mark;
	}
	for (int i = 0; i < 4; i++) {
		vec4 place = fire_places[i];
		vec2 q = world.xz - place.xy;
		vec2 uv = q * place.z + 0.5;
		if (place.z <= 0.0 || any(lessThan(uv, vec2(0.004))) || any(greaterThan(uv, vec2(0.996)))) {
			continue;
		}
		// Its edge is not that of the map's squares: it eats into the land in tongues
		float wide = fire_noise(q / 23.0);
		float fine = fire_noise(q / 5.5 + 40.0);
		vec2 off = (vec2(wide, fire_noise(q / 23.0 + 70.0)) - 0.5) * 22.0 + (vec2(fine, fire_noise(q / 5.5 + 90.0)) - 0.5) * 7.0;
		vec2 there = textureLod(fire_maps, vec3(uv + off * place.z, float(i)), 0.0).rg;
		float age = place.w - there.x;
		if (age <= 0.0 || there.x > fire_outs[i] || age > mark.age) {
			continue;
		}
		float burnt = smoothstep(0.42, 0.58, there.y + (fine - 0.5) * 0.3) * smoothstep(0.0, 12.0, age);
		if (burnt > 0.0) {
			mark = FireMark(burnt, place.w > fire_outs[i] ? age + (place.w - fire_outs[i]) * 8.0 : age, q);
		}
	}
	return mark;
}

// How much of the ground glows there, 0 to 1. pixel: metres of a pixel (what is smaller is given as its mean).
float fire_embers(FireMark mark, float pixel) {
	float left = exp(-mark.age / 45.0) * 0.42 + exp(-mark.age / 420.0) * 0.13;
	if (left < 0.002) {
		return 0.0;
	}
	float n = fire_noise(mark.at * 2.3) * 0.5 + fire_noise(mark.at * 7.1) * 0.3 + fire_noise(mark.at / 4.0) * 0.2;
	n += (fire_noise(mark.at * 1.3 + fire_light.y * 0.5) - 0.5) * 0.12; // the wind fans them
	float points = smoothstep(0.78 - left, 0.95 - left * 0.8, n);
	return mark.burnt * mix(points, left * 0.35, smoothstep(0.3, 2.0, pixel));
}

// Of a glowing place, display units.
vec3 fire_ember_light(float glow) {
	return mix(vec3(0.9, 0.09, 0.008), vec3(1.0, 0.36, 0.05), glow) * glow * fire_light.x;
}

// How much hotter than its surroundings burnt ground is (K).
float fire_heat(FireMark mark) {
	return mark.burnt * (0.7 + 0.6 * fire_noise(mark.at / 6.0)) * 330.0 * pow(1.0 + mark.age / 30.0, -0.62);
}

// The colour of burnt ground: black, with white ash where much burnt, and brown earth that shows through. What is pale was stone.
// pixel: metres of a pixel.
vec3 fire_ground(vec3 c, FireMark mark, float pixel) {
	float patches = fire_noise(mark.at / 11.0) * 0.6 + mix(fire_noise(mark.at / 3.1), 0.5, smoothstep(1.0, 4.0, pixel)) * 0.4;
	float fine = mix(fire_noise(mark.at * 1.7), 0.5, smoothstep(0.2, 0.9, pixel));
	float l = dot(c, vec3(0.2126, 0.7152, 0.0722));
	vec3 soot = vec3(0.021, 0.019, 0.018) * (0.55 + 0.9 * fine);
	soot = mix(soot, vec3(0.06, 0.042, 0.03) * (0.6 + 0.8 * fine), smoothstep(0.45, 0.25, patches) * 0.6);
	soot = mix(soot, vec3(0.20, 0.19, 0.185) * (0.6 + 0.5 * fine), smoothstep(0.58, 0.9, patches + (fine - 0.5) * 0.3) * 0.45);
	soot += max(l - 0.28, 0.0) * 0.35; // stone with soot on it
	return mix(c, soot, mark.burnt * 0.96 * fire_light.w);
}

// The share of the light that the smoke above lets through.
float fire_shade(vec3 world) {
	float left = 1.0;
	if (fire_light.z < 0.5 || fire_sun.w < 0.01) {
		return 1.0;
	}
	for (int i = 0; i < 4; i++) {
		vec4 place = fire_shade_places[i];
		if (place.z <= 0.0) {
			continue;
		}
		vec2 uv = (world.xz - fire_sun.xz / max(fire_sun.y, 0.12) * (world.y - place.w) - place.xy) * place.z + 0.5;
		vec2 edge = min(uv, 1.0 - uv);
		if (min(edge.x, edge.y) > 0.0) {
			left *= mix(1.0, textureLod(fire_shades, vec3(uv, float(i)), 0.0).r, smoothstep(0.0, 0.05, min(edge.x, edge.y)));
		}
	}
	return mix(1.0, left, fire_sun.w);
}

#endif
