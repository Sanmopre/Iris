// A vehicle of Iris' own for its infrared twin (IRTwinShader): how it moves, and what lies on it.
#include "vehicle_move.gdshaderinc"
#include "vehicle_dirt.gdshaderinc"

#define IR_LYING

// Lifts a vertex onto the snow. rest: where it was before it moved. Returns how much it looks up
float ir_lying_lift(inout vec3 vertex, vec3 normal, inout vec3 rest, vec2 uv2, mat4 model) {
	int kind = int(uv2.y * 255.0 + 0.5);
	float up = kind == KIND_GLASS ? normal.y + 0.12 : vehicle_looks_up(rest, normal, int(uv2.x * 255.0 + 0.5), kind);
	vertex.y += vehicle_snow_height(up, snowed);
	return up;
}

// x: film of water, y: dust and mud, z: how much of that is mud, w: snow; 0..1
vec4 ir_lying(vec3 rest, vec3 rest_normal, float up, vec3 n) {
	float grain = vehicle_grain(rest);
	float mud = vehicle_mud(rest, rest_normal, grain);
	return vec4(weathered.x * smoothstep(-0.7, 0.0, rest_normal.y), 1.0 - (1.0 - vehicle_dust(rest, rest_normal, up, grain)) * (1.0 - mud), mud,
			vehicle_snow(rest, up, snowed));
}
