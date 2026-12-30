class_name IrisIr
extends Node
## Thermal infrared cameras on Iris' cameras: the glue to the optional iris_ir module (res://addons/iris_ir,
## IRSensor; see its README and IR.md at the repository's root). Without the module this node does nothing and
## Iris keeps its simple thermal look (Infrared: heat markers and a hue-based ground).
##
## With the module:
## - `toggle_key` (F6, taken from Infrared) switches the free-fly GeoCamera between its plain image and an IR
##   camera; the mouse wheel zoom is the sensor's zoom. `profile_key` (Shift+F6) steps through the profiles.
## - Host views whose sensorObject is an iris.InfraredSensor get an IR camera (attach_view); IrisIrSen gives it the
##   sensor object's settings (gain, level, palette, display, stages) and IrisViewFeedback reports what it does. The
##   view's fov, when set, stays the host's; else the sensor's optics set it.
## - Entities get a physical signature by class (`signatures`): the material of their surfaces (their temperature
##   then comes from the same model as the terrain: sun, shade, wind), a warm-up above it (hulls, bodies),
##   aerodynamic heating from their speed (recovery temperature), hot parts at set temperatures (engines,
##   nozzles, exhausts, flares) and exhaust plumes (far brighter in MWIR: the CO2 band).
## - Detonations (BaseEntityManager.detonation_shown): a fireball at a few thousand K that cools in a second, a
##   hot residue on the ground for a minute.
## EO (IrisEo), Infrared and this module exclude each other on a camera: switching one on switches the others off.
## The module's classes are reached through `load` and duck typing only: deleting addons/iris_ir leaves Iris
## working (with Infrared).

const MODULE := "res://addons/iris_ir/ir_sensor.gd"
const SCENE := "res://addons/iris_ir/ir_scene.gd"
const SHADERS := "res://addons/iris_ir/ir_twin_shader.gd"
const FREE_CAMERA := "free"
## Faster than this (m/s) an entity did not fly: the host moved it.
const MAX_SPEED := 12000.0
## Seconds a detonation is seen: its fireball, then the hot ground.
const FIREBALL_SECONDS := 1.2
const RESIDUE_SECONDS := 60.0

signal sensors_changed

@export var geo_camera: Camera3D
@export var entity_manager: BaseEntityManager
@export var georeference: Node
@export var toggle_key := KEY_F6
@export var default_profile := "lwir_uncooled_640"
## Physical signature by class (most specific first). material: an IRMaterials id; warm: K above what the model
## gives the material (engines and crews warming a hull); hot: [[position (fractions of the size: x right, y up,
## z back), radius (fraction of the size), temperature K], ...]; plume: [temperature K, length (fraction of the
## size), density]; recovery: aerodynamic heating (recovery factor; 0 for slow bodies).
@export var signatures: Dictionary[String, Dictionary] = {
	"rpr.Aircraft": {"material": "vehicle_paint", "warm": 4.0, "recovery": 0.85,
			"hot": [[Vector3(0.0, 0.0, 0.45), 0.08, 650.0]], "plume": [700.0, 1.2, 0.7]},
	"rpr.GroundVehicle": {"material": "vehicle_paint", "warm": 6.0, "recovery": 0.0,
			"hot": [[Vector3(0.0, 0.25, 0.3), 0.18, 360.0], [Vector3(0.35, -0.2, 0.48), 0.05, 430.0]]},
	"rpr.SurfaceVessel": {"material": "vehicle_paint", "warm": 3.0, "recovery": 0.0,
			"hot": [[Vector3(0.0, 0.45, 0.1), 0.06, 420.0]]},
	"rpr.Lifeform": {"material": "body", "warm": 0.0, "recovery": 0.0},
	"rpr.Munition": {"material": "vehicle_paint", "warm": 0.0, "recovery": 0.9,
			"hot": [[Vector3(0.0, 0.0, 0.5), 0.1, 900.0]], "plume": [1400.0, 2.0, 0.9]},
	"rpr.Expendables": {"material": "generic", "flare": 2000.0, "flare_radius": 1.2},
}
@export var default_signature := {"material": "vehicle_paint", "warm": 2.0, "recovery": 0.85}
@export var verbose := true

var _sensors := {} # Camera3D -> IRSensor
var _names := {}
var _speed := {} # SenEntity -> [last ECEF position (empty: none yet), its time, recovery factor, warm-up]
var _fireballs: Array[Dictionary] = [] # {node, material, ecef, born}
var _geo_zoom_saved := -1.0
var _geo_max_zoom_saved := -1.0
var _heat_wait := 0.0


static func available() -> bool:
	return ResourceLoader.exists(MODULE)


static func find(tree: SceneTree) -> IrisIr:
	return tree.get_first_node_in_group(&"iris_ir") as IrisIr if tree != null else null


func _ready() -> void:
	add_to_group(&"iris_ir")
	process_priority = 900 # before the sensors (1000)
	if not available():
		return
	var root := get_tree().root
	if geo_camera == null:
		geo_camera = IrisEo._find_type(root, "GeoCamera") as Camera3D
	if entity_manager == null:
		for n in root.find_children("*", "Node3D", true, false):
			if n is BaseEntityManager:
				entity_manager = n
				break
	if georeference == null:
		var g := root.find_children("*", "CesiumGeoreference", true, false)
		georeference = g[0] if not g.is_empty() else null
	# F6 is the IR module's now (Infrared stays for nothing but the fallback)
	var infrared := Infrared.find(get_tree())
	if infrared != null and infrared.toggle_key == toggle_key:
		infrared.toggle_key = KEY_NONE
	if entity_manager != null:
		entity_manager.entity_added.connect(add_signature)
		entity_manager.entity_visual_changed.connect(_renew_signature)
		entity_manager.detonation_shown.connect(_on_detonation)
		for e in entity_manager.get_entities():
			add_signature(e)


# --- Cameras ----------------------------------------------------------------------------------------------

## The IR camera driving `camera` (made, off, when `create`), or null (or without the module).
func sensor_for(camera: Camera3D, create := true, sensor_name := "") -> Node:
	if camera == null:
		return null
	var s: Node = _sensors.get(camera)
	if s != null and is_instance_valid(s):
		return s
	if not create or not available():
		return null
	s = (load(MODULE) as GDScript).new()
	sensor_name = sensor_name if not sensor_name.is_empty() else (FREE_CAMERA if camera == geo_camera else str(camera.name))
	s.name = ("IR_" + sensor_name).validate_node_name()
	s.set(&"camera", camera)
	var config := get_node_or_null(^"/root/IrisConfig")
	if config != null and not str(config.get(&"config_dir")).is_empty():
		var dir := str(config.get(&"config_dir")).path_join("ir_profiles")
		if DirAccess.dir_exists_absolute(dir):
			s.set(&"profile_dirs", PackedStringArray([dir]))
	if camera != geo_camera:
		s.set(&"use_profile_fov", false) # a host view: the host sets the field of view
	add_child(s)
	if not default_profile.is_empty():
		s.call(&"load_profile", default_profile)
	_sensors[camera] = s
	_names[camera] = sensor_name
	if not camera.tree_exiting.is_connected(remove_sensor):
		camera.tree_exiting.connect(remove_sensor.bind(camera), CONNECT_ONE_SHOT)
	sensors_changed.emit()
	return s


func remove_sensor(camera: Camera3D) -> void:
	var s: Node = _sensors.get(camera)
	_sensors.erase(camera)
	_names.erase(camera)
	if s != null and is_instance_valid(s):
		s.call(&"disable")
		s.queue_free()
	sensors_changed.emit()


## [[camera, name, sensor], ...]
func get_sensors() -> Array:
	var list := []
	for camera in _sensors:
		if is_instance_valid(camera) and is_instance_valid(_sensors[camera]):
			list.append([camera, _names[camera], _sensors[camera]])
	return list


func is_ir(camera: Camera3D) -> bool:
	var s := sensor_for(camera, false)
	return s != null and s.call(&"is_enabled")


## Switches the IR camera of `camera` on or off. Returns its sensor (null without the module).
func set_ir(camera: Camera3D, on: bool) -> Node:
	if camera == null:
		return null
	var s := sensor_for(camera, on)
	if s == null:
		return null
	if on == bool(s.call(&"is_enabled")):
		return s
	if on:
		var eo := IrisEo.find(get_tree())
		if eo != null:
			eo.set_eo(camera, false)
		var infrared := Infrared.find(get_tree())
		if infrared != null and infrared.is_thermal(camera):
			infrared.restore(camera)
		s.call(&"enable")
		if camera == geo_camera and &"zoom" in geo_camera:
			_geo_zoom_saved = float(geo_camera.get(&"zoom"))
			_geo_max_zoom_saved = float(geo_camera.get(&"max_zoom"))
			_geo_zoom_range(s)
			if not s.is_connected(&"profile_changed", _on_geo_profile):
				s.connect(&"profile_changed", _on_geo_profile)
	else:
		s.call(&"disable")
		if camera == geo_camera and _geo_zoom_saved > 0.0:
			# After the sensor has restored the field of view: the GeoCamera applies its own zoom again
			var z := _geo_zoom_saved
			_geo_zoom_saved = -1.0
			if _geo_max_zoom_saved > 0.0:
				geo_camera.set(&"max_zoom", _geo_max_zoom_saved)
				_geo_max_zoom_saved = -1.0
			(func() -> void:
				if is_instance_valid(geo_camera):
					geo_camera.call(&"set_zoom", z, true)).call_deferred()
	if verbose:
		print("[IrisIr] %s: IR %s" % [_names.get(camera, camera.name), "on" if on else "off"])
	return s


## The wheel zooms the sensor down to a 1 degree field (Camera3D's smallest), not the GeoCamera's own range.
func _geo_zoom_range(s: Node) -> void:
	var p = s.get(&"profile")
	if p == null:
		return
	var top: float = p.call(&"max_zoom")
	geo_camera.set(&"max_zoom", top)
	if float(geo_camera.get(&"zoom")) > top:
		geo_camera.call(&"set_zoom", top, true)


func _on_geo_profile(_p) -> void:
	var s := sensor_for(geo_camera, false)
	if s != null and s.call(&"is_enabled"):
		_geo_zoom_range(s)


## An IgView asks for a thermal image (its sensorObject is an iris.InfraredSensor): the IR camera, on. IrisIrSen.apply
## gives it the sensor object's settings.
func attach_view(camera: Camera3D, view_name: String) -> Node:
	var s := sensor_for(camera, true, view_name)
	if s == null:
		return null
	set_ir(camera, true)
	return s


func detach_view(camera: Camera3D) -> void:
	if _sensors.has(camera):
		set_ir(camera, false)


## Next profile of the free-fly camera's IR camera.
func next_profile() -> void:
	var s := sensor_for(geo_camera, false)
	if s == null:
		return
	var names: PackedStringArray = s.call(&"available_profiles")
	if names.is_empty():
		return
	var i := names.find(str(s.get(&"profile_name")))
	s.call(&"load_profile", names[(i + 1) % names.size()])
	if verbose:
		print("[IrisIr] free camera profile: %s" % s.get(&"profile_name"))


func _process(delta: float) -> void:
	for camera in _sensors.keys():
		if not is_instance_valid(camera) or not is_instance_valid(_sensors[camera]):
			_sensors.erase(camera)
			_names.erase(camera)
	var s := sensor_for(geo_camera, false)
	if s != null and s.call(&"is_enabled") and &"zoom" in geo_camera:
		s.set(&"zoom", float(geo_camera.get(&"zoom")))
	_heat_wait -= delta
	if _heat_wait <= 0.0:
		_heat_wait = 0.5
		_update_heating()
	_update_fireballs()


func _unhandled_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo or event.keycode != toggle_key:
		return
	if geo_camera == null or not available():
		return
	if event.shift_pressed:
		next_profile()
	else:
		set_ir(geo_camera, not is_ir(geo_camera))
	get_viewport().set_input_as_handled()


# --- Entities ---------------------------------------------------------------------------------------------

func _signature(entity: SenEntity) -> Dictionary:
	for qualified_class in entity.lineage:
		if signatures.has(qualified_class):
			return signatures[qualified_class]
	return default_signature


## The entity's model has loaded: the hot parts where they are on it, and as large.
func _renew_signature(entity: SenEntity) -> void:
	var old := entity.get_node_or_null(^"IRHeat")
	if old != null:
		entity.remove_child(old)
		old.queue_free()
	var motion: Array = _speed.get(entity, [])
	add_signature(entity)
	if not motion.is_empty():
		_speed[entity] = motion


## The physical signature of an entity (BaseEntityManager.entity_added): its twins' material, hot parts, plume.
func add_signature(entity: SenEntity) -> void:
	if not available() or entity.has_node(^"IRHeat"):
		return
	var sig := _signature(entity)
	var box: AABB = entity_manager.get_entity_bounds(entity) if entity_manager != null else AABB()
	if box.size == Vector3.ZERO:
		box = AABB(-Vector3.ONE * 5.0, Vector3.ONE * 10.0)
	var size := box.get_longest_axis_size()
	entity.set_meta(&"ir_signature", {"material": str(sig.get("material", "vehicle_paint")),
			"temperature_offset": float(sig.get("warm", 0.0))})
	var shaders: GDScript = load(SHADERS)
	var layer := _twin_layer()
	var root := Node3D.new()
	root.name = "IRHeat"
	entity.add_child(root)
	# Iris' own vehicles have wheels, panes and a cabin that show their warmth: no hot ball stands in for the engine
	var detailed := entity.behaviour is GroundVehicleDriver and (entity.behaviour as GroundVehicleDriver).model != null
	for h in ([] if detailed else sig.get("hot", [])):
		var m := ShaderMaterial.new()
		m.shader = shaders.call(&"emitter")
		m.set_shader_parameter(&"temperature", float(h[2]))
		var sphere := SphereMesh.new()
		sphere.radius = maxf(float(h[1]) * size, 0.05)
		sphere.height = sphere.radius * 2.0
		sphere.radial_segments = 12
		sphere.rings = 6
		root.add_child(_part(sphere, m, Transform3D(Basis(), box.get_center() + (h[0] as Vector3) * box.size), layer))
	if sig.has("plume"):
		var p: Array = sig.plume
		var length := float(p[1]) * size
		var m := ShaderMaterial.new()
		m.shader = shaders.call(&"plume")
		m.set_shader_parameter(&"temperature", float(p[0]))
		m.set_shader_parameter(&"plume_length", length)
		m.set_shader_parameter(&"density", float(p[2]))
		var cone := CylinderMesh.new()
		cone.top_radius = size * 0.06
		cone.bottom_radius = size * 0.18
		cone.height = length
		cone.radial_segments = 12
		var hot: Array = sig.get("hot", [[Vector3(0, 0, 0.45), 0.1, 600.0]])
		var at: Vector3 = box.get_center() + (hot[0][0] as Vector3) * box.size + Vector3(0, 0, length * 0.5)
		root.add_child(_part(cone, m, Transform3D(Basis(Vector3.RIGHT, PI * 0.5), at), layer))
	if sig.has("flare"):
		var m := ShaderMaterial.new()
		m.shader = shaders.call(&"emitter")
		m.set_shader_parameter(&"temperature", float(sig.flare))
		var sphere := SphereMesh.new()
		sphere.radius = float(sig.get("flare_radius", 1.0))
		sphere.height = sphere.radius * 2.0
		root.add_child(_part(sphere, m, Transform3D.IDENTITY, layer))
		entity.set_meta(&"ir_signature", {"ignore": true}) # the burning pellet is all the IR sees
	_speed[entity] = [PackedFloat64Array(), 0.0, float(sig.get("recovery", 0.0)),
			float(sig.get("warm", 0.0))]
	if not entity.tree_exiting.is_connected(_forget):
		entity.tree_exiting.connect(_forget.bind(entity), CONNECT_ONE_SHOT)
	# Twins made before the signature was set (the model came first) take it now
	var scene := _scene()
	if scene != null and entity.visual != null:
		scene.call(&"refresh", entity.visual)


func _forget(entity: SenEntity) -> void:
	_speed.erase(entity)


static func _part(mesh: Mesh, material: Material, at: Transform3D, layer: int) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = mesh
	m.material_override = material
	m.transform = at
	m.layers = layer
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.set_meta(&"ir_twin", true) # drawn by IR cameras only, no twin of its own
	return m


## IRScene.TWIN_LAYER: what only IR cameras draw.
static func _twin_layer() -> int:
	return int((load(SCENE) as GDScript).get_script_constant_map().get("TWIN_LAYER", 1 << 24))


func _scene() -> Node:
	return get_tree().get_first_node_in_group(&"iris_ir_scene")


## Aerodynamic heating: the skin approaches the recovery temperature T_air + r v^2 / (2 cp). The speed comes from the entity's
## motion over the ground in the last half second, in ECEF: engine coordinates jump when the floating origin moves.
func _update_heating() -> void:
	var scene := _scene()
	if scene == null:
		return
	var now := IrisTime.steady()
	for entity in _speed.keys():
		if not is_instance_valid(entity):
			_speed.erase(entity)
			continue
		if not entity.has_spatial:
			continue
		var s: Array = _speed[entity]
		var last: PackedFloat64Array = s[0]
		var dt: float = now - s[1]
		if dt <= 0.05 and not last.is_empty():
			continue
		s[0] = entity.ecef.duplicate()
		s[1] = now
		if last.is_empty():
			continue
		var v := Vector3(entity.ecef[0] - last[0], entity.ecef[1] - last[1], entity.ecef[2] - last[2]).length() / dt
		if v > MAX_SPEED: # it was put somewhere else
			continue
		var recovery := float(s[2])
		var warm := float(s[3])
		var offset: float = warm + recovery * v * v / (2.0 * 1005.0)
		if entity.visual != null:
			scene.call(&"set_temperature_offset", entity.visual, offset)


# --- Detonations ------------------------------------------------------------------------------------------

func _on_detonation(ecef: PackedFloat64Array, size: float, _kind: int) -> void:
	if not available() or _scene() == null or georeference == null or ecef.size() < 3:
		return
	var shaders: GDScript = load(SHADERS)
	var m := ShaderMaterial.new()
	m.shader = shaders.call(&"emitter")
	m.set_shader_parameter(&"temperature", 2500.0)
	m.set_shader_parameter(&"emissivity", 0.6)
	var sphere := SphereMesh.new()
	sphere.radius = maxf(size, 0.5)
	sphere.height = sphere.radius * 2.0
	var fireball := _part(sphere, m, Transform3D.IDENTITY, _twin_layer())
	fireball.name = "IRDetonation"
	add_child(fireball)
	_fireballs.append({"node": fireball, "material": m, "ecef": ecef.duplicate(), "born": IrisTime.steady()})
	_update_fireballs()


## Every fireball where it went off, whatever the floating origin did since, and as hot as it is by now: 2500 K, cooling and
## growing over a second; then a residue (burning debris, heated ground). By IrisTime: the same on every channel.
func _update_fireballs() -> void:
	if _fireballs.is_empty():
		return
	var to_engine: Basis = georeference.call(&"get_tx_ecef_to_engine").basis
	var origin := PackedFloat64Array([georeference.call(&"get_ecef_x"), georeference.call(&"get_ecef_y"), georeference.call(&"get_ecef_z")])
	for i in range(_fireballs.size() - 1, -1, -1):
		var f := _fireballs[i]
		var node: MeshInstance3D = f.node
		var m: ShaderMaterial = f.material
		var e: PackedFloat64Array = f.ecef
		var age: float = IrisTime.steady() - f.born
		if age > FIREBALL_SECONDS + RESIDUE_SECONDS:
			node.queue_free()
			_fireballs.remove_at(i)
			continue
		var size := 0.35
		if age < FIREBALL_SECONDS:
			var k := maxf(age, 0.0) / FIREBALL_SECONDS
			size = lerpf(0.6, 1.3, k)
			m.set_shader_parameter(&"temperature", lerpf(2500.0, 700.0, k))
			m.set_shader_parameter(&"emissivity", lerpf(0.6, 0.25, k))
		else:
			m.set_shader_parameter(&"temperature", lerpf(310.0, 650.0, pow(2.0, -10.0 * (age - FIREBALL_SECONDS) / RESIDUE_SECONDS)))
			m.set_shader_parameter(&"emissivity", 0.9)
		node.global_transform = Transform3D(Basis.from_scale(Vector3.ONE * size),
				to_engine * Vector3(e[0] - origin[0], e[1] - origin[1], e[2] - origin[2]))
