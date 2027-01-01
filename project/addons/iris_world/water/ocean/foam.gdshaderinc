// Foam, for the sea and every other water.
/// Foam's net and bubbles (tools/ocean/make_foam.py).
uniform sampler2D foam_texture : filter_linear_mipmap_anisotropic, repeat_enable, hint_default_black;

/** Foam as it looks: `amount` (0..1) of the water is under it, solid where there is much, a torn net where little is left.
 * x: how much covers this point, y: its own light and dark. q: pattern coordinates, gx, gy: their change from pixel to pixel. */
vec2 foam_look(vec2 q, vec2 gx, vec2 gy, float amount) {
	if (amount <= 0.004) {
		return vec2(0.0, 1.0);
	}
	vec3 a = textureGrad(foam_texture, q / 12.8, gx / 12.8, gy / 12.8).rgb;
	vec3 b = textureGrad(foam_texture, vec2(q.y, -q.x) / 51.2, gx.yx / 51.2, gy.yx / 51.2).rgb;
	float footprint = max(length(gx), length(gy));
	float net = mix(a.r, b.r, 0.38);
	amount = clamp(amount * (0.72 + 0.56 * b.b), 0.0, 1.0);
	float level = 1.0 - amount;
	float torn = smoothstep(level - 0.03, level + 0.17, net * 0.9 + 0.1 * a.g + 0.12 * amount) * smoothstep(0.0, 0.08, amount);
	torn *= mix(0.55 + 0.45 * a.g, 1.0, amount * amount);
	float far = smoothstep(0.5, 4.0, footprint);
	float thick = clamp((net - level) * 1.6, 0.0, 1.0); // its middle is thicker than its edges
	return vec2(mix(torn, amount * 0.85, far), mix(0.5 + 0.28 * a.g + 0.22 * thick, 0.72, far)); // from afar only how much there is
}
