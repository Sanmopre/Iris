#[compute]
#version 460
// Fourier transform of the rows of a field, written as columns: called twice it transforms both ways and leaves the field upright.
// Two complex numbers per cell. Stockham's radix 2.
layout(local_size_x = 64) in;

layout(set = 0, binding = 0, std430) buffer Work { vec4 work[]; };

layout(push_constant) uniform Push {
	int n;
	int stages;
	int from; // field read, and the one written
	int to;
	float direction; // -1: forward, 1: back
} push;

shared vec4 line[2][512];

void main() {
	int n = push.n;
	int row = int(gl_WorkGroupID.y);
	int field = int(gl_WorkGroupID.z);
	int me = int(gl_LocalInvocationID.x);
	int read = (push.from + field) * n * n + row * n;
	int write = (push.to + field) * n * n;
	for (int i = me; i < n; i += 64) {
		line[0][i] = work[read + i];
	}
	memoryBarrierShared();
	barrier();
	int now = 0;
	int size = 1;
	for (int stage = 0; stage < push.stages; stage++) {
		for (int j = me; j < n / 2; j += 64) {
			int k = j % size;
			float angle = push.direction * 3.14159265359 * float(k) / float(size);
			vec2 w = vec2(cos(angle), sin(angle));
			vec4 a = line[now][j];
			vec4 b = line[now][j + n / 2];
			b = vec4(b.x * w.x - b.y * w.y, b.x * w.y + b.y * w.x, b.z * w.x - b.w * w.y, b.z * w.y + b.w * w.x);
			int o = (j / size) * size * 2 + k;
			line[1 - now][o] = a + b;
			line[1 - now][o + size] = a - b;
		}
		memoryBarrierShared();
		barrier();
		now = 1 - now;
		size *= 2;
	}
	for (int i = me; i < n; i += 64) {
		work[write + i * n + row] = line[now][i];
	}
}
