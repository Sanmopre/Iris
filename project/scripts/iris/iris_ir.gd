class_name IrisIr
extends IrisSensorHost
## Thermal infrared cameras on Iris' cameras: the glue to the iris_ir module (res://addons/iris_ir, IRSensor; see its
## README). F6 switches the free-fly GeoCamera, whose wheel is then the sensor's zoom; Shift+F6 steps through the profiles.
##
## - Host views whose sensorObject is an iris.InfraredSensor get an IR camera; IrisIrSen gives it the sensor object's
##   settings (gain, level, palette, display, stages) and IrisViewFeedback reports what it does. The view's fov, when
##   set, stays the host's; else the sensor's optics set it.
## - Entities get a physical signature by class (`signatures`): the material of their surfaces (their temperature
##   then comes from the same model as the terrain: sun, shade, wind), a warm-up above it (hulls, bodies),
##   aerodynamic heating from their speed (recovery temperature), hot parts at set temperatures (engines,
##   nozzles, exhausts, flares) and exhaust plumes (far brighter in MWIR: the CO2 band).
## - Detonations (BaseEntityManager.detonation_shown): the fireball is DetonationEffect's own; here the hot residue that it
##   leaves on the ground for a minute.

## Faster than this (m/s) an entity did not fly: the host moved it.
## Snow, water and dust on aircraft, ships and external vehicles.
const LYING := "res://scripts/entities/effects/entity_lying.gdshaderinc"
const MAX_SPEED := 12000.0
## Seconds of a detonation: its fireball, then the hot ground.
const FIREBALL_SECONDS := 1.2
const RESIDUE_SECONDS := 60.0

@export var entity_manager: BaseEntityManager
@export var georeference: CesiumGeoreference
## Physical signature by class (most specific first). material: an IRMaterials id; warm: K above what the model
## gives the material (engines and crews warming a hull); hot: [[position (fractions of the size: x right, y up,
## z back), radius (fraction of the size), temperature K], ...]; plume: [temperature K, length (fraction of the
## size), density]; recovery: aerodynamic heating (recovery factor; 0 for slow bodies).
@export var signatures: Dictionary[String, Dictionary] = {
	"rpr.Aircraft": {"material": "vehicle_paint", "warm": 4.0, "recovery": 0.85,
			"hot": [[Vector3(0.0, 0.0, 0.45), 0.08, 650.0]], "plume": [700.0, 1.2, 0.7]},
	"helicopter": {"material": "vehicle_paint", "warm": 4.0, "recovery": 0.85,
			"hot": [[Vector3(0.0, 0.12, 0.07), 0.025, 520.0]]}, # (its engines blow into the rotor's wind: no plume behind it)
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

var _speed := {} # SenEntity -> [last ECEF position (empty: none yet), its time, recovery factor, warm-up]
var _fireballs: Array[Dictionary] = [] # {node, material, ecef, born}
## The GeoCamera's own {max_zoom, zoom} while the wheel is the sensor's.
var _geo_saved := {}
var _heat_wait := 0.0


func _init() -> void:
	toggle_key = KEY_F6
	default_profile = "lwir_uncooled_640"


static func find(tree: SceneTree) -> IrisIr:
	return tree.get_first_node_in_group(&"iris_ir") as IrisIr if tree != null else null


func _ready() -> void:
	super()
	add_to_group(&"iris_ir")
	if entity_manager == null:
		entity_manager = IrisNodes.entity_manager(get_tree())
	if georeference == null:
		georeference = IrisNodes.georeference(get_tree())
	if entity_manager != null:
		entity_manager.entity_added.connect(add_signature)
		entity_manager.entity_visual_changed.connect(_renew_signature)
		entity_manager.detonation_shown.connect(_on_detonation)
		for e in entity_manager.get_entities():
			add_signature(e)


# --- Cameras ----------------------------------------------------------------------------------------------

func _kind() -> String:
	return "IR"


func _make() -> SensorCamera:
	return IRSensor.new()


func _set_up(camera: Camera3D, sensor: SensorCamera) -> void:
	if camera == geo_camera:
		sensor.profile_changed.connect(func(_p: RefCounted) -> void: _geo_zoom_range(sensor as IRSensor))
	else:
		(sensor as IRSensor).use_profile_fov = false # a host view: the host sets the field of view


func _free_camera_on(sensor: SensorCamera) -> void:
	var camera := geo_camera as GeoCamera
	if camera == null:
		return
	_geo_saved = {"max_zoom": camera.max_zoom, "zoom": camera.zoom}
	_geo_zoom_range(sensor as IRSensor)


## The wheel zooms the sensor down to a 1 degree field (Camera3D's smallest), not the GeoCamera's own range.
func _geo_zoom_range(s: IRSensor) -> void:
	if _geo_saved.is_empty() or s.profile == null:
		return
	var camera := geo_camera as GeoCamera
	camera.max_zoom = s.profile.max_zoom()
	if camera.zoom > camera.max_zoom:
		camera.set_zoom(camera.max_zoom, true)


func _free_camera_off(_sensor: SensorCamera) -> void:
	var saved := _geo_saved
	_geo_saved = {}
	if not saved.is_empty() and is_instance_valid(geo_camera):
		(geo_camera as GeoCamera).max_zoom = saved.max_zoom
		_restore_zoom.call_deferred(saved.zoom)


## After the sensor has restored the field of view: the GeoCamera applies its own zoom again.
func _restore_zoom(zoom: float) -> void:
	if is_instance_valid(geo_camera):
		(geo_camera as GeoCamera).set_zoom(zoom, true)


## Next profile of the free-fly camera's IR camera.
func next_profile() -> void:
	var s := sensor_for(geo_camera, false) as IRSensor
	if s == null:
		return
	var names := s.available_profiles()
	if names.is_empty():
		return
	s.load_profile(names[(names.find(s.profile_name) + 1) % names.size()])
	if verbose:
		print("[IrisIr] free camera profile: %s" % s.profile_name)


func _key_pressed(event: InputEventKey) -> void:
	if event.shift_pressed:
		next_profile()
	else:
		super(event)


func _process(delta: float) -> void:
	var sensors := _living()
	for camera in sensors:
		(sensors[camera] as IRSensor).shared_clock = IrisTime.now()
		if sensors[camera].is_enabled():
			_follow(camera, sensors[camera])
	if not _geo_saved.is_empty():
		(sensor_for(geo_camera, false) as IRSensor).zoom = (geo_camera as GeoCamera).zoom
	_heat_wait -= delta
	if _heat_wait <= 0.0:
		_heat_wait = 0.5
		_update_heating()
	_update_fireballs()


# --- Entities ---------------------------------------------------------------------------------------------

func _signature(entity: SenEntity) -> Dictionary:
	if entity.behaviour is RotorDriver and signatures.has("helicopter") \
			and (entity.behaviour as RotorDriver).get_rotors().any(func(r: Dictionary) -> bool: return r.kind == "main_rotor"):
		return signatures.helicopter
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
	if entity.has_node(^"IRHeat"):
		return
	var sig := _signature(entity)
	var box: AABB = entity_manager.get_entity_bounds(entity) if entity_manager != null else AABB()
	if box.size == Vector3.ZERO:
		box = AABB(-Vector3.ONE * 5.0, Vector3.ONE * 10.0)
	var size := box.get_longest_axis_size()
	entity.set_meta(&"ir_signature", {"material": str(sig.get("material", "vehicle_paint")),
			"temperature_offset": float(sig.get("warm", 0.0)), "lying": LYING})
	var layer := IRScene.TWIN_LAYER
	var root := Node3D.new()
	root.name = "IRHeat"
	entity.add_child(root)
	# Iris' own vehicles have wheels, panes and a cabin that show their warmth: no hot ball stands in for the engine
	var detailed := entity.behaviour is GroundVehicleDriver and (entity.behaviour as GroundVehicleDriver).model != null
	for h in ([] if detailed else sig.get("hot", [])):
		var m := ShaderMaterial.new()
		m.shader = IRTwinShader.emitter()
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
		m.shader = IRTwinShader.plume()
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
		# The top of the cylinder is at the nozzle, and the plume goes aft (+Z)
		root.add_child(_part(cone, m, Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), at), layer))
	if sig.has("flare") and entity.find_children("*", "FlareEffect", true, false).is_empty(): # (else its own core burns)
		var m := ShaderMaterial.new()
		m.shader = IRTwinShader.emitter()
		m.set_shader_parameter(&"temperature", float(sig.flare))
		var sphere := SphereMesh.new()
		sphere.radius = float(sig.get("flare_radius", 1.0))
		sphere.height = sphere.radius * 2.0
		root.add_child(_part(sphere, m, Transform3D.IDENTITY, layer))
	if sig.has("flare"):
		entity.set_meta(&"ir_signature", {"ignore": true}) # the burning pellet is all the IR sees
	_speed[entity] = [PackedFloat64Array(), 0.0, float(sig.get("recovery", 0.0)),
			float(sig.get("warm", 0.0))]
	if not entity.tree_exiting.is_connected(_forget):
		entity.tree_exiting.connect(_forget.bind(entity), CONNECT_ONE_SHOT)
	# Twins made before the signature was set (the model came first) take it now
	var scene := _scene()
	if scene != null and entity.visual != null:
		scene.refresh(entity.visual)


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


func _scene() -> IRScene:
	return get_tree().get_first_node_in_group(&"iris_ir_scene") as IRScene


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
			scene.set_temperature_offset(entity.visual, offset)


# --- Detonations ------------------------------------------------------------------------------------------

func _on_detonation(ecef: PackedFloat64Array, size: float, kind: int) -> void:
	if kind != DetonationEffect.Kind.GROUND or _scene() == null or georeference == null or ecef.size() < 3:
		return
	var m := ShaderMaterial.new()
	m.shader = IRTwinShader.emitter()
	m.set_shader_parameter(&"temperature", 2500.0)
	m.set_shader_parameter(&"emissivity", 0.6)
	var sphere := SphereMesh.new()
	sphere.radius = maxf(size, 0.5)
	sphere.height = sphere.radius * 2.0
	var fireball := _part(sphere, m, Transform3D.IDENTITY, IRScene.TWIN_LAYER)
	fireball.name = "IRDetonation"
	add_child(fireball)
	_fireballs.append({"node": fireball, "material": m, "ecef": ecef.duplicate(), "born": IrisTime.steady()})
	_update_fireballs()


## Every place where something went off, whatever the floating origin did since: once the fireball is gone (DetonationEffect
## draws it), a residue as hot as it is by now (burning debris, heated ground). By IrisTime: the same on every channel.
func _update_fireballs() -> void:
	if _fireballs.is_empty():
		return
	var to_engine: Basis = georeference.get_tx_ecef_to_engine().basis
	var origin := PackedFloat64Array([georeference.get_ecef_x(), georeference.get_ecef_y(), georeference.get_ecef_z()])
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
		node.visible = age >= FIREBALL_SECONDS
		if node.visible:
			m.set_shader_parameter(&"temperature", lerpf(310.0, 650.0, pow(2.0, -10.0 * (age - FIREBALL_SECONDS) / RESIDUE_SECONDS)))
			m.set_shader_parameter(&"emissivity", 0.9)
		node.global_transform = Transform3D(Basis.from_scale(Vector3.ONE * size),
				to_engine * Vector3(e[0] - origin[0], e[1] - origin[1], e[2] - origin[2]))
