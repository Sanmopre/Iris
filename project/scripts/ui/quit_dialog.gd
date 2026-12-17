class_name QuitDialog
extends CanvasLayer
## Esc asks "Are you sure you want to quit?". Enter or the Quit button closes Iris; Esc again (or the
## Resume button) hides the dialog and Iris carries on. Nothing is paused while it is shown: the Sen
## traffic and the clock keep running.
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
	var theme := Theme.new()
	theme.default_font_size = 16

	# Dims the view and keeps clicks off the camera while the dialog is shown
	_root = ColorRect.new()
	_root.color = Color(0.0, 0.0, 0.0, 0.45)
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.theme = theme
	add_child(_root)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(center)

	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.07, 0.08, 0.11, 0.95)
	style.set_corner_radius_all(8)
	style.set_content_margin_all(24)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", style)
	center.add_child(panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 18)
	panel.add_child(box)

	var label := Label.new()
	label.text = "Are you sure you want to quit?"
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(label)

	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 12)
	box.add_child(buttons)

	var resume_button := _button("Resume (Esc)")
	resume_button.pressed.connect(resume)
	buttons.add_child(resume_button)

	_quit_button = _button("Quit (Enter)")
	_quit_button.pressed.connect(confirm)
	buttons.add_child(_quit_button)


func _button(text: String) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(130, 36)
	# The keys are handled above; focus would make Enter / Space press a button twice
	button.focus_mode = Control.FOCUS_NONE
	return button
