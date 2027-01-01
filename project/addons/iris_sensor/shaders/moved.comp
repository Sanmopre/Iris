// Shared by the image chains of Iris' cameras (#shared, then moved): how far a point of the image has moved since the frame before, because
// the camera did (uv). view_pos: the point in view space, to_previous: from there to the clip space of the frame before.
vec2 moved_since(vec2 uv, vec3 view_pos, mat4 to_previous) {
	vec4 before = to_previous * vec4(view_pos, 1.0);
	if (before.w <= 0.0) {
		return vec2(0.0);
	}
	vec2 by = uv - (before.xy / before.w * 0.5 + 0.5);
	float far = length(by);
	return far > 0.25 ? vec2(0.0) : by; // (a cut, not a movement)
}
