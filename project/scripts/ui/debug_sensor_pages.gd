class_name DebugSensorPages
extends RefCounted
## The pages of the DebugPanel on the sensors and what goes with them: EO, infrared, gimbal, streaming.

var panel: DebugPanel
var ui: DebugEditors


func _init(debug_panel: DebugPanel) -> void:
	panel = debug_panel
	ui = panel.editors


func build() -> void:
	var eo := IrisEo.find(panel.get_tree())
	if eo != null:
		_eo_page(eo)

	var ir := IrisIr.find(panel.get_tree())
	if ir != null:
		_ir_page(ir)

	var gimbal := IrisGimbal.find(panel.get_tree())
	if gimbal != null:
		_gimbal_page(gimbal)

	var streaming := IrisStreaming.find(panel.get_tree())
	if streaming != null and IrisStreaming.available():
		_streaming_page(streaming)


## EO camera of the free-fly camera (IrisEo): on/off, profile, status, every setting
## and pipeline stage.
func _eo_page(eo: IrisEo) -> void:
	var box := panel.begin_page("EO")
	var sensor := eo.sensor_for(eo.geo_camera) as EOSensor
	if sensor == null:
		ui.info(box, "Not available", func(): return "no free-fly camera")
		return
	ui.info(box, "Free-fly camera", func(): return "EO" if sensor.is_enabled() else "plain")
	ui.buttons(box, [["Toggle EO (F7)", func(): panel.press_key(eo.toggle_key)]])
	ui.info(box, "Camera", func():
		if not sensor.is_enabled():
			return "off"
		var st: Dictionary = sensor.get_status()
		var fov: Vector2 = st.get("fov_deg", Vector2.ZERO)
		var t: float = st.get("exposure_time_s", 0.0)
		return "%s 1/%d s %+.1f dB  f/%.1f  %.1f mm  FOV %.2f x %.2f  sun %d %%  level %.2f  GPU %.2f ms" % [
			"MAN" if int(sensor.gain_mode) == 1 else "AGC", roundi(1.0 / maxf(t, 1e-6)),
			st.get("gain_db", 0.0), st.get("f_number", 0.0), st.get("focal_length_mm", 0.0), fov.x, fov.y,
			roundi(100.0 * float(st.get("sun_visibility", 0.0))), st.get("mean_level", 0.0), st.get("gpu_ms", 0.0)])
	ui.section(box, "Profile")
	var profiles := []
	for profile_name in sensor.available_profiles():
		var n: String = profile_name
		profiles.append([n, func(): sensor.load_profile(n)])
	ui.buttons(box, profiles)
	ui.buttons(box, [
		["All stages on", func(): sensor.set_all_stages(true)],
		["All stages off", func(): sensor.set_all_stages(false)],
	])
	ui.properties(box, sensor)


## IR camera of the free-fly camera (IrisIr): on/off, profile, status, the thermal
## model's state, every setting and pipeline stage.
func _ir_page(ir: IrisIr) -> void:
	var box := panel.begin_page("IR")
	var sensor := ir.sensor_for(ir.geo_camera) as IRSensor
	if sensor == null:
		ui.info(box, "Not available", func(): return "no free-fly camera")
		return
	ui.info(box, "Free-fly camera", func(): return "IR" if sensor.is_enabled() else "plain")
	ui.buttons(box, [["Toggle IR (F6)", func(): panel.press_key(ir.toggle_key)],
			["NUC", func(): sensor.trigger_nuc()]])
	ui.info(box, "Camera", func():
		if not sensor.is_enabled():
			return "off"
		var st: Dictionary = sensor.get_status()
		var span: Vector2 = st.get("agc_span_c", Vector2.ZERO)
		return "%s %.1f-%.1f um  AGC %.1f..%.1f C  %s  GPU %.2f ms" % [st.get("profile", ""),
			(st.get("band_um", Vector2.ZERO) as Vector2).x, (st.get("band_um", Vector2.ZERO) as Vector2).y,
			span.x, span.y, "NUC" if st.get("nuc", false) else "", st.get("gpu_ms", 0.0)])
	ui.info(box, "Thermal model", func():
		if not sensor.is_enabled():
			return "off"
		var st: Dictionary = sensor.get_status()
		return "air %.1f C  twins %d (%d queued)  model run %.0f ms" % [st.get("air_c", 0.0),
			st.get("twins_made", 0), st.get("queued", 0), st.get("model_ms", 0.0)])
	ui.section(box, "Profile")
	var profiles := []
	for profile_name in sensor.available_profiles():
		var n: String = profile_name
		profiles.append([n, func(): sensor.load_profile(n)])
	ui.buttons(box, profiles)
	ui.properties(box, sensor)


## Gimbal of the free-fly camera (IrisGimbal): what it does, commands, profile.
func _gimbal_page(glue: IrisGimbal) -> void:
	var box := panel.begin_page("Gimbal")
	var g := glue.gimbal_for(IrisGimbal.FREE_CAMERA)
	if g == null:
		ui.info(box, "Not available", func(): return "no free-fly camera")
		return
	ui.info(box, "Free-fly camera", func():
		var st: Dictionary = g.get_status()
		var text := "%s" % st.mode_name
		if not str(st.target).is_empty():
			text += " %s (%s)" % [st.target, st.track_state_name]
		return text)
	ui.info(box, "Line of sight", func():
		var st: Dictionary = g.get_status()
		if int(st.mode) == CameraGimbal.Mode.OFF:
			return "off"
		var text := "pan %.2f  tilt %.2f  (%.1f, %.1f deg/s)  az %.2f  el %.2f  error %.3f deg%s%s" % [
			st.pan, st.tilt, st.pan_rate, st.tilt_rate, st.azimuth, st.elevation, st.error_deg,
			"  ON TARGET" if st.on_target else "", "  AT LIMIT" if st.at_limit else ""]
		if st.point_valid:
			text += "\n%.6f, %.6f  %.0f m  range %.0f m" % [st.lat, st.lon, st.alt, st.range]
		return text)
	ui.buttons(box, [
		["Track next (F8)", func(): glue.track_next()],
		["Lock point (Shift+F8)", func():
			var err: String = g.lock_point()
			if not err.is_empty():
				push_warning("IrisGimbal: " + err)],
		["Release (Ctrl+F8)", func(): g.release()],
	])
	ui.buttons(box, [
		["Stow", func(): g.stow()],
		["Look ahead", func(): g.set_angles(0.0, 0.0)],
		["Nadir", func(): g.set_az_el(0.0, -90.0)],
		["Scan 90 deg", func():
			var st: Dictionary = g.get_status()
			g.scan(st.azimuth, 90.0, minf(st.elevation, -5.0), 3, 2.0, 15.0)],
	])
	ui.section(box, "Profile")
	var profiles := []
	for profile_name in glue.available_profiles():
		var n: String = profile_name
		profiles.append([n, func():
			var p := glue.load_profile(n)
			if p != null:
				g.set_profile(p)])
	ui.buttons(box, profiles)
	ui.info(box, "Profile", func():
		var p := g.profile
		return "%s: %.0f/%.0f deg/s, %.0f deg/s2, %.1f Hz, %s, %s" % [p.name, p.pan_rate_max_deg_s,
			p.tilt_rate_max_deg_s, p.acceleration_deg_s2, p.bandwidth_hz,
			"stabilised" if p.stabilized else "not stabilised", "pan continuous" if p.pan_continuous else
			"pan %.0f..%.0f" % [p.pan_min_deg, p.pan_max_deg]])


## Video streams (IrisStreaming, the optional godot_streaming module): the window's and the free-fly camera's, on/off
## and their state; view streams are set up by Sen (iris.VideoStream) or the configuration, and listed here.
func _streaming_page(streaming: IrisStreaming) -> void:
	var box := panel.begin_page("Streaming")
	var streamer := Engine.get_singleton("Streamer")
	ui.info(box, "Encoders", func():
		var names := PackedStringArray()
		for e in streamer.get_available_encoders():
			names.append(str(e["name"]) + (" (hw)" if e["hardware"] else ""))
		return ", ".join(names))
	ui.info(box, "Capture", func(): return "GPU (compute + async readback)" if streamer.is_gpu_capture() \
			else "CPU (Compatibility renderer)")
	for source in [IrisStreaming.WINDOW, IrisStreaming.FREE_CAMERA]:
		var s: String = source
		if s not in streaming.sources():
			continue
		ui.section(box, "Window (screen, with UI)" if s == IrisStreaming.WINDOW else "Free-fly camera (own render, no UI)")
		ui.info(box, "State", func(): return streaming.describe(s))
		ui.buttons(box, [
			["Start", func(): streaming.set_enabled(s, true)],
			["Stop", func(): streaming.set_enabled(s, false)],
			["Keyframe", func():
				var out: Object = streaming.get_output(s)
				if out != null:
					out.request_keyframe()],
		])
	ui.section(box, "Views")
	ui.info(box, "Streams", func():
		var lines := PackedStringArray()
		for source in streaming.sources():
			if source != IrisStreaming.WINDOW and source != IrisStreaming.FREE_CAMERA:
				lines.append("%s: %s" % [source, streaming.describe(source)])
		return "\n".join(lines) if not lines.is_empty() else "no views")
