extends SceneTree
## Sends the weather of a real day to Iris over Sen, without Iris itself: a host that needs no account and no key.
##
##   godot --headless --path project -s res://scripts/weather/send_weather.gd -- --weather=2021-01-09T12:00 --place=40.42,-3.70
##
## --weather= the day and the hour (UTC), from 1 January 2021 to 16 days from now
## --place=   latitude, longitude: the whole scene gets the weather of this place
## --bus=     session and bus (ig.env)
## --stand    the time stands still; else it runs on, and the weather with it
##
## Publishes ig_interface.CelestialSphere (the time) and what RealWeather sends. Ends with Ctrl+C.

func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var weather := RealWeather.new()
	var place = IrisSpeedTest.option("--place")
	var day = IrisSpeedTest.option("--weather")
	var at := str(place).split_floats(",") if place != null else PackedFloat64Array()
	if day == null or at.size() != 2 or RealWeather.time_of(str(day)) < 0.0:
		printerr("usage: -- --weather=2021-01-09T12:00 --place=40.42,-3.70 [--bus ig.env] [--stand]")
		quit(2)
		return
	var bus = IrisSpeedTest.option("--bus")
	if bus != null:
		weather.bus = str(bus)
	var clock := CelestialClock.new()
	clock.start_utc = Time.get_datetime_string_from_unix_time(int(RealWeather.time_of(str(day)))) + "Z"
	clock.paused = IrisSpeedTest.option("--stand") != null
	weather.clock = clock
	weather.latitude = at[0]
	weather.longitude = at[1]
	weather.changed.connect(func(): print("[weather] ", weather.text))
	root.add_child(clock)
	root.add_child(weather) # starts by itself: --weather
	var sphere := SenCelestialSphere.CelestialSphereBase.new("real_weather_time")
	sphere.frozen = clock.paused
	sphere.currentTime = int(clock.unix_time * 1e9)
	if sphere.publish(weather.bus) != OK:
		printerr("cannot publish on ", weather.bus)
		quit(1)
		return
	while true:
		await create_timer(1.0).timeout
		if not clock.paused:
			sphere.currentTime = int(clock.unix_time * 1e9)
