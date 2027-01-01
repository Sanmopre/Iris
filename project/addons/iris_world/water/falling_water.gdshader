shader_type spatial;
// Water that runs down the spillway of a dam (InlandWater, on the surfaces of the tiles whose material is "falling_water").
// The tile says where the water is: UV * 8 = (metres across the opening + 10 + 100 * percent, 10 * seconds since the gate). The
// openings with a percent below the discharge run. As the pattern lives in seconds, the water draws out as it falls faster, and
// piles up where the basin slows it down. Opaque with holes, so that it lies in the haze like the dam.
render_mode cull_disabled;

#include "res://addons/iris_ir/shaders/ir_seen.gdshaderinc"

uniform int ir_row = 0; // of falling water (IRMaterials)

/// Share of the openings that run, 0 to 1.
uniform float discharge : hint_range(0.0, 1.0) = 0.4;
/// Seconds on the clock that several computers share; negative: TIME.
uniform float shared_time = -1.0;
uniform vec3 foam_colour : source_color = vec3(0.84, 0.88, 0.89);
uniform vec3 clear_colour : source_color = vec3(0.36, 0.47, 0.45);
uniform sampler2D normal1tex : filter_linear_mipmap_anisotropic, repeat_enable, hint_normal;

varying flat float closed;
varying vec2 place; // metres across, seconds since the gate
varying float white;

void vertex() {
	float across = UV.x * 8.0;
	float percent = floor(across / 100.0);
	closed = percent >= discharge * 100.0 ? 1.0 : 0.0;
	place = vec2(across - percent * 100.0 + percent * 1.37, UV.y * 0.8);
	white = COLOR.r;
}

void fragment() {
	float t = shared_time < 0.0 ? TIME : shared_time;
	vec2 dx = dFdx(place);
	vec2 dy = dFdy(place);
	if (closed > 0.5) {
		discard;
	}
	// Threads: long along the fall, narrow across it. The bigger ones are slower than the water, as surges are
	vec2 p1 = vec2(place.x / 2.6, (place.y - t) / 2.3);
	vec2 p2 = vec2(place.x / 7.5 + 0.3, (place.y - t * 0.9) / 5.0);
	vec2 p3 = vec2(place.x / 21.0 + 0.7, (place.y - t * 0.8) / 9.0);
	vec2 n1 = textureGrad(normal1tex, p1, dx / vec2(2.6, 2.3), dy / vec2(2.6, 2.3)).xy - 0.5;
	vec2 n2 = textureGrad(normal1tex, p2, dx / vec2(7.5, 5.0), dy / vec2(7.5, 5.0)).xy - 0.5;
	vec2 n3 = textureGrad(normal1tex, p3, dx / vec2(21.0, 9.0), dy / vec2(21.0, 9.0)).xy - 0.5;
	float threads = n1.x * 1.6 + n2.x * 2.2 + n2.y * 1.2 + n3.x * 1.6 + n3.y * 1.6;
	float torn = smoothstep(0.5, 1.6, place.y); // a smooth sheet under the gate, then it tears
	float foam = clamp(mix(0.42, 0.70, white) + threads * mix(0.35, 1.0, torn), 0.0, 1.0);
	if (foam < 0.40 * torn) {
		discard; // the chute is seen between the threads
	}
	foam = smoothstep(0.25, 0.95, foam);
	ALBEDO = mix(clear_colour, foam_colour, foam) * (0.80 + 0.35 * clamp(0.5 + threads, 0.0, 1.0));
	ROUGHNESS = mix(0.15, 0.85, foam);
	SPECULAR = 0.4;
	BACKLIGHT = vec3(0.25) * foam;
	// what is too fine to see is not in the mipmaps either: no sparkle from afar
	vec3 side = normalize(dFdx(VERTEX) * dy.y - dFdy(VERTEX) * dx.y + 1e-9);
	NORMAL = normalize(NORMAL + side * (n1.x * 0.9 + n2.x * 0.9));
	INFRARED_SURFACE(ir_row, 0.6 * (0.5 - foam))
}
