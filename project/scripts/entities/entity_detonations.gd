class_name EntityDetonations
extends RefCounted
## The explosions of a host: the MunitionDetonation events of its munition event sources, shown by the BaseEntityManager.

var manager: BaseEntityManager
var _sources := {} # SenObject id -> base.MunitionEventSource proxy


func _init(entity_manager: BaseEntityManager) -> void:
	manager = entity_manager


func has_source(id: int) -> bool:
	return _sources.has(id)


## Shows a MunitionDetonation (the event's arguments as published): size and kind from the result code and the
## munition type (DetonationEffect.classify), the surface from the terrain under the point when it is loaded.
func show(location: Variant, result_code: int, munition_type: Variant) -> DetonationEffect:
	var loc: Dictionary = location.to_dict() if location is Object and location.has_method(&"to_dict") \
			else (location if location is Dictionary else {})
	var ecef := PackedFloat64Array([float(loc.get("x", 0.0)), float(loc.get("y", 0.0)), float(loc.get("z", 0.0))])
	if ecef[0] == 0.0 and ecef[1] == 0.0 and ecef[2] == 0.0:
		return null
	var mtype: Dictionary = munition_type.to_dict() if munition_type is Object and munition_type.has_method(&"to_dict") \
			else (munition_type if munition_type is Dictionary else {})
	var hat := INF
	var water := false
	var service := IrisNodes.hat_hot(manager.get_tree())
	if service != null:
		var lla := CesiumGeoreference.ecef_to_lla(ecef[0], ecef[1], ecef[2])
		var r := service.query_geodetic(lla[0], lla[1], lla[2])
		if r.valid and r.hat != null:
			hat = float(r.hat)
			water = r.material != null and int(r.material) == HatHotService.MaterialCode.water
	var c := DetonationEffect.classify(result_code, mtype, hat, manager.detonation_scale)
	var kind: int = c.kind
	if kind == DetonationEffect.Kind.GROUND and water:
		kind = DetonationEffect.Kind.WATER
	return manager.spawn_detonation(ecef, c.size, kind)


func add_source(obj: SenObject, proxy) -> void:
	if _sources.has(obj.id):
		return
	_sources[obj.id] = proxy
	proxy.munitionDetonation.connect(_on_munition_detonation)
	if manager.verbose:
		print("[BaseEntityManager] + munition event source %s" % obj.get_name())


func remove_source(id: int) -> void:
	var proxy = _sources.get(id)
	_sources.erase(id)
	if proxy != null and proxy.munitionDetonation.is_connected(_on_munition_detonation):
		proxy.munitionDetonation.disconnect(_on_munition_detonation)


func clear() -> void:
	for id in _sources.keys():
		remove_source(id)


func _on_munition_detonation(_parts: Array, location, result_code, _event_id, _firing: String, _velocity, _fuse,
		_munition: String, munition_type, _quantity: int, _rate: int, _relative, _target: String, _warhead) -> void:
	if manager.detonations_enabled and not manager.is_following():
		IrisProfiler.begin(&"Entities: detonations")
		show(location, int(result_code), munition_type)
		IrisProfiler.end()
