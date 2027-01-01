// Shared by the image chains of Iris' cameras (#shared, then air): what the turbulent air does to light on its way to the aperture.
// turb: strength (0 none, 1 a hot day over land), aperture (m), wavelength (m), wind across the line of sight (m/s).

// Structure constant of the refractive index (m^-2/3) at a height over the ground: the surface layer heated by the day thins out with
// h^-4/3, above it the free atmosphere (Hufnagel-Valley).
float air_cn2(float h, float strength) {
	h = max(h, 2.0);
	return strength * strength * (1.0e-13 * pow(h * 0.5, -1.3333) + 2.7e-16 * exp(-h / 1500.0));
}

// What an aperture sees of a point `dist` away: x the wander of the image (rad, 1 sigma, each axis), y the blur of a short exposure
// (rad, 1 sigma). From the Fried parameter of a spherical wave: the air near the camera counts most, that near the target hardly.
vec2 air_turbulence(float dist, float h_camera, float h_target, vec4 turb) {
	if (turb.x <= 0.0 || dist < 1.0) {
		return vec2(0.0);
	}
	dist = min(dist, 60000.0);
	float sum = 0.0;
	for (int i = 0; i < 8; i++) {
		float u = (float(i) + 0.5) / 8.0; // 0 at the target, 1 at the camera
		sum += air_cn2(mix(h_target, h_camera, u), turb.x) * pow(u, 1.6667);
	}
	float k = 6.2831853 / turb.z;
	float r0 = pow(max(0.423 * k * k * sum / 8.0 * dist, 1e-12), -0.6);
	float tilt = sqrt(0.182 * pow(turb.y / r0, 1.6667)) * turb.z / turb.y;
	float blur = 0.416 * turb.z / r0;                        // of a long exposure, the wander in it
	return vec2(tilt, sqrt(max(blur * blur - tilt * tilt, 0.0)));
}

float air_hash(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.x + p.y) * p.z);
}

// Smooth noise, about 1 sigma wide
float air_noise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = mix(mix(air_hash(i), air_hash(i + vec3(1, 0, 0)), f.x), mix(air_hash(i + vec3(0, 1, 0)), air_hash(i + vec3(1, 1, 0)), f.x), f.y);
	float b = mix(mix(air_hash(i + vec3(0, 0, 1)), air_hash(i + vec3(1, 0, 1)), f.x), mix(air_hash(i + vec3(0, 1, 1)), air_hash(i + vec3(1, 1, 1)), f.x), f.y);
	return (mix(a, b, f.z) - 0.5) * 4.6;
}

// How far the image of the direction `angle` (rad from the axis) is off now (rad): patches as wide as the aperture seen from the target's
// distance move each their own way, larger ones together, and the wind carries them across.
vec2 air_wander(vec2 angle, float dist, float tilt, float time, vec4 turb) {
	vec2 q = angle * min(dist, 60000.0) / (1.6 * turb.y);
	float drift = time * max(turb.w, 0.5) / (1.6 * turb.y);
	vec2 sum = vec2(0.0);
	float share = 0.5;
	for (int i = 0; i < 3; i++) {
		vec3 p = vec3(q.x + drift * 0.7, q.y, drift * 0.5) + float(i) * 31.7;
		sum += share * vec2(air_noise(p), air_noise(p + vec3(71.3, 19.1, 7.7)));
		q *= 0.27;
		drift *= 0.27;
		share *= 1.15;
	}
	return sum * tilt * 1.0;
}
