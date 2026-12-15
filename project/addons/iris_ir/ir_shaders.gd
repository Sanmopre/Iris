@tool
class_name IRShaders
extends RefCounted
## GLSL compute shaders of the IR camera (IRCompositorEffect). Every pass declares the same Params (binding 0)
## and State (binding 1) buffers; the stages are bits of Params.flags.x (IRSensor.STAGES order).
##
## radiance   twin buffer (+ depth) -> radiance at the aperture: the surface's (or the sky's, with a cloud layer),
##            through the air (transmission and path radiance over the slant path)
## blur_h/v   the optics' point spread (diffraction + aberrations: a Gaussian of the profile's width)
## detector   thermal lag (microbolometer time constant), responsivity and offset fixed patterns, their drift
##            since the last non-uniformity correction, temporal and column noise, dead and hot pixels, the ADC
## lp_h/v     low-pass of the counts (for detail enhancement)
## agc        one work group: plateau histogram equalisation, the linear span (percentiles, damped), clears the
##            histogram for the next frame
## display    the counts to grey levels (auto: histogram + linear; manual: gain and level), detail enhancement,
##            polarity, palette, 8 bits, symbology; holds the frame while the shutter is closed (NUC)

const COMMON := """
#version 450

#define ST_ATMOSPHERE 0
#define ST_CLOUDS 1
#define ST_OPTICS 2
#define ST_LAG 3
#define ST_NOISE 4
#define ST_FIXED_PATTERN 5
#define ST_DRIFT 6
#define ST_COLUMN_NOISE 7
#define ST_DEFECTS 8
#define ST_QUANTIZATION 9
#define ST_AGC 10
#define ST_DDE 11
#define ST_SYMBOLOGY 12

#define BINS 1024

layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;

layout(set = 0, binding = 0, std430) restrict readonly buffer Params {
	mat4 inv_projection;
	mat4 camera;   // camera to world
	vec4 size;     // w, h, 1/w, 1/h
	vec4 timing;   // time, dt, frame, seed
	ivec4 flags;   // stages, palette, view, hold (shutter closed)
	vec4 band;     // lo um, hi um, B(T_air), T_air
	vec4 sky;      // B(T_cloud), sky emissivity at the zenith, cloud cover, cloud base above the ground (m)
	vec4 up;       // world up, camera height above the ground (m)
	vec4 air;      // aerosol + rain extinction (1/m, at the ground), water vapour absorption (1/m, at the ground), line absorption (per sqrt(km)), -
	vec4 heights;  // scale heights (m): aerosols, water vapour
	vec4 optics;   // PSF sigma (px), lag alpha, NETD (radiance), offset fixed pattern sigma (radiance)
	vec4 detector; // gain fixed pattern sigma, drift sigma (radiance), column noise sigma (radiance), dead pixel fraction
	vec4 adc;      // radiance at count 0, at full scale, bits, -
	vec4 agc;      // plateau (fraction of pixels per bin), histogram share, damping, detail gain
	vec4 manual;   // manual (1) or auto (0), gain, level (0..1), black hot (1)
	vec4 view;     // temperature view: lo, hi (K); clouds: wind offset (m) x, y
	vec4 reticle;  // size (px), thickness, -, -
} P;

layout(set = 0, binding = 1, std430) restrict buffer State {
	float st[16]; // 0 lo, 1 hi (linear span, counts, damped), 2 frames, 3 -, 4 5 histogram range of this frame
	              // (counts; 0 0: the whole ADC), 6 7 range of the equalisation table
	float lut[BINS];
	uint hist[BINS];
} S;

bool stage(int s) {
	return (P.flags.x & (1 << s)) != 0;
}

uint hash(uint x) {
	x ^= x >> 16; x *= 0x7feb352du; x ^= x >> 15; x *= 0x846ca68bu; x ^= x >> 16;
	return x;
}

float rand01(uvec3 v) {
	return float(hash(v.x * 1973u + hash(v.y * 9277u + hash(v.z * 26699u)))) / 4294967295.0;
}

// Normal variate (Box-Muller) from three integers
float gauss(uvec3 v) {
	float u1 = max(rand01(v), 1e-7);
	float u2 = rand01(v + uvec3(7u, 13u, 101u));
	return sqrt(-2.0 * log(u1)) * cos(6.2831853 * u2);
}

float planck(float t, float lo, float hi) {
	float dl = (hi - lo) / 12.0;
	float s = 0.0;
	for (int i = 0; i < 12; i++) {
		float l = lo + (float(i) + 0.5) * dl;
		float x = 14387.77 / (l * max(t, 1.0));
		s += x < 80.0 ? 1.191042e8 / (l * l * l * l * l * (exp(x) - 1.0)) : 0.0;
	}
	return s * dl;
}

vec3 srgb_to_linear(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}
"""

## The twin buffer to radiance at the aperture. out: R radiance, G surface temperature (K), B emissivity, A distance
const RADIANCE := """
layout(set = 0, binding = 2, rgba16f) uniform restrict readonly image2D color_image;
layout(set = 0, binding = 3) uniform sampler2D depth_tex;
layout(set = 0, binding = 4, rgba32f) uniform restrict writeonly image2D dst;

float sky_radiance(float sin_el) {
	float s = max(sin_el, 0.03);
	float eps = 1.0 - pow(1.0 - P.sky.y, 1.0 / s);
	return eps * P.band.z;
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	uvec2 q = uvec2(ivec2(i) + 32768);
	float a = rand01(uvec3(q, 3u));
	float b = rand01(uvec3(q + uvec2(1u, 0u), 3u));
	float c = rand01(uvec3(q + uvec2(0u, 1u), 3u));
	float d = rand01(uvec3(q + uvec2(1u, 1u), 3u));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm(vec2 p) {
	float s = 0.0;
	float a = 0.5;
	for (int i = 0; i < 5; i++) {
		s += a * value_noise(p);
		p = p * 2.03 + vec2(17.1, 5.3);
		a *= 0.5;
	}
	return s;
}

// Mean density factor of an exponential atmosphere (scale height h) between heights a and b
float column(float a, float b, float h) {
	float d = b - a;
	if (abs(d) < 1.0) {
		return exp(-0.5 * (a + b) / h);
	}
	return h * (exp(-a / h) - exp(-b / h)) / d;
}

void main() {
	ivec2 id = ivec2(gl_GlobalInvocationID.xy);
	if (id.x >= int(P.size.x) || id.y >= int(P.size.y)) {
		return;
	}
	vec2 uv = (vec2(id) + 0.5) * P.size.zw;
	float depth = textureLod(depth_tex, uv, 0.0).r;
	vec4 vp = P.inv_projection * vec4(uv * 2.0 - 1.0, max(depth, 1e-7), 1.0);
	vec3 view_pos = vp.xyz / vp.w;
	vec3 dir = normalize(mat3(P.camera) * view_pos);
	float sin_el = dot(dir, P.up.xyz);
	float l_ref = P.band.z;
	float t_air = P.band.w;
	vec4 twin = imageLoad(color_image, id);
	float l;
	float t_surface;
	float eps;
	float dist;
	if (depth <= 0.0) {
		// The sky: clear air by elevation, a cloud layer at the base (black bodies at its temperature)
		l = sky_radiance(sin_el);
		if (stage(ST_CLOUDS) && P.sky.z > 0.0 && sin_el > 0.01 && P.up.w < P.sky.w) {
			vec3 hit = P.camera[3].xyz + dir * (P.sky.w - P.up.w) / sin_el;
			vec2 p = hit.xz + P.view.zw; // the engine frame is local-level near the cameras
			float n = fbm(p / 2500.0);
			float cover = smoothstep(1.0 - P.sky.z - 0.08, 1.0 - P.sky.z + 0.08, n * (0.75 + 0.5 * P.sky.z));
			float eps_sky = 1.0 - pow(1.0 - P.sky.y, 1.0 / max(sin_el, 0.03));
			// Cloud seen through the air below it; fades into the haze towards the horizon
			float cloud = eps_sky * l_ref + (1.0 - eps_sky) * 0.97 * P.sky.x;
			l = mix(l, cloud, cover * smoothstep(0.01, 0.12, sin_el));
		}
		t_surface = 0.0;
		eps = 1.0;
		dist = 1.0e7;
	} else {
		l = l_ref + twin.r;
		t_surface = t_air + twin.b;
		eps = twin.g;
		dist = length(view_pos);
		if (stage(ST_ATMOSPHERE)) {
			float h0 = P.up.w;
			float h1 = max(h0 + dot(dir, P.up.xyz) * dist, 0.0);
			float k = P.air.x * column(h0, h1, max(P.heights.x, 100.0)) + P.air.y * column(h0, h1, max(P.heights.y, 100.0));
			// Line absorption (CO2 and water lines) grows like the square root of the path
			float tau = exp(-k * dist) * exp(-P.air.z * sqrt(dist / 1000.0));
			float t_path = t_air - 0.0065 * max(0.5 * (h0 + h1), 0.0);
			l = tau * l + (1.0 - tau) * planck(t_path, P.band.x, P.band.y);
		}
	}
	imageStore(dst, id, vec4(l, t_surface, eps, dist));
}
"""

## Separable Gaussian on R (DIR replaced by the axis), sigma in Params.optics.x (blur) or 2.5 px (low-pass)
const BLUR := """
layout(set = 0, binding = 2, rgba32f) uniform restrict readonly image2D src;
layout(set = 0, binding = 3, rgba32f) uniform restrict writeonly image2D dst;

void main() {
	ivec2 id = ivec2(gl_GlobalInvocationID.xy);
	ivec2 size = ivec2(P.size.xy);
	if (id.x >= size.x || id.y >= size.y) {
		return;
	}
	float sigma = SIGMA;
	vec4 c = imageLoad(src, id);
	if (sigma < 0.25) {
		imageStore(dst, id, c);
		return;
	}
	int r = min(int(ceil(sigma * 3.0)), 12);
	float sum = 0.0;
	float w_sum = 0.0;
	for (int i = -r; i <= r; i++) {
		ivec2 q = clamp(id + DIR * i, ivec2(0), size - 1);
		float w = exp(-0.5 * float(i * i) / (sigma * sigma));
		sum += imageLoad(src, q).r * w;
		w_sum += w;
	}
	imageStore(dst, id, vec4(sum / w_sum, c.gba));
}
"""

## Radiance to counts. history: the lagged radiance (R) of the detector
const DETECTOR := """
layout(set = 0, binding = 2, rgba32f) uniform restrict readonly image2D src;
layout(set = 0, binding = 3, rgba32f) uniform restrict image2D history;
layout(set = 0, binding = 4, rgba32f) uniform restrict writeonly image2D dst;

void main() {
	ivec2 id = ivec2(gl_GlobalInvocationID.xy);
	if (id.x >= int(P.size.x) || id.y >= int(P.size.y)) {
		return;
	}
	vec4 c = imageLoad(src, id);
	float l = c.r;
	if (stage(ST_LAG)) {
		float prev = imageLoad(history, id).r;
		l = prev > 0.0 ? mix(prev, l, P.optics.y) : l;
	}
	imageStore(history, id, vec4(l, 0.0, 0.0, 0.0));
	uint seed = uint(P.timing.w);
	uint frame = uint(P.timing.z);
	uvec2 u = uvec2(id);
	float s = l;
	if (stage(ST_FIXED_PATTERN)) {
		s = s * (1.0 + P.detector.x * gauss(uvec3(u, seed ^ 0x51u))) + P.optics.w * gauss(uvec3(u, seed ^ 0xa3u));
	}
	if (stage(ST_DRIFT)) {
		// Offsets drifting since the last correction: smooth over the array, different per pixel
		float smooth_part = gauss(uvec3(u / 32u, seed ^ 0x77u ^ (uint(P.reticle.z) * 2246822519u))) * 0.6;
		s += P.detector.y * (gauss(uvec3(u, seed ^ 0x1234u ^ (uint(P.reticle.z) * 2654435761u))) * 0.8 + smooth_part);
	}
	if (stage(ST_NOISE)) {
		s += P.optics.z * gauss(uvec3(u, frame * 7919u + seed));
	}
	if (stage(ST_COLUMN_NOISE)) {
		s += P.detector.z * gauss(uvec3(u.x, frame, seed ^ 0xc01u));
	}
	// ADC
	float full = exp2(P.adc.z) - 1.0;
	float counts = (s - P.adc.x) / max(P.adc.y - P.adc.x, 1e-6) * full;
	if (stage(ST_QUANTIZATION)) {
		counts = floor(counts + 0.5);
	}
	counts = clamp(counts, 0.0, full);
	if (stage(ST_DEFECTS)) {
		float d = rand01(uvec3(u, seed ^ 0xdeadu));
		if (d < P.detector.w * 0.6) {
			counts = 0.0;                // dead
		} else if (d < P.detector.w) {
			counts = full;               // hot
		}
	}
	imageStore(dst, id, vec4(counts, c.g, c.b, c.a));
}
"""

const HISTOGRAM := """
layout(set = 0, binding = 2, rgba32f) uniform restrict readonly image2D src;

void main() {
	ivec2 id = ivec2(gl_GlobalInvocationID.xy) * 2; // every 4th pixel
	if (id.x >= int(P.size.x) || id.y >= int(P.size.y)) {
		return;
	}
	float full = exp2(P.adc.z) - 1.0;
	float lo = S.st[4];
	float hi = S.st[5] > S.st[4] ? S.st[5] : full;
	float c = imageLoad(src, id).r;
	uint bin = uint(clamp((c - lo) / (hi - lo) * float(BINS), 0.0, float(BINS - 1)));
	atomicAdd(S.hist[bin], 1u);
}
"""

## One work group of 256: plateau equalisation table, damped linear span from the percentiles
const AGC := """
layout(local_size_x = 256, local_size_y = 1, local_size_z = 1) in;
shared float part[256];

void main() {
	uint t = gl_LocalInvocationID.x;
	float total_px = ceil(P.size.x / 2.0) * ceil(P.size.y / 2.0);
	float plateau = max(P.agc.x * total_px, 1.0);
	float v[4];
	float raw[4];
	float sum = 0.0;
	for (int i = 0; i < 4; i++) {
		uint b = t * 4u + uint(i);
		raw[i] = float(S.hist[b]);
		v[i] = min(raw[i], plateau);
		sum += v[i];
	}
	part[t] = sum;
	barrier();
	// Inclusive scan over the 256 partial sums
	for (uint off = 1u; off < 256u; off <<= 1u) {
		float add = t >= off ? part[t - off] : 0.0;
		barrier();
		part[t] += add;
		barrier();
	}
	float total = max(part[255], 1.0);
	float run = t > 0u ? part[t - 1u] : 0.0;
	for (int i = 0; i < 4; i++) {
		run += v[i];
		S.lut[t * 4u + uint(i)] = run / total;
	}
	barrier();
	// Percentiles of the raw histogram (thread 0), then the histogram is cleared for the next frame
	if (t == 0u) {
		float n = 0.0;
		for (int b = 0; b < BINS; b++) {
			n += float(S.hist[b]);
		}
		float lo_at = n * 0.005;
		float hi_at = n * 0.995;
		float acc = 0.0;
		float lo = 0.0;
		float hi = float(BINS - 1);
		bool lo_found = false;
		for (int b = 0; b < BINS; b++) {
			acc += float(S.hist[b]);
			if (!lo_found && acc >= lo_at) {
				lo = float(b);
				lo_found = true;
			}
			if (acc >= hi_at) {
				hi = float(b + 1);
				break;
			}
		}
		float full = exp2(P.adc.z) - 1.0;
		float h_lo = S.st[4];
		float h_hi = S.st[5] > S.st[4] ? S.st[5] : full;
		lo = h_lo + lo / float(BINS) * (h_hi - h_lo);
		hi = h_lo + hi / float(BINS) * (h_hi - h_lo);
		hi = max(hi, lo + full * 0.0015); // the narrowest span: about 0.3 K
		float k = S.st[2] < 1.0 ? 1.0 : P.agc.z;
		S.st[0] = mix(S.st[0], lo, k);
		S.st[1] = mix(S.st[1], hi, k);
		S.st[2] += 1.0;
		// The table is of this frame's range; the next histogram spans the scene with margins (fine bins)
		S.st[6] = h_lo;
		S.st[7] = h_hi;
		float span = S.st[1] - S.st[0];
		S.st[4] = max(S.st[0] - 0.5 * span, 0.0);
		S.st[5] = min(S.st[1] + 0.5 * span, full);
	}
	barrier();
	for (int i = 0; i < 4; i++) {
		S.hist[t * 4u + uint(i)] = 0u;
	}
}
"""

const DISPLAY := """
layout(set = 0, binding = 2, rgba32f) uniform restrict readonly image2D counts_img;
layout(set = 0, binding = 3, rgba32f) uniform restrict readonly image2D low_img;
layout(set = 0, binding = 4, rgba32f) uniform restrict image2D hold_img;
layout(set = 0, binding = 5, rgba16f) uniform restrict writeonly image2D color_image;

vec3 palette(float x, int p) {
	x = clamp(x, 0.0, 1.0);
	if (p == 1) { // ironbow
		vec3 c0 = vec3(0.0, 0.0, 0.05), c1 = vec3(0.3, 0.0, 0.55), c2 = vec3(0.8, 0.1, 0.4),
				c3 = vec3(0.98, 0.5, 0.0), c4 = vec3(1.0, 0.85, 0.2), c5 = vec3(1.0, 1.0, 0.95);
		float s = x * 5.0;
		if (s < 1.0) return mix(c0, c1, s);
		if (s < 2.0) return mix(c1, c2, s - 1.0);
		if (s < 3.0) return mix(c2, c3, s - 2.0);
		if (s < 4.0) return mix(c3, c4, s - 3.0);
		return mix(c4, c5, s - 4.0);
	}
	if (p == 2) { // rainbow
		return clamp(vec3(1.5 - abs(4.0 * x - 3.0), 1.5 - abs(4.0 * x - 2.0), 1.5 - abs(4.0 * x - 1.0)), 0.0, 1.0);
	}
	if (p == 3) { // green (night vision style)
		return vec3(0.15, 1.0, 0.25) * x;
	}
	return vec3(x);
}

void main() {
	ivec2 id = ivec2(gl_GlobalInvocationID.xy);
	if (id.x >= int(P.size.x) || id.y >= int(P.size.y)) {
		return;
	}
	if (P.flags.w != 0) { // shutter closed: the last image is held
		imageStore(color_image, id, imageLoad(hold_img, id));
		return;
	}
	vec4 c = imageLoad(counts_img, id);
	float full = exp2(P.adc.z) - 1.0;
	float y;
	int view = P.flags.z;
	if (view == 1) {        // apparent surface temperature on a fixed scale
		y = c.g > 0.0 ? (c.g - P.view.x) / max(P.view.y - P.view.x, 0.1) : 0.0;
	} else if (view == 2) { // emissivity
		y = c.b;
	} else if (P.manual.x > 0.5 || !stage(ST_AGC)) {
		y = (c.r / full - P.manual.z) * P.manual.y + 0.5;
	} else {
		float lo = S.st[0];
		float hi = S.st[1];
		float lin = (c.r - lo) / max(hi - lo, 1.0);
		float t_lo = S.st[6];
		float t_hi = S.st[7] > S.st[6] ? S.st[7] : full;
		float f = clamp((c.r - t_lo) / (t_hi - t_lo) * float(BINS) - 0.5, 0.0, float(BINS - 1));
		int b0 = int(floor(f));
		int b1 = min(b0 + 1, BINS - 1);
		float he = mix(S.lut[b0], S.lut[b1], f - float(b0));
		y = mix(lin, he, P.agc.y);
		if (stage(ST_DDE)) {
			float low = imageLoad(low_img, id).r;
			y += (c.r - low) / max(hi - lo, 1.0) * P.agc.w;
		}
	}
	if (P.manual.w > 0.5 && view == 0) {
		y = 1.0 - y;
	}
	y = clamp(y, 0.0, 1.0);
	vec3 rgb = palette(y, view == 1 ? 1 : P.flags.y);
	rgb = floor(rgb * 255.0 + 0.5) / 255.0;
	if (stage(ST_SYMBOLOGY)) {
		vec2 d = abs(vec2(id) - P.size.xy * 0.5);
		float r = P.reticle.x;
		float w = P.reticle.y;
		bool cross_h = d.y < w && d.x < r && d.x > r * 0.25;
		bool cross_v = d.x < w && d.y < r && d.y > r * 0.25;
		if (cross_h || cross_v) {
			rgb = vec3(P.manual.w > 0.5 ? 0.0 : 1.0);
		}
	}
	vec4 out_c = vec4(srgb_to_linear(rgb), 1.0);
	imageStore(hold_img, id, out_c);
	imageStore(color_image, id, out_c);
}
"""
