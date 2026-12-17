extends SceneTree
## Test of the QuitDialog on main.tscn:
##   godot --path project -s res://tests/test_quit_dialog.gd
## Esc opens it, Esc again resumes, Enter and the Quit button quit (quit_action replaced), and Esc
## that leaves a debug panel number field does not open it.

var _failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  ", "ok  " if ok else "FAIL", " ", what)
	if not ok:
		_failures += 1


func _key(keycode: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = keycode
	event.physical_keycode = keycode
	event.pressed = true
	root.push_input(event)
	var release := event.duplicate() as InputEventKey
	release.pressed = false
	root.push_input(release)


func run() -> void:
	var main: Node = load("res://main.tscn").instantiate()
	main.get_node("LoadingScreen").queue_free()
	root.add_child(main)
	for i in 10:
		await process_frame

	var dialog: QuitDialog = main.get_node("QuitDialog")
	var quits := [0]
	dialog.quit_action = func() -> void: quits[0] += 1

	check(not dialog.is_open(), "starts hidden")
	# Outside debug mode there is no dialog
	var config := root.get_node("IrisConfig")
	config.set_debug_mode(false)
	_key(KEY_ESCAPE)
	await process_frame
	check(not dialog.is_open() and quits[0] == 0, "debug mode off: Esc does nothing")
	config.set_debug_mode(true)
	_key(KEY_ESCAPE)
	await process_frame
	check(dialog.is_open(), "Esc opens")
	_key(KEY_ESCAPE)
	await process_frame
	check(not dialog.is_open(), "Esc again resumes")
	check(quits[0] == 0, "resume does not quit")

	_key(KEY_ENTER)
	await process_frame
	check(quits[0] == 0, "Enter does nothing while hidden")

	_key(KEY_ESCAPE)
	await process_frame
	_key(KEY_ENTER)
	await process_frame
	check(quits[0] == 1, "Enter quits")

	_key(KEY_KP_ENTER)
	await process_frame
	check(quits[0] == 2, "keypad Enter quits")

	dialog._quit_button.pressed.emit()
	check(quits[0] == 3, "Quit button quits")
	dialog.resume()

	# Esc in a debug panel number field only gives the keyboard back
	var panel: DebugPanel = main.get_node("DebugPanel")
	panel.set_open(true)
	var field := LineEdit.new()
	panel._panel.add_child(field)
	field.grab_focus()
	await process_frame
	_key(KEY_ESCAPE)
	await process_frame
	check(not dialog.is_open(), "Esc in a debug panel field does not open the dialog")
	_key(KEY_ESCAPE)
	await process_frame
	check(dialog.is_open(), "next Esc opens it")

	print("quit dialog: ", "PASS" if _failures == 0 else "%d FAILURES" % _failures)
	quit(1 if _failures > 0 else 0)
