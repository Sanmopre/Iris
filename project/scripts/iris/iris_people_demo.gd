class_name IrisPeopleDemo
extends IrisEffectsDemo
## People in front of the camera without any host: rpr.Human objects published by Iris itself on `iris.people` and shown like
## any others, to see what each attribute does. They walk, run, stand, aim, kneel, crawl, limp, surrender, and one comes down with a
## parachute. Start it with start(manager, camera, distance) (the debug panel's Effects page does); stop() takes them away.

const PEOPLE_BUS := "iris.people"
const Stance := SenRprEnumerationsV20.StanceCodeEnum32
const Weapon := SenRprEnumerationsV20.WeaponStateEnum32
const Damage := SenRprEnumerationsV20.DamageStatusEnum32

## Who is there: [name, DIS category, extra, x, y, speed, length, {attributes}]. x to the right of the camera's view, y ahead of it (m,
## from the centre). Those with a speed walk up and down a strip `length` long across the view (negative: along it).
const CAST: Array = [
	["WALK-1", 130, 0, -9.0, -2.0, 1.35, 20.0, {}],
	["WALK-2", 130, 0, 9.0, -0.5, 1.15, -22.0, {}],
	["WALK-3", 130, 0, 4.0, 2.0, 1.5, 24.0, {}],
	["WALK-4", 130, 0, -4.0, 6.5, 1.25, 18.0, {}],
	["WALK-5", 130, 0, 0.0, 9.0, 1.6, 26.0, {}],
	["WALK-6", 130, 160, -11.0, 3.0, 1.4, -24.0, {}],
	["WALK-7", 130, 60, 6.0, 11.0, 1.0, 16.0, {}],
	["WALK-8", 130, 0, -6.0, 12.5, 1.3, 20.0, {}],
	["CHILD", 130, 40, 2.0, 4.6, 1.2, 14.0, {}],
	["RUN-1", 130, 0, 0.0, 14.5, 3.4, 40.0, {"stanceCode": Stance.uprightRunning}],
	["RUN-2", 130, 100, 0.0, 16.5, 5.2, 50.0, {"stanceCode": Stance.uprightRunning}],
	["STAND-1", 130, 0, -3.0, 1.0, 0.0, 200.0, {}],
	["STAND-2", 130, 0, -2.2, 1.3, 0.0, -110.0, {}],
	["STAND-3", 130, 0, -2.7, 2.0, 0.0, 170.0, {}],
	["SQUAT", 130, 0, 0.2, 0.6, 0.0, 200.0, {"stanceCode": Stance.squatting}],
	["SURRENDER", 130, 60, 3.0, -1.4, 0.0, 190.0, {"stanceCode": Stance.surrender}],
	["LIMP", 130, 0, 5.0, 4.0, 0.7, 10.0, {"damageState": Damage.moderateDamage}],
	["DOWN", 130, 0, -0.8, 3.6, 0.0, 60.0, {"damageState": Damage.destroyed}],
	["POLICE", 50, 0, 1.6, -1.6, 0.0, 80.0, {"secondaryWeaponState": Weapon.firingPosition}],
	["MEDIC", 131, 0, -0.4, 2.8, 0.0, 330.0, {"stanceCode": Stance.kneeling}],
	["FIRE", 132, 0, 7.2, 1.0, 0.0, 215.0, {"flashLightsOn": true}],
	["PATROL", 11, 0, -7.0, 8.0, 1.2, -14.0, {"primaryWeaponState": Weapon.deployed}],
	["AIM", 11, 0, -6.2, 0.4, 0.0, 120.0, {"primaryWeaponState": Weapon.firingPosition}],
	["KNEEL", 11, 0, -5.2, -1.0, 0.0, 120.0, {"primaryWeaponState": Weapon.firingPosition, "stanceCode": Stance.kneeling}],
	["PRONE", 11, 0, -3.6, -2.4, 0.0, 120.0, {"primaryWeaponState": Weapon.firingPosition, "stanceCode": Stance.prone}],
	["CRAWL", 11, 0, 2.0, 7.6, 0.5, 8.0, {"primaryWeaponState": Weapon.deployed, "stanceCode": Stance.crawling}],
	["CROUCH", 11, 0, 8.0, 7.6, 1.1, 10.0, {"primaryWeaponState": Weapon.stowed, "stanceCode": Stance.crouching}],
	["PARA", 30, 0, -9.0, 14.0, 0.0, 180.0, {"stanceCode": Stance.parachuting}],
]
## The parachutist: from how high (m), how fast (m/s), seconds on the ground before it starts again.
const DROP_HEIGHT := 45.0
const DROP_SPEED := 5.0
const DROP_REST := 6.0

## The people to show (CAST: one or two of everything they do).
var cast := CAST

var _heights_of := {} # name -> height over the centre where the person was last (m)


func _init() -> void:
	bus = PEOPLE_BUS


func _publish_scene(camera: Camera3D) -> void:
	_heights_of.clear()
	# x and y follow the camera's view
	if camera != null and manager != null:
		var ahead := manager.georeference.get_tx_ecef_to_engine().basis.inverse() * -camera.global_basis.z
		ahead -= _up * ahead.dot(_up)
		if ahead.length() > 0.05:
			_north = ahead.normalized()
			_east = _north.cross(_up)
	for person in cast:
		var object_name: String = "DEMO-" + person[0]
		var obj := SenRprPhysicalV20.HumanBase.new(object_name)
		var values := _static_values({"entityKind": 3, "domain": 1, "countryCode": 198, "category": person[1], "subcategory": 0,
				"specific": 0, "extra": person[2]}, object_name)
		values.merge(person[7])
		_objects[object_name] = obj
		_heights_of[object_name] = 0.0
		obj.publish(bus, values)


## On the ground `distance` metres ahead, looked for from the height of the camera: under trees and arcades, not on them.
func _ground_ahead(camera: Camera3D, distance: float) -> PackedFloat64Array:
	var service := IrisNodes.hat_hot(get_tree())
	if camera == null or manager == null or service == null:
		return super(camera, distance)
	var geo := manager.georeference
	var here := IrisFx.engine_to_ecef(geo, camera.global_position)
	var up := IrisFx.up_ecef(here)
	var ahead := geo.get_tx_ecef_to_engine().basis.inverse() * -camera.global_basis.z
	ahead -= up * ahead.dot(up)
	ahead = ahead.normalized() * distance if ahead.length() > 0.05 else Vector3.ZERO
	var over := PackedFloat64Array([here[0] + ahead.x, here[1] + ahead.y, here[2] + ahead.z])
	var hit := service.cast_ray(over, PackedFloat64Array([-up.x, -up.y, -up.z]), 0.0, 100.0)
	if hit.is_empty():
		return super(camera, distance)
	var ground := IrisFx.engine_to_ecef(geo, hit.position)
	return CesiumGeoreference.ecef_to_lla(ground[0], ground[1], ground[2])


func describe() -> String:
	return "%d people" % _objects.size() if _running else "stopped"


func _update(_dt: float) -> void:
	for person in cast:
		var object_name: String = "DEMO-" + person[0]
		var at := Vector3(person[3], person[4], 0.0)
		var velocity := Vector3.ZERO
		var facing := Vector3.ZERO
		if person[5] > 0.0:
			var walk := _strip(absf(person[6]), person[5], _t + float(hash(person[0]) % 60))
			var turned: bool = person[6] < 0.0
			var way: Vector3 = walk[0]
			facing = walk[1]
			at += Vector3(-way.y, way.x, 0.0) if turned else way
			if turned:
				facing = Vector3(-facing.y, facing.x, 0.0)
			velocity = facing * person[5]
		else:
			var heading := deg_to_rad(person[6])
			facing = Vector3(sin(heading), cos(heading), 0.0)
		at.z = _height(object_name, at)
		if person[0] == "PARA":
			var into := fmod(_t, DROP_HEIGHT / DROP_SPEED + DROP_REST)
			var left := maxf(DROP_HEIGHT - into * DROP_SPEED, 0.0)
			at.z += left
			if left > 0.0:
				velocity = Vector3(0.0, 0.0, -DROP_SPEED)
			_set_attribute(object_name, "stanceCode", Stance.parachuting if left > 0.0 else Stance.uprightStandingStill)
		_set_spatial(object_name, {"pos": at, "fwd": facing, "right": facing.cross(Vector3(0, 0, 1)), "vel": velocity})


## Up and down a strip along x with round ends: [position, direction].
static func _strip(length: float, speed: float, time: float) -> Array:
	var radius := 0.7
	var round_end := PI * radius
	var way := fposmod(time * speed, 2.0 * (length + round_end))
	var back := way >= length + round_end
	if back:
		way -= length + round_end
	var at := Vector3(way - length * 0.5, -radius, 0.0)
	var facing := Vector3(1, 0, 0)
	if way > length:
		var angle := (way - length) / radius
		at = Vector3(length * 0.5 + sin(angle) * radius, -cos(angle) * radius, 0.0)
		facing = Vector3(cos(angle), sin(angle), 0.0)
	return [-at, -facing] if back else [at, facing]


## Height of the ground under a person over the centre: from a little above where it stood, so that nobody climbs a tree or a roof.
func _height(object_name: String, local: Vector3) -> float:
	var service := IrisNodes.hat_hot(get_tree())
	var last: float = _heights_of[object_name]
	if service == null:
		return last
	var hit := service.cast_ray(_ecef(Vector3(local.x, local.y, last + 1.0)), PackedFloat64Array([-_up.x, -_up.y, -_up.z]), 0.0, 3.0)
	if hit.is_empty():
		return last
	var ground := IrisFx.engine_to_ecef(manager.georeference, hit.position)
	var height := Vector3(ground[0] - _centre[0], ground[1] - _centre[1], ground[2] - _centre[2]).dot(_up)
	if height > last - 0.6: # deeper: through a gap in the ground
		_heights_of[object_name] = height
	return _heights_of[object_name]
