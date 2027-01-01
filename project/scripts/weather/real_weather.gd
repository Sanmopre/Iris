class_name RealWeather
extends Node
## The weather of a real day, where the camera is: taken from the American forecast GFS (GfsArchive) and sent over Sen like any
## host would (netn.Weather, LandSurface, TroposphereLayer, WaterSurface and iris.WeatherDetails on ig.env), so that
## IrisEnvironment shows it here and on every other Iris that listens. It follows the clock, from one step of the model (3 hours)
## to the next, and the camera, when that has moved far.
##
## Started from the debug panel ("Weather of a real day"), with the option `--weather=2021-01-09T12:00` of Iris, or without Iris by
## scripts/weather/send_weather.gd.

signal changed

enum State { OFF, LOADING, SHOWN, FAILED }

@export var clock: CelestialClock
@export var atmosphere: Atmosphere
## Session and bus the objects go to.
@export var bus := "ig.env"
## Another place is asked about when the camera has moved so far (km), and the objects are renewed so often (s).
@export var again_after := 15.0
@export var renew_every := 2.0

var state := State.OFF
## What is shown or what went wrong, for people.
var text := "off"
## The weather that is shown now (WeatherReport.make).
var report := {}
## The place, when there is no camera (degrees); NAN: the camera's.
var latitude := NAN
var longitude := NAN

var _archive: GfsArchive
var _thread: Thread
var _fetched := {} # from the thread
var _steps := {} # step -> name -> Grib2Field
var _south := -90.0
var _retry_at := 0
var _next := 0.0
var _shown_for := [] # what the last report was made for
var _objects := {} # name -> local object


func _ready() -> void:
	var day = IrisSpeedTest.option("--weather")
	if day != null:
		start.call_deferred(str(day))


func _exit_tree() -> void:
	stop()


## Shows the weather of a day. day: "2021-01-09", "2021-01-09T12:00" (UTC), which also sets the clock, or "": the clock's time.
func start(day := "") -> bool:
	if day != "":
		var time := time_of(day)
		if time < 0.0:
			_tell(State.FAILED, "'%s' is no day: 2021-01-09 or 2021-01-09T12:00" % day)
			return false
		if clock != null:
			clock.unix_time = time
			clock.time_changed.emit(time)
	_next = 0.0
	_retry_at = 0
	_shown_for = []
	_tell(State.LOADING, "asking for the forecast")
	return true


## Unix time of a day with or without an hour (noon); -1: not a day.
static func time_of(day: String) -> float:
	var part := day.strip_edges().trim_suffix("Z").replace(" ", "T").split("T")
	var look := RegEx.create_from_string("^\\d{4}-\\d{2}-\\d{2}$")
	if look.search(part[0]) == null:
		return -1.0
	var hour := part[1] if part.size() > 1 else "12:00"
	if hour.count(":") == 0:
		hour += ":00"
	if hour.count(":") == 1:
		hour += ":00"
	return Time.get_unix_time_from_datetime_string(part[0] + "T" + hour)


func stop() -> void:
	if _archive != null:
		_archive.cancelled = true
	if _thread != null:
		_thread.wait_to_finish()
		_thread = null
	for key in _objects:
		_objects[key].unpublish()
	_objects.clear()
	_steps.clear()
	report = {}
	_tell(State.OFF, "off")


func _tell(new_state: State, words: String) -> void:
	if new_state == state and words == text:
		return
	state = new_state
	text = words
	changed.emit()


func _process(delta: float) -> void:
	if state == State.OFF:
		return
	if _thread != null and not _thread.is_alive():
		_thread.wait_to_finish()
		_thread = null
		if _fetched.fields.is_empty():
			_retry_at = Time.get_ticks_msec() + 30000
			_tell(State.FAILED, _archive.error)
		else:
			_steps[_fetched.step] = _fetched.fields
			_next = 0.0
	_next -= delta
	if _next > 0.0:
		return
	_next = renew_every
	var place := _place()
	var time := clock.unix_time if clock != null else Time.get_unix_time_from_system()
	var before := GfsArchive.step_before(time)
	if place.x < _south + 2.0:
		_steps.clear() # the fields that are there do not reach so far south
	for step in _steps.keys():
		if step != before and step != before + GfsArchive.STEP:
			_steps.erase(step)
	for step in [before, before + GfsArchive.STEP]:
		if not _steps.has(step):
			_fetch(step, place.x)
			if _steps.is_empty():
				return
			break
	_show(time, before, place)


func _place() -> Vector2:
	if not is_nan(latitude):
		return Vector2(latitude, longitude)
	if atmosphere != null and atmosphere.celestial_lights != null:
		return Vector2(atmosphere.celestial_lights.observer_latitude, atmosphere.celestial_lights.observer_longitude)
	return Vector2(40.4168, -3.7038)


func _fetch(step: int, around: float) -> void:
	if _thread != null:
		if _steps.is_empty():
			_tell(State.LOADING, "fetching the forecast: %d %%" % roundi(_archive.progress * 100.0))
		return
	if Time.get_ticks_msec() < _retry_at:
		return
	if _steps.is_empty():
		_south = clampf(floorf(around) - 8.0, -90.0, 89.0)
		_tell(State.LOADING, "fetching the forecast")
	if _archive == null:
		_archive = GfsArchive.new()
		GfsArchive.tidy()
	_archive.cancelled = false
	_thread = Thread.new()
	_thread.start(func() -> void: _fetched = {"step": step, "fields": _archive.fetch(step, _south)})


func _show(time: float, before: int, place: Vector2) -> void:
	# Within a few minutes and kilometres it is the same
	var now := [floori(time / 300.0), _steps.has(before), _steps.has(before + GfsArchive.STEP)]
	if not _shown_for.is_empty() and _shown_for[0] == now and _far(place, _shown_for[1]) < again_after:
		return
	_shown_for = [now, place]
	var after := before + GfsArchive.STEP
	var column := {}
	if _steps.has(before) and _steps.has(after):
		column = WeatherReport.blend(GfsArchive.column(_steps[before], place.x, place.y), GfsArchive.column(_steps[after], place.x, place.y),
				(time - before) / GfsArchive.STEP)
	else:
		column = GfsArchive.column(_steps.values()[0], place.x, place.y)
	report = WeatherReport.make(column)
	_publish(report, place)
	_tell(State.SHOWN, words(report, time))


static func _far(a: Vector2, b: Vector2) -> float:
	return Vector2(a.x - b.x, wrapf(a.y - b.y, -180.0, 180.0) * cos(deg_to_rad(a.x))).length() * 111.32


## A report in one line.
static func words(r: Dictionary, time: float) -> String:
	var out := PackedStringArray(["%.0f °C" % r.temperature])
	if r.rain > 0.0:
		out.append("%s %.1f mm/h" % ["snow" if r.snows else "rain", r.rain])
	if r.fog > 0.0:
		out.append("fog, %d m" % r.fog)
	if r.snow > 0.0:
		out.append("%d cm of snow%s" % [roundi(r.snow * 100.0), " above %d m" % roundi(r.snow_line) if r.snow_line >= 0.0 else ""])
	out.append("wind %.0f m/s" % r.wind.length())
	if r.clouds.is_empty():
		out.append("clear")
	for c in r.clouds:
		out.append("%s %d %% from %d m" % [SenNetnMetoc.CloudTypeEnum32.find_key(c.type), roundi(c.cover), roundi(c.base / 10.0) * 10])
	return Time.get_datetime_string_from_unix_time(int(time), true).left(16) + "Z: " + ", ".join(out)


# --- The objects --------------------------------------------------------------------------

static func _wind(w: Vector2) -> Dictionary:
	return {"direction": fposmod(rad_to_deg(atan2(-w.x, -w.y)), 360.0), "horizontalSpeed": w.length(), "verticalSpeed": 0.0}


func _object(key: String, type: Variant) -> Variant:
	if not _objects.has(key):
		_objects[key] = type.new("real_weather_" + key)
	return _objects[key]


func _send(key: String) -> void:
	var object = _objects[key]
	if object.is_published():
		return
	var id := ("iris real weather " + key).md5_buffer()
	var values := {} if key == "details" else {"uniqueId": Array(id), "nameNonSen": null, "serviceId": Array(id), "geoReference": null}
	var failed: int = object.publish(bus, values)
	if failed != OK:
		push_warning("RealWeather: '%s' cannot be published on %s" % [key, bus])


func _publish(r: Dictionary, place: Vector2) -> void:
	const Falls := SenNetnMetoc.PrecipitationTypeEnum32
	const Haze := SenNetnMetoc.HazeTypeEnum32
	var land = _object("ground", SenNetnMetoc.LandSurfaceBase)
	land.wind = _wind(r.wind)
	land.temperature = r.temperature
	land.humidity = r.humidity
	land.precipitation = {"type": Falls.noPrecipitation if r.rain <= 0.0 else (Falls.snow if r.snows else Falls.rain), "intensity": r.rain}
	land.visibilityRange = r.visibility
	land.snow = {"depth": r.snow, "density": 200.0}
	_send("ground")

	var fog = _object("fog", SenNetnMetoc.TroposphereLayerBase)
	# Over the ground of the place as Iris has it; the model's is smoother
	fog.haze = {"type": Haze.fog if r.fog > 0.0 and not r.sea_fog else Haze.none, "density": 0.0}
	fog.visibilityRange = r.fog
	var height := 0.0
	if atmosphere != null and atmosphere.celestial_lights != null:
		height = _ground_height()
	fog.layer = {"base": height - 300.0, "thickness": 420.0}
	_send("fog")

	for i in 4:
		var layer = _object("clouds_%d" % i, SenNetnMetoc.TroposphereLayerBase)
		if i < r.clouds.size():
			var c: Dictionary = r.clouds[i]
			layer.cloud = {"type": c.type, "coverage": c.cover, "density": 0.0}
			layer.layer = {"base": c.base, "thickness": c.top - c.base}
		else:
			layer.cloud = {"type": SenNetnMetoc.CloudTypeEnum32.noCloud, "coverage": 0.0, "density": 0.0}
			layer.layer = {"base": 0.0, "thickness": 0.0}
		layer.wind = _wind(r.wind_aloft)
		_send("clouds_%d" % i)

	var sea = _object("sea", SenNetnMetoc.WaterSurfaceBase)
	var degree := 0
	for i in IrisEnvironment.SEA_WIND.size():
		if r.wind.length() >= IrisEnvironment.SEA_WIND[i]:
			degree = i
	sea.seaState = degree
	sea.wind = _wind(r.wind)
	_send("sea")

	var details = _object("details", SenWeather.WeatherDetailsBase)
	details.snowLine = r.snow_line if r.snow_line >= 0.0 else null
	details.ice = null
	details.seaFog = {"thickness": 180.0, "amount": 0.9} if r.sea_fog else null
	details.lensClouds = {"base": 4800.0, "thickness": 1500.0, "amount": r.lens_clouds} if r.lens_clouds > 0.0 else null
	_send("details")


func _ground_height() -> float:
	var camera := IrisNodes.find(get_tree(), &"GeoCamera")
	if camera != null:
		var h = camera.terrain_height_now()
		if h != null and not is_nan(h):
			return h
		return maxf(camera.height - 300.0, 0.0)
	return 0.0
