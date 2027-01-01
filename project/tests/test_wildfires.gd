extends SceneTree
## Wildfires: how a fire spreads (wind, slope, what does not burn), that its numbers alone give the same fire on another computer, putting
## out, burnt areas and their files, the list for the hosts; with a renderer also the shaders, and what there is to see by eye and in infrared.
##   godot --headless --path project -s res://tests/test_wildfires.gd
##   xvfb-run -a godot --path project -s res://tests/test_wildfires.gd

const LATITUDE := 40.9
const LONGITUDE := -3.48

var failures := 0
var _made := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  ", "ok  " if ok else "FAIL", " ", what)
	if not ok:
		failures += 1


func _run() -> void:
	_spread()
	await _numbers()
	_files()
	if RenderingServer.get_rendering_device() != null:
		await _pictures()
	print("test_wildfires: %s" % ("PASSED" if failures == 0 else "%d FAILED" % failures))
	quit(1 if failures > 0 else 0)


## Level grass, then with a slope and a road.
func _spread() -> void:
	print("Spread")
	var calm := WildfireSpread.new()
	calm.look(null, LATITUDE, LONGITUDE, 2400.0, 5)
	calm.spread([[0.0, 90.0, 0.0]])
	var windy := WildfireSpread.new()
	windy.copy_land(calm)
	windy.spread([[0.0, 90.0, 8.0]]) # it blows to the east
	var east := windy.arrival_at(Vector2(600, 0))
	check(calm.arrival_at(Vector2(600, 0)) > east * 2.0, "the wind drives the fire (600 m in %.0f s, without wind %.0f s)" % [east, calm.arrival_at(Vector2(600, 0))])
	check(windy.arrival_at(Vector2(-600, 0)) > east * 4.0 and windy.arrival_at(Vector2(0, 600)) > east * 1.5, "slowly against it and to the sides")
	var turned := WildfireSpread.new()
	turned.copy_land(calm)
	turned.spread([[0.0, 90.0, 8.0], [300.0, 0.0, 8.0]]) # from 300 s on to the north
	check(is_equal_approx(turned.arrival[windy.order[4]], windy.arrival[windy.order[4]]) and turned.arrival_at(Vector2(100, -900)) < windy.arrival_at(Vector2(100, -900)),
			"what burnt before the wind turned stays as it was, then the fire runs the new way")
	var slope := WildfireSpread.new()
	slope.copy_land(calm)
	for i in slope.ground.size():
		slope.ground[i] = slope.place_of(i).x * 0.35
		if absf(slope.place_of(i).y - 500.0) < slope.cell * 1.6:
			slope._speed[i] = 0.0
	slope.spread([[0.0, 90.0, 0.0]])
	check(slope.arrival_at(Vector2(500, 0)) < slope.arrival_at(Vector2(-500, 0)) * 0.6, "faster up than down a slope")
	check(slope.arrival_at(Vector2(0, 700)) >= WildfireSpread.NEVER, "nothing burns behind a wide gap")
	var ordered := true
	for k in range(1, windy.times.size()):
		ordered = ordered and windy.times[k] >= windy.times[k - 1]
	check(ordered and windy.times[0] == 0.0 and windy.burnt_mass[-1] > 0.0, "the squares in the order in which they burn")
	var map := windy.map()
	check(map.get_format() == Image.FORMAT_RGF and map.get_pixel(WildfireSpread.CELLS / 2, WildfireSpread.CELLS / 2).r < 60.0, "the picture for the shaders")


func _make(with_scene := false) -> Wildfires:
	var w := Wildfires.new()
	_made += 1
	w.object_name = "wildfires_%d" % _made
	if with_scene:
		var geo := CesiumGeoreference.new()
		root.add_child(geo)
		var ecef := CesiumGeoreference.lla_to_ecef(LATITUDE, LONGITUDE, 400.0)
		geo.ecefX = ecef[0]
		geo.ecefY = ecef[1]
		geo.ecefZ = ecef[2]
		w.georeference = geo
		w.camera = Camera3D.new()
		w.camera.far = 30000.0
		root.add_child(w.camera)
	root.add_child(w)
	return w


func _known(w: Wildfires) -> void:
	var limit := Time.get_ticks_msec() + 20000
	while w.fires.any(func(f: Wildfire) -> bool: return f.spread == null) and Time.get_ticks_msec() < limit:
		await process_frame


func _numbers() -> void:
	print("Fires and their numbers")
	var main := _make()
	var id := main.ignite(LATITUDE, LONGITUDE, 1200.0)
	var burnt := main.add_burnt_area(PackedFloat64Array([40.90, -3.50, 40.91, -3.50, 40.91, -3.49, 40.90, -3.49]), 48.0)
	check(id == 1 and burnt == 2 and main.add_burnt_area(PackedFloat64Array([1, 2, 3, 4])) == 0, "a fire, a burnt area, and an outline that is none")
	await _known(main)
	var f := main.fire(id)
	check(f.burns() and f.burnt_area() > 10000.0 and main.state_of(f) == Wildfires.States.burning, "it has burnt %.1f ha in 20 min" % (f.burnt_area() / 1e4))
	var area := main.fire(burnt).burnt_area()
	check(absf(area / (0.01 * 111320.0 * 0.01 * 111320.0 * cos(deg_to_rad(40.905))) - 1.0) < 0.1 and main.state_of(main.fire(burnt)) == Wildfires.States.burntArea,
			"the burnt area is as large as its outline (%.0f ha)" % (area / 1e4))
	# Another computer of the group gets the numbers, once more when the wind turns, and when it is put out
	var channel := _make()
	channel.situation = main.situation
	await _known(channel)
	check(channel.fires.size() == 2 and channel.fire(id).spread.arrival == f.spread.arrival, "the same numbers give the same fire elsewhere")
	f.winds.append([1200.0, 200.0, 9.0])
	main._write()
	main._work_out(f)
	channel.situation = main.situation
	f.spread = null
	channel.fire(id).spread = null
	await _known(main)
	await _known(channel)
	check(channel.fire(id).spread.arrival == f.spread.arrival, "and after the wind has turned")
	check(main.put_out(id) and not main.put_out(burnt) and not main.put_out(99), "put out")
	channel.situation = main.situation
	var before := channel.fire(id).burnt_area()
	channel.fire(id).started -= 3000.0
	check(not channel.fire(id).burns() and is_equal_approx(channel.fire(id).burnt_area(), before), "no more land burns then, elsewhere too")
	check(main.remove(burnt) and main.fires.size() == 1, "taken away")
	channel.situation = main.situation
	check(channel.fires.size() == 1, "elsewhere too")
	var rng := IrisFx.random("test")
	var sources := f.burning_at(600.0, 0.0, 60.0, rng, 8)
	check(sources.places.size() == 8 and sources.rate > 0.0 and f.burning_at(-5.0, 0.0, 60.0, rng).is_empty(), "where its smoke comes from")
	var smoke := WildfireSmoke.new(f)
	var puff := smoke.puff(150)
	var young: Array = smoke.states_of(puff, puff.at + 20.0)
	var old: Array = smoke.states_of(puff, puff.at + 400.0)
	check(young.size() == WildfireSmoke.PARTS and old.size() == 1 and old[0].at.y > young[0].at.y + 100.0 and old[0].radius > young[0].radius and old[0].warm < young[0].warm,
			"smoke rises (%.0f m in 400 s), widens and cools" % old[0].at.y)
	smoke.free()
	main.free()
	channel.free()


func _files() -> void:
	print("Files of burnt areas")
	var path := "user://test_burnt_areas.geojson"
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify({"type": "FeatureCollection", "features": [
		{"type": "Feature", "properties": {"FIREDATE": "2026-08-01"}, "geometry": {"type": "Polygon", "coordinates": [[[-3.5, 40.9], [-3.49, 40.9], [-3.49, 40.91], [-3.5, 40.9]]]}},
		{"type": "Feature", "properties": {}, "geometry": {"type": "MultiPolygon", "coordinates": [[[[-3.4, 40.9], [-3.39, 40.9], [-3.39, 40.91], [-3.4, 40.9]]], [[[-3.3, 40.9], [-3.29, 40.9], [-3.29, 40.91], [-3.3, 40.9]]]]}},
		{"type": "Feature", "properties": {}, "geometry": null}]}))
	file.close()
	var w := _make()
	check(w.load_burnt_areas(path, Time.get_unix_time_from_datetime_string("2026-08-03T12:00:00")) == 3, "three areas out of a GeoJSON file")
	check(absf(w.fires[0].age() / 3600.0 - 48.0) < 0.1 and absf(w.fires[1].age() / 3600.0 - 24.0) < 0.1, "as old as their date says")
	w.free()
	DirAccess.remove_absolute(path)


class _Errors:
	extends Logger
	var count := 0

	func _log_error(_function: String, _file: String, _line: int, code: String, rationale: String, _editor: bool, type: int, _trace: Array[ScriptBacktrace]) -> void:
		if type == ERROR_TYPE_SHADER or type == ERROR_TYPE_ERROR:
			count += 1
			print("    ", code, " ", rationale)


func _pictures() -> void:
	print("What there is to see")
	var errors := _Errors.new()
	OS.add_logger(errors)
	root.size = Vector2i(480, 270)
	WildfireSpread.plain = 3
	var w := _make(true)
	var world := WorldEnvironment.new()
	world.environment = Environment.new()
	world.environment.background_mode = Environment.BG_COLOR
	world.environment.background_color = Color(0.2, 0.35, 0.8)
	root.add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 30, 0)
	root.add_child(sun)
	var land := MeshInstance3D.new()
	land.mesh = PlaneMesh.new()
	(land.mesh as PlaneMesh).size = Vector2(6000, 6000)
	land.position.y = -400.0
	var m := ShaderMaterial.new()
	m.shader = Shader.new()
	m.shader.code = "shader_type spatial;\n%svoid fragment() {\n\tALBEDO = vec3(0.3, 0.45, 0.12);%s}" % [WildfireShaders.INCLUDE, WildfireShaders.GROUND]
	land.material_override = m
	root.add_child(land)
	w.camera.position = Vector3(0, 100, 1500)
	w.camera.look_at(Vector3(0, 0, -200))
	for i in 3:
		await process_frame
	await RenderingServer.frame_post_draw
	var before := root.get_texture().get_image()
	var place := CesiumGeoreference.lla_to_ecef(LATITUDE, LONGITUDE, 0.0)
	var lla := CesiumGeoreference.ecef_to_lla(place[0], place[1], place[2])
	w.ignite(lla[0], lla[1], 1500.0, 1.5)
	await _known(w)
	for i in 5:
		await process_frame
	await RenderingServer.frame_post_draw
	var after := root.get_texture().get_image()
	var f := w.fires[0]
	# The middle of the fire is black, the sky over the lee side full of smoke, and the front glows
	var middle := Vector2i(w.camera.unproject_position(f.to_global(Vector3(0, 0, 20))))
	check(after.get_pixelv(middle).get_luminance() < before.get_pixelv(middle).get_luminance() * 0.6, "burnt land is black")
	var changed := 0
	var glowing := 0
	for y in after.get_height():
		for x in after.get_width():
			var a := before.get_pixel(x, y)
			var b := after.get_pixel(x, y)
			if b.b < a.b - 0.15 and a.b > a.g + 0.2:
				changed += 1
			if b.r > 0.6 and b.r > b.b + 0.3:
				glowing += 1
	check(changed > 1200, "smoke in the sky (%d pixels)" % changed)
	check(glowing > 5, "flames (%d pixels)" % glowing)
	check(f.smoke.there and f.smoke.shade_side > 500.0, "and its shade on the land")
	check(f.position.distance_to(Vector3(0, -400, 0)) < 2.0, "it stands where it was lit")
	# The lines for plants and for the thermal twins
	for shader: Shader in [IRTwinShader.twin("cull_disabled", true, "", 2, "", "tree", "leaves"), IRTwinShader.twin("cull_back", false, "", 1, "", "", "wood"),
			IRTwinShader.twin("cull_back", false, "", 0, "", "", "ground")]:
		check(shader.get_shader_uniform_list().size() > 5, "a thermal twin knows fires")
	var seen := land.duplicate() as MeshInstance3D
	for kind in [&"wood", &"leaves", &"far"]:
		var s := Shader.new()
		var early := WildfireShaders.places(kind)
		var late := WildfireShaders.looks(kind, true)
		s.code = "shader_type spatial;\n%s%svoid vertex() {%s}\nvoid fragment() {\n\tALBEDO = vec3(0.3);%s\n}" % [early.head, late.head, early.vertex, late.fragment]
		seen.material_override = ShaderMaterial.new()
		(seen.material_override as ShaderMaterial).shader = s
		if seen.get_parent() == null:
			root.add_child(seen)
		await process_frame
	check(errors.count == 0, "no errors from the shaders")
	OS.remove_logger(errors)
	w.free()
	await process_frame
