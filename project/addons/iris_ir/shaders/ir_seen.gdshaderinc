// How smoke, steam, dust, spray, flames and other translucent things show to an infrared camera (IRSensor). They have no thermal
// twin (IRScene): their own shader draws them for both kinds of camera, so they are where they are seen and move alike.
//
// Two steps for a new effect:
// 1. In its shader: #include "res://addons/iris_ir/shaders/ir_seen.gdshaderinc", and ONE of these as the last line of fragment():
//      INFRARED(at, lwir, mwir, kelvin)   what is mixed in (blend_mix): `at` its place (view space: VERTEX, or where the cloud is
//                                         met), lwir and mwir how thick it is in the two bands against what the eye sees (1: as
//                                         thick; 0.06: nearly clear), kelvin how much warmer than the air it is.
//      INFRARED_FLAME(at, cover, kelvin)  what glows (unshaded, blend_add or blend_premul_alpha): cover its emissivity, 0 to 1,
//                                         kelvin its temperature.
//      INFRARED_SURFACE(row, kelvin)      solid things that have no twin because nothing but their shader knows where they are (grass), or
//                                         that only their shader can draw (falling water): row of their material (IRMaterials.row_of()),
//                                         kelvin added. Without the shadows of the sun.
//      INFRARED_WATER(row, rough, glint)  open water whose waves only its shader knows: it mirrors the cold sky by the waves' normals (NORMAL).
//                                         rough: 0 to 1, foam 1; glint: a varying float, the sun's mirror image for light() (ir_sun_glint()).
//      INFRARED_NOTHING                   what infrared cameras do not see (lamps, glare). The same as leaving the effect out of
//                                         the layer below, but said aloud.
// 2. Its node's `layers`: IrisFx.EFFECT_LAYERS. That layer is drawn by infrared cameras and gets no twin.
//    Solid things (the SURFACE and WATER kinds) say #define IR_SOLID before the #include: without the depth texture they stay opaque.
//    A surface of the tiles instead gets the meta "ir_seen" on its material: its twin then wears the same material.
//
// How thick: what the eye sees is light scattered by grains; in the infrared, grains much smaller than the wavelength are as good as
// gone. Smoke 0.05 to 0.1 (LWIR), 0.15 to 0.3 (MWIR); dust 0.5; drops of water (steam, spray, fog) 0.7 to 1; ice trails 0.5.
// The macros below need LF line ends, on Windows too (.gitattributes).
#ifndef IR_SEEN
#define IR_SEEN

#include "res://addons/iris_ir/shaders/ir_common.gdshaderinc"

#ifndef IR_SOLID
uniform sampler2D ir_behind : hint_depth_texture, filter_nearest, repeat_disable;
#endif

// An infrared camera sees the layer of the twins and not the ordinary ones.
#define IR_CAMERA ((CAMERA_VISIBLE_LAYERS & 0x01000001u) == 0x01000000u)

// The share of a signal that is left after a way through the air.
float ir_left(float i_way, vec2 i_air) {
	return exp(-i_air.x * i_way - i_air.y * sqrt(i_way * 0.001));
}

#ifndef IR_SOLID
// (Names with i_: Godot takes a local name for the uniform of the same name in the shader that includes this.)
// What a cloud of `kelvin` over the air's temperature, or of the temperature `kelvin` when `flame`, adds to the picture: rgb as the twins
// write it (radiance less the air's, emissivity, temperature less the air's). The camera's image chain weakens every
// pixel by the air as far as what is behind it; here that is set right for what is nearer.
vec3 ir_signal(uint i_layers, sampler2D i_behind, vec2 i_uv, mat4 i_unproject, mat4 i_to_world, vec3 at, float kelvin, bool i_flame) {
	int i_slot = int((i_layers >> IR_BAND_SHIFT) & 7u);
	vec4 i_sky = texelFetch(ir_bands, ivec2(i_slot, 0), 0);
	vec4 i_band = texelFetch(ir_bands, ivec2(i_slot, 1), 0);
	vec2 i_air = texelFetch(ir_bands, ivec2(i_slot, 2), 0).xy;
	float i_height = dot((i_to_world * vec4(at, 1.0)).xyz, ir_up.xyz) + ir_up.w;
	float t = i_flame ? kelvin : ir_air.x - 0.0065 * clamp(i_height, 0.0, 11000.0) + kelvin;
	float i_depth = texture(i_behind, i_uv).r;
	float i_there = 0.0;
	if (i_depth > 0.0) {
		vec4 p = i_unproject * vec4(i_uv * 2.0 - 1.0, i_depth, 1.0);
		i_there = length(p.xyz / p.w);
	}
	float i_right = min(ir_left(length(at), i_air) / max(ir_left(i_there, i_air), 1e-6), 1000.0);
	return vec3(clamp((ir_planck(t, i_band.x, i_band.y) - i_sky.x) * i_right, -60000.0, 60000.0), 1.0, t - ir_air.x);
}

#endif

// How much warmer than the air bare ground in the open is (K): for what is blown up from it.
float ir_ground_warmth() {
	return ir_north.w;
}

bool ir_is_mwir(uint i_layers) {
	return texelFetch(ir_bands, ivec2(int((i_layers >> IR_BAND_SHIFT) & 7u), 1), 0).z > 0.5;
}

#define INFRARED(at, lwir, mwir, kelvin) \
	if (IR_CAMERA) { \
		ALPHA = 1.0 - pow(1.0 - clamp(ALPHA, 0.0, 0.9995), ir_is_mwir(CAMERA_VISIBLE_LAYERS) ? (mwir) : (lwir)); \
		ALBEDO = vec3(0.0); \
		BACKLIGHT = vec3(0.0); \
		EMISSION = ir_signal(CAMERA_VISIBLE_LAYERS, ir_behind, SCREEN_UV, INV_PROJECTION_MATRIX, INV_VIEW_MATRIX, at, kelvin, false); \
	}

// (added light: Godot multiplies the colour by ALPHA, and adds ALPHA * ALPHA to the picture's)
#define INFRARED_FLAME(at, cover, kelvin) \
	if (IR_CAMERA) { \
		float ir_cover = clamp(cover, 0.0, 1.0); \
		if (ir_cover < 0.003) { discard; } \
		ALPHA = sqrt(ir_cover); \
		ALBEDO = ALPHA * ir_signal(CAMERA_VISIBLE_LAYERS, ir_behind, SCREEN_UV, INV_PROJECTION_MATRIX, INV_VIEW_MATRIX, at, kelvin, true); \
	}

#define INFRARED_FLAME_PREMUL(at, cover, kelvin) \
	if (IR_CAMERA) { \
		ALPHA = clamp(cover, 0.0, 1.0); \
		ALBEDO = ALPHA * ir_signal(CAMERA_VISIBLE_LAYERS, ir_behind, SCREEN_UV, INV_PROJECTION_MATRIX, INV_VIEW_MATRIX, at, kelvin, true); \
	}

// A solid surface: temperature in the open from the thermal model, the sky in it.
vec3 ir_face(uint i_layers, int row, vec3 n, float kelvin) {
	int i_slot = int((i_layers >> IR_BAND_SHIFT) & 7u);
	vec4 i_sky = texelFetch(ir_bands, ivec2(i_slot, 0), 0);
	vec4 i_band = texelFetch(ir_bands, ivec2(i_slot, 1), 0);
	vec4 i_props = texelFetch(ir_table, ivec2(IR_BINS, row), 0);
	float i_eps = i_band.z > 0.5 ? i_props.y : i_props.x;
	vec2 i_both = ir_state(row, n);
	// (by day: as much in the sun as in the shade of its own kind)
	float t = mix(i_both.y, i_both.x, mix(0.5, ir_sun.w, smoothstep(0.1, 0.7, ir_sun.w))) + kelvin;
	float i_above = mix(i_sky.x, ir_sky(0.6, i_sky), 0.5 * (1.0 + dot(n, ir_up.xyz)));
	return vec3(i_eps * ir_planck(t, i_band.x, i_band.y) + (1.0 - i_eps) * i_above - i_sky.x, i_eps, t - ir_air.x);
}

#define INFRARED_SURFACE(row, kelvin) \
	if (IR_CAMERA) { \
		ALBEDO = vec3(0.0); \
		BACKLIGHT = vec3(0.0); \
		SPECULAR = 0.0; \
		EMISSION = ir_face(CAMERA_VISIBLE_LAYERS, row, normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz), kelvin); \
	}

// Open water. n: its normal, v: to the camera (world). xyz as above, w: how much of the sun it mirrors towards the camera.
vec4 ir_open_water(uint i_layers, int row, vec3 n, vec3 v, float rough) {
	int i_slot = int((i_layers >> IR_BAND_SHIFT) & 7u);
	vec4 i_sky = texelFetch(ir_bands, ivec2(i_slot, 0), 0);
	vec4 i_band = texelFetch(ir_bands, ivec2(i_slot, 1), 0);
	vec4 i_props = texelFetch(ir_table, ivec2(IR_BINS, row), 0);
	vec2 i_both = ir_state(row, ir_up.xyz);
	float t = mix(i_both.y, i_both.x, 0.5);
	float i_least = 1.0 - (i_band.z > 0.5 ? i_props.y : i_props.x);
	float i_steep = pow(1.0 - clamp(dot(n, v), 0.0, 1.0), 5.0) * mix(1.0, 0.15, rough); // (Schlick)
	float i_mirror = i_least + (1.0 - i_least) * i_steep;
	float i_above = mix(ir_sky(max(dot(reflect(-v, n), ir_up.xyz), 0.03), i_sky), ir_sky(0.6, i_sky), rough);
	return vec4((1.0 - i_mirror) * ir_planck(t, i_band.x, i_band.y) + i_mirror * i_above - i_sky.x, 1.0 - i_mirror, t - ir_air.x, i_mirror * i_sky.w);
}

#define INFRARED_WATER(row, rough, glint) \
	glint = -1.0; \
	if (IR_CAMERA) { \
		ALBEDO = vec3(0.0); \
		SPECULAR = 0.0; \
		vec4 ir_out = ir_open_water(CAMERA_VISIBLE_LAYERS, row, normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz), \
				normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz), rough); \
		EMISSION = ir_out.xyz; \
		glint = ir_out.w; \
	}

// For light(): the sun in the water, to add to SPECULAR_LIGHT. Directions in view space.
vec3 ir_sun_glint(float glint, vec3 n, vec3 to_light, vec3 v, float rough) {
	float i_half = max(dot(n, normalize(to_light + v)), 0.0);
	float i_a2 = max(pow(rough, 4.0), 1.6e-5);
	float i_d = i_half * i_half * (i_a2 - 1.0) + 1.0;
	return vec3(dot(n, to_light) > 0.0 ? glint * i_a2 / (3.14159265 * i_d * i_d) / (4.0 * max(dot(n, v), 0.05)) : 0.0, 0.0, 0.0);
}

#define INFRARED_NOTHING if (IR_CAMERA) { discard; }

#endif
