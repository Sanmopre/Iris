class_name DebugEditors
extends RefCounted
## The lines of the DebugPanel's pages: headings, buttons, readings, and an editor for a property of any object, made from its type
## and its export hints. Values that code changes are read again by refresh().

## A button of a page was pressed: what the page shows may have changed.
signal pressed

## {target, property, update, control, page, last} for every editor; {getter, label, page} for info lines.
var bindings: Array[Dictionary] = []
var infos: Array[Dictionary] = []
var page: Control ## the page being built: its editors are refreshed while it is shown
var _loading := false
var _pending_header := "" # group header shown before the next property added


## Re-reads the values on a page (every value with `force`), except the one being edited (that has the `focus`).
func refresh(shown: Control, force: bool, focus: Control) -> void:
	for info in infos:
		if info.page == shown:
			info.label.text = str(info.getter.call())
	if not force and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		return # dragging a slider or picking a colour
	for binding in bindings:
		if binding.page != shown or not is_instance_valid(binding.target):
			continue
		var control: Control = binding.control
		if focus != null and (focus == control or control.is_ancestor_of(focus)):
			continue
		var value = binding.target.get(binding.property)
		if force or not _same(value, binding.last):
			_load(binding)


## Forgets the editors that were freed.
func forget_freed() -> void:
	bindings = bindings.filter(func(b: Dictionary) -> bool: return is_instance_valid(b.control))


func section(box: Control, text: String) -> void:
	var label := Label.new()
	label.text = text
	label.theme_type_variation = &"TalosHeading"
	if box.get_child_count() > 0:
		box.add_child(HSeparator.new())
	box.add_child(label)


func row(box: Control, text: String, control: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	var label := Label.new()
	label.text = text
	label.tooltip_text = text
	label.mouse_filter = Control.MOUSE_FILTER_PASS
	label.theme_type_variation = &"TalosSoft"
	label.custom_minimum_size.x = 165
	label.clip_text = true
	row.add_child(label)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(control)
	box.add_child(row)
	return row


func buttons(box: Control, buttons: Array) -> void:
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 6)
	row.add_theme_constant_override("v_separation", 6)
	for entry in buttons:
		var button := Button.new()
		button.text = entry[0]
		button.focus_mode = Control.FOCUS_NONE
		button.pressed.connect(func():
			entry[1].call()
			pressed.emit())
		row.add_child(button)
	box.add_child(row)


## A read-only line refreshed with the page: `getter` returns its text.
func info(box: Control, text: String, getter: Callable) -> void:
	var value := Label.new()
	value.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	row(box, text, value)
	infos.append({getter = getter, label = value, page = page})


## Adds an editor for each property of `target`: the given names, or (none given) every exported
## script variable, under its @export_group headers. `after` runs after each change.
func properties(box: Control, target: Object, names: Array = [], after := Callable()) -> void:
	var list := target.get_property_list()
	if names.is_empty():
		for p in list:
			if p.usage & (PROPERTY_USAGE_GROUP | PROPERTY_USAGE_SUBGROUP):
				_pending_header = p.name
			elif p.usage & PROPERTY_USAGE_SCRIPT_VARIABLE and p.usage & PROPERTY_USAGE_EDITOR:
				_property(box, target, p, after)
	else:
		var by_name := {}
		for p in list:
			by_name[p.name] = p
		for property_name in names:
			if by_name.has(property_name):
				_property(box, target, by_name[property_name], after)
	_pending_header = ""


## Shader uniforms of a material, as editors (textures and other resources skipped).
func shader_parameters(box: Control, material: ShaderMaterial) -> void:
	if material.shader == null:
		return
	for p in material.shader.get_shader_uniform_list(true):
		if p.usage & (PROPERTY_USAGE_GROUP | PROPERTY_USAGE_SUBGROUP):
			_pending_header = p.name
			continue
		var uniform: StringName = p.name
		var proxy := _ShaderProxy.new(material, uniform)
		var info: Dictionary = p.duplicate()
		info.name = "value"
		_property(box, proxy, info, Callable(), String(uniform).capitalize())
	_pending_header = ""


func _property(box: Control, target: Object, p: Dictionary, after: Callable, label := "") -> void:
	var property: String = p.name
	var value = target.get(property)
	var type: int = p.type
	if value == null and type != TYPE_NIL:
		value = type_convert(null, type)
	var editor := []  # [control, update(value)]
	match type:
		TYPE_BOOL:
			editor = _check_box(target, property, after)
		TYPE_INT, TYPE_FLOAT:
			if type == TYPE_INT and property.ends_with("_key"):
				return # key codes
			if type == TYPE_INT and p.hint == PROPERTY_HINT_ENUM:
				editor = _enum(target, property, p.hint_string, after)
			else:
				editor = _number(target, property, p, value, after)
		TYPE_STRING, TYPE_STRING_NAME:
			if p.hint == PROPERTY_HINT_ENUM:
				editor = _string_enum(target, property, p.hint_string, after)
			else:
				editor = _text(target, property, after)
		TYPE_COLOR:
			editor = _color(target, property, after)
		TYPE_VECTOR2, TYPE_VECTOR3, TYPE_VECTOR4, TYPE_VECTOR2I, TYPE_VECTOR3I:
			editor = _vector(target, property, value, after)
		_:
			return # objects, arrays, dictionaries, textures...
	if _pending_header != "":
		section(box, _pending_header.capitalize())
		_pending_header = ""
	var control: Control = editor[0]
	row(box, label if label != "" else property.capitalize(), control)
	var binding := {target = target, property = property, update = editor[1], control = control,
			page = page, last = null}
	bindings.append(binding)
	_load(binding)


func _apply(target: Object, property: String, value, after: Callable) -> void:
	if _loading:
		return
	target.set(property, value)
	if after.is_valid():
		after.call()


func _check_box(target: Object, property: String, after: Callable) -> Array:
	var check := CheckButton.new()
	check.focus_mode = Control.FOCUS_NONE
	check.toggled.connect(func(on): _apply(target, property, on, after))
	return [check, func(v): check.button_pressed = bool(v)]


static func _enum_items(hint: String) -> Array:
	var items := []
	var next := 0
	for part in hint.split(","):
		var bits := part.split(":")
		var value := int(bits[1]) if bits.size() > 1 and bits[1].is_valid_int() else next
		items.append([bits[0].strip_edges().capitalize(), value])
		next = value + 1
	return items


func _enum(target: Object, property: String, hint: String, after: Callable) -> Array:
	var option := OptionButton.new()
	option.focus_mode = Control.FOCUS_NONE
	for item in _enum_items(hint):
		option.add_item(item[0], item[1])
	option.item_selected.connect(func(index): _apply(target, property, option.get_item_id(index), after))
	return [option, func(v): option.select(option.get_item_index(int(v)))]


func _string_enum(target: Object, property: String, hint: String, after: Callable) -> Array:
	var option := OptionButton.new()
	option.focus_mode = Control.FOCUS_NONE
	var values := hint.split(",")
	for v in values:
		option.add_item(v)
	option.item_selected.connect(func(index): _apply(target, property, values[index], after))
	return [option, func(v): option.select(values.find(str(v)))]


func _text(target: Object, property: String, after: Callable) -> Array:
	var edit := LineEdit.new()
	# Only a changed text is applied (setters such as the clock's start_utc reset things)
	var commit := func():
		if str(target.get(property)) != edit.text:
			_apply(target, property, edit.text, after)
	edit.text_submitted.connect(func(_t):
		commit.call()
		edit.release_focus())
	edit.focus_exited.connect(commit)
	return [edit, func(v): edit.text = str(v)]


func _color(target: Object, property: String, after: Callable) -> Array:
	var picker := ColorPickerButton.new()
	picker.focus_mode = Control.FOCUS_NONE
	picker.custom_minimum_size.y = TalosTokens.CONTROL
	picker.color_changed.connect(func(c): _apply(target, property, c, after))
	return [picker, func(v): picker.color = v]


## Step that shows a value with ~4 significant digits.
static func _step_for(value: float) -> float:
	if absf(value) < 1e-9:
		return 0.001
	return minf(pow(10.0, floorf(log(absf(value)) / log(10.0)) - 3.0), 1.0)


func _spin_box(is_int: bool, step: float) -> SpinBox:
	var spin := SpinBox.new()
	spin.step = 1.0 if is_int else step
	spin.custom_arrow_step = 1.0 if is_int else step * 100.0
	spin.allow_greater = true
	spin.allow_lesser = true
	spin.min_value = -1e12
	spin.max_value = 1e12
	spin.select_all_on_focus = true
	spin.custom_minimum_size.x = 92
	spin.get_line_edit().text_submitted.connect(func(_t): spin.get_line_edit().release_focus())
	return spin


func _number(target: Object, property: String, p: Dictionary, value, after: Callable) -> Array:
	var is_int: bool = p.type == TYPE_INT
	var ranged: bool = p.hint == PROPERTY_HINT_RANGE and p.hint_string.split(",").size() >= 2
	var spin := _spin_box(is_int, _step_for(float(value)))
	var cast := func(v): return int(v) if is_int else float(v)
	if not ranged:
		spin.value_changed.connect(func(v): _apply(target, property, cast.call(v), after))
		return [spin, func(v): spin.value = float(v)]

	var parts: PackedStringArray = p.hint_string.split(",")
	var lo := float(parts[0])
	var hi := float(parts[1])
	var step := float(parts[2]) if parts.size() > 2 and parts[2].is_valid_float() else 0.0
	if step <= 0.0:
		step = 1.0 if is_int else _step_for((hi - lo) / 10.0)
	var row := HBoxContainer.new()
	var slider := HSlider.new()
	slider.min_value = lo
	slider.max_value = hi
	slider.step = step
	slider.scrollable = false # the mouse wheel scrolls the page
	slider.focus_mode = Control.FOCUS_NONE
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(slider)
	spin.step = step
	spin.custom_arrow_step = step
	row.add_child(spin)
	var syncing := [false]
	slider.value_changed.connect(func(v):
		if syncing[0]:
			return
		syncing[0] = true
		spin.value = v
		syncing[0] = false
		_apply(target, property, cast.call(v), after))
	spin.value_changed.connect(func(v):
		if syncing[0]:
			return
		syncing[0] = true
		slider.value = v
		syncing[0] = false
		_apply(target, property, cast.call(v), after))
	return [row, func(v):
		syncing[0] = true
		slider.value = float(v)
		spin.value = float(v)
		syncing[0] = false]


func _vector(target: Object, property: String, value, after: Callable) -> Array:
	var row := HBoxContainer.new()
	var count: int = {TYPE_VECTOR2: 2, TYPE_VECTOR2I: 2, TYPE_VECTOR3: 3, TYPE_VECTOR3I: 3, TYPE_VECTOR4: 4}[typeof(value)]
	var is_int := typeof(value) in [TYPE_VECTOR2I, TYPE_VECTOR3I]
	var biggest := 0.0
	for i in count:
		biggest = maxf(biggest, absf(float(value[i])))
	var spins: Array[SpinBox] = []
	for i in count:
		var spin := _spin_box(is_int, _step_for(biggest))
		spin.custom_minimum_size.x = 0
		spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		spin.prefix = "xyzw"[i]
		row.add_child(spin)
		spins.append(spin)
	var empty = value
	for spin in spins:
		spin.value_changed.connect(func(_v):
			var v = empty
			for i in count:
				v[i] = spins[i].value
			_apply(target, property, v, after))
	return [row, func(v):
		for i in count:
			spins[i].value = float(v[i])]


func _load(binding: Dictionary) -> void:
	var value = binding.target.get(binding.property)
	if value == null:
		return
	_loading = true
	binding.update.call(value)
	_loading = false
	binding.last = value


static func _same(a, b) -> bool:
	return typeof(a) == typeof(b) and a == b


## Lets a shader uniform be edited like a property ("value").
class _ShaderProxy:
	extends RefCounted
	var material: ShaderMaterial
	var uniform: StringName

	func _init(m: ShaderMaterial, u: StringName) -> void:
		material = m
		uniform = u

	func _get(property: StringName):
		if property != &"value":
			return null
		var value = material.get_shader_parameter(uniform)
		if value == null and material.shader != null:
			value = RenderingServer.shader_get_parameter_default(material.shader.get_rid(), uniform)
		return value

	func _set(property: StringName, value) -> bool:
		if property == &"value":
			material.set_shader_parameter(uniform, value)
			return true
		return false
