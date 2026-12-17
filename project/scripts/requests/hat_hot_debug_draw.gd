class_name HatHotDebugDraw
extends Node3D
## HAT/HOT queries on screen, in Iris' debug mode only (IrisDebug): for the latest answer of each queried point
## (HatHotService.queried), a green dot at the query point, a white line along the ray down to the terrain and a
## red dot where it hit (no line or red dot when no terrain was loaded under the point). Answers not repeated for
## `hold` seconds go away. Dots keep about the same size on screen; all of it is drawn over the scene.
## Made by HatHotService as its child.

## The service whose queries are shown.
var service: HatHotService
## Seconds an answer stays without being repeated.
@export var hold := 0.5
## Dot radius, as a fraction of the distance to the camera (and never smaller than `min_radius` metres).
@export var dot_size := 0.006
@export var min_radius := 0.05

var _answers := {} # key -> {source: PackedFloat64Array (ECEF), hit: PackedFloat64Array (ECEF, empty: none), t}
var _lines: MeshInstance3D
var _sources: MultiMeshInstance3D
var _hits: MultiMeshInstance3D


func _ready() -> void:
	top_level = true
	_lines = MeshInstance3D.new()
	_lines.mesh = ImmediateMesh.new()
	_lines.material_override = _material(Color.WHITE)
	_lines.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_lines)
	_sources = _dots(Color(0.1, 1.0, 0.2))
	_hits = _dots(Color(1.0, 0.1, 0.1))
	if service != null:
		service.queried.connect(_on_queried)
	IrisDebug.watch(self, _set_on)


func _set_on(on: bool) -> void:
	visible = on
	set_process(on)
	if not on:
		_answers.clear()


func _on_queried(key: String, result: HatHotResult) -> void:
	if not visible or result.query_lla.size() < 3:
		return
	var q := result.query_lla
	_answers[key] = {
		"source": GeoViewCamera.lla_to_ecef(q[0], q[1], q[2]),
		"hit": result.terrain_ecef if result.valid else PackedFloat64Array(),
		"t": Time.get_ticks_msec() * 0.001,
	}


func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec() * 0.001
	for key in _answers.keys():
		if now - _answers[key].t > hold:
			_answers.erase(key)
	var mesh := _lines.mesh as ImmediateMesh
	mesh.clear_surfaces()
	var camera := get_viewport().get_camera_3d()
	if service == null or service.georeference == null or camera == null or _answers.is_empty():
		_sources.multimesh.visible_instance_count = 0
		_hits.multimesh.visible_instance_count = 0
		return
	var eye := camera.global_position
	var sources: Array[Vector3] = []
	var hits: Array[Vector3] = []
	for key in _answers:
		var a: Dictionary = _answers[key]
		var s := service._ecef_to_engine(a.source)
		sources.append(s)
		if not a.hit.is_empty():
			hits.append(service._ecef_to_engine(a.hit))
	if not hits.is_empty():
		mesh.surface_begin(Mesh.PRIMITIVE_LINES)
		for key in _answers:
			var a: Dictionary = _answers[key]
			if not a.hit.is_empty():
				mesh.surface_add_vertex(service._ecef_to_engine(a.source))
				mesh.surface_add_vertex(service._ecef_to_engine(a.hit))
		mesh.surface_end()
	_place(_sources.multimesh, sources, eye)
	_place(_hits.multimesh, hits, eye)


func _place(mm: MultiMesh, points: Array[Vector3], eye: Vector3) -> void:
	if mm.instance_count < points.size():
		mm.instance_count = maxi(points.size(), mm.instance_count * 2)
	for i in points.size():
		var r := maxf(min_radius, eye.distance_to(points[i]) * dot_size)
		mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * r), points[i]))
	mm.visible_instance_count = points.size()


func _dots(color: Color) -> MultiMeshInstance3D:
	var sphere := SphereMesh.new()
	sphere.radius = 1.0
	sphere.height = 2.0
	sphere.radial_segments = 12
	sphere.rings = 6
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = sphere
	mm.instance_count = 16
	mm.visible_instance_count = 0
	var node := MultiMeshInstance3D.new()
	node.multimesh = mm
	node.material_override = _material(color)
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Large AABB: the dots move every frame
	node.custom_aabb = AABB(Vector3.ONE * -1e6, Vector3.ONE * 2e6)
	add_child(node)
	return node


static func _material(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = color
	m.no_depth_test = true
	m.render_priority = Material.RENDER_PRIORITY_MAX
	m.disable_fog = true
	return m
