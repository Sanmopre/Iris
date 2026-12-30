class_name IrisEnvironment
extends Node
## The weather and the time of day that a host publishes, applied to the scene. The objects come through the queries of
## IrisSenControl (by default everything on ig.env):
##
##   ig_interface.CelestialSphere  the date and time (CelestialClock); between two updates Iris' clock runs on by itself
##   netn.Weather                  wind (rain, sea, clouds, trees and crops), precipitation, haze and visibility at the ground
##   netn.LandSurface              the same, and the depth of the snow and the moisture of the ground (GroundWeather)
##   netn.WaterSurface             seaState: the wind that raised the sea (Ocean)
##   netn.TroposphereLayer         a layer with `cloud` is a cloud layer; one with a haze of the fog kind is the fog layer
##
## Only conditions without a geoReference count: Iris has one weather for the whole scene. Several conditions are put
## together as NETN-METOC says: the average wind, the worst kind of precipitation with the average intensity, the shortest
## visibility. What no condition gives keeps Iris' own value (the scene's, or the debug panel's when the first condition
## arrived), and it comes back when the conditions are gone. Heights above mean sea level are taken as heights above the
## ellipsoid, as everywhere in Iris.

## The host's weather or time was applied.
signal applied

@export var clock: CelestialClock
@export var atmosphere: Atmosphere
@export var clouds: VolumetricClouds
@export var ocean: Node
@export var ground_weather: GroundWeather
@export var plant_wind: PlantWind
## A running clock is only set when it is off by more than this (seconds): updates arrive a little late.
@export var time_tolerance := 0.5
@export var verbose := true

const TIME_CLASS := "ig_interface.CelestialSphere"
const WEATHER_CLASS := "netn.Weather"
## Precipitation (mm/h) that Iris shows at full intensity: heavy rain (IrScene uses the same scale).
const HEAVY_MM_H := 8.0
## Ocean.sea_wind (m/s) for each degree of the Douglas scale (netn.SeaStateEnum16).
const SEA_WIND: Array[float] = [0.0, 1.5, 3.5, 5.0, 10.0, 15.0, 20.0, 24.0, 27.0, 30.0]
## NETN's kinds of precipitation, the one that wins last, with Iris' kind.
const PRECIPITATION := [
	[SenNetnMetoc.PrecipitationTypeEnum32.rain, Precipitation.Type.RAIN],
	[SenNetnMetoc.PrecipitationTypeEnum32.freezingRain, Precipitation.Type.RAIN],
	[SenNetnMetoc.PrecipitationTypeEnum32.hail, Precipitation.Type.HAIL],
	[SenNetnMetoc.PrecipitationTypeEnum32.snow, Precipitation.Type.SNOW],
]
const FOG := [SenNetnMetoc.HazeTypeEnum32.fog, SenNetnMetoc.HazeTypeEnum32.iceFog, SenNetnMetoc.HazeTypeEnum32.steamFog,
	SenNetnMetoc.HazeTypeEnum32.mist]
## GroundWeather's film of water and puddles for each netn.SurfaceMoistureEnum16: dry, wet, flooded, heavily flooded.
const MOISTURE: Array[Vector2] = [Vector2(0, 0), Vector2(1, 0.25), Vector2(1, 0.7), Vector2(1, 1)]
## The thinnest layer of clouds (m).
const THINNEST_LAYER := 100.0

var _times: Array[SenObject] = []
var _conditions: Array[SenObject] = []
var _own := {} # Iris' own values, [node, property] -> value, while a host sets the weather
var _dirty := false
## Off on a computer that follows another one (IrisChannels): the main one's weather and time count.
var active := true:
	set(value):
		active = value
		_dirty = true
		if active:
			_apply_time()


func _ready() -> void:
	# Before the nodes that read these values in the same frame
	process_priority = -10


## Takes an object that a query delivers. Returns whether it is one of these.
func add_object(obj: SenObject) -> bool:
	if obj.is_a(TIME_CLASS):
		_times.append(obj)
		obj.property_changed.connect(_on_time_changed.bind(obj))
		if _times.size() > 1:
			push_warning("IrisEnvironment: %d objects tell the time; '%s' counts" % [_times.size(), _times[0].get_name()])
		_apply_time()
		return true
	if obj.is_a(WEATHER_CLASS):
		_conditions.append(obj)
		obj.property_changed.connect(_on_weather_changed)
		if obj.get_property(&"geoReference") != null:
			push_warning("IrisEnvironment: '%s' is the weather of one place (geoReference): not shown" % obj.get_name())
		_dirty = true
		return true
	return false


func remove_object(obj: SenObject) -> bool:
	if obj in _times:
		_times.erase(obj)
		obj.property_changed.disconnect(_on_time_changed.bind(obj))
		if _times.is_empty() and clock != null and active:
			clock.paused = false # the clock runs on from the host's time
		_apply_time()
		return true
	if obj in _conditions:
		_conditions.erase(obj)
		obj.property_changed.disconnect(_on_weather_changed)
		_dirty = true
		return true
	return false


## Whether a host sets the time, and the weather.
func has_time() -> bool:
	return not _times.is_empty()


func has_weather() -> bool:
	return not _global().is_empty()


func _process(_delta: float) -> void:
	# Once a frame, however many properties changed together
	if _dirty and active:
		_dirty = false
		_apply_weather()


func _on_time_changed(_property: Variant = null, _value: Variant = null, obj: SenObject = null) -> void:
	if not _times.is_empty() and obj == _times[0]:
		_apply_time()


func _on_weather_changed(_property: Variant = null, _value: Variant = null) -> void:
	_dirty = true


func _apply_time() -> void:
	if clock == null or _times.is_empty() or not active:
		return
	var time := float(int(_times[0].get_property(&"currentTime"))) * 1e-9
	var frozen := bool(_times[0].get_property(&"frozen"))
	clock.paused = frozen
	if frozen or absf(clock.unix_time - time) > time_tolerance:
		if verbose and absf(clock.unix_time - time) > 60.0:
			print("[IrisEnvironment] time from the host: %sZ" % Time.get_datetime_string_from_unix_time(int(time)))
		clock.unix_time = time
		clock.time_changed.emit(time)
	applied.emit()


## The conditions that hold everywhere.
func _global() -> Array[SenObject]:
	return _conditions.filter(func(o: SenObject): return o.get_property(&"geoReference") == null)


func _apply_weather() -> void:
	_restore()
	var conditions := _global()
	if conditions.is_empty():
		applied.emit()
		return
	var ground: Array[SenObject] = []
	var layers: Array[SenObject] = []
	for o in conditions:
		(layers if o.is_a("netn.TroposphereLayer") else ground).append(o)
	_apply_ground(ground)
	_apply_surface(ground)
	_apply_fog(ground, layers)
	_apply_clouds(ground, layers)
	_apply_sea(conditions)
	applied.emit()


func _apply_ground(ground: Array[SenObject]) -> void:
	if atmosphere == null:
		return
	var wind = _wind_of(ground)
	if wind != null:
		_set_value(atmosphere, &"wind_speed", minf(wind.length(), 60.0))
		_set_value(atmosphere, &"wind_direction", fposmod(rad_to_deg(atan2(-wind.x, -wind.y)), 360.0))
		if plant_wind != null:
			_set_value(plant_wind, &"breeze", 0.0) # no wind from the host is no wind in the trees
	var kinds := {}
	for p in _values(ground, &"precipitation"):
		kinds.get_or_add(int(p.type), []).append(float(p.intensity))
	if not kinds.is_empty():
		var kind := Precipitation.Type.NONE
		var intensity := 0.0
		for pair in PRECIPITATION:
			if kinds.has(pair[0]):
				kind = pair[1]
				intensity = _average(kinds[pair[0]])
		_set_value(atmosphere, &"precipitation", kind if intensity > 0.0 else Precipitation.Type.NONE)
		_set_value(atmosphere, &"precipitation_intensity", clampf(intensity / HEAVY_MM_H, 0.0, 1.0))
	var ranges := []
	for o in ground:
		var visibility = o.get_property(&"visibilityRange")
		if visibility != null and not _is_fog(o):
			ranges.append(float(visibility))
	if not ranges.is_empty():
		_set_value(atmosphere, &"visibility", clampf(ranges.min(), 0.0, 100000.0))


## Snow and moisture on the ground (netn.LandSurface). What the host tells stays as it says; the rest follows the rain
## and the snow.
func _apply_surface(conditions: Array[SenObject]) -> void:
	if ground_weather == null:
		return
	var land := conditions.filter(func(o): return o.is_a("netn.LandSurface"))
	var depths := _values(land, &"snow").map(func(s): return maxf(float(s.depth), 0.0))
	if not depths.is_empty():
		_set_value(ground_weather, &"fixed_snow_depth", minf(_average(depths), GroundWeather.DEEPEST_SNOW))
	var moisture := _values(land, &"moisture").map(func(m): return int(m))
	if not moisture.is_empty():
		var wettest: int = clampi(moisture.max(), 0, MOISTURE.size() - 1)
		_set_value(ground_weather, &"fixed_wetness", MOISTURE[wettest].x)
		_set_value(ground_weather, &"fixed_puddles", MOISTURE[wettest].y)


## The densest fog, from a layer (its base and top) or from the ground (Iris' own base and top).
func _apply_fog(ground: Array[SenObject], layers: Array[SenObject]) -> void:
	if atmosphere == null:
		return
	var told := false
	var densest: SenObject = null
	for o in ground + layers:
		told = told or o.get_property(&"haze") != null
		if _is_fog(o) and (densest == null or _fog_visibility(o) < _fog_visibility(densest)):
			densest = o
	if not told:
		return
	_set_value(atmosphere, &"fog_visibility", _fog_visibility(densest) if densest != null else 0.0)
	if densest != null and densest in layers:
		var layer = densest.get_property(&"layer")
		if layer != null:
			_set_value(atmosphere, &"fog_base", float(layer.base))
			_set_value(atmosphere, &"fog_top", float(layer.base) + maxf(float(layer.thickness), 1.0))


## The clouds come from the host as soon as one layer says anything about clouds, also that there are none.
func _apply_clouds(ground: Array[SenObject], layers: Array[SenObject]) -> void:
	if clouds == null:
		return
	var told := false
	var drawn: Array[SenObject] = []
	for o in layers:
		var cloud = o.get_property(&"cloud")
		told = told or cloud != null
		if cloud != null and o.get_property(&"layer") != null and float(cloud.coverage) > 0.0 \
				and cloud_type(int(cloud.type)) >= 0:
			drawn.append(o)
	var wind = _wind_of(drawn)
	if wind == null:
		wind = _wind_of(ground)
	if wind != null:
		_set_value(clouds, &"wind", wind)
	if not told:
		return
	# VolumetricClouds draws MAX_LAYERS volumetric layers and one sheet of cirrus: the lowest ones. The first is its main
	# layer, which is also the one the infrared sensors know
	var is_sheet := func(o: SenObject): return cloud_type(int(o.get_property(&"cloud").type)) == CloudLayer.Type.CIRRUS
	var base := func(o: SenObject): return float(o.get_property(&"layer").base) + (1e6 if is_sheet.call(o) else 0.0)
	drawn.sort_custom(func(a, b): return base.call(a) < base.call(b))
	var shown: Array[CloudLayer] = []
	for o in drawn:
		var limit: int = 1 if is_sheet.call(o) else VolumetricClouds.MAX_LAYERS
		var cloud = o.get_property(&"cloud")
		var layer = o.get_property(&"layer")
		var type := cloud_type(int(cloud.type))
		if shown.filter(func(l): return (l.type == CloudLayer.Type.CIRRUS) == is_sheet.call(o)).size() >= limit:
			push_warning("IrisEnvironment: '%s' is one cloud layer too many: not shown" % o.get_name())
			continue
		var one := CloudLayer.new()
		one.type = type
		one.coverage = cloud_coverage(float(cloud.coverage))
		one.base = float(layer.base)
		one.top = one.base + maxf(float(layer.thickness), THINNEST_LAYER)
		shown.append(one)
	_set_value(clouds, &"coverage", shown[0].coverage if not shown.is_empty() else 0.0)
	if not shown.is_empty():
		var main: CloudLayer = shown.pop_front()
		_set_value(clouds, &"cloud_type", main.type)
		_set_value(clouds, &"cloud_floor", main.base)
		_set_value(clouds, &"cloud_ceiling", main.top)
		_set_value(clouds, &"density", main.density)
		_set_value(clouds, &"extinction", VolumetricClouds.TYPE_EXTINCTION[main.type])
	_set_value(clouds, &"extra_layers", shown)


func _apply_sea(conditions: Array[SenObject]) -> void:
	if ocean == null:
		return
	for o in conditions:
		if o.is_a("netn.WaterSurface") and o.get_property(&"seaState") != null:
			_set_value(ocean, &"sea_wind", SEA_WIND[clampi(int(o.get_property(&"seaState")), 0, SEA_WIND.size() - 1)])


## The average wind of these conditions (m/s) towards east (x) and north (y); null if none gives one.
static func _wind_of(conditions: Array[SenObject]) -> Variant:
	var winds := _values(conditions, &"wind")
	if winds.is_empty():
		return null
	var sum := Vector2.ZERO
	for w in winds:
		# The direction is where the wind comes from, as in weather reports
		var from := deg_to_rad(float(w.direction))
		sum -= Vector2(sin(from), cos(from)) * float(w.horizontalSpeed)
	return sum / winds.size()


static func _is_fog(condition: SenObject) -> bool:
	var haze = condition.get_property(&"haze")
	return haze != null and int(haze.type) in FOG


## Visibility in the fog (m): visibilityRange, or else from the fog's water (kg/m3; Kunkel 1984).
static func _fog_visibility(condition: SenObject) -> float:
	var told = condition.get_property(&"visibilityRange")
	if told != null and float(told) > 0.0:
		return clampf(float(told), 10.0, 10000.0)
	var water := float(condition.get_property(&"haze").density) * 1000.0 # g/m3
	return clampf(3912.0 / (144.7 * pow(water, 0.88)), 10.0, 10000.0) if water > 0.0 else 500.0


## CloudLayer.Type of a netn.CloudTypeEnum32; -1 for no cloud.
static func cloud_type(netn_type: int) -> int:
	match netn_type:
		SenNetnMetoc.CloudTypeEnum32.noCloud, SenNetnMetoc.CloudTypeEnum32.invalidCloudClassification:
			return -1
		SenNetnMetoc.CloudTypeEnum32.cirrus, SenNetnMetoc.CloudTypeEnum32.cirrocumulus, \
		SenNetnMetoc.CloudTypeEnum32.cirrostratus:
			return CloudLayer.Type.CIRRUS
		SenNetnMetoc.CloudTypeEnum32.altocumulus, SenNetnMetoc.CloudTypeEnum32.stratocumulus:
			return CloudLayer.Type.STRATOCUMULUS
		SenNetnMetoc.CloudTypeEnum32.altostratus, SenNetnMetoc.CloudTypeEnum32.nimbostratus, \
		SenNetnMetoc.CloudTypeEnum32.stratus:
			return CloudLayer.Type.STRATUS
	return CloudLayer.Type.CUMULUS


## VolumetricClouds' coverage for a coverage in percent, through the usual values of FEW (2 oktas), SCT (4), BKN (6) and
## OVC (8).
static func cloud_coverage(percent: float) -> float:
	var at := clampf(percent, 0.0, 100.0) / 25.0
	if at <= 1.0:
		return lerpf(0.5, CloudLayer.AMOUNT_COVERAGE[0], at) if at > 0.0 else 0.0
	var i := mini(int(at), 3)
	return lerpf(CloudLayer.AMOUNT_COVERAGE[i - 1], CloudLayer.AMOUNT_COVERAGE[i], at - i)


static func _average(values: Array) -> float:
	return values.reduce(func(sum, v): return sum + v, 0.0) / values.size()


## The values of a property in the conditions that have it.
static func _values(conditions: Array[SenObject], property: StringName) -> Array:
	return conditions.map(func(o: SenObject): return o.get_property(property)).filter(func(v): return v != null)


## Sets a property for the host and keeps Iris' own value.
func _set_value(node: Node, property: StringName, value: Variant) -> void:
	if not _own.has([node, property]):
		_own[[node, property]] = node.get(property)
	node.set(property, value)


func _restore() -> void:
	for key in _own:
		if is_instance_valid(key[0]):
			key[0].set(key[1], _own[key])
	_own.clear()
