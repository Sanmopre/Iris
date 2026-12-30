// The marks of rotors on water (WaterWash): ripples that run outwards and streaks of foam torn from them.
uniform int wash_count = 0;
uniform vec4 wash_at[8]; // engine position, radius of the rotor (m)
uniform vec4 wash_up[8]; // up, strength (0..1)
uniform float wash_time = 0.0;

float wash_hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

// (x comes round again after `around` cells)
float wash_noise(vec2 p, float around) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float x0 = mod(i.x, around);
	float x1 = mod(i.x + 1.0, around);
	return mix(mix(wash_hash(vec2(x0, i.y)), wash_hash(vec2(x1, i.y)), f.x),
			mix(wash_hash(vec2(x0, i.y + 1.0)), wash_hash(vec2(x1, i.y + 1.0)), f.x), f.y);
}

// The slope of the water at an engine position (xyz, up the slope) and its foam (w); `footprint`: size of a pixel there (m).
vec4 rotor_wash(vec3 world, float footprint) {
	vec4 sum = vec4(0.0);
	for (int i = 0; i < wash_count; i++) {
		vec3 up = wash_up[i].xyz;
		vec3 away = world - wash_at[i].xyz;
		away -= up * dot(away, up);
		float radius = wash_at[i].w;
		float d = length(away) / radius;
		if (d > 5.0 || d < 0.001) {
			continue;
		}
		float strength = wash_up[i].w;
		vec3 side = normalize(cross(up, abs(up.x) < 0.9 ? vec3(1.0, 0.0, 0.0) : vec3(0.0, 0.0, 1.0)));
		vec3 out_dir = away / (d * radius);
		float angle = atan(dot(out_dir, cross(side, up)), dot(out_dir, side)) / 6.28318 + 0.5;
		// strongest under the tips of the blades, dying out over a few radii
		float push = strength * smoothstep(0.15, 0.8, d) * exp(-max(d - 1.0, 0.0) * 0.9) * (1.0 - smoothstep(4.0, 5.0, d));
		float metres = d * radius;
		float run = wash_time * (3.0 + 5.0 * strength);
		float crest = 0.0;
		float ragged = wash_noise(vec2(angle * 48.0, metres * 0.35 - run * 0.35), 48.0) - 0.5;
		// two sets of ripples, 1.6 m and 0.6 m long, while the pixels can show them
		crest += sin((metres - run) * 3.9 + ragged * 7.0) * (1.0 - smoothstep(0.3, 0.9, footprint)) * 0.55;
		crest += sin((metres - run * 1.25) * 10.5 + ragged * 11.0) * (1.0 - smoothstep(0.1, 0.35, footprint)) * 0.45;
		sum.xyz += out_dir * crest * push * 0.7;
		// foam: torn into short streaks that run outwards, in patches, thickest in a ring just outside the tips
		float metre_run = metres - run;
		vec2 flat_at = vec2(dot(away, side), dot(away, cross(side, up)));
		float bend = (wash_noise(flat_at * 0.45 + 40.0 - out_dir.xz * run * 0.4, 1e6) - 0.5) * 0.09;
		float around = floor(130.0 * clamp(radius / 5.0, 0.5, 3.0));
		// as wide out there as near the middle: twice as many streaks at twice the distance
		float octave = log2(max(d, 0.5)) + 1.0;
		float finer = around * exp2(floor(octave));
		float turn = fract(angle + bend);
		float streaks = mix(wash_noise(vec2(turn * finer, metre_run * 1.1), finer),
				wash_noise(vec2(turn * finer * 2.0, metre_run * 1.1 + 7.0), finer * 2.0), fract(octave));
		float patches = wash_noise(flat_at * 0.9 - vec2(dot(out_dir, side), dot(out_dir, cross(side, up))) * run * 0.9 + 300.0, 1e6);
		float ring = smoothstep(0.55, 1.05, d) * exp(-max(d - 1.05, 0.0) * 1.5);
		float foam = smoothstep(0.55, 1.3, streaks * 0.45 + patches * 0.5 + 0.45 * ring + 0.3 * crest) * smoothstep(0.02, 0.3, ring);
		sum.w = max(sum.w, foam * 0.75 * smoothstep(0.35, 0.9, strength));
	}
	return sum;
}
