#[compute]
#version 460
// Last part of a step: the new state, the foam (where waves break, where the hull cuts, drags and churns the water), and the
// pictures that the sea's shaders draw.
#define USES_STATE
#define DRAWS
#include "sea_frame.glslinc"
#include "patch.glslinc"

layout(local_size_x = 8, local_size_y = 8) in;

int cell(ivec2 c) {
	int n = cells();
	c = clamp(c, ivec2(0), ivec2(n - 1));
	return c.y * n + c.x;
}

vec2 old_foam(vec2 at) { // cells
	ivec2 c = ivec2(floor(at));
	vec2 f = at - vec2(c);
	int base = cells() * cells();
	return mix(mix(work[base + cell(c)].xy, work[base + cell(c + ivec2(1, 0))].xy, f.x),
			mix(work[base + cell(c + ivec2(0, 1))].xy, work[base + cell(c + ivec2(1, 1))].xy, f.x), f.y);
}

void main() {
	int n = cells();
	ivec2 c = ivec2(gl_GlobalInvocationID.xy);
	int i = c.y * n + c.x;
	int size = n * n;
	int read = int(layers.z);
	vec4 a = work[2 * size + i];
	vec4 b = work[3 * size + i];
	float dt = step.x;
	float dx = grid.x;
	vec2 hull = hulls[half_at(1 - read) + i];

	// no wave stands higher than the ship can make it, however blunt the bow
	float most = speeds.w;
	float height = most * tanh(a.x / most);
	float squeeze = 1.0 / (1.0 + a.x * a.x / (most * most));
	vec2 move = a.zw * squeeze;
	vec2 slope = b.xy * squeeze;
	vec2 current = b.zw;

	vec2 ex = (work[2 * size + cell(c + ivec2(1, 0))].zw - work[2 * size + cell(c - ivec2(1, 0))].zw) / (2.0 * dx);
	vec2 ey = (work[2 * size + cell(c + ivec2(0, 1))].zw - work[2 * size + cell(c - ivec2(0, 1))].zw) / (2.0 * dx);
	float crowded = (1.0 + ex.x) * (1.0 + ey.y) - ex.y * ey.x; // below 1: the water piles up; below 0: it falls over

	vec2 foam = old_foam(vec2(c) - current * dt / dx);
	float from = foam.x;
	foam.x *= exp(-dt / 2.2);
	foam.y = max(foam.y * exp(-dt / 28.0), 0.0) + (from - foam.x) * 0.55;
	float breaking = smoothstep(0.62, 0.25, crowded) + smoothstep(0.42, 0.75, length(slope));
	foam.x += breaking * dt * 5.0 * smoothstep(0.03, 0.25, abs(a.x) / max(most, 0.05) + 0.1 * most);
	// along the hull the water is dragged and torn; what lay under it comes out astern as churned water
	float drag = hull.y * smoothstep(1.0, 9.0, speeds.x);
	foam.x = mix(foam.x, max(foam.x, 0.75 * drag), hull.y);
	foam.y = mix(foam.y, max(foam.y, drag), hull.y);
	foam = clamp(foam, vec2(0.0), vec2(1.3));

	state[half_at(1 - read) + i] = vec4(a.xy, foam);
	vec2 en = abs((vec2(c) + 0.5) / float(n) - 0.5) * 2.0;
	float inside = 1.0 - smoothstep(0.84, 0.99, max(en.x, en.y));
	ivec3 at = ivec3(c, int(layers.x));
	imageStore(out_displacement, at, vec4(move.x, height, move.y, foam.x) * inside);
	imageStore(out_slope, at, vec4(slope, foam.y, 0.0) * inside);
}
