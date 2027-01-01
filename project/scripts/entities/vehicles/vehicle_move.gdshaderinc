// The movement of a vehicle of Iris' own (tools/vehicles/build_vehicles.py): one mesh, whose vertices say in UV2 what they move
// with and what they are. The visible shaders and their infrared twins (IRTwinShader) share it, so both show the same car.
// GroundVehicleDriver sets the instance values. Model axes: +Z forward, +Y up, +X left.

// By part: 1 the steering wheel, 8..15 the wheels, 24..31 the doors. Axis.w: a wheel steers (1) / how far a door opens (rad; without an axis it slides: m)
uniform vec3 part_pivot[32];
uniform vec4 part_axis[32];
uniform float wheelbase = 2.6;
uniform float rear_axle = -1.3;
uniform float joint_z = -1000.0; // of an articulated bus

instance uniform vec4 motion : instance_index(0) = vec4(0.0);     // wheel turn (rad), steering (rad, left +), pitch (nose down +), roll (to the right +)
instance uniform vec4 stance : instance_index(1) = vec4(0.0);     // heave (m), burnt 0..1, bend of the joint (rad), mud and splashes 0..1
instance uniform vec4 suspension : instance_index(2) = vec4(0.0); // of the first four wheels, up (m)
instance uniform vec4 doors_a : instance_index(3) = vec4(0.0);    // 0 shut .. 1 open
instance uniform vec4 doors_b : instance_index(4) = vec4(0.0);
instance uniform float snowed : instance_index(7) = 0.0;          // snow on it (m)
instance uniform vec4 weathered : instance_index(8) = vec4(0.0);  // water on it 0..1, rain falling on it 0..1, dust 0..1, how warm the engine is 0..1 (infrared)

const int KIND_PAINT = 1;
const int KIND_PLATE = 2;
const int KIND_DISPLAY = 3;
const int KIND_GLASS = 4;
const int KIND_INTERIOR = 5;
const int KIND_LENS = 6;
const int KIND_LAMP = 10;

vec3 vehicle_turn(vec3 v, vec3 axis, float angle) {
	float c = cos(angle);
	return v * c + cross(axis, v) * sin(angle) + axis * dot(axis, v) * (1.0 - c);
}

void vehicle_move(inout vec3 p, inout vec3 n, int part) {
	bool wheel = part >= 8 && part < 24;
	if (wheel) {
		int i = part & 7;
		vec3 pivot = part_pivot[8 + i];
		p -= pivot;
		if (part < 16) {
			p = vehicle_turn(p, vec3(1.0, 0.0, 0.0), motion.x);
			n = vehicle_turn(n, vec3(1.0, 0.0, 0.0), motion.x);
		}
		if (part_axis[8 + i].w > 0.5 && motion.y != 0.0) {
			// The inner wheel turns more: both are square to the same centre (Ackermann)
			float t = tan(motion.y);
			float a = atan((pivot.z - rear_axle) * t / (wheelbase - pivot.x * t));
			p = vehicle_turn(p, vec3(0.0, 1.0, 0.0), a);
			n = vehicle_turn(n, vec3(0.0, 1.0, 0.0), a);
		}
		p += pivot;
		p.y += suspension[min(i, 2 + (i & 1))];
	} else if (part != 0) {
		int d = part - 24;
		float angle = part == 1 ? -motion.y * 12.0 : (d >= 0 ? (d < 4 ? doors_a[d] : doors_b[d - 4]) * part_axis[part].w : 0.0);
		if (dot(part_axis[part].xyz, part_axis[part].xyz) < 0.5 && part != 1) {
			// The side door of a van: out, then back along the body
			p += vec3(sign(part_pivot[part].x) * 0.1 * min(angle * 6.0, 1.0), 0.0, -angle);
		} else if (angle != 0.0) {
			p = part_pivot[part] + vehicle_turn(p - part_pivot[part], part_axis[part].xyz, angle);
			n = vehicle_turn(n, part_axis[part].xyz, angle);
		}
	}
	if (p.z < joint_z + 0.7 && stance.z != 0.0) {
		float a = stance.z * smoothstep(0.7, -0.7, p.z - joint_z);
		p.z -= joint_z;
		p = vehicle_turn(p, vec3(0.0, 1.0, 0.0), a);
		n = vehicle_turn(n, vec3(0.0, 1.0, 0.0), a);
		p.z += joint_z;
	}
	if (!wheel) {
		p.y -= 0.35;
		p = vehicle_turn(vehicle_turn(p, vec3(1.0, 0.0, 0.0), motion.z), vec3(0.0, 0.0, 1.0), motion.w);
		n = vehicle_turn(vehicle_turn(n, vec3(1.0, 0.0, 0.0), motion.z), vec3(0.0, 0.0, 1.0), motion.w);
		p.y += 0.35 + stance.x;
	}
}

// Snow on a surface of the vehicle: 0..1. rest: its place, up: how much it looks up, deep: the snow that lies on the vehicle (m)
float vehicle_snow(vec3 p, float up, float deep) {
	if (deep <= 0.0) {
		return 0.0;
	}
	vec3 i = floor(p * 11.0);
	vec3 f = fract(p * 11.0);
	f = f * f * (3.0 - 2.0 * f);
	vec4 a = fract(sin(vec4(0.0, 1.0, 57.0, 58.0) + dot(i, vec3(1.0, 57.0, 113.0))) * 43758.5);
	vec4 b = fract(sin(vec4(113.0, 114.0, 170.0, 171.0) + dot(i, vec3(1.0, 57.0, 113.0))) * 43758.5);
	vec4 c = mix(a, b, f.z);
	float n = mix(mix(c.x, c.y, f.x), mix(c.z, c.w, f.x), f.y);
	float lies = smoothstep(0.45, 0.78, up + (n - 0.5) * 0.22);
	return smoothstep(0.0, 0.2, deep * lies / 0.012 - n * 0.9);
}

// ... which raises it (m)
float vehicle_snow_height(float up, float deep) {
	return max(deep - 0.006, 0.0) * smoothstep(0.35, 0.72, up);
}
