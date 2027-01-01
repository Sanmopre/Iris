class_name IRScene
extends Node
## What IR cameras see: a thermal twin of every mesh of the scene, and the physics behind it.
##
## - Twins: each MeshInstance3D / MultiMeshInstance3D of the scene (3D Tiles, the ocean, models of entities...)
##   gets an internal child that shares its mesh, on TWIN_LAYER (above the editor's 20 layers: no other camera
##   draws it) with a thermal material per surface (IRTwinShader). The material says what the surface is made of:
##   the tileset's material id (meta "surface_material" kept by cesium_godot), the land-cover class map of terrain
##   (meta "landcover_class_texture"), water shaders, the signature of an entity (meta "ir_signature" on any
##   ancestor), else "generic". A twin follows its source everywhere (transform, visibility, the tile being
##   detached and freed): no work per frame. Created through a queue, a few milliseconds a frame, once an IR
##   camera is first enabled; the scene's new meshes from then on (node_added).
## - Physics: an IRThermalModel (on a worker thread) driven by an IREnvironment: the clock and the place from the
##   scene (CelestialClock, CesiumGeoreference), the weather from the Atmosphere (wind, rain) and the
##   VolumetricClouds (coverage, base); every value can be fixed by the host instead (`env`, `weather_from_scene`).
## - Global shader uniforms (IRTwinShader.GLOBALS): the model's table, the sun, the air, the sky in each band.
## The sun light gets TWIN_LAYER in its `layers` (lights are culled by the cameras' cull masks too) while the
## scene is active.

signal model_updated

## Render layer of the twins (bit 24). The three bits above it are in the cull mask of IR cameras only, and drawn by
## nothing: the camera's slot in the table of bands (camera_layers()).
const TWIN_LAYER := 1 << 24
const BAND_SHIFT := 25
const MAX_BANDS := 8
## The layers of the meshes that get twins (the 18 first: not Iris' particles, heat markers and labels).
@export var source_layers := (1 << 17) - 1
@export var sun_light: DirectionalLight3D
@export var clock: Node
@export var georeference: Node
@export var atmosphere: Node
@export var clouds: Node
@export var tileset: Node
## Weather from the scene's nodes (else only from `env`, set by the host).
@export var weather_from_scene := true
## Milliseconds of twin creation per frame.
@export var twin_budget_ms := 3.0
## Seconds (real) between runs of the thermal model.
@export var model_interval_s := 2.0
@export var verbose := true

const TWINS := &"iris_ir_twins"
## Instance values that a twin takes over from its mesh: what lies on an entity, the mesh of the near sea.
const OF_THE_MESH: Array[StringName] = [&"lying", &"wave_mesh"]

var env := IREnvironment.new()
var materials := IRMaterials.new()
var model: IRThermalModel
## The bands of the cameras in use, by slot (null: free).
var bands: Array[IRBand] = []

var _active := 0
var _band_users := {} # instance id of an IR camera -> {band, slot}
var _band_image: Image
var _band_texture: ImageTexture
## Instance ids of meshes waiting for their twin (ids, not references: tiles are freed while they wait, when
## the view moves or zooms, and a freed reference cannot even be read into a typed variable).
var _queue := PackedInt64Array()
var _retries := {} # instance id -> tries
var _twins := 0
var _table: ImageTexture
var _classes: ImageTexture
var _model_wait := 0.0
var _sun_saved_layers := -1
var _catalogue_from := ""
var _status := {}
var _ground_at := [] # latitude, longitude, height: the ground last seen under the camera


static func find(tree: SceneTree) -> IRScene:
	return tree.get_first_node_in_group(&"iris_ir_scene") as IRScene if tree != null else null


## The scene's IRScene, created under the root when there is none.
static func ensure(tree: SceneTree) -> IRScene:
	var s := find(tree)
	if s == null:
		s = IRScene.new()
		s.name = "IRScene"
		tree.root.add_child.call_deferred(s)
		s.add_to_group(&"iris_ir_scene")
	return s


func _enter_tree() -> void:
	add_to_group(&"iris_ir_scene")
	IRTwinShader.register_globals()


func _ready() -> void:
	_find_scene_nodes()
	_load_catalogue()
	model = IRThermalModel.new(materials)
	model.updated.connect(_on_model_updated)
	_build_static_textures()
	_update_environment()
	_update_globals()
	model.request(env, env.utc_unix)
	if _active > 0:
		_activate()


func _exit_tree() -> void:
	_restore_sun()
	if model != null:
		model.finish()


# --- Activation (by IR cameras) ---------------------------------------------------------------------------

func is_active() -> bool:
	return _active > 0


## An IR camera starts: twins are made (the first time) and the sun lights them.
func acquire() -> void:
	_active += 1
	if _active == 1 and is_node_ready():
		_activate()


func _activate() -> void:
	if not get_tree().node_added.is_connected(_on_node_added):
		get_tree().node_added.connect(_on_node_added)
		_show_twins(true)
		_scan(get_tree().root)
	_model_wait = 0.0
	_apply_sun_layer()


## An IR camera stops. After the last one nothing of the scene is followed any more; the twins made stay, hidden, for the
## next time, and go with their meshes.
func release() -> void:
	_active = maxi(_active - 1, 0)
	if _active == 0 and is_node_ready() and is_inside_tree(): # (outside of the tree Iris is quitting)
		_restore_sun()
		if is_inside_tree() and get_tree().node_added.is_connected(_on_node_added):
			get_tree().node_added.disconnect(_on_node_added)
		_queue.clear()
		_retries.clear()
		_show_twins(false)


func _show_twins(on: bool) -> void:
	for twin in get_tree().get_nodes_in_group(TWINS):
		(twin as GeometryInstance3D).visible = on


func get_status() -> Dictionary:
	var s := _status.duplicate()
	s.twins_made = _twins
	s.queued = _queue.size()
	s.model_ms = model.last_run_ms if model else 0.0
	s.model_time = env.utc_unix
	s.air_c = env.air_k(env.utc_unix) - 273.15
	return s


# --- Scene ------------------------------------------------------------------------------------------------

func _find_scene_nodes() -> void:
	var root := get_tree().root
	if sun_light == null:
		var sun := root.find_child("Sun", true, false)
		if sun is DirectionalLight3D:
			sun_light = sun
		else:
			var found := root.find_children("*", "DirectionalLight3D", true, false)
			sun_light = found[0] if not found.is_empty() else null
	if clock == null:
		clock = _find_class(root, "CelestialClock")
	if georeference == null:
		var g := root.find_children("*", "CesiumGeoreference", true, false)
		georeference = g[0] if not g.is_empty() else null
	if atmosphere == null:
		atmosphere = _find_class(root, "Atmosphere")
	if clouds == null:
		clouds = _find_class(root, "VolumetricClouds")
	if tileset == null:
		var t := root.find_children("*", "Cesium3DTileset", true, false)
		tileset = t[0] if not t.is_empty() else null


static func _find_class(root: Node, global_class: String) -> Node:
	for n in root.find_children("*", "Node", true, false):
		var s: Script = n.get_script()
		if s != null and s.get_global_name() == global_class:
			return n
	return null


## The tileset's materials.json and landcover_classes.json, next to its tileset.json (else the built-in tables).
func _load_catalogue() -> void:
	if tileset == null or not "url" in tileset:
		return
	var url := str(tileset.get("url"))
	if url.begins_with("http") or url == "":
		return
	var dir := url.get_base_dir()
	if dir == _catalogue_from:
		return
	_catalogue_from = dir
	var m := materials.load_catalogue(dir.path_join("materials.json"))
	var c := materials.load_classes(dir.path_join("landcover_classes.json"))
	if verbose:
		print("IRScene: materials %s, land-cover classes %s (%s)" % ["from the tileset" if m else "built in",
				"from the tileset" if c else "built in", dir])


func _apply_sun_layer() -> void:
	if sun_light != null and is_instance_valid(sun_light) and _sun_saved_layers < 0:
		_sun_saved_layers = sun_light.layers
		sun_light.layers |= TWIN_LAYER


func _restore_sun() -> void:
	if sun_light != null and is_instance_valid(sun_light) and _sun_saved_layers >= 0:
		sun_light.layers = _sun_saved_layers
	_sun_saved_layers = -1


# --- Twins ------------------------------------------------------------------------------------------------

func _scan(node: Node) -> void:
	for n in node.find_children("*", "GeometryInstance3D", true, false):
		_on_node_added(n)


func _on_node_added(node: Node) -> void:
	if (node is MeshInstance3D or node is MultiMeshInstance3D) and not node.has_meta(&"ir_twin"):
		_queue.append(node.get_instance_id())


## Twins of `root` and everything under it made again (an entity's signature changed, a model was replaced).
func refresh(root: Node) -> void:
	if not is_active(): # (made anew too: what is there now may be of another material)
		for n in [root] + root.find_children("*", "GeometryInstance3D", true, false):
			for c in n.get_children(true):
				if c.has_meta(&"ir_twin"):
					c.free()
		return
	for n in [root] + root.find_children("*", "GeometryInstance3D", true, false):
		if n is GeometryInstance3D:
			for c in n.get_children(true):
				if c.has_meta(&"ir_twin"):
					c.free()
			_on_node_added(n)


func _process(delta: float) -> void:
	if _active == 0:
		return
	if not _queue.is_empty():
		_drain_queue()
	_model_wait -= delta
	if _model_wait <= 0.0:
		_model_wait = model_interval_s
		_update_environment()
		model.request(env, env.utc_unix)
	_update_globals()


func _drain_queue() -> void:
	var start := Time.get_ticks_usec()
	var retry := PackedInt64Array()
	while not _queue.is_empty() and Time.get_ticks_usec() - start < twin_budget_ms * 1000.0:
		var id := _queue[_queue.size() - 1]
		_queue.resize(_queue.size() - 1)
		var node := instance_from_id(id) as GeometryInstance3D # null once freed
		if node == null or not node.is_inside_tree():
			_retries.erase(id) # a detached tile comes back through node_added
			continue
		if _make_twin(node) == 0:
			var tries := int(_retries.get(id, 0)) + 1
			if tries < 8:
				_retries[id] = tries
				retry.append(id)
			else:
				_retries.erase(id)
		else:
			_retries.erase(id)
	_queue.append_array(retry)


## 1: made (or not wanted), 0: try again later (no mesh yet).
func _make_twin(src: GeometryInstance3D) -> int:
	if src.layers & source_layers == 0 or src.has_meta(&"ir_ignore") or src.has_meta(&"ir_twin"):
		return 1
	for c in src.get_children(true):
		if c.has_meta(&"ir_twin"):
			return 1
	var signature := _signature_of(src)
	if signature.get("ignore", false):
		return 1
	var twin: GeometryInstance3D
	if src is MeshInstance3D:
		var mi := src as MeshInstance3D
		if mi.mesh == null:
			return 0
		var t := MeshInstance3D.new()
		t.mesh = mi.mesh
		t.skin = mi.skin
		if not mi.skeleton.is_empty():
			var path := str(mi.skeleton)
			t.skeleton = NodePath(path if path.begins_with("/") else "../" + path) # the twin is a child
		for s in mi.mesh.get_surface_count():
			var m := mi.material_override
			if m == null:
				m = mi.get_surface_override_material(s)
			if m == null:
				m = mi.mesh.surface_get_material(s)
			t.set_surface_override_material(s, _twin_material(m, signature))
		twin = t
	else:
		var mm := (src as MultiMeshInstance3D).multimesh
		if mm == null or mm.mesh == null:
			return 0
		var t := MultiMeshInstance3D.new()
		var mesh := mm.mesh
		if src.material_override != null or mesh.get_surface_count() == 1:
			t.multimesh = mm # shared: the same instances
			var m := src.material_override if src.material_override != null else mesh.surface_get_material(0)
			t.material_override = _twin_material(m, signature)
		else:
			# Several surfaces with their own materials: a twin mesh, and a copy of the instances (static)
			var twin_mesh: Mesh = mesh.get_meta(&"ir_twin_mesh") if mesh.has_meta(&"ir_twin_mesh") else null
			if twin_mesh == null and mesh is ArrayMesh:
				var am := ArrayMesh.new()
				for s in mesh.get_surface_count():
					# (the format: what is in the custom arrays, where plants keep their foot)
					am.add_surface_from_arrays(mesh.surface_get_primitive_type(s), mesh.surface_get_arrays(s), [], {}, mesh.surface_get_format(s))
					am.surface_set_material(s, _twin_material(mesh.surface_get_material(s), signature))
				twin_mesh = am
				mesh.set_meta(&"ir_twin_mesh", am)
			if twin_mesh == null:
				return 1
			var copy := MultiMesh.new()
			copy.transform_format = mm.transform_format
			copy.use_colors = mm.use_colors
			copy.use_custom_data = mm.use_custom_data
			copy.instance_count = mm.instance_count
			copy.mesh = twin_mesh
			copy.buffer = mm.buffer
			copy.visible_instance_count = mm.visible_instance_count
			t.multimesh = copy
		twin = t
	twin.name = &"IRTwin"
	twin.add_to_group(TWINS)
	twin.set_meta(&"ir_twin", true)
	twin.layers = TWIN_LAYER
	twin.cast_shadow = src.cast_shadow
	twin.visibility_range_begin = src.visibility_range_begin
	twin.visibility_range_end = src.visibility_range_end
	twin.visibility_range_begin_margin = src.visibility_range_begin_margin
	twin.visibility_range_end_margin = src.visibility_range_end_margin
	twin.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
	twin.extra_cull_margin = src.extra_cull_margin
	twin.lod_bias = src.lod_bias
	twin.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	src.add_child(twin, false, Node.INTERNAL_MODE_BACK)
	for parameter in OF_THE_MESH:
		var value = src.get_instance_shader_parameter(parameter)
		if value != null:
			twin.set_instance_shader_parameter(parameter, value)
	if signature.has("temperature_offset"):
		twin.set_instance_shader_parameter(&"temperature_offset", float(signature.temperature_offset))
	_twins += 1
	return 1


## Adds `kelvin` to every twin under `root` (aerodynamic heating of a moving entity, a hull warmed by its engines).
func set_temperature_offset(root: Node, kelvin: float) -> void:
	if root.has_meta(&"ir_twin"):
		(root as GeometryInstance3D).set_instance_shader_parameter(&"temperature_offset", kelvin)
	for c in root.get_children(true):
		set_temperature_offset(c, kelvin)


## Snow, water and dust on an entity's mesh (EntityWeatherLooks), for its twin too; what comes later has it from the mesh.
static func set_lying(mesh: GeometryInstance3D, lying: Vector4) -> void:
	mesh.set_instance_shader_parameter(&"lying", lying)
	for c in mesh.get_children(true):
		if c.has_meta(&"ir_twin"):
			(c as GeometryInstance3D).set_instance_shader_parameter(&"lying", lying)


## The nearest "ir_signature" meta up the tree (an entity's: {material, temperature_offset, ignore, lying: the shader include
## that says what the weather left on it}).
func _signature_of(node: Node) -> Dictionary:
	var n := node
	for _i in 10:
		if n == null:
			break
		if n.has_meta(&"ir_signature"):
			return n.get_meta(&"ir_signature")
		n = n.get_parent()
	return {}


func _twin_material(src: Material, signature: Dictionary) -> Material:
	var key := StringName("ir_twin_%d" % absi(hash(str(signature.get("material", "")) + str(signature.get("lying", "")))))
	if src != null and src.has_meta(key):
		return src.get_meta(key)
	if src != null and src.has_meta(&"ir_seen"):
		return src # its own shader knows infrared cameras (shaders/ir_seen.gdshaderinc)
	var row := materials.row("generic")
	var class_map: Texture2D = null
	var cull := "cull_back"
	var scissor := false
	var threshold := 0.5
	if src != null and src.has_meta(&"landcover_class_texture"):
		class_map = src.get_meta(&"landcover_class_texture")
		row = -1
	elif src != null and src.has_meta(&"surface_material"):
		row = materials.row(str(src.get_meta(&"surface_material")))
	elif signature.has("material"):
		row = materials.row(str(signature.material))
	elif src is ShaderMaterial and (src as ShaderMaterial).shader != null:
		var path := (src as ShaderMaterial).shader.resource_path.to_lower()
		if "water" in path or "ocean" in path:
			row = materials.row("water")
	if signature.has("material") and row >= 0 and not (src != null and src.has_meta(&"surface_material")):
		row = materials.row(str(signature.material))
	var m := ShaderMaterial.new()
	if src is BaseMaterial3D:
		var b := src as BaseMaterial3D
		cull = ["cull_back", "cull_front", "cull_disabled"][b.cull_mode]
		if b.albedo_texture != null:
			m.set_shader_parameter(&"albedo_tex", b.albedo_texture)
			m.set_shader_parameter(&"has_albedo", true)
			scissor = b.transparency in [BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR, BaseMaterial3D.TRANSPARENCY_ALPHA_HASH]
			threshold = b.alpha_scissor_threshold if b.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR else 0.5
		m.set_shader_parameter(&"albedo_color", b.albedo_color)
		m.set_shader_parameter(&"uv_scale", b.uv1_scale)
		m.set_shader_parameter(&"uv_offset", b.uv1_offset)
		if _is_film(b):
			scissor = true
			threshold = 2.0 # nothing of it is drawn
	var move := ""
	if src is ShaderMaterial:
		# A surface that its shader moves (vehicles: "ir_move" names the include) moves alike here
		move = str(src.get_meta(&"ir_move", ""))
		if not move.is_empty():
			cull = "cull_disabled"
	if src != null and src.has_meta(&"ir_ignore"):
		scissor = true
		threshold = 2.0 # glare: nothing of it is drawn
	m.shader = IRTwinShader.twin(cull, scissor, move, int(src.get_meta(&"plant", 0)) if src != null else 0,
			str(src.get_meta(&"motion", "")) if src != null else "", _fall(src, m) if scissor else "", _burns(src),
			str(signature.get("lying", "")) if move.is_empty() else "")
	m.set_shader_parameter(&"lying_rows", Vector3i(materials.row("water"), materials.row("soil"), materials.row("snow")))
	if src != null and src.has_meta(&"motion_values"):
		m.set_shader_parameter(&"motion_values", src.get_meta(&"motion_values"))
	if not move.is_empty():
		for uniform in m.shader.get_shader_uniform_list():
			var value = (src as ShaderMaterial).get_shader_parameter(uniform.name)
			if value != null:
				m.set_shader_parameter(uniform.name, value)
	m.set_shader_parameter(&"row", row)
	# Rain and snow on the tiles; vehicles, aircraft and ships have their own (lying)
	if (class_map != null or (src != null and src.has_meta(&"surface_material"))) and materials.has("snow") \
			and not str(src.get_meta(&"surface_material", "")) in ["water", "falling_water", "glass", "light", "skin", "clothing", "flame"]:
		m.set_shader_parameter(&"snow_row", materials.row("snow"))
		m.set_shader_parameter(&"water_row", materials.row("water"))
		if IRTwinShader.has_weather():
			m.set_shader_parameter(&"ice_kind", load(IRTwinShader.GROUND_WEATHER).puddles_on("terrain" if class_map != null else str(src.get_meta(&"surface_material"))))
	if src != null and str(src.get_meta(&"surface_material", "")) == "light":
		m.set_shader_parameter(&"lamp_warmth", 12.0) # (the glass of a street lamp; bulbs of old signals are hotter)
		m.set_shader_parameter(&"lamp_by_day", str(src.get_meta(&"light_group", "")).begins_with("tunnel/"))
	m.set_shader_parameter(&"scissor", threshold)
	if class_map != null:
		m.set_shader_parameter(&"class_map", class_map)
		m.set_shader_parameter(&"garden_rows", Vector2i(materials.row("concrete"), materials.row("grass")))
	if src != null:
		src.set_meta(key, m)
	return m


## Which leaves a deciduous tree loses (Seasons): the key for IRTwinShader.twin(), and the tree's own values into `m`.
func _fall(src: Material, m: ShaderMaterial) -> String:
	if not src.has_meta(&"plant_name") or not ResourceLoader.exists(IRTwinShader.SEASONS):
		return ""
	var plant := str(src.get_meta(&"plant_name"))
	var seasons: GDScript = load("res://addons/iris_world/ground/seasons.gd")
	var key: String = seasons.key_of(plant)
	if key != "tree" and key != "far":
		return ""
	m.set_shader_parameter(&"season_autumn", Vector4(0.0, 0.0, 0.0, seasons.deciduous(plant)[1]))
	m.set_shader_parameter(&"season_blossoms", seasons.blooms(plant))
	return key


## What a wildfire does to it.
func _burns(src: Material) -> String:
	return load(IRTwinShader.FIRE).key_of(src) if src is BaseMaterial3D and ResourceLoader.exists(IRTwinShader.FIRE) else ""


## Stains, grime and graffiti: a blended picture on another surface, which has that surface's temperature. The twins
## are opaque, so its whole rectangle would show. Blended panes and water are surfaces of their own.
static func _is_film(m: BaseMaterial3D) -> bool:
	return m.transparency in [BaseMaterial3D.TRANSPARENCY_ALPHA, BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS] \
			and m.albedo_texture != null and not str(m.get_meta(&"surface_material", "")) in ["glass", "light", "water", "falling_water", "plastic_film"]


# --- Physics and uniforms ---------------------------------------------------------------------------------

func _update_environment() -> void:
	if clock != null and is_instance_valid(clock) and "unix_time" in clock:
		env.utc_unix = float(clock.get("unix_time"))
	elif env.utc_unix == 0.0:
		env.utc_unix = Time.get_unix_time_from_system()
	if georeference != null and is_instance_valid(georeference) and georeference.has_method(&"get_ecef_x"):
		var llh := _geodetic(georeference.call(&"get_ecef_x"), georeference.call(&"get_ecef_y"), georeference.call(&"get_ecef_z"))
		env.latitude = llh.x
		env.longitude = llh.y
		# The engine's origin goes with the camera: what it flies over is the ground
		var eye := get_viewport().get_camera_3d()
		var ground: float = eye.get(&"terrain_height") if eye != null and &"terrain_height" in eye else NAN
		if not is_nan(ground):
			_ground_at = [env.latitude, env.longitude, ground]
		elif not _ground_at.is_empty() and absf(_ground_at[0] - env.latitude) + absf(_ground_at[1] - env.longitude) < 0.2:
			ground = _ground_at[2]
		env.height_over_ground_m = maxf(llh.z - ground, 0.0) if not is_nan(ground) else 0.0
		# In steps, for an aircraft flies over hills: with each new height the model works out its history again, and the land would
		# become warmer or colder at once. While nobody knows the ground, it is not taken to be where the aircraft is.
		var base := clampf(minf(llh.z, maxf(env.ground_height_m, 0.0)) if is_nan(ground) else ground, 0.0, 3000.0)
		if absf(base - env.ground_height_m) > 75.0 or env.ground_height_m == 0.0:
			env.ground_height_m = base
	if not weather_from_scene:
		return
	if atmosphere != null and is_instance_valid(atmosphere):
		# Where the camera is: a place can have a weather of its own
		var falls: Dictionary = atmosphere.call(&"precipitation_at", env.latitude, env.longitude, env.ground_height_m) \
				if atmosphere.has_method(&"precipitation_at") else {"type": atmosphere.get("precipitation"),
				"intensity": atmosphere.get("precipitation_intensity"), "wind_speed": atmosphere.get("wind_speed")}
		var ws := float(falls.wind_speed)
		env.wind_ms = ws if ws > 0.0 else 3.0
		var kind := int(falls.type)
		var intensity := float(falls.intensity)
		env.rain_mm_h = intensity * 8.0 if kind == 1 else 0.0
		# In steps: with each new value the model works out its history again
		var ground := get_tree().get_first_node_in_group(&"ground_weather")
		env.wetness = snappedf(float(ground.call(&"ground_at", env.latitude, env.longitude).x), 0.5) if ground != null and ground.get("enabled") else 0.0
	_take_air_temperature()
	if clouds != null and is_instance_valid(clouds) and clouds.is_inside_tree():
		var cov := float(clouds.get("coverage"))
		# SunshineClouds2's coverage: ~0.7 scattered, ~0.85 broken, 1 overcast
		env.cloud_cover = clampf((cov - 0.55) / 0.4, 0.0, 1.0)
		env.cloud_base_m = maxf(float(clouds.get("cloud_floor")) - env.ground_height_m, 100.0)
		for area in atmosphere.get("areas") if atmosphere != null and is_instance_valid(atmosphere) and "areas" in atmosphere else []:
			if area.own_clouds and area.share_at(env.latitude, env.longitude) > 0.5:
				env.cloud_cover = clampf((area.clouds[0].coverage - 0.55) / 0.4, 0.0, 1.0) if not area.clouds.is_empty() else 0.0
				if not area.clouds.is_empty():
					env.cloud_base_m = maxf(area.clouds[0].base - env.ground_height_m, 100.0)


## The day's temperatures follow the one that the scene has now (the weather of a real day, a host). While nobody has set it the
## climate of the place and the season holds.
func _take_air_temperature() -> void:
	if atmosphere == null or not is_instance_valid(atmosphere) or not "air_temperature" in atmosphere:
		return
	var told := float(atmosphere.get("air_temperature"))
	var usual: Variant = (atmosphere.get_script() as Script).get_property_default_value(&"air_temperature")
	if usual != null and told == float(usual):
		env.air_shift_c = 0.0
		return
	# In steps: with each new value the model works out its history again
	env.air_shift_c += snappedf(told + 273.15 - env.air_k(env.utc_unix), 1.0)


## Geodetic latitude, longitude (degrees) and height (m) of an ECEF point (WGS84, Bowring).
static func _geodetic(x: float, y: float, z: float) -> Vector3:
	var a := 6378137.0
	var f := 1.0 / 298.257223563
	var b := a * (1.0 - f)
	var e2 := f * (2.0 - f)
	var ep2 := (a * a - b * b) / (b * b)
	var p := sqrt(x * x + y * y)
	if p < 1.0:
		return Vector3(90.0 if z > 0 else -90.0, 0.0, absf(z) - b)
	var th := atan2(z * a, p * b)
	var lat := atan2(z + ep2 * b * pow(sin(th), 3), p - e2 * a * pow(cos(th), 3))
	var n := a / sqrt(1.0 - e2 * sin(lat) * sin(lat))
	return Vector3(rad_to_deg(lat), rad_to_deg(atan2(y, x)), p / cos(lat) - n)


func _build_static_textures() -> void:
	var img := Image.create(256, 1, false, Image.FORMAT_RF)
	for c in 256:
		img.set_pixel(c, 0, Color(materials.class_rows[c], 0, 0))
	_classes = ImageTexture.create_from_image(img)
	RenderingServer.global_shader_parameter_set(&"ir_classes", _classes)
	_upload_table()


func _upload_table() -> void:
	var n := materials.count()
	var w := IRThermalModel.BINS + 2
	var img := Image.create(w, n, false, Image.FORMAT_RGBAF)
	var t := model.get_table()
	var air := env.air_k(env.utc_unix)
	for m in n:
		var p := materials.get_material(materials.ids[m])
		for b in IRThermalModel.BINS:
			var i := 2 * (m * IRThermalModel.BINS + b)
			var sun := t[i] if i + 1 < t.size() else air
			var shade := t[i + 1] if i + 1 < t.size() else air
			img.set_pixel(b, m, Color(sun, shade, 0, 0))
		img.set_pixel(IRThermalModel.BINS, m, Color(p.eps_lw, p.eps_mw, p.roughness, p.albedo))
		img.set_pixel(IRThermalModel.BINS + 1, m, Color(1.0 if p.flags & IRMaterials.WATER else 0.0,
				1.0 if p.flags & IRMaterials.METAL else 0.0,
				float(IRMaterials.UNEVEN.get(materials.ids[m], 0.0)), IRMaterials.LEAVES.get(materials.ids[m], 0.0)))
	if _table == null or _table.get_width() != w or _table.get_height() != n:
		_table = ImageTexture.create_from_image(img)
		RenderingServer.global_shader_parameter_set(&"ir_table", _table)
	else:
		_table.update(img)


func _on_model_updated() -> void:
	_upload_table()
	_status.model_state_time = model.state_time()
	model_updated.emit()


## Up and north in the engine frame, from the georeference (else +Y up, -Z north).
func frame() -> Basis:
	var up := Vector3.UP
	var north := Vector3.FORWARD
	if georeference != null and is_instance_valid(georeference) and georeference.has_method(&"get_tx_ecef_to_engine"):
		var basis: Basis = georeference.call(&"get_tx_ecef_to_engine").basis
		var lat := deg_to_rad(env.latitude)
		var lon := deg_to_rad(env.longitude)
		var up_ecef := Vector3(cos(lat) * cos(lon), cos(lat) * sin(lon), sin(lat))
		var north_ecef := Vector3(-sin(lat) * cos(lon), -sin(lat) * sin(lon), cos(lat))
		up = (basis * up_ecef).normalized()
		north = (basis * north_ecef).normalized()
	return Basis(up.cross(north).normalized() * -1.0, up, -north) # x east, y up, z south


func _update_globals() -> void:
	var f := frame()
	var up := f.y
	var north := -f.z
	RenderingServer.global_shader_parameter_set(&"ir_up", Vector4(up.x, up.y, up.z, env.height_over_ground_m))
	RenderingServer.global_shader_parameter_set(&"ir_north", Vector4(north.x, north.y, north.z, _ground_warmth()))
	var utc := env.utc_unix
	var to_sun := up
	var sun_el := env.sun_at(utc).x
	if sun_light != null and is_instance_valid(sun_light):
		to_sun = sun_light.global_transform.basis.z.normalized()
	var shadows_known := sun_light != null and is_instance_valid(sun_light) and sun_light.is_visible_in_tree() \
			and sun_light.light_energy > 0.0
	var night_weight := 0.75 * (1.0 - smoothstep(-0.01, 0.06, sin(sun_el))) if shadows_known else 0.75
	RenderingServer.global_shader_parameter_set(&"ir_sun", Vector4(to_sun.x, to_sun.y, to_sun.z, night_weight))
	var t_air := env.air_k(utc)
	var t_cloud := env.cloud_base_k(utc)
	RenderingServer.global_shader_parameter_set(&"ir_air", Vector4(t_air, t_cloud, env.cloud_cover, 1.0))
	var pw := env.precipitable_water_mm(utc)
	var dni := env.irradiance(utc).x
	if _band_image == null:
		_band_image = Image.create(MAX_BANDS, 3, false, Image.FORMAT_RGBAF)
	for slot in bands.size():
		var b := bands[slot]
		if b == null:
			continue
		_band_image.set_pixel(slot, 0, Color(b.radiance(t_air), b.radiance(t_cloud), b.zenith_emissivity(pw),
				b.solar_band_irradiance(dni)))
		_band_image.set_pixel(slot, 1, Color(b.lo_um, b.hi_um, 1.0 if b.is_mwir() else 0.0))
		var ext := b.extinction(env.visibility_km, env.absolute_humidity(utc), env.rain_mm_h)
		_band_image.set_pixel(slot, 2, Color(ext.x + ext.y, b.line_absorption(), 0.0))
	if _band_texture == null:
		_band_texture = ImageTexture.create_from_image(_band_image)
		RenderingServer.global_shader_parameter_set(&"ir_bands", _band_texture)
	else:
		_band_texture.update(_band_image)


## How much warmer than the air bare level ground is (K): in the sun while it shines.
func _ground_warmth() -> float:
	var t := model.get_table()
	var i := 2 * materials.row("soil") * IRThermalModel.BINS
	if i + 1 >= t.size():
		return 0.0
	return lerpf(t[i + 1], t[i], 1.0 - env.cloud_cover) - env.air_k(env.utc_unix)


## The cull mask of an IR camera that sees this band: the twins, and the band's slot. Cameras with the same band share
## a slot; it is free again when the last of them lets go (free_band()).
func camera_layers(user: Object, band: IRBand) -> int:
	var id := user.get_instance_id()
	var mine: Dictionary = _band_users.get(id, {})
	if not mine.is_empty() and _same_band(mine.band, band):
		return TWIN_LAYER | (int(mine.slot) << BAND_SHIFT)
	free_band(user)
	var slot := -1
	for i in bands.size():
		if bands[i] != null and _same_band(bands[i], band):
			slot = i
	if slot < 0:
		slot = bands.find(null)
		if slot < 0 and bands.size() < MAX_BANDS:
			slot = bands.size()
			bands.append(null)
		if slot >= 0:
			bands[slot] = band
			if is_node_ready():
				_update_globals()
		else:
			slot = _nearest_band(band)
			push_warning("IRScene: more than %d different bands at once; %.1f-%.1f um is drawn as %.1f-%.1f um" % [MAX_BANDS,
					band.lo_um, band.hi_um, bands[slot].lo_um, bands[slot].hi_um])
	_band_users[id] = {band = band, slot = slot}
	return TWIN_LAYER | (slot << BAND_SHIFT)


func free_band(user: Object) -> void:
	var mine: Dictionary = _band_users.get(user.get_instance_id(), {})
	if mine.is_empty():
		return
	_band_users.erase(user.get_instance_id())
	if not _band_users.values().any(func(other: Dictionary) -> bool: return other.slot == mine.slot):
		bands[mine.slot] = null


static func _same_band(a: IRBand, b: IRBand) -> bool:
	return is_equal_approx(a.lo_um, b.lo_um) and is_equal_approx(a.hi_um, b.hi_um)


func _nearest_band(band: IRBand) -> int:
	var best := 0
	for i in bands.size():
		if absf(bands[i].centre_um() - band.centre_um()) < absf(bands[best].centre_um() - band.centre_um()):
			best = i
	return best
