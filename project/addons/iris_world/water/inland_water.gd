class_name InlandWater
extends Node
## Rivers, lakes and reservoirs live: the wind of an Atmosphere ruffles them, gusts run over them, and the current of a river
## heaps up at piers and rocks, parts and leaves a wake. It drives the tileset's water material (realistic_water.gdshaderinc).
##
## - The waves are as steep as the wind makes them (Cox and Munk) and run with it. Everything is a function of the time, the wind
##   and the place: with `shared_time` all computers that show a scene draw the same water.
## - The tiles say what stands in the current: the property `in_water` of their features, "longitude latitude height radius"
##   (degrees, metres; the height of the water there) for each pier or rock, with ";" after each. The nearest 48 are drawn.
## - Water that falls down the spillway of a dam (surfaces of the tiles of the material "falling_water") runs, as much of it as
##   `dam_discharge` says (falling_water.gdshader).
## - Far away the same water is drawn opaque, as the next pass of the material, so that it lies in the haze like the land.

const NEAR := preload("realistic_water.gdshader")
const FAR := preload("realistic_water_far.gdshader")
const FALLING := preload("falling_water.gdshader")
const FALLING_SURFACE := "falling_water"
## As many as the shader takes.
const MOST := 48
const EARTH := 6378137.0
const ECCENTRICITY_2 := 0.00669437999014

@export var atmosphere: Atmosphere
@export var georeference: CesiumGeoreference
@export var tileset: Cesium3DTileset
## Wind (m/s) on the water when the Atmosphere has less: air is seldom quite still. 0: only the Atmosphere's.
@export_range(0.0, 10.0, 0.1, "suffix:m/s") var breeze := 2.5
## How steep the waves are, compared with what is natural for the wind.
@export_range(0.0, 3.0, 0.05) var wave_strength := 1.0
## How uneven the wind is on the water: 0 the same everywhere, 1 dark gusts and calm patches.
@export_range(0.0, 1.0, 0.05) var gusts := 0.8
## Speed of the rivers (m/s); they are three times as fast where they fall.
@export_range(0.0, 4.0, 0.05, "suffix:m/s") var current := 0.8
## Share of the spillway's openings that run: 0 dry, 1 all of them. The gates open from the middle outwards.
@export_range(0.0, 1.0, 0.05) var dam_discharge := 0.4
## How high the waves are that the wind raises on lakes, compared with what is natural for a few km of open water. 0: only ripples.
@export_range(0.0, 2.0, 0.05) var lake_waves := 1.0
## Seconds in which the water follows a change of the wind.
@export_range(0.0, 60.0, 0.5, "suffix:s") var easing := 8.0
## Piers and rocks with a wake, the nearest ones (48 at most). 0: none.
@export_range(0, 48) var wakes := 48

## Seconds on a clock that several computers share, set every frame before this node's _process. NAN: the engine's.
var shared_time := NAN

## Works out the waves of lakes, and those of ships, with the sea's.
var ocean: Ocean

var _wind := Vector2.INF # towards east (x) and north (y), as the water feels it now
var _far: ShaderMaterial
var _falling: ShaderMaterial
var _tiles := {} # tile instance id -> Array of [ecef (3 doubles), radius]
var _nearest: Array = []
var _next_search := 0
var _shown := -1
var _water_near := false


func _ready() -> void:
	add_to_group(&"inland_water")
	process_priority = 128 # after GeoViews (50) and the Atmosphere (110)
	if atmosphere == null:
		atmosphere = get_tree().get_first_node_in_group(&"atmosphere") as Atmosphere
	if tileset == null:
		return
	_falling = ShaderMaterial.new()
	_falling.shader = FALLING
	_falling.set_meta(&"surface_material", FALLING_SURFACE)
	_falling.set_meta(&"ir_seen", true) # its twin runs, and stays dry behind closed gates, as it does
	_falling.set_shader_parameter(&"ir_row", IRMaterials.row_of(FALLING_SURFACE))
	TileNodes.follow(self, tileset, func(node: GeometryInstance3D) -> void:
		if node is MeshInstance3D:
			_dress.call_deferred(node))
	tileset.tile_shown.connect(_on_tile_shown)
	tileset.tile_hidden.connect(_on_tile_hidden)
	for tile in tileset.get_children():
		_on_tile_shown(tile)
	RenderingServer.frame_pre_draw.connect(_place_stones)


func _exit_tree() -> void:
	if RenderingServer.frame_pre_draw.is_connected(_place_stones):
		RenderingServer.frame_pre_draw.disconnect(_place_stones)


## The wind that the water is to follow, towards east (x) and north (y), m/s.
func wanted_wind() -> Vector2:
	var speed := atmosphere.wind_speed if atmosphere != null else 0.0
	var from := deg_to_rad(atmosphere.wind_direction if atmosphere != null else 0.0)
	return -Vector2(sin(from), cos(from)) * maxf(speed, breeze)


## The material's uniforms for a wind (towards east and north, m/s).
static func uniforms(wind: Vector2) -> Dictionary:
	# The pictures of the waves lie along the two of 16 directions next to the wind's: turned with it, they would sweep over the
	# lake when it changes. Mostly only one of them is seen.
	var sixteenth := fposmod(wind.angle() if wind.length() > 0.01 else 0.0, TAU) / (TAU / 16.0)
	var first := floorf(sixteenth)
	return {
		&"wind": wind,
		&"crest_a": Vector2.from_angle(first * TAU / 16.0),
		&"crest_b": Vector2.from_angle((first + 1.0) * TAU / 16.0),
		&"crest_mix": smoothstep(0.35, 0.65, sixteenth - first),
	}


## Water that falls gets the material that runs. In the mesh itself: while the detail changes softly, the loader has a material of
## its own on the node (TileFader).
func _dress(node: Variant) -> void:
	if not is_instance_valid(node) or node.has_meta(&"ir_twin") or node.mesh == null:
		return
	for s in node.mesh.get_surface_count():
		var m: Material = node.mesh.surface_get_material(s)
		if m != null and m != _falling and str(m.get_meta(&"surface_material", "")) == FALLING_SURFACE:
			node.mesh.surface_set_material(s, _falling)


func _process(delta: float) -> void:
	if _falling != null:
		_falling.set_shader_parameter(&"discharge", dam_discharge)
		_falling.set_shader_parameter(&"shared_time", -1.0 if is_nan(shared_time) else fposmod(shared_time, 3600.0))
	var near := _material()
	if near == null:
		return
	var wanted := wanted_wind()
	_wind = wanted if not _wind.is_finite() or easing <= 0.0 else wanted + (_wind - wanted) * exp(-3.0 * delta / easing)
	var values := uniforms(_wind)
	values[&"wave_strength"] = wave_strength
	values[&"gusts"] = gusts
	values[&"flow_speed"] = current
	values[&"shared_time"] = -1.0 if is_nan(shared_time) else fposmod(shared_time, 3600.0) # every cycle in the shader ends there
	values[&"lake_waves"] = lake_waves if _raise_waves(near) else 0.0
	for key in values:
		near.set_shader_parameter(key, values[key])
		_far.set_shader_parameter(key, values[key])
	var now := Time.get_ticks_msec()
	if now >= _next_search:
		_next_search = now + 250
		_find_nearest()
		_look_for_water(near)


## Has Ocean work out the lake's waves for the wind as it is, while a river or a lake is near. False without it.
func _raise_waves(near: ShaderMaterial) -> bool:
	if ocean == null:
		ocean = get_tree().get_first_node_in_group(&"ocean") as Ocean
	if ocean == null or ocean.generator == null:
		return false
	ocean.add_water(near)
	ocean.add_water(_far)
	ocean.lakes_shown = lake_waves > 0.0 and _water_near
	var toward := fposmod(90.0 - rad_to_deg(_wind.angle()), 360.0)
	for c in ocean.lake_cascades:
		if absf(c.wind_speed - maxf(_wind.length(), 0.5)) > 0.1 or absf(angle_difference(deg_to_rad(c.wind_direction), deg_to_rad(toward))) > 0.03:
			c.wind_speed = maxf(_wind.length(), 0.5)
			c.wind_direction = toward
	return ocean.lakes_shown


## Whether a tile with the water of rivers and lakes lies within 3 km of the camera (the middle of the scene).
func _look_for_water(near: ShaderMaterial) -> void:
	_water_near = false
	var camera := get_viewport().get_camera_3d()
	var at := camera.global_position if camera != null else Vector3.ZERO
	for tile in tileset.get_shown_tiles():
		var node := tile as MeshInstance3D
		if node == null or node.mesh == null or node.mesh.get_surface_count() == 0 or node.material_override != null \
				or node.mesh.surface_get_material(0) != near:
			continue
		var box := node.global_transform * node.get_aabb()
		if at.clamp(box.position, box.end).distance_to(at) < 3000.0:
			_water_near = true
			return


## The tileset's water, with its far pass; null when the tileset has another material.
func _material() -> ShaderMaterial:
	var near := tileset.water_material as ShaderMaterial if tileset != null else null
	if near == null or near.shader != NEAR:
		return null
	if _far == null:
		_far = ShaderMaterial.new()
		_far.shader = FAR
		_far.set_meta(&"surface_material", "water")
		_falling.set_shader_parameter(&"normal1tex", near.get_shader_parameter(&"normal1tex"))
	if not near.has_meta(&"ir_seen"):
		for pass_of_it: ShaderMaterial in [near, _far]:
			pass_of_it.set_meta(&"ir_seen", true) # the twins of rivers and lakes wear them too
			pass_of_it.set_shader_parameter(&"ir_row", IRMaterials.row_of("water"))
	if near.next_pass != _far:
		near.next_pass = _far
		for parameter in FAR.get_shader_uniform_list(): # what has been set for the near water, its pictures too
			var value: Variant = near.get_shader_parameter(parameter.name)
			if value != null:
				_far.set_shader_parameter(parameter.name, value)
	return near


# --- What stands in the current --------------------------------------------------------------

func _on_tile_shown(tile: Node) -> void:
	if not tile.has_method(&"get_structural_metadata") or tile.get_table_count() == 0:
		return
	var metadata: Dictionary = tile.get_structural_metadata()
	if not metadata.has("in_water"):
		return
	var rows: Variant = metadata["in_water"].get_value()
	var found := []
	for row in (rows if rows is Array or rows is PackedStringArray else [rows]):
		if row != null:
			found.append_array(read(str(row)))
	if not found.is_empty():
		_tiles[tile.get_instance_id()] = found
		_next_search = 0


func _on_tile_hidden(tile: Node) -> void:
	if _tiles.erase(tile.get_instance_id()):
		_next_search = 0


## The things of a property `in_water`: [ECEF, radius] each.
static func read(text: String) -> Array:
	var found := []
	for part in text.split(";", false):
		var n := part.split_floats(" ", false)
		if n.size() >= 4 and n[3] > 0.0:
			found.append([_ecef(n[1], n[0], n[2]), n[3]])
	return found


static func _ecef(lat: float, lon: float, height: float) -> PackedFloat64Array:
	var phi := deg_to_rad(lat)
	var lambda := deg_to_rad(lon)
	var n := EARTH / sqrt(1.0 - ECCENTRICITY_2 * sin(phi) * sin(phi))
	return PackedFloat64Array([(n + height) * cos(phi) * cos(lambda), (n + height) * cos(phi) * sin(lambda),
			(n * (1.0 - ECCENTRICITY_2) + height) * sin(phi)])


func _find_nearest() -> void:
	_nearest = []
	if wakes == 0 or _tiles.is_empty() or georeference == null:
		return
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	var inverse := georeference.get_tx_ecef_to_engine().basis.inverse()
	var d := inverse * camera.global_position
	var at := [georeference.get_ecef_x() + d.x, georeference.get_ecef_y() + d.y, georeference.get_ecef_z() + d.z]
	var seen := {} # the same pier in tiles of two levels
	var near := []
	for id in _tiles:
		for stone in _tiles[id]:
			var p: PackedFloat64Array = stone[0]
			var far := Vector3(p[0] - at[0], p[1] - at[1], p[2] - at[2]).length()
			var key := Vector3i(roundi(p[0]), roundi(p[1]), roundi(p[2]))
			if far < 1200.0 and not seen.has(key):
				seen[key] = true
				near.append([far, stone])
	near.sort_custom(func(a, b): return a[0] < b[0])
	for i in mini(near.size(), mini(wakes, MOST)):
		_nearest.append(near[i][1])


## Before drawing, after every node has moved (the origin of the scene moves with the camera).
func _place_stones() -> void:
	var near := _material()
	if near == null or georeference == null or (_nearest.is_empty() and _shown == 0):
		return
	_shown = _nearest.size()
	near.set_shader_parameter(&"stone_count", _shown)
	if _shown == 0:
		return
	var basis := georeference.get_tx_ecef_to_engine().basis
	var at := PackedVector4Array()
	for stone in _nearest:
		var p: PackedFloat64Array = stone[0]
		var e := basis * Vector3(p[0] - georeference.get_ecef_x(), p[1] - georeference.get_ecef_y(), p[2] - georeference.get_ecef_z())
		at.append(Vector4(e.x, e.y, e.z, stone[1]))
	at.resize(MOST)
	near.set_shader_parameter(&"stone_at", at)
