#[compute]
#version 460
// Second part of a step: every wave length moves on by itself, at its own speed (deep water: omega^2 = g k), which makes the V of a
// ship's waves and lets them bend around things. Then what the shaders need of them: heights, sideways movement, slopes, currents.
// version 2 of (Godot compiles this file again only when the file itself changes):
#include "sea_frame.glslinc"
#include "patch.glslinc"

layout(local_size_x = 8, local_size_y = 8) in;

vec2 times_i(vec2 a) { return vec2(-a.y, a.x); }

void main() {
	int n = cells();
	ivec2 c = ivec2(gl_GlobalInvocationID.xy);
	int i = c.y * n + c.x;
	ivec2 m = (ivec2(n) - c) % n;
	vec4 a = work[i];
	vec4 b = work[m.y * n + m.x];
	b.yw = -b.yw;
	float norm = 1.0 / float(n * n);
	// two real fields came as one complex one
	vec2 height = 0.5 * (a.xy + b.xy) * norm;
	vec2 potential = -times_i(0.5 * (a.xy - b.xy)) * norm;
	vec2 pushed = 0.5 * (a.zw + b.zw) * norm;
	ivec2 f = ivec2(c.x < n / 2 ? c.x : c.x - n, c.y < n / 2 ? c.y : c.y - n);
	vec2 k = 6.28318530718 * vec2(f) / (float(n) * grid.x);
	float kk = length(k);
	vec4 one = vec4(0.0), two = vec4(0.0);
	if (kk > 0.0 && c.x != n / 2 && c.y != n / 2) {
		float dt = step.x;
		// a deep hull moves the water below more than the surface
		float kt = kk * place.w;
		height += pushed * (1.0 - exp(-kt)) / kt;
		float omega = sqrt(9.81 * kk);
		float co = cos(omega * dt), si = sin(omega * dt);
		vec2 h = height * co + potential * (kk / omega) * si;
		vec2 p = potential * co - height * (9.81 / omega) * si;
		float highest = 3.14159265 / grid.x;
		float die = 0.012 * pow(kk, 1.5) + 12.0 * pow(kk / highest, 6.0);
		h *= exp(-die * dt);
		p *= exp(-die * dt);
		vec2 dir = k / kk;
		vec2 ih = times_i(h);
		vec2 ip = times_i(p);
		one.xy = h + ip; // height + i potential
		one.zw = ih * dir.x + times_i(ih * dir.y); // movement east + i north
		two.xy = ih * k.x + times_i(ih * k.y); // slope
		two.zw = ip * k.x + times_i(ip * k.y); // current
	}
	work[2 * n * n + i] = one;
	work[3 * n * n + i] = two;
}
