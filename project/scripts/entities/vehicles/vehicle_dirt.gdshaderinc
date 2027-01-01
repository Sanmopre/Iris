// What the weather and the road leave on a vehicle: where its dust, mud and snow lie. The visible shader and the infrared twin
// (VehicleModel.LOOK names this file for it) share it. After vehicle_move.gdshaderinc.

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

// How much a place of the vehicle looks up, for what lies on it. n: its normal, moved
float vehicle_looks_up(vec3 rest, vec3 n, int part, int kind) {
	return (part >= 8 && part < 24) || kind == KIND_INTERIOR || rest.y < 0.45 ? 0.0 : n.y;
}

float vehicle_grain(vec3 rest) {
	return value_noise(rest * vec3(9.0, 14.0, 5.0)) * 0.6 + value_noise(rest * vec3(31.0, 43.0, 23.0)) * 0.4;
}

// Dust: a thin veil on all of it, thicker on what looks up and at the rear. 0..1; grain: vehicle_grain()
float vehicle_dust(vec3 rest, vec3 rest_normal, float looks_up, float grain) {
	float dust = weathered.z * (0.16 + 0.4 * smoothstep(0.1, 0.9, looks_up) + 0.3 * smoothstep(0.3, 0.9, -rest_normal.z) + 0.25 * smoothstep(0.9, 0.3, rest.y));
	return clamp(dust * (0.45 + 1.1 * grain), 0.0, 0.8) * (1.0 - 0.6 * weathered.x);
}

// Mud and splashes: along the sills, and in fans behind the wheels. 0..1
float vehicle_mud(vec3 rest, vec3 rest_normal, float grain) {
	float low = smoothstep(0.62, 0.22, rest.y + (grain - 0.5) * 0.25);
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
	float specks = value_noise(rest * vec3(70.0, 82.0, 64.0)) * 0.55 + grain * 0.6;
	float film = clamp(stance.w * low * (0.6 + 1.2 * grain), 0.0, 1.0) * 0.85;
	float cake = smoothstep(1.02 - 0.85 * stance.w * low, 1.1 - 0.8 * stance.w * low, specks) * step(0.02, stance.w * low);
	return clamp(max(film, cake), 0.0, 0.96);
}
