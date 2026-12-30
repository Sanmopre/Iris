// One stretch of a ship's wake, drawn from above into WakeField's pictures (metres on the sea, y southward). Every vertex knows where
// and when the ship passed; everything else follows from that and the time now, so a stretch is built once and then only ages.
//
// red: foam; green: the smooth slick; blue: height (m) of the ship's waves, further away than ShipWaves works them out.
shader_type canvas_item;
render_mode unshaded, blend_add;

/// Draws the V of waves instead of the churned water behind the stern.
uniform bool waves = false;
uniform float now = 0.0; // s since the wake began
uniform float front = 0.0; // how far the ship has come (m)
uniform float ship_length = 100.0;
uniform float ship_beam = 20.0;
uniform float ship_draft = 5.0;
uniform float pixel = 1.0; // metres
uniform float foam_time = 120.0;
uniform float slick_time = 1200.0;

varying vec4 at; // m behind the stern, m to starboard, s since, half width (m)
varying float begun; // m since the wake began
varying vec4 way; // strength, speed, how straight, share of a pixel it fills

void vertex() {
	// CUSTOM0: starboard (east, south), -1 or 1: which side, time; CUSTOM1: way made (m), strength, speed, curvature (1/m)
	vec2 starboard = CUSTOM0.xy;
	vec2 ahead = vec2(starboard.y, -starboard.x);
	float age = max(now - CUSTOM0.w, 0.0);
	float behind = max(front - CUSTOM1.x, 0.0);
	float wide;
	float fills = 1.0;
	if (waves) {
		float lambda = 4.19 * CUSTOM1.z * CUSTOM1.z / 9.81;
		wide = 0.36 * (behind + ship_length) + 1.5 * lambda + ship_beam;
	} else {
		// churned water spreads fast at first, then slower and slower
		float half_beam = 0.5 * ship_beam;
		wide = half_beam * (0.85 + 0.42 * pow(behind / ship_beam + 0.12 * age, 0.36));
		wide *= 1.25;
		float least = 1.5 * pixel;
		fills = min(wide / least, 1.0);
		wide = max(wide, least);
	}
	at = vec4(behind, CUSTOM0.z * wide, age, wide);
	way = vec4(CUSTOM1.y, CUSTOM1.z, 1.0 - smoothstep(0.25, 0.9, wide * CUSTOM1.w), fills);
	begun = CUSTOM1.x;
	VERTEX += starboard * (CUSTOM0.z * wide) - ahead * (0.5 * ship_length);
}

// The waves of a point that moves at speed u, x behind it and y beside its track (stationary phase: Kelvin's two sets of waves,
// those across the track and those that open to the sides, which meet at 19.47 degrees).
float kelvin(float x, float y, float u) {
	if (x < 1.0) {
		return 0.0;
	}
	float k0 = 9.81 / (u * u);
	float t = abs(y) / x;
	float inside = 1.0 - 8.0 * t * t;
	float root = sqrt(max(inside, 0.0));
	float far = pow(k0 * x, -0.5);
	float cusp = pow(k0 * x, -0.3333);
	float sum = 0.0;
	for (int i = 0; i < 2; i++) {
		float sign_of = i == 0 ? -1.0 : 1.0;
		float tan_theta = t < 1e-3 ? (i == 0 ? 0.0 : 1e3) : (1.0 + sign_of * root) / (4.0 * t);
		if (inside < 0.0) {
			tan_theta = 0.7071;
		}
		float sec2 = 1.0 + tan_theta * tan_theta;
		float k = k0 * sec2;
		float phase = k0 * sqrt(sec2) * (x + abs(y) * tan_theta) + (i == 0 ? 0.785 : -0.785);
		// a hull makes no waves much shorter than it is wide and deep, and a picture shows none shorter than a few pixels
		float made = exp(-k * 0.35 * ship_draft - pow(k * 0.22 * ship_beam, 2.0)) * smoothstep(3.0 * pixel, 7.0 * pixel, 6.2832 / k);
		float high = min(far * pow(max(inside, 1e-4), -0.25) * pow(sec2, 0.75), cusp * 1.9);
		if (inside < 0.0) {
			high = cusp * 0.95 * exp(-pow(-inside, 1.5) * k0 * x * 0.35) * 1.0;
		}
		sum += made * high * cos(phase);
	}
	return sum;
}

void fragment() {
	float strength = way.x;
	vec4 o = vec4(0.0, 0.0, 0.0, 1.0);
	if (waves) {
		float u = max(way.y, 0.5);
		float x = at.x;
		float raise = 0.055 * u * u / 9.81 * min(ship_beam * ship_draft / (0.012 * ship_length * ship_length + 1.0), 1.6);
		float h = kelvin(x + 0.08 * ship_length, at.y, u) + 0.55 * kelvin(x + 0.93 * ship_length, at.y, u);
		float last = exp(-at.z / 260.0) * way.z * (1.0 - smoothstep(0.75, 1.0, abs(at.y) / at.w));
		h *= raise * last * smoothstep(0.0, 0.25, strength);
		o.b = h;
		// where the two sets meet the crests of a fast ship break here and there
		float feather = smoothstep(0.05, 0.02, abs(abs(at.y) / max(x + 0.93 * ship_length, 1.0) - 0.335));
		o.r = 0.5 * strength * strength * feather * smoothstep(0.35, 1.0, h / max(raise, 0.01)) * exp(-x / (4.0 * ship_length));
	} else {
		float side = abs(at.y) / at.w;
		float body = 1.0 - smoothstep(0.62, 0.98, side);
		float rim = smoothstep(0.45, 0.72, side) * body;
		// white water at the stern, then a torn carpet of foam, and for long a net along its rims
		float fresh = exp(-at.z / (0.12 * foam_time));
		float foam = 0.95 * fresh + (0.62 + 0.24 * rim) * exp(-at.z / foam_time) * (1.0 - fresh) + 0.16 * rim * exp(-at.z / (4.0 * foam_time));
		// a large ship that is slow for its length leaves bubbles rather than a carpet
		float froude = way.y / sqrt(9.81 * ship_length);
		foam *= mix(0.55, 1.0, smoothstep(0.12, 0.45, froude));
		o.r = strength * foam * body * way.w;
		o.g = min(strength * 1.6, 1.0) * exp(-at.z / slick_time) * body * smoothstep(0.0, 0.6, at.x / ship_beam) * way.w;
	}
	o.rgb *= smoothstep(0.0, 1.5, begun / ship_beam);
	COLOR = o;
}
