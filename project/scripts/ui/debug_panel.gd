class_name DebugPanel
extends CanvasLayer
## Debug panel: live editors for the scene's settings (weather, time, lights, atmosphere, clouds,
## ocean and water shaders, environment, camera, rendering, entities, views, infrared, requests).
##
## Shown in Iris' debug mode only. F3 or the key left of 1 (` / º, any layout) switches the debug mode
## (IrisConfig.debug_mode, published as IrisControl.debugMode) on, with the panel open, and off: no
## panel, labels or other UI. The × button in its title bar closes the panel to a small "Debug" button
## that opens it again. Changes apply immediately. The editors
## are built from the nodes' exported properties, so new @export vars show up without touching
## this file; values changed by code (the clock, the camera, the lights...) are re-read while
## the panel is open.
##
## Keyboard focus: sliders, checkboxes and menus never take it (WASD stays with the camera); a
## number field takes it while you type, and gives it back on Enter or a click outside the panel.

## Keys that switch the debug mode on (panel open) and off; matched against the key's label and its physical
## position.
@export var toggle_keys: Array[Key] = [KEY_F3, KEY_QUOTELEFT]
@export var start_visible := true
@export var panel_width := 440.0
## Seconds between re-reads of the values shown.
@export var refresh_interval := 0.25

var editors := DebugEditors.new() ## what the pages are made of
var _panel: PanelContainer
var _open_button: Button
var _open_glass: TalosGlass
var _stats: Label
var _page_buttons: HFlowContainer
var _page_group := ButtonGroup.new()
var _pages: Array[Control] = []
var _current_page: Control
var _timer := 0.0
var _makers: Array[RefCounted] = [] # what built the pages: its functions answer the buttons


func _ready() -> void:
	layer = 100
	editors.pressed.connect(refresh.bind(true))
	_build()
	var world := DebugWorldPages.new(self)
	var entities := DebugEntityPages.new(self)
	var sensors := DebugSensorPages.new(self)
	_makers = [world, entities, sensors]
	world.build()
	entities.build()
	sensors.build()
	entities.build_requests()
	if not _pages.is_empty():
		_select_page(0)
	set_open(start_visible)
	IrisDebug.watch(self, func(on: bool): visible = on)
	var config := get_node_or_null(^"/root/IrisConfig")
	if config != null:
		config.debug_mode_changed.connect(func(on: bool):
			if on:
				set_open(true))


## F3: the debug mode on (the panel opens) or off. Without the IrisConfig autoload: the panel opens or closes.
func _toggle_debug_mode() -> void:
	var config := get_node_or_null(^"/root/IrisConfig")
	if config == null:
		set_open(not is_open())
	else:
		config.set_debug_mode(not config.debug_mode)


func is_open() -> bool:
	return _panel.visible


func set_open(open: bool) -> void:
	_panel.visible = open
	_open_button.visible = not open
	_open_glass.visible = not open
	_release_focus()
	if open:
		refresh(true)


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var key := event as InputEventKey
		if key.keycode in toggle_keys or key.physical_keycode in toggle_keys:
			_toggle_debug_mode()
			get_viewport().set_input_as_handled()
			return
	if not visible:
		return # not in debug mode (IrisConfig): no panel
	if event is InputEventKey and event.pressed and not event.echo:
		var key := event as InputEventKey
		if is_open() and key.keycode == KEY_ESCAPE and _focus_in_panel():
			_release_focus()
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed and is_open() and _focus_in_panel():
		# A click outside the panel gives the keyboard back to the camera
		if not _panel.get_global_rect().has_point(event.position):
			_release_focus()


func _process(delta: float) -> void:
	if not is_open():
		return
	_timer += delta
	if _timer >= refresh_interval:
		_timer = 0.0
		refresh(false)


func _build() -> void:
	var gap := TalosTokens.GAP
	# A pill of glass: the button alone could not be read over a bright sky
	_open_glass = TalosGlass.new()
	_open_glass.radius = TalosTokens.CONTROL / 2.0
	_open_glass.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	_open_glass.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_open_glass.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_open_glass.offset_left = -gap
	_open_glass.offset_right = -gap
	_open_glass.offset_top = gap
	add_child(_open_glass)
	_open_button = Button.new()
	_open_button.text = "Debug"
	_open_button.focus_mode = Control.FOCUS_NONE
	_open_button.pressed.connect(set_open.bind(true))
	_open_glass.add_child(_open_button)

	_panel = TalosGlass.new()
	_panel.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_panel.offset_left = -panel_width - gap
	_panel.offset_right = -gap
	_panel.offset_top = gap
	_panel.offset_bottom = -gap
	add_child(_panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	_panel.add_child(box)

	var title_row := HBoxContainer.new()
	box.add_child(title_row)
	var title := Label.new()
	title.text = "Debug"
	title.theme_type_variation = &"TalosTitle"
	title_row.add_child(title)
	var note := Label.new()
	note.text = "F3 / º: debug mode off"
	note.theme_type_variation = &"TalosNote"
	note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	title_row.add_child(note)
	var close := Button.new()
	close.text = "×"
	close.theme_type_variation = &"TalosQuiet"
	close.focus_mode = Control.FOCUS_NONE
	close.tooltip_text = "Close the panel (F3: debug mode off)"
	close.pressed.connect(set_open.bind(false))
	title_row.add_child(close)

	_stats = Label.new()
	_stats.theme_type_variation = &"TalosReading"
	box.add_child(_stats)

	_page_buttons = HFlowContainer.new()
	_page_buttons.add_theme_constant_override("h_separation", 4)
	_page_buttons.add_theme_constant_override("v_separation", 4)
	box.add_child(_page_buttons)
	box.add_child(HSeparator.new())

	var pages := Control.new() # pages overlap; only the selected one is shown
	pages.name = "Pages"
	pages.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(pages)


func begin_page(title: String) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
	scroll.visible = false
	_panel.find_child("Pages", true, false).add_child(scroll)
	var content := VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 4)
	scroll.add_child(content)

	var button := Button.new()
	button.text = title
	button.toggle_mode = true
	button.button_group = _page_group
	button.focus_mode = Control.FOCUS_NONE
	var index := _pages.size()
	button.pressed.connect(_select_page.bind(index))
	_page_buttons.add_child(button)

	_pages.append(scroll)
	editors.page = scroll
	return content


func _select_page(index: int) -> void:
	for i in _pages.size():
		_pages[i].visible = i == index
		(_page_buttons.get_child(i) as Button).set_pressed_no_signal(i == index)
	_current_page = _pages[index]
	_release_focus()
	refresh(true)


## Re-reads the values on the page shown (every value with `force`), except the one being edited.
func refresh(force: bool) -> void:
	if _stats == null:
		return
	var fps := Engine.get_frames_per_second()
	_stats.text = "%d fps   %.1f ms   %d draws   %.2f M tris   %.0f MB VRAM" % [
		fps, 1000.0 / maxf(fps, 1.0),
		Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1e6,
		Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0]
	editors.refresh(_current_page, force, get_viewport().gui_get_focus_owner())


func _focus_in_panel() -> bool:
	var focus := get_viewport().gui_get_focus_owner()
	return focus != null and _panel.is_ancestor_of(focus)


func _release_focus() -> void:
	if _focus_in_panel():
		get_viewport().gui_release_focus()


## Sends a key press through the input pipeline, so the node's own key handler does the work.
func press_key(keycode: int) -> void:
	var event := InputEventKey.new()
	event.keycode = keycode as Key
	event.physical_keycode = keycode as Key
	event.pressed = true
	Input.parse_input_event(event)
	var release := event.duplicate() as InputEventKey
	release.pressed = false
	Input.parse_input_event(release)
