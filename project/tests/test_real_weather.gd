extends SceneTree
## Headless test of the weather of a real day (RealWeather and what it is made of), without the network:
##   godot --headless --path project -s res://tests/test_real_weather.gd
## With -- --network it also fetches the big snow in Madrid of January 2021 from the archive.

var _failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  ", "ok  " if ok else "FAIL", " ", what)
	if not ok:
		_failures += 1


func near(a: float, b: float, tolerance := 0.01) -> bool:
	return absf(a - b) <= tolerance


## A calm, clear day at 700 m above the sea; changes: what is different.
func column(changes := {}, cover := {}) -> Dictionary:
	var c := {"pressure": 101325.0, "visibility": 24135.0, "ground": 700.0, "snow": 0.0, "temperature": 288.15, "humidity": 50.0,
			"wind_east": 3.0, "wind_north": 4.0, "rain": 0.0, "is_snow": 0.0, "unstable": 0.0, "freezing": 3000.0, "land": 1.0,
			"east_850": 8.0, "north_850": 0.0, "east_500": 10.0, "north_500": 0.0, "around": [Vector2(700, 0), Vector2(1200, 0)]}
	c.merge(changes, true)
	var covers := PackedFloat32Array()
	for level in GfsArchive.LEVELS:
		covers.append(cover.get(level, 0.0))
	c["cover"] = covers
	return c


func kinds(report: Dictionary) -> Array:
	return report.clouds.map(func(l): return l.type)


func run() -> void:
	const Cloud := SenNetnMetoc.CloudTypeEnum32
	print("== a field of the forecast (GRIB2)")
	# The depth of the snow on 9 January 2021, 12 UTC, as GDAL reads the same file
	var bytes := FileAccess.get_file_as_bytes("res://tests/data/gfs_snow_2021-01-09.grb2")
	var snow := Grib2Field.read(bytes)
	check(snow.error == "" and snow.columns == 720 and snow.rows == 361 and near(snow.north, 90.0), "the grid (%d x %d) %s" % [snow.columns, snow.rows, snow.error])
	check(near(snow.point(0, 0), 0.36, 0.0001) and near(snow.point(360, 0), 0.36, 0.0001), "snow at the pole")
	check(is_nan(snow.point(1072 % 720, 99)) and snow.point(0, 100) == 0.0, "none over the sea, zero in Castellon")
	check(snow.at(40.5, -4.0) > 0.05 and near(snow.at(40.5, -4.0), snow.point(-8, 99)), "snow near Madrid: %.2f m" % snow.at(40.5, -4.0))
	check(near(snow.at(40.5, -3.75), (snow.point(-8, 99) + snow.point(-7, 99)) * 0.5, 0.001), "between two points")
	var part := Grib2Field.read(bytes, 30.0)
	check(part.rows < 130 and part.values.slice(0, 720 * 100) .size() == 72000 and near(part.at(40.5, -4.0), snow.at(40.5, -4.0)), "only the north of it")
	check(Grib2Field.read(PackedByteArray([1, 2, 3])).error != "" and Grib2Field.read(bytes.slice(0, 5000)).error != "", "rubbish and half a file are refused")

	print("== the archive")
	var noon := 1610193600 # 2021-01-09 12:00
	check(RealWeather.time_of("2021-01-09") == noon and RealWeather.time_of("2021-01-09T12:00Z") == noon and RealWeather.time_of("2021-01-09 12") == noon, "a day, with and without its hour")
	check(RealWeather.time_of("yesterday") < 0.0, "not a day")
	check(GfsArchive.path_of(GfsArchive.run_of(noon)) == "/gfs.20210109/06/gfs.t06z.pgrb2.0p50.f006", "the file of that hour")
	check(GfsArchive.path_of(GfsArchive.run_of(noon + 3 * 3600)) == "/gfs.20210109/12/gfs.t12z.pgrb2.0p50.f003", "and 3 hours later")
	check(GfsArchive.path_of(GfsArchive.run_of(1784635200)).begins_with("/gfs.20260721/06/atmos/"), "newer ones lie in another folder")
	check(GfsArchive.run_of(noon + 86400, noon).y == 24, "of a day that is still to come the newest forecast")
	var index := "1:0:d=2021010906:PRMSL:mean sea level:6 hour fcst:\n2:100:d=2021010906:PRATE:surface:0-6 hour ave fcst:\n3:250:d=2021010906:PRATE:surface:6 hour fcst:\n4:300:d=2021010906:TCDC:500 mb:6 hour fcst:\n"
	check(GfsArchive.records(index) == {"pressure": Vector2i(0, 99), "rain": Vector2i(250, 299), "cover_500": Vector2i(300, -1)}, "where the fields are in it")

	print("== what the weather is")
	var r := WeatherReport.make(column())
	check(r.clouds.is_empty() and r.rain == 0.0 and r.visibility == 0.0 and r.snow_line < 0.0 and near(r.temperature, 15.0) and near(r.wind.length(), 5.0), "a clear day")
	r = WeatherReport.make(column({}, {850: 30.0}))
	check(kinds(r) == [Cloud.cumulus] and r.clouds[0].base > 1000.0 and r.clouds[0].top < 2200.0, "cumulus %s" % [r.clouds])
	r = WeatherReport.make(column({}, {600: 50.0, 550: 40.0, 300: 95.0, 250: 90.0}))
	check(kinds(r) == [Cloud.altocumulus, Cloud.cirrostratus], "a mackerel sky under a high veil")
	r = WeatherReport.make(column({"rain": 2.0 / 3600.0}, {900: 90.0, 850: 100.0, 800: 100.0, 750: 100.0, 700: 95.0}))
	check(kinds(r) == [Cloud.nimbostratus] and near(r.rain, 2.0) and not r.snows and near(r.snow_line, 2700.0), "rain, and snow on high mountains")
	r = WeatherReport.make(column({"rain": 6.0 / 3600.0, "unstable": 1500.0}, {850: 40.0, 500: 60.0, 300: 80.0}))
	check(r.clouds[0].type == Cloud.cumulonimbus and r.clouds[0].top > 8000.0, "a storm")
	r = WeatherReport.make(column({"rain": 1.0 / 3600.0, "is_snow": 1.0, "freezing": 300.0, "snow": 0.1, "around": [Vector2(700, 0.1), Vector2(600, 0.08)]}, {850: 100.0}))
	check(r.snows and near(r.snow, 0.1) and r.snow_line < 0.0, "snow everywhere")
	r = WeatherReport.make(column({"around": [Vector2(700, 0.0), Vector2(1500, 0.5)]}))
	check(near(r.snow, 0.3) and near(r.snow_line, 1500.0), "snow on the mountains only")
	r = WeatherReport.make(column({"visibility": 200.0}))
	check(near(r.fog, 200.0) and not r.sea_fog and r.visibility == 0.0, "fog")
	check(WeatherReport.make(column({"visibility": 200.0, "land": 0.0})).sea_fog, "fog over the sea")
	r = WeatherReport.make(column({"visibility": 120.0, "rain": 1.3 / 3600.0}))
	check(r.fog == 0.0 and near(r.visibility, 3000.0), "what falls hides the view by itself, it is no fog")
	r = WeatherReport.make(WeatherReport.blend(column(), column({"wind_east": 9.0, "snow": NAN}, {850: 100.0}), 0.5))
	check(near(r.wind.x, 6.0) and near(r.clouds[0].cover, 50.0), "half way between two steps")
	for what in [NAN, 0.0]:
		var nothing := column()
		for key in GfsArchive.FIELDS:
			nothing[key] = what
		r = WeatherReport.make(nothing)
		check(not is_nan(r.temperature) and not is_nan(r.wind.x) and not is_nan(r.snow), "a file without numbers does no harm")

	if IrisSpeedTest.option("--network") != null:
		print("== from the archive")
		var archive := GfsArchive.new()
		var fields := archive.fetch(noon, 30.0)
		check(fields.size() == GfsArchive.FIELDS.size() + GfsArchive.LEVELS.size(), "all fields (%d) %s" % [fields.size(), archive.error])
		r = WeatherReport.make(GfsArchive.column(fields, 40.42, -3.7))
		check(r.snows and r.snow > 0.1, RealWeather.words(r, noon))
	print("RESULT: %s" % ("ok" if _failures == 0 else "%d failures" % _failures))
	quit(1 if _failures > 0 else 0)
