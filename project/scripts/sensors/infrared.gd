class_name Infrared
extends Node
## Fake infrared for Iris' cameras (see ThermalEffect for how the thermal image is made). With the iris_ir module
## installed, IrisIr makes the thermal images (physical) and takes F6 and the views with an iris.InfraredSensor: this stays as
## the fallback without it.
##
## - make_thermal(camera) turns any Camera3D into a thermal camera: its own compositor (the scene's effects
##   except the visible aerial perspective, then a ThermalEffect), a copy of the environment with a linear
##   tonemap, and the heat markers' layer. restore(camera) undoes it. IgView does this for views whose
##   sensorObject is an iris.InfraredSensor; `toggle_key` (F6) does it for the free-fly GeoCamera. An EO camera (IrisEo) on the same
##   camera is switched off first.
## - Every entity gets heat markers by class (`signatures`): meshes drawn only by thermal cameras (LAYER, taken
##   out of every other camera's cull mask), unshaded, carrying their temperature: the skin, a hot engine
##   with its exhaust plume, very hot flares...
## - Sun direction and daylight (from the Sun light) go to every thermal camera each frame.

## Render layer of the heat markers (layer 20): only thermal cameras draw it.
const LAYER := 1 << 19
## Render layer of annotations (entity labels; layer 19): thermal cameras do not draw it.
const ANNOTATION_LAYER := 1 << 18

## Solid heat marker: the entity's own shape (pushed out a little so it covers it), dimmer at grazing angles
## (emissivity falls off there).
const MARKER_SHADER := """
shader_type spatial;
render_mode unshaded, fog_disabled, shadows_disabled, cull_back;
uniform float heat = 0.5;
uniform float inflate = 0.0;
void vertex() {
	VERTEX += NORMAL * inflate;
}
void fragment() {
	float h = heat * mix(0.82, 1.0, clamp(dot(NORMAL, VIEW), 0.0, 1.0));
	ALBEDO = vec3(h * %.1f, 0.0, %.1f);
}
"""
## Exhaust plume: a cone along the cylinder's Y (turned backwards) from the nozzle, hottest and densest there,
## thinning out along its length. Additive and in green only: ThermalEffect adds it to the temperature behind.
const PLUME_SHADER := """
shader_type spatial;
render_mode unshaded, fog_disabled, shadows_disabled, cull_disabled, depth_draw_never, blend_add;
uniform float heat = 0.8;
uniform float plume_length = 10.0;
varying float along;
void vertex() {
	along = clamp(0.5 - VERTEX.y / plume_length, 0.0, 1.0); // the cylinder's top (+Y) is at the nozzle
}
void fragment() {
	float edge = smoothstep(0.0, 0.6, abs(dot(NORMAL, VIEW)));
	float density = pow(1.0 - along, 1.6) * mix(0.3, 0.55, edge); // two faces overlap: about half each
	ALBEDO = vec3(0.0, density * heat * mix(1.0, 0.55, along) * %.1f, 0.0);
}
"""

@export var sun_light: DirectionalLight3D
## For the scene's illuminance and exposure (optional: found in the tree).
@export var atmosphere: Atmosphere
@export var world_environment: WorldEnvironment
@export var entity_manager: BaseEntityManager
@export var geo_camera: GeoCamera
## Toggles the free-fly GeoCamera between visible and thermal.
@export var toggle_key := KEY_F6
## Polarity of new thermal cameras.
@export var black_hot := false
## Heat signature by class (most specific class of the entity first). Temperatures 0 (cold) .. 1 (hot).
##   skin:    the entity's own meshes (else a box of its size), or a sphere of `radius` metres
##   engine:  hot nozzle at `engine_at` (fractions of the size: x right, y up, z back), `engine_size` (fraction)
##   plume:   exhaust cone behind the engine, fading out over `plume_length` (fraction of the size)
@export var signatures: Dictionary[String, Dictionary] = {
	"rpr.Aircraft": {"skin": 0.55, "engine": 1.0, "engine_at": Vector3(0.0, 0.0, 0.42), "engine_size": 0.28,
			"plume": 0.78, "plume_length": 1.2},
	"rpr.GroundVehicle": {"skin": 0.5, "engine": 0.85, "engine_at": Vector3(0.0, 0.1, 0.35), "engine_size": 0.35},
	"rpr.SurfaceVessel": {"skin": 0.42, "engine": 0.8, "engine_at": Vector3(0.0, 0.45, 0.1), "engine_size": 0.18},
	"rpr.Lifeform": {"skin": 0.75},
	"rpr.Munition": {"skin": 0.85},
	"rpr.Expendables": {"skin": 1.0, "radius": 2.0},
}
@export var default_signature := {"skin": 0.5}
@export var verbose := true

var _effects := {} # Camera3D -> ThermalEffect
var _shader: Shader
var _plume_shader: Shader


static func find(tree: SceneTree) -> Infrared:
	return tree.get_first_node_in_group(&"infrared") as Infrared if tree != null else null


func _ready() -> void:
	add_to_group(&"infrared")
	_shader = Shader.new()
	_shader.code = MARKER_SHADER % [ThermalEffect.MARKER, ThermalEffect.MARKER]
	_plume_shader = Shader.new()
	_plume_shader.code = PLUME_SHADER % ThermalEffect.MARKER
	if atmosphere == null:
		for node in get_tree().root.find_children("*", "Node", true, false):
			if node is Atmosphere:
				atmosphere = node
				break
	if world_environment == null:
		world_environment = _find_type(get_tree().root, "WorldEnvironment") as WorldEnvironment
	if entity_manager == null:
		for node in get_tree().root.find_children("*", "Node3D", true, false):
			if node is BaseEntityManager:
				entity_manager = node
				break
	if geo_camera == null:
		for node in get_tree().root.find_children("*", "Camera3D", true, false):
			if node is GeoCamera:
				geo_camera = node
				break
	# Heat markers only for thermal cameras
	for node in get_tree().root.find_children("*", "Camera3D", true, false):
		_on_node_added(node)
	get_tree().node_added.connect(_on_node_added)
	if entity_manager != null:
		entity_manager.entity_added.connect(add_signature)
		for entity in entity_manager.get_entities():
			add_signature(entity)


func _on_node_added(node: Node) -> void:
	if node is Camera3D and not node.has_meta(&"thermal"):
		node.cull_mask &= ~LAYER


## Makes `camera` a thermal camera. Returns its ThermalEffect (sensor settings: gain, level, polarity...).
func make_thermal(camera: Camera3D) -> ThermalEffect:
	if _effects.has(camera):
		return _effects[camera]
	var eo := IrisEo.find(get_tree())
	if eo != null:
		eo.set_eo(camera, false) # EO and thermal exclude each other
	var ir := IrisIr.find(get_tree())
	if ir != null:
		ir.set_ir(camera, false)
	camera.set_meta(&"thermal", true)
	camera.cull_mask = (camera.cull_mask | LAYER) & ~ANNOTATION_LAYER
	var effect := ThermalEffect.new()
	effect.black_hot = black_hot
	var chain: Array[CompositorEffect] = []
	if world_environment != null and world_environment.compositor != null:
		for e in world_environment.compositor.compositor_effects:
			if e != null and not e is AerialPerspectiveEffect: # the thermal effect has its own air
				chain.append(e)
	chain.append(effect)
	var compositor := Compositor.new()
	compositor.compositor_effects = chain
	camera.compositor = compositor
	if world_environment != null and world_environment.environment != null:
		var env := world_environment.environment.duplicate() as Environment
		env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
		env.tonemap_exposure = 1.0
		env.glow_enabled = false
		env.adjustment_enabled = false
		env.ssao_enabled = false
		env.ssil_enabled = false
		env.fog_enabled = false
		env.volumetric_fog_enabled = false
		camera.environment = env
	camera.attributes = CameraAttributesPractical.new()
	_update_effect(effect)
	_effects[camera] = effect
	return effect


## Back to a visible camera.
func restore(camera: Camera3D) -> void:
	if not _effects.has(camera):
		return
	_effects.erase(camera)
	camera.remove_meta(&"thermal")
	camera.cull_mask = (camera.cull_mask & ~LAYER) | ANNOTATION_LAYER
	camera.compositor = null
	camera.environment = null
	camera.attributes = null


func is_thermal(camera: Camera3D) -> bool:
	return _effects.has(camera)


func get_effect(camera: Camera3D) -> ThermalEffect:
	return _effects.get(camera)


func _process(_delta: float) -> void:
	for camera in _effects.keys():
		if not is_instance_valid(camera):
			_effects.erase(camera)
			continue
		_update_effect(_effects[camera])


func _update_effect(effect: ThermalEffect) -> void:
	if sun_light == null:
		return
	var to_sun := sun_light.global_transform.basis.z.normalized()
	effect.sun_direction = to_sun
	# The engine frame is local-level at the origin: +Y is up near the cameras
	effect.daylight = smoothstep(-0.05, 0.25, to_sun.y) if sun_light.visible else 0.0
	if atmosphere != null:
		effect.white_luminance = atmosphere.scene_illuminance_lux * atmosphere.exposure / PI


## Heat markers for an entity, by its class (BaseEntityManager.entity_added).
func add_signature(entity: SenEntity) -> void:
	if entity.has_node(^"Heat"):
		return
	var sig: Dictionary = default_signature
	for qualified_class in entity.lineage:
		if signatures.has(qualified_class):
			sig = signatures[qualified_class]
			break
	var size := entity_manager.get_entity_size(entity) if entity_manager != null else 10.0
	var root := Node3D.new()
	root.name = "Heat"
	entity.add_child(root)
	var skin := float(sig.get("skin", 0.5))
	var shells := 0
	if sig.has("radius"):
		var sphere := SphereMesh.new()
		sphere.radius = float(sig.radius)
		sphere.height = 2.0 * float(sig.radius)
		sphere.radial_segments = 12
		sphere.rings = 6
		root.add_child(_marker(sphere, skin, Transform3D.IDENTITY))
		shells = 1
	elif entity.visual != null:
		# The entity's own shape: a copy of each of its meshes, drawn with the skin's temperature
		var meshes: Array[Node] = entity.visual.find_children("*", "MeshInstance3D", true, false)
		meshes.append(entity.visual)
		for mesh_instance in meshes:
			if mesh_instance is MeshInstance3D and mesh_instance.mesh != null:
				var at := _relative(entity, mesh_instance)
				root.add_child(_marker(mesh_instance.mesh, skin, at, size * 0.004))
				shells += 1
	if shells == 0:
		root.add_child(_marker(_box(Vector3.ONE * size), skin, Transform3D.IDENTITY))
	if sig.has("engine"):
		var at: Vector3 = sig.get("engine_at", Vector3(0, 0, 0.45)) * size
		var engine_size: float = float(sig.get("engine_size", 0.25)) * size
		var nozzle := SphereMesh.new()
		nozzle.radius = engine_size * 0.5
		nozzle.height = engine_size
		nozzle.radial_segments = 16
		nozzle.rings = 8
		root.add_child(_marker(nozzle, float(sig.engine), Transform3D(Basis(), at)))
		if sig.has("plume"):
			var length: float = float(sig.get("plume_length", 1.0)) * size
			var cone := CylinderMesh.new()
			cone.top_radius = engine_size * 0.35
			cone.bottom_radius = engine_size * 0.9
			cone.height = length
			cone.radial_segments = 16
			cone.cap_top = false
			cone.cap_bottom = false
			var plume := MeshInstance3D.new()
			plume.name = "Plume"
			plume.mesh = cone
			# Cylinder along Y, turned to +Z: its narrow top at the nozzle
			plume.transform = Transform3D(Basis(Vector3.RIGHT, -PI / 2.0), at + Vector3(0, 0, length * 0.5))
			plume.layers = LAYER
			plume.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var material := ShaderMaterial.new()
			material.shader = _plume_shader
			material.set_shader_parameter(&"heat", float(sig.plume))
			material.set_shader_parameter(&"plume_length", length)
			plume.material_override = material
			root.add_child(plume)


static func _relative(entity: Node3D, node: Node3D) -> Transform3D:
	var t := Transform3D.IDENTITY
	var n: Node = node
	while n != null and n != entity:
		if n is Node3D:
			t = (n as Node3D).transform * t
		n = n.get_parent()
	return t


func _box(size: Vector3) -> BoxMesh:
	var box := BoxMesh.new()
	box.size = size
	return box


func _marker(mesh: Mesh, heat: float, at: Transform3D, inflate := 0.0) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = mesh
	m.transform = at
	m.layers = LAYER
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := ShaderMaterial.new()
	material.shader = _shader
	material.set_shader_parameter(&"heat", heat)
	material.set_shader_parameter(&"inflate", inflate)
	m.material_override = material
	return m


func _unhandled_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo or event.keycode != toggle_key:
		return
	if geo_camera == null:
		return
	if is_thermal(geo_camera):
		restore(geo_camera)
	else:
		make_thermal(geo_camera)
	if verbose:
		print("[Infrared] free-fly camera: %s" % ("thermal" if is_thermal(geo_camera) else "visible"))


static func _find_type(node: Node, type_name: String) -> Node:
	var found := node.find_children("*", type_name, true, false)
	return found[0] if not found.is_empty() else null
