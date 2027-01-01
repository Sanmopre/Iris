class_name EntityWeatherLooks
extends Node
## Shows the weather on aircraft, ships and external vehicles (EntityWeather): a thin layer drawn over their own materials
## while there is something to show. Iris' own road vehicles have it in their materials (GroundVehicleDriver), people have none.

const OVERLAY := preload("entity_weather.gdshader")
## Nothing of it is seen from farther away than this (m), and water and dust from farther than NEAR.
const REACH := 8000.0
const NEAR := 400.0
## Entities looked at in a frame, and so each of them in turn.
const EACH_FRAME := 6
## Faster than this (m/s) an aircraft flies.
const FLYING := 45.0
const LEFT_OUT := ["rpr.Lifeform", "rpr.NonHuman", "rpr.Munition", "rpr.Expendables", "rpr.CulturalFeature"]

var manager: BaseEntityManager

var _material: ShaderMaterial
var _known := {} # instance id of the entity -> {weather, visual, meshes, at, ecef, shown}
var _next := 0
var _air: Atmosphere
var _ground: GroundWeather


func _ready() -> void:
	process_priority = IrisOrder.ENTITIES + 1
	GroundWeather.register_globals()
	_material = ShaderMaterial.new()
	_material.shader = OVERLAY
	_material.render_priority = -1


func _process(_delta: float) -> void:
	if _air == null:
		_air = get_tree().get_first_node_in_group(&"atmosphere") as Atmosphere
	if _ground == null:
		_ground = IrisNodes.find(get_tree(), &"GroundWeather") as GroundWeather
	var entities := manager.get_entities()
	if entities.is_empty():
		_known.clear()
		return
	for i in mini(EACH_FRAME, entities.size()):
		_next = (_next + 1) % entities.size()
		_look_at(entities[_next])
	if _known.size() > entities.size() + 32:
		for key in _known.keys():
			if not is_instance_id_valid(key):
				_known.erase(key)


## What lies on an entity, for tests; null: nothing is known of it.
func weather_of(entity: SenEntity) -> EntityWeather:
	return _known.get(entity.get_instance_id(), {}).get("weather")


func _look_at(entity: SenEntity) -> void:
	if not entity.has_spatial or entity.visual == null or EntityVisuals.lineage_matches(entity.lineage, LEFT_OUT):
		return
	if entity.behaviour is GroundVehicleDriver and (entity.behaviour as GroundVehicleDriver).model != null:
		return
	var key := entity.get_instance_id()
	if not _known.has(key):
		var most := 0.0 if entity.is_sen_class("rpr.SurfaceVessel") else (0.22 if entity.is_sen_class("rpr.Aircraft") else 0.7)
		_known[key] = {"weather": EntityWeather.new(entity.sen_object.get_name() if entity.sen_object != null else entity.name, most,
				clampf(manager.get_entity_bounds(entity).size.y, 1.0, 12.0)), "visual": null, "meshes": [], "at": EntityBehaviour.now, "ecef": entity.ecef.duplicate(), "shown": Vector4.ZERO}
	var own: Dictionary = _known[key]
	if own.visual != entity.visual:
		own.visual = entity.visual
		own.shown = Vector4.ZERO
		own.meshes = entity.visual.find_children("*", "MeshInstance3D", true, false).filter(func(m): return m.material_overlay == null)
		if entity.visual is MeshInstance3D and entity.visual.material_overlay == null:
			own.meshes.append(entity.visual)
	var dt: float = EntityBehaviour.now - own.at
	own.at = EntityBehaviour.now
	var ecef := entity.ecef
	var speed := 0.0
	if dt > 0.0:
		speed = Vector3(ecef[0] - own.ecef[0], ecef[1] - own.ecef[1], ecef[2] - own.ecef[2]).length() / dt
		if speed > 1500.0:
			speed = 0.0 # it jumped
	own.ecef = ecef.duplicate()
	var far := entity.global_position.distance_to(EntityBehaviour.camera_position)
	var weather: EntityWeather = own.weather
	var flying := speed > FLYING and not entity.is_sen_class("rpr.GroundVehicle")
	var up := entity.global_basis.y
	weather.advance(clampf(dt, 0.0, 5.0), _ground, _air, entity.get_lla(), speed, "", entity.global_position if far < NEAR else Vector3(NAN, 0, 0), up, flying)
	var near := 1.0 - smoothstep(NEAR * 0.7, NEAR, far)
	var look := Vector4.ZERO
	if manager.weather_on_entities and far < REACH:
		look = Vector4(snappedf(weather.wet * near, 0.02), snappedf(weather.rain * near, 0.1), snappedf(clampf(weather.dust * manager.dirt, 0.0, 1.0) * near, 0.02), snappedf(weather.snow, 0.001))
		if maxf(look.x, look.z) < 0.03 and look.w < 0.002:
			look = Vector4.ZERO
	if look == own.shown:
		return
	own.shown = look
	for mesh in own.meshes:
		if is_instance_valid(mesh):
			mesh.material_overlay = _material if look != Vector4.ZERO else null
			if look != Vector4.ZERO:
				mesh.set_instance_shader_parameter(&"lying", look)
