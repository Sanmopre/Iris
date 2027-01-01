#[compute]
#version 460
// First part of a step: the last state, moved with the patch, and what the hull does to the water: it pushes away what it newly
// takes the place of, lets it back in behind it, and holds the surface down where it lies.
#define USES_SEA
#define USES_STATE
// version 2 of (Godot compiles this file again only when the file itself changes):
#include "sea_frame.glslinc"
#include "patch.glslinc"

layout(local_size_x = 8, local_size_y = 8) in;

float underside(vec2 at) {
	vec2 uv = (at - area.xy) / area.zw;
	if (any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0)))) {
		return 1000.0;
	}
	return textureLod(hull_maps, vec3(uv, layers.y), 0.0).r;
}

void main() {
	int n = cells();
	ivec2 c = ivec2(gl_GlobalInvocationID.xy);
	int i = c.y * n + c.x;
	int read = int(layers.z);
	ivec2 from = c + ivec2(grid.zw);
	bool inside = all(greaterThanEqual(from, ivec2(0))) && all(lessThan(from, ivec2(n)));
	vec4 old = inside ? state[half_at(read) + from.y * n + from.x] : vec4(0.0);
	float before = inside ? hulls[half_at(read) + from.y * n + from.x].x : 0.0;
	float dx = grid.x;
	float dt = step.x;
	vec2 en = (vec2(c) + 0.5 - 0.5 * float(n)) * dx;

	// the hull here: how deep it lies in the water (the wind's waves and other ships' included)
	vec2 away = en - place.xy;
	vec2 at = vec2(away.x * heading.x - away.y * heading.y, away.x * heading.y + away.y * heading.x); // starboard, bow
	vec2 near = max(max(area.xy - at, at - area.xy - area.zw), 0.0);
	float depth = 0.0;
	if (max(near.x, near.y) <= 1.5 * dx) {
		float water = sea_height(sea, en);
		for (int y = -1; y <= 1; y++) {
			for (int x = -1; x <= 1; x++) {
				vec2 p = at + vec2(float(x), float(y)) * dx * 0.5;
				float bottom = underside(p) + place.z - p.x * heading.z + p.y * heading.w;
				depth += clamp(water - bottom, 0.0, 2.5 * place.w) * (x == 0 ? 0.5 : 0.25) * (y == 0 ? 0.5 : 0.25);
			}
		}
	}
	float touch = smoothstep(0.02, 0.35, depth / max(place.w, 0.05));
	if (step.w > 0.5) {
		before = depth;
	}

	// waves run out at the patch's edge and on land
	float edge = max(abs(en.x), abs(en.y)) / (0.5 * float(n) * dx);
	float extent = float(n) * dx;
	float leave = smoothstep(0.80, 0.97, edge) * 14.0 * sqrt(9.81 / extent);
	leave += 6.0 * smoothstep(1.0, -6.0, coast_distance(sea, en));
	old.xy *= exp(-leave * dt);
	if (edge > 0.99) {
		old = vec4(0.0);
	}
	// the surface under the hull is the hull: what bulges there is pushed back (and so sent away as waves)
	old.y -= dt * step.y * 9.81 * touch * old.x;
	old.y *= exp(-1.5 * touch * dt);
	float change = depth - before;
	work[i] = vec4(old.xy, change * step.z, 0.0);
	hulls[half_at(1 - read) + i] = vec2(depth, touch);
}
