class_name Wildfires
extends Node3D
## Wildfires: fronts of flame that run over the land with the wind and up the slopes, their smoke columns, and the burnt land they leave
## behind, by day, at night and for infrared cameras. Also burnt areas of earlier fires, given by their outline.
##
## A host lights and puts out fires over Sen (iris.WildfireManager "wildfires", project/types/stl/iris/wildfires.stl), the operator on the
## debug panel. Everything of a fire follows from the numbers in
## `situation` and the time (Wildfire, WildfireSpread), which IrisChannels sends to the other computers of a group.
##
## The land burns in the materials of the tiles (WildfireShaders, added by TileMaterials); flames and smoke are drawn by Wildfire
## and WildfireSmoke.

const States := SenWildfires.WildfireState
const Shaders := preload("res://addons/iris_world/fire/wildfire_shaders.gd")
const SurfaceShader := preload("res://addons/cesium_godot/atmosphere/surface_shader.gd")
## Numbers of a fire in `situation` before its winds and its outline.
const HEAD := 10
## The wind is noted when it has turned (degrees) or changed (m/s) so much, and at most so often (s).
const TURNED := 20.0
const CHANGED := 2.0
const NOTE := 60.0
const MOST_WINDS := 200
## They are drawn so far away (m).
const REACH := 70000.0

## A fire was lit, put out or taken away, or its spread is known now.
signal changed(id: int)

@export var tileset: Cesium3DTileset
@export var georeference: CesiumGeoreference
@export var atmosphere: Atmosphere
@export var hat_hot_service: HatHotService
@export var entity_manager: BaseEntityManager
@export var camera: Camera3D
@export var object_name := "wildfires"
@export var enabled := true:
	set(value):
		enabled = value
		visible = value
## How black burnt land is (0: as before the fire).
@export_range(0.0, 1.0) var scorching := 1.0
## All fires and burnt areas, one after the other: id, latitude, longitude, start (IrisTime.now()), side of its land (m), pace, seconds until it
## was put out, seed, how many winds and how many corners; then the winds (second, way in degrees, m/s) and the corners (latitude, longitude).
@export var situation := PackedFloat64Array():
	get: return _written
	set(value):
		if value != _written:
			_read(value)

var fires: Array[Wildfire] = []
var _written := PackedFloat64Array()
var _next := 1
var _tile_materials: TileMaterials
var _early: Node
var _maps: Texture2DArray
var _drawn := [] # the fires in the maps, by layer
var _shades := RID() # on the render thread
var _shade_wrapper := Texture2DArrayRD.new()
var _maps_old := true
var _object: _Manager
var _told := {} # id -> state


## The plants' lines before the wind moves them.
class _Early:
	extends Node

	func patches_materials() -> bool:
		return true

	func material_key(m: BaseMaterial3D) -> String:
		return WildfireShaders.key_of(m)

	func material_lines(_kind: SurfaceShader.Kind, key: String) -> SurfaceShader.Lines:
		return WildfireShaders.places(key)

	func material_patched(_m: BaseMaterial3D) -> void:
		pass


func _ready() -> void:
	add_to_group(&"wildfires")
	process_priority = IrisOrder.TRAILS
	_publish()
	if RenderingServer.get_rendering_device() == null:
		return
	Shaders.register_globals()
	_early = _Early.new()
	add_child(_early)
	_tile_materials = TileMaterials.share(self, tileset, -4) # after Seasons and GroundDetail, before rain and snow
	_tile_materials.join(_early, -13)
	RenderingServer.call_on_render_thread(_make_shades)


func _exit_tree() -> void:
	if _object != null:
		_object.unpublish()
	if is_instance_valid(_tile_materials):
		_tile_materials.leave(_early)
		_tile_materials.leave(self)
		Shaders.clear()
	_tile_materials = null
	_shade_wrapper.texture_rd_rid = RID()
	WildfireSmoke.free_programs()
	RenderingServer.call_on_render_thread(func() -> void:
		if _shades.is_valid():
			RenderingServer.get_rendering_device().free_rid(_shades)
			_shades = RID())


# --- What there is ---------------------------------------------------------------------------

## Lights a fire. burning_for: it has been burning so many seconds already. Returns its number.
func ignite(latitude: float, longitude: float, burning_for := 0.0, pace := 1.0, size := 2400.0) -> int:
	var f := Wildfire.new()
	f.latitude = latitude
	f.longitude = longitude
	f.started = IrisTime.now() - maxf(burning_for, 0.0)
	f.pace = clampf(pace, 0.05, 20.0)
	f.size = clampf(size, 400.0, 12000.0)
	f.winds = [_wind_now(0.0)]
	return _add_new(f)


## Lights a fire where the free camera looks. Returns its number, 0 when it looks at the sky.
func ignite_in_view(burning_for := 0.0) -> int:
	if camera == null or hat_hot_service == null or georeference == null:
		return 0
	var from := camera.global_position
	var hit := hat_hot_service.raycast_terrain(from, from - camera.global_basis.z * 20000.0)
	if hit.is_empty():
		return 0
	var ecef := IrisFx.engine_to_ecef(georeference, hit.position)
	var place := CesiumGeoreference.ecef_to_lla(ecef[0], ecef[1], ecef[2])
	return ignite(place[0], place[1], burning_for)


## Land that burnt `hours_ago`. corners: latitude, longitude, latitude, ... around it. Returns its number, 0 when that is no area.
func add_burnt_area(corners: PackedFloat64Array, hours_ago := 24.0) -> int:
	if corners.size() < 6 or corners.size() % 2 != 0:
		return 0
	var low := Vector2(INF, INF)
	var top := -low
	for i in range(0, corners.size(), 2):
		low = low.min(Vector2(corners[i], corners[i + 1]))
		top = top.max(Vector2(corners[i], corners[i + 1]))
	var f := Wildfire.new()
	f.latitude = (low.x + top.x) / 2.0
	f.longitude = (low.y + top.y) / 2.0
	f.size = clampf(maxf((top.x - low.x) * 111320.0, (top.y - low.y) * 111320.0 * cos(deg_to_rad(f.latitude))) * 1.1 + 60.0, 200.0, 60000.0)
	f.started = IrisTime.now() - maxf(hours_ago, 0.0) * 3600.0
	f.put_out = 0.0
	f.outline = corners
	return _add_new(f)


## The burnt areas of a GeoJSON file (EFFIS, the European forest fire information system, gives them out like that: their FIREDATE is read).
## Returns how many, or -1 when the file cannot be read.
func load_burnt_areas(path: String, unix_now := Time.get_unix_time_from_system()) -> int:
	var said: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not said is Dictionary or not said.get("features") is Array:
		push_warning("Wildfires: %s is no GeoJSON" % path)
		return -1
	var count := 0
	for feature: Variant in said.features:
		var shape: Variant = feature.get("geometry") if feature is Dictionary else null
		if not shape is Dictionary:
			continue
		var about: Variant = feature.get("properties")
		var hours := 24.0
		if about is Dictionary:
			for key in ["FIREDATE", "firedate", "initialdate", "LASTUPDATE", "lastupdate"]:
				var date := str(about.get(key, "")).substr(0, 10).replace("/", "-")
				if RegEx.create_from_string("^\\d{4}-\\d\\d-\\d\\d$").search(date) != null:
					hours = maxf((unix_now - Time.get_unix_time_from_datetime_string(date + "T12:00:00")) / 3600.0, 0.0)
					break
		var polygons: Array = []
		if shape.get("type") == "Polygon":
			polygons = [shape.coordinates]
		elif shape.get("type") == "MultiPolygon":
			polygons = shape.coordinates
		for rings: Array in polygons:
			var corners := PackedFloat64Array()
			for p: Array in rings[0]:
				corners.append_array([p[1], p[0]])
			if add_burnt_area(corners, hours) > 0:
				count += 1
	return count


## No new land burns, the flames die down. False when there is no such fire.
func put_out(id: int) -> bool:
	var f := fire(id)
	if f == null or f.is_over():
		return false
	if f.age() < f.put_out:
		f.put_out = f.age()
		_write()
		changed.emit(id)
	return true


## As if it had never been there.
func remove(id: int) -> bool:
	var f := fire(id)
	if f == null:
		return false
	_drop(f)
	_write()
	changed.emit(id)
	return true


func clear() -> void:
	for f in fires.duplicate():
		remove(f.id)


func fire(id: int) -> Wildfire:
	for f in fires:
		if f.id == id:
			return f
	return null


func _add_new(f: Wildfire) -> int:
	f.id = _next
	f.seed = hash([f.id, roundi(f.latitude * 1e5), roundi(f.longitude * 1e5)]) & 0xffffff
	_add(f)
	_write()
	changed.emit(f.id)
	return f.id


func _add(f: Wildfire) -> void:
	_next = maxi(_next, f.id + 1)
	f.name = "Wildfire%d" % f.id
	fires.append(f)
	add_child(f)
	f.spread_known.connect(func() -> void:
		_maps_old = true
		changed.emit(f.id))
	_work_out(f)


func _drop(f: Wildfire) -> void:
	fires.erase(f)
	remove_child(f)
	f.queue_free()
	_maps_old = true


func _work_out(f: Wildfire) -> void:
	var layer := hat_hot_service.query_layer(tileset) if hat_hot_service != null and tileset != null else null
	var height := 0.0
	if layer == null and hat_hot_service != null:
		var below := hat_hot_service.query_quietly(f.latitude, f.longitude, 9000.0)
		height = float(below.hot) if below.valid and below.hot != null else 0.0
	f.work_out(layer, height)


func _wind_now(second: float) -> Array:
	if atmosphere == null:
		return [second, 90.0, 3.0]
	return [second, fposmod(atmosphere.wind_direction + 180.0, 360.0), atmosphere.wind_speed]


# --- The numbers of all fires ----------------------------------------------------------------

func _write() -> void:
	var all := PackedFloat64Array()
	for f in fires:
		all.append_array([f.id, f.latitude, f.longitude, f.started, f.size, f.pace, f.put_out, f.seed, f.winds.size(), f.outline.size() / 2])
		for w: Array in f.winds:
			all.append_array(w)
		all.append_array(f.outline)
	_written = all


func _read(all: PackedFloat64Array) -> void:
	_written = all
	var kept := {}
	var i := 0
	while i + HEAD <= all.size():
		var id := int(all[i])
		var f := fire(id)
		var new := f == null
		if new:
			f = Wildfire.new()
			f.id = id
		f.latitude = all[i + 1]
		f.longitude = all[i + 2]
		f.started = all[i + 3]
		f.size = all[i + 4]
		f.pace = all[i + 5]
		f.put_out = all[i + 6]
		f.seed = int(all[i + 7])
		var winds := []
		var corners := int(all[i + 9]) * 2
		var at := i + HEAD
		i = at + int(all[i + 8]) * 3 + corners
		if i > all.size():
			push_error("Wildfires: the situation is cut short")
			break
		for w in range(at, i - corners, 3):
			winds.append([all[w], all[w + 1], all[w + 2]])
		f.outline = all.slice(i - corners, i)
		var turned := winds != f.winds
		f.winds = winds
		kept[id] = true
		if new:
			_add(f)
		elif turned:
			_work_out(f)
	for f in fires.duplicate():
		if not kept.has(f.id):
			_drop(f)


## The wind of the Atmosphere goes into the fires' own notes: a front runs on with the wind of its time.
func _note_wind() -> void:
	if atmosphere == null or (entity_manager != null and entity_manager.is_following()):
		return
	for f in fires:
		if not f.burns() or f.winds.size() >= MOST_WINDS:
			continue
		var wind := _wind_now(f.age())
		var before: Array = f.winds[-1]
		if wind[0] - before[0] < NOTE and f.winds.size() > 1:
			continue
		if absf(wind[2] - before[2]) > CHANGED or (absf(angle_difference(deg_to_rad(wind[1]), deg_to_rad(before[1]))) > deg_to_rad(TURNED) and wind[2] > 1.0):
			f.winds.append(wind)
			_write()
			_work_out(f)


# --- Each frame ------------------------------------------------------------------------------

func _process(_delta: float) -> void:
	_note_wind()
	_tell()
	if _tile_materials == null or georeference == null:
		return
	if fires.is_empty() or not enabled:
		if not _drawn.is_empty():
			_drawn = []
			Shaders.clear()
			_maps_old = true
		return
	var eye := camera.global_position if camera != null else Vector3.ZERO
	_choose(eye)
	var exposure := IrisFx.exposure(get_tree())
	var lights := atmosphere.celestial_lights if atmosphere != null else null
	var sun := Vector3(0.3, 0.9, 0.3).normalized()
	var direct := 1.0
	if lights != null:
		sun = lights.sun_direction if lights.sun_direction.y > -0.03 else lights.moon_direction
		direct = smoothstep(0.0, 0.1, lights.sun_direction.y) * atmosphere.cloud_sun_transmittance
	var shades: RID = _shade_wrapper.texture_rd_rid
	for f in fires:
		f.show_now(georeference, eye, exposure, sun, shades, true)
	var places := [Vector4.ZERO, Vector4.ZERO, Vector4.ZERO, Vector4.ZERO]
	var shade_places := places.duplicate()
	var outs := Vector4.ONE * 1e9
	for i in _drawn.size():
		var f: Wildfire = _drawn[i]
		places[i] = Vector4(f.position.x, f.position.z, 1.0 / f.size, f.age())
		if not f.is_over():
			outs[i] = f.put_out
			if f.smoke != null and f.smoke.there and shades.is_valid():
				shade_places[i] = Vector4(f.position.x + f.smoke.shade_middle.x, f.position.z + f.smoke.shade_middle.y, 1.0 / f.smoke.shade_side, f.position.y)
	RenderingServer.global_shader_parameter_set(&"fire_places", Projection(places[0], places[1], places[2], places[3]))
	RenderingServer.global_shader_parameter_set(&"fire_shade_places", Projection(shade_places[0], shade_places[1], shade_places[2], shade_places[3]))
	RenderingServer.global_shader_parameter_set(&"fire_outs", outs)
	RenderingServer.global_shader_parameter_set(&"fire_sun", Vector4(sun.x, sun.y, sun.z, direct))
	RenderingServer.global_shader_parameter_set(&"fire_light", Vector4(clampf(6000.0 * exposure, 0.02, 3.0), IrisTime.shader_time(),
			0.0 if _drawn.is_empty() else 1.0, scorching))


## The nearest fires are drawn.
func _choose(eye: Vector3) -> void:
	var near := fires.filter(func(f: Wildfire) -> bool: return f.spread != null and f.position.distance_to(eye) < REACH + f.size)
	if near.size() > Shaders.MOST:
		near.sort_custom(func(a: Wildfire, b: Wildfire) -> bool: return a.position.distance_squared_to(eye) < b.position.distance_squared_to(eye))
		near.resize(Shaders.MOST)
		near.sort_custom(func(a: Wildfire, b: Wildfire) -> bool: return a.id < b.id)
	if near == _drawn and not _maps_old:
		return
	_drawn = near
	_maps_old = false
	var images: Array[Image] = []
	for i in Shaders.MOST:
		var image: Image
		if i < near.size():
			image = near[i].spread.map()
			near[i].slice = i
		else:
			image = Image.create(WildfireSpread.CELLS, WildfireSpread.CELLS, false, Image.FORMAT_RGF)
		image.convert(Image.FORMAT_RGH)
		images.append(image)
	for f in fires:
		if not f in near:
			f.slice = -1
	_maps = Texture2DArray.new()
	_maps.create_from_images(images)
	RenderingServer.global_shader_parameter_set(&"fire_maps", _maps.get_rid())


func _make_shades() -> void:
	var rd := RenderingServer.get_rendering_device()
	var f := RDTextureFormat.new()
	f.texture_type = RenderingDevice.TEXTURE_TYPE_2D_ARRAY
	f.width = WildfireSmoke.SHADE
	f.height = WildfireSmoke.SHADE
	f.array_layers = Shaders.MOST
	f.format = RenderingDevice.DATA_FORMAT_R8G8B8A8_UNORM
	f.usage_bits = RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_TO_BIT
	_shades = rd.texture_create(f, RDTextureView.new())
	rd.texture_clear(_shades, Color.WHITE, 0, 1, 0, Shaders.MOST)
	_take_shades.call_deferred(_shades)


func _take_shades(texture: RID) -> void:
	_shade_wrapper.texture_rd_rid = texture
	RenderingServer.global_shader_parameter_set(&"fire_shades", _shade_wrapper.get_rid())


# --- Materials: what TileMaterials asks ------------------------------------------------------

func patches_materials() -> bool:
	return true


func material_key(m: BaseMaterial3D) -> String:
	var key: String = Shaders.key_of(m)
	return "views" if key == "far" and TreeViews.draws(m) else key


func material_lines(kind: SurfaceShader.Kind, key: String) -> SurfaceShader.Lines:
	return Shaders.looks(key, kind.is_lit())


func material_patched(_m: BaseMaterial3D) -> void:
	pass


# --- Sen -------------------------------------------------------------------------------------

func state_of(f: Wildfire) -> States:
	return States.burntArea if f.is_over() else (States.burning if f.spread == null or f.burns() else States.out)


func _publish() -> void:
	var sen := get_node_or_null(^"/root/Sen")
	if sen == null or not sen.is_running():
		return # IrisSenControl says so
	var bus := IrisNodes.publish_bus()
	_object = _Manager.new(object_name)
	_object.owner_node = weakref(self)
	_object.publish_failed.connect(func(error): push_error("Wildfires: cannot publish %s on %s: %s" % [object_name, bus, error]))
	if _object.publish(bus) != OK:
		push_error("Wildfires: cannot publish %s on %s" % [object_name, bus])
		_object = null


## The list for the hosts, when something in it has changed.
func _tell() -> void:
	if _object == null:
		return
	var states := {}
	for f in fires:
		if f.spread != null:
			states[f.id] = state_of(f)
	if states == _told:
		return
	_object.wildfires = fires.filter(func(f: Wildfire) -> bool: return states.has(f.id)).map(func(f: Wildfire) -> Dictionary:
		return {"id": f.id, "state": states[f.id], "position": {"lat": f.latitude, "lon": f.longitude, "alt": f.spread.base}, "burntArea": f.burnt_area()})
	for id: int in states:
		if states[id] != _told.get(id):
			_object.emit_wildfireChanged(id, states[id])
	_told = states


## The Sen object: forwards the calls to the node (weak reference: freed with the node).
class _Manager extends SenWildfires.WildfireManagerBase:
	var owner_node: WeakRef

	func _node() -> Wildfires:
		return owner_node.get_ref() as Wildfires if owner_node != null else null

	func _ignite(position: SenCommon.GeodeticPosition, burningFor: float, spread: float, size: float) -> int:
		var node := _node()
		return node.ignite(position.lat, position.lon, burningFor, spread, size) if node != null else 0

	func _extinguish(id: int):
		var node := _node()
		return null if node != null and node.put_out(id) else "there is no fire %d" % id

	func _addBurntArea(corners: Array, hoursAgo: float) -> int:
		var node := _node()
		var flat := PackedFloat64Array()
		for c: Variant in corners:
			flat.append_array([c.lat, c.lon])
		return node.add_burnt_area(flat, hoursAgo) if node != null else 0

	func _getBurntArea(id: int) -> float:
		var f := _node().fire(id) if _node() != null else null
		return f.burnt_area() if f != null else 0.0

	func _remove(id: int):
		var node := _node()
		return null if node != null and node.remove(id) else "there is no fire %d" % id

	func _clear():
		var node := _node()
		if node != null:
			node.clear()
