// The lamps of a vehicle: which are lit (a bit per kind, from the instance), their colour and how strong they are.
instance uniform vec4 paint : instance_index(5) = vec4(0.5, 0.5, 0.5, 0.0); // linear colour, metal flakes 0..1
instance uniform ivec4 marks : instance_index(6) = ivec4(0);                // number plate (two halves), display, lamps lit
global uniform vec4 vehicle_light;                                          // x: display units per lux (the Atmosphere's exposure)

// From kind 10 on: low, high, day, tail, brake, left, right, reverse, front fog, rear fog, plate, beacon a, beacon b, position, taxi
const vec3 LAMP_COLOUR[15] = {vec3(1.0, 0.86, 0.66), vec3(1.0, 0.9, 0.74), vec3(0.92, 0.96, 1.0), vec3(1.0, 0.035, 0.01), vec3(1.0, 0.03, 0.01),
	vec3(1.0, 0.36, 0.02), vec3(1.0, 0.36, 0.02), vec3(1.0, 0.92, 0.8), vec3(1.0, 0.85, 0.62), vec3(1.0, 0.03, 0.01), vec3(1.0, 0.9, 0.75),
	vec3(0.03, 0.16, 1.0), vec3(0.03, 0.16, 1.0), vec3(1.0, 0.9, 0.75), vec3(0.1, 1.0, 0.25)};
// Luminance of the lens (cd/m2), and the least and most of it on the screen: lamps must be seen by day and must not blind the picture by night
const vec3 LAMP_LEVEL[15] = {vec3(250000.0, 1.6, 26.0), vec3(400000.0, 2.0, 32.0), vec3(60000.0, 1.5, 9.0), vec3(2500.0, 0.25, 2.6), vec3(22000.0, 1.6, 9.0),
	vec3(25000.0, 1.6, 9.0), vec3(25000.0, 1.6, 9.0), vec3(20000.0, 1.0, 8.0), vec3(90000.0, 1.2, 14.0), vec3(22000.0, 1.6, 9.0), vec3(1500.0, 0.0, 1.5),
	vec3(90000.0, 3.0, 16.0), vec3(90000.0, 3.0, 16.0), vec3(3000.0, 0.3, 3.0), vec3(4000.0, 0.9, 4.0)};
// Luminous intensity seen from afar (cd), and how much of it leaves sideways
const vec2 LAMP_POWER[15] = {vec2(5000.0, 0.03), vec2(25000.0, 0.01), vec2(700.0, 0.1), vec2(8.0, 0.25), vec2(130.0, 0.2),
	vec2(250.0, 0.25), vec2(250.0, 0.25), vec2(250.0, 0.2), vec2(1500.0, 0.05), vec2(180.0, 0.2), vec2(0.0, 0.0),
	vec2(900.0, 1.0), vec2(900.0, 1.0), vec2(15.0, 0.3), vec2(10.0, 1.0)};

bool lamp_lit(int kind) {
	return kind >= 10 && kind < 25 && (marks.w >> (kind - 10) & 1) == 1;
}
