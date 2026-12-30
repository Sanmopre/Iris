extends "res://tests/demo_hat_hot.gd"
## Demo of the line of sight requests in debug mode, at the same spot as demo_hat_hot.gd: the F-16 held still
## 14 m above runway 36L at Madrid-Barajas, turning, pitching and rolling in place, an F-18 held still 60 m north of
## it, and four persistent requests this script publishes as a host would (on ig.env), answered by Iris every frame
## in LineOfSightResponse objects:
##   los_f16_down    LineOfSightVectorRequest from the F-16, 50 degrees below its nose, up to 200 m: sweeps the
##                   runway as the aircraft tumbles (answers in the F-16's axes)
##   los_f16_ahead   LineOfSightVectorRequest from the F-16 along its nose, up to 400 m
##   los_observer    LineOfSightSegmentRequest from a point 120 m north, 8 m above the runway, to the F-16: the
##                   F-18 stands in the way
##   los_scan        LineOfSightVectorRequest from a point 150 m west, 12 m above the runway, its azimuth swept by
##                   this script every frame between 20 and 160 degrees (crosses both aircraft)
## Debug mode is on: Iris draws each source (green), ray (white) and hit (red); the readout lists the answers as
## the response objects carry them.
##   godot --path project -s res://tests/demo_line_of_sight.gd --resolution 1600x900 -- [lat=<deg>] [lon=<deg>]

const TARGET := "TARGET-F18"
const ALL := {"object": true, "building": true, "biomeTree": true, "biomeBush": true, "solidGround": true,
	"water": true, "particle": true, "dynamicObject": true, "streamedObject": true, "softGround": true}

var _target: SenRprPhysicalV20.AircraftBase
var _requests: Array[SenLocalObjectBase] = [] # kept while the demo runs
var _responses: SenSubscription
var _scan: SenLineOfSightRequests.LineOfSightVectorRequestBase


## Further back and higher than demo_hat_hot: the observer (north) and the scan's source (west) in view.
func _camera_offset() -> Vector3:
	return Vector3(40.0, -60.0, 14.0)


func _start_requests(main: Node, _service: HatHotService, lat: float, lon: float, ground: float) -> void:
	var lat_m := 111000.0
	var lon_m := 111000.0 * cos(deg_to_rad(lat))
	# The F-18, level, heading east, 60 m north of the F-16 and 11 m above the runway
	_target = SenRprPhysicalV20.AircraftBase.new(TARGET)
	var bytes := []
	for c in TARGET.to_ascii_buffer():
		bytes.append(c)
	_target.publish(ENTITY_BUS, {
		"entityType": IrisEffectsDemo.F18,
		"alternateEntityType": IrisEffectsDemo.F18,
		"entityIdentifier": {"federateIdentifier": {"siteID": 78, "applicationID": 78}, "entityNumber": 2},
		"marking": {"markingEncodingType": 1, "markingData": bytes},
	})
	var t_ecef := CesiumGeoreference.lla_to_ecef(lat + 60.0 / lat_m, lon, ground + 11.0)
	_target.spatial = {"key": 1, "type": "", "value": {
		"isFrozen": false,
		"worldLocation": {"x": t_ecef[0], "y": t_ecef[1], "z": t_ecef[2]},
		"orientation": IrisEffectsDemo._orientation(_east, -_north, -_up),
		"velocityVector": {"xVelocity": 0.0, "yVelocity": 0.0, "zVelocity": 0.0},
	}}

	var f16 := {"key": 1, "value": {"name": ENTITY, "offset": {"x": 0.0, "y": 0.0, "z": 0.0}}}
	_vector("los_f16_down", f16, 0.0, -50.0, 200.0, SenBasicTypes.CoordinateSystemType.entity)
	_vector("los_f16_ahead", f16, 0.0, 0.0, 400.0, SenBasicTypes.CoordinateSystemType.geodetic)
	var segment := SenLineOfSightRequests.LineOfSightSegmentRequestBase.new("los_observer")
	segment.sen_local.set_property("source", _geo(lat + 120.0 / lat_m, lon, ground + 8.0))
	segment.sen_local.set_property("destination", f16)
	_publish(segment, SenBasicTypes.CoordinateSystemType.geodetic)
	_scan = _vector("los_scan", _geo(lat, lon - 150.0 / lon_m, ground + 12.0), 20.0, 0.0, 400.0,
		SenBasicTypes.CoordinateSystemType.geodetic)

	var requests: Node = main.find_children("*", "IgRequestManager", true, false)[0]
	var sen := root.get_node("Sen") as SenClient
	_responses = sen.open("SELECT ig_interface.LineOfSightResponse FROM %s" % requests.responses_bus)


func _vector(request_name: String, source: Dictionary, azimuth: float, elevation: float, max_range: float,
		coordinates: int) -> SenLineOfSightRequests.LineOfSightVectorRequestBase:
	var r := SenLineOfSightRequests.LineOfSightVectorRequestBase.new(request_name)
	r.sen_local.set_property("source", source)
	r.sen_local.set_property("azimuth", azimuth)
	r.sen_local.set_property("elevation", elevation)
	r.sen_local.set_property("minRange", 0.0)
	r.sen_local.set_property("maxRange", max_range)
	_publish(r, coordinates)
	return r


func _publish(r: SenLocalObjectBase, coordinates: int) -> void:
	r.sen_local.set_property("materialMask", ALL)
	r.sen_local.set_property("responseCoordinateSystem", coordinates)
	r.sen_local.set_property("extended", true)
	r.sen_local.set_property("updatePeriod", 1)
	r.publish(REQUEST_BUS)
	_requests.append(r)


func _frame() -> void:
	if _scan != null:
		_scan.sen_local.set_property("azimuth", 90.0 + 70.0 * sin(_t * 0.5))
	if _responses == null or _readout == null:
		return
	var by_name := {}
	for obj in _responses.get_objects():
		by_name[str(obj.get_property("requestName"))] = obj.get_property("latestResponse")
	var lines := ["Line of sight requests (LineOfSightResponse objects, every frame)",
		"green: source   white: ray   red: hit", ""]
	for request_name in ["los_f16_down", "los_f16_ahead", "los_observer", "los_scan"]:
		var answer: Array = by_name.get(request_name, [])
		lines.append("%-14s %s" % [request_name, _describe(answer)])
	_readout.text = "\n".join(lines)


static func _describe(answer: Array) -> String:
	if answer.is_empty():
		return "-"
	if answer.size() == 1 and answer[0].get("visible", false):
		return "clear"
	var hits := []
	for h in answer:
		var what = h.get("entityCollided")
		hits.append("%s %.1f m" % [what if what != null else "terrain", float(h.get("range", 0.0))])
	return "blocked: " + ", ".join(hits)


## No HAT/HOT readout here.
func _on_queried(_key: String, _result: HatHotResult) -> void:
	pass


static func _geo(lat: float, lon: float, alt: float) -> Dictionary:
	return {"key": 0, "value": {"position": {"lat": lat, "lon": lon, "alt": alt},
		"orientation": {"yaw": 0.0, "pitch": 0.0, "roll": 0.0}}}
