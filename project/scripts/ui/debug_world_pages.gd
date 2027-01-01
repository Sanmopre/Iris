class_name DebugWorldPages
extends RefCounted
## The pages of the DebugPanel on the world: weather, time, lights, atmosphere, clouds, water, camera, rendering.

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

var panel: DebugPanel
var ui: DebugEditors


func _init(debug_panel: DebugPanel) -> void:
	panel = debug_panel
	ui = panel.editors


func build() -> void:
	var atmosphere := IrisNodes.find(panel.get_tree(), &"Atmosphere") as Atmosphere
	var ocean := IrisNodes.find(panel.get_tree(), &"Ocean") as Ocean
	var clouds := IrisNodes.find(panel.get_tree(), &"VolumetricClouds") as VolumetricClouds
	var clock := IrisNodes.find(panel.get_tree(), &"CelestialClock") as CelestialClock
	var lights := IrisNodes.find(panel.get_tree(), &"CelestialLights") as CelestialLights
	var camera := IrisNodes.find(panel.get_tree(), &"GeoCamera") as GeoCamera
	var world := IrisNodes.find(panel.get_tree(), &"WorldEnvironment") as WorldEnvironment
	var tileset := IrisNodes.find(panel.get_tree(), &"Cesium3DTileset") as Cesium3DTileset
	var night := IrisNodes.find(panel.get_tree(), &"NightLights") as NightLights
	var bounced := IrisNodes.find(panel.get_tree(), &"BouncedLight") as BouncedLight
	var ground := IrisNodes.find(panel.get_tree(), &"GroundWeather") as GroundWeather
	var rooms := IrisNodes.find(panel.get_tree(), &"FacadeRooms") as FacadeRooms
	var lightning := IrisNodes.find(panel.get_tree(), &"Lightning") as Lightning
	var dust_devils := IrisNodes.find(panel.get_tree(), &"DustDevils") as DustDevils
	var plants := IrisNodes.find(panel.get_tree(), &"PlantWind") as PlantWind
	var seasons := IrisNodes.find(panel.get_tree(), &"Seasons") as Seasons
	var close_up := IrisNodes.find(panel.get_tree(), &"GroundDetail") as GroundDetail
	var cover := IrisNodes.find(panel.get_tree(), &"GroundCover") as GroundCover
	var floods := IrisNodes.find(panel.get_tree(), &"FloodWater") as FloodWater
	var inland := IrisNodes.find(panel.get_tree(), &"InlandWater") as InlandWater
	var moving := IrisNodes.find(panel.get_tree(), &"TileMotion") as TileMotion
	var smoke := IrisNodes.find(panel.get_tree(), &"ChimneySmoke") as ChimneySmoke
	var glass := IrisNodes.find(panel.get_tree(), &"CameraGlass") as CameraGlass
	var birds := IrisNodes.find(panel.get_tree(), &"Birds") as Birds
	var box: VBoxContainer

	if atmosphere != null or ocean != null or clouds != null:
		box = panel.begin_page("Weather")
		var real := IrisNodes.find(panel.get_tree(), &"RealWeather") as RealWeather
		if real != null:
			_real_weather(box, real)
		if atmosphere != null:
			ui.section(box, "Precipitation and wind")
			ui.properties(box, atmosphere, ["precipitation", "precipitation_intensity", "wind_speed",
					"wind_direction", "precipitation_particle_scale", "snow_line"])
			if plants != null:
				ui.section(box, "Trees and crops in the wind")
				ui.properties(box, plants, ["breeze", "strength", "enabled"])
			if moving != null:
				ui.section(box, "Turbines, flags, wires and traffic lights")
				ui.properties(box, moving, ["breeze", "turbine_speed", "traffic_lights", "enabled"])
			if smoke != null:
				ui.section(box, "Smoke and steam")
				ui.properties(box, smoke, ["strength", "homes", "enabled"])
			if ground != null:
				ui.section(box, "Wet and white ground")
				ui.properties(box, ground, ["automatic", "wetness", "puddles", "snow_depth", "ice", "speed", "thaw", "north_slopes", "thick_snow", "tracks", "enabled"])
			if seasons != null:
				ui.section(box, "Seasons")
				ui.properties(box, seasons, ["fixed_day", "strength", "enabled"])
			if close_up != null:
				ui.section(box, "Ground close up")
				ui.properties(box, close_up, ["strength", "relief", "rock", "enabled"])
			if cover != null:
				ui.section(box, "Grass, bushes and stones")
				ui.properties(box, cover, ["detail", "shadows", "enabled"])
			if glass != null:
				ui.section(box, "Glass before the camera")
				ui.properties(box, glass, ["kind", "automatic", "wetness", "wipers", "ice", "dirt", "fixed_airspeed", "enabled"])
			ui.section(box, "Visibility and fog")
			ui.properties(box, atmosphere, ["visibility", "haze_top", "fog_visibility", "fog_base", "fog_top",
					"valley_fog_visibility", "valley_fog_depth", "dust_visibility", "dust_top", "town_haze"])
			ui.section(box, "Sunbeams")
			ui.properties(box, atmosphere, ["sunbeams", "mountain_shade", "street_beams"])
		if clouds != null:
			ui.section(box, "Clouds")
			ui.properties(box, clouds, ["cloud_type", "coverage", "density", "cloud_floor", "cloud_ceiling", "wind",
					"cirrus_opacity", "shadow_strength", "halo", "rainbow"])
			ui.buttons(box, [["Storm ahead", func(): _storm_ahead(atmosphere)], ["No storm", func(): atmosphere.areas.clear()]])
		if lightning != null:
			ui.section(box, "Lightning")
			ui.properties(box, lightning, ["flashes_per_minute", "ground_share", "brightness"])
		if dust_devils != null:
			ui.section(box, "Dust devils")
			ui.properties(box, dust_devils, ["amount", "warm", "most_wind"])
		if ocean != null:
			ui.section(box, "Sea")
			ui.properties(box, ocean, ["sea_wind", "wind_from", "whitecap"])

	if clock != null:
		box = panel.begin_page("Time")
		ui.section(box, "Clock")
		ui.info(box, "UTC", func(): return clock.get_utc_string())
		ui.buttons(box, [
			["-6 h", func(): clock.add_hours(-6.0)],
			["-1 h", func(): clock.add_hours(-1.0)],
			["+1 h", func(): clock.add_hours(1.0)],
			["+6 h", func(): clock.add_hours(6.0)],
			["+12 h", func(): clock.add_hours(12.0)],
			["Time-lapse", func(): clock.set("time_scale", 1800.0 if clock.get("time_scale") < 2.0 else 1.0)],
		])
		ui.properties(box, clock)

	if lights != null or world != null:
		box = panel.begin_page("Lights")
		if lights != null:
			ui.section(box, "Celestial lights")
			ui.properties(box, lights, [], func(): lights.update_now())
		for light in [lights.get("sun_light") if lights != null else null,
				lights.get("moon_light") if lights != null else null]:
			if light is DirectionalLight3D:
				ui.section(box, (light as Node).name)
				ui.properties(box, light, _LIGHT_PROPERTIES)
		if bounced != null:
			ui.section(box, "Bounced light and reflections")
			ui.info(box, "Worked out", func(): return "%d times%s, %d materials" % [bounced.get("updates"),
					", now" if bounced.get("busy") else "", bounced.get("material_count")])
			ui.properties(box, bounced)
		if rooms != null:
			ui.section(box, "Windows of simple buildings")
			ui.properties(box, rooms, ["relief_distance", "room_distance", "room_brightness", "steps", "enabled"])
		if night != null:
			ui.section(box, "Night lights")
			ui.info(box, "Lamps", func(): return "%d known, %d lit by a light, windows %d %% lit" % [
					night.get("lamp_count"), night.get("lights_placed"), roundi(night.get("lit_fraction") * 100.0)])
			ui.properties(box, night)
			ui.section(box, "Light groups")
			ui.info(box, "In the loaded tiles", func(): return ", ".join(night.light_groups()))
			ui.buttons(box, [["Airports", "airport"], ["Warning lights", "obstruction"], ["Street lamps", "city/street_lamps"],
					["Windows", "city/windows"], ["Districts", "district"]].map(func(entry):
				return [entry[0], func(): _switch_lights(night, entry[1])]))

	if atmosphere != null:
		box = panel.begin_page("Atmosphere")
		ui.properties(box, atmosphere)
		var parameters: Resource = atmosphere.get("parameters")
		if parameters != null:
			ui.section(box, "Atmosphere parameters (medium)")
			# The scattering tables are rebuilt only when flagged dirty
			ui.properties(box, parameters, [], func(): atmosphere.set("_luts_dirty", true))

	if clouds != null:
		box = panel.begin_page("Clouds")
		ui.properties(box, clouds, [], func():
			if clouds.has_method("reset_history"):
				clouds.reset_history())
		if "extra_layers" in clouds:
			_cloud_layers(box, clouds)

	if birds != null:
		box = panel.begin_page("Birds")
		ui.info(box, "Around here", func(): return "%d flocks (%d random), %d birds drawn" % [birds.get_stats().groups, birds.get_stats().random, birds.get_stats().drawn])
		ui.properties(box, birds, ["enabled", "random_birds", "amount", "reach"])

	if ocean != null or tileset != null:
		box = panel.begin_page("Water")
		if ocean != null:
			ui.section(box, "Ocean")
			ui.properties(box, ocean)
			if ocean.get("material") is ShaderMaterial:
				ui.section(box, "Ocean shader")
				ui.shader_parameters(box, ocean.get("material"))
		if inland != null:
			ui.section(box, "Rivers, lakes")
			ui.properties(box, inland, ["breeze", "wave_strength", "gusts", "lake_waves", "current", "wakes"])
		if floods != null:
			ui.section(box, "Floods")
			ui.properties(box, floods, ["flood", "current"])
		if tileset != null and tileset.get("water_material") is ShaderMaterial:
			ui.section(box, "Rivers, lakes (tileset water shader)")
			ui.shader_parameters(box, tileset.get("water_material"))

	if world != null and world.environment != null:
		box = panel.begin_page("Environment")
		ui.properties(box, world.environment, _ENVIRONMENT_PROPERTIES)

	if camera != null:
		box = panel.begin_page("Camera")
		ui.info(box, "Position", func():
			return "%.5f, %.5f  %.0f m" % [camera.get("latitude"), camera.get("longitude"), camera.get("height")])
		ui.properties(box, camera, [], func(): camera.apply_now())
		ui.section(box, "Lens")
		ui.properties(box, camera, ["fov", "near", "far"])

	box = panel.begin_page("Rendering")
	ui.section(box, "Viewport")
	ui.properties(box, panel.get_viewport(), _VIEWPORT_PROPERTIES)
	ui.section(box, "Engine")
	ui.properties(box, Engine, _ENGINE_PROPERTIES)
	_vsync_row(box)
	if tileset != null:
		ui.section(box, "Tileset (%s)" % tileset.name)
		ui.info(box, "Class", func(): return tileset.get_class())
		if not tileset.get_stream_stats().is_empty():
			ui.info(box, "From the web", func(): return _stream_text(tileset.get_stream_stats()))
		ui.properties(box, tileset, _own_properties(tileset))


## Switches a group of lights off, or on again. Through the control object, so that hosts see it.
func _switch_lights(night: NightLights, group: String) -> void:
	var level := 0.0 if float(night.light_level(group)) > 0.0 else 1.0
	var control := IrisNodes.find(panel.get_tree(), &"IrisSenControl") as IrisSenControl
	if control == null or control.get("control") == null or control.set_light_group(group, level) != "":
		night.set_light_group(group, level)


## A thunderstorm with heavy rain 35 km in front of the camera.
func _storm_ahead(atmosphere: Atmosphere) -> void:
	var camera := IrisNodes.find(panel.get_tree(), &"GeoCamera") as GeoCamera
	if camera == null or atmosphere == null:
		return
	var way := deg_to_rad(float(camera.get("heading")))
	var area := WeatherArea.new()
	area.latitude = float(camera.get("latitude")) + cos(way) * 35000.0 / WeatherArea.METRES_PER_DEGREE
	area.longitude = float(camera.get("longitude")) + sin(way) * 35000.0 / (WeatherArea.METRES_PER_DEGREE * cos(deg_to_rad(area.latitude)))
	area.half_size = Vector2(9000.0, 9000.0)
	area.own_clouds = true
	area.clouds = [CloudLayer.make(CloudLayer.Type.CUMULONIMBUS, CloudLayer.Amount.OVERCAST, 1800.0, 12500.0)]
	area.precipitation = Precipitation.Type.RAIN
	area.precipitation_intensity = 0.8
	area.rain_top = 2100.0
	atmosphere.areas.append(area)


## VolumetricClouds.extra_layers: an editor per layer, buttons to add and remove layers.
func _cloud_layers(box: VBoxContainer, clouds: VolumetricClouds) -> void:
	ui.section(box, "More layers")
	var page := ui.page
	var layers_box := VBoxContainer.new()
	var add_editors := func(layer: Resource, index: int):
		var sub := VBoxContainer.new()
		layers_box.add_child(sub)
		var previous := ui.page
		ui.page = page
		ui.section(sub, "Layer %d" % (index + 2))
		ui.properties(sub, layer)
		ui.page = previous
	var add := func(type: int, amount: int, base: float, top: float):
		var layers: Array = clouds.get("extra_layers")
		if layers.size() >= 4:
			return
		var layer: Resource = CloudLayer.make(type, amount, base, top)
		layers.append(layer)
		clouds.set("extra_layers", layers)
		add_editors.call(layer, layers.size() - 1)
	ui.buttons(box, [
		["Add stratocumulus", func(): add.call(CloudLayer.Type.STRATOCUMULUS, CloudLayer.Amount.BROKEN, 1200.0, 1700.0)],
		["Add cumulus", func(): add.call(CloudLayer.Type.CUMULUS, CloudLayer.Amount.SCATTERED, 2500.0, 4500.0)],
		["Add stratus", func(): add.call(CloudLayer.Type.STRATUS, CloudLayer.Amount.OVERCAST, 600.0, 900.0)],
		["Add cumulonimbus", func(): add.call(CloudLayer.Type.CUMULONIMBUS, CloudLayer.Amount.SCATTERED, 1800.0, 12500.0)],
		["Add cirrus", func(): add.call(CloudLayer.Type.CIRRUS, CloudLayer.Amount.SCATTERED, 9000.0, 9500.0)],
		["Add mackerel sky", func(): add.call(CloudLayer.Type.ALTOCUMULUS, CloudLayer.Amount.BROKEN, 3800.0, 4150.0)],
		["Add high ripples", func(): add.call(CloudLayer.Type.CIRROCUMULUS, CloudLayer.Amount.BROKEN, 7500.0, 7800.0)],
		["Add grey veil", func(): add.call(CloudLayer.Type.ALTOSTRATUS, CloudLayer.Amount.OVERCAST, 3500.0, 5000.0)],
		["Add high veil", func(): add.call(CloudLayer.Type.CIRROSTRATUS, CloudLayer.Amount.OVERCAST, 8000.0, 8800.0)],
		["Add lens clouds", func(): add.call(CloudLayer.Type.LENTICULAR, CloudLayer.Amount.SCATTERED, 4200.0, 4900.0)],
		["Add sea fog", func(): add.call(CloudLayer.Type.SEA_FOG, CloudLayer.Amount.BROKEN, 0.0, 180.0)],
		["Remove last", func():
			var layers: Array = clouds.get("extra_layers")
			if layers.is_empty():
				return
			layers.pop_back()
			clouds.set("extra_layers", layers)
			if layers_box.get_child_count() > 0:
				layers_box.get_child(layers_box.get_child_count() - 1).free()
				ui.forget_freed()],
	])
	box.add_child(layers_box)
	var existing: Array = clouds.get("extra_layers")
	for i in existing.size():
		add_editors.call(existing[i], i)


func _real_weather(box: VBoxContainer, real: RealWeather) -> void:
	ui.section(box, "Weather of a real day")
	var row := HBoxContainer.new()
	var day := LineEdit.new()
	day.placeholder_text = "2021-01-09T12:00"
	day.tooltip_text = "Day and hour (UTC), from 2021 to two weeks from now: the American forecast, over the internet"
	day.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	day.text_submitted.connect(func(text): real.start(text))
	row.add_child(day)
	box.add_child(row)
	ui.buttons(box, [
		["Take it", func(): real.start(day.text if not day.text.is_empty() else day.placeholder_text)],
		["Stop", func(): real.stop()],
	])
	ui.info(box, "Weather", func(): return real.text)


func _vsync_row(box: Control) -> void:
	var option := OptionButton.new()
	option.focus_mode = Control.FOCUS_NONE
	for item in [["Disabled", DisplayServer.VSYNC_DISABLED], ["Enabled", DisplayServer.VSYNC_ENABLED],
			["Adaptive", DisplayServer.VSYNC_ADAPTIVE], ["Mailbox", DisplayServer.VSYNC_MAILBOX]]:
		option.add_item(item[0], item[1])
	option.select(option.get_item_index(DisplayServer.window_get_vsync_mode()))
	option.item_selected.connect(func(index): DisplayServer.window_set_vsync_mode(option.get_item_id(index)))
	ui.row(box, "V-Sync", option)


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
