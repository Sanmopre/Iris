extends RefCounted
## Shader code of GroundDetail: scanned soil, grass, gravel, sand and rock over the aerial photo of the terrain.

const SurfaceShader := preload("res://addons/cesium_godot/atmosphere/surface_shader.gd")
const SeasonShaders := preload("seasons_shaders.gd")

## Period of the ground's coordinates (m): every size it is used in divides this.
const WRAP := 1024.0
## The camera of GroundCover that looks down sees this layer: the terrain then draws what grows on it, not itself.
const MAP_LAYER := 1 << 21 # (above the 20 of the editor, below those of the infrared cameras)
## Tiles of the texture arrays, in the order of tools/ground/make_ground_textures.py.
enum { LAWN, DRY_GRASS, SOIL, WEEDS, GRIT, STONES, NEEDLES, LEAVES, SAND, ROCK, CLIFF, PEBBLES }

const GLOBALS := {
	&"ground_detail": RenderingServer.GLOBAL_VAR_TYPE_VEC4,
	&"ground_detail_frame": RenderingServer.GLOBAL_VAR_TYPE_MAT4,
	&"ground_detail_colour": RenderingServer.GLOBAL_VAR_TYPE_SAMPLER2DARRAY,
	&"ground_detail_shape": RenderingServer.GLOBAL_VAR_TYPE_SAMPLER2DARRAY,
}

const HEAD := """
global uniform vec4 ground_detail;       // strength, relief, rock on steep ground, share of the relief that snow leaves
global uniform mat4 ground_detail_frame; // world -> metres east, up and north of a place on the Earth, wrapped (WRAP)
global uniform sampler2DArray ground_detail_colour : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
global uniform sampler2DArray ground_detail_shape : filter_linear_mipmap, repeat_enable;
uniform sampler2D ground_classes : filter_nearest, repeat_disable; // the land-cover map of the tile

float gd_hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

// Smooth noise that repeats after `period` cells
float gd_noise(vec2 p, float period) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	vec4 h = vec4(gd_hash(mod(i, period)), gd_hash(mod(i + vec2(1.0, 0.0), period)),
			gd_hash(mod(i + vec2(0.0, 1.0), period)), gd_hash(mod(i + vec2(1.0, 1.0), period)));
	return mix(mix(h.x, h.y, f.x), mix(h.z, h.w, f.x), f.y);
}

struct GroundSample {
	vec4 colour; // rgb: relative to the photo (1 = as it is), a: height
	vec4 shape;  // xy: slope of the surface, z: roughness, w: occlusion
};

GroundSample gd_mix(GroundSample a, GroundSample b, float t) {
	return GroundSample(mix(a.colour, b.colour, t), mix(a.shape, b.shape, t));
}

GroundSample gd_read(vec2 uv, vec2 dx, vec2 dy, float layer) {
	vec4 c = textureGrad(ground_detail_colour, vec3(uv, layer), dx, dy);
	vec4 s = textureGrad(ground_detail_shape, vec3(uv, layer), dx, dy);
	return GroundSample(vec4(c.rgb / 0.2140, c.a), vec4(s.xy * 2.0 - 1.0, s.z, s.w));
}

// A scan of 2 m without a visible repeat: two places of it, chosen by noise, blended where they meet
GroundSample gd_layer(vec2 p, vec2 dx, vec2 dy, float layer) {
	float k = gd_noise(p / 2.0 + layer * 7.0, 512.0) * 8.0;
	float i = floor(k);
	vec2 o1 = sin(vec2(3.0, 7.0) * (i + layer)) * 0.5;
	vec2 o2 = sin(vec2(3.0, 7.0) * (i + 1.0 + layer)) * 0.5;
	if (k - i < 0.05 || k - i > 0.95) { // only one of them shows, whatever their heights
		return gd_read(p / 2.0 + (k - i < 0.5 ? o1 : o2), dx / 2.0, dy / 2.0, layer);
	}
	GroundSample a = gd_read(p / 2.0 + o1, dx / 2.0, dy / 2.0, layer);
	GroundSample b = gd_read(p / 2.0 + o2, dx / 2.0, dy / 2.0, layer);
	return gd_mix(a, b, smoothstep(0.2, 0.8, k - i - 0.15 * (a.colour.a - b.colour.a)));
}

// b over a by t, the higher of the two first
GroundSample gd_blend(GroundSample a, GroundSample b, float t) {
	float w = smoothstep(0.0, 1.0, clamp((t - 0.5) * 3.0 + 0.5 + (b.colour.a - a.colour.a) * 1.2 * (1.0 - abs(t * 2.0 - 1.0)), 0.0, 1.0));
	return gd_mix(a, b, w);
}

// How green the photo is (0..1), and how much it looks like bare rock: pale and without colour
float gd_green(vec3 c) {
	return smoothstep(0.02, 0.14, (2.0 * c.g - c.r - c.b) / (c.r + c.g + c.b + 0.004));
}
float gd_pale(vec3 c) {
	float sum = c.r + c.g + c.b + 0.004;
	return smoothstep(0.45, 0.85, sum) * (1.0 - smoothstep(0.10, 0.24, (c.r - c.b) / sum));
}

// The two surfaces of a land-cover class, and the share of the second one
void gd_surfaces(int kind, float green, float pale, float patches, float level, out float a, out float b, out float share) {
	a = 4.0; b = 3.0; share = smoothstep(0.35, 0.65, patches); // unknown: grit and weeds
	if (kind == 5 || kind == 2) { a = 1.0; b = 0.0; share = smoothstep(0.3, 0.7, green * 0.8 + patches * 0.4 - 0.1); }
	else if (kind == 4) { a = 1.0; b = 4.0; share = smoothstep(0.4, 0.7, patches * 0.7 + (1.0 - green) * 0.35); }
	else if (kind == 3) { a = 6.0; b = 1.0; share = smoothstep(0.5, 0.8, patches * 0.8 + (1.0 - green) * 0.3); }
	else if (kind == 6 || kind >= 12) { a = 2.0; b = 1.0; share = smoothstep(0.35, 0.8, green * 0.8 + patches * 0.35); }
	else if (kind == 7) { a = 8.0; b = 3.0; share = smoothstep(0.3, 0.7, green + patches * 0.4 - 0.1); }
	else if (kind == 8) { a = 4.0; b = 8.0; share = smoothstep(0.4, 0.7, patches); }
	else if (kind == 9) { a = 9.0; b = 5.0; share = smoothstep(0.45, 0.7, patches * 0.7 + green * 0.6); }
	else if (kind == 10) { a = 8.0; b = 11.0; share = smoothstep(0.72, 0.85, patches); }
	else if (kind == 1) { a = 11.0; b = 8.0; share = smoothstep(0.3, 0.7, patches); }
	// Rock shows through thin ground where the photo is pale, more so on slopes
	if (kind == 3 || kind == 4 || kind == 5 || kind == 0) {
		float rock = pale * (1.0 - green) * smoothstep(0.995, 0.97, level);
		if (rock > 0.35) { a = b == 0.0 ? 1.0 : b; b = 9.0; share = smoothstep(0.35, 0.75, rock + (patches - 0.5) * 0.3); }
	}
}
"""

## At the end of fragment(), before water and snow (GroundWeather) and the bounced light.
const FRAGMENT := """
	vec3 gd_map = vec3(-1.0);
	vec3 gd_tilt = vec3(0.0); // of the relief, in the world; added to NORMAL after the weather
	{
		vec3 gd_p = (ground_detail_frame * INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
		vec3 gd_dx = dFdx(gd_p);
		vec3 gd_dy = dFdy(gd_p);
		// (the coordinates start again somewhere)
		gd_dx -= WRAP * round(gd_dx / WRAP);
		gd_dy -= WRAP * round(gd_dy / WRAP);
		float gd_pixel = max(length(gd_dx), length(gd_dy));
		vec3 gd_n = normalize(mat3(INV_VIEW_MATRIX) * NORMAL);
		// The true slope: the mesh is rounded, its triangles are not
		vec3 gd_face = cross(dFdy(VERTEX), dFdx(VERTEX));
		float gd_size = dot(gd_face, gd_face);
		gd_face = gd_size > 1e-24 ? mat3(INV_VIEW_MATRIX) * gd_face / sqrt(gd_size) : gd_n;
		gd_face *= sign(gd_face.y + 1e-5);
		float gd_level = gd_face.y;

		// The class map has steps of a metre: noise frays them
		float gd_wide = gd_noise(gd_p.xz / 8.0, 128.0) * 0.6 + gd_noise(gd_p.xz / 2.0 + 31.0, 512.0) * 0.4;
		vec2 gd_fray = vec2(gd_noise(gd_p.xz * 2.0, 2048.0) + gd_noise(gd_p.xz * 8.0, 8192.0) * 0.5,
				gd_noise(gd_p.xz * 2.0 + 77.0, 2048.0) + gd_noise(gd_p.xz * 8.0 + 77.0, 8192.0) * 0.5) - 0.75;
		vec2 gd_uv = clamp(UV + gd_fray * 1.6 / vec2(textureSize(ground_classes, 0)), 0.0, 1.0);
		int gd_class = int(textureLod(ground_classes, gd_uv, 0.0).r * 255.0 + 0.5);
		vec3 gd_photo = ALBEDO;
		float gd_was_green = gd_green(gd_photo);
		float gd_was_pale = gd_pale(gd_photo);
		// The colour of the season goes softly from one class into the next
		vec3 gd_world = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
		vec3 gd_season = season_ground(ALBEDO, gd_class, gd_was_green, gd_was_pale, gd_wide, gd_world);
		vec2 gd_step = 1.5 / vec2(textureSize(ground_classes, 0));
		vec3 gd_sum = gd_season;
		for (int i = 0; i < 4; i++) {
			vec2 gd_to = gd_uv + gd_step * vec2(i < 2 ? 1.0 : -0.6, (i & 1) == 0 ? 0.6 : -1.0);
			int gd_there = int(textureLod(ground_classes, clamp(gd_to, 0.0, 1.0), 0.0).r * 255.0 + 0.5);
			gd_sum += gd_there == gd_class ? gd_season : season_ground(ALBEDO, gd_there, gd_was_green, gd_was_pale, gd_wide, gd_world);
		}
		ALBEDO = gd_sum / 5.0;
		float gd_now_green = gd_green(ALBEDO);

		if ((CAMERA_VISIBLE_LAYERS & MAP_LAYERu) != 0u) {
			// Seen from above by GroundCover: whole numbers, the colour (0..254, square root) and the class
			vec3 gd_c = floor(sqrt(clamp(ALBEDO, 0.0, 1.0)) * 254.0 + 0.5);
			gd_map = vec3(8.0) + gd_c * 8.0 + vec3(float(gd_class & 7), float((gd_class >> 3) & 7), floor(gd_was_pale * 7.0 + 0.5));
		} else if (ground_detail.x > 0.0) {
			float gd_near = 1.0 - smoothstep(0.25, 1.0, gd_pixel);
			// Steep ground is rock, unless something green holds on to it
			float gd_steep = 1.0 - gd_level + (gd_wide - 0.5) * 0.12;
			float gd_cliff = smoothstep(0.17, 0.27, gd_steep - gd_was_green * 0.12) * ground_detail.z;
			if (gd_class == 1 || gd_class == 7 || gd_class == 8 || gd_class == 11) {
				gd_cliff *= 0.0;
			}
			float gd_far = 1.0 - smoothstep(3.0, 12.0, gd_pixel);
			if (gd_near > 0.0 || gd_cliff * gd_far > 0.0) {
				GroundSample gd_g = GroundSample(vec4(1.0, 1.0, 1.0, 0.5), vec4(0.0, 0.0, 0.95, 1.0));
				if (gd_near > 0.0 && gd_cliff < 0.99) {
					float gd_a; float gd_b; float gd_share;
					gd_surfaces(gd_class, gd_now_green, gd_was_pale, gd_wide, gd_level, gd_a, gd_b, gd_share);
					if (gd_class == 1 || gd_class == 10) { // where the photo shows sand lie no pebbles, also where the tide uncovers it
						float gd_sum = gd_photo.r + gd_photo.g + gd_photo.b + 0.004;
						float gd_sand = smoothstep(0.3, 0.45, gd_sum) * smoothstep(0.05, 0.09, (gd_photo.r - gd_photo.b) / gd_sum);
						gd_share = gd_class == 1 ? max(gd_share, gd_sand) : gd_share * (1.0 - gd_sand);
					}
					vec2 gd_q = vec2(gd_p.x, -gd_p.z);
					vec2 gd_qx = vec2(gd_dx.x, -gd_dx.z);
					vec2 gd_qy = vec2(gd_dy.x, -gd_dy.z);
					GroundSample gd_here;
					if (gd_share < 0.18 || gd_share > 0.82) { // gd_blend would leave nothing of the other one
						gd_here = gd_layer(gd_q, gd_qx, gd_qy, gd_share < 0.5 ? gd_a : gd_b);
					} else {
						gd_here = gd_blend(gd_layer(gd_q, gd_qx, gd_qy, gd_a), gd_layer(gd_q, gd_qx, gd_qy, gd_b), gd_share);
					}
					// The same scan eight times as large gives the middle distance its grain
					vec4 gd_large = textureGrad(ground_detail_colour, vec3(gd_q / 16.0 + 0.37, gd_share > 0.5 ? gd_b : gd_a), gd_qx / 16.0, gd_qy / 16.0);
					gd_here.colour.rgb *= mix(vec3(1.0), gd_large.rgb / 0.2140, 0.55);
					gd_g = gd_mix(gd_g, gd_here, gd_near);
				}
				gd_tilt = vec3(gd_g.shape.x, 0.0, -gd_g.shape.y);
				if (gd_cliff > 0.0) {
					// Projected from the two sides: blocks of 16 m, faces of 4 m, and the grain of the stone
					vec2 gd_w = pow(abs(gd_face.xz) + 0.001, vec2(4.0));
					gd_w /= gd_w.x + gd_w.y;
					GroundSample gd_r = GroundSample(vec4(0.0), vec4(0.0));
					vec3 gd_lean = vec3(0.0);
					for (int i = 0; i < 2; i++) {
						float w = i == 0 ? gd_w.x : gd_w.y;
						if (w < 0.02) {
							continue;
						}
						vec2 q = i == 0 ? vec2(gd_p.z, -gd_p.y) : vec2(gd_p.x, -gd_p.y);
						vec2 qx = i == 0 ? vec2(gd_dx.z, -gd_dx.y) : vec2(gd_dx.x, -gd_dx.y);
						vec2 qy = i == 0 ? vec2(gd_dy.z, -gd_dy.y) : vec2(gd_dy.x, -gd_dy.y);
						GroundSample big = gd_read(q / 16.0 + 0.21, qx / 16.0, qy / 16.0, 10.0);
						GroundSample mid = gd_read(q / 4.0 + 0.63, qx / 4.0, qy / 4.0, gd_wide > 0.5 ? 9.0 : 10.0);
						GroundSample fine = gd_layer(q, qx, qy, 10.0);
						GroundSample s;
						s.colour = vec4(pow(big.colour.rgb, vec3(1.3)) * mix(vec3(1.0), mid.colour.rgb, 0.8) * mix(vec3(1.0), fine.colour.rgb, 0.7), big.colour.a);
						s.shape = vec4(big.shape.xy * 1.3 + mid.shape.xy * 0.8 + fine.shape.xy * 0.5, mid.shape.z, big.shape.w * mid.shape.w);
						gd_r.colour += s.colour * w;
						gd_r.shape += s.shape * w;
						gd_lean += w * (i == 0 ? vec3(0.0, s.shape.y, -s.shape.x) : vec3(s.shape.x, s.shape.y, 0.0));
					}
					float w = smoothstep(0.0, 1.0, clamp((gd_cliff - 0.5) * 2.0 + 0.5 + (gd_r.colour.a - 0.5) * 0.9 * (1.0 - abs(gd_cliff * 2.0 - 1.0)), 0.0, 1.0)) * gd_far;
					gd_g = gd_mix(gd_g, gd_r, w);
					gd_tilt = mix(gd_tilt, gd_lean, w);
					// The photo of a cliff is a few stretched pixels: more of the stone's grey, less of them
					float gd_grey = dot(ALBEDO, vec3(0.2126, 0.7152, 0.0722));
					ALBEDO = mix(ALBEDO, mix(ALBEDO, clamp(gd_grey, 0.10, 0.42) * vec3(1.08, 1.0, 0.9), 0.6), w);
				}
				gd_tilt *= ground_detail.y;
				ALBEDO = clamp(ALBEDO * mix(vec3(1.0), gd_g.colour.rgb, ground_detail.x), 0.0, 0.95);
				AO = mix(1.0, gd_g.shape.w, ground_detail.x);
				AO_LIGHT_AFFECT = 0.25;
				ROUGHNESS = mix(ROUGHNESS, clamp(gd_g.shape.z, 0.35, 1.0), ground_detail.x);
			}
		}
	}
"""

## After the weather: puddles are smooth, snow is.
const RELIEF := """
	{
		float gd_left = smoothstep(0.03, 0.3, ROUGHNESS) * ground_detail.w;
		NORMAL = normalize(NORMAL + mat3(VIEW_MATRIX) * gd_tilt * gd_left);
	}
"""


## Last of all: nothing may be added to the map's numbers.
const MAP := """
	if (gd_map.x >= 0.0) {
		ALBEDO = vec3(0.0);
		SPECULAR = 0.0;
		METALLIC = 0.0;
		EMISSION = gd_map;
	}
"""


static func detail() -> SurfaceShader.Lines:
	return SurfaceShader.Lines.new(SeasonShaders.HEAD + SeasonShaders.GROUND + HEAD, "",
			FRAGMENT.replace("MAP_LAYERu", "%du" % MAP_LAYER).replace("WRAP", "%.1f" % WRAP))


static func relief() -> SurfaceShader.Lines:
	return SurfaceShader.Lines.new("", "", RELIEF)


static func map() -> SurfaceShader.Lines:
	return SurfaceShader.Lines.new("", "", MAP)
