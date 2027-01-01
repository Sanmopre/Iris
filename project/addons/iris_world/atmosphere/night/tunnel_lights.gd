extends RefCounted
## The lamps of road tunnels (light group "tunnel/lamps"): they burn day and night, because daylight does not reach them. The tiles
## only carry their glowing panels; the nearest ones get a real light here, which lights the road, the walls and what drives there.
##
## By day the eye is still used to the street outside, and the exposure is made for full sun: what a real lamp gives would be drawn
## black. So the light is kept between two brightnesses of the picture, as with the other lights of a city.

const Tiles := preload("tile_reader.gd")
const GROUP := "tunnel/lamps"
const NAME := "tunnel_lamp"

## Metres from the camera to the farthest lamp that gets a light.
const REACH := 130.0
const MOST := 40
const RANGE := 16.0
## The lamps shine down, or they would light the street over the tunnel through the ground. What the road and the walls throw back at the
## ceiling is a second, weaker light that only sees the tunnel's own walls and ceilings: they are in this layer too.
const LAYER := 1 << 22
const FILL := 0.35

var count: int:
	get: return _places.size()
var placed := 0

var _night: NightLights
var _places := [] # [node, place in the node]
var _used := [] # the places that have a light
var _lights: Array[SpotLight3D] = []
var _next := 0.0


func _init(night: NightLights) -> void:
	_night = night


func groups() -> Array:
	return [GROUP] if not _places.is_empty() else []


func add(node: GeometryInstance3D) -> void:
	if not node is MeshInstance3D or node.has_meta(&"tunnel_lamps"):
		return
	var mesh := Tiles.mesh_of(node)
	if mesh == null:
		return
	for s in mesh.get_surface_count():
		var m := mesh.surface_get_material(s)
		if m == null or not (m.resource_name == NAME or str(m.get_meta(&"light_group", "")) == GROUP):
			continue
		node.set_meta(&"tunnel_lamps", true)
		node.layers |= LAYER
		var up := (node.global_basis.inverse() * Vector3.UP).normalized()
		for piece: Array in Tiles.lamps_of(mesh, s, up).pieces:
			_places.append([node, (piece[0] as Vector3) - up * 0.35])


func update(exposure: float, camera: Camera3D) -> void:
	if _places.is_empty() and _lights.is_empty():
		return
	var now := Time.get_ticks_msec() * 0.001
	if now >= _next and camera != null:
		_next = now + 0.2
		_choose(camera.global_position)
	var level := _night.light_level(GROUP) if _night.enabled else 0.0
	# At 5 m under the lamp the inverse square leaves a 25th of the energy
	var energy := clampf(_night.tunnel_intensity * exposure / 25.0, _night.tunnel_min_display, _night.tunnel_max_display) * 25.0 * level
	for i in _lights.size():
		var light := _lights[i]
		if i < _used.size() and is_instance_valid(_used[i][0]) and (_used[i][0] as Node3D).is_inside_tree(): # the origin of the world moves with the camera
			light.global_position = (_used[i][0] as Node3D).global_transform * (_used[i][1] as Vector3)
		light.light_energy = energy * float(light.get_meta(&"share", 1.0))
		(light.get_child(0) as OmniLight3D).light_energy = light.light_energy * FILL
		light.visible = energy > 0.0 and light.get_meta(&"used", false)


func _choose(at: Vector3) -> void:
	var near := []
	for i in range(_places.size() - 1, -1, -1):
		var node: Variant = _places[i][0]
		if not is_instance_valid(node):
			_places.remove_at(i)
			continue
		# Tiles out of view leave the tree without being freed, and still call themselves visible
		if not (node as Node3D).is_inside_tree() or not (node as Node3D).is_visible_in_tree():
			continue
		var world: Vector3 = (node as Node3D).global_transform * (_places[i][1] as Vector3)
		var d := world.distance_to(at)
		if d < REACH:
			near.append([d, world, _places[i]])
	near.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	# A tile and its finer version carry the same lamps: one light for a place
	var used: Array[Vector3] = []
	_used.clear()
	for n: Array in near:
		if used.size() >= MOST:
			break
		if used.all(func(u: Vector3) -> bool: return u.distance_squared_to(n[1]) > 1.0):
			used.append(n[1])
			_used.append(n[2])
	placed = used.size()
	while _lights.size() < used.size():
		_lights.append(_new_light())
	for i in _lights.size():
		var light := _lights[i]
		light.set_meta(&"used", i < used.size())
		if i < used.size():
			light.set_meta(&"share", 1.0 - smoothstep(REACH * 0.75, REACH, used[i].distance_to(at)))


func _new_light() -> SpotLight3D:
	var light := SpotLight3D.new()
	light.name = "TunnelLight"
	light.spot_range = RANGE
	light.spot_attenuation = 2.0 # inverse square
	light.spot_angle = 82.0
	light.spot_angle_attenuation = 0.4
	light.rotation_degrees.x = -90.0
	light.visible = false
	_night.add_child(light)
	var fill := OmniLight3D.new()
	fill.omni_range = RANGE
	fill.omni_attenuation = 2.0
	fill.light_cull_mask = LAYER
	light.add_child(fill)
	for l: Light3D in [light, fill]:
		l.light_color = _night.tunnel_color
		l.light_specular = 0.3
		l.light_size = 0.4
		l.shadow_enabled = false
	return light
