#[compute]
#version 460
// The height of the water under each column of each ship (ShipWaves reads it back for ShipMotion).
#define USES_SEA
// version 2 of (Godot compiles this file again only when the file itself changes):
#include "sea_frame.glslinc"

layout(local_size_x = 27) in; // ShipHull.COLUMNS

struct Place {
	SeaFrame sea;
	vec4 heading; // cos, sin of it
};

layout(set = 0, binding = 0, std430) restrict readonly buffer Places { Place places[]; };
layout(set = 0, binding = 1, std430) restrict readonly buffer Points { vec2 points[]; }; // starboard, bow (m)
layout(set = 0, binding = 2, std430) restrict writeonly buffer Heights { float heights[]; };

void main() {
	uint ship = gl_WorkGroupID.x;
	uint i = ship * 27 + gl_LocalInvocationID.x;
	vec2 p = points[i];
	vec2 h = places[ship].heading.xy;
	heights[i] = sea_height(places[ship].sea, vec2(p.x * h.x + p.y * h.y, p.y * h.x - p.x * h.y));
}
