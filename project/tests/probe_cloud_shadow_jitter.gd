extends SceneTree
## Cloud shadow stability while the camera flies: every frame reads the shadow map back and looks up the clouds'
## transmittance at fixed ground points the way AerialPerspectiveEffect does, then prints the mean change per frame
## (clouds drift slowly: a stable map changes little; one that slides with the camera makes the shadows crawl).
## godot --path project -s res://tests/probe_cloud_shadow_jitter.gd --resolution 640x360 [-- <metres per frame>]

func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var args := OS.get_cmdline_user_args()
	var speed := float(args[0]) if args.size() > 0 else 7.0
	var main: Node = load("res://main.tscn").instantiate()
	var cam = main.get_node("GeoCamera")
	cam.latitude = 37.25
	cam.longitude = -6.95
	cam.height = 1500.0
	cam.heading = 90.0
	cam.pitch = -30.0
	main.get_node("CelestialClock").start_utc = "2026-06-15T11:00:00Z"
	main.get_node("CelestialClock").paused = true
	main.get_node("DebugPanel").start_visible = false
	root.add_child(main)
	for i in 300:
		await process_frame
	var clouds = main.get_node("VolumetricClouds")
	var atmo = clouds.atmosphere
	var ap = atmo.get_aerial_perspective_effect()
	var geo: CesiumGeoreference = clouds.georeference
	var rd := RenderingServer.get_rendering_device()
	# fixed ground points (ECEF): a 9 x 9 grid of 1 km around the start
	var points: Array[PackedFloat64Array] = []
	for j in 9:
		for i in 9:
			points.append(CesiumGeoreference.lla_to_ecef(37.25 + (j - 4) * 0.009, -6.95 + (i - 4) * 0.0113, 50.0))
	var last := PackedFloat32Array()
	var total := 0.0
	var n := 0
	for f in 240:
		await process_frame
		var frame: PackedFloat32Array = ap.cloud_shadow_frame
		if ap.cloud_shadow_strength <= 0.0 or frame.size() < 4:
			continue
		var size: int = clouds.shadow_map_size
		var data := rd.texture_get_data(ap.cloud_shadow_map, 0)
		var to_engine := geo.get_tx_ecef_to_engine().basis
		var L: Vector3 = atmo.celestial_lights.sun_direction.normalized()
		var vals := PackedFloat32Array()
		for p in points:
			var w := to_engine * Vector3(p[0] - geo.get_ecef_x(), p[1] - geo.get_ecef_y(), p[2] - geo.get_ecef_z())
			var q := w + L * ((frame[1] - w.y) / L.y)
			var uv := Vector2((q.x - frame[0]) / frame[3] + 0.5, (q.z - frame[2]) / frame[3] + 0.5) * size - Vector2(0.5, 0.5)
			var i0 := Vector2i(floori(uv.x), floori(uv.y))
			var t := uv - Vector2(i0)
			var s := func(x: int, y: int) -> float:
				return data.decode_half((clampi(y, 0, size - 1) * size + clampi(x, 0, size - 1)) * 2)
			vals.append(lerpf(lerpf(s.call(i0.x, i0.y), s.call(i0.x + 1, i0.y), t.x),
					lerpf(s.call(i0.x, i0.y + 1), s.call(i0.x + 1, i0.y + 1), t.x), t.y))
		if last.size() == vals.size():
			for k in vals.size():
				total += absf(vals[k] - last[k])
				n += 1
		last = vals
		cam.set_lla(cam.latitude, cam.longitude + speed / 88700.0, cam.height)
	print("mean transmittance change per point and frame: %.5f (%d samples)" % [total / maxi(n, 1), n])
	quit(0)
