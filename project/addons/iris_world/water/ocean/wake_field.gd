class_name WakeField
extends Node
## The trails that ships leave on the sea, for Ocean (its material draws them, wakes.gdshaderinc).
##
## Each wake follows a source node (a ship; its -Z is forward) and keeps where it has been: points in ECEF with their time, so the
## wake stays on the sea where the ship passed, also after the ship is gone (`release`). wake.gdshader draws the tracks from above
## into two pictures around the camera, a sharp one (`near_extent`) and a large one (`extent`):
## - red, foam: white water at the stern, which tears into a carpet and a net (`foam_time`);
## - green, the slick: the smooth lane of the churned water, still there after half an hour (`slick_time`);
## - blue, the height of the ship's waves, the V that follows it. ShipWaves works them out close to the ship; these go on from there.
## All of it grows with the ship's speed (nothing when it is stopped).
##
## A track is cut into stretches of CHUNK points. A stretch is one mesh that is made once: its shader lets it age. Only the stretch
## that the ship is adding to is made again every frame.

## Metres along a side of the two pictures, and pixels per side of each.
@export var extent := 12000.0
@export var near_extent := 2048.0
@export var size := 2048
## Seconds for the foam and for the slick to fade (e-folding).
@export var foam_time := 120.0
@export var slick_time := 1200.0
## Points older than this (s) are dropped.
@export var max_age := 3600.0
## Speed (m/s) at which a wake is at its strongest (about 16 knots); slower ships leave less.
@export var full_speed := 8.0
## Faster than this (m/s) the source jumped (placed, teleported): its track so far stays and fades, a new one starts.
@export var jump_speed := 60.0

## Seconds on a clock that several computers share (Ocean.shared_time); NAN: a clock of its own.
var shared_time := NAN

var georeference: CesiumGeoreference
var material: ShaderMaterial
## Who hands a uniform on to every water that shows the wakes (Ocean.tell); without one it goes to `material`.
var tell := Callable()

const CHUNK := 48
const SHADER := preload("wake.gdshader")

## A stretch of a track: metres east and south of its origin.
class _Chunk:
	var origin := PackedFloat64Array()
	var east := Vector3.ZERO
	var north := Vector3.ZERO
	var newest := 0.0
	var mesh := ArrayMesh.new()
	var nodes: Array[MeshInstance2D] = [] # two for each picture: churned water, waves

class _Wake:
	var source_id := 0
	var length := 100.0
	var beam := 20.0
	var draft := 5.0
	var strength := 1.0
	var released := false
	var began := 0.0
	## Track: the ship's middle (ECEF, flattened xyz), its starboard (ECEF unit), time (s), way made (m), strength (0..1, from the
	## speed), speed (m/s) and curvature (1/m) of each point that is not in a finished stretch yet; then the ship now (`head`).
	var points: Array[Dictionary] = []
	var head := {}
	var along := 0.0
	var speed := 0.0
	var recorded := 0
	var chunks: Array[_Chunk] = []
	var open: _Chunk
	var looks: Array[ShaderMaterial] = [] # as _Chunk.nodes

class _Picture:
	var viewport: SubViewport
	var extent := 0.0
	var step := 0.0 # moved when the camera is this far from its middle
	var center := PackedFloat64Array()
	var east := Vector3.ZERO
	var north := Vector3.ZERO


var _wakes := {} # id -> _Wake
var _next_id := 1
var _now := 0.0
var _pictures: Array[_Picture] = []
var _shown := false


func _ready() -> void:
	for wide in [near_extent, extent]:
		var picture := _Picture.new()
		picture.extent = wide
		picture.step = wide * 0.1
		picture.viewport = SubViewport.new()
		picture.viewport.size = Vector2i(size, size)
		picture.viewport.disable_3d = true
		picture.viewport.transparent_bg = true # clears to 0: no wake
		picture.viewport.use_hdr_2d = true # heights are below zero as well
		picture.viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
		add_child(picture.viewport)
		_pictures.append(picture)
	if material:
		_say(&"wake_near", _pictures[0].viewport.get_texture())
		_say(&"wake_far", _pictures[1].viewport.get_texture())
	RenderingServer.frame_pre_draw.connect(_update_uniforms)


func _exit_tree() -> void:
	if RenderingServer.frame_pre_draw.is_connected(_update_uniforms):
		RenderingServer.frame_pre_draw.disconnect(_update_uniforms)
	if material:
		_say(&"wake_enabled", false)
		_say(&"wake_near", null)
		_say(&"wake_far", null)


## Starts a wake behind `source` (-Z forward), a ship `length` long with a waterline `beam` (m). `strength`: 0 no wake, 1 as it is, 2
## twice. Returns its id.
func add(source: Node3D, length: float, beam: float, strength := 1.0) -> int:
	var w := _Wake.new()
	var id := _next_id
	_next_id += 1
	_wakes[id] = w
	w.began = _clock()
	set_source(id, source, length, beam, strength)
	return id


## Another node or size for a wake (the ship's model changed); its track goes on.
func set_source(id: int, source: Node3D, length: float, beam: float, strength := 1.0) -> void:
	var w: _Wake = _wakes.get(id)
	if w == null:
		return
	w.source_id = source.get_instance_id()
	w.length = maxf(length, 1.0)
	w.beam = maxf(beam, 0.5)
	w.draft = w.beam * 0.3
	w.strength = strength
	for look in w.looks:
		_size_look(look, w)


## The ship is gone: its wake stays where it is and fades.
func release(id: int) -> void:
	var w: _Wake = _wakes.get(id)
	if w != null:
		_release(w)


func _say(parameter: StringName, value: Variant) -> void:
	if tell.is_valid():
		tell.call(parameter, value)
	elif material != null:
		material.set_shader_parameter(parameter, value)


func wake_count() -> int:
	return _wakes.size()


## Points recorded on a wake's track (for tests).
func point_count(id: int) -> int:
	var w: _Wake = _wakes.get(id)
	return w.recorded if w != null else 0


## Foam (x), slick (y) and wave height (z, m) at an ECEF point, read back from the GPU (slow: for tests and tools). -1, -1, 0 outside
## the pictures or before the first drawing.
func sample_at_ecef(ecef: PackedFloat64Array, sharp := true) -> Vector3:
	if not _shown:
		return Vector3(-1, -1, 0)
	for picture in _pictures if sharp else [_pictures[1]]:
		var d := Vector3(ecef[0] - picture.center[0], ecef[1] - picture.center[1], ecef[2] - picture.center[2])
		var px := Vector2(d.dot(picture.east), -d.dot(picture.north)) * (size / picture.extent) + Vector2(size, size) * 0.5
		if px.x < 0 or px.y < 0 or px.x >= size or px.y >= size:
			continue
		var c := picture.viewport.get_texture().get_image().get_pixelv(Vector2i(px))
		return Vector3(c.r, c.g, c.b)
	return Vector3(-1, -1, 0)


func _process(delta: float) -> void:
	if georeference == null or material == null:
		return
	if is_nan(shared_time):
		_now += delta
	else:
		if absf(shared_time - _now) > 5.0: # onto the shared clock: the tracks so far keep their age
			for id in _wakes:
				var track: _Wake = _wakes[id]
				track.began += shared_time - _now
		_now = shared_time
	var to_ecef := georeference.get_tx_ecef_to_engine().basis.inverse()
	var o := _origin()
	for id in _wakes.keys():
		var w: _Wake = _wakes[id]
		var source := instance_from_id(w.source_id) as Node3D if not w.released else null
		if source == null or not is_instance_valid(source) or not source.is_inside_tree():
			_release(w)
		else:
			_track(w, source, to_ecef, o)
		while not w.chunks.is_empty() and _now - w.began - w.chunks[0].newest > max_age:
			_free_chunk(w.chunks.pop_front())
		if w.released and w.chunks.is_empty():
			_wakes.erase(id)
	_draw(o)


func _clock() -> float:
	return _now if is_nan(shared_time) else shared_time


## Follows the ship: its position now (the head), and a new point where the track bends, the speed changes, or after a while.
func _track(w: _Wake, source: Node3D, to_ecef: Basis, o: PackedFloat64Array) -> void:
	var p := to_ecef * source.global_position
	var c := PackedFloat64Array([o[0] + p.x, o[1] + p.y, o[2] + p.z])
	var up := Vector3(c[0], c[1], c[2]).normalized() # good enough for a horizontal direction
	var f := to_ecef * -source.global_basis.z
	f = (f - up * f.dot(up)).normalized()
	var time := _now - w.began
	if not w.head.is_empty():
		var before: Dictionary = w.head
		var moved := Vector3(c[0] - before.pos[0], c[1] - before.pos[1], c[2] - before.pos[2]).length()
		var dt: float = time - before.time
		if moved > jump_speed * maxf(dt, 0.25):
			_split(w)
			return
		w.along += moved
		if dt > 0.0:
			w.speed = lerpf(w.speed, moved / dt, 1.0 - exp(-dt / 0.4)) if w.speed > 0.0 else moved / dt
	var strength := clampf(w.speed / full_speed, 0.0, 1.0) * w.strength
	var side := f.cross(up)
	w.head = {"pos": c, "side": side, "time": time, "along": w.along, "strength": strength, "speed": w.speed, "bend": 0.0}
	if w.points.is_empty():
		w.points.append(w.head)
		w.recorded += 1
		return
	var last: Dictionary = w.points[-1]
	var since: float = w.along - last.along
	var turned := acos(clampf(side.dot(last.side), -1.0, 1.0))
	w.head.bend = turned / maxf(since, 1.0)
	if since < 0.5: # it lies still: the last point waits with it
		if w.points.size() > 1 or w.recorded == 1:
			w.points[-1] = w.head
		return
	if since >= clampf(1.5 * w.beam, 6.0, 40.0) or turned > 0.03 or absf(w.speed - last.speed) > 0.05 * full_speed:
		w.points.append(w.head)
		w.recorded += 1


## Leaves a wake's track so far on the sea as a wake of its own (released) and starts the wake again.
func _split(w: _Wake) -> void:
	var gone := _Wake.new()
	for property in ["length", "beam", "draft", "strength", "began", "points", "head", "along", "recorded", "chunks", "open", "looks"]:
		gone.set(property, w.get(property))
	_wakes[_next_id] = gone
	_next_id += 1
	w.began = _now
	w.points = []
	w.head = {}
	w.along = 0.0
	w.speed = 0.0
	w.recorded = 0
	w.chunks = []
	w.open = null
	w.looks = []
	_release(gone)


func _release(w: _Wake) -> void:
	if w.released:
		return
	if w.points.size() > 1 or not w.head.is_empty():
		_build(w)
	w.released = true
	w.points = []


# -------------------------------------------------------------------------------------------------
# Drawing

func _draw(o: PackedFloat64Array) -> void:
	for id in _wakes:
		var w: _Wake = _wakes[id]
		if not w.released and w.recorded > 0:
			_build(w)
			while w.points.size() > CHUNK: # this stretch is done; the next one starts at its last point
				w.open = null
				w.points = [w.points[-1]] as Array[Dictionary]
				_build(w)
	var any := false
	for id in _wakes:
		any = any or not (_wakes[id] as _Wake).chunks.is_empty()
	if any != _shown:
		_shown = any
		_say(&"wake_enabled", any)
		for picture in _pictures:
			picture.viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if any else SubViewport.UPDATE_DISABLED
	if not any:
		return
	for i in _pictures.size():
		if _move_picture(_pictures[i], o):
			for id in _wakes:
				for chunk in (_wakes[id] as _Wake).chunks:
					_place_chunk(chunk, i)
	for id in _wakes:
		var w: _Wake = _wakes[id]
		for look in w.looks:
			look.set_shader_parameter(&"now", _now - w.began)
			look.set_shader_parameter(&"front", w.along)


## Keeps a picture around the camera, moving it in whole pixels. True: it moved.
func _move_picture(picture: _Picture, o: PackedFloat64Array) -> bool:
	if not picture.center.is_empty():
		var d := Vector3(o[0] - picture.center[0], o[1] - picture.center[1], o[2] - picture.center[2])
		if d.length() < picture.step:
			return false
		var px := picture.extent / size
		var up := picture.east.cross(picture.north)
		var off := picture.east * (roundf(d.dot(picture.east) / px) * px) + picture.north * (roundf(d.dot(picture.north) / px) * px) + up * d.dot(up)
		o = PackedFloat64Array([picture.center[0] + off.x, picture.center[1] + off.y, picture.center[2] + off.z])
	picture.center = o
	var frame := ShoreField._enu_at(o)
	picture.east = frame[0]
	picture.north = frame[1]
	return true


func _size_look(look: ShaderMaterial, w: _Wake) -> void:
	look.set_shader_parameter(&"ship_length", w.length)
	look.set_shader_parameter(&"ship_beam", w.beam)
	look.set_shader_parameter(&"ship_draft", w.draft)
	var wide := clampf(sqrt(w.beam / 20.0), 0.5, 1.3) # what a small boat churns up is gone sooner
	look.set_shader_parameter(&"foam_time", foam_time * wide)
	look.set_shader_parameter(&"slick_time", slick_time * wide)


## The mesh of the stretch that is being added to: two vertices, port and starboard, for every point.
func _build(w: _Wake) -> void:
	if w.looks.is_empty():
		for picture in _pictures:
			for waves in [false, true]:
				var look := ShaderMaterial.new()
				look.shader = SHADER
				look.set_shader_parameter(&"waves", waves)
				look.set_shader_parameter(&"pixel", picture.extent / size)
				_size_look(look, w)
				w.looks.append(look)
	var track: Array[Dictionary] = w.points.duplicate()
	if not w.head.is_empty() and not is_same(track[-1], w.head):
		track.append(w.head)
	if track.size() < 2:
		return
	if w.open == null:
		w.open = _Chunk.new()
		w.open.origin = track[0].pos
		var frame := ShoreField._enu_at(w.open.origin)
		w.open.east = frame[0]
		w.open.north = frame[1]
		w.open.mesh.custom_aabb = AABB(Vector3(-2e4, -2e4, -1.0), Vector3(4e4, 4e4, 2.0)) # its shader widens it
		for i in _pictures.size():
			for k in 2:
				var node := MeshInstance2D.new()
				node.mesh = w.open.mesh
				node.material = w.looks[i * 2 + k]
				_pictures[i].viewport.add_child(node)
				w.open.nodes.append(node)
			if not _pictures[i].center.is_empty():
				_place_chunk(w.open, i)
		w.chunks.append(w.open)
	var chunk := w.open
	var vertices := PackedVector2Array()
	var first := PackedFloat32Array()
	var second := PackedFloat32Array()
	var index := PackedInt32Array()
	for i in track.size():
		var point: Dictionary = track[i]
		var off := Vector3(point.pos[0] - chunk.origin[0], point.pos[1] - chunk.origin[1], point.pos[2] - chunk.origin[2])
		var place := Vector2(off.dot(chunk.east), -off.dot(chunk.north))
		var side := Vector2((point.side as Vector3).dot(chunk.east), -(point.side as Vector3).dot(chunk.north)).normalized()
		for which in [-1.0, 1.0]:
			vertices.append(place)
			first.append_array([side.x, side.y, which, point.time])
			second.append_array([point.along, point.strength, point.speed, point.bend])
		if i > 0:
			var n := i * 2
			index.append_array([n - 2, n - 1, n + 1, n - 2, n + 1, n])
	chunk.newest = track[-1].time
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_CUSTOM0] = first
	arrays[Mesh.ARRAY_CUSTOM1] = second
	arrays[Mesh.ARRAY_INDEX] = index
	chunk.mesh.clear_surfaces()
	chunk.mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {},
			(Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT) | (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT))


## Metres of a stretch onto the pixels of a picture (tangent planes a few km apart: affine to well under a pixel).
func _place_chunk(chunk: _Chunk, which: int) -> void:
	var picture := _pictures[which]
	var scale := size / picture.extent
	var off := Vector3(chunk.origin[0] - picture.center[0], chunk.origin[1] - picture.center[1], chunk.origin[2] - picture.center[2])
	var place := Transform2D(
			Vector2(chunk.east.dot(picture.east), -chunk.east.dot(picture.north)) * scale,
			-Vector2(chunk.north.dot(picture.east), -chunk.north.dot(picture.north)) * scale,
			Vector2(off.dot(picture.east), -off.dot(picture.north)) * scale + Vector2(size, size) * 0.5)
	for k in 2:
		chunk.nodes[which * 2 + k].transform = place


func _free_chunk(chunk: _Chunk) -> void:
	for node in chunk.nodes:
		node.queue_free()


func _origin() -> PackedFloat64Array:
	return PackedFloat64Array([georeference.get_ecef_x(), georeference.get_ecef_y(), georeference.get_ecef_z()])


## Before drawing, after every node has moved (floating origin): the pictures' places in engine space.
func _update_uniforms() -> void:
	if not _shown or georeference == null or material == null:
		return
	var basis := georeference.get_tx_ecef_to_engine().basis
	var o := _origin()
	for i in 2:
		var c := _pictures[i].center
		if c.is_empty():
			return
		var p := basis * Vector3(c[0] - o[0], c[1] - o[1], c[2] - o[2])
		_say([&"wake_near_at", &"wake_far_at"][i], Vector4(p.x, p.y, p.z, _pictures[i].extent))
