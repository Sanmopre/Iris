// What every infrared shader shares (also mirrored in common.comp for the compositor): the tables of the thermal model and
// of the bands, radiance, the sky. The globals stand in project.godot, or are added by IRTwinShader.register_globals().
#ifndef IR_COMMON
#define IR_COMMON

global uniform sampler2D ir_table : filter_nearest;   // [material row][orientation bin] (T_sun, T_shade); BINS: props
global uniform sampler2D ir_classes : filter_nearest; // land-cover class -> material row
global uniform vec4 ir_up;     // world up; w: height of the engine's origin over the ground (m)
global uniform vec4 ir_north;  // world north
global uniform vec4 ir_sun;    // xyz world direction to the sun; w: weight of the sunlit history where no shadow is known
global uniform vec4 ir_air;    // T_air (K), T_cloud (K), cloud cover, texture detail
// One column per band in use. Row 0: B(T_air), B(T_cloud), sky emissivity at the zenith, solar irradiance in band (W/m2);
// row 1: lo, hi (um), 1 for MWIR; row 2: extinction of the air at the ground (1/m), absorption by lines (per sqrt(km))
global uniform sampler2D ir_bands : filter_nearest;

const int IR_BINS = 17;
const uint IR_BAND_SHIFT = 25u; // IRScene.BAND_SHIFT

float ir_planck(float t, float lo, float hi) {
	float dl = (hi - lo) / 12.0;
	float s = 0.0;
	for (int i = 0; i < 12; i++) {
		float l = lo + (float(i) + 0.5) * dl;
		float x = 14387.77 / (l * max(t, 1.0));
		s += x < 80.0 ? 1.191042e8 / (l * l * l * l * l * (exp(x) - 1.0)) : 0.0;
	}
	return s * dl;
}

float ir_sky(float sin_el, vec4 sky) {
	float s = max(sin_el, 0.03);
	float eps = 1.0 - pow(1.0 - sky.z, 1.0 / s);
	float clear_sky = eps * sky.x;
	float cloudy = clear_sky + (1.0 - eps) * 0.97 * sky.y;
	return mix(clear_sky, cloudy, ir_air.z);
}

vec2 ir_fetch(int row, int bin) {
	return texelFetch(ir_table, ivec2(bin, row), 0).rg;
}

// (T_sun, T_shade) for a world normal
vec2 ir_state(int row, vec3 n) {
	float cz = clamp(dot(n, ir_up.xyz), -1.0, 1.0);
	float tilt = degrees(acos(cz));
	vec3 east = normalize(cross(ir_north.xyz, ir_up.xyz));
	float az = mod(degrees(atan(dot(n, east), dot(n, ir_north.xyz))) + 360.0, 360.0);
	float f = az / 45.0;
	int i0 = int(floor(f)) % 8;
	int i1 = (i0 + 1) % 8;
	float w = fract(f);
	vec2 flat_t = ir_fetch(row, 0);
	vec2 s45 = mix(ir_fetch(row, 1 + i0), ir_fetch(row, 1 + i1), w);
	vec2 s90 = mix(ir_fetch(row, 9 + i0), ir_fetch(row, 9 + i1), w);
	return tilt < 45.0 ? mix(flat_t, s45, tilt / 45.0) : mix(s45, s90, clamp((tilt - 45.0) / 45.0, 0.0, 1.0));
}

#endif
