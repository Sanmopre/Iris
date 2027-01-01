extends SceneTree
## The waves when their time starts again (WaveGenerator.TIME_PERIOD): no jump, so Iris can run for days. Needs a graphics
## driver (the waves are made on the GPU; a software one will do):
##   godot --path project -s res://tests/test_sea_time.gd

var failures := 0


func check(ok: bool, what: String) -> void:
	print("  %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _initialize() -> void:
	_run.call_deferred()


func _waves(generator: WaveGenerator, cascades: Array[WaveCascadeParameters], time: float) -> PackedFloat32Array:
	for c in cascades:
		c.time = fposmod(time, WaveGenerator.TIME_PERIOD)
	for i in cascades.size() + 2: # one cascade per call
		generator.update(0.0, cascades)
		for c in cascades:
			c.time = fposmod(time, WaveGenerator.TIME_PERIOD) # (update() adds its delta)
		await process_frame
	var device := RenderingServer.get_rendering_device()
	var bytes := device.texture_get_data(generator.descriptors[&"displacement_map"].rid, 0)
	var half := PackedFloat32Array()
	var image := Image.create_from_data(generator.map_size, generator.map_size, false, Image.FORMAT_RGBAH, bytes)
	half.resize(generator.map_size * generator.map_size)
	for y in generator.map_size:
		for x in generator.map_size:
			half[y * generator.map_size + x] = image.get_pixel(x, y).g # height
	return half


func _apart(a: PackedFloat32Array, b: PackedFloat32Array) -> float:
	var sum := 0.0
	for i in a.size():
		sum += absf(a[i] - b[i])
	return sum / a.size()


func _run() -> void:
	print("== the sea when its time starts again")
	if RenderingServer.get_rendering_device() == null:
		print("  (no graphics driver: not run)")
		quit(0)
		return
	var generator := WaveGenerator.new()
	generator.map_size = 128
	var cascades: Array[WaveCascadeParameters] = []
	for i in 2:
		var c := WaveCascadeParameters.new()
		c.tile_length = Vector2(88.0, 88.0) if i == 0 else Vector2(17.0, 17.0)
		c.wind_speed = 10.0
		c.fetch_length = 150.0
		c.spectrum_seed = Vector2i(11 + i, 7)
		cascades.append(c)
	generator.init_gpu(2)
	root.add_child(generator)
	var period := WaveGenerator.TIME_PERIOD
	var start := await _waves(generator, cascades, 100.0)
	var step := await _waves(generator, cascades, 100.05)
	var moving := _apart(start, step)
	var size := 0.0
	for v in start:
		size += absf(v)
	size /= start.size()
	check(size > 0.01 and moving > 1e-4, "there are waves (%.3f m on average) and they move (%.4f m in 0.05 s)" % [size, moving])
	var before := await _waves(generator, cascades, period - 0.025)
	var after := await _waves(generator, cascades, period + 0.025)
	var across := _apart(before, after)
	check(across < moving * 2.0, "across the restart they move as in any 0.05 s (%.4f m against %.4f m)" % [across, moving])
	var again := await _waves(generator, cascades, period + 100.0)
	check(_apart(start, again) < moving * 0.2, "after a whole period the sea is the one of the start (%.5f m apart)" % _apart(start, again))
	var far := await _waves(generator, cascades, 100.0 + period * 0.37)
	check(_apart(start, far) > moving, "and another one in between (%.3f m apart)" % _apart(start, far))
	generator.queue_free()
	await _swell()
	print("PASS" if failures == 0 else "FAILED: %d" % failures)
	quit(1 if failures else 0)


## A swell is as high as it was asked for, and runs to where it was sent.
func _swell() -> void:
	print("== a swell")
	var generator := WaveGenerator.new()
	generator.map_size = 128
	var c := WaveCascadeParameters.new()
	c.tile_length = Vector2(Ocean.SWELL_LENGTH, Ocean.SWELL_LENGTH)
	c.depth = Ocean.SWELL_DEPTH
	c.swell_height = 3.0
	c.swell_period = 12.0
	c.wind_direction = 0.0
	generator.init_gpu(2)
	root.add_child(generator)
	var cascades: Array[WaveCascadeParameters] = [c]
	var sea := await _waves(generator, cascades, 50.0)
	var square := 0.0
	var steep := Vector2.ZERO # how fast the height changes along each side of the picture
	for y in 128:
		for x in 128:
			var h := sea[y * 128 + x]
			square += h * h
			steep += Vector2(pow(sea[y * 128 + (x + 1) % 128] - h, 2.0), pow(sea[(y + 1) % 128 * 128 + x] - h, 2.0))
	var height := 4.0 * sqrt(square / sea.size())
	check(absf(height - 3.0) < 0.7, "3 m as asked for (%.2f m)" % height)
	check(steep.x > 3.0 * steep.y or steep.y > 3.0 * steep.x, "its crests are long and lie side by side (%.0f, %.0f)" % [steep.x, steep.y])
	generator.queue_free()
