class_name AircraftLights
extends MultiMeshInstance3D
## The lamps of one entity, a child of its EntityEffects, which switches them with the RPR attributes of a Platform:
##
## | Attribute | Lamps |
## |---|---|
## | navigationLightsOn | red on the left, green on the right, white at the tail, each seen from its own sector only |
## | antiCollisionLightsOn | red beacons that flash, and white strobes at the wing tips |
## | formationLightsOn | dim green strips along the nose and the fin |
## | landingLightsOn | a white beam ahead and a little down, which lights the ground |
##
## All lamps of an aircraft are drawn at once (aircraft_light.gdshader). What every aircraft shares (exposure, haze, clock) is set
## once per frame in one material, so the lamps of a distant aircraft cost no script time. Two things are lit for real, and only
## near a camera: the ground by the landing light, and the aircraft's skin by the beacons.
##
## Where the lamps are: `lights` of the model's descriptor; kinds it does not place are put on the shape of the model
## (find_places(), worked out once while it loads) or, without a model, on the bounds of the visual.

const SHADER := preload("res://scripts/entities/effects/aircraft_light.gdshader")

enum Flash { STEADY, BEACON, STROBE }

const NAVIGATION := &"navigationLightsOn"
const ANTI_COLLISION := &"antiCollisionLightsOn"
const FORMATION := &"formationLightsOn"
const LANDING := &"landingLightsOn"
const ATTRIBUTES := [NAVIGATION, ANTI_COLLISION, FORMATION, LANDING]

## What each kind of lamp is: the attribute that switches it, colour, intensity (cd; of a flash: its peak), radius (m), `direction`
## (body axes: -Z ahead, +X right, +Y up), `angle` (degrees, half: a horizontal sector; negative: a beam), and for some `flash`
## and `strip` (half length, m). The sectors are those of the aviation rules: 110 degrees from straight ahead for the red and
## green ones, 70 to each side of straight behind for the white one.
const KINDS := {
	"navigation_left": {"by": NAVIGATION, "color": Color(1.0, 0.03, 0.01), "intensity": 60.0, "radius": 0.04,
		"direction": Vector3(-0.819, 0.0, -0.574), "angle": 55.0},
	"navigation_right": {"by": NAVIGATION, "color": Color(0.0, 1.0, 0.25), "intensity": 60.0, "radius": 0.04,
		"direction": Vector3(0.819, 0.0, -0.574), "angle": 55.0},
	"navigation_tail": {"by": NAVIGATION, "color": Color(1.0, 0.92, 0.8), "intensity": 30.0, "radius": 0.04,
		"direction": Vector3(0.0, 0.0, 1.0), "angle": 70.0},
	"beacon": {"by": ANTI_COLLISION, "color": Color(1.0, 0.04, 0.01), "intensity": 800.0, "radius": 0.07,
		"direction": Vector3(0.0, 0.0, -1.0), "angle": 190.0, "flash": Flash.BEACON},
	"strobe": {"by": ANTI_COLLISION, "color": Color(0.92, 0.96, 1.0), "intensity": 3000.0, "radius": 0.05,
		"direction": Vector3(0.0, 0.0, -1.0), "angle": 190.0, "flash": Flash.STROBE},
	"formation": {"by": FORMATION, "color": Color(0.55, 1.0, 0.35), "intensity": 0.6, "radius": 0.03,
		"direction": Vector3(1.0, 0.0, 0.0), "angle": 85.0, "strip": 0.4},
	"landing": {"by": LANDING, "color": Color(1.0, 0.95, 0.86), "intensity": 300000.0, "radius": 0.1,
		"direction": Vector3(0.0, -0.07, -0.998), "angle": -9.0},
}

## Cameras nearer than this (m) see the beacons light the aircraft, and the landing light the ground.
const BEACON_LIT_WITHIN := 400.0
const GROUND_LIT_WITHIN := 8000.0
const LOOK_AGAIN_SECONDS := 0.4
## Caps on the energy of the real lights (display units at 1 m): the exposure follows the sky, not the lamps.
const MOST_BEACON_ENERGY := 3.0
const MOST_LANDING_ENERGY := 60000.0

static var _material: ShaderMaterial
static var _shared_frame := -1
static var _exposure := 0.0

var _lamps: Array[Dictionary] = [] # {anchor: Node3D, kind, color, intensity, moving}
var _on := {} # attribute -> bool
var _phase := 0.0
var _brightness := 1.0
var _shown: Array[Dictionary] = [] # the lamps that are on, in the order of the instances
var _lit: Array[Light3D] = [] # the real lights, while a camera is near
var _moving := false
var _near := INF
var _look_wait := 0.0


func _init() -> void:
	name = "Lights"
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	visible = false


## `seed_of`: the same flashes on every computer that shows the entity. Before add_lamp().
func setup(seed_of: Variant, brightness: float) -> void:
	_phase = IrisFx.random(seed_of).randf()
	_brightness = brightness


## A lamp of a kind (KINDS) at `anchor`, a node placed in the body frame that looks (-Z) where the lamp shines. `color` with
## alpha 0 and `intensity` 0: the kind's. `moving`: the anchor moves with a part of the model.
func add_lamp(anchor: Node3D, kind: String, color := Color(0, 0, 0, 0), intensity := 0.0, moving := false) -> void:
	var what: Dictionary = KINDS[kind]
	_lamps.append({"anchor": anchor, "kind": kind, "color": color if color.a > 0.0 else what.color,
		"intensity": intensity if intensity > 0.0 else float(what.intensity), "moving": moving})


## Switches the lamps: attribute -> bool.
func switch(on: Dictionary) -> void:
	if on == _on:
		return
	_on = on
	_shown = []
	_moving = false
	for lamp in _lamps:
		if on.get(KINDS[lamp.kind].by, false):
			_shown.append(lamp)
			_moving = _moving or lamp.moving
	visible = not _shown.is_empty()
	for light in _lit:
		light.queue_free()
	_lit.clear()
	_look_wait = 0.0
	if not visible:
		return
	if multimesh == null:
		_make_multimesh()
	multimesh.instance_count = _shown.size()
	var bounds := AABB(_shown[0].anchor.position, Vector3.ZERO)
	for i in _shown.size():
		var lamp := _shown[i]
		var what: Dictionary = KINDS[lamp.kind]
		var color: Color = lamp.color * (float(lamp.intensity) * _brightness / 100.0)
		color.a = what.radius
		multimesh.set_instance_color(i, color)
		multimesh.set_instance_custom_data(i, Color(deg_to_rad(what.angle), what.get("flash", Flash.STEADY), _phase,
				what.get("strip", 0.0)))
		bounds = bounds.expand(lamp.anchor.position)
	_place()
	# Far away a lamp is drawn larger than the aircraft
	custom_aabb = bounds.grow(50.0)


## The kinds that are lit now, with how many of each (for tests).
func get_lit() -> Dictionary:
	var out := {}
	for lamp in _shown:
		out[lamp.kind] = int(out.get(lamp.kind, 0)) + 1
	return out


func get_lamps() -> Array[Dictionary]:
	return _lamps


## The real lights near a camera (for tests).
func get_real_lights() -> Array[Light3D]:
	return _lit


## Every frame, from EntityEffects.
func update(delta: float) -> void:
	if not visible:
		return
	_update_shared(get_tree())
	if _moving:
		_place()
	_look_wait -= delta
	if _look_wait <= 0.0:
		_look_wait = LOOK_AGAIN_SECONDS
		_near = _nearest_camera()
		if (_near < GROUND_LIT_WITHIN) != not _lit.is_empty():
			_make_lights()
	for light in _lit:
		_update_light(light)


## How bright a lamp that flashes is at `time` (IrisTime.shader_time()): as in the shader.
static func flash_level(flash: Flash, time: float, phase: float) -> float:
	match flash:
		Flash.BEACON:
			var t := fposmod(time / 1.2 + phase, 1.0) * 1.2
			return smoothstep(0.0, 0.05, t) * (1.0 - smoothstep(0.13, 0.25, t))
		Flash.STROBE:
			var t := fposmod(time / 1.1 + phase, 1.0) * 1.1
			return 1.0 if t <= 0.06 or t >= 0.18 and t <= 0.24 else 0.0
	return 1.0


func _place() -> void:
	for i in _shown.size():
		var anchor: Node3D = _shown[i].anchor
		var ahead := -anchor.basis.z
		var up := anchor.basis.y
		multimesh.set_instance_transform(i, Transform3D(Basis(up.cross(ahead), up, ahead), anchor.position))


func _make_multimesh() -> void:
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = SHADER
		IrisFx.cloud_mask(_material)
	var quad := QuadMesh.new()
	quad.material = _material
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.use_custom_data = true
	multimesh.mesh = quad


static func _update_shared(tree: SceneTree) -> void:
	var frame := Engine.get_process_frames()
	if _shared_frame == frame or _material == null:
		return
	_shared_frame = frame
	_exposure = IrisFx.exposure(tree)
	var atmosphere := IrisNodes.atmosphere(tree)
	var extinction := 0.0
	if atmosphere != null:
		extinction = (atmosphere.haze_extinction_km() + atmosphere.fog_extinction_km()) / 1000.0
	for m: ShaderMaterial in [_material, _material.next_pass]:
		if m != null:
			m.set_shader_parameter(&"exposure", _exposure)
			m.set_shader_parameter(&"clock", IrisTime.shader_time())
			m.set_shader_parameter(&"extinction", extinction)


func _nearest_camera() -> float:
	var nearest := INF
	for node in get_tree().get_nodes_in_group(GeoViews.GROUP):
		if node is Camera3D:
			nearest = minf(nearest, (node as Camera3D).global_position.distance_to(global_position))
	return nearest


func _make_lights() -> void:
	for light in _lit:
		light.queue_free()
	_lit.clear()
	if _near >= GROUND_LIT_WITHIN:
		return
	for lamp in _shown:
		var light: Light3D
		if lamp.kind == "landing":
			var spot := SpotLight3D.new()
			spot.spot_angle = 14.0
			spot.spot_angle_attenuation = 0.6
			spot.spot_attenuation = 2.0
			spot.spot_range = 2500.0
			spot.distance_fade_begin = GROUND_LIT_WITHIN * 0.7
			spot.distance_fade_length = GROUND_LIT_WITHIN * 0.3
			light = spot
		elif lamp.kind == "beacon":
			var omni := OmniLight3D.new()
			omni.omni_attenuation = 2.0
			omni.omni_range = 9.0
			# Out of the skin, so that it lights the skin around it
			omni.position = (lamp.anchor.position as Vector3).sign() * Vector3(0.0, 0.5, 0.0)
			omni.distance_fade_begin = BEACON_LIT_WITHIN * 0.7
			omni.distance_fade_length = BEACON_LIT_WITHIN * 0.3
			light = omni
		else:
			continue
		light.distance_fade_enabled = true
		light.shadow_enabled = false
		light.light_color = lamp.color
		light.light_cull_mask = ~IrisFx.PARTICLE_LAYER
		light.set_meta(&"intensity", float(lamp.intensity) * _brightness)
		light.set_meta(&"flash", KINDS[lamp.kind].get("flash", Flash.STEADY))
		lamp.anchor.add_child(light)
		if light is OmniLight3D:
			light.position = (lamp.anchor as Node3D).basis.inverse() * light.position
		_lit.append(light)


func _update_light(light: Light3D) -> void:
	var intensity: float = light.get_meta(&"intensity")
	if light is SpotLight3D:
		light.light_energy = minf(intensity * _exposure, MOST_LANDING_ENERGY)
		return
	light.visible = _near < BEACON_LIT_WITHIN
	if light.visible:
		light.light_energy = minf(intensity * _exposure, MOST_BEACON_ENERGY) \
				* flash_level(light.get_meta(&"flash"), IrisTime.shader_time(), _phase)


# ------------------------------------------------------------------------------------------- places

## Where the lamps go on a model without `lights` in its descriptor, from the shape of `scene` placed in the body frame by
## `placement`: {left, right, tail, top, belly, front: Vector3; nose, fin: [Vector3 left, Vector3 right]}, without those that
## the shape does not give. For models of many triangles it takes a while: IrisModelRegistry does it on its loading thread.
static func find_places(scene: Node, placement: Transform3D) -> Dictionary:
	var points := PackedVector3Array()
	_collect(scene, placement, points)
	if points.is_empty():
		return {}
	var low := points[0]
	var high := points[0]
	for p in points:
		low = low.min(p)
		high = high.max(p)
	var size := high - low
	var middle := size.z * 0.06 # half the width of what counts as the middle of the aircraft
	var left := Vector4.ZERO # sum and number
	var right := Vector4.ZERO
	var tail := Vector4.ZERO
	var fin_tip := Vector3(0.0, -INF, 0.0)
	var belly := Vector3(0.0, INF, 0.0)
	var front := Vector3(0.0, INF, 0.0)
	var nose := Vector3.ZERO # the widest place of the nose
	for p in points:
		if p.x < low.x + size.x * 0.005:
			left += Vector4(p.x, p.y, p.z, 1.0)
		elif p.x > high.x - size.x * 0.005:
			right += Vector4(p.x, p.y, p.z, 1.0)
		if p.z > high.z - size.z * 0.01:
			tail += Vector4(p.x, p.y, p.z, 1.0)
		if p.y > fin_tip.y:
			fin_tip = p
		var along := (p.z - low.z) / maxf(size.z, 0.001) # 0 nose, 1 tail
		if absf(p.x) < middle:
			if along > 0.42 and along < 0.6 and p.y < belly.y:
				belly = p
			if along > 0.12 and along < 0.25 and p.y < front.y:
				front = p
		if along > 0.12 and along < 0.22 and absf(p.x) > absf(nose.x) and absf(p.x) < size.x * 0.15:
			nose = p
	var mean := func(sum: Vector4) -> Vector3: return Vector3(sum.x, sum.y, sum.z) / sum.w
	var out := {"left": mean.call(left), "right": mean.call(right), "tail": mean.call(tail), "top": fin_tip}
	if belly.y < INF:
		out["belly"] = Vector3(0.0, belly.y, belly.z)
	if front.y < INF:
		out["front"] = Vector3(0.0, front.y, front.z)
	if nose.x != 0.0:
		out["nose"] = [Vector3(-absf(nose.x), nose.y, nose.z), Vector3(absf(nose.x), nose.y, nose.z)]
	# On both sides of the fin (or of both fins), a little below its tip
	var down := size.y * 0.12
	var outwards := maxf(absf(fin_tip.x), 0.0) + 0.05
	out["fin"] = [Vector3(-outwards, fin_tip.y - down, fin_tip.z), Vector3(outwards, fin_tip.y - down, fin_tip.z)]
	return out


## The same for a visual without a model: the middles of the sides of its bounds.
static func places_of_bounds(bounds: AABB) -> Dictionary:
	var c := bounds.get_center()
	var h := bounds.size * 0.5
	return {"left": c - Vector3(h.x, 0, 0), "right": c + Vector3(h.x, 0, 0), "tail": c + Vector3(0, 0, h.z),
		"top": c + Vector3(0, h.y, 0), "belly": c - Vector3(0, h.y, 0), "front": c - Vector3(0, h.y, h.z)}


## The lamps for the kinds that `placed` (kind -> anything) does not have, on `places`: [[kind, position, direction], ...].
## `strobes`: white flashes at the wing tips, which fighters do not have.
static func default_lamps(places: Dictionary, placed: Dictionary, strobes: bool) -> Array:
	var out := []
	var add := func(kind: String, place: Variant, direction := Vector3.ZERO) -> void:
		if place is Vector3 and not placed.has(kind):
			out.append([kind, place, direction if direction != Vector3.ZERO else KINDS[kind].direction])
	add.call("navigation_left", places.get("left"))
	add.call("navigation_right", places.get("right"))
	add.call("navigation_tail", places.get("tail"))
	add.call("beacon", places.get("top"))
	add.call("beacon", places.get("belly"))
	if strobes:
		add.call("strobe", places.get("left"))
		add.call("strobe", places.get("right"))
	for pair in [places.get("nose"), places.get("fin")]:
		if pair is Array:
			add.call("formation", pair[0], Vector3.LEFT)
			add.call("formation", pair[1], Vector3.RIGHT)
	add.call("landing", places.get("front"))
	return out


static func _collect(node: Node, to_body: Transform3D, points: PackedVector3Array) -> void:
	var here := to_body * (node as Node3D).transform if node is Node3D else to_body
	if node is MeshInstance3D and node.mesh != null and not node.has_meta(RotorBlades.BLADES):
		for surface in node.mesh.get_surface_count():
			var vertices = node.mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]
			if vertices is PackedVector3Array:
				points.append_array(here * vertices)
	for child in node.get_children():
		_collect(child, here, points)
