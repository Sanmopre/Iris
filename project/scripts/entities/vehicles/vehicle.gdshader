shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;
// Paint, trim, tyres, lamps and number plates of a vehicle of Iris' own: see vehicle_move.gdshaderinc.
#include "vehicle_move.gdshaderinc"
#include "vehicle_lamps.gdshaderinc"
#include "../effects/wet_surface.gdshaderinc"

uniform sampler2D glyphs : filter_linear_mipmap_anisotropic, repeat_disable; // 0-9 A-Z in a row
uniform sampler2D livery : source_color, filter_linear_mipmap_anisotropic, repeat_disable; // upper half: the left side as seen, lower half: the right side
uniform bool has_livery = false;
uniform vec2 body_size = vec2(4.5, 1.5); // length, height

varying vec3 rest;
varying vec3 rest_normal;
varying flat int kind;
varying float looks_up;

void vertex() {
	int part = int(UV2.x * 255.0 + 0.5);
	kind = int(UV2.y * 255.0 + 0.5);
	rest = VERTEX;
	rest_normal = NORMAL;
	vehicle_move(VERTEX, NORMAL, part);
	looks_up = (part >= 8 && part < 24) || kind == KIND_INTERIOR || rest.y < 0.45 ? 0.0 : NORMAL.y;
	VERTEX.y += vehicle_snow_height(looks_up, snowed);
}

float hash(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.x + p.y) * p.z);
}

float value_noise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash(i), hash(i + vec3(1, 0, 0)), f.x), mix(hash(i + vec3(0, 1, 0)), hash(i + vec3(1, 1, 0)), f.x), f.y),
			mix(mix(hash(i + vec3(0, 0, 1)), hash(i + vec3(1, 0, 1)), f.x), mix(hash(i + vec3(0, 1, 1)), hash(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

float glyph(int code, vec2 at, vec2 dx, vec2 dy) {
	if (code >= 36 || at.x < 0.0 || at.x > 1.0 || at.y < 0.0 || at.y > 1.0) {
		return 0.0;
	}
	vec2 cell = vec2(1.0 / 36.0, 1.0);
	return textureGrad(glyphs, (vec2(float(code) + clamp(at.x, 0.03, 0.97), 1.0 - at.y)) * cell, dx * cell, dy * cell).r;
}

// A Spanish plate (its blue band is in the mesh): four digits, three letters
vec3 number_plate(vec2 uv) {
	const float scale = 7.45 / 0.865;
	float x = (uv.x - 0.11) * scale;
	bool gap = x > 4.0 && x < 4.45;
	x -= x >= 4.45 ? 0.45 : 0.0;
	int i = clamp(int(floor(x)), 0, 6);
	int code = (i < 4 ? marks.x >> (6 * i) : marks.y >> (6 * (i - 4))) & 63;
	vec2 at = vec2(fract(x), (uv.y - 0.14) / 0.72);
	vec2 dx = vec2(dFdx(uv.x) * scale, dFdx(uv.y) / 0.72);
	vec2 dy = vec2(dFdy(uv.x) * scale, dFdy(uv.y) / 0.72);
	float ink = gap || x < 0.0 || x >= 7.0 ? 0.0 : glyph(code, at, dx, dy);
	return mix(vec3(0.72), vec3(0.012), ink);
}

void fragment() {
	vec3 colour = COLOR.rgb * COLOR.rgb;
	float metal = UV.x;
	float rough = UV.y;
	float occlusion = COLOR.a;
	vec3 glow = vec3(0.0);
	float burnt = stance.y;
	if (kind == KIND_PAINT) {
		colour = paint.rgb;
		if (has_livery) {
			// The picture of each side, as seen from that side; the front and the rear take its ends
			bool left = rest.x > 0.0;
			float u = 0.5 + (left ? -rest.z : rest.z) / body_size.x;
			float v = 1.0 - clamp(rest.y / body_size.y, 0.0, 1.0);
			vec4 l = texture(livery, vec2(clamp(u, 0.002, 0.998), (left ? 0.0 : 0.5) + 0.5 * clamp(v, 0.004, 0.996)));
			colour = mix(colour, l.rgb, l.a * smoothstep(0.35, 0.6, abs(rest_normal.x)));
		}
		metal = paint.w * 0.55;
		rough = mix(0.34, 0.3, paint.w);
		// Metal flakes: the paint is lighter where it is looked at squarely
		float facing = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
		colour *= mix(1.0, 0.72 + 0.5 * facing * facing, paint.w);
		CLEARCOAT = 1.0 - burnt;
		CLEARCOAT_ROUGHNESS = 0.04;
	} else if (kind == KIND_PLATE) {
		colour = number_plate(UV);
		metal = 0.0;
		rough = 0.35;
	} else if (kind == KIND_DISPLAY) {
		// Amber dots
		vec2 at = UV * vec2(4.6, 1.0) - vec2(0.3, 0.12);
		at.y /= 0.76;
		int i = int(floor(at.x));
		float lit = i >= 0 && i < 4 ? glyph((marks.z >> (6 * i)) & 63, vec2(fract(at.x), at.y), dFdx(at), dFdy(at)) : 0.0;
		colour = vec3(0.012);
		glow = vec3(1.0, 0.45, 0.04) * lit * clamp(1500.0 * vehicle_light.x, 0.7, 3.0) * (1.0 - burnt);
	} else if (kind == KIND_GLASS) {
		// Panes seen from afar, or without an interior behind them
		colour = vec3(0.012, 0.014, 0.015);
		metal = 0.0;
		rough = 0.06;
		SPECULAR = 0.6;
	} else if (kind == KIND_INTERIOR && (marks.w >> 15 & 1) == 1) {
		glow = colour * clamp(60.0 * vehicle_light.x, 0.0, 0.9) * vec3(1.0, 0.86, 0.66);
	} else if (kind >= KIND_LAMP) {
		metal = min(metal, 0.4);
		if (lamp_lit(kind)) {
			vec3 level = LAMP_LEVEL[kind - 10];
			float facing = kind == 10 || kind == 11 ? mix(0.15, 1.0, pow(clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.0)) : 1.0;
			glow = LAMP_COLOUR[kind - 10] * clamp(level.x * vehicle_light.x, level.y, level.z) * facing * (1.0 - burnt);
		}
	}
	float pixel = length(fwidth(rest));
	bool outside = kind != KIND_INTERIOR && kind != KIND_DISPLAY;
	if (kind < KIND_LAMP && outside && max(stance.w, weathered.z) > 0.0) {
		float n = value_noise(rest * vec3(9.0, 14.0, 5.0)) * 0.6 + value_noise(rest * vec3(31.0, 43.0, 23.0)) * 0.4;
		float plate = kind == KIND_PLATE ? 0.3 : 1.0;
		// Dust: a thin veil on all of it, thicker on what looks up and at the rear
		float dust = weathered.z * plate * (0.16 + 0.4 * smoothstep(0.1, 0.9, looks_up) + 0.3 * smoothstep(0.3, 0.9, -rest_normal.z) + 0.25 * smoothstep(0.9, 0.3, rest.y));
		dust = clamp(dust * (0.45 + 1.1 * n), 0.0, 0.8) * (1.0 - 0.6 * weathered.x);
		colour = mix(colour, vec3(0.33, 0.275, 0.20), dust);
		rough = mix(rough, 0.92, dust);
		metal *= 1.0 - dust;
		CLEARCOAT *= 1.0 - dust;
		// Mud and splashes: along the sills, and in fans behind the wheels
		float low = smoothstep(0.62, 0.22, rest.y + (n - 0.5) * 0.25);
		for (int i = 0; i < 4; i++) {
			vec3 hub = part_pivot[8 + i];
			vec2 from = rest.zy - hub.zy;
			if (from.x < 0.15 && rest.x * hub.x > 0.0) {
				float far = length(from * vec2(0.8, 1.0));
				low = max(low, smoothstep(1.35, 0.3, far) * smoothstep(1.0, 0.35, rest.y));
			}
		}
		low = max(low, smoothstep(0.35, 0.95, -rest_normal.z) * smoothstep(1.3, 0.4, rest.y) * 0.7); // the rear sucks it in
		// A film below, specks above it
		float specks = value_noise(rest * vec3(70.0, 82.0, 64.0)) * 0.55 + n * 0.6;
		float film = clamp(stance.w * low * (0.6 + 1.2 * n), 0.0, 1.0) * 0.85;
		float cake = smoothstep(1.02 - 0.85 * stance.w * low, 1.1 - 0.8 * stance.w * low, specks) * step(0.02, stance.w * low);
		float mud = clamp(max(film, cake), 0.0, 0.96) * plate;
		vec3 earth = mix(vec3(0.15, 0.115, 0.078), vec3(0.075, 0.056, 0.038), weathered.x) * (0.8 + 0.4 * n);
		colour = mix(colour, earth, mud);
		rough = mix(rough, mix(0.93, 0.5, weathered.x), mud);
		metal *= 1.0 - mud;
		CLEARCOAT *= 1.0 - mud;
	}
	if (weathered.x > 0.02 && outside) {
		// Water: a film that closes the pores of tyres and trim, and drops that stand on the paint and run down it
		float wet = weathered.x * smoothstep(-0.7, 0.0, rest_normal.y);
		float pores = smoothstep(0.4, 0.8, rough) * (1.0 - CLEARCOAT);
		colour *= mix(1.0, 0.62, pores * wet);
		colour *= 1.0 - 0.1 * wet;
		rough = mix(rough, min(rough, 0.2), wet * 0.75);
		CLEARCOAT = max(CLEARCOAT, 0.55 * wet);
		CLEARCOAT_ROUGHNESS = mix(0.16, 0.03, wet);
		vec4 drop = wet_drops(rest, rest_normal, wet, weathered.y, pixel);
		if (drop.w > 0.0) {
			NORMAL = normalize(NORMAL + (VIEW_MATRIX * vec4(mat3(MODEL_MATRIX) * drop.xyz, 0.0)).xyz);
			rough = mix(rough, 0.05, drop.w);
			colour *= 1.0 - 0.12 * drop.w;
			metal *= 1.0 - 0.7 * drop.w;
		}
	}
	if (burnt > 0.0) {
		float n = value_noise(rest * 7.0) * 0.7 + value_noise(rest * 29.0) * 0.3;
		float b = smoothstep(1.0 - burnt * 1.3, 1.25 - burnt * 1.25, n);
		vec3 soot = mix(vec3(0.012), vec3(0.17, 0.075, 0.035), smoothstep(0.55, 0.75, n) * 0.7);
		colour = mix(colour, soot, b);
		rough = mix(rough, 0.95, b);
		metal *= 1.0 - b;
	}
	float snow = vehicle_snow(rest, FRONT_FACING ? looks_up : 0.0, snowed);
	if (snow > 0.0) {
		colour = mix(colour, vec3(0.86, 0.875, 0.9), snow);
		rough = mix(rough, 0.85, snow);
		metal *= 1.0 - snow;
		occlusion = mix(occlusion, 1.0, snow);
		CLEARCOAT *= 1.0 - snow;
	}
	ALBEDO = colour;
	METALLIC = metal;
	ROUGHNESS = rough;
	EMISSION = glow;
	AO = occlusion;
	AO_LIGHT_AFFECT = 0.25;
}
