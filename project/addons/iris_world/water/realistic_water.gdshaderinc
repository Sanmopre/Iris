// Realistic water with traced and simple reflection and refraction (V2)
// by smallcableboi, CC0 (public domain):
// https://godotshaders.com/shader/realistic-water-with-traced-and-simple-reflection-and-refraction-v2/
//
// Rivers, lakes and reservoirs of the tileset (Cesium3DTileset.water_material); InlandWater drives it. Two shaders are made of it:
// realistic_water.gdshader (near: transparent, it sees the bed through the water and the shore in it) and, as its next pass,
// realistic_water_far.gdshader (FAR_WATER: opaque, so that the air in front of it is drawn over it like over the land; what is
// drawn after the air has none, and a lake 20 km away was a black hole). Between the two distances of `far_water` one goes over
// into the other.
//
// Changes from the original:
// - Texture coordinates come from the mesh UV (metres east/north of the layer's origin, continuous across tiles) instead of
//   the world position: the world origin follows the camera here, so world-space UVs would slide as the camera moves.
// - The tangent frame is built from screen-space derivatives of the UV: tiles have no tangents.
// - water_colour / water_colour_mix: a lit body colour over the refraction, for tiles without a bed (the
//   terrain is 0.3 m under the surface there, so depth cannot colour the water).
// - Water with a bed (tiler: COLOR alpha below 1, the share of the bed the water hides): the colour comes from the real
//   depth. The bed shows through at the shore and fades with `turbidity`; from far away the depth of the vertices is used.
// - The surface: three sizes of waves that run with the wind (and with the current of a river, UV2), as steep as the wind makes
//   them (Cox and Munk), stronger under gusts that travel over the water and weaker in the shallows. What a pixel is too
//   large to show makes the surface rough instead. Everything moves in two phases, one fading in while the other jumps back:
//   the picture depends on the time and the wind now only, so all computers show the same and no change of the wind makes it jump.
// - Near the camera the lake's own waves (Ocean works them out like the sea's, short ones of a wind that has a few km of water) take the
//   place of the larger pictures; and ships have the waves, wakes and dry hulls that they have at sea.
// - White water: where a river falls (length of UV2 above 1) foam runs with the flow; behind piers and rocks (`stone_at`) the
//   current heaps up, parts and leaves a wake.
// - edge_effect switches the depth-based shore foam/fade off by default, for the same reason as water_colour.

#ifndef FAR_WATER
uniform sampler2D screen : hint_screen_texture, filter_linear_mipmap_anisotropic, repeat_disable;
#endif
group_uniforms colours;
// Seconds on the clock that several computers share (Ocean.shared_time); negative: TIME.
uniform float shared_time = -1.0;

float clock() {
	return shared_time < 0.0 ? TIME : shared_time;
}
uniform vec3 absorptioncolour : source_color = vec3(0.55, 0.78, 0.82);
uniform float absorptionmultiplier = 1.0;
/// Lit colour of the water body, mixed over the refraction.
uniform vec3 water_colour : source_color = vec3(0.05, 0.17, 0.21);
uniform float water_colour_mix : hint_range(0.0, 1.0, 0.01) = 0.85;

group_uniforms depth;
/// Share of the bed that a metre of water hides: 1 - exp(-turbidity). x: lakes and reservoirs, y: rivers.
uniform vec2 turbidity = vec2(0.45, 0.9);
/// Lit colour of deep and of shallow water in lakes and reservoirs, and of rivers.
uniform vec3 deep_colour : source_color = vec3(0.09, 0.21, 0.25);
uniform vec3 shallow_colour : source_color = vec3(0.22, 0.35, 0.31);
uniform vec3 river_colour : source_color = vec3(0.24, 0.30, 0.21);
/// What a metre of river water leaves of the light from the bed (lakes: absorptioncolour).
uniform vec3 river_absorption : source_color = vec3(0.88, 0.88, 0.76);
/// Between these distances (m) the depth of the vertices takes over from the depth on the screen, which follows the terrain's level of detail.
uniform vec2 depth_far = vec2(700.0, 1500.0);
/// Between these distances (m) the opaque water of the next pass takes over.
uniform vec2 far_water = vec2(1500.0, 3000.0);
/// The bed where the far water does not hide it.
uniform vec3 bed_colour : source_color = vec3(0.50, 0.47, 0.38);
uniform vec3 foam_colour : source_color = vec3(0.86, 0.88, 0.87);

group_uniforms material;
uniform float AirIOR = 1.0;
uniform float IOR = 1.33;

group_uniforms textures;
uniform sampler2D normal1tex : filter_linear_mipmap_anisotropic, hint_normal;
uniform sampler2D normal2tex : filter_linear_mipmap_anisotropic, hint_normal;
uniform sampler2D edge1tex : filter_linear_mipmap_anisotropic;
uniform sampler2D edge2tex : filter_linear_mipmap_anisotropic;

group_uniforms flow;
/// Speed of the waves along the river (m/s), using the flow direction in UV2.
uniform float flow_speed = 0.8;
/// Length of one flow-map phase (s).
uniform float flow_cycle = 4.0;

group_uniforms wind; // set by InlandWater
/// Where the wind blows to (m/s towards east, north).
uniform vec2 wind = vec2(2.0, 0.0);
/// The waves' pictures lie along one of 16 directions, crests across the wind: the two next to the wind's (east, north), and the share of the second.
uniform vec2 crest_a = vec2(1.0, 0.0);
uniform vec2 crest_b = vec2(0.92388, 0.38268);
uniform float crest_mix : hint_range(0.0, 1.0) = 0.0;
/// How steep the waves are, compared with what is natural for the wind.
uniform float wave_strength : hint_range(0.0, 3.0) = 1.0;
/// How uneven the wind is on the water: 0 the same everywhere, 1 dark gusts and calm patches.
uniform float gusts : hint_range(0.0, 1.0) = 0.8;

group_uniforms stones; // piers and rocks near the camera, set by InlandWater
uniform int stone_count = 0;
uniform vec4 stone_at[48]; // engine position at the water, radius (m)

group_uniforms lake_waves; // what Ocean works out for lakes and rivers: waves of the wind, and those of ships with their wakes
/// The waves that the wind raises on open water, compared with what is natural; 0: only ripples.
uniform float lake_waves : hint_range(0.0, 2.0) = 0.0;
uniform sampler2DArray normals : filter_linear_mipmap, repeat_enable; // xy slope, w foam
uniform int lake_layer = 0;
uniform vec2 lake_scales[2]; // 1 / length of each cascade
uniform vec2 lake_offsets[2];
uniform vec3 pattern_origin = vec3(0.0);
uniform vec3 pattern_east = vec3(1.0, 0.0, 0.0);
uniform vec3 pattern_north = vec3(0.0, 0.0, -1.0);
uniform vec2 pattern_scale = vec2(1.0);
#include "res://addons/iris_world/water/ocean/ships/ship_waves.gdshaderinc"
#include "res://addons/iris_world/water/ocean/wakes.gdshaderinc"
#include "res://addons/iris_world/water/ocean/foam.gdshaderinc"

#define IR_SOLID
#include "res://addons/iris_ir/shaders/ir_seen.gdshaderinc"
uniform int ir_row = 0; // water, in the table of materials (InlandWater)

varying vec2 position;
#include "res://addons/iris_world/water/water_wash.gdshaderinc"

varying vec3 wposition;
varying vec2 metres; // UV: metres east, north
varying vec2 flow;   // UV2: flow direction, length 1 + share of white water; (0, 0) on standing water
varying float cover; // COLOR alpha: share of the bed the water hides there; 1 without a bed

group_uniforms refraction;
uniform int refraction_type : hint_enum("None", "Simple", "Traced") = 1;
uniform float simple_refraction_amount = 0.1;
uniform float traced_refraction_far_clip = 50.0;
uniform int traced_refraction_steps : hint_range(64, 1024, 16) = 512;

group_uniforms edge;

uniform bool edge_effect = false;
uniform float edge_size : hint_range(0.01, 0.5, 0.01) = 0.1;
uniform bool foam_or_fade = false;

#ifndef FAR_WATER
uniform sampler2D DEPTH_TEXTURE : hint_depth_texture, filter_linear_mipmap, repeat_disable;
#endif

group_uniforms screen_space_reflection;

uniform int ssr_type : hint_enum("None", "Simple", "Traced") = 2;
uniform float traced_ssr_far_clip = 50.0;
uniform int traced_ssr_steps : hint_range(64, 1024, 16) = 512;
uniform float ssr_screen_fade : hint_range(0.01, 0.5, 0.01) = 0.05;

float schlickfresnel(float ior1, float ior2, vec3 view, vec3 norm) {
	float incident = dot(view, norm);
	float reflectance = ((ior2 - ior1)/(ior2 + ior1)) * ((ior2 - ior1)/(ior2 + ior1));
	float fresnelincident = reflectance + (1.0 - reflectance) * pow(1.0 - cos(incident), 5.0);
	return clamp(fresnelincident / incident, 0.0, 1.0);
}

void vertex() {
	metres = UV;
	flow = UV2;
	cover = COLOR.a;
	position = metres;
	wposition = VERTEX;
}

#ifndef FAR_WATER
float snells_window(vec3 normal, vec3 view, float ior) {
	float cos_theta = dot(normal, view);
	return step(sqrt(1.0 - cos_theta * cos_theta) * ior, 1.0);
}

float linear_depth(float nonlinear_depth, mat4 inv_projection_matrix) {
	#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
		nonlinear_depth = nonlinear_depth * 2.0 - 1.0;
	#endif
	return 1.0 / (nonlinear_depth * inv_projection_matrix[2].w + inv_projection_matrix[3].w);
}

float nonlinear_depth(float linear_depth, mat4 inv_projection_matrix) {
	#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
		linear_depth = linear_depth * 0.5 + 0.5;
	#endif
	return (1.0 / linear_depth - inv_projection_matrix[3].w) / inv_projection_matrix[2].w;
}

vec2 view2uv(vec3 position_view_space, mat4 proj_m)
{
	vec4 position_clip_space = proj_m * vec4(position_view_space.xyz, 1.0);
	vec2 position_ndc = position_clip_space.xy / position_clip_space.w;
	return position_ndc.xy * 0.5 + 0.5;
}

float remap(float x, float min1, float max1, float min2, float max2) {
	return ((x - min1) / (max1 - min1) + min2) * (max2 - min2);
}
float remap1(float x, float min1, float max1) {
	return (x - min1) / (max1 - min1);
}

float edge_fade(vec2 uv, float size) {
	float x1 = clamp(remap1(uv.x, 0.0, size), 0.0, 1.0);
	float x2 = clamp(remap1(uv.x, 1.0, 1.0 - size), 0.0, 1.0);
	float y1 = clamp(remap1(uv.y, 0.0, size), 0.0, 1.0);
	float y2 = clamp(remap1(uv.y, 1.0, 1.0 - size), 0.0, 1.0);
	return x1*x2*y1*y2;
}

void refraction(vec3 normal, vec3 vertex, vec2 normmap, bool reverse, mat4 projection_matrix, vec3 tangent, vec3 binormal, vec2 screen_uv, vec2 viewport_size, inout vec3 emission) {
	vec3 view = normalize(-vertex);
	mat4 inv_proj_mat = inverse(projection_matrix);
	if (refraction_type == 2) {

		vec3 refracted = refract(view, normal, AirIOR / -IOR);
		if (reverse) {
			refracted = refract(view, normal, -IOR / AirIOR);
		}
		vec3 pos = vertex;
		float dist = 0.0;
		int curstep = 0;
		bool finished = false;
		vec2 uv;
		float currentdepth = -vertex.z;
		float lastdepth1 = -vertex.z;

		while (curstep < traced_refraction_steps) {
			float step_scale = float(curstep + 1) / float(traced_refraction_steps);
			float step_dist = step_scale * step_scale * traced_refraction_far_clip;
			pos += refracted * step_dist;
			dist += step_dist;
			curstep += 1;
			float lastdepth2 = lastdepth1;
			float lastdepth1 = currentdepth;
			currentdepth = -pos.z;
			uv = view2uv(pos, projection_matrix);
			float testdepth = linear_depth(texture(DEPTH_TEXTURE, uv).r, inv_proj_mat);
			if (testdepth < lastdepth2) {
				break;
			}
			if (testdepth < currentdepth) {
				finished = true;
				break;
			}
		}

		vec3 newvolcolour = vec3(1.0);
		if (reverse) {
		} else {
			newvolcolour = pow(absorptioncolour, vec3(dist * absorptionmultiplier));
		}
		emission = newvolcolour * texture(screen, uv).rgb;
	} else if (refraction_type == 1) {

		float lineardepth = linear_depth(texture(DEPTH_TEXTURE, screen_uv).r, inv_proj_mat);
		float selfdepth = -vertex.z;
		float depth_diff = lineardepth - selfdepth;
		float x_mult = viewport_size.y / viewport_size.x;
		vec3 tanx = binormal * normmap.x * x_mult;
		vec3 tany = tangent * normmap.y;
		vec2 refracted_uv = screen_uv + (tanx + tany).xy * simple_refraction_amount * depth_diff / lineardepth;
		float newdepth = linear_depth(texture(DEPTH_TEXTURE, refracted_uv).r, inv_proj_mat);
		if (newdepth >= selfdepth) {
			depth_diff = newdepth - selfdepth;
		}
		vec3 newvolcolour;
		if (reverse) {
			newvolcolour = vec3(1.0);
		} else {
			newvolcolour = pow(absorptioncolour, vec3(depth_diff * absorptionmultiplier));
		}
		emission = newvolcolour * texture(screen, refracted_uv).rgb;

		if (newdepth < selfdepth) {
			emission = newvolcolour * texture(screen, screen_uv).rgb;
		}

	} else {
		float lineardepth = linear_depth(texture(DEPTH_TEXTURE, screen_uv).r, inv_proj_mat);
		float selfdepth = -vertex.z;
		float depth_diff = lineardepth - selfdepth;
		vec3 newvolcolour;
		if (reverse) {
			newvolcolour = vec3(1.0);
		} else {
			newvolcolour = pow(absorptioncolour, vec3(depth_diff * absorptionmultiplier));
		}
		emission = newvolcolour * texture(screen, screen_uv).rgb;
	}
}

void reflection(vec3 normal, vec3 vertex, mat4 projection_matrix, inout vec3 emission, inout float specular) {
	vec3 view = normalize(-vertex);
	mat4 inv_proj_mat = inverse(projection_matrix);
	if (ssr_type == 2) {
		vec3 reflected = -reflect(view, normal);
		vec3 pos = vertex;
		int curstep = 0;
		bool finished = false;
		vec2 uv;
		float currentdepth = -vertex.z;
		float lastdepth1 = -vertex.z;
		while (curstep < traced_ssr_steps) {
			float step_scale = float(curstep + 1) / float(traced_ssr_steps);
			float step_dist = step_scale * step_scale * traced_ssr_far_clip;
			pos += reflected * step_dist;
			curstep += 1;
			float lastdepth2 = lastdepth1;
			float lastdepth1 = currentdepth;
			currentdepth = -pos.z;
			uv = view2uv(pos, projection_matrix);
			if (!(uv.x < 1.0 && uv.y < 1.0 && uv.x > 0.0 && uv.y > 0.0)) {
				break;
			}
			float testdepth = linear_depth(texture(DEPTH_TEXTURE, uv).r, inv_proj_mat);
			if (testdepth < lastdepth2) {
				break;
			}
			if (testdepth < currentdepth) {
				finished = true;
				break;
			}
		}
		if (finished && currentdepth < traced_ssr_far_clip * 0.99) {
			specular *= 1.0 - edge_fade(uv, ssr_screen_fade);
			emission += texture(screen, uv).xyz * schlickfresnel(1.0, 1.33, view, normal) * edge_fade(uv, ssr_screen_fade);
		}
	} else if (ssr_type == 1) {
		vec3 reflected = -reflect(view, normal);
		if (reflected.z < 0.0) {
			vec2 uv = view2uv(reflected, projection_matrix);
			float testdepth = texture(DEPTH_TEXTURE, uv).r;

			if (testdepth > 0.0) {
				specular *= 1.0 - edge_fade(uv, ssr_screen_fade);
				emission += texture(screen, uv).xyz * schlickfresnel(1.0, 1.33, view, normal) * edge_fade(uv, ssr_screen_fade);
			}
		}
	}

}

#endif // FAR_WATER

/// Slope (d height / d east, north) of one size of waves at `p` (metres): a picture `size` m long along `along`, moving at `speed`
/// (m/s). `w`: weight of the first phase (t.x), t: the ages of both phases (s). Its variance is about 1.
vec2 wave_layer(sampler2D tex, vec2 p, vec2 along, float size, vec2 speed, vec2 t, float w, vec2 gx, vec2 gy) {
	vec2 across = vec2(-along.y, along.x);
	mat2 turn = mat2(vec2(along.x, across.x * 0.45), vec2(along.y, across.y * 0.45)) * (1.0 / size); // long crests
	vec2 a = textureGrad(tex, turn * (p - speed * t.x), turn * gx, turn * gy).xy;
	vec2 b = textureGrad(tex, turn * (p - speed * t.y) + vec2(0.37, 0.61), turn * gx, turn * gy).xy;
	vec2 s = (mix(b, a, w) * 2.0 - 1.0) * inversesqrt(w * w + (1.0 - w) * (1.0 - w));
	return (along * s.x + across * s.y * 0.45) * 5.0;
}

/// How strong the wind is on the water at `p`, about 1 on average.
float gust_at(vec2 p) {
	float t = clock() / 80.0;
	vec2 run = wind * 0.6 * 80.0;
	float w = abs(fract(t) * 2.0 - 1.0);
	vec2 q0 = p - run * fract(t);
	vec2 q1 = p - run * fract(t + 0.5) + vec2(911.0, 377.0);
	float a = texture(normal1tex, q0 / 1900.0).x + texture(normal2tex, q0 / 430.0).y * 0.7;
	float b = texture(normal1tex, q1 / 1900.0).x + texture(normal2tex, q1 / 430.0).y * 0.7;
	float g = (mix(b, a, w) - 0.85) * inversesqrt(w * w + (1.0 - w) * (1.0 - w));
	return mix(1.0, mix(0.25, 1.75, smoothstep(-0.16, 0.16, g)), gusts);
}

/// What the current does at piers and rocks: xy slope (east, north), z foam, w how churned the water is.
vec4 stones_in_current(vec3 world, vec3 east, vec3 north, vec2 to, float speed) {
	vec4 sum = vec4(0.0);
	vec2 side = vec2(-to.y, to.x);
	for (int i = 0; i < stone_count; i++) {
		vec3 away = world - stone_at[i].xyz;
		float r = stone_at[i].w;
		vec2 m = vec2(dot(away, east), dot(away, north)) / r;
		float d = length(m);
		if (d > 18.0 || abs(dot(away, cross(east, north))) > 4.0) {
			continue;
		}
		float x = dot(m, to);
		float y = dot(m, side);
		float ahead = smoothstep(0.3, -0.7, x / max(d, 0.01));
		// the water heaps up in front and runs down at the sides
		float ring = (d - 1.2) / 0.4;
		float heap = exp(-ring * ring);
		sum.xy -= m / max(d, 0.01) * heap * ring * (0.25 + 0.75 * ahead) * 0.55 * speed;
		sum.z = max(sum.z, exp(-max(d - 1.0, 0.0) * 6.0) * (0.35 + 0.65 * ahead) * min(speed, 1.3) * 0.75);
		if (x > -0.5) {
			// two arms run off at 18 degrees, with churned water between them
			float reach = exp(-max(x, 0.0) / 6.5) * smoothstep(-0.5, 0.6, x);
			float arm = (abs(y) - 0.95 - 0.33 * max(x, 0.0)) / (0.22 + 0.05 * x);
			float crest = exp(-arm * arm) * reach;
			sum.xy -= (side * sign(y) - to * 0.33) * crest * arm * 0.6 * speed;
			float inside = smoothstep(0.4, -1.2, arm) * reach;
			sum.w = max(sum.w, inside * min(speed, 1.5));
			sum.z = max(sum.z, max(inside * inside * 0.8, crest * 0.45) * min(speed, 1.3));
		}
	}
	return sum;
}

void fragment() {
	float away = length(VERTEX);
	float taken = smoothstep(far_water.x, far_water.y, away); // by the far water
#ifdef FAR_WATER
	bool drawn = away > far_water.x;
#else
	bool drawn = taken < 1.0;
#endif
	vec3 onorm = NORMAL;
	bool front = FRONT_FACING;

	// Tangent frame along UV (east, north), from screen-space derivatives (view space)
	vec3 dp1 = dFdx(VERTEX);
	vec3 dp2 = dFdy(VERTEX);
	vec2 duv1 = dFdx(metres);
	vec2 duv2 = dFdy(metres);
	if (!drawn || (ship_hull_count > 0 && in_a_hull(wposition, 0.0))) { // no water inside a boat
		discard; // after the derivatives
	}
	vec3 dp2perp = cross(dp2, NORMAL);
	vec3 dp1perp = cross(NORMAL, dp1);
	vec3 tangent = dp2perp * duv1.x + dp1perp * duv2.x;
	vec3 binormal = dp2perp * duv1.y + dp1perp * duv2.y;
	float frame_scale = inversesqrt(max(max(dot(tangent, tangent), dot(binormal, binormal)), 1e-20));
	tangent *= frame_scale;
	binormal *= frame_scale;

	bool river = dot(flow, flow) > 0.25;
	float rush = clamp(length(flow) - 1.0, 0.0, 1.0);
	vec2 stream = river ? normalize(flow) : vec2(0.0);
	float current = river ? flow_speed * (1.0 + 2.0 * rush) : 0.0;
	// metres of water in a pixel: the mean of both ways, as the pictures are filtered along the longer one
	float footprint = sqrt(length(duv1) * length(duv2));
	float white = 0.0; // foam

	// How steep: variance of the slopes for the wind at this place, shared by three sizes of waves
	float gust = gust_at(metres);
	float blows = length(wind) * gust;
	float ruffled = river ? 1.0 : 1.0 + 0.2 * (gust - 1.0) * smoothstep(0.7, 5.0, length(wind)); // seen from above, gusts are lighter streaks
	float shelter = river ? 0.45 : mix(0.4, 1.0, smoothstep(0.15, 0.8, cover)); // little room for waves on a river and at the shore
	float steep = (0.0010 + 0.0050 * max(blows - 0.7, 0.0)) * shelter * shelter * wave_strength * wave_strength;
	vec3 share = vec3(0.30, 0.38, 0.32) * steep;
	vec4 stones = vec4(0.0);
	if (stone_count > 0 && river && away < 900.0) {
		vec3 e = (INV_VIEW_MATRIX * vec4(normalize(tangent), 0.0)).xyz;
		vec3 n = (INV_VIEW_MATRIX * vec4(normalize(binormal), 0.0)).xyz;
		stones = stones_in_current(wposition, e, n, stream, current);
	}
	share += river ? vec3(0.0012, 0.003, 0.002) * (0.5 + current + 10.0 * rush * rush + 4.0 * stones.w) : vec3(0.0); // eddies

	// The waves of the lake itself: they run as waves do, and boats ride on them. They take the place of the larger ripples
	vec2 raised = vec2(0.0);
	float breaking = 0.0;
	if (lake_waves > 0.0 && footprint < 1.2) {
		vec3 d = wposition - pattern_origin;
		vec2 p = vec2(dot(d, pattern_east), dot(d, pattern_north)) * pattern_scale;
		float room = (river ? 0.22 : shelter) * mix(1.0, clamp(gust, 0.4, 1.4), 0.6) * lake_waves * wave_strength;
		float pixels = float(textureSize(normals, 0).x);
		float shown = 0.0;
		for (int i = 0; i < 2; i++) {
			float keep = 1.0 - smoothstep(0.5, 3.0, footprint * pixels * lake_scales[i].x);
			if (keep > 0.0) {
				vec4 n = texture(normals, vec3((p + lake_offsets[i]) * lake_scales[i], float(lake_layer + i)));
				raised += n.xy * room * keep;
				breaking += n.w * room * keep;
				shown += 0.5 * keep;
			}
		}
		share *= mix(vec3(1.0), vec3(0.15, 0.25, 0.7), shown);
	}
	// Ships: their waves near them, and the trail of foam and smooth water that they leave
	WakeWater wake = wake_water(wposition, wposition, footprint);
	float fresh = wake.foam;
	float near_ship = ship_cover(wposition);
	raised *= 1.0 - 0.7 * wake.slick;
	share *= 1.0 - 0.8 * wake.slick;
	raised += wake.slope * (1.0 - near_ship);
	if (near_ship > 0.0) {
		ShipWater made = ship_water(wposition, footprint);
		raised += made.slope;
		fresh = max(fresh, max(made.fresh, 0.5 * made.old));
	}

	float t0 = fract(clock() / flow_cycle);
	float t1 = fract(clock() / flow_cycle + 0.5);
	float w = 1.0 - abs(t0 * 2.0 - 1.0); // a phase is not seen when it jumps back
	vec2 ages = (vec2(t0, t1) - 0.5) * flow_cycle;
	vec2 blow = length(wind) > 0.01 ? normalize(wind) : vec2(1.0, 0.0);
	vec2 slope = vec2(0.0);
	float lost = 0.0; // variance of the waves that are too small to see
	vec2 grain = vec2(0.0);
	for (int i = 0; i < 3; i++) {
		float size = i == 0 ? 26.0 : i == 1 ? 9.3 : 2.9;
		float speed = i == 0 ? 1.7 : i == 1 ? 1.1 : 0.6; // of waves a fifth as long as the picture
		float kept = 1.0 - smoothstep(size * 0.012, size * 0.10, footprint);
		lost += share[i] * (1.0 - kept);
		if (kept <= 0.0) {
			continue;
		}
		vec2 run = blow * speed * smoothstep(0.3, 2.0, blows) + stream * current;
		vec2 s;
		if (i == 1) {
			s = wave_layer(normal2tex, metres, crest_a, size, run, ages, w, duv1, duv2);
		} else {
			s = wave_layer(normal1tex, metres, crest_a, size, run, ages, w, duv1, duv2);
		}
		if (crest_mix > 0.001) {
			vec2 o = i == 1 ? wave_layer(normal2tex, metres, crest_b, size, run, ages, w, duv1, duv2)
					: wave_layer(normal1tex, metres, crest_b, size, run, ages, w, duv1, duv2);
			s = mix(s, o, crest_mix);
		}
		slope += s * sqrt(share[i]) * kept;
		grain += s * (i == 0 ? 0.25 : 0.375);
	}
	slope += raised;
	float churned = max(rush, max(stones.z, stones.w * 0.5));
	churned = max(churned, 0.55 * smoothstep(0.25, 1.2, breaking));
	if (churned > 0.01) {
		// patches of foam a few metres wide, frayed by finer ones
		float ragged = 0.5 + (grain.x + grain.y) * 0.22;
		float least = mix(0.8, 0.4, churned);
		white = smoothstep(least - 0.1, least + 0.35, ragged) * smoothstep(0.0, 0.15, churned) * 0.9;
	}
	vec2 net = foam_look(metres, duv1, duv2, clamp(fresh, 0.0, 1.0));
	white = max(white, net.x * mix(0.55, 1.0, net.y));
	slope += stones.xy;
	NORMAL -= (tangent * slope.x + binormal * slope.y) * (front ? 1.0 : -1.0);
	if (wash_count > 0) { // under a rotor (RotorWash)
		vec4 blown = rotor_wash(wposition, away * 0.0012);
		NORMAL -= (VIEW_MATRIX * vec4(blown.xyz, 0.0)).xyz * (front ? 1.0 : -1.0);
		white = max(white, blown.w);
	}
	NORMAL = normalize(NORMAL);
	// The far side of a wave is not seen: what would turn away from the viewer lies along the line of sight instead (without this
	// single waves mirror the horizon like chips of glass)
	float level = clamp(dot(onorm, VIEW), 0.0, 1.0);
	float faces = dot(NORMAL, VIEW);
	float least_seen = 0.45 * level + 0.01;
	if (front && faces < 2.0 * least_seen) {
		float soft = faces < 0.0 ? least_seen : least_seen + faces * faces / (4.0 * least_seen);
		NORMAL = normalize(NORMAL + VIEW * (soft - faces));
	}
	if (front) { // no wave mirrors the ground of the sky's picture: it would see more water there
		vec3 mirrored = reflect(-VIEW, NORMAL);
		float low = 0.04 - dot(mirrored, onorm);
		if (low > 0.0) {
			NORMAL = normalize(normalize(mirrored + onorm * low * 1.1) + VIEW);
		}
	}

	// Waves too small to see blur the mirror (alpha = ROUGHNESS^2 = sqrt(2 variance)); near the horizon the blur would reach under it
	ROUGHNESS = clamp(sqrt(sqrt(2.0 * lost + 0.00001)), 0.05, 0.42);
	ROUGHNESS *= mix(0.4, 1.0, smoothstep(0.02, 0.4, level)); // from low above it, only the backs of the waves are seen: more mirror, the sky's brightness
	ROUGHNESS = max(min(ROUGHNESS, sqrt(max(dot(reflect(-VIEW, NORMAL), onorm), 0.0) * 1.5)), 0.05);
	METALLIC = 0.0;
	ALBEDO = vec3(0.0);
#ifdef FAR_WATER
	float fres = clamp(schlickfresnel(AirIOR, IOR, VIEW, NORMAL), 0.0, 1.0);
	float hides = 1.0;
	vec3 body = water_colour;
	if (cover < 0.995) {
		hides = cover;
		body = river ? river_colour : mix(shallow_colour, deep_colour, smoothstep(0.3, 1.0, hides));
	}
	ALBEDO = mix(mix(bed_colour, body * ruffled, hides) * (1.0 - fres), foam_colour, white);
	ROUGHNESS = mix(ROUGHNESS, 0.9, white);
#else
	if (front) {
		float fres = clamp(schlickfresnel(AirIOR, IOR, VIEW, NORMAL), 0.0, 1.0);

		float lineardepth = linear_depth(texture(DEPTH_TEXTURE, SCREEN_UV).r, INV_PROJECTION_MATRIX);
		float selfdepth = -VERTEX.z;
		float depth_diff = lineardepth - selfdepth;
		// REFRACTION

		refraction(NORMAL, VERTEX, slope, false, PROJECTION_MATRIX, tangent, binormal, SCREEN_UV, VIEWPORT_SIZE, EMISSION);
		EMISSION *= 1.0 - fres;
		float hides = water_colour_mix;
		vec3 body = water_colour;
		if (cover < 0.995) {
			float murk = river ? turbidity.y : turbidity.x;
			float from_above = clamp(dot(onorm, VIEW), 0.0, 1.0);
			// depth straight down, then the way the light bent into the water takes through it
			float depth = max(depth_diff, 0.0) * away / selfdepth * from_above;
			float below = sqrt(1.0 - (1.0 - from_above * from_above) / (IOR * IOR));
			float seen = 1.0 - exp(-murk * depth / below);
			hides = mix(seen, cover, smoothstep(depth_far.x, depth_far.y, away));
			if (river) {
				EMISSION *= pow(river_absorption / absorptioncolour, vec3(clamp(depth_diff * absorptionmultiplier, 0.0, 8.0)));
			}
			body = river ? river_colour : mix(shallow_colour, deep_colour, smoothstep(0.3, 1.0, hides));
			// little waves that lap at the shore
			float lap = smoothstep(0.10, 0.02, depth) * smoothstep(2.5, 9.0, blows) * smoothstep(400.0, 150.0, away) * (river ? 0.3 : 1.0);
			white = max(white, lap * smoothstep(0.35, 0.75, 0.5 + (grain.x + grain.y) * 0.25 + 0.2 * sin(clock() * 1.7 + metres.x * 0.21 + metres.y * 0.17)) * 0.7);
		}
		// The water's own colour, lit, over what shows through it
		EMISSION *= 1.0 - hides;
		ALBEDO = body * ruffled * hides * (1.0 - fres);
		// SSR
		reflection(NORMAL, VERTEX, PROJECTION_MATRIX, EMISSION, SPECULAR);
		if (white > 0.0) {
			ALBEDO = mix(ALBEDO, foam_colour, white);
			EMISSION *= 1.0 - white;
			ROUGHNESS = mix(ROUGHNESS, 0.9, white);
		}
		// EDGE EFFECT

		float distfromedge = depth_diff * dot(normalize(NORMAL), normalize(-VERTEX)) / VIEW.z;
		if (edge_effect && distfromedge < edge_size) {
			distfromedge /= edge_size;
			if (foam_or_fade) {
				ALPHA = distfromedge;
			} else {
				float edgetex = mix(texture(edge1tex, metres * 0.05).r, texture(edge2tex, metres * 0.05).r, 0.5);
				if (edgetex > distfromedge) {
					ALBEDO = vec3(1.0);
					ROUGHNESS = 1.0;
					METALLIC = 1.0;
					EMISSION = vec3(0.0);
					NORMAL = onorm;
				}
			}
		} else {
			ALPHA = 1.0;
		}

	} else {

		// SNELLS WINDOW
		float window = dot(refract(VIEW, NORMAL, IOR / AirIOR), -NORMAL);

		if (window >= 1.00) {
			SPECULAR = 0.0;
			refraction(NORMAL, VERTEX, slope, true, PROJECTION_MATRIX, tangent, binormal, SCREEN_UV, VIEWPORT_SIZE, EMISSION);
		} else if (window <= 0.0) {
			// SSR

			reflection(NORMAL, VERTEX, PROJECTION_MATRIX, EMISSION, SPECULAR);

		} else {
			SPECULAR *= clamp(1.0 - window, 0.0, 1.0);

			refraction(NORMAL, VERTEX, slope, true, PROJECTION_MATRIX, tangent, binormal, SCREEN_UV, VIEWPORT_SIZE, EMISSION);
			EMISSION *= window;
			// SSR

			reflection(NORMAL, VERTEX, PROJECTION_MATRIX, EMISSION, SPECULAR);
		}

	}
	ALPHA = clamp(ALPHA, 0.0, 1.0) * (1.0 - taken);
#endif
	// Infrared cameras see the same waves and currents, and nothing of the bed (without the sun's glint)
	float sun_seen;
	INFRARED_WATER(ir_row, max(white, 0.1), sun_seen)
}
