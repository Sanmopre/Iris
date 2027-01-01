extends SceneTree
## Test of what storms, haze and the sun do in the air:
##   godot --headless --path project -s res://tests/test_sky_weather.gd
## Lightning and dust devils follow from the time alone, storms and rain get their layers, towns are found on the map of lights
## made here. With a renderer (xvfb-run is enough) also the shaders: they compile, find the storms where the scripts have
## them, and a mountain throws its shade as far as it should.

const CloudShaders := preload("res://addons/iris_world/clouds/cloud_shaders.gd")
const ShadeShaders := preload("res://addons/iris_world/atmosphere/sun_shade_shaders.gd")

var _failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  ", "ok  " if ok else "FAIL", " ", what)
	if not ok:
		_failures += 1


func run() -> void:
	_lightning()
	_dust_devils()
	_areas()
	_kinds()
	await _towns()
	if RenderingServer.get_rendering_device() != null:
		_shaders()
		_mountain_shade()
	else:
		print("== no renderer: the shaders are not tested")
	print("== %s" % ("PASS" if _failures == 0 else "%d FAILURES" % _failures))
	quit(1 if _failures > 0 else 0)


func _lightning() -> void:
	print("== lightning")
	var lightning := Lightning.new()
	var storm := {"id": 4711, "position": Vector3(1000, 1500, -20000), "radius": 7000.0, "base": 1500.0, "top": 12000.0}
	var pieces := 4000
	var flashes := 0
	var ground := 0
	var inside := true
	var longest := 0.0
	for i in pieces:
		var f := lightning.flash_of(storm, i)
		if f.is_empty():
			continue
		flashes += 1
		ground += 1 if f.ground else 0
		var d: Vector3 = f.position - storm.position
		inside = inside and Vector2(d.x, d.z).length() < storm.radius and d.y > 0.0 and d.y < storm.top - storm.base
		longest = maxf(longest, f.strokes[-1][0])
	var a_minute := flashes / (pieces * Lightning.PIECE / 60.0)
	check(absf(a_minute - lightning.flashes_per_minute) < 1.0, "%.1f flashes a minute, wanted %.1f" % [a_minute, lightning.flashes_per_minute])
	check(absf(ground / float(flashes) - lightning.ground_share) < 0.05, "%d of %d go to the ground" % [ground, flashes])
	check(inside, "all of them start in the storm")
	check(longest < Lightning.PIECE, "the last stroke of each is within its piece of time")
	check(str(lightning.flash_of(storm, 77)) == str(lightning.flash_of(storm, 77)), "the same moment gives the same flash")
	lightning.flashes_per_minute = 0.0
	check(range(200).all(func(i): return lightning.flash_of(storm, i).is_empty()), "none at 0 a minute")
	var one := {"strokes": [[0.5, 1.0]]}
	check(Lightning.light_at(one, 0.49) == 0.0 and Lightning.light_at(one, 0.5) > 0.9 and Lightning.light_at(one, 0.7) < 0.1,
			"a stroke lights up at once and is gone after 0.2 s")
	var channel := Lightning.channel(IrisFx.random("x"), Vector3(300, -2000, 0))
	var box := channel.get_aabb()
	check(box.position.y < -1900.0 and box.end.y > -100.0 and box.size.x < 4000.0, "its channel goes from the cloud to the ground")
	lightning.free()


func _dust_devils() -> void:
	print("== dust devils")
	var sizes := []
	for i in 500:
		var one := DustDevils.devil_of(Vector3i(i, 4000, 12))
		sizes.append(one.tall)
		if one.start < 12 * DustDevils.PIECE or one.start + one.life > 13 * DustDevils.PIECE:
			check(false, "it lives within its piece of time")
			break
	sizes.sort()
	check(sizes[0] >= 25.0 and sizes[-1] <= 195.0 and sizes[250] < 90.0, "most are small: half under %d m, the tallest %d m" % [sizes[250], sizes[-1]])
	check(str(DustDevils.devil_of(Vector3i(3, 4, 5))) == str(DustDevils.devil_of(Vector3i(3, 4, 5))), "the same square and time give the same one")


func _areas() -> void:
	print("== layers of an area")
	var clouds := VolumetricClouds.new()
	clouds.atmosphere = Atmosphere.new()
	var area := WeatherArea.new()
	area.own_clouds = true
	area.clouds = [CloudLayer.make(CloudLayer.Type.CUMULONIMBUS, CloudLayer.Amount.OVERCAST, 1800.0, 12000.0)]
	area.precipitation = Precipitation.Type.RAIN
	area.precipitation_intensity = 0.8
	area.rain_top = 2000.0
	area.wind_speed = 15.0
	area.wind_direction = 270.0
	var layers := clouds.area_layers(area)
	check(layers.size() == 2 and layers[0].type == CloudLayer.Type.CUMULONIMBUS and layers[1].type == VolumetricClouds.VEIL, "a storm and its rain")
	check(layers[1].top >= 2000.0 and layers[1].rainbow > 0.0, "the rain hangs from the cloud and can make a rainbow")
	check(layers[1].slant.x < -1.5 and absf(layers[1].slant.y) < 0.01, "a west wind of 15 m/s slants it to the east %s" % layers[1].slant)
	area.precipitation = Precipitation.Type.SNOW
	check(clouds.area_layers(area)[1].rainbow == 0.0, "snow makes no rainbow")
	area.precipitation = Precipitation.Type.NONE
	area.visibility = 800.0
	area.haze_colour = Vector3(0.9, 0.7, 0.5)
	check(clouds.area_layers(area)[1].colour == area.haze_colour, "a dust cloud keeps its colour")
	var again := WeatherArea.unpack(area.pack())
	check(again.haze_colour == area.haze_colour and again.clouds[0].type == CloudLayer.Type.CUMULONIMBUS, "and gets to the other computers")
	var air := clouds.atmosphere
	air.town_haze = 1.0
	air.wind_speed = 0.0
	var calm := air.town_haze_extinction()
	air.wind_speed = 12.0
	check(calm > 0.0 and air.town_haze_extinction() < calm * 0.3, "wind carries the air over the towns off")
	air.precipitation = Precipitation.Type.RAIN
	check(air.town_haze_extinction() == 0.0, "rain washes it out")
	air.free()
	clouds.free()


## The map of lights around Madrid.
func _towns() -> void:
	print("== towns")
	var towns := IrisTowns.new()
	var from := Time.get_ticks_msec()
	while not towns.look_around(40.72, -3.86) and Time.get_ticks_msec() - from < 20000:
		await process_frame
	check(towns.towns.size() > 3, "%d towns around the Sierra de Guadarrama in %d ms" % [towns.towns.size(), Time.get_ticks_msec() - from])
	if towns.towns.is_empty():
		return
	var madrid := towns.towns[0]
	check(absf(madrid.latitude - 40.4) < 0.15 and absf(madrid.longitude + 3.7) < 0.15 and absf(madrid.height - 680.0) < 90.0 and madrid.area > 200.0,
			"the largest is Madrid: %.2f, %.2f at %.0f m, %.0f km2" % [madrid.latitude, madrid.longitude, madrid.height, madrid.area])
	for t in towns.towns.slice(1, 6):
		print("       %.2f, %.2f at %.0f m, %.0f km2" % [t.latitude, t.longitude, t.height, t.area])


# --- With a renderer --------------------------------------------------------------------------

## Kinds of cloud beyond the heaps: sheets, and lenses over real mountains.
func _kinds() -> void:
	print("== kinds of cloud")
	check(CloudLayer.is_sheet(CloudLayer.Type.CIRROCUMULUS) and CloudLayer.is_sheet(CloudLayer.Type.CIRROSTRATUS) and CloudLayer.is_sheet(CloudLayer.Type.CIRRUS),
			"the highest ones are sheets")
	check(not CloudLayer.is_sheet(CloudLayer.Type.ALTOCUMULUS) and not CloudLayer.is_sheet(CloudLayer.Type.SEA_FOG), "the others have a body")
	check(VolumetricClouds.TYPE_EXTINCTION.size() == CloudLayer.Type.size(), "each has its density")
	var relief := IrisRelief.new()
	check(relief.open_now(), "the map of heights and coasts is there")
	check(relief.height_at(40.85, -3.95) > 1500.0 and relief.height_at(41.6, -4.7) < 1000.0, "Navacerrada is high, Valladolid is not")
	check(relief.coast_at(43.9, -4.0) > 0.0 != (relief.coast_at(40.4, -3.7) > 0.0), "the Cantabrian Sea is sea, Madrid is not")
	var peaks := relief._find_peaks(40.79, -4.0)
	check(not peaks.is_empty() and peaks.all(func(p): return p.over > 200.0), "mountains around the pass of Navacerrada (%d)" % peaks.size())


func _compiled(rd: RenderingDevice, source: String, what: String) -> RID:
	var code := RDShaderSource.new()
	code.source_compute = source
	var spirv := rd.shader_compile_spirv_from_source(code)
	check(spirv.compile_error_compute == "", "%s compiles %s" % [what, spirv.compile_error_compute])
	return rd.shader_create_from_spirv(spirv) if spirv.compile_error_compute == "" else RID()


func _shaders() -> void:
	print("== shaders")
	var rd := RenderingServer.create_local_rendering_device()
	for pair in [["the march", CloudShaders.MARCH], ["the clouds around the camera", CloudShaders.PANORAMA], ["the clouds' shadow", CloudShaders.SHADOW]]:
		var shader := _compiled(rd, pair[1], pair[0])
		if shader.is_valid():
			rd.free_rid(shader)
	# storm_hash is the same in both languages
	var text: String = CloudShaders.SHAPE
	var from := text.find("uint storm_hash")
	var hash_code := text.substr(from, text.find("}", from) - from + 1)
	var shader := _compiled(rd, "#version 450\nlayout(local_size_x = 1) in;\nlayout(set = 0, binding = 0, std430) buffer B { uint v[]; } b;\n"
			+ hash_code + "\nvoid main() { b.v[gl_GlobalInvocationID.x] = storm_hash(gl_GlobalInvocationID.x * 37u); }", "storm_hash")
	var buffer := rd.storage_buffer_create(256 * 4)
	var u := RDUniform.new()
	u.uniform_type = RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
	u.binding = 0
	u.add_id(buffer)
	var uniform_set := rd.uniform_set_create([u], shader, 0)
	var pipeline := rd.compute_pipeline_create(shader)
	var list := rd.compute_list_begin()
	rd.compute_list_bind_compute_pipeline(list, pipeline)
	rd.compute_list_bind_uniform_set(list, uniform_set, 0)
	rd.compute_list_dispatch(list, 256, 1, 1)
	rd.compute_list_end()
	rd.submit()
	rd.sync()
	var there := rd.buffer_get_data(buffer)
	check(range(256).all(func(i): return there.decode_u32(i * 4) == VolumetricClouds.storm_hash(i * 37)), "scripts and shaders find the same storms")
	for rid in [uniform_set, pipeline, shader, buffer]:
		rd.free_rid(rid)
	rd.free()


## A ridge of 1000 m on flat land, the sun 10 degrees high in the east: its shade reaches 5.7 km to the west.
func _mountain_shade() -> void:
	print("== shade of a mountain")
	var shade := SunShade.new()
	root.add_child(shade)
	shade.set_process(false)
	RenderingServer.force_sync()
	var rd := RenderingServer.get_rendering_device()
	const N := ShadeShaders.MAP_SIZE
	var heights := PackedFloat32Array()
	heights.resize(N * N)
	for y in N:
		for x in range(700, 704):
			heights[y * N + x] = 1000.0
	rd.texture_update(shade._heights, 0, heights.to_byte_array())
	var up := deg_to_rad(10.0)
	shade._run_shade(Vector3(cos(up), sin(up), 0.0))
	shade._run_valleys()
	var line := rd.texture_get_data(shade._shade[shade._shown], 0).to_float32_array().slice(N * 500, N * 501)
	var texel := SunShade.EXTENT / N
	var reach := 0
	while line[699 - reach] > 5.0:
		reach += 1
	check(absf(reach * texel - 1000.0 / tan(up)) < 3.0 * texel, "it is %.1f km long, wanted %.1f" % [reach * texel / 1000.0, 1.0 / tan(up)])
	check(line[720] <= 5.0, "and falls away from the sun only")
	check(absf(line[700 - 40] - (1000.0 - 40.0 * texel * tan(up))) < 30.0, "it gets lower with the distance (%.0f m after %.1f km)" % [line[660], 40 * texel / 1000.0])
	root.remove_child(shade)
	shade.free()
