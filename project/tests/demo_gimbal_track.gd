extends SceneTree
## Demo of the gimbal tracker: Iris (main.tscn) with the views of tests/ig/gimbal_track_views.yaml published on
## ig.env by this script, as a host would: turrets on F-18 1 following its wingman F-18 2 and F-18 5 of the other
## group (sen-recordings/dogfight), and chase views behind F-18 1 and F-18 5. The YAML's `viewports` are written to
## Iris' display.viewports over Sen, as a host would: a 2 x 2 grid. Start the replay once Iris has loaded
## (tests\demo_gimbal_track.bat does both).
##   godot --path project -s res://tests/demo_gimbal_track.gd --resolution 1600x900 -- [options]
## Options: views=<yaml> (other views and layout), debug (sets IrisControl.debugMode: Iris' labels and panel, and this
## demo's crosses and readout), measure=<seconds> (prints how far each gimbal view's boresight is from its target
## every 5 s, then quits).
##
## In debug mode a cross marks the boresight of each gimbal view, and the readout gives its tracker state and pointing
## error: the angle between the camera's axis, as rendered, and its target.

const VIEWS_YAML := "res://tests/ig/gimbal_track_views.yaml"
const REPORT_PERIOD := 5.0

var _views: IgViewManager
var _gimbal: IrisGimbal
var _host := {} # name -> SenLocalObjectBase
var _overlay: CanvasLayer
var _info: Label
var _cross: Control
## view name -> {n, sum, sum2, max, prev: Vector2, dsum2, dn} of the window being measured (degrees)
var _stats := {}
var _errors := {} # view name -> last error (degrees), Vector2 (right, up) in degrees
var _profile_overrides := {} # GimbalProfile key -> value (options p.<key>=<value>, for experiments)


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var options := {}
	for arg in OS.get_cmdline_user_args():
		var parts := arg.split("=", true, 1)
		options[parts[0]] = parts[1] if parts.size() > 1 else ""
		if parts[0].begins_with("p.") and parts.size() > 1:
			_profile_overrides[parts[0].substr(2)] = parts[1]
	var main: Node = load("res://main.tscn").instantiate()
	var panel := main.get_node_or_null("DebugPanel")
	if panel != null:
		panel.set(&"start_visible", false)
	root.add_child(main)
	var config := root.get_node_or_null(^"IrisConfig")
	if config != null:
		config.debug_mode_changed.connect(func(on: bool): _overlay.visible = on)
	_views = main.get_node("IgViewManager")
	_gimbal = IrisGimbal.find(self)
	_build_overlay()
	_overlay.visible = IrisDebug.on(self)
	var views_yaml := str(options.get("views", VIEWS_YAML))
	_publish(views_yaml)
	RenderingServer.frame_pre_draw.connect(_measure)
	_configure_display(views_yaml, options.has("debug"))
	# The views follow aircraft at 300 m/s: the terrain never settles, so the loading screen (debug mode) would wait
	# for its timeout. The views are what this demo is about: let them show.
	var loading := main.get_node_or_null("LoadingScreen")
	if loading != null:
		create_timer(15.0).timeout.connect(func():
			if is_instance_valid(loading) and loading.has_method(&"_finish") and not loading.get(&"_done"):
				loading.call(&"_finish"))
	if options.has("measure"):
		await _report(float(options["measure"]))
		quit()


## Publishes the YAML's objects on their bus (one by one: variants as {type, value} need set_property).
func _publish(path: String) -> void:
	var config: Variant = SenLocalObject.read_yaml(path)
	if not config is Dictionary:
		push_error("demo: cannot read %s" % path)
		return
	for entry: Dictionary in config.get("objects", []):
		var object_name := str(entry.get("name", ""))
		var obj: SenLocalObjectBase
		match str(entry.get("class")):
			"iris.AttachView":
				obj = SenView.AttachViewBase.new(object_name)
			"iris.FreeView":
				obj = SenView.FreeViewBase.new(object_name)
			"iris.GimbalView":
				obj = SenGimbal.GimbalViewBase.new(object_name)
			_:
				push_error("demo: %s: class %s not handled" % [object_name, entry.get("class")])
				continue
		for key in entry:
			if not key in ["name", "class", "bus"]:
				obj.sen_local.set_property(key, entry[key])
		if obj.publish(str(entry.get("bus", "ig.env"))) == OK:
			_host[object_name] = obj
			print("[demo] published %s (%s)" % [object_name, entry.get("class")])


func _build_overlay() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 10
	root.add_child(layer)
	_overlay = layer
	_cross = Control.new()
	_cross.set_anchors_preset(Control.PRESET_FULL_RECT)
	_cross.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cross.draw.connect(_draw_cross)
	layer.add_child(_cross)
	_info = Label.new()
	_info.add_theme_font_size_override(&"font_size", 15)
	_info.add_theme_color_override(&"font_outline_color", Color.BLACK)
	_info.add_theme_constant_override(&"outline_size", 5)
	_info.position = Vector2(12, 40) # under the first view's name
	layer.add_child(_info)


func _draw_cross() -> void:
	if _views == null:
		return
	var col := Color(0.2, 1.0, 0.3, 0.9)
	for view in _views.get_views():
		if view.kind != IgView.Kind.GIMBAL or not view.visible:
			continue
		var r := view.get_global_rect()
		var c := r.get_center()
		var arm := clampf(r.size.y * 0.04, 8.0, 40.0)
		for d in [Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN]:
			_cross.draw_line(c + d * arm * 0.3, c + d * arm, col, 2.0)
		_cross.draw_arc(c, arm * 0.15, 0.0, TAU, 24, col, 1.5)


## As a host: writes the YAML's viewports to Iris' display.viewports (and debugMode to its control) over Sen.
func _configure_display(path: String, debug: bool) -> void:
	var yaml: Variant = SenLocalObject.read_yaml(path)
	var viewports: Array = yaml.get("viewports", []) if yaml is Dictionary else []
	var config := root.get_node_or_null(^"IrisConfig")
	var bus: String = config.get_publish_bus() if config != null else "iris.control"
	var sen := root.get_node("Sen") as SenClient
	# Not "SELECT * FROM <bus>": Iris' own currentQueries may hold that text, and one process cannot open a query twice
	var display_sub := sen.open("SELECT iris.DisplayConfiguration FROM %s" % bus)
	var control_sub := sen.open("SELECT iris.IrisControl FROM %s" % bus)
	var display: SenObject = null
	var control: SenObject = null
	var start := Time.get_ticks_msec()
	while (display == null or control == null) and Time.get_ticks_msec() - start < 15000:
		await process_frame
		for obj in display_sub.get_objects():
			display = obj
		for obj in control_sub.get_objects():
			control = obj
	if display == null:
		push_error("demo: no iris.DisplayConfiguration on %s: views keep the automatic layout" % bus)
	elif not viewports.is_empty():
		var call := display.set_property("viewports", viewports)
		await call.completed
		print("[demo] display.viewports: %s" % ("set" if call.ok else call.error))
	if control != null and debug:
		var call := control.set_property("debugMode", true)
		await call.completed
		print("[demo] control.debugMode: %s" % ("on" if call.ok else call.error))


## Every frame, with the cameras where they render: each gimbal view's angle from boresight to its target.
func _measure() -> void:
	if _views == null or _gimbal == null:
		return
	var lines := PackedStringArray()
	for view in _views.get_views():
		if view.kind != IgView.Kind.GIMBAL or not view.status.is_empty():
			continue
		var g: CameraGimbal = _gimbal.gimbal_for(view.view_name, false)
		if g == null:
			continue
		for key in _profile_overrides:
			var current: Variant = g.profile.get(key)
			g.profile.set(key, str_to_var(_profile_overrides[key]) if not current is String else _profile_overrides[key])
		var status := g.get_status()
		var target := g._target_node()
		var line := "%s: %s %s" % [view.view_name, status.mode_name, status.track_state_name]
		if target != null and view.camera != null:
			var b := view.camera.global_transform.basis
			var d := (target.global_position - view.camera.global_position)
			var local := b.transposed() * d.normalized()
			# Angles of the target right of and above the axis (degrees)
			var e := Vector2(rad_to_deg(atan2(local.x, -local.z)), rad_to_deg(atan2(local.y, -local.z)))
			_errors[view.view_name] = e
			_accumulate(view.view_name, e)
			line += "   range %.0f m   error %.3f deg (%.1f mrad)" % [d.length(), e.length(), deg_to_rad(e.length()) * 1000.0]
		lines.append(line)
	_info.text = "\n".join(lines)
	_cross.queue_redraw()


func _accumulate(view_name: String, e: Vector2) -> void:
	var s: Dictionary = _stats.get(view_name, {})
	if s.is_empty():
		s = {n = 0, sum = Vector2.ZERO, sum2 = 0.0, max = 0.0, prev = e, dsum2 = 0.0, dn = 0}
		_stats[view_name] = s
	s.n += 1
	s.sum += e
	s.sum2 += e.length_squared()
	s.max = maxf(s.max, e.length())
	s.dsum2 += (e - s.prev).length_squared()
	s.dn += 1
	s.prev = e


## Prints the statistics every REPORT_PERIOD seconds for `seconds`.
func _report(seconds: float) -> void:
	var start := Time.get_ticks_msec() * 0.001
	while Time.get_ticks_msec() * 0.001 - start < seconds:
		await create_timer(REPORT_PERIOD).timeout
		var t := Time.get_ticks_msec() * 0.001 - start
		for view_name in _stats:
			var s: Dictionary = _stats[view_name]
			if s.n == 0:
				continue
			var mean: Vector2 = s.sum / s.n
			var rms := sqrt(s.sum2 / s.n)
			# Wobble: the spread around the mean offset, and the frame-to-frame motion of the target in the image
			var spread := sqrt(maxf(s.sum2 / s.n - mean.length_squared(), 0.0))
			var step := sqrt(s.dsum2 / maxi(s.dn, 1))
			print("[measure] t=%3.0f s %-16s rms %.4f  max %.4f  mean (%+.4f, %+.4f)  spread %.4f  frame-to-frame %.4f deg  (%d frames)" % [
				t, view_name, rms, s.max, mean.x, mean.y, spread, step, s.n])
			s.n = 0
			s.sum = Vector2.ZERO
			s.sum2 = 0.0
			s.max = 0.0
			s.dsum2 = 0.0
			s.dn = 0
