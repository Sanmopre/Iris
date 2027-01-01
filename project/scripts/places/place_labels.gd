class_name PlaceLabels
extends Control
## The names of streets, squares, buildings and parts of the town, written over the picture of one camera (IrisPlaceNames.show_labels).
## Which ones is chosen a few times a second: large and near things first, none over another, none behind a building. They follow the
## camera in every frame.

const CHOOSE_EVERY := 0.3 # seconds
const FADE := 0.25        # seconds
const MOST := 60
## Heights asked, sight lines looked along and files read at each choice.
const HEIGHTS := 40
const SIGHTS := 50
## Streets and places are not written farther away than this (m).
const REACH := 3500.0
## Height of the camera above the ground (m) from which, and up to which, parts of the town are written.
const AREA_HEIGHTS := {"neighbourhood": Vector2(250.0, 4500.0), "district": Vector2(1100.0, 14000.0), "town": Vector2(4000.0, 100000.0)}
const FONT_SIZES := {"street": 14, "neighbourhood": 19, "district": 24, "town": 30, "landmark": 17}
const PLACE_SIZE := 15
## Metres above the ground (or the roof) where a name hangs.
const LIFT := 2.5

var _names: IrisPlaceNames
var _camera: Camera3D
var _areas: Array = []
var _shown := {} # PlaceDirectory.Anchor -> [alpha, still wanted]
var _ecef := {} # Anchor -> PackedFloat64Array
var _wait := 0.0
var _last := 0


func setup(names: IrisPlaceNames, camera: Camera3D) -> void:
	_names = names
	_camera = camera
	name = "PlaceLabels"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_areas = names.directory.area_anchors()


## Called once a frame, when the camera stands.
func update() -> void:
	var now := Time.get_ticks_usec()
	var delta := minf((now - _last) * 1e-6, 1.0) if _last > 0 else 0.0
	_last = now
	_wait -= delta
	if _wait <= 0.0:
		_wait = CHOOSE_EVERY
		_choose()
	for a: PlaceDirectory.Anchor in _shown.keys():
		var s: Array = _shown[a]
		s[0] = move_toward(s[0], 1.0 if s[1] else 0.0, delta / FADE)
		if s[0] <= 0.0 and not s[1]:
			_shown.erase(a)
	queue_redraw()


## The names written now, for tests and the debug panel.
func texts() -> PackedStringArray:
	var out := PackedStringArray()
	for a in _shown:
		if _shown[a][1]:
			out.append(a.text)
	return out


func _choose() -> void:
	var eye_ecef := _names.hat_hot_service._engine_to_ecef(_camera.global_position)
	var eye := CesiumGeoreference.ecef_to_lla(eye_ecef[0], eye_ecef[1], eye_ecef[2])
	var ground: HatHotResult = _names.hat_hot_service.query_quietly(eye[0], eye[1], eye[2])
	var height := float(ground.hat) if ground.valid and ground.hat != null else eye[2]
	var here: Array = _near(eye)
	for a in _areas:
		var from_to: Vector2 = AREA_HEIGHTS[a.kind]
		if height >= from_to.x and height <= from_to.y:
			here.append(a)
	var heights := HEIGHTS
	var found := [] # [score, anchor]
	for a: PlaceDirectory.Anchor in here:
		var apart := _metres(eye, a)
		if apart > _reach_of(a, height):
			continue
		if is_nan(a.height):
			if heights <= 0:
				continue
			heights -= 1
			var r: HatHotResult = _names.hat_hot_service.query_quietly(a.latitude, a.longitude, 9000.0)
			if not r.valid or r.hot == null:
				continue # its terrain is not there yet
			a.height = float(r.hot)
		if _rect_of(a).size != Vector2.ZERO:
			# what was shown stays rather than being replaced by a neighbour that is as good
			found.append([_rank(a) - apart / maxf(_reach_of(a, height), 1.0) + (0.25 if _shown.has(a) and _shown[a][1] else 0.0), a])
	found.sort_custom(func(x, y): return x[0] > y[0])
	for a in _shown:
		_shown[a][1] = false
	var taken: Array[Rect2] = []
	var said := {} # text -> [Vector2]: the same street is not written twice beside itself
	var sights := SIGHTS
	for f in found:
		if taken.size() >= MOST or sights <= 0:
			break
		var a: PlaceDirectory.Anchor = f[1]
		var rect := _rect_of(a)
		if taken.any(func(other: Rect2) -> bool: return other.intersects(rect)):
			continue
		if said.get(a.text, []).any(func(p: Vector2) -> bool: return p.distance_to(rect.get_center()) < 420.0):
			continue
		if not a.kind in AREA_HEIGHTS:
			sights -= 1
			if _hidden(a):
				continue
		taken.append(rect.grow(5.0))
		said.get_or_add(a.text, []).append(rect.get_center())
		if _shown.has(a):
			_shown[a][1] = true
		else:
			_shown[a] = [0.0, true]


## The names of the cells around; reads one more file when one is missing.
func _near(eye: PackedFloat64Array) -> Array:
	var out := []
	var d := _names.directory
	var dx := REACH / (PlaceDirectory.METRES * cos(deg_to_rad(eye[0])))
	var dy := REACH / PlaceDirectory.METRES
	var low := d.cell_of(eye[0] - dy, eye[1] - dx)
	var high := d.cell_of(eye[0] + dy, eye[1] + dx)
	var middle := d.cell_of(eye[0], eye[1])
	var missing: Array[Vector2i] = []
	for x in range(low.x, high.x + 1):
		for y in range(low.y, high.y + 1):
			var cell := Vector2i(x, y)
			if d.wants(cell):
				missing.append(cell)
			else:
				out.append_array(d.anchors_of(cell))
	missing.sort_custom(func(a, b): return (a - middle).length_squared() < (b - middle).length_squared())
	if not missing.is_empty() and not _names._reading.has(missing[0]):
		_names.read(missing[0])
	return out


static func _metres(eye: PackedFloat64Array, a: PlaceDirectory.Anchor) -> float:
	return Vector2((a.longitude - eye[1]) * cos(deg_to_rad(eye[0])), a.latitude - eye[0]).length() * PlaceDirectory.METRES


## How far away a name is still written (m).
static func _reach_of(a: PlaceDirectory.Anchor, height: float) -> float:
	if a.kind in AREA_HEIGHTS:
		return 200000.0
	if a.kind == "street":
		return minf(clampf(a.size * 3.0, 150.0, 1500.0) + height * 0.5, REACH) if height < 1500.0 else 0.0
	return minf(clampf(a.size * 14.0, 200.0, 3000.0) + height * 0.3, REACH) if height < 4000.0 else 0.0


static func _rank(a: PlaceDirectory.Anchor) -> float:
	match a.kind:
		"town": return 9.0
		"district": return 7.0
		"neighbourhood": return 6.0
		"landmark": return 5.0
		"street": return 2.0 + minf(a.size / 600.0, 1.5)
	return 2.6 + minf(a.size / 150.0, 1.4)


func _place_of(a: PlaceDirectory.Anchor) -> Vector3:
	if not _ecef.has(a):
		_ecef[a] = CesiumGeoreference.lla_to_ecef(a.latitude, a.longitude, a.height + LIFT)
	return _names.hat_hot_service._ecef_to_engine(_ecef[a])


func _hidden(a: PlaceDirectory.Anchor) -> bool:
	var from := _camera.global_position
	var to := _place_of(a)
	return not _names.hat_hot_service.raycast_terrain(from, to).is_empty()


func _font_size(a: PlaceDirectory.Anchor) -> int:
	return roundi(int(FONT_SIZES.get(a.kind, PLACE_SIZE)) * _names.label_scale)


func _text_of(a: PlaceDirectory.Anchor) -> String:
	return a.text.to_upper() if a.kind in AREA_HEIGHTS else a.text


## Where a point of the world is in this picture.
func _on_picture(p: Vector3) -> Vector2:
	var seen := _camera.get_viewport().get_visible_rect().size
	var at := _camera.unproject_position(p) / seen
	var picture := get_parent() as TextureRect
	if picture != null and picture.flip_h:
		at.x = 1.0 - at.x
	if picture != null and picture.flip_v:
		at.y = 1.0 - at.y
	return at * size


## The turn of a name: along its street when one looks down at it, else level.
func _turn_of(a: PlaceDirectory.Anchor, at: Vector2) -> float:
	if is_nan(a.bearing) or -_camera.global_basis.z.dot(_up()) > -0.42:
		return 0.0
	var ahead := CesiumGeoreference.lla_to_ecef(a.latitude + cos(deg_to_rad(a.bearing)) * 1e-4, a.longitude + sin(deg_to_rad(a.bearing)) * 1e-4 / cos(deg_to_rad(a.latitude)), a.height + LIFT)
	var p := _names.hat_hot_service._ecef_to_engine(ahead)
	if _camera.is_position_behind(p):
		return 0.0
	var turn := (_on_picture(p) - at).angle()
	return turn - PI if turn > PI / 2.0 else turn + PI if turn < -PI / 2.0 else turn


func _up() -> Vector3:
	var e := _names.hat_hot_service._engine_to_ecef(_camera.global_position)
	var lla := CesiumGeoreference.ecef_to_lla(e[0], e[1], e[2])
	return (_names.hat_hot_service._ecef_to_engine(CesiumGeoreference.lla_to_ecef(lla[0], lla[1], lla[2] + 100.0)) - _camera.global_position).normalized()


## The room a name takes; without size when it is not in the picture.
func _rect_of(a: PlaceDirectory.Anchor) -> Rect2:
	var p := _place_of(a)
	if _camera.is_position_behind(p):
		return Rect2()
	var at := _on_picture(p)
	if not Rect2(Vector2.ZERO, size).grow(-4.0).has_point(at):
		return Rect2()
	var box := get_theme_default_font().get_string_size(_text_of(a), HORIZONTAL_ALIGNMENT_LEFT, -1, _font_size(a))
	var turn := _turn_of(a, at)
	var around := Vector2(absf(cos(turn)) * box.x + absf(sin(turn)) * box.y, absf(sin(turn)) * box.x + absf(cos(turn)) * box.y)
	return Rect2(at - around * 0.5, around)


func _draw() -> void:
	var font := get_theme_default_font()
	for a: PlaceDirectory.Anchor in _shown:
		var p := _place_of(a)
		if _camera.is_position_behind(p):
			continue
		var at := _on_picture(p)
		var text := _text_of(a)
		var px := _font_size(a)
		var alpha: float = _shown[a][0]
		var color := TalosTokens.AMBER if a.kind == "landmark" else TalosTokens.CYAN if a.kind in AREA_HEIGHTS else TalosTokens.INK
		var box := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px)
		draw_set_transform(at, _turn_of(a, at))
		var start := Vector2(-box.x * 0.5, font.get_ascent(px) - box.y * 0.5)
		draw_string_outline(font, start, text, HORIZONTAL_ALIGNMENT_LEFT, -1, px, 6, Color(TalosTokens.BACK, 0.75 * alpha))
		draw_string(font, start, text, HORIZONTAL_ALIGNMENT_LEFT, -1, px, Color(color, alpha))
	draw_set_transform(Vector2.ZERO)
