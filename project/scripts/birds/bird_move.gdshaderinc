// The movement of the birds (tools/birds/make_birds.py): wings that beat and fold, legs that walk, a neck that bends down to peck. The visible
// shader and its infrared twin share it. The mesh says in UV which part a vertex belongs to and how far it follows it (a wing: how much
// it belongs to the hand, 0 the arm .. 1). Birds fills in INSTANCE_CUSTOM:
//   x  where in its step, or in the beat of its wings, the bird is (radians)
//   y  0 standing .. 1 walking; a flying bird: how far the wings go up and down (radians)
//   z  0 head up .. 1 bill on the ground; a flying bird: how far the wings are drawn in, 0 .. 1
//   w  what makes this one different, 0..1
// Model axes: -Z forward, +Y up.

#define IR_MOVE bird_move(VERTEX, NORMAL, UV, UV2, INSTANCE_CUSTOM)

uniform vec3 hip[2];       // left, right
uniform vec3 knee[2];
uniform vec3 neck;         // where the neck begins
uniform vec3 head;         // where the head begins
uniform vec3 peck = vec3(1.0, 0.0, 1.0); // bend of the neck, of the head (radians), stretch of the neck
uniform float stride = 0.5;              // swing of a leg (radians)
uniform vec3 shoulder;     // of the right wing
uniform vec3 wrist;
uniform float span = 0.0;  // of one wing (m); > 0: a flying bird

const float tilt = 0.42;

vec3 bird_turn_x(vec3 v, float a) { // forward goes down
	float c = cos(a), s = sin(a);
	return vec3(v.x, v.y * c + v.z * s, v.z * c - v.y * s);
}

vec3 bird_turn_y(vec3 v, float a) { // the right wing goes back
	float c = cos(a), s = sin(a);
	return vec3(v.x * c - v.z * s, v.y, v.x * s + v.z * c);
}

vec3 bird_turn_z(vec3 v, float a) { // the right wing goes up
	float c = cos(a), s = sin(a);
	return vec3(v.x * c - v.y * s, v.x * s + v.y * c, v.z);
}

void bird_move(inout vec3 p, inout vec3 n, vec2 uv, vec2 uv2, vec4 custom) {
	int part = int(uv.x + 0.5);
	if (part == 1 || part == 2) {
		float at = custom.x + (part == 1 ? 0.0 : 3.14159);
		float below = smoothstep(0.0, 0.1, (knee[part - 1].y - p.y) / max(knee[part - 1].y, 0.001) + 0.05);
		float fold = -max(cos(at), 0.0) * stride * 1.8 * custom.y * below;
		p = knee[part - 1] + bird_turn_x(p - knee[part - 1], fold);
		n = bird_turn_x(n, fold);
		float swing = -sin(at) * stride * custom.y;
		p = hip[part - 1] + bird_turn_x(p - hip[part - 1], swing);
		n = bird_turn_x(n, swing);
	} else if (part == 3) {
		// The neck bends evenly along its length, the head goes with its end and turns some more
		float down = span > 0.0 ? 0.0 : custom.z;
		vec3 d = head - neck;
		float t = clamp(dot(p - neck, d) / dot(d, d), 0.0, 1.0);
		float bend = max(peck.x * down, 0.0001);
		vec3 off = p - neck - d * t;
		float a = bend * t + peck.y * down * smoothstep(0.8, 1.0, uv.y);
		vec3 end = (d * sin(bend * t) + vec3(0.0, d.z, -d.y) * (1.0 - cos(bend * t))) / bend * mix(1.0, peck.z, down);
		p = neck + end + bird_turn_x(off, a);
		n = bird_turn_x(n, a);
		// Walking birds hold the head still while the body goes on, then throw it forward
		p.z -= (abs(fract(custom.x / 3.14159) - 0.5) * 2.0 - 0.5) * 0.35 * length(d) * custom.y * uv.y * (span > 0.0 ? 0.0 : 1.0);
	} else if (part >= 5) {
		float side = part == 5 ? -1.0 : 1.0;
		vec3 s = shoulder * vec3(side, 1.0, 1.0);
		vec3 w = wrist * vec3(side, 1.0, 1.0);
		float beat = custom.y;
		float up = smoothstep(-0.2, 1.0, cos(custom.x)) * min(beat, 1.0); // on the way up the wing is drawn in
		float t = clamp((p.x * side - shoulder.x) / span, 0.0, 1.2);
		// Feathers bend against the air
		p.y += -cos(custom.x) * beat * 0.10 * t * t * span + 0.035 * t * t * span * (1.0 - min(beat, 1.0));
		// The hand: it folds back at the wrist, and follows the arm late
		float back = (0.75 * up + 1.15 * custom.z) * uv.y;
		p = w + bird_turn_y(p - w, back * side);
		n = bird_turn_y(n, back * side);
		float lag = (sin(custom.x - 1.0) * 0.55 * beat - 0.10) * uv.y;
		p = w + bird_turn_z(p - w, lag * side);
		n = bird_turn_z(n, lag * side);
		// The arm: the wing turns its front down on the way down
		float in_ = -(0.22 * up + 0.50 * custom.z);
		p = s + bird_turn_y(p - s, in_ * side);
		n = bird_turn_y(n, in_ * side);
		float twist = -cos(custom.x) * beat * 0.30 * t;
		p = s + bird_turn_x(p - s, twist);
		n = bird_turn_x(n, twist);
		float raise = sin(custom.x) * beat * 0.75 + 0.10 + 0.05 * min(beat, 1.0);
		p = s + bird_turn_z(p - s, raise * side);
		n = bird_turn_z(n, raise * side);
	}
	if (span <= 0.0 && part != 1 && part != 2) { // to reach the ground the trunk leans forward
		vec3 h = vec3(0.0, hip[0].yz);
		p = h + bird_turn_x(p - h, tilt * custom.z);
		n = bird_turn_x(n, tilt * custom.z);
	}
	p.y += span > 0.0 ? -sin(custom.x) * min(custom.y, 1.0) * 0.035 * span : abs(sin(custom.x)) * 0.03 * custom.y * hip[0].y;
}
