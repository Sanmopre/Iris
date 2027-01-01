// What the shaders of smoke and vapour share that march through a volume (smoke_tube.gdshader, vapour.gdshader): noise from a
// small texture of random numbers (IrisFx.grain()), and light that passes through and is scattered.

uniform sampler3D grain : filter_linear, repeat_enable;

// Smooth noise, 0 to 1: one cell for each unit; it repeats after 32.
float grain_at(vec3 p) {
	vec3 cell = floor(p);
	vec3 f = p - cell;
	f = f * f * (3.0 - 2.0 * f);
	return textureLod(grain, (cell + f + 0.5) / 32.0, 0.0).r;
}

// Smooth noise with cells of 2^octave. Its place depends on the octave alone: the same one is found from every size.
float octave_at(vec3 p, float octave) {
	return grain_at(p * exp2(-octave) + fract(octave * 0.37) * 23.0);
}

// Billows whose largest are as big as `size`; `size` may change from place to place without the noise sliding.
float billows(vec3 p, float size) {
	float level = log2(max(size, 1e-4));
	float whole = floor(level);
	float part = level - whole;
	float big = octave_at(p, whole + 1.0);
	float a = octave_at(p, whole);
	float b = octave_at(p, whole - 1.0);
	float c = octave_at(p, whole - 2.0);
	return 0.54 * mix(a, big, part) + 0.29 * mix(b, a, part) + 0.17 * mix(c, b, part);
}

// The nearest surface behind this pixel, as a distance along the ray (view space).
float free_way(sampler2D depth, vec2 at, mat4 unproject, vec3 ray) {
	vec4 there = unproject * vec4(at * 2.0 - 1.0, texture(depth, at).r, 1.0);
	return (there.z / there.w) / min(ray.z, -1e-4);
}

// A dither that hides the steps of the march.
float dither(vec2 pixel) {
	return fract(52.9829189 * fract(dot(pixel, vec2(0.06711056, 0.00583715))));
}

// Light on a cloud: bright on the side of the light, soft in the shade, and glowing around the light seen through it where it is thin.
vec3 scattered(vec3 normal, vec3 light, vec3 view, float alpha) {
	// Light goes round inside a cloud many times: the shade is never dark
	float lit = 0.3 + 0.7 * pow(0.5 + 0.5 * dot(normal, light), 1.4);
	lit = mix(0.75, lit, smoothstep(0.1, 0.9, alpha));
	float c = dot(-view, light);
	float forward = 0.36 / pow(1.36 - 1.2 * c, 1.5); // Henyey and Greenstein, 0.6
	return vec3(lit * 0.85 + forward * mix(0.5, 0.1, alpha)) / PI;
}
