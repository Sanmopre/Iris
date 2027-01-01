class_name IrisEnvironment
extends Node
## The weather and the time of day that a host publishes, applied to the scene. The objects come through the queries of
## IrisSenControl (by default everything on ig.env):
##
##   ig_interface.CelestialSphere  the date and time (CelestialClock); between two updates Iris' clock runs on by itself
##   netn.Weather                  wind (rain, sea, clouds, trees and crops), precipitation, haze and visibility at the ground
##   netn.LandSurface              the same, and the depth of the snow, the moisture and the ice of the ground (GroundWeather)
##   netn.WaterSurface             seaState: the wind that raised the sea (Ocean); tide: its height over the mean; swell: waves from far away
##   netn.TroposphereLayer         a layer with `cloud` is a cloud layer; one with a haze of the fog kind is the fog layer
##   iris.WeatherDetails           the snow line, ice, lens clouds over mountains, fog over the sea
##
## Haze of the kinds dust and sand is desert dust in the air (Atmosphere.dust_visibility): the sky turns yellow to orange.
## A layer of cumulonimbus is made of storms, with lightning (Lightning).
##
## Conditions with a geoReference are the weather of one place (WeatherArea): the ones with the same geoReference make one
## area, and what they tell counts there instead of what the others tell for the whole scene. Several conditions of the
## scene, or of one area, are put together as NETN-METOC says: the average wind, the worst kind of precipitation with the average intensity, the shortest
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
@export var inland_water: InlandWater
## A running clock is only set when it is off by more than this (seconds): updates arrive a little late.
@export var time_tolerance := 0.5
@export var verbose := true

const TIME_CLASS := "ig_interface.CelestialSphere"
const WEATHER_CLASS := "netn.Weather"
const DETAILS_CLASS := "iris.WeatherDetails"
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
## Desert dust, and what the light of other hazes of one place looks like (WeatherArea.haze_colour).
const DUST := [SenNetnMetoc.HazeTypeEnum32.dust, SenNetnMetoc.HazeTypeEnum32.sand]
const HAZE_COLOURS := {SenNetnMetoc.HazeTypeEnum32.dust: Vector3(0.95, 0.80, 0.56), SenNetnMetoc.HazeTypeEnum32.sand: Vector3(0.95, 0.78, 0.52),
	SenNetnMetoc.HazeTypeEnum32.smoke: Vector3(0.62, 0.60, 0.58), SenNetnMetoc.HazeTypeEnum32.volcanicAsh: Vector3(0.55, 0.53, 0.51)}
## GroundWeather's film of water and puddles for each netn.SurfaceMoistureEnum16: dry, wet, flooded, heavily flooded.
const MOISTURE: Array[Vector2] = [Vector2(0, 0), Vector2(1, 0.25), Vector2(1, 0.7), Vector2(1, 1)]
## GroundWeather's ice for each netn.RoadIceConditionEnum16: none, patches, black ice, slush, sheet ice, extreme sheet ice.
const ICE: Array[float] = [0.0, 0.35, 0.5, 0.25, 0.8, 1.0]
## The thinnest layer of clouds (m).
const THINNEST_LAYER := 100.0
## Radius (m) of the weather at a point (a geoReference without a size).
const POINT_RADIUS := 5000.0
## Height up to which it rains or snows where nobody tells of clouds (m).
const RAIN_TOP := 3000.0

var _times: Array[SenObject] = []
var _conditions: Array[SenObject] = []
var _details: Array[SenObject] = []
var _own := {} # Iris' own values, [node, property] -> value, while a host sets the weather
var _areas := {} # geoReference as text -> WeatherArea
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
	process_priority = IrisOrder.ENVIRONMENT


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
		var place = obj.get_property(&"geoReference")
		if place != null and area_of(place) == null:
			push_warning("IrisEnvironment: '%s' goes with an object or a feature (geoReference), not with a place: not shown" % obj.get_name())
		_dirty = true
		return true
	if obj.is_a(DETAILS_CLASS):
		_details.append(obj)
		obj.property_changed.connect(_on_weather_changed)
		if _details.size() > 1:
			push_warning("IrisEnvironment: %d objects tell details of the weather; '%s' counts" % [_details.size(), _details[0].get_name()])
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
	if obj in _details:
		_details.erase(obj)
		obj.property_changed.disconnect(_on_weather_changed)
		_dirty = true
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
	return not _conditions.is_empty() or not _details.is_empty()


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
	if not conditions.is_empty():
		var ground := _ground_of(conditions)
		var layers := _layers_of(conditions)
		_apply_ground(ground, layers)
		_apply_surface(ground)
		_apply_fog(ground, layers)
		_apply_clouds(ground, layers)
		_apply_sea(conditions)
	_apply_details()
	_apply_areas()
	applied.emit()


func _apply_ground(ground: Array[SenObject], layers: Array[SenObject]) -> void:
	if atmosphere == null:
		return
	var wind = _wind_of(ground)
	if wind != null:
		_set_value(atmosphere, &"wind_speed", minf(wind.length(), 60.0))
		_set_value(atmosphere, &"wind_direction", _comes_from(wind))
		if plant_wind != null:
			_set_value(plant_wind, &"breeze", 0.0) # no wind from the host is no wind in the trees
		if inland_water != null:
			_set_value(inland_water, &"breeze", 0.0)
	var falls = _precipitation_of(ground)
	if falls != null:
		_set_value(atmosphere, &"precipitation", falls[0])
		_set_value(atmosphere, &"precipitation_intensity", falls[1])
	var visibility = _visibility_of(ground)
	if visibility != null:
		_set_value(atmosphere, &"visibility", visibility)
	var dust := _dust_of(ground, layers)
	for property in dust:
		_set_value(atmosphere, property, dust[property])
	var humidities := _values(ground, &"humidity")
	if not humidities.is_empty():
		_set_value(atmosphere, &"humidity", clampf(_average(humidities), 1.0, 100.0))
	var temperatures := _values(ground, &"temperature")
	if not temperatures.is_empty():
		_set_value(atmosphere, &"air_temperature", clampf(_average(temperatures), -50.0, 50.0))


## Snow and moisture on the ground (netn.LandSurface). What the host tells stays as it says; the rest follows the rain
## and the snow.
func _apply_surface(conditions: Array[SenObject]) -> void:
	if ground_weather == null:
		return
	var surface := _surface_of(conditions)
	for property in surface:
		_set_value(ground_weather, property, surface[property])


## What only Iris' own class tells.
func _apply_details() -> void:
	if _details.is_empty():
		return
	var told := _details[0]
	var line = told.get_property(&"snowLine")
	if line != null and atmosphere != null:
		_set_value(atmosphere, &"snow_line", clampf(float(line), 0.0, 9000.0))
	var ice = told.get_property(&"ice")
	if ice != null and ground_weather != null:
		_set_value(ground_weather, &"fixed_ice", clampf(float(ice), 0.0, 1.0))
	if clouds == null:
		return
	var more: Array[CloudLayer] = clouds.extra_layers.duplicate()
	var fog = told.get_property(&"seaFog")
	if fog != null and float(fog.amount) > 0.0:
		more.push_front(_layer(CloudLayer.Type.SEA_FOG, float(fog.amount), 0.0, float(fog.thickness)))
	var lenses = told.get_property(&"lensClouds")
	if lenses != null and float(lenses.amount) > 0.0:
		more.push_front(_layer(CloudLayer.Type.LENTICULAR, float(lenses.amount), float(lenses.base), float(lenses.thickness)))
	if more.size() > clouds.extra_layers.size():
		_set_value(clouds, &"extra_layers", more)


static func _layer(type: int, amount: float, base: float, thickness: float) -> CloudLayer:
	var layer := CloudLayer.new()
	layer.type = type
	layer.coverage = cloud_coverage(clampf(amount, 0.0, 1.0) * 100.0)
	layer.base = base
	layer.top = base + maxf(thickness, THINNEST_LAYER)
	return layer


## The densest fog, from a layer (its base and top) or from the ground (Iris' own base and top).
func _apply_fog(ground: Array[SenObject], layers: Array[SenObject]) -> void:
	if atmosphere == null:
		return
	var fog := _fog_of(ground, layers)
	for property in fog:
		_set_value(atmosphere, property, fog[property])


## The clouds come from the host as soon as one layer says anything about clouds, also that there are none.
func _apply_clouds(ground: Array[SenObject], layers: Array[SenObject]) -> void:
	if clouds == null:
		return
	var wind = _wind_of(layers.filter(_has_clouds))
	if wind == null:
		wind = _wind_of(ground)
	if wind != null:
		_set_value(clouds, &"wind", wind)
	if not _tells_clouds(layers):
		return
	# The first one is VolumetricClouds' main layer, which is also the one the infrared sensors know
	var shown := _clouds_of(layers)
	_set_value(clouds, &"coverage", shown[0].coverage if not shown.is_empty() else 0.0)
	if not shown.is_empty():
		var main: CloudLayer = shown.pop_front()
		_set_value(clouds, &"cloud_type", main.type)
		_set_value(clouds, &"cloud_floor", main.base)
		_set_value(clouds, &"cloud_ceiling", main.top)
		_set_value(clouds, &"density", main.density)
		_set_value(clouds, &"extinction", VolumetricClouds.TYPE_EXTINCTION[main.type])
	_set_value(clouds, &"extra_layers", shown)


# --- The weather of one place ---------------------------------------------------------------

## One WeatherArea for all the conditions with the same geoReference. An area stays the same object while its weather
## changes: the ground there keeps its water and its snow.
func _apply_areas() -> void:
	if atmosphere == null:
		return
	var places := {}
	for o in _conditions:
		var place = o.get_property(&"geoReference")
		if place != null:
			places.get_or_add(str(place), [] as Array[SenObject]).append(o)
	for key in _areas.keys():
		if not places.has(key):
			_areas.erase(key)
	var shown: Array[WeatherArea] = []
	for key in places:
		if not _areas.has(key):
			_areas[key] = area_of(places[key][0].get_property(&"geoReference"))
		var area: WeatherArea = _areas[key]
		if area == null:
			continue
		_fill_area(area, places[key])
		shown.append(area)
	if not shown.is_empty():
		_set_value(atmosphere, &"areas", shown)


func _fill_area(area: WeatherArea, conditions: Array[SenObject]) -> void:
	var ground := _ground_of(conditions)
	var layers := _layers_of(conditions)
	var wind = _wind_of(ground)
	area.wind_speed = minf(wind.length(), 60.0) if wind != null else -1.0
	area.wind_direction = _comes_from(wind) if wind != null else 0.0
	var falls = _precipitation_of(ground)
	area.precipitation = falls[0] if falls != null else WeatherArea.AS_THE_SCENE
	area.precipitation_intensity = falls[1] if falls != null else 0.0
	var visibility = _visibility_of(ground)
	area.visibility = visibility if visibility != null else 0.0
	area.haze_colour = Vector3.ONE
	for o in ground:
		var haze = o.get_property(&"haze")
		if haze != null and HAZE_COLOURS.has(int(haze.type)):
			area.haze_colour = HAZE_COLOURS[int(haze.type)]
			if area.visibility <= 0.0 or int(haze.type) in DUST:
				area.visibility = _dust_visibility(o)
	area.own_clouds = _tells_clouds(layers)
	var own: Array[CloudLayer] = []
	if area.own_clouds:
		own = _clouds_of(layers).filter(func(l): return not CloudLayer.is_sheet(l.type))
	area.clouds = own
	# It rains out of the lowest clouds there
	area.rain_top = RAIN_TOP
	if not area.clouds.is_empty():
		area.rain_top = lerpf(area.clouds[0].base, area.clouds[0].top, 0.2)
	elif not area.own_clouds and clouds != null and clouds.coverage > 0.0:
		area.rain_top = lerpf(clouds.cloud_floor, clouds.cloud_ceiling, 0.2)
	area.fog_visibility = 0.0
	area.fog_base = atmosphere.fog_base
	area.fog_top = atmosphere.fog_top
	var fog := _fog_of(ground, layers)
	for property in fog:
		area.set(property, fog[property])
	area.fixed_wetness = -1.0
	area.fixed_puddles = -1.0
	area.fixed_snow_depth = -1.0
	area.fixed_ice = -1.0
	var surface := _surface_of(ground)
	for property in surface:
		area.set(property, surface[property])


## The place of a netn.GeoReferenceVariant; null for those that are not a place on the ground (entities, features).
## A polygon becomes the ellipse or the rectangle around it, whichever is closer to its size.
static func area_of(place: Dictionary) -> WeatherArea:
	var value = place.get("value")
	var area := WeatherArea.new()
	match int(place.get("key", -1)):
		0:
			area.latitude = value.latitude
			area.longitude = value.longitude
			area.half_size = Vector2.ONE * POINT_RADIUS
		1:
			area.latitude = value.centerPoint.latitude
			area.longitude = value.centerPoint.longitude
			area.half_size = Vector2.ONE * float(value.radius)
		2:
			_put_around(area, [value.point1, value.point2])
			area.is_round = false
		3:
			if not value is Array or value.size() < 3:
				return null
			_put_around(area, value)
			var twice := 0.0
			for i in value.size():
				var a := _from_middle(area, value[i])
				var b := _from_middle(area, value[(i + 1) % value.size()])
				twice += a.x * b.y - a.y * b.x
			var filled := absf(twice) * 0.5 / maxf(4.0 * area.half_size.x * area.half_size.y, 1.0)
			area.is_round = filled < (1.0 + PI / 4.0) * 0.5
		_:
			return null
	area.edge = clampf(minf(area.half_size.x, area.half_size.y) * 0.2, 300.0, 4000.0)
	return area


static func _put_around(area: WeatherArea, points: Array) -> void:
	var first := Vector2(points[0].longitude, points[0].latitude)
	var box := Rect2(Vector2.ZERO, Vector2.ZERO)
	for p in points:
		# Also across the 180th meridian
		box = box.expand(Vector2(wrapf(float(p.longitude) - first.x, -180.0, 180.0), float(p.latitude) - first.y))
	var middle := box.get_center()
	area.latitude = float(points[0].latitude) + middle.y
	area.longitude = wrapf(float(points[0].longitude) + middle.x, -180.0, 180.0)
	area.half_size = box.size * 0.5 * WeatherArea.METRES_PER_DEGREE * Vector2(cos(deg_to_rad(area.latitude)), 1.0)


## A point (GeodeticLocation) in metres to the east and north of an area's middle.
static func _from_middle(area: WeatherArea, point: Variant) -> Vector2:
	return Vector2(wrapf(float(point.longitude) - area.longitude, -180.0, 180.0) * cos(deg_to_rad(area.latitude)),
			float(point.latitude) - area.latitude) * WeatherArea.METRES_PER_DEGREE


# --- What conditions tell together ------------------------------------------------------------

static func _ground_of(conditions: Array[SenObject]) -> Array[SenObject]:
	return conditions.filter(func(o: SenObject): return not o.is_a("netn.TroposphereLayer"))


static func _layers_of(conditions: Array[SenObject]) -> Array[SenObject]:
	return conditions.filter(func(o: SenObject): return o.is_a("netn.TroposphereLayer"))


## [Precipitation.Type, intensity 0..1], or null if nobody tells.
static func _precipitation_of(ground: Array[SenObject]) -> Variant:
	var kinds := {}
	for p in _values(ground, &"precipitation"):
		kinds.get_or_add(int(p.type), []).append(float(p.intensity))
	if kinds.is_empty():
		return null
	var kind := Precipitation.Type.NONE
	var intensity := 0.0
	for pair in PRECIPITATION:
		if kinds.has(pair[0]):
			kind = pair[1]
			intensity = _average(kinds[pair[0]])
	return [kind if intensity > 0.0 else Precipitation.Type.NONE, clampf(intensity / HEAVY_MM_H, 0.0, 1.0)]


## The shortest visibility outside of fog (m), or null.
static func _visibility_of(ground: Array[SenObject]) -> Variant:
	var ranges := []
	for o in ground:
		var visibility = o.get_property(&"visibilityRange")
		if visibility != null and not _is_fog(o) and not _is_dust(o):
			ranges.append(float(visibility))
	return clampf(ranges.min(), 0.0, 100000.0) if not ranges.is_empty() else null


## The dust_* properties of Atmosphere that these conditions tell: those of the densest dust.
static func _dust_of(ground: Array[SenObject], layers: Array[SenObject]) -> Dictionary:
	var out := {}
	for o in ground + layers:
		var haze = o.get_property(&"haze")
		if haze == null:
			continue
		if not out.has(&"dust_visibility"):
			out[&"dust_visibility"] = 0.0
		if not int(haze.type) in DUST:
			continue
		var there := _dust_visibility(o)
		if out[&"dust_visibility"] > 0.0 and out[&"dust_visibility"] <= there:
			continue
		out[&"dust_visibility"] = there
		var layer = o.get_property(&"layer") if o in layers else null
		if layer != null:
			out[&"dust_top"] = clampf(float(layer.base) + float(layer.thickness), 100.0, 10000.0)
	return out


## Visibility in dust (m): visibilityRange, or else from the dust in the air (kg/m3; it takes some 0.6 m2 of light per gram), or 5 km.
static func _dust_visibility(condition: SenObject) -> float:
	var told = condition.get_property(&"visibilityRange")
	if told != null and float(told) > 0.0:
		return clampf(float(told), 50.0, 100000.0)
	var grams := float(condition.get_property(&"haze").density) * 1000.0 # per m3
	return clampf(3.912 / (0.6 * grams), 50.0, 100000.0) if grams > 0.0 else 5000.0


static func _is_dust(condition: SenObject) -> bool:
	var haze = condition.get_property(&"haze")
	return haze != null and int(haze.type) in DUST


## The fixed_* properties of GroundWeather and of WeatherArea that these conditions tell.
static func _surface_of(ground: Array[SenObject]) -> Dictionary:
	var out := {}
	var land := ground.filter(func(o): return o.is_a("netn.LandSurface")) as Array[SenObject]
	var depths := _values(land, &"snow").map(func(s): return maxf(float(s.depth), 0.0))
	if not depths.is_empty():
		out[&"fixed_snow_depth"] = minf(_average(depths), GroundWeather.DEEPEST_SNOW)
	var moisture := _values(land, &"moisture").map(func(m): return int(m))
	if not moisture.is_empty():
		var wettest: int = clampi(moisture.max(), 0, MOISTURE.size() - 1)
		out[&"fixed_wetness"] = MOISTURE[wettest].x
		out[&"fixed_puddles"] = MOISTURE[wettest].y
	var iced := _values(land, &"iceCondition").map(func(i): return ICE[clampi(int(i), 0, ICE.size() - 1)])
	if not iced.is_empty():
		out[&"fixed_ice"] = iced.max()
	return out


## The fog_* properties of Atmosphere and of WeatherArea that these conditions tell: those of the densest fog.
static func _fog_of(ground: Array[SenObject], layers: Array[SenObject]) -> Dictionary:
	var told := false
	var densest: SenObject = null
	for o in ground + layers:
		told = told or o.get_property(&"haze") != null
		if _is_fog(o) and (densest == null or _fog_visibility(o) < _fog_visibility(densest)):
			densest = o
	if not told:
		return {}
	var out := {&"fog_visibility": _fog_visibility(densest) if densest != null else 0.0}
	if densest != null and densest in layers:
		var layer = densest.get_property(&"layer")
		if layer != null:
			out[&"fog_base"] = float(layer.base)
			out[&"fog_top"] = float(layer.base) + maxf(float(layer.thickness), 1.0)
	return out


static func _tells_clouds(layers: Array[SenObject]) -> bool:
	return layers.any(func(o: SenObject): return o.get_property(&"cloud") != null)


static func _has_clouds(o: SenObject) -> bool:
	var cloud = o.get_property(&"cloud")
	return cloud != null and o.get_property(&"layer") != null and float(cloud.coverage) > 0.0 and cloud_type(int(cloud.type)) >= 0


## The cloud layers, the lowest first and the sheet of cirrus last. VolumetricClouds draws MAX_LAYERS volumetric layers and
## one sheet of cirrus: the lowest ones.
static func _clouds_of(layers: Array[SenObject]) -> Array[CloudLayer]:
	var drawn := layers.filter(_has_clouds)
	var is_sheet := func(o: SenObject): return CloudLayer.is_sheet(cloud_type(int(o.get_property(&"cloud").type)))
	var base := func(o: SenObject): return float(o.get_property(&"layer").base) + (1e6 if is_sheet.call(o) else 0.0)
	drawn.sort_custom(func(a, b): return base.call(a) < base.call(b))
	var shown: Array[CloudLayer] = []
	for o in drawn:
		var limit: int = 1 if is_sheet.call(o) else VolumetricClouds.MAX_LAYERS
		var cloud = o.get_property(&"cloud")
		var layer = o.get_property(&"layer")
		if shown.filter(func(l): return CloudLayer.is_sheet(l.type) == is_sheet.call(o)).size() >= limit:
			push_warning("IrisEnvironment: '%s' is one cloud layer too many: not shown" % o.get_name())
			continue
		var one := CloudLayer.new()
		one.type = cloud_type(int(cloud.type))
		one.coverage = cloud_coverage(float(cloud.coverage))
		one.base = float(layer.base)
		one.top = one.base + maxf(float(layer.thickness), THINNEST_LAYER)
		shown.append(one)
	return shown


## The direction that a wind towards east (x) and north (y) comes from (degrees).
static func _comes_from(wind: Vector2) -> float:
	return fposmod(rad_to_deg(atan2(-wind.x, -wind.y)), 360.0)


func _apply_sea(conditions: Array[SenObject]) -> void:
	if ocean == null:
		return
	for o in conditions:
		if o.is_a("netn.WaterSurface") and o.get_property(&"seaState") != null:
			_set_value(ocean, &"sea_wind", SEA_WIND[clampi(int(o.get_property(&"seaState")), 0, SEA_WIND.size() - 1)])
	var waters := conditions.filter(func(o: SenObject): return o.is_a("netn.WaterSurface")) as Array[SenObject]
	var tides := _values(waters, &"tide")
	if not tides.is_empty():
		_set_value(ocean, &"tide_mode", Ocean.TideMode.FIXED)
		_set_value(ocean, &"tide", clampf(_average(tides), -10.0, 10.0))
	var swells := _values(waters, &"swell")
	if not swells.is_empty():
		var swell: Variant = swells[-1]
		_set_value(ocean, &"swell_height", clampf(float(swell.height), 0.0, 15.0))
		# without a period it follows from the length (deep water)
		var period := float(swell.period) if float(swell.period) > 0.0 else sqrt(TAU * maxf(float(swell.length), 0.0) / 9.81)
		if period > 0.0:
			_set_value(ocean, &"swell_period", clampf(period, 6.0, 20.0))
		_set_value(ocean, &"swell_from", fposmod(float(swell.direction) + 180.0, 360.0)) # the host says where it goes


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
		SenNetnMetoc.CloudTypeEnum32.cirrus:
			return CloudLayer.Type.CIRRUS
		SenNetnMetoc.CloudTypeEnum32.cirrocumulus:
			return CloudLayer.Type.CIRROCUMULUS
		SenNetnMetoc.CloudTypeEnum32.cirrostratus:
			return CloudLayer.Type.CIRROSTRATUS
		SenNetnMetoc.CloudTypeEnum32.altocumulus:
			return CloudLayer.Type.ALTOCUMULUS
		SenNetnMetoc.CloudTypeEnum32.altostratus:
			return CloudLayer.Type.ALTOSTRATUS
		SenNetnMetoc.CloudTypeEnum32.stratocumulus:
			return CloudLayer.Type.STRATOCUMULUS
		SenNetnMetoc.CloudTypeEnum32.nimbostratus, SenNetnMetoc.CloudTypeEnum32.stratus:
			return CloudLayer.Type.STRATUS
		SenNetnMetoc.CloudTypeEnum32.cumulonimbus:
			return CloudLayer.Type.CUMULONIMBUS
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
