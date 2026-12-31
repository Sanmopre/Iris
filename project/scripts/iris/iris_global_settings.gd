class_name IrisGlobalSettings
extends RefCounted
## Applies an iris.GlobalConfiguration (global_configuration.yaml, IrisControl.globalConfiguration) to Godot.
##
##   general.timeDilation      Engine.time_scale
##   general.maxFPS            Engine.max_fps (0 = unlimited)
##   general.vsync             the window's V-Sync
##   general.outputHDR         the window's HDR output, where this Godot has it
##   resolution.screenMode     window mode: windowed, fullscreen (exclusive), windowedFullscreen (borderless)
##   resolution.resolution     window size, when windowed
##   superResolution           3D scaling: every method (tsr, dlss, fsr, xess) maps to FSR 2, Godot's temporal
##                             upscaler; screenPercentage = 3D scale; optimalScreenPercentage keeps the project's scale
##   scalability (low, medium, high, epic, cinematic; epic = the project's own settings):
##     shadowQuality             directional shadow atlas size, soft shadow filter quality; contact shadows from high
##     antiAliasingQuality       FSR 2 already gives temporal AA; cinematic adds MSAA 2x
##     postProcessingQuality     SSAO quality
##     globalIlluminationQuality SSIL quality; bounced light (BouncedLight) from medium
##     reflectionQuality         windows that reflect the street (BouncedLight) from medium
##     visualEffectQuality       clouds, sunbeams in the haze and clouds in reflections: how finely they are drawn (SKY)
##     textureQuality            anisotropic filtering
##     viewDistanceQuality       3D Tiles maximum screen space error (x4 low ... x0.75 cinematic of the tileset's own)
##     foliageQuality            grass, flowers, bushes, stones and boulders around the camera (GroundCover): none at low; the
##                               scanned ground close up (GroundDetail) from medium
##   overallQuality and shadingQuality have no counterpart in Iris (not applied).
## Window settings are skipped when the command line sets the window (--windowed, --fullscreen, --resolution,
## --position, -f, -w) or there is no window (--headless).

enum { LOW, MEDIUM, HIGH, EPIC, CINEMATIC }

## Small shadows of the sun where things touch, worked out on the screen (Godot 4.8).
const CONTACT_SHADOWS := "rendering/lights_and_shadows/contact_shadow/"


## What visualEffectQuality sets, from low to cinematic: texels of the picture for each of the clouds and of the shaded air, steps
## through the shaded air, light shafts between houses, width of the clouds' picture for reflections.
const SKY := [
	{"clouds": 4, "air": 4, "steps": 12, "streets": false, "reflections": 192},
	{"clouds": 3, "air": 3, "steps": 16, "streets": true, "reflections": 256},
	{"clouds": 2, "air": 2, "steps": 20, "streets": true, "reflections": 384},
	{"clouds": 1, "air": 2, "steps": 20, "streets": true, "reflections": 384},
	{"clouds": 1, "air": 2, "steps": 28, "streets": true, "reflections": 512},
]


## Applies `cfg` (a GlobalConfiguration as a dictionary, enums as keys or names) to the scene of `node`.
static func apply(cfg: Dictionary, node: Node) -> void:
	var general: Dictionary = cfg.get("general", {})
	var resolution: Dictionary = cfg.get("resolution", {})
	var upscale: Dictionary = cfg.get("superResolution", {})
	var scalability: Dictionary = cfg.get("scalability", {})

	Engine.time_scale = maxf(float(general.get("timeDilation", 1.0)), 0.0)
	Engine.max_fps = int(general.get("maxFPS", 0))
	var window := node.get_tree().root
	if _window_is_ours():
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if _bool(general.get("vsync", true)) else DisplayServer.VSYNC_DISABLED)
		if "hdr_output_requested" in window:
			window.set("hdr_output_requested", _bool(general.get("outputHDR", false)))
		var mode := _enum(resolution.get("screenMode", 0), SenCommon.ScreenMode)
		match mode:
			SenCommon.ScreenMode.fullscreen:
				window.mode = Window.MODE_EXCLUSIVE_FULLSCREEN
			SenCommon.ScreenMode.windowedFullscreen:
				window.mode = Window.MODE_FULLSCREEN
			_:
				window.mode = Window.MODE_WINDOWED
				var size: Dictionary = resolution.get("resolution", {})
				if int(size.get("width", 0)) > 0 and int(size.get("height", 0)) > 0:
					window.size = Vector2i(int(size.width), int(size.height))

	var scale := float(ProjectSettings.get_setting("rendering/scaling_3d/scale", 1.0))
	if not _bool(upscale.get("optimalScreenPercentage", true)):
		scale = clampf(float(upscale.get("screenPercentage", 100.0)) / 100.0, 0.25, 2.0)
	var aniso: int = [Viewport.ANISOTROPY_DISABLED, Viewport.ANISOTROPY_2X, Viewport.ANISOTROPY_4X, Viewport.ANISOTROPY_16X,
		Viewport.ANISOTROPY_16X][_level(scalability, "textureQuality")]
	var msaa := Viewport.MSAA_2X if _level(scalability, "antiAliasingQuality") == CINEMATIC else Viewport.MSAA_DISABLED
	var viewports: Array[Viewport] = [window]
	for sub in node.get_tree().root.find_children("*", "SubViewport", true, false):
		# (own_render_settings: pictures that something works with, not shown)
		if not (sub as SubViewport).disable_3d and not sub.has_meta(&"own_render_settings"):
			viewports.append(sub)
	for vp in viewports:
		vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR2
		vp.scaling_3d_scale = scale
		vp.anisotropic_filtering_level = aniso
		vp.msaa_3d = msaa

	var shadow := _level(scalability, "shadowQuality")
	RenderingServer.directional_shadow_atlas_set_size([2048, 4096, 4096, 8192, 8192][shadow], false)
	var soft: int = [RenderingServer.SHADOW_QUALITY_SOFT_VERY_LOW, RenderingServer.SHADOW_QUALITY_SOFT_LOW,
		RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM, RenderingServer.SHADOW_QUALITY_SOFT_HIGH,
		RenderingServer.SHADOW_QUALITY_SOFT_ULTRA][shadow]
	RenderingServer.directional_soft_shadow_filter_set_quality(soft)
	RenderingServer.positional_soft_shadow_filter_set_quality(soft)
	# (the renderer reads both each frame)
	ProjectSettings.set_setting(CONTACT_SHADOWS + "enabled", shadow >= HIGH)
	ProjectSettings.set_setting(CONTACT_SHADOWS + "shadow_length", [0, 0, 0, 1, 2][shadow])

	var ssao := _level(scalability, "postProcessingQuality")
	RenderingServer.environment_set_ssao_quality(mini(ssao, 3), ssao < HIGH, 0.5, 2, 50.0, 300.0)
	var ssil := _level(scalability, "globalIlluminationQuality")
	RenderingServer.environment_set_ssil_quality(mini(ssil, 3), ssil < HIGH, 0.5, 4, 50.0, 300.0)
	for light in node.get_tree().get_nodes_in_group(&"bounced_light"):
		light.enabled = ssil > LOW
		light.reflections = _level(scalability, "reflectionQuality") > LOW

	var foliage := _level(scalability, "foliageQuality")
	for cover in node.get_tree().get_nodes_in_group(&"ground_cover"):
		cover.detail = [0.0, 0.35, 0.7, 1.0, 1.0][foliage]
	for ground in node.get_tree().get_nodes_in_group(&"ground_detail"):
		ground.enabled = foliage > LOW
	var sky: Dictionary = SKY[_level(scalability, "visualEffectQuality")]
	var clouds := IrisNodes.find(node.get_tree(), &"VolumetricClouds") as VolumetricClouds
	if clouds != null:
		clouds.resolution_divider = sky.clouds
		clouds.reflection_size = sky.reflections
	var atmosphere := IrisNodes.atmosphere(node.get_tree())
	if atmosphere != null:
		atmosphere.sunbeam_divider = sky.air
		atmosphere.sunbeam_steps = sky.steps
		atmosphere.street_beams_allowed = sky.streets

	var sse_factor: float = [4.0, 2.0, 1.5, 1.0, 0.75][_level(scalability, "viewDistanceQuality")]
	for tileset in node.get_tree().root.find_children("*", "Cesium3DTileset", true, false):
		if not "maximum_screen_space_error" in tileset:
			continue
		if not tileset.has_meta(&"iris_base_sse"):
			tileset.set_meta(&"iris_base_sse", tileset.get("maximum_screen_space_error"))
		tileset.set("maximum_screen_space_error", float(tileset.get_meta(&"iris_base_sse")) * sse_factor)


static func _window_is_ours() -> bool:
	if DisplayServer.get_name() == "headless":
		return false
	for arg in OS.get_cmdline_args():
		if arg in ["--windowed", "--fullscreen", "-f", "-w", "--resolution", "--position", "--maximized", "-m"]:
			return false
	return true


static func _level(scalability: Dictionary, key: String) -> int:
	return clampi(_enum(scalability.get(key, EPIC), SenCommon.ScalabilityValue), LOW, CINEMATIC)


## An enum value given as its key or its name.
static func _enum(v: Variant, values: Dictionary) -> int:
	if v is String or v is StringName:
		return int(values.get(str(v), 0))
	return int(v)


static func _bool(v: Variant) -> bool:
	if v is String:
		return v.to_lower() in ["true", "yes", "on", "1"]
	return bool(v)
