#[compute]
#version 460
// Last part of a step: the new state, the foam (where waves break, where the hull cuts, drags and churns the water), and the
// pictures that the sea's shaders draw.
#define USES_STATE
#define DRAWS
// version 2 of (Godot compiles this file again only when the file itself changes):
#include "sea_frame.glslinc"
#include "patch.glslinc"

layout(local_size_x = 8, local_size_y = 8) in;

int cell(ivec2 c) {
	int n = cells();
	c = clamp(c, ivec2(0), ivec2(n - 1));
	return c.y * n + c.x;
}

// The foam of the last step (in its half of the state; the patch has moved since).
vec2 old_foam(vec2 at) { // cells
	ivec2 c = ivec2(floor(at));
	vec2 f = at - vec2(c);
	int base = half_at(int(layers.z));
	c += ivec2(grid.zw);
	return mix(mix(state[base + cell(c)].zw, state[base + cell(c + ivec2(1, 0))].zw, f.x),
			mix(state[base + cell(c + ivec2(0, 1))].zw, state[base + cell(c + ivec2(1, 1))].zw, f.x), f.y);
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
	// it has to be a loose net by the time that the patch's edge passes over it: only the trail (WakeField) goes on from there
	float stays = min(28.0, 0.28 * float(n) * dx / max(speeds.x, 0.1));
	foam.y = max(foam.y * exp(-dt / stays), 0.0) + (from - foam.x) * 0.55;
	float breaking = smoothstep(0.52, 0.08, crowded) + 0.7 * smoothstep(0.55, 1.0, length(slope));
	foam.x += breaking * dt * 1.8 * smoothstep(0.03, 0.25, abs(a.x) / max(most, 0.05) + 0.1 * most);
	// Under the hull the picture shows the water beside it: its edge would be a step. And what the hull does just beside itself: how
	// fast it cuts into the water (its bow, or a side that falls into a wave) and how much of it touches.
	float beside = 0.0, cuts = 0.0, touches = 0.0;
	vec4 outer = vec4(0.0);
	vec2 outer_slope = vec2(0.0);
	int before = half_at(read), after = half_at(1 - read);
	for (int y = -3; y <= 3; y++) {
		for (int x = -3; x <= 3; x++) {
			ivec2 o = c + ivec2(x, y);
			int j = cell(o);
			vec2 there = hulls[after + j];
			float near = exp(-0.35 * float(x * x + y * y));
			touches = max(touches, there.y * near);
			cuts = max(cuts, (there.x - hulls[before + cell(o + ivec2(grid.zw))].x) / dt * near);
			float free = pow(1.0 - there.y, 4.0) * near + 1e-6;
			outer += work[2 * size + j] * free;
			outer_slope += work[3 * size + j].xy * free;
			beside += free;
		}
	}
	height = mix(height, most * tanh(outer.x / beside / most), hull.y);
	move = mix(move, outer.zw / beside, hull.y);
	slope = mix(slope, outer_slope / beside, hull.y);
	float fast = smoothstep(1.0, 8.0, speeds.x);
	float cut = step.w > 0.5 ? 0.0 : max(cuts, 0.0) / max(0.35 * place.w + 0.4, 0.1); // hulls a second
	foam.x += dt * (5.0 * smoothstep(0.25, 2.2, cut) + 1.6 * touches * fast) * step.z;
	foam.y = max(foam.y, 0.55 * touches * fast * min(step.z, 1.0));
	foam = clamp(foam, vec2(0.0), vec2(1.3));

	state[half_at(1 - read) + i] = vec4(a.xy, foam);
	vec2 en = abs((vec2(c) + 0.5) / float(n) - 0.5) * 2.0;
	float inside = 1.0 - smoothstep(0.84, 0.99, max(en.x, en.y));
	foam *= 1.0 - smoothstep(0.4, 0.95, max(en.x, en.y));
	ivec3 at = ivec3(c, int(layers.x));
	imageStore(out_displacement, at, vec4(vec3(move.x, height, move.y) * inside, foam.x));
	imageStore(out_slope, at, vec4(slope * inside, foam.y, 0.0));
}
