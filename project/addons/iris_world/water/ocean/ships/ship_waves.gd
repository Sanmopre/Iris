class_name ShipWaves
extends Node
## Ships and the sea's waves, for Ocean: how high the water is under a ship (get_water, which ShipMotion floats it on), and the waves
## that the nearest ships make, reflect and shelter from (docs/features/ships.md).
##
## A ship registers with its hull (add), says every frame where it is (place), and leaves (remove). Around each of the PATCHES nearest
## ships a square of water that moves along is simulated on the graphics card, STEP by STEP on the sea's clock:
##
## | Shader | Does |
## |---|---|
## | ship_load.glsl | moves the last state with the patch; the hull (a map of its underside, ShipHull) pushes water away where it goes into it, by the sea's waves or its own movement, and holds the surface down |
## | ship_fft.glsl, ship_spectrum.glsl | each wave length moves on at its own speed: the V behind the ship, waves bending around it |
## | ship_resolve.glsl | foam at the bow, along the hull, behind it and where waves break; the pictures for the shaders |
##
## ocean.gdshader (ship_waves.gdshaderinc) adds the patches to the sea and leaves the water out of the hulls. What the ship leaves
## behind beyond its patch is WakeField's.

const PATCHES := 4
## Hulls whose inside is kept dry, and ships that are told the height of the water.
const DRY_HULLS := 8
const MOST_SHIPS := 64
## The usual length of a step; each is as long as it must be for the waves to keep up with the ship at any frame rate.
const STEP := 1.0 / 30.0
## At most so many in a frame. Each has parameters of its own: the graphics card may see all of a frame's buffer updates before its
## first step.
const MOST_STEPS := 3
const COLUMNS := ShipHull.COLUMNS
const FRAME_VECTORS := 11 # SeaFrame
## Bindings of patch.glslinc that each shader has.
const USES := {"load": [0, 1, 2, 3, 4], "spectrum": [0, 3], "resolve": [0, 1, 2, 3, 5, 6]}

var ocean: Ocean
## Cells along a side of each patch: 256 or 512.
var resolution := 512
## Strength of the waves that ships make: 1 as computed, 0 none.
var strength := 1.0
## Farther than this many lengths of the ship (and at least 1200 m) from the camera it makes no waves of its own.
const NEAR_LENGTHS := 25.0

class _Ship:
	var id := 0
	var hull: ShipHull
	var placed := false
	var inland := false # on a river or a lake: its waves are others
	var ecef := PackedFloat64Array() # its middle on the still water
	var before := PackedFloat64Array() # at the last step of its patch
	var heading := 0.0 # rad clockwise from north
	var roll := 0.0
	var pitch := 0.0
	var heave := 0.0
	var speed := 0.0
	var strength := 1.0
	var layer := -1 # its hull map
	var patch: _Patch
	var water := PackedFloat32Array() # the last heights read back, when, and the ones before
	var water_at := -1.0
	var water_before := PackedFloat32Array()
	var water_before_at := -1.0

class _Patch:
	var index := 0
	var ship: _Ship
	var extent := 100.0
	var center := PackedFloat64Array()
	var frame: Array[Vector3] = []
	var half := 0 # of the buffers that is read next
	var first := true
	var buffers: Array[RID] = []
	var params: Array[RID] = [] # of each step in a frame
	var sets: Array[Dictionary] = [] # of each step: shader name -> uniform set
	var fft_set: RID

var _ships := {} # id -> _Ship
var _next_id := 1
var _patches: Array[_Patch] = []
var _layers: Array = [] # hull map layer -> _Ship or null
var _rd: RenderingDevice
var _shaders := {}
var _pipelines := {}
var _rids: Array[RID] = []
var _displacement: RID
var _slope: RID
var _hull_maps: RID
var _displacement_texture := Texture2DArrayRD.new()
var _slope_texture := Texture2DArrayRD.new()
var _hull_texture := Texture2DArrayRD.new()
var _repeat: RID
var _clamp: RID
var _sea_sets := {} # shader -> uniform set of the sea's textures
var _places: RID
var _points: RID
var _heights: RID
var _probe_set: RID
var _asked := {} # what the read back on its way was asked for
var _waiting := false
var _stepped := NAN
var _time := 0.0 # of the waves drawn
var _clock := 0.0 # goes on between them
var _frame := 0.0 # how long the last frame took on it


func _ready() -> void:
	_layers.resize(DRY_HULLS)
	_rd = RenderingServer.get_rendering_device()
	if _rd == null or ocean == null or ocean.generator == null:
		_rd = null
		return
	_make()


func _exit_tree() -> void:
	if _rd == null:
		return
	if _waiting:
		_waiting = false
	ocean.tell(&"ship_count", 0)
	ocean.tell(&"ship_displacement", null)
	ocean.tell(&"ship_slope", null)
	ocean.tell(&"ship_hulls", null)
	_displacement_texture.texture_rd_rid = RID()
	_slope_texture.texture_rd_rid = RID()
	_hull_texture.texture_rd_rid = RID()
	for i in range(_rids.size() - 1, -1, -1):
		if _rids[i].is_valid():
			_rd.free_rid(_rids[i])
	_rids.clear()
	_rd = null


# ------------------------------------------------------------------------------------------------ for the ships

## A ship with this hull; returns its id.
func add(hull: ShipHull) -> int:
	var ship := _Ship.new()
	ship.id = _next_id
	ship.hull = hull
	_next_id += 1
	_ships[ship.id] = ship
	if _rd != null:
		_write_points()
	return ship.id


func remove(id: int) -> void:
	var ship: _Ship = _ships.get(id)
	if ship == null:
		return
	_drop_patch(ship)
	if ship.layer >= 0:
		_layers[ship.layer] = null
	_ships.erase(id)
	if _rd != null:
		_write_points()


## Where the ship is: `ecef` its origin on the still water, heading (rad clockwise from north), roll (starboard down) and pitch
## (bow up), heave over the still water (m), speed through the water (m/s), and how strong its waves are (1: as they are). `inland`:
## it floats on a river or a lake.
func place(id: int, ecef: PackedFloat64Array, heading: float, roll: float, pitch: float, heave: float, speed: float,
		wave_strength := 1.0, inland := false) -> void:
	var ship: _Ship = _ships.get(id)
	if ship == null:
		return
	ship.ecef = ecef.duplicate()
	ship.heading = heading
	ship.roll = roll
	ship.pitch = pitch
	ship.heave = heave
	ship.speed = speed
	ship.strength = wave_strength
	ship.inland = inland
	ship.placed = true


## The height of the water (m over the still water) under each column of the ship's hull (ShipHull.column_at) now: the last heights
## that came back from the graphics card, carried on to this moment. Empty while there are none.
func get_water(id: int) -> PackedFloat32Array:
	var ship: _Ship = _ships.get(id)
	if ship == null or ship.water_at < 0.0:
		return PackedFloat32Array()
	var out := ship.water.duplicate()
	var between := ship.water_at - ship.water_before_at
	if ship.water_before_at < 0.0 or between < 0.001 or between > 0.5:
		return out
	var on := clampf(_clock + _frame - ship.water_at, 0.0, 0.2) / between
	for i in out.size():
		out[i] += (out[i] - ship.water_before[i]) * on
	return out


func has_patch(id: int) -> bool:
	var ship: _Ship = _ships.get(id)
	return ship != null and ship.patch != null


func count() -> int:
	return _ships.size()


# ------------------------------------------------------------------------------------------------ every frame

## Ocean, before drawing: `time`: of the waves drawn; `clock`: the time it is; `camera`: ECEF of the camera.
func update(time: float, clock: float, camera: PackedFloat64Array) -> void:
	_frame = clampf(clock - _clock, 0.0, 0.1)
	_clock = clock
	_time = time
	if _rd == null:
		return
	_choose(camera)
	if is_nan(_stepped) or time < _stepped or time - _stepped > 0.5:
		_stepped = time - STEP
	var steps := steps_for(time - _stepped)
	if steps.x > 0:
		_stepped = time
		for patch in _patches:
			if patch.ship != null:
				for i in steps.x:
					_step(patch, i, float(i + 1) / steps.x, steps.y)
				patch.ship.before = patch.ship.ecef.duplicate()
	_probe()
	_show()


## How many steps (x) of which length (y, s) the waves take after `passed` seconds; 0: they wait for the next frame. The ship moves
## on by all that has passed. If the waves did less, the ship would be faster than it is for them, and its waves much too high.
static func steps_for(passed: float) -> Vector2:
	if passed < 0.74 * STEP:
		return Vector2.ZERO
	var number := clampi(roundi(passed / STEP), 1, MOST_STEPS)
	return Vector2(number, minf(passed / number, 1.5 * STEP))


## Gives the patches to the nearest ships, and the maps' layers to a few more.
func _choose(camera: PackedFloat64Array) -> void:
	var near := []
	for id in _ships:
		var ship: _Ship = _ships[id]
		if not ship.placed:
			continue
		var d := Vector3(ship.ecef[0] - camera[0], ship.ecef[1] - camera[1], ship.ecef[2] - camera[2]).length()
		var reach := maxf(NEAR_LENGTHS * ship.hull.length, 1200.0)
		if d > reach * (1.2 if ship.patch != null else 1.0):
			_drop_patch(ship)
			if d > 3.0 * reach:
				_drop_layer(ship)
				continue
		near.append([d * (0.8 if ship.patch != null else 1.0) + (0.0 if d < reach * 1.2 else 1e6), ship])
	near.sort_custom(func(a, b): return a[0] < b[0])
	for i in range(DRY_HULLS, near.size()):
		_drop_layer(near[i][1])
	for i in range(PATCHES, near.size()):
		_drop_patch(near[i][1])
	for i in mini(near.size(), DRY_HULLS):
		var ship: _Ship = near[i][1]
		if ship.layer < 0:
			_take_layer(ship)
		if i < PATCHES and ship.patch == null and near[i][0] < 1e6 and strength * ship.strength > 0.0 and ship.layer >= 0:
			_take_patch(ship)
		elif ship.patch != null and strength * ship.strength <= 0.0:
			_drop_patch(ship)


func _take_layer(ship: _Ship) -> void:
	for i in DRY_HULLS:
		if _layers[i] == null:
			_layers[i] = ship
			ship.layer = i
			_write_map(i, ship.hull)
			return


func _drop_layer(ship: _Ship) -> void:
	_drop_patch(ship)
	if ship.layer >= 0:
		_layers[ship.layer] = null
		ship.layer = -1


func _write_map(layer: int, hull: ShipHull) -> void:
	var image := hull.image()
	image.convert(Image.FORMAT_RGH)
	_rd.texture_update(_hull_maps, layer, image.get_data())


func _take_patch(ship: _Ship) -> void:
	for patch in _patches:
		if patch.ship == null:
			patch.ship = ship
			ship.patch = patch
			patch.extent = maxf(4.0 * ship.hull.length, 70.0)
			patch.first = true
			patch.half = 0
			_clear(patch)
			ship.before = ship.ecef.duplicate()
			patch.center = _behind(ship)
			patch.frame = ShoreField._enu_at(patch.center)
			return


func _drop_patch(ship: _Ship) -> void:
	if ship.patch != null:
		ship.patch.ship = null
		ship.patch = null


## The middle of a ship's patch: behind the ship, most of its waves are there.
func _behind(ship: _Ship) -> PackedFloat64Array:
	var frame := ShoreField._enu_at(ship.ecef)
	var bow := frame[0] * sin(ship.heading) + frame[1] * cos(ship.heading)
	var extent := maxf(4.0 * ship.hull.length, 70.0)
	var back := -bow * 0.22 * extent * clampf(ship.speed / 3.0, 0.0, 1.0)
	return PackedFloat64Array([ship.ecef[0] + back.x, ship.ecef[1] + back.y, ship.ecef[2] + back.z])


## The `number`th step of this frame, `seconds` long, with the ship `share` of the way from where it was to where it is.
func _step(patch: _Patch, number: int, share: float, seconds: float) -> void:
	var ship := patch.ship
	var cell := patch.extent / resolution
	var at := ship.ecef.duplicate()
	for i in 3:
		at[i] = lerpf(ship.before[i], ship.ecef[i], share)
	# the patch follows in whole cells
	var goal := _behind(ship)
	var off := Vector3(goal[0] - patch.center[0], goal[1] - patch.center[1], goal[2] - patch.center[2])
	var shift := Vector2i(roundi(off.dot(patch.frame[0]) / cell), roundi(off.dot(patch.frame[1]) / cell))
	if absi(shift.x) > resolution / 2 or absi(shift.y) > resolution / 2: # it was put somewhere else
		_clear(patch)
		patch.first = true
		patch.center = goal
		patch.frame = ShoreField._enu_at(goal)
		ship.before = ship.ecef.duplicate()
		at = ship.ecef
		shift = Vector2i.ZERO
	elif shift != Vector2i.ZERO:
		var move := patch.frame[0] * shift.x * cell + patch.frame[1] * shift.y * cell \
				+ patch.frame[2] * off.dot(patch.frame[2])
		patch.center = PackedFloat64Array([patch.center[0] + move.x, patch.center[1] + move.y, patch.center[2] + move.z])
		patch.frame = ShoreField._enu_at(patch.center)
	var hull := ship.hull
	var to_ship := Vector3(at[0] - patch.center[0], at[1] - patch.center[1], at[2] - patch.center[2])
	# waves shorter than two cells cannot be drawn; the hull's own depth lets the shorter ones pass over
	var weights := Vector4()
	var waves := ocean.waves_at(ship.inland)
	for i in waves.size():
		weights[i] = waves[i].displacement_scale * smoothstep(4.0 * cell, 24.0 * cell, waves[i].tile_length.x)
	var data := _sea_frame(patch.center, weights, ship, 1.0)
	var hold := minf(14.0, 0.25 * 4.0 * cell / (seconds * seconds * 9.81 * PI))
	var highest := minf(0.55 * ship.speed * ship.speed / (2.0 * 9.81), 0.6 * hull.draft) + 0.12 * hull.draft + 0.05
	var lifted := smoothstep(0.55, 1.1, ship.speed / sqrt(9.81 * hull.length)) # a planing boat skims over the water
	data.append_array([cell, resolution, shift.x, shift.y,
			to_ship.dot(patch.frame[0]), to_ship.dot(patch.frame[1]), ship.heave, hull.draft,
			cos(ship.heading), sin(ship.heading), sin(ship.roll), sin(ship.pitch),
			hull.area.position.x, hull.area.position.y, hull.area.size.x, hull.area.size.y,
			ship.speed, hull.length, hull.beam, highest,
			seconds, hold, strength * ship.strength * (1.0 - 0.7 * lifted), 1.0 if patch.first else 0.0,
			patch.index, ship.layer, patch.half, 0.0])
	patch.first = false
	var bytes := data.to_byte_array()
	_rd.buffer_update(patch.params[number], 0, bytes.size(), bytes)
	var groups := resolution / 8
	_dispatch(patch, number, "load", groups)
	_transform(patch, 0, 1, 1, -1.0)
	_dispatch(patch, number, "spectrum", groups)
	_transform(patch, 2, 0, 2, 1.0)
	_dispatch(patch, number, "resolve", groups)
	patch.half = 1 - patch.half


## Each shader is a compute list of its own: what follows waits for it. (compute_list_add_barrier sets the last push constants again,
## also for a shader that has none.)
func _dispatch(patch: _Patch, number: int, shader: String, groups: int) -> void:
	var list := _rd.compute_list_begin()
	_rd.compute_list_bind_compute_pipeline(list, _pipelines[shader])
	_rd.compute_list_bind_uniform_set(list, patch.sets[number][shader], 0)
	if shader == "load":
		_rd.compute_list_bind_uniform_set(list, _sea_sets[shader], 1)
	_rd.compute_list_dispatch(list, groups, groups, 1)
	_rd.compute_list_end()


## `fields` fields from `field` on, there and back through `over`: both ways of the plane.
func _transform(patch: _Patch, field: int, over: int, fields: int, direction: float) -> void:
	for way in [[field, over], [over, field]]:
		var push := PackedByteArray()
		push.resize(20)
		push.encode_s32(0, resolution)
		push.encode_s32(4, roundi(log(resolution) / log(2)))
		push.encode_s32(8, way[0])
		push.encode_s32(12, way[1])
		push.encode_float(16, direction)
		var list := _rd.compute_list_begin()
		_rd.compute_list_bind_compute_pipeline(list, _pipelines["fft"])
		_rd.compute_list_bind_uniform_set(list, patch.fft_set, 0)
		_rd.compute_list_set_push_constant(list, push, 20)
		_rd.compute_list_dispatch(list, 1, resolution, fields)
		_rd.compute_list_end()


## SeaFrame of sea_frame.glslinc at an ECEF point for a ship, whose own waves are left out; `swell`: how much of the swell counts.
func _sea_frame(ecef: PackedFloat64Array, weights: Vector4, without: _Ship, swell: float) -> PackedFloat32Array:
	var lla := GeoViewCamera.ecef_to_lla(ecef[0], ecef[1], ecef[2])
	var pattern := ocean.pattern_at(lla[0], lla[1])
	var out := PackedFloat32Array()
	out.resize(FRAME_VECTORS * 4)
	var displaced: float = _parameter(&"displacement_strength", 1.0)
	var waves := ocean.waves_at(without.inland)
	for i in waves.size():
		var length := waves[i].tile_length.x
		out[i * 2] = fposmod(pattern[0], length)
		out[i * 2 + 1] = fposmod(pattern[1], length)
		out[8 + i] = 1.0 / length
		out[12 + i] = weights[i] * displaced
	out[40] = waves[0].layer if not waves.is_empty() else 0
	var cascade := ocean.swell_cascade() if not without.inland else null
	if cascade != null:
		var length := cascade.tile_length.x
		out[36] = fposmod(pattern[0], length)
		out[37] = fposmod(pattern[1], length)
		out[38] = 1.0 / length
		out[39] = swell * displaced
		out[41] = cascade.layer
	out[16] = pattern[2]
	out[17] = pattern[3]
	var fade: Vector2 = _parameter(&"mesh_coast_fade", Vector2(15.0, 120.0))
	if ocean.shore != null and ocean.shore.is_ready() and not without.inland: # (a lake has no coast there: open water)
		var uv := ocean.shore.uv_at(ecef)
		out[18] = 1.0 / ocean.shore.extent
		out[19] = _parameter(&"lee_strength", 1.0)
		out[20] = uv.x
		out[21] = uv.y
	out[22] = fade.x
	out[23] = fade.y
	for patch in _patches:
		if patch.ship == null or patch.ship == without or patch.first:
			continue
		var d := Vector3(ecef[0] - patch.center[0], ecef[1] - patch.center[1], ecef[2] - patch.center[2])
		if d.length() > patch.extent * 1.5:
			continue
		out[24 + patch.index * 2] = d.dot(patch.frame[0]) / patch.extent + 0.5
		out[24 + patch.index * 2 + 1] = d.dot(patch.frame[1]) / patch.extent + 0.5
		out[32 + patch.index] = 1.0 / patch.extent
	return out


## A setting of the sea's material, or what its shader says without one.
func _parameter(parameter: StringName, fallback: Variant) -> Variant:
	var value = ocean.material.get_shader_parameter(parameter)
	return fallback if value == null else value


# ------------------------------------------------------------------------------------------------ the water under the ships

func _write_points() -> void:
	var data := PackedFloat32Array()
	var n := 0
	for id in _ships:
		if n == MOST_SHIPS:
			break
		for p in (_ships[id] as _Ship).hull.column_at:
			data.append(p.x)
			data.append(p.y)
		n += 1
	if n > 0:
		var bytes := data.to_byte_array()
		_rd.buffer_update(_points, 0, bytes.size(), bytes)


func _probe() -> void:
	if _waiting or _ships.is_empty():
		return
	var data := PackedFloat32Array()
	var ids := []
	for id in _ships:
		if ids.size() == MOST_SHIPS:
			break
		var ship: _Ship = _ships[id]
		ids.append(id)
		if not ship.placed:
			var nothing := PackedFloat32Array()
			nothing.resize(FRAME_VECTORS * 4 + 4)
			data.append_array(nothing)
			continue
		# a hull does not feel waves that are short for it, or that do not reach down to its keel
		var weights := Vector4()
		var waves := ocean.waves_at(ship.inland)
		for i in waves.size():
			var length := waves[i].tile_length.x
			var pitch := ship.hull.length / ShipHull.COLUMNS_ALONG
			weights[i] = waves[i].displacement_scale * exp(-ship.hull.draft * TAU / (0.35 * length)) \
					* clampf(length / (5.0 * pitch), 0.0, 1.0)
		var swell_length := 9.81 * ocean.swell_period * ocean.swell_period / TAU
		data.append_array(_sea_frame(ship.ecef, weights, ship, exp(-ship.hull.draft * TAU / swell_length)))
		data.append_array([cos(ship.heading), sin(ship.heading), 0.0, 0.0])
	var bytes := data.to_byte_array()
	_rd.buffer_update(_places, 0, bytes.size(), bytes)
	var list := _rd.compute_list_begin()
	_rd.compute_list_bind_compute_pipeline(list, _pipelines["probe"])
	_rd.compute_list_bind_uniform_set(list, _probe_set, 0)
	_rd.compute_list_bind_uniform_set(list, _sea_sets["probe"], 1)
	_rd.compute_list_dispatch(list, ids.size(), 1, 1)
	_rd.compute_list_end()
	_asked = {"ids": ids, "at": _time}
	_waiting = _rd.buffer_get_data_async(_heights, _take_heights, 0, ids.size() * COLUMNS * 4) == OK


func _take_heights(bytes: PackedByteArray) -> void:
	if not _waiting:
		return
	_waiting = false
	var heights := bytes.to_float32_array()
	var ids: Array = _asked.ids
	for n in ids.size():
		var ship: _Ship = _ships.get(ids[n])
		if ship == null or not ship.placed or heights.size() < (n + 1) * COLUMNS:
			continue
		var water := heights.slice(n * COLUMNS, (n + 1) * COLUMNS)
		var good := true
		for h in water:
			if not is_finite(h) or absf(h) > 60.0:
				good = false
		if good:
			ship.water_before = ship.water
			ship.water_before_at = ship.water_at
			ship.water = water
			ship.water_at = _asked.at


# ------------------------------------------------------------------------------------------------ for the shaders

func _show() -> void:
	var patches := PackedVector4Array()
	var hull_at := PackedVector4Array()
	var hull_turn := PackedVector4Array()
	var hull_area := PackedVector4Array()
	patches.resize(PATCHES)
	hull_at.resize(DRY_HULLS)
	hull_turn.resize(DRY_HULLS)
	hull_area.resize(DRY_HULLS)
	var geo := ocean.georeference
	var basis := geo.get_tx_ecef_to_engine().basis
	var o := PackedFloat64Array([geo.get_ecef_x(), geo.get_ecef_y(), geo.get_ecef_z()])
	var waves := 0
	for patch in _patches:
		if patch.ship == null or patch.first:
			continue
		var p := basis * Vector3(patch.center[0] - o[0], patch.center[1] - o[1], patch.center[2] - o[2])
		patches[patch.index] = Vector4(p.x, p.y, p.z, patch.extent)
		waves += 1
	var hulls := 0
	for i in DRY_HULLS:
		var ship: _Ship = _layers[i]
		if ship == null:
			continue
		var p := basis * Vector3(ship.ecef[0] - o[0], ship.ecef[1] - o[1], ship.ecef[2] - o[2])
		var area := ship.hull.area
		var corner := area.position.abs().max((area.position + area.size).abs())
		hull_at[i] = Vector4(p.x, p.y, p.z, corner.length())
		hull_turn[i] = Vector4(ship.heading, ship.heave, sin(ship.roll), sin(ship.pitch))
		hull_area[i] = Vector4(area.position.x, area.position.y, area.size.x, area.size.y)
		hulls += 1
	ocean.tell(&"ship_count", waves)
	ocean.tell(&"ship_patches", patches)
	ocean.tell(&"ship_hull_count", hulls)
	ocean.tell(&"ship_hull_at", hull_at)
	ocean.tell(&"ship_hull_turn", hull_turn)
	ocean.tell(&"ship_hull_area", hull_area)


# ------------------------------------------------------------------------------------------------ on the graphics card

func _make() -> void:
	var here: String = (get_script() as Script).resource_path.get_base_dir()
	for shader_name in ["load", "fft", "spectrum", "resolve", "probe"]:
		var file: RDShaderFile = load("%s/%s.glsl" % [here, "sea_probe" if shader_name == "probe" else "ship_" + shader_name])
		_shaders[shader_name] = _keep(_rd.shader_create_from_spirv(file.get_spirv()))
		_pipelines[shader_name] = _keep(_rd.compute_pipeline_create(_shaders[shader_name]))
	_repeat = _keep(_rd.sampler_create(_sampler(RenderingDevice.SAMPLER_REPEAT_MODE_REPEAT)))
	_clamp = _keep(_rd.sampler_create(_sampler(RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE)))
	var drawn := RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT \
			| RenderingDevice.TEXTURE_USAGE_CAN_COPY_TO_BIT
	_displacement = _pictures(resolution, resolution, PATCHES, RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT, drawn)
	_slope = _pictures(resolution, resolution, PATCHES, RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT, drawn)
	_hull_maps = _pictures(ShipHull.ACROSS, ShipHull.ALONG, DRY_HULLS, RenderingDevice.DATA_FORMAT_R16G16_SFLOAT,
			RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_CAN_UPDATE_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_TO_BIT)
	for shader_name in ["load", "probe"]:
		_sea_sets[shader_name] = _keep(_rd.uniform_set_create([
				_sampled(0, _repeat, ocean.generator.descriptors[&"displacement_map"].rid),
				_sampled(1, _clamp, ocean.shore.get_distance_rid() if ocean.shore != null and ocean.shore.get_distance_rid().is_valid() else _no_coast()),
				_sampled(2, _clamp, _displacement),
				_sampled(3, _clamp, ocean.shore.get_lee_rid() if ocean.shore != null and ocean.shore.get_lee_rid().is_valid() else _no_coast())], _shaders[shader_name], 1))
	for i in PATCHES:
		var patch := _Patch.new()
		patch.index = i
		var cells := resolution * resolution
		for bytes in [cells * 16 * 2, cells * 8 * 2, cells * 16 * 4]:
			patch.buffers.append(_keep(_rd.storage_buffer_create(bytes)))
		for number in MOST_STEPS:
			var params := _keep(_rd.uniform_buffer_create((FRAME_VECTORS + 7) * 16))
			var all := [_uniform(0, RenderingDevice.UNIFORM_TYPE_UNIFORM_BUFFER, params),
					_uniform(1, RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER, patch.buffers[0]),
					_uniform(2, RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER, patch.buffers[1]),
					_uniform(3, RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER, patch.buffers[2]),
					_sampled(4, _clamp, _hull_maps),
					_uniform(5, RenderingDevice.UNIFORM_TYPE_IMAGE, _displacement),
					_uniform(6, RenderingDevice.UNIFORM_TYPE_IMAGE, _slope)]
			var sets := {}
			for shader_name in USES: # each shader's own
				var used: Array[RDUniform] = []
				for binding in USES[shader_name]:
					used.append(all[binding])
				sets[shader_name] = _keep(_rd.uniform_set_create(used, _shaders[shader_name], 0))
			patch.params.append(params)
			patch.sets.append(sets)
		patch.fft_set = _keep(_rd.uniform_set_create([_uniform(0, RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER, patch.buffers[2])],
				_shaders["fft"], 0))
		_patches.append(patch)
	_places = _keep(_rd.storage_buffer_create(MOST_SHIPS * (FRAME_VECTORS + 1) * 16))
	_points = _keep(_rd.storage_buffer_create(MOST_SHIPS * COLUMNS * 8))
	_heights = _keep(_rd.storage_buffer_create(MOST_SHIPS * COLUMNS * 4))
	_probe_set = _keep(_rd.uniform_set_create([_uniform(0, RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER, _places),
			_uniform(1, RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER, _points),
			_uniform(2, RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER, _heights)], _shaders["probe"], 0))
	_displacement_texture.texture_rd_rid = _displacement
	_slope_texture.texture_rd_rid = _slope
	_hull_texture.texture_rd_rid = _hull_maps
	ocean.tell(&"ship_displacement", _displacement_texture)
	ocean.tell(&"ship_slope", _slope_texture)
	ocean.tell(&"ship_hulls", _hull_texture)


func _clear(patch: _Patch) -> void:
	for i in 2:
		_rd.buffer_clear(patch.buffers[i], 0, resolution * resolution * (16 if i == 0 else 8) * 2)


func _keep(rid: RID) -> RID:
	_rids.append(rid)
	return rid


func _no_coast() -> RID:
	var format := RDTextureFormat.new()
	format.width = 1
	format.height = 1
	format.format = RenderingDevice.DATA_FORMAT_R32G32_SFLOAT
	format.usage_bits = RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT
	return _keep(_rd.texture_create(format, RDTextureView.new(), [PackedFloat32Array([1e4, 0.0]).to_byte_array()]))


func _pictures(width: int, height: int, layers: int, data_format: RenderingDevice.DataFormat, usage: int) -> RID:
	var format := RDTextureFormat.new()
	format.width = width
	format.height = height
	format.array_layers = layers
	format.texture_type = RenderingDevice.TEXTURE_TYPE_2D_ARRAY
	format.format = data_format
	format.usage_bits = usage
	var rid := _keep(_rd.texture_create(format, RDTextureView.new()))
	if usage & RenderingDevice.TEXTURE_USAGE_CAN_COPY_TO_BIT:
		_rd.texture_clear(rid, Color(0, 0, 0, 0), 0, 1, 0, layers)
	return rid


static func _sampler(mode: RenderingDevice.SamplerRepeatMode) -> RDSamplerState:
	var state := RDSamplerState.new()
	state.min_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	state.mag_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	state.repeat_u = mode
	state.repeat_v = mode
	return state


static func _uniform(binding: int, type: RenderingDevice.UniformType, rid: RID) -> RDUniform:
	var uniform := RDUniform.new()
	uniform.binding = binding
	uniform.uniform_type = type
	uniform.add_id(rid)
	return uniform


static func _sampled(binding: int, sampler: RID, texture: RID) -> RDUniform:
	var uniform := RDUniform.new()
	uniform.binding = binding
	uniform.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
	uniform.add_id(sampler)
	uniform.add_id(texture)
	return uniform
