class_name Birds
extends Node3D
## The birds of the scene. They come from two places:
##   - the tileset lists where some live (asset.extras.digital_twin.birds of its tileset.json, see spain_tileset_generator): pigeons on the
##     squares, storks on the churches, swifts over the old towns, gulls over the harbours;
##   - random_birds: wherever the camera is, flocks that suit the surroundings: pigeons, sparrows, magpies and starlings on open ground, gulls
##     over water, swifts, clouds of starlings, and geese, cranes and gulls that cross the sky in a V.
##
## Where a bird is depends on the time alone (IrisTime.now()), and which random flocks there are on the place alone, so several computers
## show the same. Birds are not entities: nothing collides with them and hosts don't see them. They fly over what stands around
## (BirdSurvey) and come down only on open ground that is no street.
##
## The models are project/models/birds (tools/birds/make_birds.py), wings and legs move in bird_move.gdshaderinc. What the flocks do is in
## BirdFlocks, how a group is drawn in BirdGroup.

const DIR := "res://models/birds/"
const SHADER := preload("res://scripts/birds/bird.gdshader")
const MOVE := "res://scripts/birds/bird_move.gdshaderinc"
## A group within this distance (m) is placed in every frame, others in every EVERY-th; between two they go on as they went.
const NEAR := 150.0
const EVERY := 3
## Time for looking at the surroundings of new flocks (us per frame).
const SURVEY_USEC := 900
## Random flocks live in squares of the globe, this long (m); the flocks that cross the sky in larger ones.
const CELL := 320.0
const SKY_CELL := 2400.0
## They are there this far from the camera (m).
const CELLS_AWAY := 700.0

## The kinds. span: m; speed: m/s in the air; beat: of the wings per second, flap: how far they go (radians); glide: the share of the time
## without a beat, in bouts of so many seconds; wide, high: of its rounds (m); on the ground: walk m/s, step m, pause s at a place, apart m
## between two of them, stays and away: s on the ground and in the air.
const KINDS := {
	"pigeon": {"span": 0.66, "speed": 13.0, "beat": 5.6, "flap": 0.95, "glide": 0.22, "bout": 2.6, "wide": 32.0, "high": 9.0, "walk": 0.32, "step": 0.15, "pause": 5.0, "apart": 1.05,
		"stays": 75.0, "away": 30.0, "hops": false, "under": "cfd2d6", "dark": 0.22},
	"sparrow": {"span": 0.23, "speed": 9.0, "beat": 11.0, "flap": 0.95, "glide": 0.4, "bout": 0.55, "wide": 15.0, "high": 2.5, "walk": 0.9, "step": 0.16, "pause": 2.4, "apart": 0.6,
		"stays": 38.0, "away": 15.0, "hops": true, "under": "b8ada0", "dark": 0.0},
	"starling": {"span": 0.38, "speed": 14.0, "beat": 8.5, "flap": 0.85, "glide": 0.3, "bout": 0.9, "wide": 30.0, "high": 9.0, "walk": 0.55, "step": 0.13, "pause": 2.6, "apart": 0.8,
		"stays": 60.0, "away": 26.0, "hops": false, "under": "8d8278", "dark": 0.0, "specks": 0.75},
	"magpie": {"span": 0.57, "speed": 8.5, "beat": 4.6, "flap": 0.8, "glide": 0.3, "bout": 1.8, "wide": 20.0, "high": 4.0, "walk": 0.45, "step": 0.2, "pause": 6.0, "apart": 2.6,
		"stays": 55.0, "away": 18.0, "hops": false, "under": "4a4c55", "dark": 0.0},
	"gull": {"span": 1.36, "speed": 10.0, "beat": 2.7, "flap": 0.62, "glide": 0.6, "bout": 6.5, "wide": 26.0, "high": 9.0, "walk": 0.4, "step": 0.26, "pause": 11.0, "apart": 1.7,
		"stays": 95.0, "away": 45.0, "hops": false, "under": "eceeef", "dark": 0.0},
	"swift": {"span": 0.41, "speed": 17.0, "beat": 7.5, "flap": 0.7, "glide": 0.45, "bout": 1.7, "under": "2b2521", "dark": 0.0},
	"stork": {"span": 2.05, "speed": 10.5, "beat": 2.2, "flap": 0.5, "glide": 0.85, "bout": 14.0, "wide": 42.0, "high": 45.0, "under": "3a3a3c", "dark": 0.0},
	"goose": {"span": 1.6, "speed": 16.5, "beat": 3.4, "flap": 0.55, "glide": 0.0, "bout": 1.0, "under": "6d6b68", "dark": 0.0},
	"crane": {"span": 2.24, "speed": 14.5, "beat": 2.5, "flap": 0.5, "glide": 0.12, "bout": 9.0, "under": "4f5154", "dark": 0.0},
}

@export var tileset: Cesium3DTileset
@export var georeference: CesiumGeoreference
@export var atmosphere: Atmosphere
@export var clock: CelestialClock
@export var hat_hot_service: HatHotService
@export var enabled := true
## Birds wherever the camera is, not only where the tileset says that some live.
@export var random_birds := true
## How many birds there are: 1 as many as usual, 0 none, 3 three times as many random flocks.
@export_range(0.0, 3.0, 0.05) var amount := 1.0
## Flocks farther from the camera than this are not drawn (m); small birds are lost from sight before.
@export_range(100.0, 5000.0, 50.0, "suffix:m") var reach := 1800.0

## The lists have been read (or the tileset has none).
signal loaded
var is_loaded := false

var _groups: Array[BirdGroup] = []
var _cells := {} # id -> [BirdGroup]: the random ones
var _cell_surveys := {} # id -> [BirdGroup without birds, BirdSurvey, when to look again (ms)]
var _about := {}
var _models := {} # name -> [Mesh, Mesh, Mesh]
var _frame := 0
var _drawn := 0
var _empty: Array = [] # [id, latitude, longitude] of squares without their flocks yet, nearest first
var _height := 0.0 # of the camera
var _made_with := -1.0
var _can_look := false
var _files_read := -1


func _ready() -> void:
	process_priority = IrisOrder.ON_ENTITIES
	_load.call_deferred()


## Flocks known, those of them that are random, and birds drawn in the last frame.
func get_stats() -> Dictionary:
	var random := 0
	for id in _cells:
		random += _cells[id].size()
	return {"groups": _groups.size(), "random": random, "drawn": _drawn}


## Where the flocks are just now: [{species, ref, latitude, longitude, height, birds}].
func places() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for g in _groups:
		var at := g.frame * g.middle
		var lla := CesiumGeoreference.ecef_to_lla(g.ecef[0] + at.x, g.ecef[1] + at.y, g.ecef[2] + at.z)
		out.append({"species": g.species, "ref": g.ref, "latitude": lla[0], "longitude": lla[1], "height": lla[2], "birds": g.drawn})
	return out


func _load() -> void:
	if tileset != null and not tileset.url.strip_edges().is_empty():
		var root: Variant = await TilesetFiles.json(self, tileset.url)
		var twin: Dictionary = {}
		if root is Dictionary:
			twin = ((root.get("asset", {}) as Dictionary).get("extras", {}) as Dictionary).get("digital_twin", {})
		for file in twin.get("birds", []):
			var list: Variant = await TilesetFiles.json(self, tileset.url.get_base_dir().path_join(str(file)))
			if list is Dictionary:
				add_list(list)
	for kind: String in KINDS: # now, behind the loading screen, not when the first of them comes near
		if random_birds or _groups.any(func(g: BirdGroup) -> bool: return g.species == kind):
			model(kind + "_flying")
	is_loaded = true
	loaded.emit()


## Adds the birds of a list (the content of a birds.json).
func add_list(list: Dictionary) -> void:
	for b: Dictionary in list.get("birds", []):
		var middle: Array = b.middle
		var lat := float(middle[1])
		var lon := float(middle[0])
		var height := float(middle[2])
		var count := int(b.get("count", 1))
		var wide := float(b.get("radius", 50.0))
		var group: BirdGroup = null
		match str(b.species):
			"pigeon": group = BirdFlocks.Ground.new(self, "pigeon", str(b.ref), lat, lon, height, count)
			"gull": group = BirdFlocks.Soarers.new(self, "gull", str(b.ref), lat, lon, height, count, wide)
			"swift": group = BirdFlocks.Swifts.new(self, str(b.ref), lat, lon, height, count)
			"stork": group = BirdFlocks.Nest.new(self, str(b.ref), lat, lon, height, count)
			_: continue
		if &"outline" in group:
			var outline := PackedVector2Array()
			for p: Array in b.get("outline", []):
				var q := group.local([p[0], p[1], height])
				outline.append(Vector2(q.x, q.z))
			group.set(&"outline", outline if outline.size() > 2 else PackedVector2Array([Vector2(-5, -5), Vector2(5, -5), Vector2(5, 5), Vector2(-5, 5)]))
		_groups.append(group)


func _process(_delta: float) -> void:
	_frame += 1
	_drawn = 0
	if georeference == null:
		return
	var camera := get_viewport().get_camera_3d()
	if enabled and camera != null and is_loaded and _may_look():
		_random_flocks(camera)
	if _groups.is_empty():
		return
	var to_engine := georeference.get_tx_ecef_to_engine().basis
	var origin := PackedFloat64Array([georeference.get_ecef_x(), georeference.get_ecef_y(), georeference.get_ecef_z()])
	var time := IrisTime.now()
	var sun := atmosphere.celestial_lights.sun_azimuth_elevation.y if atmosphere != null and atmosphere.celestial_lights != null else 45.0
	var month := int(Time.get_datetime_dict_from_unix_time(int(clock.unix_time)).month) if clock != null else 6
	var until := Time.get_ticks_usec() + SURVEY_USEC
	for i in _groups.size():
		var g := _groups[i]
		var home := to_engine * Vector3(g.ecef[0] - origin[0], g.ecef[1] - origin[1], g.ecef[2] - origin[2])
		g.node.transform = Transform3D(to_engine * g.frame, home)
		var seen := enabled and camera != null and amount > 0.0
		var away := 0.0
		if seen:
			g.eye = g.node.transform.affine_inverse() * camera.global_position
			away = maxf(home.distance_to(camera.global_position) - g.radius, 0.0)
			seen = away < reach
			if seen:
				_prepare(g, until)
				seen = away < g.reach()
		if seen != g.node.visible:
			g.node.visible = seen
		if not seen:
			continue
		if away < NEAR or not g.placed or (_frame + i) % EVERY == 0:
			g.zoom = tan(deg_to_rad(camera.fov * 0.5)) / tan(deg_to_rad(30.0)) if camera.projection == Camera3D.PROJECTION_PERSPECTIVE else 1.0
			g.begin()
			g.place(time, sun, month)
			g.end()
			g.placed = true
			g.placed_at = time
		elif g.drift != Vector3.ZERO:
			g.node.position += g.node.basis * g.drift * (time - g.placed_at)
		_drawn += g.drawn


## A question about the terrain waits for the disk while the files of the query layer are still being read ahead: no surveys until that is done.
func _may_look() -> bool:
	if _can_look or tileset == null or hat_hot_service == null:
		_can_look = true
		return true
	if _frame % 60 != 0:
		return false
	var layer := hat_hot_service.query_layer(tileset)
	if layer == null:
		_can_look = true
		return true
	var read: int = layer.get_stats().loaded
	_can_look = read == _files_read
	_files_read = read
	return _can_look


## Lets the group look at its surroundings, while there is time left in this frame.
func _prepare(g: BirdGroup, until: int) -> void:
	if not _can_look or Time.get_ticks_usec() > until:
		return
	if &"survey" in g:
		var survey: BirdSurvey = g.get(&"survey")
		if not survey.done and not survey.work(until):
			return
		if survey.found == 0 and hat_hot_service != null and (_frame % 120) == 0: # the terrain was not there yet
			survey.again()
	g.prepare()


# --- Random flocks -----------------------------------------------------------------------------------------------------

## Keeps the squares around the camera filled.
func _random_flocks(camera: Camera3D) -> void:
	if not random_birds or amount <= 0.0 or hat_hot_service == null:
		if not _cells.is_empty() or not _cell_surveys.is_empty():
			_clear_random()
		return
	if _made_with != amount:
		_clear_random()
		_made_with = amount
	if not _empty.is_empty():
		var next: Array = _empty[0]
		if _fill(next[0], next[1], next[2], _height):
			_empty.pop_front()
	if _frame % 20 != 0:
		return
	var e := georeference.get_tx_ecef_to_engine().affine_inverse().basis * camera.global_position
	var lla := CesiumGeoreference.ecef_to_lla(georeference.get_ecef_x() + e.x, georeference.get_ecef_y() + e.y, georeference.get_ecef_z() + e.z)
	_height = lla[2]
	_empty.clear()
	if _height > 6000.0:
		return
	var wanted := {}
	for big: bool in [false, true]:
		var size := SKY_CELL if big else CELL
		var rows := int(ceilf((SKY_CELL * 0.6 if big else CELLS_AWAY) / size))
		var row := int(floorf(lla[0] * 111320.0 / size))
		for j in range(-rows, rows + 1):
			var lat := (row + j + 0.5) * size / 111320.0
			var around := maxf(111320.0 * cos(deg_to_rad(lat)), 1000.0)
			var column := int(floorf(lla[1] * around / size))
			for i in range(-rows, rows + 1):
				var id := Vector3i(column + i, row + j, int(big))
				wanted[id] = true
				if not _cells.has(id):
					_empty.append([id, lat, (column + i + 0.5) * size / around, (i * i + j * j) * size])
	_empty.sort_custom(func(a: Array, b: Array) -> bool: return a[3] < b[3])
	for id: Vector3i in _cells.keys():
		if not wanted.has(id):
			_forget(id)
	for id: Vector3i in _cell_surveys.keys():
		if not wanted.has(id):
			_cell_surveys[id][0].free_nodes()
			_cell_surveys.erase(id)


## Finds out what a square is like, then gives it its flocks. True when the next square can have its turn.
func _fill(id: Vector3i, lat: float, lon: float, near: float) -> bool:
	if not _cell_surveys.has(id):
		var here := hat_hot_service.query_quietly(lat, lon, near)
		for k in 24 if id.z == 1 and not here.valid else 0: # a small tileset, or its edge: a flock crosses it all the same
			var at := Vector2((k % 5 - 2) * 0.2, (k / 5 - 2) * 0.2) * SKY_CELL / 111320.0
			here = hat_hot_service.query_quietly(lat + at.y, lon + at.x / cos(deg_to_rad(lat)), near)
			if here.valid:
				break
		var probe := BirdGroup.new(self, "none", "survey_%d_%d_%d" % [id.x, id.y, id.z], lat, lon, float(here.hot) if here.valid else 0.0)
		_cell_surveys[id] = [probe, BirdSurvey.new(probe, 7, CELL / 6.0) if here.valid else null, Time.get_ticks_msec() + 4000, here.hot]
		return false
	var known: Array = _cell_surveys[id]
	var survey: BirdSurvey = known[1]
	if survey == null: # no terrain there, or not yet
		if Time.get_ticks_msec() > known[2]:
			known[0].free_nodes()
			_cell_surveys.erase(id)
		return true
	if not survey.work(Time.get_ticks_usec() + SURVEY_USEC):
		return false
	var flocks: Array[BirdGroup] = []
	var height := float(known[3])
	if id.z == 1:
		if chance(id.x * 31 + 7, id.y) < 0.75 * amount:
			flocks.append(BirdFlocks.Passage.new(self, "sky_%d_%d" % [id.x, id.y], lat, lon, height + maxf(survey.highest(), 0.0), SKY_CELL * 0.5))
	else:
		flocks = _living_in(id, lat, lon, height, survey)
	_cells[id] = flocks
	_groups.append_array(flocks)
	known[0].free_nodes()
	_cell_surveys.erase(id)
	return true


## The flocks of a square, by what is there: town, fields or water.
func _living_in(id: Vector3i, lat: float, lon: float, height: float, survey: BirdSurvey) -> Array[BirdGroup]:
	var out: Array[BirdGroup] = []
	var town := smoothstep(0.12, 0.45, survey.built)
	var wet := survey.water
	var name_ := "%d_%d" % [id.x, id.y]
	var dice := func(k: int) -> float: return chance(id.x * 1009 + id.y, k)
	var where := func(k: int) -> Array: # somewhere in the square: latitude, longitude
		return [lat + (dice.call(k) - 0.5) * 0.6 * CELL / 111320.0, lon + (dice.call(k + 1) - 0.5) * 0.6 * CELL / (111320.0 * cos(deg_to_rad(lat)))]
	var dry := 1.0 - smoothstep(0.4, 0.8, wet)
	# kind, how likely in the country and in town, fewest and most of them
	for each: Array in [["pigeon", 0.10, 0.95, 10, 34], ["pigeon", 0.0, 0.55, 6, 20], ["sparrow", 0.45, 0.80, 7, 18], ["sparrow", 0.1, 0.45, 5, 12], ["starling", 0.35, 0.15, 12, 36], ["magpie", 0.40, 0.45, 2, 5]]:
		var k := 10 + out.size() * 10 + hash(each[0]) % 1000 + int(each[4])
		if dice.call(k) < lerpf(each[1], each[2], town) * dry * amount:
			var p: Array = where.call(k + 1)
			out.append(BirdFlocks.Ground.new(self, each[0], "%s_%s_%d" % [name_, each[0], each[4]], p[0], p[1], height, int(lerpf(each[3], each[4], dice.call(k + 3)))))
	if wet > 0.04 and dice.call(1) < 0.9 * amount:
		out.append(BirdFlocks.Soarers.new(self, "gull", name_ + "_gulls", lat, lon, height, 5 + int(9 * dice.call(2)), 110.0))
	if town > 0.3 and dice.call(3) < 0.45 * amount:
		out.append(BirdFlocks.Swifts.new(self, name_ + "_swifts", lat, lon, height, 10 + int(16 * dice.call(4))))
	if town < 0.3 and dice.call(5) < 0.10 * amount:
		out.append(BirdFlocks.Soarers.new(self, "stork", name_ + "_storks", lat, lon, height, 2 + int(5 * dice.call(6)), 80.0))
	if dice.call(7) < 0.10 * amount and dry > 0.5:
		out.append(BirdFlocks.Swarm.new(self, name_ + "_swarm", lat, lon, height, 170 + int(130 * dice.call(8))))
	return out


func _forget(id: Vector3i) -> void:
	for g: BirdGroup in _cells[id]:
		_groups.erase(g)
		g.free_nodes()
	_cells.erase(id)


func _clear_random() -> void:
	for id: Vector3i in _cells.keys():
		_forget(id)
	for id: Vector3i in _cell_surveys.keys():
		_cell_surveys[id][0].free_nodes()
	_cell_surveys.clear()
	_empty.clear()


# --- Models ------------------------------------------------------------------------------------------------------------

## The three levels of detail of a model, with the material of its kind.
func model(kind: String) -> Array:
	if _models.has(kind):
		return _models[kind]
	if _about.is_empty():
		_about = JSON.parse_string(FileAccess.get_file_as_string(DIR + "birds.json"))
	var scene: Node = (load(DIR + kind + ".glb") as PackedScene).instantiate()
	var meshes := []
	for level in BirdGroup.LEVELS:
		var node := scene.find_child("lod%d*" % level, true, false) as MeshInstance3D
		meshes.append(node.mesh if node != null else meshes.back())
	scene.free()
	var material := _material(kind)
	for mesh: Mesh in meshes:
		mesh.surface_set_material(0, material)
	_models[kind] = meshes
	return meshes


func _material(kind: String) -> ShaderMaterial:
	var look: Dictionary = KINDS.get(kind.trim_suffix("_flying"), {})
	var joints: Dictionary = _about[kind].joints
	var at := func(name_: String, other := Vector3.ZERO) -> Vector3: return Vector3(joints[name_][0], joints[name_][1], joints[name_][2]) if joints.has(name_) else other
	var m := ShaderMaterial.new()
	m.shader = SHADER
	m.set_shader_parameter(&"hip", PackedVector3Array([at.call("leg_left"), at.call("leg_right")]))
	m.set_shader_parameter(&"knee", PackedVector3Array([at.call("knee_left"), at.call("knee_right")]))
	m.set_shader_parameter(&"neck", at.call("neck"))
	m.set_shader_parameter(&"head", at.call("head", Vector3.FORWARD))
	m.set_shader_parameter(&"peck", _vector(_about[kind].get("peck", [0.0, 0.0, 1.0])))
	m.set_shader_parameter(&"shoulder", at.call("wing_right"))
	m.set_shader_parameter(&"wrist", at.call("wrist"))
	m.set_shader_parameter(&"span", float(_about[kind].size[0]) * 0.5 - (at.call("wing_right") as Vector3).x if joints.has("wrist") else 0.0)
	var under := Color(str(look.get("under", "808080"))).srgb_to_linear()
	m.set_shader_parameter(&"under", Vector3(under.r, under.g, under.b))
	m.set_shader_parameter(&"dark_share", look.get("dark", 0.0))
	m.set_shader_parameter(&"specks", Vector4(0.45, 0.33, 0.2, look.get("specks", 0.0)))
	if kind != "nest": # feathers keep the warmth in, like clothes do; the twins of the infrared camera move alike (IRScene)
		m.set_meta(&"surface_material", "clothing")
	m.set_meta(&"ir_move", MOVE)
	return m


static func _vector(v: Array) -> Vector3:
	return Vector3(float(v[0]), float(v[1]), float(v[2]))


## A number 0..1 that belongs to these two.
static func chance(a: int, b: int) -> float:
	return float(hash(Vector2i(a, b)) & 0xffffff) / 16777216.0


## A place inside an outline that belongs to these numbers.
static func spot(outline: PackedVector2Array, i: int, k: int) -> Vector2:
	var low := outline[0]
	var high := outline[0]
	for p in outline:
		low = low.min(p)
		high = high.max(p)
	for attempt in 12:
		var p := low + (high - low) * Vector2(chance(i * 31 + attempt, k), chance(i * 31 + attempt, k + 9999))
		if Geometry2D.is_point_in_polygon(p, outline):
			return p
	return (low + high) * 0.5
