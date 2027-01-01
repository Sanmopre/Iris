extends RefCounted
## Shader code of TileMotion: how the things that the tiles mark (extras.motion) move. The kinds and their numbers are described in
## docs/guide/moving.md of spain_tileset_generator, which writes them.

const SurfaceShader := preload("res://addons/cesium_godot/atmosphere/surface_shader.gd")

const GLOBALS := {
	&"tile_motion_wind": RenderingServer.GLOBAL_VAR_TYPE_VEC4,
	&"tile_motion_turn": RenderingServer.GLOBAL_VAR_TYPE_VEC4,
	&"tile_motion_lamps": RenderingServer.GLOBAL_VAR_TYPE_VEC4,
	&"tile_motion_sea": RenderingServer.GLOBAL_VAR_TYPE_VEC4,
}

## Seconds of a round of the traffic lights.
const ROUND := 60.0

const HEAD := """
global uniform vec4 tile_motion_wind;  // xyz: where the wind blows to (world, level), w: speed (m/s)
global uniform vec4 tile_motion_turn;  // xyz: where the turbines look (world, level), w: how far their rotors have turned (rad)
global uniform vec4 tile_motion_lamps; // x: moment in the round of the traffic lights (s), y: how bright their lamps are drawn, z: s for falling water
global uniform vec4 tile_motion_sea; // x: the tide (m), y: how high the water in a harbour heaves (m), z: s for it
global uniform mat4 plant_wind_earth;  // world -> coordinates fixed to the Earth; and the gusts of PlantWind, so that all moves with them
global uniform vec4 plant_wind_gusts_a;
global uniform vec4 plant_wind_gusts_b;
global uniform vec4 plant_wind_swing;
global uniform sampler3D plant_wind_noise : filter_linear, repeat_enable;
uniform vec4 motion_values = vec4(0.0);

vec3 motion_up(vec3 at) {
	return normalize(at + vec3(0.0, 6371000.0, 0.0));
}

vec3 motion_earth(vec3 at) {
	return (plant_wind_earth * vec4(at, 1.0)).xyz;
}

// The wind at a place with its gusts, m/s.
float motion_speed(vec3 at) {
	vec3 e = motion_earth(at);
	float gust = mix(textureLod(plant_wind_noise, (e - plant_wind_gusts_a.xyz) / 128.0, 0.0).r,
			textureLod(plant_wind_noise, (e - plant_wind_gusts_b.xyz) / 128.0, 0.0).r, plant_wind_gusts_b.w);
	return tile_motion_wind.w * (0.55 + 0.9 * smoothstep(0.25, 0.75, gust));
}

mat3 motion_turned(vec3 axis, float angle) {
	float c = cos(angle);
	float s = sin(angle);
	vec3 k = axis * (1.0 - c);
	return mat3(k * axis.x + vec3(c, axis.z * s, -axis.y * s), k * axis.y + vec3(-axis.z * s, c, axis.x * s),
			k * axis.z + vec3(axis.y * s, -axis.x * s, c));
}

// What hangs swings around the line it hangs from. deep: metres below that line; moment: its own, 0..1
vec3 motion_hang(vec3 at, float deep, float moment, vec3 light) {
	float speed = motion_speed(at);
	float ease = light.x > 0.0 ? light.x : 1.0; // how easily the wind lifts it: a thick wire 1, washing 8
	float lifted = atan(ease * 0.00135 * speed * speed);
	vec4 swing = plant_wind_swing + moment * vec4(6.2832, 12.5664, 18.8496, 25.1327);
	float wave = ease > 2.0 ? 0.55 * sin(swing.y) + 0.45 * sin(swing.z) : sin(swing.x);
	float angle = lifted * (1.0 + 0.45 * wave) + 0.02 * wave * min(speed, 5.0) * min(ease, 3.0);
	vec3 up = motion_up(at);
	vec3 to = tile_motion_wind.xyz;
	vec3 moved = (to * sin(angle) + up * (1.0 - cos(angle))) * deep;
	if (light.y > 0.0) { // cloth ripples
		vec3 side = cross(up, to);
		float away = dot(at, side) * 9.0;
		moved += (to * sin(swing.w + deep * 7.0 + away) + side * 0.5 * sin(swing.z + deep * 5.0)) * light.y * min(deep, 0.6) * min(speed / 4.0, 1.5);
	}
	return moved;
}
"""

## End of vertex(), by the kind. A vertex goes to `at` (world); `turn` turns its normal.
const START := """
	{
		vec3 at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
		vec3 foot = MODEL_MATRIX[3].xyz;
		vec3 up = motion_up(foot);
		mat3 turn = mat3(1.0);
"""

const END := """
		mat3 there = mat3(MODEL_MATRIX);
		mat3 back = inverse(there);
		VERTEX = back * (at - foot);
		turn = back * turn * there;
		NORMAL = normalize(turn * NORMAL);
		TANGENT = turn * TANGENT;
		BINORMAL = turn * BINORMAL;
	}
"""

## The nacelle looks into the wind, and the rotor goes around the tower with it. motion_values: x how far the rotor's middle stands
## in front of the tower's axis, y revolutions a minute at full power (both of the model at scale 1).
const FACE := """
		vec3 front = MODEL_MATRIX[2].xyz;
		float size = length(front);
		front -= up * dot(front, up);
		front = normalize(front);
		vec3 wanted = tile_motion_turn.xyz;
		float yaw = dot(wanted, wanted) > 0.5 ? atan(dot(cross(front, wanted), up), dot(front, wanted)) : 0.0;
"""

const ROTOR := FACE + """
		// Small ones turn faster, in quarters of the speed, so that the angle may start again after 8 pi
		float quick = clamp(round(4.0 / max(size, 0.05)), 2.0, 16.0) * 0.25;
		float place = textureLod(plant_wind_noise, motion_earth(foot) / 256.0, 0.0).g * 40.0;
		mat3 spin = motion_turned(front, -(tile_motion_turn.w * quick + place));
		vec3 tower = foot - front * motion_values.x * size;
		mat3 around = motion_turned(up, yaw);
		at = tower + around * (foot - tower + spin * (at - foot));
		turn = around * spin;
"""

const YAW := FACE + """
		turn = motion_turned(up, yaw);
		at = foot + turn * (at - foot);
"""

## motion_values: x how easily the wind lifts it, y how much it ripples, z 1: neighbours do not swing in step.
const HANG := """
		float moment = UV.y;
		if (motion_values.z > 0.5) {
			moment += textureLod(plant_wind_noise, motion_earth(foot) / 16.0, 0.0).g * 5.0;
		}
		at += motion_hang(at, UV.x, moment, motion_values.xyz);
"""

## Its size, a hair more than 1, carries the numbers of the place on its wire.
const ON_WIRE := """
		at += motion_hang(foot, max(length(MODEL_MATRIX[0].xyz) - 1.0, 0.0) * 1000.0, (length(MODEL_MATRIX[1].xyz) - 1.0) * 100.0, vec3(1.0, 0.0, 0.0));
"""

## A flag on a pole at the model's origin, made flying along its x axis. motion_values.x: how long it is.
const FLAG := """
		float speed = motion_speed(foot);
		vec3 to = tile_motion_wind.xyz;
		vec3 side = cross(to, up);
		float size = length(MODEL_MATRIX[1].xyz);
		float along = abs(VERTEX.x);
		float share = clamp(along / max(motion_values.x, 0.1), 0.0, 1.0);
		float sheet = sign(NORMAL.z);
		float moment = textureLod(plant_wind_noise, motion_earth(foot) / 16.0, 0.0).g * 25.0;
		vec2 swing = plant_wind_swing.wz + moment * vec2(4.0, 2.0);
		// Hanging down in still air, straight out in a good wind
		float sinks = mix(1.35, 0.06, smoothstep(0.5, 9.0, speed)) + 0.07 * sin(swing.y * 1.0 + 1.0);
		float height = VERTEX.y + 0.16 * pow(share, 1.6) - 0.10 * share * cos(sinks) ;
		float folds = 5.2;
		float deep = 0.13 * pow(share, 0.7) * smoothstep(0.2, 3.0, speed) + 0.10 * share * (1.0 - smoothstep(0.5, 5.0, speed));
		float a = along * folds + height * 0.8;
		float wave = sin(a - swing.x) + 0.35 * sin(a * 0.45 - swing.y);
		float slope = (cos(a - swing.x) * folds + 0.35 * 0.45 * folds * cos(a * 0.45 - swing.y)) * deep;
		vec3 out_there = to * cos(sinks) - up * sin(sinks);
		at = foot + (up * height + out_there * along * mix(1.0, 0.93, share) + side * (wave * deep + sheet * 0.003)) * size;
		vec3 normal = normalize(side - out_there * slope) * sheet;
		NORMAL = normalize(transpose(mat3(MODEL_MATRIX)) * normal);
		VERTEX = inverse(mat3(MODEL_MATRIX)) * (at - foot);
	}
"""

## A windsock, made blowing to the north-east. UV: how far a vertex is from the pole to the east and to the north (m).
const WINDSOCK := """
		foot = at - vec3(UV.x, 0.0, -UV.y);
		up = motion_up(foot);
		float speed = motion_speed(foot);
		vec3 to = tile_motion_wind.xyz;
		vec3 side = cross(up, to);
		float along = (UV.x + UV.y) * 0.70711;
		float across = (UV.y - UV.x) * 0.70711;
		float share = clamp((along - 0.1) / 3.6, 0.0, 1.0);
		float sinks = mix(0.95, 0.03, smoothstep(0.5, 7.7, speed)) + 0.04 * sin(plant_wind_swing.z + share * 3.0);
		float wag = (0.10 * sin(plant_wind_swing.y) + 0.05 * sin(plant_wind_swing.z - share * 4.0)) * share * along;
		vec3 way = to * cos(sinks) - up * sin(sinks);
		vec3 was = vec3(0.70711, 0.0, -0.70711);
		vec3 was_side = vec3(-0.70711, 0.0, -0.70711);
		at = foot + up * 0.7 * share * share + way * along + side * (wag - across);
		vec3 n = mat3(MODEL_MATRIX) * NORMAL;
		n = way * dot(n, was) - side * dot(n, was_side) + cross(side, way) * n.y * sign(dot(cross(side, way), up));
		mat3 around = inverse(mat3(MODEL_MATRIX));
		VERTEX = around * (at - MODEL_MATRIX[3].xyz);
		NORMAL = normalize(around * n);
	}
"""

const JET := """
		// Threads of water: thicker and thinner places that fall
		float falls = VERTEX.y * 21.0 + tile_motion_lamps.z * 12.5664 + atan(VERTEX.x, VERTEX.z) * 5.0;
		at += mat3(MODEL_MATRIX) * NORMAL * (0.35 * sin(falls) + 0.25 * sin(falls * 1.75 + 2.0)) * 0.006;
		motion_at = VERTEX;
"""

const PLACE := """
		motion_at = motion_earth(at);
"""

const JET_LOOK := """
	{
		float turn = atan(motion_at.x, motion_at.z) * 3.0;
		float broken = textureLod(plant_wind_noise, vec3(turn, motion_at.y * 0.55 + tile_motion_lamps.z * 1.25, 0.3), 0.0).r;
		if (broken < 0.42) {
			discard;
		}
		ROUGHNESS = 0.08;
		ALBEDO = mix(ALBEDO, vec3(0.92), smoothstep(0.55, 0.7, broken));
	}
"""

const RIPPLES := """
	{
		vec3 p = motion_at * vec3(1.0) / 0.9;
		float t = tile_motion_lamps.z;
		vec3 a = textureLod(plant_wind_noise, p + vec3(0.25, 0.125, -0.25) * t, 0.0).rgb;
		vec3 b = textureLod(plant_wind_noise, p * 2.0 + vec3(-0.25, 0.375, 0.125) * t, 0.0).gbr;
		NORMAL = normalize(NORMAL + (a + b - 1.0) * 0.22);
	}
"""

## Boats at their berths and pontoons rise and fall with the tide, and heave a little. The long waves of a harbour move a boat as a whole,
## so that no vertex needs to know which boat it belongs to. motion_values.x 1: a gangway, UV.x how much of it a vertex follows.
const AFLOAT := """
		up = motion_up(at);
		vec3 e = motion_earth(at);
		float t = tile_motion_sea.z;
		float heave = 0.5 * sin(e.x * 0.0982 + e.y * 0.0491 + t * 1.5708) + 0.3 * sin(e.y * 0.1227 - e.x * 0.0736 + e.z * 0.0491 + t * 1.9635)
				+ 0.2 * sin((e.x + e.z) * 0.1473 - t * 2.3562);
		at += up * (tile_motion_sea.x + tile_motion_sea.y * heave) * (motion_values.x > 0.5 ? UV.x : 1.0);
"""

## A lamp of a traffic light. motion_values.x: 0 red, 1 amber, 2 green, 3 stop and 4 walk for those on foot. Streets that cross
## have their green one after the other: lights along one line belong together. The round starts later the farther east, 17 m for a
## second, as on a street with a green wave; the lamps of one crossing are at most a second or two apart, less than all have red.
const SIGNAL := """
		vec3 e = motion_earth(foot);
		vec3 way = MODEL_MATRIX[2].xyz;
		float crossing = way.z * way.z < way.x * way.x ? 30.0 : 0.0;
		motion_at = vec3(mod(tile_motion_lamps.x + (e.x + e.y) * 60.0 / 1024.0 + crossing, 60.0));
"""

const SIGNAL_LOOK := """
	{
		float at = motion_at.x;
		int lamp = int(motion_values.x + 0.5);
		bool on = lamp == 0 ? at >= 27.0 : lamp == 1 ? at >= 24.0 && at < 27.0 : lamp == 2 ? at < 24.0
				: lamp == 3 ? !(at >= 30.0 && at < 54.0) : at >= 30.0 && at < 49.0 || at >= 49.0 && at < 54.0 && fract(at) < 0.5;
		vec3 color = lamp == 0 || lamp == 3 ? vec3(1.0, 0.035, 0.015) : lamp == 1 ? vec3(1.0, 0.36, 0.01) : vec3(0.02, 0.85, 0.38);
		ALBEDO = color * (on ? 0.6 : 0.09);
		EMISSION = on ? color * tile_motion_lamps.y : vec3(0.0);
	}
"""


## What is added for a kind of motion; null: a kind that is not known here, or that is not drawn by a shader.
static func lines(kind: String) -> SurfaceShader.Lines:
	const VARYING := "varying vec3 motion_at;\n"
	match kind:
		"rotor": return SurfaceShader.Lines.new(HEAD, START + ROTOR + END)
		"yaw": return SurfaceShader.Lines.new(HEAD, START + YAW + END)
		"hang": return SurfaceShader.Lines.new(HEAD, START + HANG + END)
		"on_wire": return SurfaceShader.Lines.new(HEAD, START + ON_WIRE + END)
		"flag": return SurfaceShader.Lines.new(HEAD, START + FLAG)
		"windsock": return SurfaceShader.Lines.new(HEAD, START + WINDSOCK)
		"afloat": return SurfaceShader.Lines.new(HEAD, START + AFLOAT + END)
		"jet": return SurfaceShader.Lines.new(HEAD + VARYING, START + JET + END, JET_LOOK)
		"ripples": return SurfaceShader.Lines.new(HEAD + VARYING, START + PLACE + END, RIPPLES)
		"signal": return SurfaceShader.Lines.new(HEAD + VARYING, START + SIGNAL + END, SIGNAL_LOOK)
	return null
