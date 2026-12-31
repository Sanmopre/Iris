shader_type canvas_item;
// The light that lamps throw on level ground, seen from above (night/light_pools.gd): one instance per lamp, four quads in it,
// one for each square of the map. rgb adds up the light, and the alpha the light times the height of the lamp, so that a
// surface can tell whether it is below its lamps.
render_mode blend_add, unshaded, skip_vertex_transform;

#include "night_light_areas.gdshaderinc"

uniform mat4 to_map = mat4(1.0);   // of the lamps' coordinates: metres from the middle of the map
uniform mat4 to_world = mat4(1.0); // map -> world, for the areas
uniform float map_size = 4096.0;   // pixels, all four squares
uniform float first_half = 384.0;
uniform float base = 400.0;
uniform vec3 color = vec3(1.0);
uniform float brightness = 1.0;
// Lamps that have a real light: these are left out
const int MOST_REAL = 256;
uniform int real_count = 0;
uniform vec4 real_lamps[MOST_REAL];

varying vec2 v_at;      // metres from the lamp, in heights of the lamp
varying flat vec2 v_low;     // corners of the square (pixels)
varying flat vec2 v_high;
varying flat float v_light;
varying flat float v_head;

void vertex() {
	// VERTEX.x = corner + 10 * square; INSTANCE_CUSTOM: place of the lamp, height above its street + 64 * brightness in 63rds
	float square = floor((VERTEX.x + 5.0) / 10.0);
	vec2 corner = vec2(VERTEX.x - square * 10.0, VERTEX.y);
	vec3 p = (to_map * vec4(INSTANCE_CUSTOM.xyz, 1.0)).xyz;
	float height = mod(INSTANCE_CUSTOM.w, 64.0);
	float own = floor(INSTANCE_CUSTOM.w / 64.0) / 63.0;
	float half_size = first_half * pow(4.0, square);
	float side = map_size * 0.5;
	float texel = 2.0 * half_size / side;
	// What is smaller than a pixel of the map is drawn wider and dimmer: the light stays the same
	float wide = sqrt(height * height + texel * texel);
	v_light = own * brightness * (height * height) / (wide * wide) * light_area_level((to_world * vec4(p, 1.0)).xyz);
	for (int i = 0; i < min(real_count, MOST_REAL); i++) {
		vec3 d = real_lamps[i].xyz - p;
		if (dot(d, d) < 0.25) {
			v_light = 0.0;
		}
	}
	v_head = max(p.y + base, 1.0);
	v_at = corner * 4.0;
	vec2 low = vec2(mod(square, 2.0), floor(square * 0.5)) * side;
	v_low = low;
	v_high = low + side;
	vec2 middle = (p.xz / half_size * 0.5 + 0.5) * side;
	float reach = 4.0 * wide / texel;
	if (v_light <= 0.0 || any(lessThan(middle, vec2(-reach))) || any(greaterThan(middle, vec2(side + reach)))) {
		reach = 0.0;
		middle = vec2(-10.0);
	}
	VERTEX = low + middle + corner * reach;
}

void fragment() {
	if (any(lessThan(FRAGCOORD.xy, v_low)) || any(greaterThanEqual(FRAGCOORD.xy, v_high))) {
		discard;
	}
	float r2 = dot(v_at, v_at);
	// The light of a lamp of the same strength to all sides below, on level ground: cos / distance^2; nothing at the edge
	float light = v_light * pow(1.0 + r2, -1.5) * smoothstep(16.0, 7.0, r2);
	vec3 c = color * light;
	// blend_add multiplies the colour by the alpha, and adds the alpha times itself
	float a = sqrt(max((c.r + c.g + c.b) * v_head, 1e-8));
	COLOR = vec4(c / a, a);
}
