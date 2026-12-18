extends SceneTree
## Flies the camera east along the coast at Punta Umbria, ~1 km offshore and 20 m above the sea, looking at the beach, and prints how much each frame differs from the
## one before (mean absolute difference of a small copy, below the horizon), so snaps of the sea show as spikes.
## godot --path project -s res://tests/probe_sea_heights.gd --resolution 640x360 [-- <metres per frame> [<folder for the frames of spikes>]]

func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var args := OS.get_cmdline_user_args()
	var speed := float(args[0]) if args.size() > 0 else 4.0
	var main: Node = load("res://main.tscn").instantiate()
	var cam = main.get_node("GeoCamera")
	cam.latitude = 37.158
	cam.longitude = -6.985
	cam.height = 72.0
	cam.heading = 20.0
	cam.pitch = -8.0
	main.get_node("CelestialClock").start_utc = "2026-06-15T11:00:00Z"
	main.get_node("CelestialClock").paused = true
	main.get_node("DebugPanel").start_visible = false
	root.add_child(main)
	for i in 900:
		await process_frame
	var ocean: Ocean = main.get_node("Ocean")
	var prev: Image = null
	var prev_full: Image = null
	var out_dir := args[1] if args.size() > 1 else ""
	var diffs := PackedFloat32Array()
	var last_h: float = ocean.get(&"_sea_height")
	var last_active = ocean.material.get_shader_parameter(&"mesh_active")
	var last_center = ocean.material.get_shader_parameter(&"shore_center")
	for i in 600:
		cam.set_lla(cam.latitude, cam.longitude + speed / 88700.0, cam.height)  # metres east at 37 N
		await process_frame
		var h: float = ocean.get(&"_sea_height")
		if absf(h - last_h) > 0.05:
			print("frame %d: reference sea height %.2f -> %.2f" % [i, last_h, h])
		last_h = h
		var active = ocean.material.get_shader_parameter(&"mesh_active")
		if active != last_active:
			print("frame %d: wave mesh %s" % [i, "on" if active else "off"])
		last_active = active
		var c = ocean.material.get_shader_parameter(&"shore_center")
		if c is Vector3 and last_center is Vector3 and c.distance_to(last_center) > speed * 2.0 + 1.0:
			print("frame %d: shore field re-centred (%.0f m)" % [i, c.distance_to(last_center)])
		last_center = c
		var img := root.get_texture().get_image()
		img.resize(160, 90, Image.INTERPOLATE_BILINEAR)
		var full := root.get_texture().get_image()
		if prev:
			var d := 0.0
			for y in range(50, 90):
				for x in 160:
					var a := img.get_pixel(x, y)
					var b := prev.get_pixel(x, y)
					d += absf(a.r - b.r) + absf(a.g - b.g) + absf(a.b - b.b)
			diffs.append(d / (40 * 160))
			if out_dir != "" and d / (40 * 160) > 0.2:
				full.save_png(out_dir.path_join("frame_%03d.png" % (i - 1)))
				prev_full.save_png(out_dir.path_join("frame_%03d_before.png" % (i - 1)))
		prev = img
		prev_full = full
	var sorted := diffs.duplicate()
	sorted.sort()
	var median := sorted[sorted.size() / 2]
	print("median frame difference %.4f, max %.4f" % [median, sorted[-1]])
	for i in diffs.size():
		if diffs[i] > 3.0 * median + 0.01:
			print("spike at frame %d: %.4f" % [i, diffs[i]])
	quit(0)
