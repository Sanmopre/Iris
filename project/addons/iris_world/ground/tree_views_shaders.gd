extends RefCounted
## Shader code of TreeViews: one card that turns to the camera and shows a tree from where the camera is.

const SurfaceShader := preload("res://addons/cesium_godot/atmosphere/surface_shader.gd")

const GLOBALS := {
	&"tree_views_earth": RenderingServer.GLOBAL_VAR_TYPE_MAT4,
	&"tree_views_noise": RenderingServer.GLOBAL_VAR_TYPE_SAMPLER3D,
}

## Each tree has a green of its own, by the place where it stands: the same for its leaves close up and for its picture far away.
const TINT_HEAD := """
global uniform mat4 tree_views_earth; // world -> coordinates fixed to the Earth, for the noise
global uniform sampler3D tree_views_noise : filter_linear, repeat_enable;
varying flat vec3 tree_tint;

vec3 tree_own_tint(vec3 foot) {
	vec3 n = textureLod(tree_views_noise, (tree_views_earth * vec4(foot, 1.0)).xyz / 8.0, 0.0).gba;
	n = clamp((n - 0.5) * 2.2, -1.0, 1.0);
	// darker or lighter, warmer or colder, duller or fresher
	return (1.0 + 0.24 * n.x) * vec3(1.0 + 0.17 * n.y, 1.0 + 0.04 * n.z, 1.0 - 0.17 * n.y - 0.08 * n.z);
}
"""

const LEAVES_VERTEX := """
	tree_tint = tree_own_tint((MODEL_MATRIX * vec4(CUSTOM1.xyz, 1.0)).xyz);
"""

## The leaves' normals point out of the crown, whichever side of a twig is seen: turned to the eye, as Godot does with the back of a
## surface, half of them would face into the tree.
const LEAVES := """
	ALBEDO *= tree_tint;
	NORMAL = FRONT_FACING ? NORMAL : -NORMAL;
"""

## The pictures are those of scripts/tree_views.py in blender_procedural_generation (layout, axes): change both or none.
## Everything is worked out in the coordinates of the model, so trees may be stretched.
const VIEWS_HEAD := """
uniform vec4 views_ball;  // the middle and the radius of what every picture shows
uniform sampler2D views_colour : source_color, filter_linear_mipmap, repeat_disable; // a: how much of it the tree covers
uniform sampler2D views_normal : filter_linear_mipmap, repeat_disable; // a: height over the middle of the ball, towards the eye
varying vec3 views_p;          // the point on the card
varying flat vec4 views_eye;   // the eye, or (w = 0) the direction to it
varying flat vec2 views_cell;  // the picture that is nearest to the direction of view, with fractions
varying flat mat3 views_turn;  // model -> view

const float VIEWS = GRID;

vec3 views_direction(vec2 cell) {
	vec2 a = cell / (VIEWS - 1.0) * 2.0 - 1.0;
	float x = (a.x + a.y) * 0.5;
	float z = (a.x - a.y) * 0.5;
	return normalize(vec3(x, max(1.0 - abs(x) - abs(z), 0.0), z));
}

vec3 views_right(vec3 d) {
	return d.y < 0.999 ? normalize(vec3(d.z, 0.0, -d.x)) : vec3(1.0, 0.0, 0.0);
}

// One picture, where the ray from the eye meets what it shows
void views_look(vec2 cell, float share, vec3 ray, float lod, inout vec4 colour, inout vec3 normal, inout vec3 at) {
	if (share < 0.004) {
		return;
	}
	vec3 d = views_direction(cell);
	vec3 right = views_right(d);
	vec3 up = cross(d, right);
	float slope = min(dot(ray, d), -0.25);
	vec3 from = views_p - views_ball.xyz;
	vec3 q = from - ray * (dot(from, d) / slope);
	vec2 k = vec2(dot(q, right), -dot(q, up)) / views_ball.w;
	if (max(abs(k.x), abs(k.y)) > 1.25) {
		return;
	}
	float high = textureLod(views_normal, (cell + clamp(k * 0.5 + 0.5, 0.01, 0.99)) / VIEWS, lod).a * 2.0 - 1.0;
	q += ray * (high * views_ball.w / slope);
	k = vec2(dot(q, right), -dot(q, up)) / views_ball.w;
	if (max(abs(k.x), abs(k.y)) > 0.99) {
		return;
	}
	vec2 uv = (cell + k * 0.5 + 0.5) / VIEWS;
	vec4 c = textureLod(views_colour, uv, lod);
	float w = c.a * share;
	colour += vec4(c.rgb * w, w);
	normal += (textureLod(views_normal, uv, lod).rgb * 2.0 - 1.0) * w;
	at += q * w;
}
"""

const VIEWS_VERTEX := """
	{
		mat4 v_back = inverse(MODEL_MATRIX);
		bool v_parallel = PROJECTION_MATRIX[3][3] > 0.5; // (the sun's shadows, maps)
		views_eye = v_parallel ? v_back * vec4(INV_VIEW_MATRIX[2].xyz, 0.0) : v_back * vec4(INV_VIEW_MATRIX[3].xyz, 1.0);
		vec3 v_to = v_parallel ? views_eye.xyz : views_eye.xyz - views_ball.xyz;
		float v_far = max(length(v_to), 0.001);
		vec3 v_d = v_to / v_far;
		vec3 v_right = views_right(v_d);
		float v_wide = v_parallel ? 1.0 : inversesqrt(max(1.0 - views_ball.w * views_ball.w / (v_far * v_far), 0.25));
		// (the first of the crossed cards has its corners in UV2, the others fold up)
		vec2 v_corner = abs(UV2.x) < 1.5 ? UV2 : vec2(0.0);
		VERTEX = views_ball.xyz + (v_right * v_corner.x + cross(v_d, v_right) * v_corner.y) * (views_ball.w * v_wide);
		NORMAL = v_d;
		views_p = VERTEX;
		views_turn = mat3(VIEW_MATRIX) * mat3(MODEL_MATRIX);
		vec3 v_half = vec3(v_d.x, max(v_d.y, 0.0), v_d.z);
		v_half /= max(abs(v_half.x) + v_half.y + abs(v_half.z), 0.001);
		views_cell = clamp(vec2(v_half.x + v_half.z, v_half.x - v_half.z) * 0.5 + 0.5, 0.0, 1.0) * (VIEWS - 1.0);
		tree_tint = tree_own_tint(MODEL_MATRIX[3].xyz);
	}
"""

## Leaves `views_at`, the place in the tree at rest, for the lines that follow (Seasons).
const VIEWS := """
	vec3 views_ray = normalize(views_eye.w > 0.5 ? views_p - views_eye.xyz : -views_eye.xyz);
	float views_texel = views_ball.w * 2.0 * VIEWS / float(textureSize(views_colour, 0).x);
	float views_lod = clamp(log2(max(length(dFdx(views_p)), length(dFdy(views_p))) / views_texel) - 0.35, 0.0, 4.0);
	vec2 views_first = min(floor(views_cell), vec2(VIEWS - 2.0));
	vec2 views_part = views_cell - views_first;
	bool views_lower = views_part.x > views_part.y;
	vec4 views_sum = vec4(0.0);
	vec3 views_n = vec3(0.0);
	vec3 views_at = vec3(0.0);
	views_look(views_first, 1.0 - max(views_part.x, views_part.y), views_ray, views_lod, views_sum, views_n, views_at);
	views_look(views_first + (views_lower ? vec2(1.0, 0.0) : vec2(0.0, 1.0)), abs(views_part.x - views_part.y), views_ray, views_lod, views_sum, views_n, views_at);
	views_look(views_first + vec2(1.0), min(views_part.x, views_part.y), views_ray, views_lod, views_sum, views_n, views_at);
	float views_w = max(views_sum.a, 0.0001);
	views_at = views_at / views_w + views_ball.xyz;
	ALBEDO = albedo.rgb * views_sum.rgb / views_w * tree_tint;
	ALPHA = views_sum.a;
	ALPHA_SCISSOR_THRESHOLD = 0.4;
	vec3 views_squared = vec3(dot(views_turn[0], views_turn[0]), dot(views_turn[1], views_turn[1]), dot(views_turn[2], views_turn[2]));
	NORMAL = normalize(views_turn * ((views_n + vec3(0.0, 0.0001, 0.0)) / views_squared));
	// The surface of the tree, not the card: for shadows on it, for trees that grow into each other and into the ground
	vec3 views_place = VERTEX + views_turn * (views_at - views_p);
"""

## Left out far away: with a depth of its own, no picture that stands behind others can be skipped, and woods have many.
const VIEWS_DEPTH := """
	DEPTH = FRAGCOORD.z;
	if (views_eye.w > 0.5) {
		vec4 views_clip = PROJECTION_MATRIX * vec4(views_place, 1.0);
		DEPTH = clamp(views_clip.z / views_clip.w, 0.0, 1.0);
		LIGHT
	}
"""


static func leaves() -> SurfaceShader.Lines:
	return SurfaceShader.Lines.new(TINT_HEAD, LEAVES_VERTEX, LEAVES)


static func views(grid: int, lit: bool, distant: bool) -> SurfaceShader.Lines:
	return SurfaceShader.Lines.new(TINT_HEAD + VIEWS_HEAD.replace("GRID", "%d.0" % grid), VIEWS_VERTEX,
			VIEWS + ("" if distant else VIEWS_DEPTH.replace("LIGHT\n", "LIGHT_VERTEX = views_place;\n" if lit else "\n")))
