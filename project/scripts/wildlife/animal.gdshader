shader_type spatial;
render_mode cull_disabled;
// Hide, wool and feathers of the animals: the mesh has the shape and the light and dark parts, the coat's colour, its patches and its
// hair are made here, a little different for each animal.
#include "res://scripts/wildlife/animal_move.gdshaderinc"

group_uniforms coat;
uniform vec3 coats[4];                // linear; one of them for each animal
uniform float patches = 0.0;          // share of white patches on the animals of the last coat
uniform float hair = 1.0;             // how deep the wool is
uniform float grain = 60.0;           // hairs or curls in a metre

varying vec3 at;       // on the animal, unmoved (m)
varying vec3 at_normal;
varying flat float one;
varying float own;
varying float wool;

float hash3(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

float noise3(vec3 p) {
	vec3 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash3(i), hash3(i + vec3(1, 0, 0)), f.x), mix(hash3(i + vec3(0, 1, 0)), hash3(i + vec3(1, 1, 0)), f.x), f.y),
			mix(mix(hash3(i + vec3(0, 0, 1)), hash3(i + vec3(1, 0, 1)), f.x), mix(hash3(i + vec3(0, 1, 1)), hash3(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

void vertex() {
	at = VERTEX;
	at_normal = NORMAL;
	one = INSTANCE_CUSTOM.w;
	own = COLOR.a;
	wool = UV2.y;
	animal_move(VERTEX, NORMAL, UV, UV2, INSTANCE_CUSTOM);
}

void fragment() {
	int which = min(int(one * 4.0), 3);
	vec3 coat = coats[which] * (0.82 + 0.36 * fract(one * 17.0));
	vec3 seed = vec3(one * 91.0, one * 47.0, one * 13.0);
	if (which == 3 && patches > 0.0) {
		float white = noise3(at * 2.1 + seed) * 0.7 + noise3(at * 5.3 + seed) * 0.3;
		coat = mix(coat, vec3(0.62, 0.58, 0.52), smoothstep(patches - 0.012, patches + 0.012, white) * step(patches, 1.0));
	}
	// Dirt from below, light from wear on the back
	float low = clamp(at.y / max(pivot[1].y, 0.05), 0.0, 1.4);
	coat *= mix(vec3(0.62, 0.55, 0.46), vec3(1.0), smoothstep(0.05, 0.9, low));
	vec3 base = mix(COLOR.rgb, COLOR.rgb * coat, own);
	float distance_fade = clamp(1.0 - length(VERTEX) * (1.0 / 45.0), 0.0, 1.0);
	float curls = noise3(at * grain) * 0.6 + noise3(at * grain * 2.3) * 0.4;
	float blotch = noise3(at * 7.0 + seed);
	base *= mix(1.0, 0.62 + 0.76 * curls, distance_fade * mix(0.35, 1.0, wool * hair)) * (0.86 + 0.28 * blotch);
	ALBEDO = base;
	// The curls stand out of the wool
	if (distance_fade > 0.0) {
		float e = 0.35 / grain;
		vec3 g = vec3(noise3((at + vec3(e, 0, 0)) * grain), noise3((at + vec3(0, e, 0)) * grain), noise3((at + vec3(0, 0, e)) * grain)) - noise3(at * grain);
		g -= at_normal * dot(g, at_normal);
		NORMAL = normalize(NORMAL - (VIEW_MATRIX * vec4(mat3(MODEL_MATRIX) * g, 0.0)).xyz * distance_fade * (0.10 + 1.25 * wool * hair));
	}
	ROUGHNESS = mix(0.72, 0.97, max(wool, 0.4));
	SPECULAR = 0.25;
	BACKLIGHT = beat > 0.0 ? base * 0.35 : vec3(0.0);
}
