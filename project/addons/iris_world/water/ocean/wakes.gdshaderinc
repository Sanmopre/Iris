// What WakeField has drawn of the ships' wakes, for the sea's shader: two pictures from above, a sharp one around the camera and a
// large one. Needs pattern_east, pattern_north.
uniform bool wake_enabled = false;
uniform sampler2D wake_near : filter_linear, repeat_disable; // r foam, g smooth slick, b height of the ships' waves (m)
uniform sampler2D wake_far : filter_linear, repeat_disable;
uniform vec4 wake_near_at = vec4(0.0, 0.0, 0.0, 2048.0); // engine position of the middle, metres along a side
uniform vec4 wake_far_at = vec4(0.0, 0.0, 0.0, 12000.0);

struct WakeWater {
	float foam;
	float slick;
	float height;
	vec2 slope; // east, north
};

vec4 wake_picture(sampler2D picture, vec4 at, vec3 world, bool all_of_it) {
	vec3 d = world - at.xyz;
	vec2 uv = vec2(dot(d, pattern_east), -dot(d, pattern_north)) / at.w + 0.5; // v grows southward
	vec2 margin = min(uv, 1.0 - uv);
	float inside = smoothstep(0.002, 0.08, min(margin.x, margin.y));
	if (inside <= 0.0) {
		return vec4(0.0);
	}
	if (!all_of_it) {
		return vec4(textureLod(picture, uv, 0.0).b, 0.0, 0.0, inside);
	}
	return vec4(textureLod(picture, uv, 0.0).rgb, inside);
}

float wake_height(vec3 world) {
	if (!wake_enabled) {
		return 0.0;
	}
	vec4 near = wake_picture(wake_near, wake_near_at, world, false);
	float height = near.x * near.w;
	if (near.w < 1.0) {
		vec4 far = wake_picture(wake_far, wake_far_at, world, false);
		height += far.x * far.w * (1.0 - near.w);
	}
	return height;
}

/** The wakes at a point of the sea; its foam and slick are taken from `beside`, its waves from `world`. */
WakeWater wake_water(vec3 world, vec3 beside, float footprint) {
	WakeWater o = WakeWater(0.0, 0.0, 0.0, vec2(0.0));
	if (!wake_enabled) {
		return o;
	}
	vec4 near = wake_picture(wake_near, wake_near_at, world, true);
	vec3 here = near.rgb * near.w;
	if (near.w < 1.0) {
		vec4 far = wake_picture(wake_far, wake_far_at, world, true);
		here += far.rgb * far.w * (1.0 - near.w);
	}
	o.height = here.b;
	near = wake_picture(wake_near, wake_near_at, beside, true);
	here = near.rgb * near.w;
	if (near.w < 1.0) {
		vec4 far = wake_picture(wake_far, wake_far_at, beside, true);
		here += far.rgb * far.w * (1.0 - near.w);
	}
	o.foam = here.r;
	o.slick = clamp(here.g, 0.0, 1.0);
	float off = max(near.w > 0.5 ? wake_near_at.w / float(textureSize(wake_near, 0).x) : wake_far_at.w / float(textureSize(wake_far, 0).x), 0.5 * footprint);
	o.slope = vec2(wake_height(world + pattern_east * off) - wake_height(world - pattern_east * off),
			wake_height(world + pattern_north * off) - wake_height(world - pattern_north * off)) / (2.0 * off);
	return o;
}
