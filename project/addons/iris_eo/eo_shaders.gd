@tool
class_name EOShaders
extends RefCounted
## GLSL compute shaders of the EO pipeline (EOCompositorEffect). Every pass declares the same Params (binding 0)
## and State (binding 1) buffers; the stages are bits of Params.flags.x (EOSensor.STAGES order).

const COMMON := """
#version 450

#define ST_GEOMETRY 0
#define ST_EXPOSURE 1
#define ST_HAZE 2
#define ST_TURBULENCE 3
#define ST_BLUR 4
#define ST_DOF 5
#define ST_DISTORTION 6
#define ST_VIGNETTING 7
#define ST_CHROMATIC 8
#define ST_VEIL 9
#define ST_BLOOM 10
#define ST_STARBURST 11
#define ST_GHOSTS 12
#define ST_BLOOMING 13
#define ST_SMEAR 14
#define ST_SPECTRAL 15
#define ST_BAYER 16
#define ST_NOISE 17
#define ST_FIXED_PATTERN 18
#define ST_DEFECTS 19
#define ST_AGC 20
#define ST_RESPONSE 21
#define ST_QUANTIZATION 22
#define ST_SHARPENING 23
#define ST_COMPRESSION 24
#define ST_INTERLACING 25

#define PI 3.14159265

layout(set = 0, binding = 0, std430) restrict readonly buffer Params {
	mat4 inv_projection;
	vec4 size;       // W, H, 1/W, 1/H (internal render size)
	vec4 frame;      // time (s), dt (s), internal px per sensor px, tan(half vertical fov)
	uvec4 flags;     // stage bits, seed, frame index, ghost count
	vec4 sun_view;   // xyz direction to the sun (view space), w sun angular radius (rad)
	vec4 sun_screen; // xy sun position (uv, y down), z 1 in front of the camera, w angle to the axis (rad)
	vec4 sun_light;  // rgb sun irradiance (buffer units: a white surface facing the sun), w unused
	vec4 up_view;    // xyz local vertical (view space), w camera height above the ground (m)
	vec4 haze;       // extinction (1/m), scale height (m, 0 uniform), brightness, forward scattering g
	vec4 haze_tint;  // rgb, w ambient weight
	vec4 turb;       // strength, tilt (rad per sqrt(km)), coherence angle (rad), unused
	vec4 lens;       // psf sigma (sensor px), k1, k2, fill scale
	vec4 lens2;      // vignetting, unused, chromatic aberration (sensor px at the corner), blades
	vec4 dof;        // aperture diameter (m), focal length (m), pixel pitch (m), focus distance (m, <= 0 auto)
	vec4 glare;      // veil, veil angle (rad), hood angle (rad), veil gradient
	vec4 glare2;     // bloom fraction, halo, halo radius (sensor px), starburst
	vec4 glare3;     // starburst length (sensor px), width (sensor px), blade rotation (rad), other sources
	vec4 glare4;     // bright threshold, blooming, blooming vertical, sun disk
	vec4 sensor;     // electrons per second per buffer unit, full well, read noise, dark current
	vec4 sensor2;    // prnu, dsnu, column fpn, hot pixel dark current
	vec4 sensor3;    // dead fraction, hot fraction, adc max code, smear ratio (at 1/50 s)
	vec4 spectral;   // rgb weights, w 1 = mono
	vec4 expo;       // mode (0 auto, 1 manual), manual shutter (s), manual gain (linear), target level
	vec4 expo2;      // shutter min, shutter max, gain max (linear), response time (s)
	vec4 video;      // gamma, knee point, knee slope, black level
	vec4 video2;     // sharpening, sharpening radius (sensor px), compression, output max code
	vec4 video3;     // interlace field, saturation, smallest auto-iris transmission (1 = none), exposure compensation (EV)
	vec4 video4;     // contrast (S-curve strength, 0 = none), unused, unused, unused
	vec4 ghosts[8];  // position, size (fraction of H), intensity, unused
	vec4 ghost_tints[8];
} P;

layout(set = 0, binding = 1, std430) restrict buffer State {
	float log_exposure; // log2(shutter * gain)
	float sun_vis;      // smoothed sun visibility 0..1
	float mean_level;   // metered mean video level
	float focus;        // autofocus distance (m)
	float shutter;      // s
	float gain;         // linear
	float frames;       // frames since the last reset
	float ambient;      // mean scene radiance (buffer units)
	float iris;         // auto-iris transmission (1 = the profile's f-number)
	float spare[7];
} S;

bool stage(int i) {
	return (P.flags.x & (1u << uint(i))) != 0u;
}

uint pcg(uint v) {
	uint state = v * 747796405u + 2891336453u;
	uint word = ((state >> ((state >> 28u) + 4u)) ^ state) * 277803737u;
	return (word >> 22u) ^ word;
}

float rnd(uvec3 p) {
	return float(pcg(p.x ^ pcg(p.y ^ pcg(p.z)))) * (1.0 / 4294967296.0);
}

// Two standard normal numbers (Box-Muller)
vec2 gauss2(uvec3 p) {
	float u1 = max(rnd(p), 1e-7);
	float u2 = rnd(p + uvec3(0u, 0u, 0x9e3779b9u));
	return sqrt(-2.0 * log(u1)) * vec2(cos(2.0 * PI * u2), sin(2.0 * PI * u2));
}

float luma(vec3 c) {
	return dot(c, vec3(0.2126, 0.7152, 0.0722));
}

// Radians per internal pixel at the centre of the image
float ifov() {
	return 2.0 * P.frame.w / P.size.y;
}

float sensor_px() {
	return P.frame.z; // internal px per sensor px
}

vec2 sun_px() {
	return P.sun_screen.xy * P.size.xy;
}

float sun_radius_px() {
	return P.sun_view.w / ifov();
}

// Normalised video level per buffer unit at the current exposure (1 = full scale)
float expo_norm() {
	if (!stage(ST_EXPOSURE)) {
		return 0.5;
	}
	return P.sensor.x * S.shutter * S.gain * S.iris / P.sensor.y;
}

// Distance (m) from the depth buffer (reverse Z: 0 is the sky)
float view_distance(vec2 uv, float depth) {
	if (depth <= 0.0) {
		return 1.0e7;
	}
	vec4 v = P.inv_projection * vec4(uv * 2.0 - 1.0, depth, 1.0);
	return length(v.xyz / v.w);
}

// View-space direction of the ray through uv (y down)
vec3 view_dir(vec2 uv) {
	float t = P.frame.w;
	float aspect = P.size.x / P.size.y;
	return normalize(vec3((uv.x * 2.0 - 1.0) * t * aspect, (1.0 - 2.0 * uv.y) * t, -1.0));
}

// The sun's disk at full-resolution pixel px, averaged over a footprint of radius `foot` px (buffer units)
vec3 sun_core(vec2 px, float foot) {
	if (P.sun_screen.z < 0.5 || P.glare4.w <= 0.0) {
		return vec3(0.0);
	}
	float i = ifov();
	float r_sun = sun_radius_px();
	float R = max(r_sun, max(foot, 0.75));
	float r = length(px - sun_px());
	float disk = 1.0 - smoothstep(R - 0.75, R + 0.75, r);
	// The disk's radiance: E * pi / solid angle = E / (pixel angle * R)^2 in pixel units
	return P.sun_light.rgb * P.glare4.w * disk / (i * i * R * R);
}

// Regular polygon (aperture with n blades): 1 at the flats, > 1 towards the corners
float polygon(vec2 q, float n, float rot) {
	if (n < 3.0) {
		return 1.0;
	}
	float a = atan(q.y, q.x) - rot;
	float seg = 2.0 * PI / n;
	float m = mod(a, seg) - 0.5 * seg;
	return cos(0.5 * seg) / cos(m);
}

// The sun's glare at full-resolution pixel px (buffer units): veiling glare, halo, diffraction spikes, ghosts
vec3 sun_glare(vec2 px) {
	vec3 E = P.sun_light.rgb;
	if (dot(E, E) <= 0.0) {
		return vec3(0.0);
	}
	float vis = S.sun_vis;
	float i = ifov();
	vec3 power = E * PI / (i * i); // the sun's light in "white pixels"
	vec2 c = P.size.xy * 0.5;
	vec2 sp = sun_px();
	float theta = P.sun_screen.w;
	float hood = 1.0 - smoothstep(P.glare.z * 0.75, P.glare.z, theta);
	float sp_scale = sensor_px();
	vec3 sum = vec3(0.0);
	if (stage(ST_VEIL) && P.glare.x > 0.0 && theta < 1.5) {
		float f = hood / (1.0 + (theta / P.glare.y) * (theta / P.glare.y));
		vec2 sd = P.sun_screen.z > 0.5 ? sp - c : vec2(P.sun_view.x, -P.sun_view.y);
		sd = length(sd) > 1e-6 ? normalize(sd) : vec2(0.0);
		float g = 1.0 + P.glare.w * 2.0 * dot((px - c) / P.size.y, sd);
		sum += E * P.glare.x * f * max(g, 0.0) * vis;
	}
	if (P.sun_screen.z < 0.5 || hood <= 0.0) {
		return sum;
	}
	vec2 d = px - sp;
	float r_c = length(d);
	float r = max(r_c - sun_radius_px(), 0.0); // from the disk's edge
	if (stage(ST_BLOOM) && P.glare2.y > 0.0) {
		float a = max(P.glare2.z * sp_scale, 1.0);
		sum += power * P.glare2.y * vis * hood * pow(1.0 + r * r / (a * a), -1.5) / (2.0 * PI * a * a);
	}
	if (stage(ST_STARBURST) && P.glare2.w > 0.0 && P.lens2.w >= 3.0) {
		float n = P.lens2.w;
		float axes = mod(n, 2.0) < 0.5 ? n * 0.5 : n;
		float seg = PI / axes;
		float a = mod(atan(d.y, d.x) - P.glare3.z, seg);
		a = min(a, seg - a);
		float perp = r_c * sin(a);
		float w = max(P.glare3.y * sp_scale, 0.5) * (1.0 + r / (60.0 * sp_scale));
		vec3 L = max(P.glare3.x * sp_scale, 1.0) * vec3(1.15, 1.0, 0.82); // longer in red: diffraction
		vec3 along = exp(-r / L) / (1.0 + r / (4.0 * w));
		float across = exp(-0.5 * perp * perp / (w * w));
		sum += power * P.glare2.w * vis * hood * along * across;
	}
	if (stage(ST_GHOSTS)) {
		for (uint k = 0u; k < P.flags.w; k++) {
			vec4 g = P.ghosts[k];
			float Rg = max(g.y * P.size.y, 2.0);
			vec2 gc = c + (sp - c) * g.x;
			vec2 q = px - gc;
			float rr = length(q) / Rg;
			if (rr > 1.5) {
				continue;
			}
			float edge = polygon(q, P.lens2.w, P.glare3.z + 0.3);
			vec3 rch = rr / (edge * vec3(1.03, 1.0, 0.97)); // a little chromatic
			vec3 shape = (1.0 - smoothstep(vec3(0.55), vec3(1.05), rch)) * (0.8 + 0.2 * smoothstep(vec3(0.3), vec3(0.8), rch));
			sum += power * vis * hood * g.z * P.ghost_tints[k].rgb * shape / (PI * Rg * Rg);
		}
	}
	return sum;
}

vec3 srgb_to_linear(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}
"""

## Sun visibility (occlusion test of the sun's disk on the depth buffer) and autofocus distance.
const PROBE := COMMON + """
layout(local_size_x = 64, local_size_y = 1, local_size_z = 1) in;
layout(set = 0, binding = 2) uniform sampler2D depth_tex;

shared float sky_sum[64];
shared float sky_count[64];
shared float inv_dist[64];

void main() {
	uint i = gl_LocalInvocationIndex;
	vec2 o = (vec2(float(i % 8u), float(i / 8u)) + 0.5) / 8.0 * 2.0 - 1.0;
	float inside = dot(o, o) <= 1.0 ? 1.0 : 0.0;
	float R = max(sun_radius_px() * 1.15, 2.5);
	vec2 px = sun_px() + o * R;
	float on = (P.sun_screen.z > 0.5 && px.x >= 0.0 && px.y >= 0.0 && px.x < P.size.x && px.y < P.size.y) ? inside : 0.0;
	float sky = 0.0;
	if (on > 0.0) {
		sky = textureLod(depth_tex, px * P.size.zw, 0.0).r <= 0.0 ? 1.0 : 0.0;
	}
	sky_sum[i] = sky * on;
	sky_count[i] = on;
	vec2 fu = 0.5 + o * vec2(0.03 * P.size.y * P.size.z, 0.03);
	float dz = textureLod(depth_tex, fu, 0.0).r;
	inv_dist[i] = 1.0 / min(view_distance(fu, dz), 1.0e5);
	barrier();
	if (i == 0u) {
		float s = 0.0, n = 0.0, inv = 0.0;
		for (uint k = 0u; k < 64u; k++) {
			s += sky_sum[k];
			n += sky_count[k];
			inv += inv_dist[k];
		}
		float target = n > 0.0 ? s / n : 1.0; // off screen: cannot be tested, taken as clear
		float dt = P.frame.y;
		bool first = S.frames < 1.0;
		S.sun_vis = first ? target : mix(S.sun_vis, target, 1.0 - exp(-dt / 0.08));
		float focus = 64.0 / max(inv, 1e-9);
		S.focus = first ? focus : exp(mix(log(max(S.focus, 0.1)), log(focus), 1.0 - exp(-dt / 0.25)));
	}
}
"""

## Atmosphere (haze, turbulence) and lens geometry (distortion, chromatic aberration); alpha = blur sigma (internal
## px) from the PSF, defocus and turbulence.
const OPTICS := COMMON + """
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
layout(set = 0, binding = 2) uniform sampler2D color_tex;
layout(set = 0, binding = 3) uniform sampler2D depth_tex;
layout(set = 0, binding = 4, rgba16f) uniform restrict writeonly image2D dst;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = mix(mix(hash12(i.xy + i.z * 37.0), hash12(i.xy + vec2(1, 0) + i.z * 37.0), f.x),
		mix(hash12(i.xy + vec2(0, 1) + i.z * 37.0), hash12(i.xy + vec2(1, 1) + i.z * 37.0), f.x), f.y);
	float b = mix(mix(hash12(i.xy + (i.z + 1.0) * 37.0), hash12(i.xy + vec2(1, 0) + (i.z + 1.0) * 37.0), f.x),
		mix(hash12(i.xy + vec2(0, 1) + (i.z + 1.0) * 37.0), hash12(i.xy + vec2(1, 1) + (i.z + 1.0) * 37.0), f.x), f.y);
	return mix(a, b, f.z) * 2.0 - 1.0;
}

vec3 apply_haze(vec3 c, vec3 dir, float dist, bool sky) {
	float beta = P.haze.x;
	float H = P.haze.y;
	float mu = dot(dir, P.up_view.xyz);
	float tau;
	if (H <= 0.0) {
		tau = beta * min(dist, 1.0e5);
	} else {
		float h0 = max(P.up_view.w, 0.0);
		float a = beta * exp(-h0 / H);
		float d = sky ? 1.0e6 : dist;
		float x = d * mu / H;
		tau = abs(x) < 1e-3 ? a * d * (1.0 - 0.5 * x) : a * H / mu * (1.0 - exp(-min(x, 80.0)));
		if (sky && mu < 0.0) {
			tau = beta * min(dist, 1.0e5); // below the horizon with no geometry: as far as it goes
		}
	}
	float T = exp(-clamp(tau, 0.0, 50.0));
	float g = P.haze.w;
	float cosv = dot(dir, P.sun_view.xyz);
	float hg = (1.0 - g * g) / (4.0 * PI * pow(max(1.0 + g * g - 2.0 * g * cosv, 1e-4), 1.5));
	vec3 sun = P.sun_light.rgb;
	vec3 path = P.haze.z * (sun * (0.3 * P.haze_tint.rgb + 1.0 * hg * vec3(1.0, 0.92, 0.8))
			+ P.haze_tint.rgb * S.ambient * P.haze_tint.w);
	return c * T + path * (1.0 - T);
}

void main() {
	ivec2 id = ivec2(gl_GlobalInvocationID.xy);
	ivec2 size = ivec2(P.size.xy);
	if (id.x >= size.x || id.y >= size.y) {
		return;
	}
	vec2 uv = (vec2(id) + 0.5) * P.size.zw;
	float aspect = P.size.x / P.size.y;
	vec2 pc = (uv - 0.5) * vec2(aspect, 1.0);
	vec2 src = pc;
	if (stage(ST_DISTORTION)) {
		float rn2 = dot(pc, pc) / (0.25 * (aspect * aspect + 1.0));
		src = pc * (1.0 + P.lens.y * rn2 + P.lens.z * rn2 * rn2) * P.lens.w;
	}
	vec2 suv = src / vec2(aspect, 1.0) + 0.5;
	float depth = textureLod(depth_tex, suv, 0.0).r;
	float dist = view_distance(suv, depth);
	float sigma2 = 0.0;
	if (stage(ST_TURBULENCE) && P.turb.x > 0.0) {
		float i = ifov();
		float km = min(dist, 20000.0) * 0.001;
		float amp = P.turb.x * P.turb.y * sqrt(km) / i; // px
		vec2 q = vec2(id) * i / P.turb.z;
		float t = P.frame.x;
		vec2 n = vec2(vnoise(vec3(q, t * 7.0)), vnoise(vec3(q + 17.3, t * 7.0)))
				+ 0.5 * vec2(vnoise(vec3(q * 2.3, t * 13.0 + 5.0)), vnoise(vec3(q * 2.3 + 9.1, t * 13.0 + 5.0)));
		suv += n * amp * 0.7 * P.size.zw;
		sigma2 += (0.35 * amp) * (0.35 * amp);
	}
	vec3 c;
	if (stage(ST_CHROMATIC) && P.spectral.w < 0.5 && P.lens2.z != 0.0) {
		float half_diag = 0.5 * length(P.size.xy);
		float s = P.lens2.z * sensor_px() / half_diag;
		c.r = textureLod(color_tex, 0.5 + (suv - 0.5) * (1.0 + s), 0.0).r;
		c.g = textureLod(color_tex, suv, 0.0).g;
		c.b = textureLod(color_tex, 0.5 + (suv - 0.5) * (1.0 - s), 0.0).b;
	} else {
		c = textureLod(color_tex, suv, 0.0).rgb;
	}
	c = max(c, vec3(0.0));
	if (any(isnan(c)) || any(isinf(c))) {
		c = vec3(0.0);
	}
	if (stage(ST_HAZE) && P.haze.x > 0.0) {
		c = apply_haze(c, view_dir(suv), dist, depth <= 0.0);
	}
	if (stage(ST_DOF) && P.dof.x > 0.0) {
		float s = P.dof.w > 0.0 ? P.dof.w : S.focus;
		float f = P.dof.y;
		s = max(s, f * 1.01);
		float d = min(dist, 1.0e7);
		float coc = P.dof.x * f * abs(d - s) / (d * (s - f)); // m on the sensor
		float coc_px = min(coc / P.dof.z * sensor_px(), 40.0);
		sigma2 += (0.4 * coc_px) * (0.4 * coc_px);
	}
	if (stage(ST_BLUR)) {
		float ps = P.lens.x * sensor_px();
		sigma2 += ps * ps;
	}
	imageStore(dst, id, vec4(c, sqrt(sigma2)));
}
"""

## Separable Gaussian blur with a per-pixel sigma (alpha). DIR is replaced by ivec2(1, 0) or ivec2(0, 1).
const BLUR := COMMON + """
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
layout(set = 0, binding = 2, rgba16f) uniform restrict readonly image2D src;
layout(set = 0, binding = 3, rgba16f) uniform restrict writeonly image2D dst;

void main() {
	ivec2 id = ivec2(gl_GlobalInvocationID.xy);
	ivec2 size = ivec2(P.size.xy);
	if (id.x >= size.x || id.y >= size.y) {
		return;
	}
	vec4 center = imageLoad(src, id);
	float sigma = center.a;
	if (sigma < 0.3) {
		imageStore(dst, id, center);
		return;
	}
	int rad = min(int(ceil(2.5 * sigma)), 32);
	float k = -0.5 / (sigma * sigma);
	vec3 acc = vec3(0.0);
	float wsum = 0.0;
	for (int i = -rad; i <= rad; i++) {
		ivec2 p = clamp(id + DIR * i, ivec2(0), size - 1);
		vec4 s = imageLoad(src, p);
		// Gather with the neighbour's own blur too, so sharp pixels do not pull in a blurred neighbour
		float w = exp(float(i * i) * k) * smoothstep(0.0, 1.0, s.a + 0.5);
		acc += s.rgb * w;
		wsum += w;
	}
	imageStore(dst, id, vec4(acc / max(wsum, 1e-6), sigma));
}
"""

## 2x downsample (4 bilinear taps: a 4x4 tent) into the next bloom level.
const DOWN := COMMON + """
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
layout(set = 0, binding = 2) uniform sampler2D src;
layout(set = 0, binding = 3, rgba16f) uniform restrict writeonly image2D dst;

void main() {
	ivec2 id = ivec2(gl_GlobalInvocationID.xy);
	ivec2 size = imageSize(dst);
	if (id.x >= size.x || id.y >= size.y) {
		return;
	}
	vec2 texel = 1.0 / vec2(textureSize(src, 0));
	vec2 uv = (vec2(id) + 0.5) / vec2(size);
	vec3 c = textureLod(src, uv + texel * vec2(-1.0, -1.0), 0.0).rgb
		+ textureLod(src, uv + texel * vec2(1.0, -1.0), 0.0).rgb
		+ textureLod(src, uv + texel * vec2(-1.0, 1.0), 0.0).rgb
		+ textureLod(src, uv + texel * vec2(1.0, 1.0), 0.0).rgb;
	c *= 0.25;
	if (any(isnan(c)) || any(isinf(c))) {
		c = vec3(0.0);
	}
	imageStore(dst, id, vec4(min(c, vec3(60000.0)), 1.0));
}
"""

## Upsample and blend into the level above (in place): the bloom levels become one wide, normalised kernel.
const UP := COMMON + """
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
layout(set = 0, binding = 2) uniform sampler2D src;
layout(set = 0, binding = 3, rgba16f) uniform restrict image2D dst;

void main() {
	ivec2 id = ivec2(gl_GlobalInvocationID.xy);
	ivec2 size = imageSize(dst);
	if (id.x >= size.x || id.y >= size.y) {
		return;
	}
	vec2 texel = 1.0 / vec2(textureSize(src, 0));
	vec2 uv = (vec2(id) + 0.5) / vec2(size);
	vec3 u = textureLod(src, uv, 0.0).rgb * 0.4
		+ (textureLod(src, uv + vec2(texel.x, 0.0) * 0.75, 0.0).rgb + textureLod(src, uv - vec2(texel.x, 0.0) * 0.75, 0.0).rgb
		+ textureLod(src, uv + vec2(0.0, texel.y) * 0.75, 0.0).rgb + textureLod(src, uv - vec2(0.0, texel.y) * 0.75, 0.0).rgb) * 0.15;
	vec3 v = imageLoad(dst, id).rgb;
	imageStore(dst, id, vec4(mix(v, u, 0.6), 1.0));
}
"""

## Quarter resolution: diffraction spikes and ghosts of other bright areas (rgb), charge above full well (alpha,
## for blooming).
const FLARE := COMMON + """
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
layout(set = 0, binding = 2) uniform sampler2D bright_tex; // quarter resolution
layout(set = 0, binding = 3) uniform sampler2D soft_tex;   // 1/32 resolution
layout(set = 0, binding = 4, rgba16f) uniform restrict writeonly image2D dst;

// Excess over the flare threshold (buffer units), with the sun's own area left out (it has its own glare)
vec3 bright(vec3 c, vec2 px_full, float en) {
	float sun_r = sun_radius_px() + 12.0 * sensor_px();
	if (P.sun_screen.z > 0.5 && length(px_full - sun_px()) < sun_r) {
		return vec3(0.0);
	}
	float l = luma(c);
	float ex = max(l * en - P.glare4.x, 0.0);
	return l > 0.0 ? c * (ex / (l * en)) : vec3(0.0);
}

// Charge above full well at a point (in full wells)
float excess_at(vec2 uv, vec2 px, float en, vec2 scale) {
	vec3 total = textureLod(bright_tex, uv, 0.0).rgb + sun_core(px, 0.5 * scale.x) * S.sun_vis;
	return max(luma(total) * en - 1.0, 0.0);
}

void main() {
	ivec2 id = ivec2(gl_GlobalInvocationID.xy);
	ivec2 size = imageSize(dst);
	if (id.x >= size.x || id.y >= size.y) {
		return;
	}
	vec2 uv = (vec2(id) + 0.5) / vec2(size);
	vec2 scale = P.size.xy / vec2(size);
	vec2 px = uv * P.size.xy;
	float en = expo_norm();
	vec3 sum = vec3(0.0);
	float other = P.glare3.w;
	float area = scale.x * scale.y;
	if (other > 0.0 && stage(ST_STARBURST) && P.glare2.w > 0.0 && P.lens2.w >= 3.0) {
		float n = P.lens2.w;
		float axes = mod(n, 2.0) < 0.5 ? n * 0.5 : n;
		float L = max(P.glare3.x * sensor_px(), 4.0);
		float step_px = max(L / 16.0, scale.x);
		for (float a = 0.0; a < axes; a += 1.0) {
			float ang = P.glare3.z + a * PI / axes;
			vec2 dir = vec2(cos(ang), sin(ang));
			for (int j = 1; j <= 12; j++) {
				float r = float(j) * step_px;
				vec2 o = dir * r / P.size.xy;
				vec3 b = bright(textureLod(bright_tex, uv + o, 0.0).rgb, px + dir * r, en)
					+ bright(textureLod(bright_tex, uv - o, 0.0).rgb, px - dir * r, en);
				float w = max(P.glare3.y * sensor_px(), 0.5);
				sum += b * area * exp(-r / L) / (1.0 + r / (4.0 * w)) * step_px / scale.x;
			}
		}
		sum *= P.glare2.w * other;
	}
	if (other > 0.0 && stage(ST_GHOSTS)) {
		vec2 c = vec2(0.5);
		vec2 soft_texel = P.size.xy / vec2(textureSize(soft_tex, 0));
		float soft_area = soft_texel.x * soft_texel.y;
		for (uint k = 0u; k < P.flags.w; k++) {
			vec4 g = P.ghosts[k];
			if (abs(g.x) < 0.05) {
				continue;
			}
			vec2 suv = c + (uv - c) / g.x;
			if (any(lessThan(suv, vec2(0.0))) || any(greaterThan(suv, vec2(1.0)))) {
				continue;
			}
			float Rg = max(g.y * P.size.y, 2.0);
			vec3 b = bright(textureLod(soft_tex, suv, 0.0).rgb, suv * P.size.xy, en);
			sum += b * soft_area * g.z * P.ghost_tints[k].rgb / (PI * Rg * Rg) * other;
		}
	}
	// Blooming: charge above full well (in full wells) spills into the neighbours, along the columns (CCD) or in
	// every direction, until it is used up: a saturated area grows by a length that rises with its excess.
	float spill = 0.0;
	if (stage(ST_BLOOMING) && P.glare4.y > 0.0) {
		spill = excess_at(uv, px, en, scale);
		float reach = 0.02 / P.glare4.y; // full wells lost per sensor px
		float horizontal = max(1.0 - P.glare4.z, 0.0);
		for (int k = 1; k <= 24; k++) {
			float d = float(k) * scale.y; // full-resolution px
			float drop = d / sensor_px() * reach;
			vec2 ov = vec2(0.0, d * P.size.w);
			spill = max(spill, max(excess_at(uv + ov, px + vec2(0.0, d), en, scale), excess_at(uv - ov, px - vec2(0.0, d), en, scale)) - drop);
			if (horizontal > 0.0 && k <= 8) {
				vec2 oh = vec2(d * P.size.z, 0.0);
				float dh = drop / (horizontal * 0.5);
				spill = max(spill, max(excess_at(uv + oh, px + vec2(d, 0.0), en, scale), excess_at(uv - oh, px - vec2(d, 0.0), en, scale)) - dh);
			}
		}
	}
	imageStore(dst, id, vec4(sum, clamp(spill, 0.0, 60000.0)));
}
"""

## One thread per quarter-resolution column: the light falling on the column, for CCD smear.
const COLUMNS := COMMON + """
layout(local_size_x = 64, local_size_y = 1, local_size_z = 1) in;
layout(set = 0, binding = 2) uniform sampler2D bright_tex;
layout(set = 0, binding = 3, std430) restrict writeonly buffer Columns {
	float col[];
} C;

void main() {
	int x = int(gl_GlobalInvocationID.x);
	ivec2 size = textureSize(bright_tex, 0);
	if (x >= size.x) {
		return;
	}
	vec2 scale = P.size.xy / vec2(size);
	float sum = 0.0;
	for (int y = 0; y < size.y; y++) {
		vec2 uv = (vec2(x, y) + 0.5) / vec2(size);
		vec3 c = texelFetch(bright_tex, ivec2(x, y), 0).rgb + sun_core(uv * P.size.xy, 0.5 * scale.x) * S.sun_vis;
		sum += luma(c);
	}
	// Mean over the column (buffer units)
	C.col[x] = sum / float(size.y);
}
"""

## One workgroup: meters the image (with the sun's glare) and runs the AGC: exposure time first, then gain.
const METER := COMMON + """
layout(local_size_x = 256, local_size_y = 1, local_size_z = 1) in;
layout(set = 0, binding = 2) uniform sampler2D meter_tex; // 1/16 resolution

shared float level_sum[256];
shared float weight_sum[256];
shared float radiance_sum[256];

void main() {
	uint i = gl_LocalInvocationIndex;
	ivec2 size = textureSize(meter_tex, 0);
	vec2 scale = P.size.xy / vec2(size);
	float en = expo_norm();
	float ls = 0.0, ws = 0.0, rs = 0.0;
	int n = size.x * size.y;
	for (int k = int(i); k < n; k += 256) {
		ivec2 p = ivec2(k % size.x, k / size.x);
		vec2 uv = (vec2(p) + 0.5) / vec2(size);
		vec2 px = uv * P.size.xy;
		vec3 c = texelFetch(meter_tex, p, 0).rgb;
		rs += luma(c);
		c += sun_glare(px) + sun_core(px, 0.5 * scale.x) * S.sun_vis;
		vec2 q = (uv - 0.5) * vec2(P.size.x / P.size.y, 1.0);
		float w = 1.0 + 1.5 * exp(-dot(q, q) / 0.06); // centre-weighted
		ls += min(luma(c) * en, 1.0) * w;
		ws += w;
	}
	level_sum[i] = ls;
	weight_sum[i] = ws;
	radiance_sum[i] = rs;
	barrier();
	if (i != 0u) {
		return;
	}
	float L = 0.0, W = 0.0, R = 0.0;
	for (uint k = 0u; k < 256u; k++) {
		L += level_sum[k];
		W += weight_sum[k];
		R += radiance_sum[k];
	}
	float mean = L / max(W, 1e-6);
	float dt = P.frame.y;
	bool first = S.frames < 1.0;
	S.mean_level = mean;
	S.ambient = first ? R / float(max(n, 1)) : mix(S.ambient, R / float(max(n, 1)), 1.0 - exp(-dt / 0.5));
	float t_min = P.expo2.x, t_max = P.expo2.y, g_max = P.expo2.z;
	float iris_min = clamp(P.video3.z, 1e-4, 1.0);
	if (P.expo.x > 0.5) {
		S.shutter = clamp(P.expo.y, t_min, max(t_max, P.expo.y));
		S.gain = clamp(P.expo.z, 1.0, g_max);
		S.iris = 1.0;
		S.log_exposure = log2(S.shutter * S.gain);
	} else {
		if (stage(ST_AGC) && stage(ST_EXPOSURE)) {
			float target = P.expo.w * exp2(P.video3.w);
			float err = clamp(log2(clamp(target, 0.01, 0.95) / max(mean, 1e-5)), -6.0, 6.0);
			float k = S.frames < 12.0 ? 0.85 : 1.0 - exp(-dt / max(P.expo2.w, 0.01));
			S.log_exposure += err * k;
		}
		// Exposure = shutter x gain x iris: the shutter first, then the gain above it, the auto iris below it
		S.log_exposure = clamp(S.log_exposure, log2(t_min * iris_min), log2(t_max * g_max));
		float X = exp2(S.log_exposure);
		S.shutter = clamp(X, t_min, t_max);
		S.gain = clamp(X / S.shutter, 1.0, g_max);
		S.iris = clamp(X / t_min, iris_min, 1.0);
	}
	S.frames += 1.0;
}
"""

## The sensor: optical image + glare -> vignetting -> spectral response / Bayer mosaic -> electrons -> fixed
## pattern, defects, blooming, smear, noise -> full well -> gain -> ADC. Writes the raw normalised signal.
const SENSOR := COMMON + """
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
layout(set = 0, binding = 2, rgba16f) uniform restrict readonly image2D src;
layout(set = 0, binding = 3) uniform sampler2D bloom_tex;
layout(set = 0, binding = 4) uniform sampler2D flare_tex;
layout(set = 0, binding = 5) uniform sampler2D depth_tex;
layout(set = 0, binding = 6, std430) restrict readonly buffer Columns {
	float col[];
} C;
layout(set = 0, binding = 7, rgba16f) uniform restrict writeonly image2D dst;

void main() {
	ivec2 id = ivec2(gl_GlobalInvocationID.xy);
	ivec2 size = ivec2(P.size.xy);
	if (id.x >= size.x || id.y >= size.y) {
		return;
	}
	vec2 uv = (vec2(id) + 0.5) * P.size.zw;
	vec2 px = vec2(id) + 0.5;
	vec3 c = imageLoad(src, id).rgb;
	if (stage(ST_BLOOM) && P.glare2.x > 0.0) {
		c = mix(c, textureLod(bloom_tex, uv, 0.0).rgb, P.glare2.x);
	}
	// The sun: its glare, and its disk where the sky shows
	c += sun_glare(px);
	if (textureLod(depth_tex, uv, 0.0).r <= 0.0) {
		c += sun_core(px, 0.0);
	}
	vec4 flare = textureLod(flare_tex, uv, 0.0);
	c += flare.rgb;
	if (stage(ST_VIGNETTING) && P.lens2.x > 0.0) {
		vec2 q = (uv - 0.5) * vec2(P.size.x / P.size.y, 1.0);
		float r2 = dot(q, q) / (0.25 * (P.size.x * P.size.x * P.size.w * P.size.w + 1.0));
		float cos4 = 1.0 / ((1.0 + 0.6 * r2) * (1.0 + 0.6 * r2)); // cos^4 law, normalised below
		float corner = 1.0 / (1.6 * 1.6);
		c *= mix(1.0, 1.0 - P.lens2.x, (1.0 - cos4) / (1.0 - corner));
	}
	bool mono = P.spectral.w > 0.5;
	if (mono) {
		c = vec3(stage(ST_SPECTRAL) ? dot(c, P.spectral.rgb) : luma(c));
	}
	bool bayer = stage(ST_BAYER) && !mono;
	int ch = 0;
	if (bayer) {
		ch = (id.x & 1) + (id.y & 1); // RGGB: 0 R, 1 G, 2 B
	}
	float FW = P.sensor.y;
	bool physical = stage(ST_EXPOSURE);
	float t = physical ? S.shutter : 1.0 / 60.0;
	float gain = physical ? S.gain : 1.0;
	float K = physical ? P.sensor.x * t * S.iris : FW * 0.5; // electrons per buffer unit in this exposure
	vec3 e = c * K;
	uint seed = P.flags.y;
	uvec3 sp = uvec3(uvec2(id), seed);
	float dark = P.sensor.w * t;
	float dark_mean = dark;
	if (stage(ST_FIXED_PATTERN)) {
		vec2 g = gauss2(sp + uvec3(0u, 0u, 0x51ed270bu));
		e *= max(1.0 + P.sensor2.x * g.x, 0.0);
		dark += P.sensor2.y * g.y + P.sensor2.z * gauss2(uvec3(uint(id.x), 0x7c0bu, seed)).x;
	}
	if (stage(ST_DEFECTS)) {
		float r = rnd(sp + uvec3(0u, 0u, 0xdefec7u));
		if (r < P.sensor3.x) {
			e = vec3(0.0); // dead
		} else if (r < P.sensor3.x + P.sensor3.y) {
			dark += P.sensor2.w * t * (0.3 + rnd(sp + uvec3(0u, 0u, 0x407u)));  // hot
		}
	}
	if (stage(ST_BLOOMING) && P.glare4.y > 0.0) {
		// Charge spilled from saturated neighbours (FLARE pass)
		e += vec3(flare.a * FW * min(P.glare4.y, 1.0));
	}
	if (stage(ST_SMEAR) && P.sensor3.w > 0.0) {
		int cols = textureSize(flare_tex, 0).x;
		int cx = clamp(int(uv.x * float(cols)), 0, cols - 1);
		// Light leaking into the vertical registers while the frame is read out (one field, 1/50 s), whatever
		// the exposure time: a short shutter makes it stronger relative to the image
		e += vec3(C.col[cx] * (physical ? P.sensor.x * S.iris : K * 60.0) * P.sensor3.w * 0.02);
	}
	if (stage(ST_NOISE)) {
		uvec3 np = uvec3(uvec2(id), P.flags.z * 2654435761u + seed);
		vec2 g1 = gauss2(np);
		vec2 g2 = gauss2(np + uvec3(0u, 0u, 0x68e31da4u));
		vec3 n = vec3(g1, g2.x);
		e = max(e + sqrt(max(e, vec3(0.0))) * n, vec3(0.0)); // shot noise
		dark = max(dark + sqrt(max(dark, 0.0)) * g2.y, 0.0);
		e += P.sensor.z * vec3(gauss2(np + uvec3(0u, 0u, 0x1b873593u)), g1.y * 0.7 + g2.y * 0.3); // read noise
	}
	vec3 total = min(e + dark, vec3(FW));     // full well
	vec3 n = (total - dark_mean) * gain / FW; // black clamp, amplifier
	n = clamp(n, vec3(0.0), vec3(1.0));
	if (stage(ST_QUANTIZATION)) {
		n = floor(n * P.sensor3.z + 0.5) / P.sensor3.z; // ADC
	}
	if (bayer) {
		float v = ch == 0 ? n.r : (ch == 1 ? n.g : n.b);
		n = vec3(v);
	}
	imageStore(dst, id, vec4(n, 1.0));
}
"""

## Image signal processor: demosaic (Malvar-He-Cutler), saturation, knee and gamma, pedestal.
const ISP := COMMON + """
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
layout(set = 0, binding = 2, rgba16f) uniform restrict readonly image2D src;
layout(set = 0, binding = 3, rgba16f) uniform restrict writeonly image2D dst;

float raw(ivec2 p, ivec2 size) {
	return imageLoad(src, clamp(p, ivec2(0), size - 1)).r;
}

void main() {
	ivec2 id = ivec2(gl_GlobalInvocationID.xy);
	ivec2 size = ivec2(P.size.xy);
	if (id.x >= size.x || id.y >= size.y) {
		return;
	}
	vec3 c;
	bool mono = P.spectral.w > 0.5;
	if (stage(ST_BAYER) && !mono) {
		// Malvar-He-Cutler: bilinear interpolation corrected by the local gradient of the site's own colour
		// (5x5), as camera ISPs do; few zipper and false-colour artifacts left, at edges and fine detail
		float m = raw(id, size);
		float h1 = raw(id + ivec2(1, 0), size) + raw(id - ivec2(1, 0), size);
		float v1 = raw(id + ivec2(0, 1), size) + raw(id - ivec2(0, 1), size);
		float h2 = raw(id + ivec2(2, 0), size) + raw(id - ivec2(2, 0), size);
		float v2 = raw(id + ivec2(0, 2), size) + raw(id - ivec2(0, 2), size);
		float d = raw(id + ivec2(1, 1), size) + raw(id - ivec2(1, 1), size) + raw(id + ivec2(1, -1), size) + raw(id + ivec2(-1, 1), size);
		float g_at_rb = (4.0 * m + 2.0 * (h1 + v1) - (h2 + v2)) * 0.125;
		float rb_at_br = (6.0 * m + 2.0 * d - 1.5 * (h2 + v2)) * 0.125;
		float along_row = (5.0 * m + 4.0 * h1 - d - h2 + 0.5 * v2) * 0.125;
		float along_col = (5.0 * m + 4.0 * v1 - d - v2 + 0.5 * h2) * 0.125;
		bool xo = (id.x & 1) == 1;
		bool yo = (id.y & 1) == 1;
		if (!xo && !yo) {
			c = vec3(m, g_at_rb, rb_at_br);         // R site
		} else if (xo && yo) {
			c = vec3(rb_at_br, g_at_rb, m);         // B site
		} else if (xo && !yo) {
			c = vec3(along_row, m, along_col);      // G on a red row: red left and right, blue above and below
		} else {
			c = vec3(along_col, m, along_row);      // G on a blue row
		}
		c = max(c, vec3(0.0));
	} else {
		c = imageLoad(src, id).rgb;
	}
	if (!mono && P.video3.y != 1.0) {
		c = max(mix(vec3(luma(c)), c, P.video3.y), vec3(0.0));
	}
	if (stage(ST_RESPONSE)) {
		float kp = P.video.y;
		vec3 over = max(c - kp, vec3(0.0));
		c = min(c, vec3(kp)) + over * P.video.z;
		c /= kp + (1.0 - kp) * P.video.z; // full scale stays full scale
		c = pow(max(c, vec3(0.0)), vec3(P.video.x));
		if (P.video4.x > 0.0) {
			// S-curve about mid-grey: deeper shadows, brighter highlights, black and white stay put
			vec3 a = pow(clamp(c, vec3(0.0), vec3(1.0)), vec3(1.0 + P.video4.x));
			vec3 b = pow(clamp(1.0 - c, vec3(0.0), vec3(1.0)), vec3(1.0 + P.video4.x));
			c = a / max(a + b, vec3(1e-6));
		}
		c = P.video.w + (1.0 - P.video.w) * c;
	}
	imageStore(dst, id, vec4(clamp(c, vec3(0.0), vec3(1.0)), 1.0));
}
"""

## Video: sharpening (with halos), block compression and 4:2:0 chroma, interlacing, output quantisation. Writes
## the final image into the scene's colour buffer (linear: the camera's tonemap is linear and the screen applies
## the sRGB curve, so the video levels reach the screen as they are).
const VIDEO := COMMON + """
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
layout(set = 0, binding = 2, rgba16f) uniform restrict readonly image2D src;
layout(set = 0, binding = 3, rgba16f) uniform restrict image2D history;
layout(set = 0, binding = 4, rgba16f) uniform restrict writeonly image2D color_image;

shared vec3 block[64];

vec3 load_c(ivec2 p, ivec2 size) {
	return imageLoad(src, clamp(p, ivec2(0), size - 1)).rgb;
}

vec3 to_ycc(vec3 c) {
	float y = luma(c);
	return vec3(y, (c.b - y) / 1.8556, (c.r - y) / 1.5748);
}

vec3 to_rgb(vec3 v) {
	float r = v.x + 1.5748 * v.z;
	float b = v.x + 1.8556 * v.y;
	float g = (v.x - 0.2126 * r - 0.0722 * b) / 0.7152;
	return vec3(r, g, b);
}

void main() {
	ivec2 id = ivec2(gl_GlobalInvocationID.xy);
	ivec2 size = ivec2(P.size.xy);
	bool inside = id.x < size.x && id.y < size.y;
	ivec2 p = min(id, size - 1);
	vec3 c = load_c(p, size);
	if (stage(ST_SHARPENING) && P.video2.x > 0.0) {
		int r = max(int(round(P.video2.y * sensor_px())), 1);
		vec3 b = (load_c(p + ivec2(r, 0), size) + load_c(p - ivec2(r, 0), size) + load_c(p + ivec2(0, r), size) + load_c(p - ivec2(0, r), size)) * 0.15
			+ (load_c(p + ivec2(r, r), size) + load_c(p - ivec2(r, r), size) + load_c(p + ivec2(r, -r), size) + load_c(p + ivec2(-r, r), size)) * 0.1;
		c = c + P.video2.x * (c - b);
	}
	if (stage(ST_COMPRESSION) && P.video2.z > 0.0) {
		uint li = gl_LocalInvocationIndex;
		vec3 ycc = to_ycc(clamp(c, vec3(0.0), vec3(1.0)));
		block[li] = ycc;
		barrier();
		// Low-pass of the block: mean and gradient (DC and the first AC terms)
		float mean = 0.0, gx = 0.0, gy = 0.0;
		for (uint k = 0u; k < 64u; k++) {
			float yk = block[k].x;
			float fx = float(k % 8u) - 3.5;
			float fy = float(k / 8u) - 3.5;
			mean += yk;
			gx += yk * fx;
			gy += yk * fy;
		}
		mean /= 64.0;
		gx /= 336.0; // sum of fx^2 over the block
		gy /= 336.0;
		vec2 f = vec2(gl_LocalInvocationID.xy) - 3.5;
		float low = mean + gx * f.x + gy * f.y;
		float detail = ycc.x - low;
		float q = P.video2.z * 0.07;
		ycc.x = low + sign(detail) * max(abs(detail) - q, 0.0) * (1.0 - 0.35 * P.video2.z);
		// 4:2:0: chroma averaged over 2x2
		uint lx = gl_LocalInvocationID.x & ~1u;
		uint ly = gl_LocalInvocationID.y & ~1u;
		vec2 chroma = (block[ly * 8u + lx].yz + block[ly * 8u + lx + 1u].yz + block[(ly + 1u) * 8u + lx].yz + block[(ly + 1u) * 8u + lx + 1u].yz) * 0.25;
		ycc.yz = mix(ycc.yz, chroma, min(P.video2.z * 3.0, 1.0));
		c = to_rgb(ycc);
	}
	c = clamp(c, vec3(0.0), vec3(1.0));
	if (stage(ST_QUANTIZATION)) {
		c = floor(c * P.video2.w + 0.5) / P.video2.w;
	}
	if (!inside) {
		return;
	}
	if (stage(ST_INTERLACING)) {
		vec3 previous = imageLoad(history, id).rgb;
		imageStore(history, id, vec4(c, 1.0));
		if (uint(id.y & 1) == uint(P.video3.x)) {
			c = previous; // this field was scanned one field earlier
		}
	}
	imageStore(color_image, id, vec4(srgb_to_linear(c), 1.0));
}
"""
