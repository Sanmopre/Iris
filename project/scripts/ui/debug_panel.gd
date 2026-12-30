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

const _ENVIRONMENT_PROPERTIES := [
	"background_energy_multiplier",
	"tonemap_mode", "tonemap_exposure", "tonemap_white",
	"ambient_light_energy", "ambient_light_sky_contribution",
	"ssao_enabled", "ssao_radius", "ssao_intensity", "ssao_power", "ssao_detail",
	"ssil_enabled", "ssil_radius", "ssil_intensity",
	"ssr_enabled", "ssr_max_steps",
	"glow_enabled", "glow_normalized", "glow_intensity", "glow_strength", "glow_bloom",
	"glow_hdr_threshold",
	"fog_enabled", "fog_light_color", "fog_density", "fog_sky_affect",
	"volumetric_fog_enabled", "volumetric_fog_density",
	"adjustment_enabled", "adjustment_brightness", "adjustment_contrast", "adjustment_saturation",
]
const _LIGHT_PROPERTIES := [
	"visible", "light_energy", "light_color", "light_indirect_energy", "light_volumetric_fog_energy",
	"shadow_enabled", "shadow_bias", "shadow_normal_bias", "shadow_blur", "shadow_opacity",
	"directional_shadow_mode", "directional_shadow_split_1", "directional_shadow_split_2",
	"directional_shadow_split_3", "directional_shadow_blend_splits", "directional_shadow_fade_start",
	"directional_shadow_max_distance", "directional_shadow_pancake_size",
]
const _VIEWPORT_PROPERTIES := [
	"scaling_3d_mode", "scaling_3d_scale", "fsr_sharpness", "msaa_3d", "screen_space_aa",
	"use_taa", "use_debanding", "mesh_lod_threshold", "anisotropic_filtering_level",
	"positional_shadow_atlas_size", "debug_draw",
]
const _ENGINE_PROPERTIES := ["max_fps", "time_scale", "physics_ticks_per_second"]

var _panel: PanelContainer
var _open_button: Button
var _open_glass: TalosGlass
var _stats: Label
var _page_buttons: HFlowContainer
var _page_group := ButtonGroup.new()
var _pages: Array[Control] = []
var _current_page: Control
## {target, property, update, control, page, last} for every editor; {getter, label, page} for info lines.
var _bindings: Array[Dictionary] = []
var _infos: Array[Dictionary] = []
var _loading := false
var _timer := 0.0
var _page: Control # page being built
var _pending_header := "" # group header shown before the next property added


func _ready() -> void:
	layer = 100
	_build()
	_build_pages()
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
		_refresh(true)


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
		_refresh(false)


# --- Layout -----------------------------------------------------------------------------------------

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


func _begin_page(title: String) -> VBoxContainer:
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
	_page = scroll
	return content


func _select_page(index: int) -> void:
	for i in _pages.size():
		_pages[i].visible = i == index
		(_page_buttons.get_child(i) as Button).set_pressed_no_signal(i == index)
	_current_page = _pages[index]
	_release_focus()
	_refresh(true)


func _section(box: Control, text: String) -> void:
	var label := Label.new()
	label.text = text
	label.theme_type_variation = &"TalosHeading"
	if box.get_child_count() > 0:
		box.add_child(HSeparator.new())
	box.add_child(label)


func _row(box: Control, text: String, control: Control) -> HBoxContainer:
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


func _buttons(box: Control, buttons: Array) -> void:
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 6)
	row.add_theme_constant_override("v_separation", 6)
	for entry in buttons:
		var button := Button.new()
		button.text = entry[0]
		button.focus_mode = Control.FOCUS_NONE
		button.pressed.connect(func():
			entry[1].call()
			_refresh(true))
		row.add_child(button)
	box.add_child(row)


## A read-only line refreshed with the page: `getter` returns its text.
func _info(box: Control, text: String, getter: Callable) -> void:
	var value := Label.new()
	value.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_row(box, text, value)
	_infos.append({getter = getter, label = value, page = _page})


## Switches a group of lights off, or on again. Through the control object, so that hosts see it.
func _switch_lights(night: Node, group: String) -> void:
	var level := 0.0 if float(night.call("light_level", group)) > 0.0 else 1.0
	var control := _find("IrisSenControl")
	if control == null or control.get("control") == null or control.call("set_light_group", group, level) != "":
		night.call("set_light_group", group, level)


# --- Pages ------------------------------------------------------------------------------------------

func _build_pages() -> void:
	var atmosphere := _find("Atmosphere")
	var ocean := _find("Ocean")
	var clouds := _find("VolumetricClouds")
	var clock := _find("CelestialClock")
	var lights := _find("CelestialLights")
	var camera := _find("GeoCamera")
	var entities := _find("BaseEntityManager")
	var views := _find("IgViewManager")
	var infrared := _find("Infrared")
	var hat_hot := _find("HatHotService")
	var requests := _find("IgRequestManager")
	var world := _find("WorldEnvironment") as WorldEnvironment
	var tileset := _find("Cesium3DTileset")
	var night := _find("NightLights")
	var bounced := _find("BouncedLight")
	var ground := _find("GroundWeather")
	var box: VBoxContainer

	if atmosphere != null or ocean != null or clouds != null:
		box = _begin_page("Weather")
		if atmosphere != null:
			_section(box, "Precipitation and wind")
			_properties(box, atmosphere, ["precipitation", "precipitation_intensity", "wind_speed",
					"wind_direction", "precipitation_particle_scale"])
			if ground != null:
				_section(box, "Wet and white ground")
				_properties(box, ground, ["automatic", "wetness", "puddles", "snow_depth", "speed", "thaw", "enabled"])
			_section(box, "Visibility and fog")
			_properties(box, atmosphere, ["visibility", "haze_top", "fog_visibility", "fog_base", "fog_top"])
		if clouds != null:
			_section(box, "Clouds")
			_properties(box, clouds, ["cloud_type", "coverage", "density", "cloud_floor", "cloud_ceiling", "wind",
					"cirrus_opacity", "shadow_strength"])
		if ocean != null:
			_section(box, "Sea")
			_properties(box, ocean, ["sea_wind", "wind_from", "whitecap"])

	if clock != null:
		box = _begin_page("Time")
		_section(box, "Clock")
		_info(box, "UTC", func(): return clock.call("get_utc_string"))
		_buttons(box, [
			["-6 h", func(): clock.call("add_hours", -6.0)],
			["-1 h", func(): clock.call("add_hours", -1.0)],
			["+1 h", func(): clock.call("add_hours", 1.0)],
			["+6 h", func(): clock.call("add_hours", 6.0)],
			["+12 h", func(): clock.call("add_hours", 12.0)],
			["Time-lapse", func(): clock.set("time_scale", 1800.0 if clock.get("time_scale") < 2.0 else 1.0)],
		])
		_properties(box, clock)

	if lights != null or world != null:
		box = _begin_page("Lights")
		if lights != null:
			_section(box, "Celestial lights")
			_properties(box, lights, [], func(): lights.call("update_now"))
		for light in [lights.get("sun_light") if lights != null else null,
				lights.get("moon_light") if lights != null else null]:
			if light is DirectionalLight3D:
				_section(box, (light as Node).name)
				_properties(box, light, _LIGHT_PROPERTIES)
		if bounced != null:
			_section(box, "Bounced light and reflections")
			_info(box, "Worked out", func(): return "%d times%s, %d materials" % [bounced.get("updates"),
					", now" if bounced.get("busy") else "", bounced.get("material_count")])
			_properties(box, bounced)
		if night != null:
			_section(box, "Night lights")
			_info(box, "Lamps", func(): return "%d known, %d lit by a light, windows %d %% lit" % [
					night.get("lamp_count"), night.get("lights_placed"), roundi(night.get("lit_fraction") * 100.0)])
			_properties(box, night)
			_section(box, "Light groups")
			_info(box, "In the loaded tiles", func(): return ", ".join(night.call("light_groups")))
			_buttons(box, [["Airports", "airport"], ["Warning lights", "obstruction"], ["Street lamps", "city/street_lamps"],
					["Windows", "city/windows"], ["Districts", "district"]].map(func(entry):
				return [entry[0], func(): _switch_lights(night, entry[1])]))

	if atmosphere != null:
		box = _begin_page("Atmosphere")
		_properties(box, atmosphere)
		var parameters: Resource = atmosphere.get("parameters")
		if parameters != null:
			_section(box, "Atmosphere parameters (medium)")
			# The scattering tables are rebuilt only when flagged dirty
			_properties(box, parameters, [], func(): atmosphere.set("_luts_dirty", true))

	if clouds != null:
		box = _begin_page("Clouds")
		_properties(box, clouds, [], func():
			if clouds.has_method("reset_history"):
				clouds.call("reset_history"))
		if "extra_layers" in clouds:
			_cloud_layers(box, clouds)

	if ocean != null or tileset != null:
		box = _begin_page("Water")
		if ocean != null:
			_section(box, "Ocean")
			_properties(box, ocean)
			if ocean.get("material") is ShaderMaterial:
				_section(box, "Ocean shader")
				_shader_parameters(box, ocean.get("material"))
		if tileset != null and tileset.get("water_material") is ShaderMaterial:
			_section(box, "Rivers, lakes (tileset water shader)")
			_shader_parameters(box, tileset.get("water_material"))

	if world != null and world.environment != null:
		box = _begin_page("Environment")
		_properties(box, world.environment, _ENVIRONMENT_PROPERTIES)

	if camera != null:
		box = _begin_page("Camera")
		_info(box, "Position", func():
			return "%.5f, %.5f  %.0f m" % [camera.get("latitude"), camera.get("longitude"), camera.get("height")])
		_properties(box, camera, [], func(): camera.call("apply_now"))
		_section(box, "Lens")
		_properties(box, camera, ["fov", "near", "far"])

	box = _begin_page("Rendering")
	_section(box, "Viewport")
	_properties(box, get_viewport(), _VIEWPORT_PROPERTIES)
	_section(box, "Engine")
	_properties(box, Engine, _ENGINE_PROPERTIES)
	_vsync_row(box)
	if tileset != null:
		_section(box, "Tileset (%s)" % tileset.name)
		_info(box, "Class", func(): return tileset.get_class())
		if not tileset.get_stream_stats().is_empty():
			_info(box, "From the web", func(): return _stream_text(tileset.get_stream_stats()))
		_properties(box, tileset, _own_properties(tileset))

	if entities != null:
		box = _begin_page("Entities")
		_info(box, "Entities", func(): return str(entities.call("get_entities").size()))
		_buttons(box, [["Orbit camera on / off (F)", func(): _press_key(KEY_F)]])
		# The bus and query fields below re-subscribe on Enter; an empty query = every object on the bus
		_section(box, "Sen query")
		_info(box, "In use", func(): return entities.call("get_effective_query"))
		_info(box, "Unknown types", func():
			var names: PackedStringArray = entities.call("get_untyped_objects")
			return "none" if names.is_empty() else "%d not shown (%s)" % [names.size(), ", ".join(names.slice(0, 4))])
		_buttons(box, [["Re-subscribe", func(): entities.call("reopen")]])
		_properties(box, entities)
		_effects_page(entities)

	if views != null:
		box = _begin_page("Views")
		_info(box, "Views", func():
			var names := []
			for view in views.call("get_views"):
				names.append(view.get("view_name"))
			return ", ".join(names) if not names.is_empty() else "none")
		_buttons(box, [
			["Free-fly / host view (F2)", func(): _press_key(views.get("toggle_key"))],
			["Next view (F4)", func(): _press_key(views.get("cycle_key"))],
		])
		_properties(box, views, [], func():
			if views.has_method("request_layout"):
				views.call("request_layout"))
		var channels := _find("IrisChannels")
		if channels != null:
			_section(box, "Several computers")
			_info(box, "This one and the others", func(): return channels.call("describe"))
			_properties(box, channels, ["frame_lock"])

	if infrared != null:
		box = _begin_page("Infrared")
		_info(box, "Free-fly camera", func():
			var cam: Camera3D = infrared.get("geo_camera")
			return "thermal" if cam != null and infrared.call("is_thermal", cam) else "visible")
		_buttons(box, [["Toggle thermal (F6)", func(): _press_key(infrared.get("toggle_key"))]])
		_properties(box, infrared)

	var eo := _find("IrisEo")
	if eo != null and IrisEo.available():
		_eo_page(eo)

	var ir := _find("IrisIr")
	if ir != null and IrisIr.available():
		_ir_page(ir)

	var gimbal := _find("IrisGimbal")
	if gimbal != null and IrisGimbal.available():
		_gimbal_page(gimbal)

	var streaming := _find("IrisStreaming")
	if streaming != null and IrisStreaming.available():
		_streaming_page(streaming)

	var buildings := _find("IrisBuildings") as IrisBuildings
	if buildings != null:
		_buildings_page(buildings)

	if hat_hot != null or requests != null:
		box = _begin_page("Requests")
		if hat_hot != null:
			_section(box, "HAT / HOT service")
			_properties(box, hat_hot)
		if requests != null:
			_section(box, "IG request manager")
			_properties(box, requests)


## The building in the centre of the free-fly camera's view (IrisBuildings): what is known of it, and its states.
func _buildings_page(buildings: IrisBuildings) -> void:
	var box := _begin_page("Buildings")
	var look := {"frame": -1, "building": {}, "hit": {}}
	var seen := func() -> Dictionary: # one ray for all the lines of a refresh
		if look.frame != Engine.get_process_frames():
			look.merge(buildings.looked_at(), true)
			look.frame = Engine.get_process_frames()
		return look
	var known := func(text: Callable) -> Callable:
		return func():
			var b: Dictionary = seen.call().building
			return "-" if b.is_empty() else text.call(b)
	_section(box, "In the centre of the view")
	_info(box, "Building", known.call(func(b): return b.name if not b.name.is_empty() else "no name"))
	_info(box, "Key", known.call(func(b): return b.ref))
	_info(box, "Use", known.call(func(b): return b.use.trim_prefix(b.use.get_slice("_", 0) + "_").replace("_", " ") if not b.use.is_empty() else "not known"))
	_info(box, "Height", known.call(func(b): return "%.1f m, %s" % [b.height, "%d floors" % b.levels if b.levels > 0 else "floors not known"]))
	_info(box, "Built", known.call(func(b): return str(b.year_built) if b.year_built > 0 else "not known"))
	_info(box, "State", known.call(func(b): return b.state + (" (changing)" if buildings.buildings.is_changing(b.ref) else "")))
	_info(box, "Surface", func():
		var hit: Dictionary = seen.call().hit
		if hit.is_empty():
			return "nothing there"
		var id := buildings.hat_hot_service.surface_id_of(hit)
		return id.replace("_", " ") if not id.is_empty() else "not known")
	_info(box, "Distance", func():
		var hit: Dictionary = seen.call().hit
		return "-" if hit.is_empty() else "%.1f m" % buildings.geo_camera.global_position.distance_to(hit.position))
	var to := func(state: String) -> Callable:
		return func():
			var b: Dictionary = buildings.looked_at().building
			if not b.is_empty():
				buildings.set_state(b.ref, state)
	_buttons(box, [["Intact", to.call("intact")], ["Damage", to.call("damaged")], ["Collapse", to.call("collapsed")]])
	_section(box, "All")
	_info(box, "Buildings", func(): return "%d known, %d changed" % [buildings.buildings.count(), buildings.buildings.get_changed().size()])
	_buttons(box, [["All intact", func(): buildings.buildings.reset()]])
	_properties(box, buildings, ["detonation_damage"])


## EO camera of the free-fly camera (IrisEo, the optional iris_eo module): on/off, profile, status, every setting
## and pipeline stage.
func _eo_page(eo: Node) -> void:
	var box := _begin_page("EO")
	var sensor: Node = eo.call(&"sensor_for", eo.get(&"geo_camera"))
	if sensor == null:
		_info(box, "Not available", func(): return "no free-fly camera")
		return
	_info(box, "Free-fly camera", func(): return "EO" if sensor.call(&"is_enabled") else "plain")
	_buttons(box, [["Toggle EO (F7)", func(): _press_key(eo.get(&"toggle_key"))]])
	_info(box, "Camera", func():
		if not sensor.call(&"is_enabled"):
			return "off"
		var st: Dictionary = sensor.call(&"get_status")
		var fov: Vector2 = st.get("fov_deg", Vector2.ZERO)
		var t: float = st.get("exposure_time_s", 0.0)
		return "%s 1/%d s %+.1f dB  f/%.1f  %.1f mm  FOV %.2f x %.2f  sun %d %%  level %.2f  GPU %.2f ms" % [
			"MAN" if int(sensor.get(&"gain_mode")) == 1 else "AGC", roundi(1.0 / maxf(t, 1e-6)),
			st.get("gain_db", 0.0), st.get("f_number", 0.0), st.get("focal_length_mm", 0.0), fov.x, fov.y,
			roundi(100.0 * float(st.get("sun_visibility", 0.0))), st.get("mean_level", 0.0), st.get("gpu_ms", 0.0)])
	_section(box, "Profile")
	var profiles := []
	for profile_name in sensor.call(&"available_profiles"):
		var n: String = profile_name
		profiles.append([n, func(): sensor.call(&"load_profile", n)])
	_buttons(box, profiles)
	_buttons(box, [
		["All stages on", func(): sensor.call(&"set_all_stages", true)],
		["All stages off", func(): sensor.call(&"set_all_stages", false)],
	])
	_properties(box, sensor)


## IR camera of the free-fly camera (IrisIr, the optional iris_ir module): on/off, profile, status, the thermal
## model's state, every setting and pipeline stage.
func _ir_page(ir: Node) -> void:
	var box := _begin_page("IR")
	var sensor: Node = ir.call(&"sensor_for", ir.get(&"geo_camera"))
	if sensor == null:
		_info(box, "Not available", func(): return "no free-fly camera")
		return
	_info(box, "Free-fly camera", func(): return "IR" if sensor.call(&"is_enabled") else "plain")
	_buttons(box, [["Toggle IR (F6)", func(): _press_key(ir.get(&"toggle_key"))],
			["NUC", func(): sensor.call(&"trigger_nuc")]])
	_info(box, "Camera", func():
		if not sensor.call(&"is_enabled"):
			return "off"
		var st: Dictionary = sensor.call(&"get_status")
		var span: Vector2 = st.get("agc_span_c", Vector2.ZERO)
		return "%s %.1f-%.1f um  AGC %.1f..%.1f C  %s  GPU %.2f ms" % [st.get("profile", ""),
			(st.get("band_um", Vector2.ZERO) as Vector2).x, (st.get("band_um", Vector2.ZERO) as Vector2).y,
			span.x, span.y, "NUC" if st.get("nuc", false) else "", st.get("gpu_ms", 0.0)])
	_info(box, "Thermal model", func():
		if not sensor.call(&"is_enabled"):
			return "off"
		var st: Dictionary = sensor.call(&"get_status")
		return "air %.1f C  twins %d (%d queued)  model run %.0f ms" % [st.get("air_c", 0.0),
			st.get("twins_made", 0), st.get("queued", 0), st.get("model_ms", 0.0)])
	_section(box, "Profile")
	var profiles := []
	for profile_name in sensor.call(&"available_profiles"):
		var n: String = profile_name
		profiles.append([n, func(): sensor.call(&"load_profile", n)])
	_buttons(box, profiles)
	_properties(box, sensor)


## Gimbal of the free-fly camera (IrisGimbal, the optional iris_gimbal module): what it does, commands, profile.
func _gimbal_page(glue: Node) -> void:
	var box := _begin_page("Gimbal")
	var g: RefCounted = glue.call(&"gimbal_for", IrisGimbal.FREE_CAMERA)
	if g == null:
		_info(box, "Not available", func(): return "no free-fly camera")
		return
	_info(box, "Free-fly camera", func():
		var st: Dictionary = g.call(&"get_status")
		var text := "%s" % st.mode_name
		if not str(st.target).is_empty():
			text += " %s (%s)" % [st.target, st.track_state_name]
		return text)
	_info(box, "Line of sight", func():
		var st: Dictionary = g.call(&"get_status")
		if int(st.mode) == IrisGimbal.MODE_OFF:
			return "off"
		var text := "pan %.2f  tilt %.2f  (%.1f, %.1f deg/s)  az %.2f  el %.2f  error %.3f deg%s%s" % [
			st.pan, st.tilt, st.pan_rate, st.tilt_rate, st.azimuth, st.elevation, st.error_deg,
			"  ON TARGET" if st.on_target else "", "  AT LIMIT" if st.at_limit else ""]
		if st.point_valid:
			text += "\n%.6f, %.6f  %.0f m  range %.0f m" % [st.lat, st.lon, st.alt, st.range]
		return text)
	_buttons(box, [
		["Track next (F8)", func(): glue.call(&"track_next")],
		["Lock point (Shift+F8)", func():
			var err: String = g.call(&"lock_point")
			if not err.is_empty():
				push_warning("IrisGimbal: " + err)],
		["Release (Ctrl+F8)", func(): g.call(&"release")],
	])
	_buttons(box, [
		["Stow", func(): g.call(&"stow")],
		["Look ahead", func(): g.call(&"set_angles", 0.0, 0.0)],
		["Nadir", func(): g.call(&"set_az_el", 0.0, -90.0)],
		["Scan 90 deg", func():
			var st: Dictionary = g.call(&"get_status")
			g.call(&"scan", st.azimuth, 90.0, minf(st.elevation, -5.0), 3, 2.0, 15.0)],
	])
	_section(box, "Profile")
	var profiles := []
	for profile_name in glue.call(&"available_profiles"):
		var n: String = profile_name
		profiles.append([n, func():
			var p: RefCounted = glue.call(&"load_profile", n)
			if p != null:
				g.call(&"set_profile", p)])
	_buttons(box, profiles)
	_info(box, "Profile", func():
		var p: RefCounted = g.get(&"profile")
		return "%s: %.0f/%.0f deg/s, %.0f deg/s2, %.1f Hz, %s, %s" % [p.name, p.pan_rate_max_deg_s,
			p.tilt_rate_max_deg_s, p.acceleration_deg_s2, p.bandwidth_hz,
			"stabilised" if p.stabilized else "not stabilised", "pan continuous" if p.pan_continuous else
			"pan %.0f..%.0f" % [p.pan_min_deg, p.pan_max_deg]])


## Video streams (IrisStreaming, the optional godot_streaming module): the window's and the free-fly camera's, on/off
## and their state; view streams are set up by Sen (iris.VideoStream) or the configuration, and listed here.
func _streaming_page(streaming: Node) -> void:
	var box := _begin_page("Streaming")
	var streamer := Engine.get_singleton("Streamer")
	_info(box, "Encoders", func():
		var names := PackedStringArray()
		for e in streamer.call(&"get_available_encoders"):
			names.append(str(e["name"]) + (" (hw)" if e["hardware"] else ""))
		return ", ".join(names))
	_info(box, "Capture", func(): return "GPU (compute + async readback)" if streamer.call(&"is_gpu_capture") \
			else "CPU (Compatibility renderer)")
	for source in [IrisStreaming.WINDOW, IrisStreaming.FREE_CAMERA]:
		var s: String = source
		if s not in streaming.call(&"sources"):
			continue
		_section(box, "Window (screen, with UI)" if s == IrisStreaming.WINDOW else "Free-fly camera (own render, no UI)")
		_info(box, "State", func(): return streaming.call(&"describe", s))
		_buttons(box, [
			["Start", func(): streaming.call(&"set_enabled", s, true)],
			["Stop", func(): streaming.call(&"set_enabled", s, false)],
			["Keyframe", func():
				var out: Object = streaming.call(&"get_output", s)
				if out != null:
					out.call(&"request_keyframe")],
		])
	_section(box, "Views")
	_info(box, "Streams", func():
		var lines := PackedStringArray()
		for source in streaming.call(&"sources"):
			if source != IrisStreaming.WINDOW and source != IrisStreaming.FREE_CAMERA:
				lines.append("%s: %s" % [source, streaming.call(&"describe", source)])
		return "\n".join(lines) if not lines.is_empty() else "no views")


## Effects: the entity effects' settings, test explosions in front of the camera, and the effects demo (a scripted
## battle published by Iris itself, no host needed).
func _effects_page(entities: Node) -> void:
	var box := _begin_page("Effects")
	var manager := entities as BaseEntityManager
	_section(box, "On entities: afterburner, contrails, missile smoke, dust, smoke columns, fire")
	_properties(box, entities, ["effects_enabled", "trail_mode", "contrail_altitude", "munition_motor",
			"effects_scale"])
	_section(box, "Detonations (MunitionDetonation events)")
	_properties(box, entities, ["detonations_enabled", "detonation_scale"])
	var ahead := func(kind: int, size: float, distance: float) -> void:
		var cam := get_viewport().get_camera_3d()
		if manager == null or cam == null or manager.georeference == null:
			return
		var p := cam.global_position - cam.global_basis.z * distance
		var ecef := IrisFx.engine_to_ecef(manager.georeference, p)
		if kind != DetonationEffect.Kind.AIR:
			# On the ground under that point, when terrain is loaded there
			var service := get_tree().root.find_children("*", "HatHotService", true, false)
			var lla := GeoViewCamera.ecef_to_lla(ecef[0], ecef[1], ecef[2])
			if not service.is_empty():
				var r: HatHotResult = (service[0] as HatHotService).query_geodetic(lla[0], lla[1], lla[2] + 3000.0)
				if r.valid and r.hot != null:
					ecef = GeoViewCamera.lla_to_ecef(lla[0], lla[1], float(r.hot))
					if r.material != null and int(r.material) == HatHotService.MaterialCode.water:
						kind = DetonationEffect.Kind.WATER
		manager.spawn_detonation(ecef, size * manager.detonation_scale, kind)
	_buttons(box, [
		["Air burst", func(): ahead.call(DetonationEffect.Kind.AIR, 6.0, 400.0)],
		["Missile hit", func(): ahead.call(DetonationEffect.Kind.GROUND, 6.0, 600.0)],
		["Bomb", func(): ahead.call(DetonationEffect.Kind.GROUND, 18.0, 900.0)],
		["Cannon", func(): ahead.call(DetonationEffect.Kind.GROUND, 1.5, 250.0)],
	])
	_section(box, "Demo: a scripted battle in front of the camera (Iris publishes it, no host needed)")
	var demo := get_node_or_null(^"EffectsDemo") as IrisEffectsDemo
	if demo == null:
		demo = IrisEffectsDemo.new()
		demo.name = "EffectsDemo"
		add_child(demo)
	_info(box, "Status", func(): return demo.describe())
	_buttons(box, [
		["Start", func():
			if manager != null:
				demo.start(manager, get_viewport().get_camera_3d())],
		["Stop", func(): demo.stop()],
	])
	_section(box, "People: what each attribute of rpr.Human does, 14 m in front of the camera")
	var people := get_node_or_null(^"PeopleDemo") as IrisPeopleDemo
	if people == null:
		people = IrisPeopleDemo.new()
		people.name = "PeopleDemo"
		add_child(people)
	_info(box, "Status", func(): return people.describe())
	_buttons(box, [
		["Start", func():
			if manager != null:
				people.start(manager, get_viewport().get_camera_3d(), 14.0)],
		["Stop", func(): people.stop()],
	])
	_properties(box, entities, ["people_follow_ground"])


## Finds a node of the scene by script class name (or engine class).
func _find(type_name: String) -> Node:
	var root: Node = owner if owner != null else get_parent()
	if root == null:
		return null
	for child in root.find_children("*", "", true, false):
		var script: Script = child.get_script()
		if script != null and script.get_global_name() == type_name:
			return child
		if script == null and child.is_class(type_name):
			return child
	return null


## Sends a key press through the input pipeline, so the node's own key handler does the work.
func _press_key(keycode: int) -> void:
	var event := InputEventKey.new()
	event.keycode = keycode as Key
	event.physical_keycode = keycode as Key
	event.pressed = true
	Input.parse_input_event(event)
	var release := event.duplicate() as InputEventKey
	release.pressed = false
	Input.parse_input_event(release)


## How a tileset from the web arrives, in a line.
func _stream_text(stats: Dictionary) -> String:
	var text := "%.1f MB in %d requests, %d from the disk, %d on their way" % [stats["downloaded_bytes"] / 1e6,
			stats["requests"], stats["cache_hits"] + stats["used_offline"], stats["pending"]]
	return text if stats["server_reachable"] else text + " (no answer from the server)"


## The editable properties a GDExtension / engine class adds over its base class.
func _own_properties(object: Object) -> Array:
	var names := []
	for p in ClassDB.class_get_property_list(object.get_class(), true):
		if p.usage & PROPERTY_USAGE_EDITOR and not p.usage & (PROPERTY_USAGE_GROUP | PROPERTY_USAGE_SUBGROUP | PROPERTY_USAGE_CATEGORY):
			names.append(p.name)
	return names


func _vsync_row(box: Control) -> void:
	var option := OptionButton.new()
	option.focus_mode = Control.FOCUS_NONE
	for item in [["Disabled", DisplayServer.VSYNC_DISABLED], ["Enabled", DisplayServer.VSYNC_ENABLED],
			["Adaptive", DisplayServer.VSYNC_ADAPTIVE], ["Mailbox", DisplayServer.VSYNC_MAILBOX]]:
		option.add_item(item[0], item[1])
	option.select(option.get_item_index(DisplayServer.window_get_vsync_mode()))
	option.item_selected.connect(func(index): DisplayServer.window_set_vsync_mode(option.get_item_id(index)))
	_row(box, "V-Sync", option)


## VolumetricClouds.extra_layers: an editor per layer, buttons to add and remove layers.
func _cloud_layers(box: VBoxContainer, clouds: Node) -> void:
	_section(box, "More layers")
	var page := _page
	var layers_box := VBoxContainer.new()
	var add_editors := func(layer: Resource, index: int):
		var sub := VBoxContainer.new()
		layers_box.add_child(sub)
		var previous := _page
		_page = page
		_section(sub, "Layer %d" % (index + 2))
		_properties(sub, layer)
		_page = previous
	var add := func(type: int, amount: int, base: float, top: float):
		var layers: Array = clouds.get("extra_layers")
		if layers.size() >= 4:
			return
		var layer: Resource = CloudLayer.make(type, amount, base, top)
		layers.append(layer)
		clouds.set("extra_layers", layers)
		add_editors.call(layer, layers.size() - 1)
	_buttons(box, [
		["Add stratocumulus", func(): add.call(CloudLayer.Type.STRATOCUMULUS, CloudLayer.Amount.BROKEN, 1200.0, 1700.0)],
		["Add cumulus", func(): add.call(CloudLayer.Type.CUMULUS, CloudLayer.Amount.SCATTERED, 2500.0, 4500.0)],
		["Add stratus", func(): add.call(CloudLayer.Type.STRATUS, CloudLayer.Amount.OVERCAST, 600.0, 900.0)],
		["Add cirrus", func(): add.call(CloudLayer.Type.CIRRUS, CloudLayer.Amount.SCATTERED, 9000.0, 9500.0)],
		["Remove last", func():
			var layers: Array = clouds.get("extra_layers")
			if layers.is_empty():
				return
			layers.pop_back()
			clouds.set("extra_layers", layers)
			if layers_box.get_child_count() > 0:
				layers_box.get_child(layers_box.get_child_count() - 1).free()
				for i in range(_bindings.size() - 1, -1, -1):
					if not is_instance_valid(_bindings[i].control):
						_bindings.remove_at(i)],
	])
	box.add_child(layers_box)
	var existing: Array = clouds.get("extra_layers")
	for i in existing.size():
		add_editors.call(existing[i], i)


# --- Property editors -------------------------------------------------------------------------------

## Adds an editor for each property of `target`: the given names, or (none given) every exported
## script variable, under its @export_group headers. `after` runs after each change.
func _properties(box: Control, target: Object, names: Array = [], after := Callable()) -> void:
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
func _shader_parameters(box: Control, material: ShaderMaterial) -> void:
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
		_section(box, _pending_header.capitalize())
		_pending_header = ""
	var control: Control = editor[0]
	_row(box, label if label != "" else property.capitalize(), control)
	var binding := {target = target, property = property, update = editor[1], control = control,
			page = _page, last = null}
	_bindings.append(binding)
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


# --- Refresh ----------------------------------------------------------------------------------------

func _load(binding: Dictionary) -> void:
	var value = binding.target.get(binding.property)
	if value == null:
		return
	_loading = true
	binding.update.call(value)
	_loading = false
	binding.last = value


## Re-reads the values on the page shown (every value with `force`), except the one being edited.
func _refresh(force: bool) -> void:
	if _stats == null:
		return
	var fps := Engine.get_frames_per_second()
	_stats.text = "%d fps   %.1f ms   %d draws   %.2f M tris   %.0f MB VRAM" % [
		fps, 1000.0 / maxf(fps, 1.0),
		Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1e6,
		Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0]
	for info in _infos:
		if info.page == _current_page:
			info.label.text = str(info.getter.call())
	if not force and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		return # dragging a slider or picking a colour
	var focus := get_viewport().gui_get_focus_owner()
	for binding in _bindings:
		if binding.page != _current_page or not is_instance_valid(binding.target):
			continue
		var control: Control = binding.control
		if focus != null and (focus == control or control.is_ancestor_of(focus)):
			continue
		var value = binding.target.get(binding.property)
		if force or not _same(value, binding.last):
			_load(binding)


static func _same(a, b) -> bool:
	return typeof(a) == typeof(b) and a == b


func _focus_in_panel() -> bool:
	var focus := get_viewport().gui_get_focus_owner()
	return focus != null and _panel.is_ancestor_of(focus)


func _release_focus() -> void:
	if _focus_in_panel():
		get_viewport().gui_release_focus()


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
