// A vehicle of Iris' own for its infrared twin (IRTwinShader): how it moves, and what lies on it.
#include "vehicle_move.gdshaderinc"
#include "vehicle_dirt.gdshaderinc"

#define IR_LYING
#define IR_HEAT

// Lifts a vertex onto the snow. rest: where it was before it moved. Returns how much it looks up
float ir_lying_lift(inout vec3 vertex, vec3 normal, inout vec3 rest, vec2 uv2, mat4 model) {
	int kind = int(uv2.y * 255.0 + 0.5);
	float up = kind == KIND_GLASS ? normal.y + 0.12 : vehicle_looks_up(rest, normal, int(uv2.x * 255.0 + 0.5), kind);
	vertex.y += vehicle_snow_height(up, snowed);
	return up;
}

// What a running engine warms, in kelvin over what the weather makes of the surface: the hood over it and the grille before it, the floor,
// tyres that roll, the end of the exhaust, and a little the cabin. Buses have the engine at the back.
float ir_heat(vec3 rest, vec3 rest_normal, vec2 uv2) {
	float warm = weathered.w;
	if (warm <= 0.0) {
		return 0.0;
	}
	int part = int(uv2.x * 255.0 + 0.5);
	int kind = int(uv2.y * 255.0 + 0.5);
	float front = rear_axle + wheelbase;
	bool behind = wheelbase > 4.6;
	if (part >= 8 && part < 24) {
		float from_hub = length(rest.yz - part_pivot[part & 7 | 8].yz);
		return warm * (11.0 + 9.0 * smoothstep(0.22, 0.1, from_hub)); // the brakes warm the rim
	}
	float from_engine = behind ? rest.z - (rear_axle - 1.4) : front + 0.1 - rest.z; // below 0: over the engine and past it
	float over = smoothstep(0.55, -0.15, from_engine);
	float low = smoothstep(1.15, 0.75, rest.y);
	float k = 3.0;
	k += 13.0 * over * smoothstep(0.3, 0.8, rest_normal.y) * exp(-rest.x * rest.x / 0.45) + 5.0 * over;
	k += 22.0 * over * low * smoothstep(0.45, 0.85, behind ? -rest_normal.z : rest_normal.z);
	k += 16.0 * smoothstep(-0.4, -0.85, rest_normal.y) * smoothstep(0.7, 0.4, rest.y);
	vec3 pipe = rest - vec3(-0.45, 0.3, rest.z);
	k += 40.0 * exp(-dot(pipe, pipe) / 0.02) * smoothstep(rear_axle - 0.45, rear_axle - 0.75, rest.z);
	if (kind == KIND_GLASS) {
		k = 5.0;
	}
	return warm * k;
}

// x: film of water, y: dust and mud, z: how much of that is mud, w: snow; 0..1
vec4 ir_lying(vec3 rest, vec3 rest_normal, float up, vec3 n) {
	float grain = vehicle_grain(rest);
	float mud = vehicle_mud(rest, rest_normal, grain);
	return vec4(weathered.x * smoothstep(-0.7, 0.0, rest_normal.y), 1.0 - (1.0 - vehicle_dust(rest, rest_normal, up, grain)) * (1.0 - mud), mud,
			vehicle_snow(rest, up, snowed));
}
