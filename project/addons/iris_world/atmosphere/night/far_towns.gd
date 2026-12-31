extends RefCounted
## The lights of towns beyond the tiles: points of light where the satellites' map (night/town_map.gd) sees light, up to FAR km around
## the camera, on ground as high as the map says. Not where the tiles bring lamps of their own. Worked out on a worker thread.

const TownMap := preload("town_map.gd")
const SHADER := preload("../night_light_points.gdshader")
## How far (km), and how far the camera moves before they are placed again.
const FAR := 160.0
const AGAIN := 12.0
const MOST := 200000
## What clear air takes away from light near the ground (1/m).
const CLEAR_AIR := 2.2e-5
## Colours of the lights of a town and how often: sodium, warm and neutral LEDs (linear).
const COLORS := [Color(1.0, 0.47, 0.13), Color(1.0, 0.47, 0.13), Color(1.0, 0.47, 0.13), Color(1.0, 0.74, 0.46), Color(1.0, 0.74, 0.46), Color(0.94, 0.95, 1.0)]

var count := 0

var _night: NightLights
var _node: MultiMeshInstance3D
var _material: ShaderMaterial
var _task := -1
var _result := {}
var _place := {} # {ecef, axes, latitude, longitude, own}


func _init(night: NightLights) -> void:
	_night = night


## A few times a second. own: pixels of the map with lamps of the tiles -> true.
func refresh(map: TownMap, georeference: Node3D, latitude: float, longitude: float, own: Dictionary) -> void:
	if _task >= 0:
		if WorkerThreadPool.is_task_completed(_task):
			finish()
		return
	if not _place.is_empty() and own.size() == _place.own and TownMap.distance_km(latitude, longitude, _place.latitude, _place.longitude) < AGAIN:
		return
	var here := CesiumGeoreference.lla_to_ecef(latitude, longitude, 0.0)
	_result = {"ecef": here, "latitude": latitude, "longitude": longitude, "own": own.size()}
	_task = WorkerThreadPool.add_task(_work.bind(map, latitude, longitude, own.duplicate(), _result), false, "Lights of far towns")


## Waits for the work at hand.
func finish() -> void:
	if _task < 0:
		return
	WorkerThreadPool.wait_for_task_completion(_task)
	_task = -1
	_place = _result
	count = _place.count
	if _node == null:
		_material = ShaderMaterial.new()
		_material.shader = SHADER
		_node = MultiMeshInstance3D.new()
		_node.name = "FarTowns"
		_node.top_level = true
		_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_node.material_override = _material
		_node.set_meta(&"ir_ignore", true)
		_node.custom_aabb = AABB(Vector3.ONE * -FAR * 1100.0, Vector3.ONE * FAR * 2200.0)
		_night.add_child(_node)
	var mesh := MultiMesh.new()
	mesh.transform_format = MultiMesh.TRANSFORM_3D
	mesh.use_colors = true
	mesh.mesh = _point()
	mesh.instance_count = count
	if count > 0:
		mesh.buffer = _place.buffer
	_place.erase("buffer")
	_node.multimesh = mesh


## Every frame.
func update(georeference: Node3D, exposure: float, extinction: float) -> void:
	if _node == null:
		return
	var level: float = _night.night * _night.light_level(NightLights.STREET_LAMPS)
	_node.visible = level > 0.0 and count > 0 and georeference != null
	if not _node.visible:
		return
	var turn: Basis = georeference.get_tx_ecef_to_engine().basis.orthonormalized()
	var e: PackedFloat64Array = _place.ecef
	var x: float = georeference.get(&"ecefX")
	var y: float = georeference.get(&"ecefY")
	var z: float = georeference.get(&"ecefZ")
	_node.global_transform = Transform3D(turn, turn * Vector3(e[0] - x, e[1] - y, e[2] - z))
	var size := _night.sprite_size
	_material.set_shader_parameter(&"energy", PI * _night.lamp_intensity * 0.2 / (size * size * 0.25) * exposure * level)
	_material.set_shader_parameter(&"brightest", _night.lamp_max_display * 0.15 * _night.night) # (thousands lie over each other at the horizon)
	_material.set_shader_parameter(&"size", size)
	_material.set_shader_parameter(&"color", Vector3.ONE)
	_material.set_shader_parameter(&"extinction", maxf(extinction, 0.0) + CLEAR_AIR)
	_material.set_shader_parameter(&"appear", Vector2(1500.0, 4000.0))
	_material.set_shader_parameter(&"fade", Vector2(FAR * 800.0, FAR * 1000.0))
	# The Earth hides what lies behind the horizon, also where no tiles are
	var middle := turn * Vector3(-x, -y, -z)
	var radius := middle.length() - _night.atmosphere.celestial_lights.observer_height
	_material.set_shader_parameter(&"earth", Vector4(middle.x, middle.y, middle.z, radius))
	_night.areas.give_to(_material)


static func _point() -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO])
	arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)])
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 0, 2, 3])
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


static func _work(map: TownMap, latitude: float, longitude: float, own: Dictionary, out: Dictionary) -> void:
	out.merge(scatter(map, latitude, longitude, own, out.ecef), true)


## {count, buffer: of a MultiMesh with colours, places relative to `origin` in Earth-centred axes}. The same place has the same lights
## wherever the camera is.
static func scatter(map: TownMap, latitude: float, longitude: float, own: Dictionary, origin: PackedFloat64Array) -> Dictionary:
	var high := map.pixel(latitude, longitude)
	var buffer := PackedFloat32Array()
	var n := 0
	if high.x < 0:
		return {"count": 0, "buffer": buffer}
	var rows := int(FAR / 111.2 * TownMap.DETAILED_STEP)
	var narrow := cos(deg_to_rad(latitude))
	for row in rows * 2 + 1: # from the middle outwards: when there are too many, the farthest are missing
		var dy := (row + 1) / 2 * (1 if row % 2 == 0 else -1)
		var wide := int(sqrt(float(rows * rows - dy * dy)) / narrow)
		for dx in range(-wide, wide + 1):
			var p := high + Vector2i(dx, dy)
			var light := map.light_of(p)
			if light < 0.6 or own.has(p):
				continue
			# Near, a town is many lamps; far away fewer points hold the light of several
			var away := Vector2(dx * narrow, dy).length() / rows
			var lamps := light * 0.6 # in a piece of about 0.16 km2
			var shown := clampi(ceili(lamps * lerpf(0.9, 0.03, sqrt(away))), 1, 24)
			if n + shown > MOST:
				break
			var state := hash(p)
			var at := TownMap.place_of(p)
			var height := map.height_of(p) + 12.0 # (the lamp, and half a step of the map's heights)
			var strength := clampf(lamps / shown, 0.4, 30.0)
			var color: Color = COLORS[state % COLORS.size()]
			for i in shown:
				state = hash(state + i)
				var u := (state & 0xFFFF) / 65535.0 - 0.5
				var v := ((state >> 16) & 0xFFFF) / 65535.0 - 0.5
				if (state >> 7) % 4 == 0:
					color = COLORS[(state >> 9) % COLORS.size()]
				var e := CesiumGeoreference.lla_to_ecef(at.x + u * 1.1 / TownMap.DETAILED_STEP, at.y + v * 1.1 / TownMap.DETAILED_STEP, height)
				buffer.append_array([1.0, 0.0, 0.0, e[0] - origin[0], 0.0, 1.0, 0.0, e[1] - origin[1], 0.0, 0.0, 1.0, e[2] - origin[2],
						color.r * strength, color.g * strength, color.b * strength, 1.0])
			n += shown
	return {"count": n, "buffer": buffer}
