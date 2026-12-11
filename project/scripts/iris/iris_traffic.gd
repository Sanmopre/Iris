class_name IrisTraffic
## Visual-only car and pedestrian traffic on the tileset's roads (godot_twin's optional twin_traffic module, SUMO).
##
## Two ways to use it:
##   - the debug panel's Traffic page (F3): enable, centre on the camera, radius, densities, status;
##   - sen_configuration.yaml, `traffic` (absent or enabled: false: off at start):
##       enabled            true / false
##       latitude, longitude, radius   the circle cars and pedestrians stay in (degrees, metres; radius 1500 if absent)
##       density            low | mid | high (default mid), or the numbers:
##       carDensity         cars per km of lane          (mid: 6)
##       pedestrianDensity  people per km of walkway     (mid: 10)
##       maxCars, maxPedestrians   caps (3000, 2000)
## Without the module (addons/twin_traffic missing or not built) the section is ignored with a warning and the panel
## has no Traffic page. The network is built from the tileset's roads layer the first time an area is used (seconds;
## cached in user://twin_traffic, offline) and SUMO runs in real time on a worker thread.

const DENSITIES := {"low": [3.0, 5.0], "mid": [6.0, 10.0], "high": [12.0, 20.0]}
const DEFAULT_RADIUS := 1500.0

## The scene's traffic node (one per process: libsumo runs one simulation at a time).
static var _node: Node


## True when the twin_traffic module is installed.
static func available() -> bool:
	return ClassDB.class_exists(&"TrafficSimulation")


## Why traffic cannot run with this tileset ("" if it can).
static func tileset_problem(tileset_path: String) -> String:
	if tileset_path.is_empty():
		return "no tileset (sen_configuration.yaml: tileset)"
	if tileset_path.contains("://"):
		return "the tileset must be a local file, not a URL"
	return ""


## The scene's traffic node, made (disabled, added next to `georeference` at the end of the frame) if there is none.
## Null without the module or with a tileset it cannot use.
static func get_or_create(georeference: Node, tileset_path: String) -> Node:
	if is_instance_valid(_node) and not _node.is_queued_for_deletion():
		return _node
	if not available() or georeference == null or not tileset_problem(tileset_path).is_empty():
		return null
	var traffic: Node = ClassDB.instantiate(&"TrafficSimulation")
	traffic.name = &"Traffic"
	traffic.set("tileset_path", tileset_path)
	georeference.get_parent().add_child.call_deferred(traffic)
	traffic.ready.connect(func() -> void: traffic.set("georeference", traffic.get_path_to(georeference)), CONNECT_ONE_SHOT)
	traffic.connect(&"network_ready", func(stats: Dictionary) -> void:
		print("IrisTraffic: network %s (%d edges, %.1f km, %d signals%s)" % [stats.get("net", ""), stats.get("edges", 0),
				stats.get("km", 0.0), stats.get("signals", 0), ", cached" if stats.get("cached", false) else ""]))
	traffic.connect(&"network_failed", func(reason: String) -> void: push_warning("IrisTraffic: " + reason))
	_node = traffic
	return traffic


## Starts traffic next to `georeference` if the configuration enables it. Returns the node, or null.
static func attach(georeference: Node, section: Variant, tileset_path: String) -> Node:
	if not section is Dictionary or not _flag(section.get("enabled", false)):
		return null
	if not available():
		push_warning("IrisTraffic: traffic is enabled but the twin_traffic module is not installed (addons/twin_traffic)")
		return null
	var problem := tileset_problem(tileset_path)
	if not problem.is_empty():
		push_warning("IrisTraffic: no traffic: " + problem)
		return null
	var traffic := get_or_create(georeference, tileset_path)
	configure(traffic, section)
	traffic.set("enabled", true)
	return traffic


## Applies a `traffic` section (values may be strings: Sen's YAML loader does not type them).
static func configure(traffic: Node, section: Dictionary) -> void:
	set_density(traffic, str(section.get("density", "mid")))
	if section.has("carDensity"):
		traffic.set("car_density", float(section["carDensity"]))
	if section.has("pedestrianDensity"):
		traffic.set("pedestrian_density", float(section["pedestrianDensity"]))
	if section.has("maxCars"):
		traffic.set("max_cars", int(section["maxCars"]))
	if section.has("maxPedestrians"):
		traffic.set("max_pedestrians", int(section["maxPedestrians"]))
	if section.has("latitude") and section.has("longitude"):
		traffic.call(&"set_area", float(section["latitude"]), float(section["longitude"]),
				float(section.get("radius", DEFAULT_RADIUS)))


## low | mid | high (anything else: mid).
static func set_density(traffic: Node, preset: String) -> void:
	var values: Array = DENSITIES.get(preset.strip_edges().to_lower(), DENSITIES["mid"])
	traffic.set("car_density", values[0])
	traffic.set("pedestrian_density", values[1])


## The preset the densities match, or "custom".
static func density_name(traffic: Node) -> String:
	for preset in DENSITIES:
		if is_equal_approx(traffic.get("car_density"), DENSITIES[preset][0]) \
				and is_equal_approx(traffic.get("pedestrian_density"), DENSITIES[preset][1]):
			return preset
	return "custom"


## Moves the circle under `camera` (any Camera3D of the scene), keeping the radius unless one is given. The network
## of the new area is built (or taken from the cache) and the traffic restarts there.
static func centre_on_camera(traffic: Node, georeference: Node, camera: Camera3D, radius := -1.0) -> void:
	var lla := engine_to_lla(georeference, camera.global_position)
	traffic.call(&"set_area", lla.x, lla.y, radius if radius > 0.0 else float(traffic.get("radius")))


## An engine-frame position as (latitude, longitude, height) in degrees and metres.
static func engine_to_lla(georeference: Node, position: Vector3) -> Vector3:
	var to_ecef: Basis = georeference.get_tx_ecef_to_engine().basis.inverse()
	var offset := to_ecef * position
	var ecef := Vector3(offset.x + georeference.get_ecef_x(), offset.y + georeference.get_ecef_y(),
			offset.z + georeference.get_ecef_z())
	return georeference.ecef_to_lat_lon_alt_deg(ecef)


## One line for the panel: what the traffic is doing.
static func describe(traffic: Node) -> String:
	var st: Dictionary = traffic.call(&"get_status")
	match str(st.get("state", "")):
		"disabled":
			return "off"
		"idle", "building":
			return "building the road network..."
		"failed":
			return "failed: %s" % st.get("error", "")
	if str(st.get("engine", "")) != "running":
		return "starting SUMO..."
	return "%d / %d cars, %d / %d people, %d + %d drawn, step %.0f ms" % [st.get("cars", 0), st.get("target_cars", 0),
			st.get("pedestrians", 0), st.get("target_pedestrians", 0), st.get("drawn_cars", 0),
			st.get("drawn_pedestrians", 0), st.get("step_ms", 0.0)]


static func _flag(value: Variant) -> bool:
	if value is bool:
		return value
	return str(value).strip_edges().to_lower() in ["true", "yes", "1", "on"]
