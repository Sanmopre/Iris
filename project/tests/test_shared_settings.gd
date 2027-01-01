extends SceneTree
## Every setting of every part of main.tscn is either shared by the computers that show one scene (IrisChannels.SHARED) or
## written down here as each computer's own. A new setting is in neither, and this fails until someone has decided:
##   godot --headless --path project -s res://tests/test_shared_settings.gd

## Parts whose settings are each computer's own.
const OWN_PARTS := {
	"CelestialClock": "the time itself is sent (IrisTime)",
	"CesiumGeoreference": "the origin is sent with the situation",
	"LocalTileset": "how fine this computer loads the terrain",
	"EyeAdaptation": "the brightness itself is sent",
	"GeoCamera": "the main computer's camera is sent",
	"DebugPanel": "its own window", "QuitDialog": "its own window", "LoadingScreen": "its own window",
	"IrisWarmUp": "each computer has its own graphics card",
	"GroundCover": "the plants stand at the same places everywhere; how many there are depends on each graphics card",
	"HatHotService": "answers of the main computer", "IgRequestManager": "answers of the main computer",
	"IgAirportManager": "answers of the main computer",
	"IgViewManager": "its own window", "EntityOrbitCamera": "its own keys", "IrisStreaming": "its own video",
	"IrisEo": "a channel shows no sensor", "IrisIr": "a channel shows no sensor", "IrisGimbal": "a channel shows no sensor",
	"IrisBuildings": "what is damaged is sent", "IrisEnvironment": "what it sets is sent",
	"RealWeather": "only the main computer asks for the forecast; what it sets is sent",
	"IrisSenControl": "only the main computer listens to it", "IrisChannels": "this is it",
}
## Settings of shared parts that are each computer's own.
const OWN_SETTINGS := {
	"BaseEntityManager": [
		"bus", "query", "include_classes", "unlabelled_classes", "focus_classes", "verbose", # where from, for whom
		"show_labels", "label_max_distance", "labels_occluded", "default_cube_size", "default_color", # stand-ins and labels
		"vehicle_light_sources", "vehicle_light_shadows", # how much this computer can draw
		"smoothing", "smoothing_interval", "position_convergence_time", "position_damping", "orientation_convergence_time",
		"orientation_damping", "unrated_orientation_convergence_time", "unrated_orientation_damping", "max_delta_time",
		"max_distance", "native_dead_reckoning", "use_commit_time", "max_update_age", # the places of the entities are sent
	],
	"InlandWater": ["wakes"], # how much this computer draws
	"PlaceNames": ["object_name"], # only the main computer publishes
	"BouncedLight": ["enabled", "reflections", "volume_distance", "sun_step", "blend_seconds"],
}

var failures := 0


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	print("== settings of the scene")
	var scene := (load("res://main.tscn") as PackedScene).instantiate()
	var seen := {}
	for node: Node in scene.find_children("*", "", true, false):
		var part := str(node.name)
		seen[part] = true
		if node.get_script() == null or OWN_PARTS.has(part):
			continue
		if not IrisChannels.SHARED.has(part):
			check(false, "%s: not in IrisChannels.SHARED, nor in OWN_PARTS here" % part)
			continue
		var which: Dictionary = IrisChannels.SHARED[part]
		var there := IrisChannels.settings_of(node)
		var decided: Array = IrisChannels.shared_settings_of(node, which) + which.get("not", []) + OWN_SETTINGS.get(part, [])
		var undecided := Array(there).filter(func(property: String) -> bool: return not property in decided)
		check(undecided.is_empty(), "%s: %d settings, each shared or this computer's own %s" % [part, there.size(), undecided if undecided else ""])
		var gone := decided.filter(func(property: String) -> bool: return not property in node)
		check(gone.is_empty(), "  and all of them exist %s" % [gone if gone else ""])
	for part: String in IrisChannels.SHARED.keys() + OWN_PARTS.keys():
		if not seen.has(part):
			check(false, "%s is not in main.tscn" % part)
	scene.free()
	print("== done, failures: ", failures)
	quit(failures)
