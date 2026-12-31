extends RefCounted
## Shader code of FacadeRooms: depth in the painted walls of the tiles' buildings, and rooms behind their glass.

const SurfaceShader := preload("res://addons/cesium_godot/atmosphere/surface_shader.gd")

const HEAD := """
uniform vec4 facade_grid;  // bays and storeys in one repeat of the picture, sill and head (shares of a storey); 0: not such a wall
uniform vec4 facade_size;  // width of a window (share of a bay), metres that the picture is wide and high, kind: 0 homes, 1 offices, 2 halls
global uniform vec4 facade_rooms; // distance (m) up to which walls have depth, up to which there are rooms, brightness of the rooms, steps

varying flat vec3 facade_seed;

float facade_hash(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.x + p.y) * p.z);
}

// A box standing in a room, seen along a ray: the distance to it, or 1e9. n: which way the side faces.
float facade_box(vec3 from, vec3 way, vec3 low, vec3 high, out float side) {
	vec3 a = (low - from) / way;
	vec3 b = (high - from) / way;
	vec3 near = min(a, b);
	vec3 far = max(a, b);
	float enter = max(near.x, max(near.y, near.z));
	float leave = min(far.x, min(far.y, far.z));
	side = enter == near.y ? 1.0 : enter == near.x ? 0.7 : 0.85;
	return enter > 0.02 && enter < leave ? enter : 1e9;
}

// What is seen through a window. from: the point on the glass in its room (x along the wall, y above the floor, m); way: into it;
// room: width, height, depth of the room; id: which one.
vec3 facade_room(vec3 from, vec3 way, vec3 room, vec3 id, float kind) {
	float h = facade_hash(id);
	float h2 = facade_hash(id + 31.0);
	float h3 = facade_hash(id + 57.0);
	bool office = kind > 0.5;
	vec3 wall = office ? mix(vec3(0.62, 0.63, 0.62), vec3(0.5, 0.56, 0.6), h2)
			: h < 0.55 ? vec3(0.72, 0.69, 0.62) : h < 0.7 ? vec3(0.62, 0.52, 0.36) : h < 0.82 ? vec3(0.42, 0.52, 0.5) : h < 0.92 ? vec3(0.6, 0.42, 0.34) : vec3(0.42, 0.46, 0.56);
	vec3 ground = office ? vec3(0.16, 0.17, 0.19) : mix(vec3(0.26, 0.15, 0.08), vec3(0.42, 0.36, 0.30), step(0.6, h2));
	way = mix(way, vec3(1e-4), lessThan(abs(way), vec3(1e-4)));
	float tx = ((way.x > 0.0 ? room.x : 0.0) - from.x) / way.x;
	float ty = ((way.y > 0.0 ? room.y : 0.0) - from.y) / way.y;
	float tz = room.z / way.z;
	float t = min(tx, min(ty, tz));
	vec3 at = from + way * t;
	vec3 c = wall;
	if (t == ty) {
		c = way.y > 0.0 ? vec3(0.75) : ground * (0.85 + 0.3 * step(0.5, fract(at.x * 5.0)) * step(h2, 0.6));
		if (way.y > 0.0 && office) { // rows of lamps in the ceiling
			vec2 q = fract(vec2(at.x / 1.5, at.z / 2.4));
			c = mix(c, vec3(3.0), step(0.3, q.x) * step(q.x, 0.7) * step(0.2, q.y) * step(q.y, 0.8) * step(0.35, h));
		}
	} else if (t == tz) {
		// a door in the back wall and pictures beside it
		float door = room.x * (0.15 + 0.5 * h3);
		if (at.x > door && at.x < door + 0.85 && at.y < 2.05) {
			c = h2 < 0.5 ? vec3(0.30, 0.18, 0.09) : vec3(0.62, 0.61, 0.57);
		} else if (at.y > 1.25 && at.y < 1.95 && fract((at.x + h * 3.0) / 1.7) < 0.42 && !office) {
			c = mix(vec3(0.12, 0.14, 0.16), vec3(0.55, 0.36, 0.2), facade_hash(id + floor((at.x + h * 3.0) / 1.7) + 7.0));
		}
		c *= 0.8;
	} else {
		c *= 0.7;
		if (!office && at.y > 1.2 && at.y < 1.9 && fract((at.z + h * 2.0) / 1.5) < 0.4) { // pictures on the side walls
			c = mix(vec3(0.10, 0.12, 0.14), vec3(0.45, 0.32, 0.2), facade_hash(id + floor((at.z + h * 2.0) / 1.5) + 9.0));
		} else if (at.y < 0.1) {
			c = vec3(0.6); // the skirting board
		}
	}
	// furniture: two pieces, from the floor up
	for (int i = 0; i < 2; i++) {
		float r = facade_hash(id + float(i) * 13.0 + 3.0);
		float r2 = facade_hash(id + float(i) * 13.0 + 5.0);
		float wide = office ? 1.5 : mix(0.8, 2.0, r2);
		float tall = office ? 0.76 : r < 0.3 ? 2.0 : 0.82;
		float x = office ? room.x * (0.12 + 0.45 * float(i)) : max(room.x - wide, 0.1) * r2;
		float z = i == 0 ? (office ? 0.7 : 1.1 + r) : room.z - 0.7;
		float side;
		float hit = facade_box(from, way, vec3(x, 0.0, z), vec3(x + wide, tall, z + (tall > 1.5 ? 0.45 : 0.75)), side);
		if (hit < t) {
			t = hit;
			vec3 q = from + way * t;
			vec3 stuff = office ? vec3(0.46, 0.44, 0.40) : tall > 1.5 ? vec3(0.34, 0.22, 0.12) : mix(vec3(0.33, 0.14, 0.10), vec3(0.24, 0.29, 0.34), r);
			if (tall > 1.5 && side > 0.8) {
				stuff *= mix(0.35, 1.3, facade_hash(floor(vec3(q.x * 16.0, q.y * 2.6, r * 9.0)))); // books
			}
			c = stuff * side;
			at = q;
		}
	}
	// daylight comes in through the window and gets less towards the back
	float light = 0.80 * exp(-at.z * 0.38) + 0.12;
	c *= light;
	// curtains drawn to the sides, a hand's breadth behind the glass; the daylight falls on them
	float cloth = facade_hash(id + 71.0);
	if (!office && cloth < 0.5) {
		vec3 hang = from + way * (0.12 / way.z);
		float side_ = room.x * mix(0.30, 0.42, fract(cloth * 7.0)); // from the middle of the room outwards: free
		float off = abs(hang.x - room.x * 0.5);
		float free = room.x * 0.5 - side_;
		if (off > free) {
			float fold = 0.82 + 0.18 * sin(hang.x * 46.0 + 2.0 * sin(hang.x * 13.0));
			vec3 dye = cloth < 0.28 ? vec3(0.80, 0.78, 0.72) : cloth < 0.38 ? vec3(0.55, 0.42, 0.28) : cloth < 0.44 ? vec3(0.38, 0.46, 0.42) : vec3(0.50, 0.20, 0.17);
			c = dye * fold * 1.1;
		}
	}
	return c;
}
"""

const VERTEX := """
	facade_seed = floor(COLOR.rgb * 16.0) + round(NORMAL * 2.0) * 17.0;
"""

## %s: what the vertex colour does to the picture.
const FRAGMENT := """
	{
		float far = length(VERTEX);
		if (facade_grid.x > 0.0 && far < max(facade_rooms.x, facade_rooms.y)) {
			vec2 gx = dFdx(UV);
			vec2 gy = dFdy(UV);
			vec3 out_ = normalize(NORMAL);
			vec3 along = normalize(TANGENT - out_ * dot(TANGENT, out_));
			vec3 up = cross(out_, along);
			vec3 ray = normalize(VERTEX);
			vec3 way = vec3(dot(ray, along), dot(ray, up), max(-dot(ray, out_), 0.05)); // z: into the wall
			vec2 per_metre = vec2(1.0, -1.0) / facade_size.yz; // of the picture
			float relief = 1.0 - smoothstep(facade_rooms.x * 0.6, facade_rooms.x, far);
			vec2 at = UV;
			const float DEEP = 0.24;
			float depth = min((1.0 - texture(texture_roughness, at).r) * 0.5, DEEP);
			if (relief > 0.0) {
				vec2 slope = way.xy / way.z * per_metre * relief;
				int steps = int(facade_rooms.w);
				float layer = DEEP / float(steps);
				float went = 0.0;
				float before = depth;
				depth = min((1.0 - textureGrad(texture_roughness, at, gx, gy).r) * 0.5, DEEP);
				for (int i = 0; i < steps && went < depth - 0.004; i++) {
					before = depth - went;
					went += layer;
					depth = min((1.0 - textureGrad(texture_roughness, UV + slope * went, gx, gy).r) * 0.5, DEEP);
				}
				// between the last two steps
				float after = went - depth;
				float back = after > 0.0 ? after / max(after + before, 1e-4) : 0.0;
				went = max(went - layer * back, 0.0);
				at = UV + slope * went;
				vec4 seen = textureGrad(texture_albedo, at, gx, gy);
				ALBEDO = albedo.rgb * seen.rgb%s;
				ROUGHNESS = textureGrad(texture_roughness, at, gx, gy).g * roughness;
				NORMAL_MAP = textureGrad(texture_normal, at, gx, gy).rgb;
				// the sides and the corners of an opening get less light from the sky
				vec2 texel = vec2(0.10) * abs(per_metre);
				float around = 0.25 * (textureGrad(texture_roughness, at + vec2(texel.x, 0.0), gx, gy).r + textureGrad(texture_roughness, at - vec2(texel.x, 0.0), gx, gy).r
						+ textureGrad(texture_roughness, at + vec2(0.0, texel.y), gx, gy).r + textureGrad(texture_roughness, at - vec2(0.0, texel.y * 1.6), gx, gy).r);
				float here = textureGrad(texture_roughness, at, gx, gy).r;
				AO = 1.0 - clamp((min(around, 1.0) - max(here, 0.52)) * 1.1, 0.0, 0.55) * relief;
				AO_LIGHT_AFFECT = 0.35;
			}
			float glass = smoothstep(0.36, 0.46, (1.0 - textureGrad(texture_roughness, at, gx, gy).r) * 0.5);
			float rooms = glass * (1.0 - smoothstep(facade_rooms.y * 0.6, facade_rooms.y, far));
			if (rooms > 0.0) {
				vec2 cell = at * facade_grid.xy;
				vec2 which = floor(cell);
				vec2 in_cell = cell - which;
				vec2 metres = facade_size.yz / facade_grid.xy;
				vec3 id = vec3(which, dot(facade_seed, vec3(1.0, 7.0, 13.0)));
				float turned = facade_hash(id + 91.0);
				vec3 room = vec3(metres, facade_size.w > 1.5 ? 14.0 : facade_size.w > 0.5 ? 6.0 : 3.2 + 2.0 * turned);
				if (facade_size.w > 0.5) { // offices: one room for two bays
					float pair = mod(which.x, 2.0);
					id.x -= pair;
					room.x *= 2.0;
					in_cell.x = (in_cell.x + pair) * 0.5;
				}
				vec3 from = vec3(in_cell.x * room.x, (1.0 - in_cell.y) * room.y, 0.0);
				vec3 inside = facade_room(from, way, room, id, facade_size.w) * facade_rooms.z;
				// a pane takes a little of the light, tinted ones more: the picture has their colour
				vec3 tint = facade_size.w > 0.5 ? clamp(ALBEDO * 9.0, 0.12, 1.0) : vec3(0.85, 0.9, 0.88);
				ALBEDO = mix(ALBEDO, inside * tint, rooms);
				ROUGHNESS = mix(ROUGHNESS, 0.05, rooms);
				// no two panes hang exactly alike: each mirrors another piece of the sky
				vec2 lean = vec2(facade_hash(id + 11.0), facade_hash(id + 17.0)) - 0.5;
				NORMAL_MAP = mix(NORMAL_MAP, vec3(0.5 + lean * 0.02, 1.0), rooms);
			}
		}
	}
"""


static func lines(kind: SurfaceShader.Kind) -> SurfaceShader.Lines:
	return SurfaceShader.Lines.new(HEAD, VERTEX, FRAGMENT % (" * COLOR.rgb" if kind.vertex_colors else ""))
