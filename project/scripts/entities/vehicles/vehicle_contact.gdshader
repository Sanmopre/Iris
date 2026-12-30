shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;
// The dark ground under a vehicle: hardly any light of the sky gets there, in the shade of a street and at night too, where the sun
// casts no shadow. A flat piece of ground (VehicleModel), UV in metres from the middle of the vehicle.
uniform vec2 half_size = vec2(0.9, 2.2);
uniform float joint_z = -1000.0;
uniform float strength : hint_range(0.0, 1.0) = 0.8;

instance uniform float bend = 0.0; // of an articulated bus (rad)

void vertex() {
	if (VERTEX.z < joint_z + 0.7 && bend != 0.0) {
		float a = bend * smoothstep(0.7, -0.7, VERTEX.z - joint_z);
		vec2 p = vec2(VERTEX.x, VERTEX.z - joint_z);
		VERTEX.xz = vec2(p.x * cos(a) + p.y * sin(a), p.y * cos(a) - p.x * sin(a) + joint_z);
	}
	// Paving is not flat: a little towards the camera
	vec3 at = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	POSITION = PROJECTION_MATRIX * vec4(at * (1.0 - min(0.06 / length(at), 0.02)), 1.0);
}

void fragment() {
	vec2 q = abs(UV) - half_size + 0.35;
	float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - 0.35;
	ALBEDO = vec3(0.0);
	ALPHA = strength * (1.0 - smoothstep(-0.4, 0.35, d));
}
