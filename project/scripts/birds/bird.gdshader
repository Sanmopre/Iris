shader_type spatial;
render_mode cull_disabled;
// Feathers. The mesh has the shape and the colours; barbs and shafts of the flight feathers, the rows of small feathers on the body and the
// gloss of a neck are drawn here, a little different for each bird.
#include "res://scripts/birds/bird_move.gdshaderinc"

group_uniforms plumage;
uniform vec3 under = vec3(0.6);       // the flight feathers from below: this colour (linear) ...
uniform float under_share = 0.5;      // ... by so much
uniform vec3 gloss_a = vec3(0.025, 0.085, 0.06); // of a glossy neck, seen from here and from there
uniform vec3 gloss_b = vec3(0.11, 0.035, 0.10);
uniform vec3 dark = vec3(0.05, 0.05, 0.06);    // of the dark birds among them
uniform float dark_share = 0.0;                // how many they are
uniform vec4 specks = vec4(0.45, 0.33, 0.2, 0.0); // pale tips of small feathers; alpha: on how many of them
uniform float rows = 1.0;                      // how much the small feathers show

varying flat float one;
varying float what;

float hash2(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void vertex() {
	one = INSTANCE_CUSTOM.w;
	what = COLOR.a;
	bird_move(VERTEX, NORMAL, UV, UV2, INSTANCE_CUSTOM);
}

void fragment() {
	vec3 base = COLOR.rgb;
	bool feather = what > 0.9;
	bool bare = what < 0.15;
	float own = fract(one * 17.31);
	if (!bare && own < dark_share) {
		base = mix(base, dark * (0.6 + base), 0.8);
	}
	base *= bare ? 1.0 : 0.90 + 0.22 * fract(one * 7.7);
	float rough = 0.78;
	float seen = 1.0;
	vec3 bump = vec3(0.0);
	if (feather) {
		float fine = 1.0 - smoothstep(0.02, 0.10, fwidth(UV2.y));
		base = FRONT_FACING ? base : mix(base, under * (0.35 + 1.3 * base), under_share);
		// Barbs slant to the tip, the shaft is pale; an edge lies in the shade of the next feather
		float barb = sin((UV2.x * 90.0 - abs(UV2.y) * 9.0) * 3.0) * 0.5 + 0.5;
		base *= 1.0 - 0.10 * barb * fine;
		base = mix(base, base * 0.72 + 0.03, (1.0 - smoothstep(0.03, 0.09, abs(UV2.y))) * fine * 0.7);
		base *= 1.0 - 0.30 * smoothstep(0.72, 1.0, abs(UV2.y));
		rough = 0.66;
	} else if (!bare) {
		// Small feathers lie like roof tiles, every other row half a feather further
		vec2 q = UV2;
		float fine = (1.0 - smoothstep(0.12, 0.5, max(fwidth(q.x), fwidth(q.y)))) * rows;
		if (fine > 0.0) {
			float best = 0.0;
			float edge = 0.0;
			float tone = 0.0;
			float edge_at = 0.0;
			float tip = 1.0;
			for (int k = 0; k < 2; k++) { // the one on top of this place: the row in front of it, or this row
				float r = floor(q.x) - float(k);
				vec2 c = vec2(q.x - r, fract(q.y + 0.5 * mod(r, 2.0)) - 0.5);
				float round_ = length(vec2(max(c.x - 0.75, 0.0) * 1.35, c.y) * vec2(1.0, 1.15));
				if (k == 1 && round_ < 0.62 || k == 0 && best == 0.0) {
					best = 1.0;
					edge_at = round_;
					tip = c.y;
					edge = smoothstep(0.42, 0.62, round_);
					tone = hash2(vec2(r, floor(q.y + 0.5 * mod(r, 2.0))));
					bump = vec3(c.y * 0.12, 0.0, (c.x - 0.5) * 0.08);
				}
			}
			base *= mix(1.0, (0.96 + 0.09 * tone) * (1.0 - 0.08 * edge), fine);
			float speck = step(1.0 - specks.a, fract(tone * 7.3)) * smoothstep(0.30, 0.44, edge_at) * (1.0 - smoothstep(0.12, 0.2, abs(tip)));
			base = mix(base, specks.rgb, speck * fine);
			bump *= fine;
		}
		float sheen = smoothstep(0.36, 0.64, what);
		if (sheen > 0.0) {
			float turn = dot(normalize(NORMAL), normalize(VIEW)) + 0.10 * sin(UV2.x * 2.1);
			base = mix(base, mix(gloss_b, gloss_a, smoothstep(0.35, 0.75, turn)), sheen * 0.34);
			rough = mix(rough, 0.42, sheen);
		}
	} else {
		rough = 0.35;
	}
	ALBEDO = base;
	NORMAL = normalize(NORMAL + (VIEW_MATRIX * MODEL_MATRIX * vec4(bump, 0.0)).xyz);
	ROUGHNESS = rough;
	SPECULAR = bare ? 0.5 : 0.25;
	BACKLIGHT = feather ? base * 0.55 : vec3(0.0); // the sun shines through a wing
}
