#[compute]
#version 450
// The shore field by jump flooding (Rong & Tan 2006), for ShoreField: distance to the coast, distance to the nearest
// beach and how much surf reaches it.
// mode 0: seeds from the coast mask (coastline pixels seed themselves; beach pixels also the beach flood),
// mode 1: one flood step of `step` pixels, of both floods,
// mode 2: signed distance in metres from each pixel to its nearest coast seed (`max_dist` if none): positive where the
// mask is sea (green < 0.5: sea tiles, red 1, coast lines over them red < 0.5), negative elsewhere; and the sea
// surface's height (blue - `height_bias` + `height_ref`), off the sea the height of the sea pixel nearest to the
// pixel's coast seed,
// mode 3: the same distance to the nearest beach seed, and the share (0..1) of the open sea's waves that arrives there,
// mode 6: the lee: how much of the wind's waves arrives at a point of the sea, from the directions around the wind's (`step`: where
// it blows from, 1/10000 rad counter-clockwise from east), each with the open water it had to grow over: little in a harbour and
// behind a mole, none before a coast from which the wind blows; and how much of the swell, which needs the open sea,
// modes 4, 5: both blurred along x, along y (the wave fronts follow the beach's shape, not its corners and pixels).

layout(local_size_x = 16, local_size_y = 16, local_size_z = 1) in;

layout(set = 0, binding = 0) uniform sampler2D sea_mask; // r coastline: 0 wall, up to 0.5 beach; g < 0.5 = sea, b sea height
layout(rgba16i, set = 0, binding = 1) uniform restrict iimage2D seeds_in; // xy nearest coast pixel, zw nearest beach pixel
layout(rgba16i, set = 0, binding = 2) uniform restrict writeonly iimage2D seeds_out;
layout(rg32f, set = 0, binding = 3) uniform restrict image2D distance_out; // signed distance, sea height
layout(rg16f, set = 0, binding = 4) uniform restrict image2D surf; // distance to the beach, surf
layout(rg16f, set = 0, binding = 5) uniform restrict image2D surf_blur;

layout(rg16f, set = 0, binding = 6) uniform restrict writeonly image2D lee; // the wind's waves, the swell: a quarter of the field's pixels per side

layout(push_constant, std430) uniform Params {
	int mode;
	int step;
	float px_size;
	float max_dist;
	float height_ref; // (mode 6: where the swell comes from, rad counter-clockwise from east)
	float height_bias; // mask blue = height - height_ref + height_bias
	float surf_reach; // no surf farther than this from a beach (m)
	float fetch; // open sea = this much water (m) in a direction
	float land_reach; // how far (m) onto a beach the surf can run
} params;

float coast_at(vec2 p) {
	return imageLoad(distance_out, clamp(ivec2(p), ivec2(0), imageSize(distance_out) - 1)).r;
}

/** Where the way over the water (`t` pixels so far) leaves the sea's tiles, `d` pixels from any coast: 0 on land, which it reaches over a
 * coast, step by step. Far from one 1: the tiles end there (or are not loaded yet), and the sea goes on. */
float open_beyond(float d, float t) {
	return d < (t < 2.0 ? -12.0 : -3.0) ? 1.0 : 0.0;
}

/** 1 when only water lies between a pixel and `t_max` pixels along `dir`, 0 when land does, in between when the way
 * passes close to land (`soft`). Follows the coast distance; outside the field the sea is open. */
float open_water(vec2 from, vec2 dir, float t_max, bool soft) {
	float light = 1.0;
	float t = 1.0;
	vec2 size = vec2(imageSize(distance_out));
	for (int i = 0; i < 40 && t < t_max; ++i) {
		vec2 p = from + 0.5 + dir * t;
		if (any(lessThan(p, vec2(0.0))) || any(greaterThanEqual(p, size))) {
			break;
		}
		float d = coast_at(p) / params.px_size;
		if (d < 0.0) {
			return clamp(light, 0.0, 1.0) * open_beyond(d, t);
		}
		// beside its own beach a pixel is close to land without being in its lee: only later does it count
		light = !soft ? 1.0 : min(light, mix(1.0, d * 6.0 / t, smoothstep(10.0, 40.0, t)));
		t += max(d, 1.0);
	}
	return clamp(light, 0.0, 1.0);
}

/** How grown the waves are (0..1) that come over the water from `dir`: with the root of their way, `t_max` pixels for all of it. */
float grown(vec2 from, vec2 dir, float t_max) {
	float light = 1.0;
	float t = 1.0;
	vec2 size = vec2(imageSize(distance_out));
	for (int i = 0; i < 48 && t < t_max; ++i) {
		vec2 p = from + 0.5 + dir * t;
		if (any(lessThan(p, vec2(0.0))) || any(greaterThanEqual(p, size))) {
			return light;
		}
		float d = coast_at(p) / params.px_size;
		if (d < 0.0) {
			return clamp(light * max(open_beyond(d, t), sqrt(t / t_max)), 0.0, 1.0);
		}
		light = min(light, mix(1.0, max(d * 6.0 / t, sqrt(t / t_max)), smoothstep(10.0, 40.0, t)));
		t += max(d, 1.0);
	}
	return clamp(light, 0.0, 1.0);
}

vec2 blurred(ivec2 id, ivec2 axis, bool second) {
	vec2 c = second ? imageLoad(surf_blur, id).rg : imageLoad(surf, id).rg;
	float d = abs(c.r);
	if (d > params.surf_reach * 1.5) {
		return c;
	}
	ivec2 size = imageSize(surf);
	float sigma = clamp(d * 0.3 / params.px_size, 1.2, 8.0);
	int n = int(ceil(sigma * 2.0));
	vec2 sum = vec2(0.0);
	float total = 0.0;
	for (int i = -n; i <= n; ++i) {
		ivec2 q = clamp(id + axis * i, ivec2(0), size - 1);
		float w = exp(-0.5 * float(i * i) / (sigma * sigma));
		sum += w * (second ? imageLoad(surf_blur, q).rg : imageLoad(surf, q).rg);
		total += w;
	}
	return sum / total;
}

void main() {
	ivec2 size = imageSize(seeds_out);
	ivec2 id = ivec2(gl_GlobalInvocationID.xy);
	if (params.mode == 6) {
		if (any(greaterThanEqual(id, imageSize(lee)))) {
			return;
		}
		vec2 from = vec2(id) * 4.0 + 1.5;
		float sum = 0.0;
		float all = 0.0;
		for (int i = -5; i <= 5; ++i) {
			float off = float(i) * 0.23; // 66 degrees to both sides: waves spread, and bend around the end of a mole
			float a = float(params.step) * 1e-4 + off;
			float w = cos(off) * cos(off);
			sum += w * grown(from, vec2(cos(a), -sin(a)), params.fetch * 2.5 / params.px_size);
			all += w;
		}
		float swell = 0.0;
		float every = 0.0;
		for (int i = -4; i <= 4; ++i) {
			float off = float(i) * 0.2;
			float a = params.height_ref + off;
			float w = cos(1.5 * off);
			swell += w * open_water(from, vec2(cos(a), -sin(a)), params.fetch * 3.5 / params.px_size, true);
			every += w;
		}
		// it bends around headlands and into bays: a little arrives wherever the sea is open at all
		imageStore(lee, id, vec4(sum / all, smoothstep(0.0, 0.8, swell / every), 0.0, 0.0));
		return;
	}
	if (id.x >= size.x || id.y >= size.y) {
		return;
	}
	if (params.mode == 0) {
		float r = texelFetch(sea_mask, id, 0).r;
		// walls multiply the mask by 0, beaches by a bit less than half (where both meet: a wall)
		imageStore(seeds_out, id, ivec4(r > 0.5 ? ivec2(-1) : id, r > 0.5 || r < 1e-5 ? ivec2(-1) : id));
	} else if (params.mode == 1) {
		ivec4 best = ivec4(-1);
		vec2 best_d = vec2(1e30);
		for (int y = -1; y <= 1; ++y) {
			for (int x = -1; x <= 1; ++x) {
				ivec2 q = id + ivec2(x, y) * params.step;
				if (q.x < 0 || q.y < 0 || q.x >= size.x || q.y >= size.y) {
					continue;
				}
				ivec4 s = imageLoad(seeds_in, q);
				vec2 a = vec2(s.xy - id);
				vec2 b = vec2(s.zw - id);
				vec2 d = vec2(dot(a, a), dot(b, b));
				if (s.x >= 0 && d.x < best_d.x) {
					best_d.x = d.x;
					best.xy = s.xy;
				}
				if (s.z >= 0 && d.y < best_d.y) {
					best_d.y = d.y;
					best.zw = s.zw;
				}
			}
		}
		imageStore(seeds_out, id, best);
	} else if (params.mode == 2) {
		ivec2 s = imageLoad(seeds_in, id).xy;
		float d = s.x < 0 ? params.max_dist : min(length(vec2(s - id)) * params.px_size, params.max_dist);
		vec4 m = texelFetch(sea_mask, id, 0);
		bool sea = m.g < 0.5;
		float h = m.b;
		if (!sea && s.x >= 0) {
			// the coast lines are 1.5 px wide over the sea's edge: a sea pixel lies within a few pixels of the seed
			float best = 1e30;
			h = params.height_bias; // none found: height_ref
			for (int y = -3; y <= 3; ++y) {
				for (int x = -3; x <= 3; ++x) {
					ivec2 q = clamp(s + ivec2(x, y), ivec2(0), size - 1);
					vec4 n = texelFetch(sea_mask, q, 0);
					float dd = float(x * x + y * y);
					if (n.g < 0.5 && dd < best) {
						best = dd;
						h = n.b;
					}
				}
			}
		} else if (!sea) {
			h = params.height_bias;
		}
		imageStore(distance_out, id, vec4(sea ? d : -d, h - params.height_bias + params.height_ref, 0.0, 0.0));
	} else if (params.mode == 3) {
		ivec2 s = imageLoad(seeds_in, id).zw;
		float px = s.x < 0 ? 1e6 : length(vec2(s - id));
		float d = min(px * params.px_size, params.max_dist);
		float coast = imageLoad(distance_out, id).r;
		float arrives = 0.0;
		if (d < params.surf_reach * 1.2) {
			// a wall or rocks nearer than the beach: no surf in front of them
			// (on land only the strip the swash can reach, or the blur would carry it to the water behind a spit)
			arrives = coast < 0.0 ? (px * params.px_size < params.land_reach ? 1.0 : 0.0) : smoothstep(0.35, 0.85, (coast + params.px_size) / (d + params.px_size));
			if (coast > 0.0 && px > 4.0) {
				arrives *= open_water(vec2(id), vec2(s - id) / px, px - 3.0, false); // the beach lies behind a mole
			}
			if (arrives > 0.0) {
				// how much of the horizon is open sea: about half of it on a straight coast, nothing in a harbour
				// (for the beach itself, seen from the water in front of it)
				vec2 from = coast < params.px_size && s != id ? vec2(s) + vec2(s - id) / px * (coast < 0.0 ? 2.5 : -2.5) : vec2(id);
				float open = 0.0;
				for (int i = 0; i < 16; ++i) {
					float a = 6.2831853 * (float(i) + 0.5) / 16.0;
					open += open_water(from, vec2(cos(a), sin(a)), params.fetch / params.px_size, true);
				}
				arrives *= smoothstep(0.16, 0.3, open / 16.0);
			}
		}
		imageStore(surf, id, vec4(coast < 0.0 ? -d : d, arrives, 0.0, 0.0));
	} else if (params.mode == 4) {
		imageStore(surf_blur, id, vec4(blurred(id, ivec2(1, 0), false), 0.0, 0.0));
	} else {
		imageStore(surf, id, vec4(blurred(id, ivec2(0, 1), true), 0.0, 0.0));
	}
}
