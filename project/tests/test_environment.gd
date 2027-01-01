extends SceneTree
## Headless test of IrisEnvironment: the weather (netn.*) and the time (ig_interface.CelestialSphere) of a host, with this
## script acting as the host:
##   godot --headless --path project -s res://tests/test_environment.gd
##
## Publishes the objects on ig.env, which Iris queries, and checks what reaches the clock, the atmosphere, the clouds and the
## sea: every kind of precipitation, fog, cloud layers, several conditions together, the ones it has to leave alone, and
## Iris' own values coming back when the host leaves.

const TIMEOUT := 5.0
const BUS := "ig.env"
const Rain := SenNetnMetoc.PrecipitationTypeEnum32
const Haze := SenNetnMetoc.HazeTypeEnum32
const Cloud := SenNetnMetoc.CloudTypeEnum32

var _failures := 0
var _number := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  ", "ok  " if ok else "FAIL", " ", what)
	if not ok:
		_failures += 1


func until(condition: Callable, timeout := TIMEOUT) -> bool:
	var start := Time.get_ticks_msec()
	while not condition.call():
		if Time.get_ticks_msec() - start > timeout * 1000.0:
			return false
		await process_frame
	return true


func near(a: float, b: float, tolerance := 0.01) -> bool:
	return absf(a - b) <= tolerance


func id() -> Dictionary:
	_number += 1
	var bytes := []
	bytes.resize(16)
	bytes.fill(_number)
	return {"uniqueId": bytes, "nameNonSen": null, "serviceId": bytes, "geoReference": null}


func run() -> void:
	var main: Node = load("res://main.tscn").instantiate()
	main.get_node("DebugPanel").start_visible = false
	root.add_child(main)
	var environment: IrisEnvironment = main.get_node("IrisEnvironment")
	var clock: CelestialClock = main.get_node("CelestialClock")
	var air: Atmosphere = main.get_node("Atmosphere")
	var clouds: VolumetricClouds = main.get_node("VolumetricClouds")
	var ocean: Node = main.get_node("Ocean")
	await process_frame

	print("== time")
	var noon := Time.get_unix_time_from_datetime_string("2026-06-21T12:00:00")
	var sphere := SenCelestialSphere.CelestialSphereBase.new("time")
	sphere.currentTime = int(noon) * 1000000000
	sphere.frozen = true
	check(sphere.publish(BUS) == OK, "ig_interface.CelestialSphere published")
	check(await until(func(): return near(clock.unix_time, noon)), "the clock has the host's time (%s)" % clock.get_utc_string())
	check(clock.paused, "a frozen time stops the clock")
	sphere.frozen = false
	check(await until(func(): return not clock.paused and clock.unix_time > noon + 0.1), "and it runs on by itself")
	var before := clock.unix_time
	sphere.currentTime = int((before - 0.2) * 1e9)
	for i in 10:
		await process_frame
	check(clock.unix_time > before, "a late update does not turn it back")
	sphere.currentTime = int((noon + 36000.0) * 1e9)
	check(await until(func(): return near(clock.unix_time, noon + 36000.0, 2.0)), "ten hours later (%s)" % clock.get_utc_string())

	print("== weather at the ground")
	var plants: PlantWind = main.get_node("PlantWind")
	var own := {
		"coverage": clouds.coverage, "floor": clouds.cloud_floor, "wind": clouds.wind, "sea": ocean.sea_wind,
		"air_wind": air.wind_speed, "visibility": air.visibility, "extra": clouds.extra_layers.size(),
	}
	var weather := SenNetnMetoc.WeatherBase.new("weather")
	weather.wind = {"direction": 270.0, "horizontalSpeed": 12.0, "verticalSpeed": 0.0}
	weather.precipitation = {"type": Rain.rain, "intensity": 4.0}
	weather.visibilityRange = 9000.0
	check(weather.publish(BUS, id()) == OK, "netn.Weather published")
	check(await until(func(): return environment.has_weather() and near(air.wind_speed, 12.0)), "wind speed (%.1f m/s)" % air.wind_speed)
	check(near(air.wind_direction, 270.0, 0.1), "from the west (%.1f)" % air.wind_direction)
	check(plants.breeze == 0.0 and plants.wanted_wind().is_equal_approx(Vector2(12, 0)), "the trees bend to the east (%s)" % plants.wanted_wind())
	check(clouds.wind.is_equal_approx(Vector2(12, 0)), "the clouds drift to the east (%s)" % clouds.wind)
	check(air.precipitation == Precipitation.Type.RAIN and near(air.precipitation_intensity, 0.5), "4 mm/h of rain is half the intensity")
	check(near(air.visibility, 9000.0), "visibility 9 km")
	check(near(clouds.coverage, own.coverage), "clouds that nobody tells of stay as they are")
	for pair in [[Rain.snow, Precipitation.Type.SNOW], [Rain.hail, Precipitation.Type.HAIL],
			[Rain.freezingRain, Precipitation.Type.RAIN], [Rain.noPrecipitation, Precipitation.Type.NONE]]:
		weather.precipitation = {"type": pair[0], "intensity": 20.0}
		check(await until(func(): return air.precipitation == pair[1]), "precipitation %s" % Rain.find_key(pair[0]))

	print("== several together")
	weather.precipitation = {"type": Rain.rain, "intensity": 8.0}
	var second := SenNetnMetoc.LandSurfaceBase.new("land")
	second.wind = {"direction": 0.0, "horizontalSpeed": 12.0, "verticalSpeed": 0.0}
	second.precipitation = {"type": Rain.snow, "intensity": 2.0}
	second.visibilityRange = 3000.0
	check(second.publish(BUS, id()) == OK, "netn.LandSurface published")
	check(await until(func(): return near(air.visibility, 3000.0)), "the shortest visibility")
	check(near(air.wind_direction, 315.0, 0.1) and near(air.wind_speed, 12.0 / sqrt(2.0)), "the average wind (%.0f, %.1f m/s)"
			% [air.wind_direction, air.wind_speed])
	check(air.precipitation == Precipitation.Type.SNOW and near(air.precipitation_intensity, 0.25), "snow wins over rain")
	second.unpublish()
	check(await until(func(): return near(air.visibility, 9000.0) and air.precipitation == Precipitation.Type.RAIN), "the first one alone again")

	print("== wet and white ground")
	var ground: GroundWeather = main.get_node("GroundWeather")
	check(await until(func(): return ground.wetness > 0.0), "the rain wets the ground")
	var land := SenNetnMetoc.LandSurfaceBase.new("surface")
	land.snow = {"depth": 0.12, "density": 100.0}
	check(land.publish(BUS, id()) == OK, "netn.LandSurface with snow published")
	check(await until(func(): return near(ground.snow_depth, 0.12, 0.001)), "12 cm of snow, though it rains (%.3f m)" % ground.snow_depth)
	check(near(ground.fixed_wetness, -1.0), "the host says nothing of moisture: that follows the rain")
	land.moisture = SenNetnMetoc.SurfaceMoistureEnum16.flooded
	check(await until(func(): return near(ground.puddles, 0.7) and near(ground.wetness, 1.0)), "flooded: puddles")
	land.moisture = SenNetnMetoc.SurfaceMoistureEnum16.dry
	check(await until(func(): return near(ground.puddles, 0.0) and near(ground.wetness, 0.0)), "dry")
	land.unpublish()
	check(await until(func(): return near(ground.fixed_snow_depth, -1.0) and ground.wetness > 0.0), "without it the weather goes on")

	print("== dust")
	var dust := SenNetnMetoc.WeatherBase.new("calima")
	dust.haze = {"type": Haze.dust, "density": 0.0}
	dust.visibilityRange = 4000.0
	check(dust.publish(BUS, id()) == OK, "dust published")
	check(await until(func(): return near(air.dust_visibility, 4000.0)), "one sees 4 km in the dust")
	check(near(air.visibility, 9000.0), "and the haze stays at 9 km")
	dust.unpublish()
	check(await until(func(): return near(air.dust_visibility, 0.0)), "the dust is gone")

	print("== clouds and fog")
	var fog := SenNetnMetoc.TroposphereLayerBase.new("fog")
	fog.layer = {"base": 100.0, "thickness": 200.0}
	fog.haze = {"type": Haze.fog, "density": 0.0}
	fog.visibilityRange = 400.0
	check(fog.publish(BUS, id()) == OK, "a netn.TroposphereLayer with fog published")
	check(await until(func(): return near(air.fog_visibility, 400.0)), "fog visibility 400 m")
	check(near(air.fog_base, 100.0) and near(air.fog_top, 300.0), "from 100 to 300 m")
	check(near(air.visibility, 9000.0), "the haze stays at 9 km")
	check(near(clouds.coverage, own.coverage), "a layer without clouds changes no clouds")
	fog.haze = {"type": Haze.none, "density": 0.0}
	check(await until(func(): return near(air.fog_visibility, 0.0)), "and it lifts")
	var layers := []
	for l in [["high", Cloud.cirrus, 25.0, 9000.0, 500.0], ["low", Cloud.stratus, 100.0, 600.0, 400.0], ["middle", Cloud.altocumulus, 50.0, 3000.0, 800.0]]:
		var layer := SenNetnMetoc.TroposphereLayerBase.new(l[0])
		layer.cloud = {"type": l[1], "coverage": l[2], "density": 0.0}
		layer.layer = {"base": l[3], "thickness": l[4]}
		layer.wind = {"direction": 180.0, "horizontalSpeed": 20.0, "verticalSpeed": 0.0}
		check(layer.publish(BUS, id()) == OK, "%s clouds published" % l[0])
		layers.append(layer)
	check(await until(func(): return clouds.extra_layers.size() == 2), "three layers of clouds")
	check(clouds.cloud_type == CloudLayer.Type.STRATUS and near(clouds.coverage, 1.0) and near(clouds.cloud_floor, 600.0)
			and near(clouds.cloud_ceiling, 1000.0), "the lowest is the main one: stratus, overcast, 600 to 1000 m")
	if clouds.extra_layers.size() == 2:
		check(clouds.extra_layers[0].type == CloudLayer.Type.ALTOCUMULUS and near(clouds.extra_layers[0].coverage, 0.72)
				and near(clouds.extra_layers[0].top, 3800.0), "then altocumulus, scattered, up to 3800 m")
		check(clouds.extra_layers[1].type == CloudLayer.Type.CIRRUS, "and a sheet of cirrus")
	check(clouds.wind.is_equal_approx(Vector2(0, 20)), "with the wind of the layers (%s)" % clouds.wind)
	check(clouds.active_layers().size() == 3, "VolumetricClouds draws all three")
	for layer in layers:
		layer.cloud = {"type": Cloud.noCloud, "coverage": 0.0, "density": 0.0}
	check(await until(func(): return clouds.active_layers().is_empty()), "noCloud in every layer: a clear sky")

	print("== details: snow line, ice, lens clouds, fog on the sea")
	var details := SenWeather.WeatherDetailsBase.new("details")
	details.snowLine = 1200.0
	details.ice = 0.6
	details.lensClouds = {"base": 4000.0, "thickness": 800.0, "amount": 0.5}
	details.seaFog = {"thickness": 150.0, "amount": 1.0}
	check(details.publish(BUS) == OK, "an iris.WeatherDetails published")
	check(await until(func(): return near(air.snow_line, 1200.0)), "snow begins at 1200 m")
	check(near(ground.ice, 0.6), "ice on the roads (%.2f)" % ground.ice)
	var kinds := func() -> Array: return clouds.active_layers().map(func(l): return l.type)
	check(await until(func(): return CloudLayer.Type.LENTICULAR in kinds.call() and CloudLayer.Type.SEA_FOG in kinds.call()), "lens clouds and fog on the sea")
	details.snowLine = null
	details.ice = null
	details.lensClouds = null
	details.seaFog = null
	check(await until(func(): return near(air.snow_line, -1.0) and clouds.active_layers().is_empty()), "and all of it goes again")

	print("== sea")
	var sea := SenNetnMetoc.WaterSurfaceBase.new("sea")
	sea.seaState = SenNetnMetoc.SeaStateEnum16.rough
	check(sea.publish(BUS, id()) == OK, "netn.WaterSurface published")
	check(await until(func(): return near(ocean.sea_wind, 15.0)), "a rough sea is raised by 15 m/s (%.1f)" % ocean.sea_wind)

	sea.tide = -1.25
	sea.swell = SenNetnMetoc.WaveStruct.from_dict({"length": 250.0, "height": 2.5, "period": 13, "direction": 120.0})
	check(await until(func(): return near(ocean.tide, -1.25) and ocean.tide_mode == Ocean.TideMode.FIXED), "the host's tide (%.2f m)" % ocean.tide)
	check(await until(func(): return near(ocean.swell_height, 2.5) and near(ocean.swell_period, 13.0)), "its swell (%.1f m, %.0f s)" % [ocean.swell_height, ocean.swell_period])
	check(near(ocean.swell_from, 300.0), "which goes to 120 degrees and comes from %.0f" % ocean.swell_from)

	print("== weather of one place")
	var local := SenNetnMetoc.WeatherBase.new("local")
	local.visibilityRange = 50.0
	var statics := id()
	statics["geoReference"] = SenNetnMetoc.GeoReferenceVariant.make(0, {"latitude": 40.0, "longitude": -3.0})
	check(local.publish(BUS, statics) == OK, "netn.Weather with a geoReference published")
	for i in 30:
		await process_frame
	check(near(air.visibility, 9000.0), "it does not count everywhere (visibility %.0f m)" % air.visibility)

	check(air.areas.size() == 1 and near(air.areas[0].visibility, 50.0) and near(air.areas[0].latitude, 40.0), "but around that point it does")
	check(air.precipitation_at(40.0, -3.0, 500.0).type == air.precipitation, "what it does not say is as everywhere")

	print("== a storm with snow on the ground")
	var circle := id()
	circle["geoReference"] = SenNetnMetoc.GeoReferenceVariant.make(1, {"centerPoint": {"latitude": 42.0, "longitude": 1.0}, "radius": 20000.0})
	var storm_land := SenNetnMetoc.LandSurfaceBase.new("storm_land")
	storm_land.wind = {"direction": 90.0, "horizontalSpeed": 20.0, "verticalSpeed": 0.0}
	storm_land.precipitation = {"type": Rain.rain, "intensity": 15.0}
	storm_land.snow = {"depth": 0.12, "density": 0.0}
	check(storm_land.publish(BUS, circle) == OK, "netn.LandSurface of a circle published")
	check(await until(func(): return air.areas.any(func(area): return near(area.fixed_snow_depth, 0.12) and not area.own_clouds)), "a place without clouds of its own has its snow")
	var around := circle.duplicate(true)
	around.uniqueId = id().uniqueId
	var tower := SenNetnMetoc.TroposphereLayerBase.new("storm_clouds")
	tower.layer = {"base": 1000.0, "thickness": 8000.0}
	tower.cloud = {"type": Cloud.cumulonimbus, "coverage": 95.0, "density": 0.0}
	check(tower.publish(BUS, around) == OK, "and netn.TroposphereLayer of the same")
	check(await until(func(): return air.areas.size() == 2 and air.areas.any(func(a): return a.own_clouds and a.precipitation == Precipitation.Type.RAIN)), "both make one area")
	var storm: WeatherArea = air.areas.filter(func(a): return near(a.latitude, 42.0))[0]
	check(storm.is_round and near(storm.half_size.x, 20000.0) and near(storm.edge, 4000.0), "20 km around, with a soft border")
	check(storm.clouds.size() == 1 and storm.clouds[0].type == CloudLayer.Type.CUMULONIMBUS and near(storm.clouds[0].base, 1000.0) and near(storm.clouds[0].top, 9000.0), "its cumulonimbus from 1000 to 9000 m")
	check(near(storm.fixed_snow_depth, 0.12), "12 cm of snow (%.2f)" % storm.fixed_snow_depth)
	var inside: Dictionary = air.precipitation_at(42.0, 1.0, 500.0)
	check(inside.type == Precipitation.Type.RAIN and near(inside.wind_speed, 20.0), "it rains inside, with the wind of the storm")
	check(air.precipitation_at(42.0, 2.0, 500.0).type == air.precipitation, "and not beside it")
	check(near(storm.share_at(42.0, 1.0), 1.0) and storm.share_at(42.0 + 19000.0 / 111320.0, 1.0) < 0.3, "it begins softly")
	tower.unpublish()
	storm_land.unpublish()
	check(await until(func(): return air.areas.size() == 1), "and is gone with its objects")

	print("== the host leaves")
	for object in layers + [weather, details, fog, sea, local, sphere]:
		object.unpublish()
	check(await until(func(): return not environment.has_weather() and not environment.has_time()), "no objects left")
	await process_frame
	check(near(clouds.coverage, own.coverage) and near(clouds.cloud_floor, own.floor) and clouds.wind == own.wind
			and clouds.extra_layers.size() == own.extra, "Iris' own clouds are back")
	check(near(air.wind_speed, own.air_wind) and near(air.visibility, own.visibility) and near(ocean.sea_wind, own.sea)
			and air.precipitation == Precipitation.Type.NONE, "and its own wind, visibility and sea")
	check(plants.breeze > 0.0, "and the breeze in its trees")
	check(not clock.paused and clock.unix_time > noon + 36000.0, "the clock runs on (%s)" % clock.get_utc_string())
	print("== %s" % ("PASS" if _failures == 0 else "%d FAILURES" % _failures))
	quit(1 if _failures > 0 else 0)
