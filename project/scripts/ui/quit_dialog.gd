class_name QuitDialog
extends CanvasLayer
## Esc asks "Quit Iris?". Enter or the Quit button closes Iris; Esc again (or the
## Resume button) hides the dialog and Iris carries on. Nothing is paused while it is shown: Sen and
## the clock keep running.
##
## Only in debug mode (IrisConfig): otherwise Esc does nothing (close the window to quit).
##
## Esc that the debug panel uses to leave a number field does not open the dialog (the panel marks it
## handled first).

signal shown
signal resumed

@export var start_visible := false
## What "quit" does; tests replace it.
var quit_action := func() -> void: get_tree().quit()

var _root: Control
var _quit_button: Button


func _ready() -> void:
	layer = 120 # over the debug panel (100), under the loading screen (128)
	_build()
	_root.visible = start_visible
	# Outside debug mode (IrisConfig) there is no dialog: Esc does nothing, closing the window quits
	IrisDebug.watch(self, func(on: bool):
		if not on:
			resume())


func is_open() -> bool:
	return _root.visible


func open() -> void:
	if is_open():
		return
	_root.visible = true
	shown.emit()


func resume() -> void:
	if not is_open():
		return
	_root.visible = false
	resumed.emit()


func confirm() -> void:
	quit_action.call()


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	var key := event as InputEventKey
	if not is_open() and not IrisDebug.on(get_tree()):
		return
	if key.keycode == KEY_ESCAPE:
		if is_open():
			resume()
		else:
			open()
		get_viewport().set_input_as_handled()
	elif is_open() and key.keycode in [KEY_ENTER, KEY_KP_ENTER]:
		get_viewport().set_input_as_handled()
		confirm()


func _build() -> void:
	# Dims the view and keeps clicks off the camera while the dialog is shown
	_root = ColorRect.new()
	_root.color = Color(TalosTokens.BACK, 0.45)
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(center)

	var panel := TalosGlass.new()
	panel.radius = TalosTokens.ROUND_DIALOG
	panel.over_panels = true
	panel.custom_minimum_size.x = 340
	center.add_child(panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	panel.add_child(box)

	var title := Label.new()
	title.text = "Quit Iris?"
	title.theme_type_variation = &"TalosTitle"
	box.add_child(title)

	var note := Label.new()
	note.text = "Sen and the clock keep running while this is open."
	note.theme_type_variation = &"TalosNote"
	box.add_child(note)

	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_END
	buttons.add_theme_constant_override("separation", 6)
	box.add_child(buttons)

	var resume_button := _button("Resume (Esc)", &"TalosQuiet")
	resume_button.pressed.connect(resume)
	buttons.add_child(resume_button)

	_quit_button = _button("Quit (Enter)", &"TalosPrimary")
	_quit_button.pressed.connect(confirm)
	buttons.add_child(_quit_button)


func _button(text: String, type: StringName) -> Button:
	var button := Button.new()
	button.text = text
	button.theme_type_variation = type
	# The keys are handled above; focus would make Enter / Space press a button twice
	button.focus_mode = Control.FOCUS_NONE
	return button
