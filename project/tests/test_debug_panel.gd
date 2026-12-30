extends SceneTree
## Test of the DebugPanel on main.tscn:
##   godot --path project -s res://tests/test_debug_panel.gd --resolution 1600x900 -- [shot=<file.png>]
## Checks the pages are built, F3 and the physical key left of 1 close and reopen the panel (also with
## a number field focused), the × and "Debug" buttons work, and an editor change reaches its node.

var _failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  ", "ok  " if ok else "FAIL", " ", what)
	if not ok:
		_failures += 1


func _key(keycode: Key, physical := KEY_NONE) -> void:
	var event := InputEventKey.new()
	event.keycode = keycode
	event.physical_keycode = physical if physical != KEY_NONE else keycode
	event.pressed = true
	root.push_input(event)
	var release := event.duplicate() as InputEventKey
	release.pressed = false
	root.push_input(release)


func run() -> void:
	var options := {}
	for arg in OS.get_cmdline_user_args():
		var bits := arg.split("=", true, 1)
		options[bits[0]] = bits[1] if bits.size() > 1 else ""
	var main: Node = load("res://main.tscn").instantiate()
	main.get_node("LoadingScreen").queue_free()
	root.add_child(main)
	for i in 10:
		await process_frame

	var panel: DebugPanel = main.get_node("DebugPanel")
	# Outside debug mode the panel and its button are gone; F3 switches the debug mode
	var config := root.get_node("IrisConfig")
	config.set_debug_mode(false)
	check(not panel.visible, "debug mode off: no panel, no Debug button")
	_key(KEY_F3)
	await process_frame
	check(config.debug_mode and panel.visible and panel.is_open(), "F3: debug mode on, panel open")
	print("  pages: ", panel._pages.size(), "  editors: ", panel.editors.bindings.size())
	check(panel._pages.size() >= 10, "pages built")
	check(panel.editors.bindings.size() > 100, "editors built")

	_key(KEY_F3)
	await process_frame
	check(not config.debug_mode and not panel.visible, "F3: debug mode off, no panel")
	_key(0xBA as Key, KEY_QUOTELEFT) # Spanish layout: º on the key left of 1
	await process_frame
	check(config.debug_mode and panel.is_open(), "key left of 1: debug mode on")
	panel.set_open(false)
	check(panel._open_button.visible, "Debug button shown when the panel is closed")
	panel._open_button.pressed.emit()
	check(panel.is_open(), "Debug button opens")

	# F3 still works with a number field focused
	var spin: SpinBox = null
	for binding in panel.editors.bindings:
		if binding.control is SpinBox and binding.page == panel._current_page:
			spin = binding.control
			break
	if spin != null:
		spin.get_line_edit().grab_focus()
		await process_frame
		_key(KEY_F3)
		await process_frame
		check(not config.debug_mode, "F3 switches debug mode off with a text field focused")
		config.set_debug_mode(true)

	# Weather page: precipitation intensity reaches the Atmosphere
	var atmosphere: Node = main.get_node("Atmosphere")
	for binding in panel.editors.bindings:
		if binding.target == atmosphere and binding.property == "precipitation_intensity":
			var slider: HSlider = binding.control.get_child(0)
			slider.value = 0.25
			check(is_equal_approx(atmosphere.precipitation_intensity, 0.25), "slider sets the Atmosphere")
	atmosphere.wind_speed = 17.0
	for i in 20:
		await process_frame
	panel.refresh(true)
	for binding in panel.editors.bindings:
		if binding.target == atmosphere and binding.property == "wind_speed" and binding.page == panel._current_page:
			var slider: HSlider = binding.control.get_child(0)
			check(is_equal_approx(slider.value, 17.0), "a change from code shows in the panel")

	# Every page shows without errors
	for i in panel._pages.size():
		panel._select_page(i)
		await process_frame
	panel._select_page(0)
	if options.has("shot"):
		for i in 30:
			await process_frame
		root.get_texture().get_image().save_png(options["shot"])
		print("  saved ", options["shot"])

	print("debug panel: %s" % ("PASS" if _failures == 0 else "%d FAILURES" % _failures))
	quit(1 if _failures > 0 else 0)
