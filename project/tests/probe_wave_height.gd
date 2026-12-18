extends SceneTree
## Measures the generated sea: rms height per cascade and in all (significant wave height Hs = 4 rms), read back from
## the GPU. godot --path project -s res://tests/probe_wave_height.gd --resolution 640x360 [-- wind]

func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var main: Node = load("res://main.tscn").instantiate()
	var cam = main.get_node("GeoCamera")
	cam.latitude = 37.160
	cam.longitude = -6.955
	cam.height = 60.0
	main.get_node("DebugPanel").start_visible = false
	var args := OS.get_cmdline_user_args()
	var ocean: Ocean = main.get_node("Ocean")
	if args.size() > 0:
		ocean.sea_wind = float(args[0])
	root.add_child(main)
	for i in 240:
		await process_frame
	var rd := RenderingServer.get_rendering_device()
	var rid: RID = ocean.generator.descriptors[&"displacement_map"].rid
	var n := ocean.map_size
	var total := 0.0
	var atmo_wind = ocean.atmosphere.wind_speed if ocean.atmosphere else -1.0
	print("wind used: sea_wind %.1f atmosphere %.1f -> %.1f m/s" % [ocean.sea_wind, atmo_wind, ocean.cascades[0].wind_speed])
	for c in ocean.cascades.size():
		var data := rd.texture_get_data(rid, c)
		var sum2 := 0.0
		var mx := 0.0
		var hx2 := 0.0
		for i in n * n:
			var y := data.decode_half(i * 8 + 2)
			var x := data.decode_half(i * 8)
			sum2 += y * y
			hx2 += x * x
			mx = maxf(mx, absf(y))
		var rms := sqrt(sum2 / (n * n))
		total += sum2 / (n * n) * ocean.cascade_displacement[c] * ocean.cascade_displacement[c]
		print("cascade %d (%.0f m, band %.3f-%.3f): rms height %.2f m, max %.2f m, rms sideways %.2f m" % [c, ocean.cascade_lengths[c], ocean.cascades[c].band_min, minf(ocean.cascades[c].band_max, 99.0), rms, mx, sqrt(hx2 / (n * n))])
	print("all: rms %.2f m, Hs %.2f m" % [sqrt(total), 4.0 * sqrt(total)])
	quit(0)
