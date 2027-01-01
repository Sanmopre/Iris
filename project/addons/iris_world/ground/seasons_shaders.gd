extends RefCounted
## Shader code of Seasons: what the time of the year does to the photo of the ground, and to leaves.

const SurfaceShader := preload("res://addons/cesium_godot/atmosphere/surface_shader.gd")

const GLOBALS := {
	&"season_grass": RenderingServer.GLOBAL_VAR_TYPE_VEC4,
	&"season_crops": RenderingServer.GLOBAL_VAR_TYPE_VEC4,
	&"season_leaves": RenderingServer.GLOBAL_VAR_TYPE_VEC4,
	&"season_growing": RenderingServer.GLOBAL_VAR_TYPE_VEC4,
	&"season_fields": RenderingServer.GLOBAL_VAR_TYPE_SAMPLER2DARRAY,
	&"season_fields_frame": RenderingServer.GLOBAL_VAR_TYPE_MAT4,
	&"season_fields_when": RenderingServer.GLOBAL_VAR_TYPE_VEC4,
}

const HEAD := """
global uniform vec4 season_grass;  // green 0..1, height of the growth 0..1, flowers 0..1, w: strength of the seasons (0 = off)
global uniform vec4 season_crops;  // green, gold, bare soil (each 0..1), w: green under the trees
global uniform vec4 season_leaves; // leaves on the trees 0..1, their autumn colour 0..1, fresh green of spring 0..1, fallen leaves 0..1
global uniform vec4 season_growing; // height of cereals 0..1, of maize and sunflowers 0..1, blossom on fruit trees 0..1
global uniform sampler2DArray season_fields : filter_linear, repeat_disable; // measured green of each month (Sentinel-2), 0..1
global uniform mat4 season_fields_frame; // world -> the picture (xz: 0..1)
global uniform vec4 season_fields_when;  // the two months to mix, the share of the second, w: 1 = there is a picture

// How green the satellite saw this place at this time of the year; below 0: not known
float season_seen(vec3 world) {
	if (season_fields_when.w < 0.5) {
		return -1.0;
	}
	vec2 uv = (season_fields_frame * vec4(world, 1.0)).xz;
	vec2 edge = min(uv, 1.0 - uv);
	if (min(edge.x, edge.y) <= 0.0) {
		return -1.0;
	}
	float a = textureLod(season_fields, vec3(uv, season_fields_when.x), 0.0).r;
	float b = textureLod(season_fields, vec3(uv, season_fields_when.y), 0.0).r;
	return mix(a, b, season_fields_when.z);
}
"""

## Needs `world` of the pixel; kind: land-cover class. The texture of the photo stays, its colour changes.
const GROUND := """
vec3 season_ground(vec3 c, int kind, float green, float pale, float patches, vec3 world) {
	if (season_grass.w <= 0.0 || kind == 0 || kind == 1 || kind == 8 || kind == 11) {
		return c;
	}
	float l = dot(c, vec3(0.2126, 0.7152, 0.0722));
	float sum = c.r + c.g + c.b + 0.004;
	// What can turn green: dry growth is yellow, rock and paving have no colour. Dark green is a tree, which has its own seasons
	float warm = smoothstep(0.05, 0.16, (c.r - c.b) / sum) * (1.0 - pale);
	float tree = green * (1.0 - smoothstep(0.03, 0.12, l));
	float grows = clamp(max(warm, green), 0.0, 1.0) * (1.0 - tree);
	float want = season_grass.x;
	float gold = 1.0;
	float bare = 0.0;
	if (kind == 6) {
		want = season_crops.x;
		gold = max(season_crops.y, 0.25);
		bare = season_crops.z;
	} else if (kind >= 12) {
		want = season_crops.w;
		bare = 0.35 * (1.0 - want);
	} else if (kind == 7) {
		grows *= max(green, warm * 0.35); // gardens; bare yards stay
		want = max(want, 0.45);
	} else if (kind == 9 || kind == 10) {
		grows *= 0.35;
	} else if (kind == 4 || kind == 3) {
		grows *= 0.75;
	}
	float seen = season_seen(world);
	if (seen >= 0.0 && kind != 7) {
		want = seen;
		bare *= 1.0 - smoothstep(0.25, 0.5, seen);
	}
	want = clamp(want + (patches - 0.5) * 0.5 * want * (1.0 - want) * 4.0 * 0.6, 0.0, 1.0);
	vec3 lush = vec3(0.62, 1.16, 0.26) * mix(l, 0.105, 0.45);
	vec3 straw = vec3(1.30, 0.99, 0.52) * min(mix(l, 0.27, 0.35 * gold), l * 1.6 + 0.01); // (what lies in shade in the photo stays dark)
	vec3 earth = vec3(1.38, 0.93, 0.60) * mix(l, 0.13, 0.55);
	vec3 now = mix(mix(straw, earth, bare), lush, want);
	// A photo that already shows it keeps its own colour
	float other = smoothstep(0.08, 0.45, abs(want - green));
	return mix(c, now, grows * season_grass.w * 0.92 * max(other, bare * 0.8));
}
"""

## Leaves and standing crops of the tileset. In the vertex stage: before the wind.
const PLANT_HEAD := """
uniform vec4 season_autumn; // the colour, and the share of dry leaves that stays on
uniform bool season_blossoms;
uniform int season_growth;  // 0: a tree, 1: cereal, 2: stubble, 3: a summer crop, 4: wild grass
varying vec3 season_at;     // the place in the plant at rest
varying float season_own;   // of this plant, 0..1

float season_hash(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}
"""

const TREE_VERTEX := """
	season_at = VERTEX;
	season_own = season_hash(floor(MODEL_ROOT * 4.0) + 0.5);
"""

## Which leaves are on the tree: those whose s_lump is at most s_stay.
const STAYS := """
		float s_lump = season_hash(floor(season_at * GRAIN) + 0.5);
		float s_leaves = clamp(season_leaves.x + (season_own - 0.5) * 0.9 * season_leaves.x * (1.0 - season_leaves.x) * 4.0 * 0.5, 0.0, 1.0);
		float s_flower = season_blossoms ? clamp(season_growing.z * 1.4 - 0.4 * season_own, 0.0, 1.0) : 0.0;
		float s_stay = max(max(s_leaves, season_autumn.w), max(s_flower * 0.75, BARE));
"""

const TREE := """
	if (season_grass.w > 0.0) {
		// Each tree is a little ahead or behind, the top of a crown before its foot
STAYS
		if (s_lump > s_stay) {
			ALPHA = 0.0;
		}
		float s_turned = clamp(season_leaves.y * 1.5 - 0.5 * season_own - 0.25 * s_lump, 0.0, 1.0) * step(0.001, season_leaves.y);
		float s_light = dot(ALBEDO, vec3(0.2126, 0.7152, 0.0722));
		vec3 s_colour = mix(ALBEDO, vec3(1.25, 1.3, 0.55) * (ALBEDO * 0.75 + s_light * 0.4), season_leaves.z * 0.6);
		vec3 s_old = season_autumn.rgb * (0.75 + 0.5 * season_hash(floor(season_at * GRAIN * 1.7))) * (s_light / 0.10);
		s_old = mix(s_old, vec3(0.24, 0.14, 0.075) * (s_light / 0.08), clamp(1.0 - season_leaves.x * 1.6, 0.0, 1.0) * 0.7);
		s_colour = mix(s_colour, clamp(s_old, 0.0, 0.85), s_turned * 0.92);
		s_colour = mix(s_colour, vec3(0.80, 0.66, 0.68) * (0.7 + 0.45 * s_lump), s_flower * (1.0 - s_leaves));
		TWIGS
		ALBEDO = s_colour;
		BACK
	}
"""

const FIELD_VERTEX := """
	season_at = VERTEX;
	season_own = 0.0;
	if (season_grass.w > 0.0 && CUSTOM1.w != 0.0) {
		float s_high = 1.0;
		if (season_growth == 1) { s_high = season_growing.x; }
		else if (season_growth == 3) { s_high = season_growing.y; }
		else if (season_growth == 4) { s_high = 0.4 + 0.6 * season_grass.y; }
		// Not there at all: under the ground
		VERTEX = CUSTOM1.xyz + (VERTEX - CUSTOM1.xyz) * max(s_high, 0.02);
	}
"""

const FIELD := """
	if (season_grass.w > 0.0 && (season_growth == 1 || season_growth == 4)) {
		float s_green = season_growth == 1 ? season_crops.x : season_crops.w;
		float s_light = dot(ALBEDO, vec3(0.2126, 0.7152, 0.0722));
		ALBEDO = mix(ALBEDO, vec3(0.55, 1.15, 0.22) * mix(s_light, 0.16, 0.5), smoothstep(0.05, 0.75, s_green) * 0.95);
	}
"""


static func plants(key: String, kind: SurfaceShader.Kind) -> SurfaceShader.Lines:
	if key == "field":
		return SurfaceShader.Lines.new(HEAD + PLANT_HEAD, FIELD_VERTEX, FIELD)
	var far := key != "tree"
	# (the card of TreeViews is not where the tree is: it says which place of the tree a pixel shows)
	var tree := TREE.replace("STAYS", STAYS)
	if key == "views":
		tree = tree.replace("season_at", "views_at")
	return SurfaceShader.Lines.new(HEAD + PLANT_HEAD,
			_tree_vertex(far),
			tree.replace("GRAIN", "5.0" if key == "far" else "2.6").replace("BARE", "0.42" if far else "0.0") \
			.replace("TWIGS", "s_colour = mix(vec3(0.115, 0.095, 0.078) * (0.6 + 0.8 * s_lump), s_colour, max(s_leaves, max(season_autumn.w, s_flower)));" if far else "") \
			.replace("BACK", "BACKLIGHT *= mix(vec3(1.0), vec3(1.5, 1.0, 0.5), s_turned);" if kind.backlight else ""))


static func _tree_vertex(far: bool) -> String:
	return TREE_VERTEX.replace("MODEL_ROOT", "vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), MODEL_MATRIX[0].x) * 97.0" if far \
			else "(CUSTOM1.xyz + vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), MODEL_MATRIX[0].x) * 97.0)")


## For a thermal twin (IRTwinShader): {head, vertex, leaves}: the same leaves are gone; `a` is the pixel's alpha there.
static func leaves(key: String) -> Dictionary:
	var far := key == "far"
	return {"head": HEAD + PLANT_HEAD, "vertex": _tree_vertex(far), "leaves": "if (season_grass.w > 0.0) {" \
			+ STAYS.replace("GRAIN", "5.0" if far else "2.6").replace("BARE", "0.42" if far else "0.0") + "\t\tif (s_lump > s_stay) { a = 0.0; }\n\t}"}
