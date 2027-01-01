extends SceneTree
## The physics of the iris_ir module, headless (no rendering):
##   godot --headless --path project -s res://tests/test_ir.gd
## Sun position, band radiometry, the materials catalogue (the tileset's when found) and the thermal model's
## surface temperatures against what is measured on real surfaces: sunlit asphalt far above the air, shade near
## it, water warmer than land at night, thin metal under the air on a clear night (radiative cooling), a south
## wall warmer than a north one in winter, a day hotter than its night.

var _failures := 0


func check(ok: bool, what: String) -> void:
	print("  ", "ok  " if ok else "FAIL", " ", what)
	if not ok:
		_failures += 1


func _initialize() -> void:
	print("== sun")
	var env := IREnvironment.new()
	env.latitude = 37.25
	env.longitude = -6.93
	var solstice := Time.get_unix_time_from_datetime_string("2026-06-21T12:30:00")
	var el := rad_to_deg(env.sun_at(solstice).x)
	check(absf(el - 76.2) < 1.5, "Huelva, 21 June 12:30 UTC: sun elevation %.1f deg (76 expected)" % el)
	var dec_noon := Time.get_unix_time_from_datetime_string("2026-12-21T12:30:00")
	el = rad_to_deg(env.sun_at(dec_noon).x)
	check(absf(el - 29.3) < 1.5, "21 December: %.1f deg (29 expected)" % el)
	var irr := env.irradiance(solstice)
	check(irr.x > 750.0 and irr.x < 1050.0, "clear-sky direct normal irradiance %.0f W/m2" % irr.x)

	print("== band radiometry")
	var lw := IRBand.new(8.0, 12.0)
	var mw := IRBand.new(3.0, 5.0)
	var l300 := lw.radiance(300.0)
	check(l300 > 30.0 and l300 < 45.0, "8-12 um radiance of 300 K: %.1f W/(m2 sr)" % l300)
	check(absf(lw.temperature(l300) - 300.0) < 0.01, "radiance -> temperature round trip")
	check(mw.radiance(300.0) < 2.0 and mw.radiance(300.0) > 0.3, "3-5 um radiance of 300 K: %.2f" % mw.radiance(300.0))
	check(mw.slope(300.0) / mw.radiance(300.0) > lw.slope(300.0) / l300, "MWIR has more relative contrast per K")
	check(mw.solar_fraction() > 4.0 * lw.solar_fraction(), "the sun is far brighter in MWIR (%.3f vs %.4f)" %
			[mw.solar_fraction(), lw.solar_fraction()])
	check(lw.extinction(5.0, 10.0, 0.0).x < mw.extinction(5.0, 10.0, 0.0).x, "LWIR sees through haze better")

	print("== materials")
	var mats := IRMaterials.new()
	check(mats.has("asphalt") and mats.has("water") and mats.count() >= 31, "built-in catalogue (%d)" % mats.count())
	var world: String = load("res://scripts/iris_config.gd").find_near(ProjectSettings.globalize_path("res://"),
			"spain_tileset_generator/tiles/world")
	if FileAccess.file_exists(world.path_join("materials.json")):
		check(mats.load_catalogue(world.path_join("materials.json")), "the tileset's materials.json")
		check(mats.load_classes(world.path_join("landcover_classes.json")), "the tileset's landcover_classes.json")
		check(mats.class_rows[1] == mats.row("water") and mats.class_rows[8] == mats.row("asphalt"),
				"class 1 is water, 8 is asphalt")

	check(mats.get_material("painted_metal").eps_lw > 0.8 and mats.get_material("metal_sheet").eps_lw < 0.5,
			"paint emits, bare metal reflects")

	print("== several cameras, each with its band")
	var bands := IRScene.new()
	var cameras: Array[RefCounted] = []
	for i in 10:
		cameras.append(RefCounted.new())
	var slot := func(camera: RefCounted, lo: float, hi: float) -> int:
		return (bands.camera_layers(camera, IRBand.new(lo, hi)) >> IRScene.BAND_SHIFT) & 7
	var a: int = slot.call(cameras[0], 8.0, 14.0)
	var b: int = slot.call(cameras[1], 8.0, 12.0)
	var c: int = slot.call(cameras[2], 3.6, 4.9)
	check(a != b and b != c and a != c and is_equal_approx(bands.bands[a].hi_um, 14.0), "8-14, 8-12 and 3.6-4.9 um: a slot each")
	check(slot.call(cameras[3], 8.0, 14.0) == a and slot.call(cameras[0], 8.0, 14.0) == a, "the same band shares a slot")
	bands.free_band(cameras[0])
	check(bands.bands[a] != null, "a slot stays while a camera uses it")
	bands.free_band(cameras[3])
	check(bands.bands[a] == null and slot.call(cameras[4], 3.4, 5.0) == a, "and is given to the next band afterwards")
	check(slot.call(cameras[1], 3.4, 5.0) == a and bands.bands[b] == null, "a camera that changes its band lets go of the old one")
	for i in 7:
		slot.call(cameras[i], 8.0 + i * 0.1, 12.0)
	slot.call(cameras[7], 3.4, 5.0)
	check(slot.call(cameras[8], 3.5, 5.0) == slot.call(cameras[7], 3.4, 5.0), "a ninth band gets the nearest one")
	bands.free()

	print("== surfaces of the tiles")
	var picture := ImageTexture.create_from_image(Image.create(4, 4, false, Image.FORMAT_RGBA8))
	var blended := func(surface: String, texture: Texture2D) -> StandardMaterial3D:
		var m := StandardMaterial3D.new()
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_texture = texture
		m.set_meta(&"surface_material", surface)
		return m
	check(IRScene._is_film(blended.call("plaster", picture)), "a stain on a wall is not a surface of its own")
	check(not IRScene._is_film(blended.call("glass", null)) and not IRScene._is_film(blended.call("light", picture))
			and not IRScene._is_film(StandardMaterial3D.new()), "panes, lamps and solid surfaces are")

	print("== thermal model (Huelva)")
	var model := IRThermalModel.new(mats)
	var july := Time.get_unix_time_from_datetime_string("2026-07-15T13:00:00")
	model.run_now(env, july)
	var air := env.air_k(july)
	var asphalt := model.surface_temperature("asphalt", 0, false)
	var asphalt_shade := model.surface_temperature("asphalt", 0, true)
	var grass := model.surface_temperature("grass", 0, false)
	check(asphalt - air > 15.0 and asphalt - air < 35.0, "July noon: sunlit asphalt %+.1f K over the air" % (asphalt - air))
	check(asphalt - asphalt_shade > 12.0, "shade cools asphalt by %.1f K" % (asphalt - asphalt_shade))
	check(absf(asphalt_shade - air) < 8.0, "shaded asphalt near the air (%+.1f K)" % (asphalt_shade - air))
	check(grass < asphalt - 8.0, "watered grass is cooler than asphalt (evaporation): %.1f vs %.1f C" % [grass - 273.15,
			asphalt - 273.15])
	var calm := env.duplicate_env()
	calm.wind_ms = 0.5
	var before_dawn := Time.get_unix_time_from_datetime_string("2026-06-19T02:30:00")
	var still := IRThermalModel.new(mats)
	still.run_now(calm, before_dawn)
	var roof := still.surface_temperature("vehicle_paint", 0, false) - calm.air_k(before_dawn)
	var door := still.surface_temperature("vehicle_paint", 9, false) - calm.air_k(before_dawn)
	check(roof < -3.0 and roof > -9.0 and door > roof + 1.0 and door < 0.0,
			"calm clear night: the roof of a car falls below the air (%+.1f K), its doors less (%+.1f K)" % [roof, door])
	var night := Time.get_unix_time_from_datetime_string("2026-12-15T05:00:00")
	model.run_now(env, night)
	air = env.air_k(night)
	var water := model.surface_temperature("water", 0, true)
	var soil := model.surface_temperature("soil", 0, true)
	var sheet := model.surface_temperature("metal_sheet", 0, true)
	check(water > soil + 3.0, "December night: water %.1f C over soil %.1f C" % [water - 273.15, soil - 273.15])
	check(sheet < air, "thin roof sheet under the air on a clear night (%+.1f K)" % (sheet - air))
	var skin := model.surface_temperature("skin", 13, true)
	var clothes := model.surface_temperature("clothing", 13, true)
	check(skin > air + 8.0 and clothes > air + 2.0 and clothes < skin, "people are warm at night: skin %.1f C, clothes %.1f C, air %.1f C" %
			[skin - 273.15, clothes - 273.15, air - 273.15])
	var noon := Time.get_unix_time_from_datetime_string("2026-12-15T12:30:00")
	model.run_now(env, noon)
	var south := model.surface_temperature("brick", 13, false)
	var north := model.surface_temperature("brick", 9, false)
	check(south > north + 5.0, "December noon: south wall %.1f C, north wall %.1f C" % [south - 273.15, north - 273.15])
	check(model.surface_temperature("soil", 0, false) > soil + 8.0, "a day hotter than its night")
	check(model.last_run_ms < 5000.0, "spin-up %.0f ms" % model.last_run_ms)
	var t0 := Time.get_ticks_usec()
	model.run_now(env, noon + 600.0)
	check((Time.get_ticks_usec() - t0) / 1000.0 < 200.0, "10 simulated minutes in %.1f ms" % ((Time.get_ticks_usec() - t0) / 1000.0))
	env.cloud_cover = 1.0
	model.run_now(env, noon)
	var overcast := model.surface_temperature("asphalt", 0, false) - model.surface_temperature("asphalt", 0, true)
	check(overcast < 3.0, "overcast: sun and shade nearly alike (%.1f K)" % overcast)

	print("%s: %d failure(s)" % ["PASSED" if _failures == 0 else "FAILED", _failures])
	quit(1 if _failures > 0 else 0)
