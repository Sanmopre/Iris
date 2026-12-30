class_name CollisionDebugDraw
extends MeshInstance3D
## The segments and volumes of collision requests on screen, in Iris' debug mode only (IrisDebug): white, grey when their
## request is not enabled, red while they touch something, with a red cross at the point a segment hits. Drawn over the
## scene. Made by CollisionRequests as its child.

const FREE := Color(1.0, 1.0, 1.0)
const IDLE := Color(0.45, 0.5, 0.55)
const TOUCHING := Color(1.0, 0.1, 0.05)
const SIDES := 32

var requests: CollisionRequests

var _on := false


func _ready() -> void:
	top_level = true
	mesh = ImmediateMesh.new()
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	custom_aabb = AABB(Vector3.ONE * -1e6, Vector3.ONE * 2e6)
	layers = IrisFx.ANNOTATION_LAYER # not drawn by sensor cameras
	var m := HatHotDebugDraw._material(Color.WHITE)
	m.vertex_color_use_as_albedo = true
	material_override = m
	requests.stepped.connect(_draw)
	IrisDebug.watch(self, func(on: bool):
		_on = on
		visible = on)


## Empty as soon as nobody asks for collisions.
func _process(_delta: float) -> void:
	if requests.service.requests.is_empty():
		(mesh as ImmediateMesh).clear_surfaces()


func _draw() -> void:
	if not _on:
		return
	var lines := PackedVector3Array()
	var colors := PackedColorArray()
	var service := requests.service
	var to_engine := service.service.georeference.get_tx_ecef_to_engine().basis
	for r in service.requests:
		if not r.found:
			continue
		var frame := Transform3D(to_engine * r.pose.basis, service.service._ecef_to_engine(r.pose.ecef))
		var rest := FREE if r.enabled else IDLE
		var touching := {}
		for c: Dictionary in r.segment_collisions.values():
			touching[c.segmentId] = true
			var p: Dictionary = c.position
			var at := service.service._ecef_to_engine(CesiumGeoreference.lla_to_ecef(p.lat, p.lon, p.alt))
			for axis: Vector3 in [Vector3.RIGHT, Vector3.UP, Vector3.BACK]:
				lines.append_array([at - axis * 0.3, at + axis * 0.3])
				colors.append_array([TOUCHING, TOUCHING])
		for id in r.segments:
			lines.append_array([frame * r.segments[id].start, frame * r.segments[id].end])
			var color := TOUCHING if touching.has(id) else rest
			colors.append_array([color, color])
		touching.clear()
		for c: Dictionary in r.volume_collisions.values():
			touching[c.volumeId] = true
		for id in r.volumes:
			var points := _box(r.volumes[id].half) if r.volumes[id].is_box() else _sphere(r.volumes[id].radius)
			lines.append_array(frame * r.volumes[id].local * points)
			var from := colors.size()
			colors.resize(lines.size())
			for i in range(from, colors.size()):
				colors[i] = TOUCHING if touching.has(id) else rest
	var drawn := mesh as ImmediateMesh
	drawn.clear_surfaces()
	if lines.is_empty():
		return
	drawn.surface_begin(Mesh.PRIMITIVE_LINES)
	for i in lines.size():
		drawn.surface_set_color(colors[i])
		drawn.surface_add_vertex(lines[i])
	drawn.surface_end()


static func _box(half: Vector3) -> PackedVector3Array:
	var out := PackedVector3Array()
	for axis in 3:
		for i in 4:
			var a := Vector3.ZERO
			a[axis] = -half[axis]
			a[(axis + 1) % 3] = half[(axis + 1) % 3] * (1.0 if i & 1 else -1.0)
			a[(axis + 2) % 3] = half[(axis + 2) % 3] * (1.0 if i & 2 else -1.0)
			var b := a
			b[axis] = half[axis]
			out.append_array([a, b])
	return out


static func _sphere(radius: float) -> PackedVector3Array:
	var out := PackedVector3Array()
	for axis in 3:
		for i in SIDES:
			for step in 2:
				var angle := TAU * (i + step) / SIDES
				var p := Vector3.ZERO
				p[(axis + 1) % 3] = cos(angle) * radius
				p[(axis + 2) % 3] = sin(angle) * radius
				out.append(p)
	return out
