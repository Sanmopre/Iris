class_name WeatherPanel
extends CanvasLayer
## Small test panel for the Atmosphere's Weather settings: precipitation type, intensity and
## wind, and the sea state (the Ocean's `sea_wind`). Toggle it with `toggle_key` (F3 by default). Changes apply immediately.

@export var atmosphere: Atmosphere
## Optional: the sea state slider drives its `sea_wind`.
@export var ocean: Ocean
@export var toggle_key := KEY_F3
@export var start_visible := true

var _type: OptionButton
var _intensity: HSlider
var _wind_speed: HSlider
var _wind_direction: HSlider
var _particles: HSlider
var _sea: HSlider
var _values := {} # HSlider -> Label showing its value
var _panel: PanelContainer
var _loading := false


func _ready() -> void:
	if atmosphere == null:
		atmosphere = get_tree().get_first_node_in_group(&"atmosphere") as Atmosphere
	_build()
	_panel.visible = start_visible
	if ocean != null:
		_loading = true
		_sea.value = ocean.sea_wind
		_loading = false
	if atmosphere != null:
		_loading = true
		_type.select(atmosphere.precipitation)
		_intensity.value = atmosphere.precipitation_intensity
		_wind_speed.value = atmosphere.wind_speed
		_wind_direction.value = atmosphere.wind_direction
		_particles.value = atmosphere.precipitation_particle_scale
		_loading = false
	_refresh_labels()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == toggle_key:
		_panel.visible = not _panel.visible
		get_viewport().set_input_as_handled()


func _build() -> void:
	_panel = PanelContainer.new()
	_panel.position = Vector2(16, 16)
	_panel.custom_minimum_size = Vector2(300, 0)
	_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_panel.offset_left = -316
	_panel.offset_right = -16
	_panel.offset_top = 16
	add_child(_panel)

	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 10)
	_panel.add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	margin.add_child(box)

	var title := Label.new()
	title.text = "Weather  (F3 hides)"
	box.add_child(title)

	_type = OptionButton.new()
	for name in Precipitation.Type.keys():
		_type.add_item(name.capitalize())
	_type.item_selected.connect(func(index): _apply())
	_type.focus_mode = Control.FOCUS_NONE
	box.add_child(_row("Precipitation", _type))

	_intensity = _slider(box, "Intensity", 0.0, 1.0, 0.01)
	_wind_speed = _slider(box, "Wind (m/s)", 0.0, 40.0, 0.5)
	_wind_direction = _slider(box, "Wind from (deg)", 0.0, 360.0, 5.0)
	_particles = _slider(box, "Particles", 0.1, 2.0, 0.05)
	_sea = _slider(box, "Sea (wind m/s)", 0.0, 30.0, 0.5)
	_sea.tooltip_text = "Wind that raised the sea: 5 slight, 10 moderate, 15 rough, 20+ very rough"


func _row(text: String, control: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	var label := Label.new()
	label.text = text
	label.custom_minimum_size.x = 120
	row.add_child(label)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(control)
	return row


func _slider(box: VBoxContainer, text: String, min_value: float, max_value: float, step: float) -> HSlider:
	var slider := HSlider.new()
	slider.min_value = min_value
	slider.max_value = max_value
	slider.step = step
	slider.focus_mode = Control.FOCUS_NONE # keep WASD / arrows for the camera
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var row := _row(text, slider)
	var value := Label.new()
	value.custom_minimum_size.x = 40
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(value)
	box.add_child(row)
	_values[slider] = value
	slider.value_changed.connect(func(_v): _apply())
	return slider


func _apply() -> void:
	_refresh_labels()
	if ocean != null and _sea != null and not _loading:
		ocean.sea_wind = _sea.value
	if atmosphere == null or _loading:
		return
	atmosphere.precipitation = _type.selected as Precipitation.Type
	atmosphere.precipitation_intensity = _intensity.value
	atmosphere.wind_speed = _wind_speed.value
	atmosphere.wind_direction = _wind_direction.value
	atmosphere.precipitation_particle_scale = _particles.value


func _refresh_labels() -> void:
	for slider in _values:
		var s: HSlider = slider
		_values[slider].text = ("%.2f" if s.step < 0.1 else "%.0f" if s.step >= 1.0 else "%.1f") % s.value
