// The movement of the animals (tools/animals/make_animals.py): legs that walk, a neck that bends to the grass, a tail, wings. The visible
// shader and its infrared twin share it. The mesh says in UV which part a vertex belongs to and how far it follows it, in UV2.x how far
// along the part it is. Wildlife fills in INSTANCE_CUSTOM:
//   x  where in its step, or in the beat of its wings, the animal is (radians)
//   y  0 standing .. 1 walking; a flying bird: how far the wings go up and down (radians)
//   z  0 head up .. 1 mouth in the grass (under 1), plus 2 * the swing of the tail in 64 steps
//   w  what makes this one different, 0..1
// Model axes: -Z forward, +Y up.

#define IR_MOVE animal_move(VERTEX, NORMAL, UV, UV2, INSTANCE_CUSTOM)

uniform vec3 pivot[9];    // of the parts
uniform vec3 knee[5];     // of the legs, 1..4
uniform vec3 skull;       // where the neck ends
uniform vec3 graze = vec3(1.0, 0.0, 1.0); // bend of the neck, of the skull (radians), stretch of the neck
uniform float stride = 0.45;              // swing of a leg (radians)
uniform float beat = 0.0;                 // > 0: a flying bird

const float GAIT[5] = float[5](0.0, 0.0, 3.14159, 4.3, 1.2); // a walk: the four feet one after the other

vec3 animal_turn_x(vec3 v, float a) { // forward goes down
	float c = cos(a), s = sin(a);
	return vec3(v.x, v.y * c + v.z * s, v.z * c - v.y * s);
}

vec3 animal_turn_z(vec3 v, float a) {
	float c = cos(a), s = sin(a);
	return vec3(v.x * c - v.y * s, v.x * s + v.y * c, v.z);
}

void animal_move(inout vec3 p, inout vec3 n, vec2 uv, vec2 uv2, vec4 custom) {
	int part = int(uv.x + 0.5);
	float follow = uv.y;
	float down = fract(custom.z * 0.5) * 2.0;
	float swing = floor(custom.z * 0.5) / 32.0 - 1.0;
	if (part >= 1 && part <= 4) {
		float at = custom.x + GAIT[part];
		float hip = sin(at) * stride * custom.y * follow;
		// The foot is lifted while the leg comes forward; a front leg folds back, a hind leg too, with its hock
		float fold = -max(cos(at), 0.0) * stride * 1.7 * custom.y * uv2.x;
		if (fold != 0.0) {
			p = knee[part] + animal_turn_x(p - knee[part], fold);
			n = animal_turn_x(n, fold);
		}
		p = pivot[part] + animal_turn_x(p - pivot[part], -hip);
		n = animal_turn_x(n, -hip);
	} else if (part == 5) {
		float neck = graze.x * down * follow + sin(custom.x) * 0.045 * custom.y * follow;
		float top = smoothstep(0.75, 1.0, uv2.x);
		p = mix(p, skull + animal_turn_x(p - skull, graze.y * down), top);
		n = mix(n, animal_turn_x(n, graze.y * down), top);
		vec3 q = p - pivot[5];
		vec3 along = normalize(skull - pivot[5]);
		q += along * clamp(dot(q, along), 0.0, length(skull - pivot[5])) * (graze.z - 1.0) * down * follow;
		p = pivot[5] + animal_turn_x(q, neck);
		n = animal_turn_x(n, neck);
	} else if (part == 6) {
		float a = swing * 0.6 * uv2.x * follow;
		p = pivot[6] + animal_turn_z(p - pivot[6], a);
		n = animal_turn_z(n, a);
	} else if (part >= 7) {
		// The hand of the wing follows the arm, and folds a little on the way up
		float side = part == 7 ? -1.0 : 1.0;
		float a = sin(custom.x) * custom.y * (0.45 + 0.55 * uv2.x) + sin(custom.x - 1.1) * custom.y * 0.7 * uv2.x;
		p = pivot[part] + animal_turn_z(p - pivot[part], a * side);
		p.x -= side * abs(p.x) * 0.16 * max(cos(custom.x), 0.0) * min(custom.y, 1.0) * uv2.x;
		n = animal_turn_z(n, a * side);
	}
	// The body goes up and down with the steps, and against the wings
	p.y += beat > 0.0 ? -sin(custom.x) * custom.y * 0.05 * beat : abs(sin(custom.x)) * 0.012 * custom.y * pivot[1].y;
}
