class_name Lightning
extends Node3D
## Lightning in the storms around: every cumulonimbus (VolumetricClouds.storms_near) flashes some times a minute. Most
## flashes stay in the cloud and light it from within; some go to the ground, with a branched channel that lights the land around it.
##
## When, where and how it flashes follows from the storm and the time alone (IrisTime, flash_of), so several computers
## showing one scene draw the same flash in the same frame. A flash is a few strokes of light, some hundredths of a second
## apart, in the same channel.
##
## Its light is given in candela like every other lamp, so by day a flash is a flicker in a grey cloud and at night it shows
## the whole land.

## Flashes a minute of a storm (0: no lightning).
@export_range(0.0, 60.0, 0.5) var flashes_per_minute := 9.0
## The share of them that goes to the ground.
@export_range(0.0, 1.0) var ground_share := 0.35
@export_range(0.0, 10.0) var brightness := 1.0
## Storms within so many metres are drawn with lightning.
@export var reach := 140000.0

## Luminous intensity (cd) of a stroke to the ground and of one in the cloud.
const STROKE := 1.6e9
const IN_CLOUD := 1.0e9
## The time is cut into pieces (s), with one flash at most in each, for each storm.
const PIECE := 1.8
## The longest flash (s).
const LONGEST := 0.75
## Lights that the land gets at the same time, and channels drawn.
const LIGHTS := 2
## The most that a flash gives, in what the screen shows of it (cd times the exposure): at night the picture is exposed for
## moonlight, and all of a flash would only be a white screen.
const MOST_SHOWN := 4.0e7
## Colour of the channel: some 30000 K.
const COLOUR := Color(0.74, 0.83, 1.0)

@export var clouds: VolumetricClouds
@export var atmosphere: Atmosphere

## Flashes that light something now, brightest first: dictionaries with storm, ground (bool), position (engine), light (cd),
## key (of the channel).
var now_lit: Array[Dictionary] = []

var _lights: Array[OmniLight3D] = []
var _bolts: Array[MeshInstance3D] = []
var _shown := ["", ""] # the channel in each of _bolts


func _ready() -> void:
	process_priority = IrisOrder.TRAILS
	for i in LIGHTS:
		var light := OmniLight3D.new()
		light.light_color = COLOUR
		light.omni_range = 16000.0
		light.omni_attenuation = 2.0
		light.light_specular = 0.6
		light.light_cull_mask = ~IrisFx.PARTICLE_LAYER
		light.visible = false
		add_child(light)
		_lights.append(light)
		var bolt := MeshInstance3D.new()
		var material := ShaderMaterial.new()
		material.shader = preload("lightning.gdshader")
		IrisFx.cloud_mask(material)
		bolt.material_override = material
		bolt.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		bolt.layers = IrisFx.PARTICLE_LAYER
		bolt.set_meta(&"ir_ignore", true)
		bolt.visible = false
		add_child(bolt)
		_bolts.append(bolt)


func _process(_delta: float) -> void:
	now_lit.clear()
	if clouds == null or atmosphere == null:
		return
	if flashes_per_minute > 0.0 and brightness > 0.0:
		var time := IrisTime.now()
		for storm in clouds.storms_near(reach):
			var flash := flash_of(storm, floori(time / PIECE))
			var lit := light_at(flash, fposmod(time, PIECE))
			if lit > 0.002:
				var shown := MOST_SHOWN / maxf(atmosphere.exposure, 1e-9)
				var strength := STROKE if flash.ground else IN_CLOUD
				flash["light"] = lit * brightness * strength / (1.0 + strength / shown)
				now_lit.append(flash)
	now_lit.sort_custom(func(a, b): return a.light > b.light)
	var inside: Array[Vector4] = []
	for flash in now_lit.slice(0, VolumetricClouds.MAX_FLASHES):
		# A channel to the ground glows in the cloud above it too
		var at: Vector3 = flash.position
		inside.append(Vector4(at.x, at.y, at.z, flash.light * (0.5 if flash.ground else 1.0)))
	clouds.flashes = inside
	_show(now_lit.slice(0, LIGHTS))


func _exit_tree() -> void:
	if is_instance_valid(clouds):
		clouds.flashes = [] as Array[Vector4]


## The flash of a storm in a piece of time, or {} when there is none: storm, ground, position (engine; in the cloud), strokes
## ([[start (s), strength], ...]) and key.
func flash_of(storm: Dictionary, piece: int) -> Dictionary:
	var rng := IrisFx.random([storm.id, piece])
	if rng.randf() > flashes_per_minute * PIECE / 60.0:
		return {}
	var ground := rng.randf() < ground_share
	var way := rng.randf() * TAU
	var from_middle: Vector3 = Vector3(cos(way), 0.0, sin(way)) * sqrt(rng.randf()) * storm.radius * 0.7
	var thick: float = storm.top - storm.base
	var up := thick * (rng.randf_range(0.04, 0.12) if ground else rng.randf_range(0.1, 0.65))
	var strokes := []
	var at := rng.randf_range(0.0, PIECE - LONGEST)
	for i in rng.randi_range(1, 5) if ground else rng.randi_range(2, 7):
		strokes.append([at, rng.randf_range(0.35, 1.0) if i > 0 else 1.0])
		at += rng.randf_range(0.035, 0.12)
	return {"storm": storm, "ground": ground, "position": storm.position + from_middle + Vector3.UP * up, "strokes": strokes,
			"key": "%d %d" % [storm.id, piece]}


## The light of a flash (0..1) at a moment of its piece of time: each stroke at once, then fading.
static func light_at(flash: Dictionary, time: float) -> float:
	var sum := 0.0
	for stroke in flash.get("strokes", []):
		var age: float = time - stroke[0]
		if age >= 0.0 and age < 0.4:
			sum += stroke[1] * (0.8 * exp(-age / 0.035) + 0.2 * exp(-age / 0.12))
	return minf(sum, 1.2)


# --- Drawing ----------------------------------------------------------------------------------

func _show(flashes: Array) -> void:
	for i in LIGHTS:
		var flash: Dictionary = flashes[i] if i < flashes.size() else {}
		_lights[i].visible = not flash.is_empty()
		_bolts[i].visible = not flash.is_empty() and flash.ground
		if flash.is_empty():
			continue
		var foot := _foot(flash)
		# The land gets the light from the middle of the channel; from inside the cloud, what comes through its base
		var from: Vector3 = (flash.position + foot) * 0.5 if flash.ground else flash.position
		_lights[i].position = from
		_lights[i].omni_range = 16000.0 if flash.ground else 22000.0
		_lights[i].light_energy = minf(flash.light * (1.0 if flash.ground else 0.12) * atmosphere.exposure / PI, 1e9)
		if not flash.ground:
			continue
		if _shown[i] != flash.key:
			_shown[i] = flash.key
			_bolts[i].mesh = channel(IrisFx.random(flash.key), foot - flash.position)
		_bolts[i].position = flash.position
		var material: ShaderMaterial = _bolts[i].material_override
		# Its light spread over a channel some metres wide; the air on the way takes its part
		var long := maxf(flash.position.distance_to(foot), 500.0)
		material.set_shader_parameter(&"luminance", flash.light / (long * 6.0) * atmosphere.exposure)
		material.set_shader_parameter(&"air", atmosphere.haze_extinction_km() / 1000.0 + 1.0e-5)
		IrisFx.cloud_mask(material)


## Where the channel meets the ground: down to the ellipsoid, the land hides the rest.
func _foot(flash: Dictionary) -> Vector3:
	var rng := IrisFx.random(flash.key + " foot")
	var down: float = flash.storm.base * 1.05
	var at: Vector3 = flash.position + Vector3(rng.randf_range(-0.45, 0.45), 0.0, rng.randf_range(-0.45, 0.45)) * down
	at.y = flash.storm.position.y - down
	return at


## The channel from (0, 0, 0) to `to` with its branches: ribbons that the shader turns to the camera.
static func channel(rng: RandomNumberGenerator, to: Vector3) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var main := _path(rng, Vector3.ZERO, to, 6, 0.2)
	_ribbon(st, main, 1.0, 1.0)
	var long := to.length()
	for i in rng.randi_range(7, 13):
		var start := rng.randi_range(main.size() / 12, main.size() * 3 / 4)
		var side := Vector3(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.3, -0.25), rng.randf_range(-1.0, 1.0)).normalized()
		var reach_of := long * rng.randf_range(0.08, 0.34) * (1.0 - 0.6 * start / main.size())
		var branch := _path(rng, main[start], main[start] + side * reach_of, 5, 0.2)
		var share := rng.randf_range(0.12, 0.4)
		_ribbon(st, branch, share, 0.02)
		for k in rng.randi_range(0, 3):
			var at := rng.randi_range(branch.size() / 4, branch.size() - 4)
			var turn := (side + Vector3(rng.randf_range(-0.9, 0.9), rng.randf_range(-0.8, 0.1), rng.randf_range(-0.9, 0.9))).normalized()
			_ribbon(st, _path(rng, branch[at], branch[at] + turn * reach_of * rng.randf_range(0.2, 0.5), 4, 0.2), share * 0.5, 0.01)
	return st.commit()


## A jagged way: the middle of each piece is moved sideways, again and again.
static func _path(rng: RandomNumberGenerator, from: Vector3, to: Vector3, times: int, jag: float) -> PackedVector3Array:
	var way := PackedVector3Array([from, to])
	for n in times:
		var finer := PackedVector3Array()
		for i in way.size() - 1:
			var d := way[i + 1] - way[i]
			var off := Vector3(rng.randfn(), rng.randfn(), rng.randfn()) * 0.6
			finer.append(way[i])
			finer.append((way[i] + way[i + 1]) * 0.5 + (off - d.normalized() * off.dot(d.normalized())) * d.length() * jag * pow(0.86, n))
		finer.append(way[-1])
		way = finer
	return way


static func _ribbon(st: SurfaceTool, way: PackedVector3Array, from: float, to: float) -> void:
	for i in way.size() - 1:
		var along := (way[i + 1] - way[i]).normalized()
		for corner in [[0, -1.0], [1, -1.0], [1, 1.0], [0, -1.0], [1, 1.0], [0, 1.0]]:
			var at: int = i + corner[0]
			var strength := lerpf(from, to, at / float(way.size() - 1))
			st.set_normal(along)
			st.set_uv(Vector2(corner[1], strength))
			st.add_vertex(way[at])
