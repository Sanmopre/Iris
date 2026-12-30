class_name IgAirportManager
extends Node
## Publishes Iris' ig_interface.AirportManager on Sen ("airport_manager" on the publish bus): what hosts need to know
## about airports to take off, to land and to place aircraft (see ig_interface/airports.stl).
##
## The airports come from AirportDatabase, with an `airports.json` in the configuration folder on top. The heights of a
## runway are measured on the terrain shown (HatHotService) when it lies below all of it; else the published ones are
## given. Once measured, a runway keeps its heights when the views look elsewhere. `currentAirports` follows
## the views (the free camera and the host's), once a second; whether each of them is on terrain is asked a runway per frame.

## Metres along a runway between two measured heights, at least (a profile has at most 33 of them).
const SPACING := 100.0
const MOST_HEIGHTS := 33
## Terrain that is this much (m) higher or lower than the published height is not the runway: a far tile, or a mistake.
const PLAUSIBLE := 60.0
## AirportSummaryList holds at most these.
const MOST_AIRPORTS := 64

@export var hat_hot_service: HatHotService
@export var geo_camera: GeoViewCamera
@export var view_manager: IgViewManager
@export var object_name := "airport_manager"
## "" = IrisConfig's publish bus.
@export var bus := ""
## Metres around the views (AirportManager.currentRange).
@export var current_range := 100000.0
## The user's own airports ("" = airports.json in the configuration folder).
@export var extra_file := ""
@export var verbose := true

## Emitted when the AirportManager is on the bus (or could not be published).
signal ready_on_bus
signal publish_failed(error: String)

var database: AirportDatabase
var _impl: _Impl
var _loading := -1
var _wait := 0.0
var _last_current := []
## Airports whose terrain was looked for (index -> it is there), and the runways still to look at: [index, record].
var _on_terrain := {}
var _to_check := []
var _missing := {} # index: a runway without terrain, in this round
## The last heights measured along each runway, by its record in the database.
var _measured := {}


func _ready() -> void:
	var config := get_node_or_null(^"/root/IrisConfig")
	if bus.is_empty():
		bus = IrisNodes.publish_bus()
	if extra_file.is_empty() and config != null and not config.config_dir.is_empty():
		extra_file = config.config_dir.path_join("airports.json")
	# Some 4 MB of JSON: not on the main thread
	_loading = WorkerThreadPool.add_task(_load)


func _exit_tree() -> void:
	if _loading >= 0:
		WorkerThreadPool.wait_for_task_completion(_loading)
		_loading = -1
	if _impl != null:
		_impl.unpublish()


## The AirportManager object, null until it is published.
func get_object() -> SenLocalObjectBase:
	return _impl


func _load() -> void:
	var loaded := AirportDatabase.new()
	var error := loaded.load_files(extra_file)
	_loaded.call_deferred(loaded, error)


func _loaded(loaded: AirportDatabase, error: String) -> void:
	if _loading < 0:
		return
	WorkerThreadPool.wait_for_task_completion(_loading)
	_loading = -1
	if not error.is_empty():
		push_error("IgAirportManager: %s" % error)
	database = loaded
	_impl = _Impl.new(object_name)
	_impl.owner_node = weakref(self)
	_impl.sen_local.set_property(&"currentRange", current_range)
	_impl.published.connect(func():
		if verbose:
			print("[IgAirportManager] published %s on %s, %d airports" % [object_name, bus, database.airports.size()])
		ready_on_bus.emit())
	_impl.publish_failed.connect(func(e):
		push_error("IgAirportManager: cannot publish %s on %s: %s" % [object_name, bus, e])
		publish_failed.emit(e))
	_impl.publish(bus, {"airportCount": database.airports.size(), "source": database.source})


func _process(delta: float) -> void:
	if _impl == null:
		return
	_check_next()
	_wait -= delta
	if _wait > 0.0:
		return
	_wait = 1.0
	update_current()


# -------------------------------------------------------------------------------------------------
# Answers

## Sets currentAirports: the airports around what the views show.
func update_current() -> void:
	var nearest := {}  # index -> metres
	var distance := clampf(_impl.currentRange, 0.0, 1000000.0)
	for at in _view_positions():
		for found in database.around(at[0], at[1], distance):
			nearest[found[1]] = minf(found[0], nearest.get(found[1], INF))
	var list := []
	for i in nearest:
		list.append([nearest[i], i])
	list.sort_custom(func(a, b): return a[0] < b[0])
	if _to_check.is_empty():
		_look_again(list)
	var summaries := []
	for found in list.slice(0, MOST_AIRPORTS):
		var summary := _summary(found[1], snappedf(found[0], 100.0), _on_terrain.get(found[1], false))  # moves with the camera: not at every metre
		summaries.append(summary)
	if summaries != _last_current:
		_last_current = summaries
		_impl.sen_local.set_property(&"currentAirports", summaries)


## A new round over the airports of the list: their runways, the nearest airport's first.
func _look_again(list: Array) -> void:
	var kept := {}
	for found in list.slice(0, MOST_AIRPORTS):
		var i: int = found[1]
		if _on_terrain.has(i):
			kept[i] = _on_terrain[i]
		for r in database.airports[i].runways:
			_to_check.append([i, r])
	_on_terrain = kept
	_missing.clear()


## Asks for the terrain of one runway: three rays. An airport is on terrain once all of its runways were found.
func _check_next() -> void:
	if _to_check.is_empty():
		return
	var next: Array = _to_check.pop_front()
	var i: int = next[0]
	if not _missing.has(i) and _measure(next[1], 3).is_empty():
		_missing[i] = true
	if _to_check.is_empty() or _to_check[0][0] != i:
		_on_terrain[i] = not _missing.has(i)


## ig_interface.Airport as a dictionary, or null.
func get_airport(code: String) -> Variant:
	var i := database.find(code)
	if i < 0:
		return null
	var a := database.airports[i]
	var runways := []
	for r in a.runways.slice(0, 12):
		runways.append(_runway(r))
	var frequencies := []
	for f in a.get("radio", []).slice(0, 24):
		frequencies.append({"name": str(f[0]), "megahertz": float(f[1])})
	return {"code": str(a.code), "iata": str(a.get("iata", "")), "name": str(a.get("name", "")), "town": str(a.get("town", "")),
			"country": str(a.get("country", "")), "size": clampi(int(a.get("size", 0)), 0, 2), "position": _position(a.at, 0),
			"runways": runways, "frequencies": frequencies}


## ig_interface.AirportSummaryList for an ig_interface.AirportQuery.
func find_airports(query: Dictionary) -> Array:
	var out := []
	var most := clampi(int(query.get("maximum", MOST_AIRPORTS)), 1, MOST_AIRPORTS)
	var center: Dictionary = query.get("center", {})
	for found in database.around(center.get("lat", 0.0), center.get("lon", 0.0), maxf(0.0, query.get("range", 0.0))):
		var fits := false
		for r in database.airports[found[1]].runways:
			fits = fits or (_length(r) >= query.get("minimumRunway", 0.0) and (r[12] or not query.get("pavedOnly", false)))
		if fits:
			out.append(_summary(found[1], found[0], _is_on_terrain(found[1])))
			if out.size() == most:
				break
	return out


## ig_interface.AirportStart on the runway, or null.
func get_take_off_start(airport: String, runway: String, from_start: float) -> Variant:
	var found := _direction(airport, runway)
	if found.is_empty():
		return null
	var along := clampf(from_start, 0.0, found.length)
	var part: float = along / found.length
	var a: Dictionary = found.start
	var b: Dictionary = found.end
	var at := {"lat": lerpf(a.lat, b.lat, part), "lon": lerpf(a.lon, b.lon, part), "alt": _height(found.profile, part)}
	return _start(found, at, found.heading, 0.0, found.length - along)


## ig_interface.AirportStart on the final approach, or null.
func get_approach_start(airport: String, runway: String, distance: float, glide_angle: float) -> Variant:
	var found := _direction(airport, runway)
	if found.is_empty():
		return null
	var a: Dictionary = found.start
	var e1 := CesiumGeoreference.lla_to_ecef(a.lat, a.lon, 0.0)
	var e2 := CesiumGeoreference.lla_to_ecef(found.end.lat, found.end.lon, 0.0)
	var length := sqrt((e2[0] - e1[0]) ** 2 + (e2[1] - e1[1]) ** 2 + (e2[2] - e1[2]) ** 2)
	# Straight back over the ground: along the line of the runway, which is a plane through the Earth
	var back: float = (found.displaced - maxf(0.0, distance)) / length
	var lla := CesiumGeoreference.ecef_to_lla(e1[0] + (e2[0] - e1[0]) * back, e1[1] + (e2[1] - e1[1]) * back, e1[2] + (e2[2] - e1[2]) * back)
	var glide := clampf(glide_angle, 0.0, 20.0)
	var at := {"lat": lla[0], "lon": lla[1],
			"alt": _height(found.profile, found.displaced / found.length) + maxf(0.0, distance) * tan(deg_to_rad(glide))}
	return _start(found, at, heading_between(lla[0], lla[1], found.end.lat, found.end.lon), -glide, found.length - found.displaced)


## True heading (0..360) from one point to another, by the direction of the straight line there.
static func heading_between(lat1: float, lon1: float, lat2: float, lon2: float) -> float:
	var a := CesiumGeoreference.lla_to_ecef(lat1, lon1, 0.0)
	var b := CesiumGeoreference.lla_to_ecef(lat2, lon2, 0.0)
	var d := Vector3(b[0] - a[0], b[1] - a[1], b[2] - a[2])
	var la := deg_to_rad(lat1)
	var lo := deg_to_rad(lon1)
	var north := -sin(la) * cos(lo) * d.x - sin(la) * sin(lo) * d.y + cos(la) * d.z
	var east := -sin(lo) * d.x + cos(lo) * d.y
	return fposmod(rad_to_deg(atan2(east, north)), 360.0)


# -------------------------------------------------------------------------------------------------
# Implementation

func _start(found: Dictionary, at: Dictionary, heading: float, pitch: float, left: float) -> Dictionary:
	return {"airport": found.code, "runway": found.name, "runwayLeft": left, "measured": found.measured,
			"situation": {"position": at, "orientation": {"yaw": wrapf(heading, -180.0, 180.0), "pitch": pitch, "roll": 0.0}}}


## One direction of a runway: {code, name, start, end, heading, displaced, length, measured, profile}, or {}.
func _direction(airport: String, runway: String) -> Dictionary:
	var i := database.find(airport)
	if i < 0:
		return {}
	var wanted := _runway_name(runway)
	for r in database.airports[i].runways:
		for second in [false, true]:
			if wanted.is_empty() or _runway_name(str(r[1 if second else 0])) == wanted:
				var whole := _runway(r)
				var to: Dictionary = whole.second if second else whole.first
				var from: Dictionary = whole.first if second else whole.second
				var heights: Array = whole.profile.duplicate() if whole.measured else [whole.first.start.alt, whole.second.start.alt]
				if second:
					heights.reverse()
				return {"code": str(database.airports[i].code), "name": to.name, "start": to.start, "end": from.start, "heading": to.heading,
						"displaced": to.displaced, "length": whole.length, "measured": whole.measured, "profile": heights}
	return {}


## "9", "09" and "RW09" are the same.
static func _runway_name(text: String) -> String:
	var name := text.strip_edges().to_upper().trim_prefix("RWY").trim_prefix("RW").strip_edges()
	while name.begins_with("0"):
		name = name.substr(1)
	return name


## The height at this part (0..1) of the way along evenly spaced heights.
static func _height(profile: Array, part: float) -> float:
	var x := clampf(part, 0.0, 1.0) * (profile.size() - 1)
	var i := mini(int(x), profile.size() - 2)
	return lerpf(profile[i], profile[i + 1], x - i)


## ig_interface.Runway as a dictionary.
func _runway(r: Array) -> Dictionary:
	var length := _length(r)
	var profile := _measure(r, clampi(int(length / SPACING) + 1, 3, MOST_HEIGHTS))
	if profile.is_empty():
		profile = _measured.get(r.hash(), [])
	else:
		_measured[r.hash()] = profile
	var a := _position(r, 2)
	var b := _position(r, 5)
	if not profile.is_empty():
		a.alt = profile[0]
		b.alt = profile[-1]
	return {"first": {"name": str(r[0]), "start": a, "heading": heading_between(r[2], r[3], r[5], r[6]), "displaced": float(r[9])},
			"second": {"name": str(r[1]), "start": b, "heading": heading_between(r[5], r[6], r[2], r[3]), "displaced": float(r[10])},
			"length": length, "width": float(r[8]), "surface": str(r[11]), "paved": bool(r[12]), "lighted": bool(r[13]),
			"measured": not profile.is_empty(), "profile": profile}


## Heights of the terrain shown at `count` places from one end to the other; empty if it is not there everywhere.
func _measure(r: Array, count: int) -> Array:
	var out := []
	if hat_hot_service == null:
		return out
	for i in count:
		var part := float(i) / (count - 1)
		var published := lerpf(r[4], r[7], part)
		var hit := hat_hot_service.query_quietly(lerpf(r[2], r[5], part), lerpf(r[3], r[6], part), published)
		if not hit.valid or absf(hit.hot - published) > PLAUSIBLE:
			return []
		out.append(hit.hot)
	return out


## All of its runways lie on terrain that is shown (three rays each).
func _is_on_terrain(i: int) -> bool:
	return database.airports[i].runways.all(func(r: Array) -> bool: return not _measure(r, 3).is_empty())


func _summary(i: int, distance: float, on_terrain: bool) -> Dictionary:
	var a := database.airports[i]
	var longest := 0.0
	for r in a.runways:
		longest = maxf(longest, _length(r))
	return {"code": str(a.code), "name": str(a.get("name", "")), "size": clampi(int(a.get("size", 0)), 0, 2), "position": _position(a.at, 0),
			"longestRunway": longest, "distance": distance, "onTerrain": on_terrain}


## Metres from one end of a runway to the other.
static func _length(r: Array) -> float:
	var a := CesiumGeoreference.lla_to_ecef(r[2], r[3], 0.0)
	var b := CesiumGeoreference.lla_to_ecef(r[5], r[6], 0.0)
	return sqrt((b[0] - a[0]) ** 2 + (b[1] - a[1]) ** 2 + (b[2] - a[2]) ** 2)


static func _position(values: Array, first: int) -> Dictionary:
	return {"lat": float(values[first]), "lon": float(values[first + 1]), "alt": float(values[first + 2])}


func _view_positions() -> Array:
	var out := []
	if is_instance_valid(geo_camera):
		out.append(geo_camera.get_lla())
	if is_instance_valid(view_manager):
		for view in view_manager.get_views():
			if is_instance_valid(view.camera):
				out.append(view.camera.get_lla())
	return out


class _Impl extends SenAirports.AirportManagerBase:
	var owner_node: WeakRef

	func _node() -> IgAirportManager:
		return owner_node.get_ref() as IgAirportManager if owner_node != null else null

	func _getAirport(code: String):
		var node := _node()
		return node.get_airport(code) if node != null else fail("the IG airport manager is gone")

	func _findAirports(query: SenAirports.AirportQuery):
		var node := _node()
		return node.find_airports(query.to_dict()) if node != null else fail("the IG airport manager is gone")

	func _getTakeOffStart(airport: String, runway: String, metersFromStart: float):
		var node := _node()
		return node.get_take_off_start(airport, runway, metersFromStart) if node != null else fail("the IG airport manager is gone")

	func _getApproachStart(airport: String, runway: String, distance: float, glideAngle: float):
		var node := _node()
		return node.get_approach_start(airport, runway, distance, glideAngle) if node != null else fail("the IG airport manager is gone")
