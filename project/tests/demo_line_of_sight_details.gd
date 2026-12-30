extends "res://tests/demo_collisions.gd"
## Demo of what lines of sight answer besides the first hit, in debug mode, in the square of demo_collisions: this script
## publishes a car, a person behind it and three standing requests, as a host would, with its frame number (HostFrame):
##   over      over the car to the person: hit at the head, not at a box around the body
##   through   the same way lower, every surface: into the car and out of it, the person, and what comes after
##   building  into the building, every surface to its far side
## Iris draws them (white, red at each hit); the readout lists the answers with their heights above mean sea level.
##   godot --path project -s res://tests/demo_line_of_sight_details.gd --resolution 1600x900 -- [lat=] [lon=] [heading=] [shots=<dir>]

const PERSON := "LOS-PERSON"
const LINES := ["over", "through", "building"]

var _clock: SenHostFrame.HostFrameBase


func _place_camera(cam: GeoCamera) -> void:
	var at := _on_way(9.5, 0.3)
	var lla := CesiumGeoreference.ecef_to_lla(at[0], at[1], at[2])
	cam.set_lla(lla[0], lla[1], lla[2] + 2.4)
	_look_at(cam, _on_way(4.0, -0.3, 0.9))


func _publish_all() -> void:
	_clock = SenHostFrame.HostFrameBase.new("los_host_frame")
	_clock.publish(REQUEST_BUS)
	var type := {"entityKind": 1, "domain": 1, "countryCode": 198, "category": 81, "subcategory": 43, "specific": 0, "extra": 0}
	var car := SenRprPhysicalV20.GroundVehicleBase.new(CAR)
	car.publish(ENTITY_BUS, {"entityType": type, "alternateEntityType": type, "spatial": _spatial(4.5, -2.0),
		"entityIdentifier": {"federateIdentifier": {"siteID": 78, "applicationID": 78}, "entityNumber": 1}})
	_hosts.append(car)
	type = {"entityKind": 3, "domain": 1, "countryCode": 198, "category": 130, "subcategory": 0, "specific": 0, "extra": 0}
	var person := SenRprPhysicalV20.HumanBase.new(PERSON)
	person.publish(ENTITY_BUS, {"entityType": type, "alternateEntityType": type, "spatial": _spatial(4.5, 1.4),
		"entityIdentifier": {"federateIdentifier": {"siteID": 78, "applicationID": 78}, "entityNumber": 2}})
	_hosts.append(person)
	_line("over", _on_way(4.5, -5.0, 1.65), _on_way(4.5, 5.0, 1.65), false)
	_line("through", _on_way(4.5, -5.0, 1.15), _on_way(4.5, 5.0, 1.15), true)
	_line("building", _on_way(4.0, 3.2, 1.2), _on_way(-30.0, 3.2, 1.2), true)
	_answers = (root.get_node("Sen") as SenClient).open("SELECT ig_interface.LineOfSightResponse FROM %s"
			% IrisNodes.find(self, &"IgRequestManager").responses_bus)


func _line(request_name: String, from: PackedFloat64Array, to: PackedFloat64Array, all: bool) -> void:
	var r := SenLineOfSightRequests.LineOfSightSegmentRequestBase.new(request_name)
	r.sen_local.set_property("source", _earth(from))
	r.sen_local.set_property("destination", _earth(to))
	r.sen_local.set_property("materialMask", ALL)
	r.extended = true
	r.allSurfaces = all
	r.publish(REQUEST_BUS)
	_hosts.append(r)


static func _earth(e: PackedFloat64Array) -> Dictionary:
	var lla := CesiumGeoreference.ecef_to_lla(e[0], e[1], e[2])
	return {"key": 0, "value": {"position": {"lat": lla[0], "lon": lla[1], "alt": lla[2]}, "orientation": {"yaw": 0.0, "pitch": 0.0, "roll": 0.0}}}


func _update() -> void:
	pass


func _frame() -> void:
	_clock.frame += 1
	var lines := []
	for request_name: String in LINES:
		for answer in _answers.get_objects():
			if str(answer.get_property("requestName")) != request_name:
				continue
			lines.append("%s (host frame %s)" % [request_name, answer.get_property("answered").hostFrame])
			for h: Dictionary in answer.get_property("latestResponse"):
				if h.visible:
					lines.append("    free")
				else:
					lines.append("    %6.2f m  %-10s %-12s %6.1f m above the sea" % [h.range, h.entityCollided if h.entityCollided != null else "terrain",
						SenBasicTypes.Material_.find_key(int(h.material)), h.heightMeanSeaLevel])
	_readout.text = "\n".join(lines)


func _shots() -> Array:
	return [["lines", FAR]]
