class_name DebugEntityPages
extends RefCounted
## The pages of the DebugPanel on the entities, the views, the buildings and the requests of hosts.

var panel: DebugPanel
var ui: DebugEditors


func _init(debug_panel: DebugPanel) -> void:
	panel = debug_panel
	ui = panel.editors


func build() -> void:
	var entities := IrisNodes.find(panel.get_tree(), &"BaseEntityManager") as BaseEntityManager
	var views := IrisNodes.find(panel.get_tree(), &"IgViewManager") as IgViewManager
	var box: VBoxContainer

	if entities != null:
		box = panel.begin_page("Entities")
		ui.info(box, "Entities", func(): return str(entities.get_entities().size()))
		ui.buttons(box, [["Orbit camera on / off (F)", func(): panel.press_key(KEY_F)]])
		# The bus and query fields below re-subscribe on Enter; an empty query = every object on the bus
		ui.section(box, "Sen query")
		ui.info(box, "In use", func(): return entities.get_effective_query())
		ui.info(box, "Unknown types", func():
			var names: PackedStringArray = entities.get_untyped_objects()
			return "none" if names.is_empty() else "%d not shown (%s)" % [names.size(), ", ".join(names.slice(0, 4))])
		ui.buttons(box, [["Re-subscribe", func(): entities.reopen()]])
		ui.properties(box, entities)
		_effects_page(entities)

	if views != null:
		box = panel.begin_page("Views")
		ui.info(box, "Views", func():
			var names := []
			for view in views.get_views():
				names.append(view.get("view_name"))
			return ", ".join(names) if not names.is_empty() else "none")
		ui.buttons(box, [
			["Free-fly / host view (F2)", func(): panel.press_key(views.get("toggle_key"))],
			["Next view (F4)", func(): panel.press_key(views.get("cycle_key"))],
		])
		ui.properties(box, views, [], func():
			if views.has_method("request_layout"):
				views.request_layout())
		var channels := IrisNodes.find(panel.get_tree(), &"IrisChannels") as IrisChannels
		if channels != null:
			ui.section(box, "Several computers")
			ui.info(box, "This one and the others", func(): return channels.describe())
			ui.properties(box, channels, ["frame_lock"])


func build_requests() -> void:
	var hat_hot := IrisNodes.find(panel.get_tree(), &"HatHotService") as HatHotService
	var requests := IrisNodes.find(panel.get_tree(), &"IgRequestManager") as IgRequestManager
	var box: VBoxContainer

	var buildings := IrisNodes.find(panel.get_tree(), &"IrisBuildings") as IrisBuildings
	if buildings != null:
		_buildings_page(buildings)
	var names := IrisNodes.find(panel.get_tree(), &"IrisPlaceNames") as IrisPlaceNames
	if names != null:
		_names_page(names)

	var wildfires := IrisNodes.find(panel.get_tree(), &"Wildfires") as Wildfires
	if wildfires != null:
		_wildfires_page(wildfires)

	if hat_hot != null or requests != null:
		box = panel.begin_page("Requests")
		if hat_hot != null:
			ui.section(box, "HAT / HOT service")
			ui.properties(box, hat_hot)
		if requests != null:
			ui.section(box, "IG request manager")
			ui.properties(box, requests)


## The building in the centre of the free-fly camera's view (IrisBuildings): what is known of it, and its states.
func _buildings_page(buildings: IrisBuildings) -> void:
	var box := panel.begin_page("Buildings")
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
	ui.section(box, "In the centre of the view")
	ui.info(box, "Building", known.call(func(b): return b.name if not b.name.is_empty() else "no name"))
	ui.info(box, "Key", known.call(func(b): return b.ref))
	ui.info(box, "Use", known.call(func(b): return b.use.trim_prefix(b.use.get_slice("_", 0) + "_").replace("_", " ") if not b.use.is_empty() else "not known"))
	ui.info(box, "Height", known.call(func(b): return "%.1f m, %s" % [b.height, "%d floors" % b.levels if b.levels > 0 else "floors not known"]))
	ui.info(box, "Built", known.call(func(b): return str(b.year_built) if b.year_built > 0 else "not known"))
	ui.info(box, "State", known.call(func(b): return b.state + (" (changing)" if buildings.buildings.is_changing(b.ref) else "")))
	ui.info(box, "Surface", func():
		var hit: Dictionary = seen.call().hit
		if hit.is_empty():
			return "nothing there"
		var id := buildings.hat_hot_service.surface_id_of(hit)
		return id.replace("_", " ") if not id.is_empty() else "not known")
	ui.info(box, "Distance", func():
		var hit: Dictionary = seen.call().hit
		return "-" if hit.is_empty() else "%.1f m" % buildings.geo_camera.global_position.distance_to(hit.position))
	var to := func(state: String) -> Callable:
		return func():
			var b: Dictionary = buildings.looked_at().building
			if not b.is_empty():
				buildings.set_state(b.ref, state)
	ui.buttons(box, [["Intact", to.call("intact")], ["Damage", to.call("damaged")], ["Collapse", to.call("collapsed")]])
	ui.section(box, "All")
	ui.info(box, "Buildings", func(): return "%d known, %d changed" % [buildings.buildings.count(), buildings.buildings.get_changed().size()])
	ui.buttons(box, [["All intact", func(): buildings.buildings.reset()]])
	ui.properties(box, buildings, ["detonation_damage"])


## What the place in the centre of the free-fly camera's view is called (IrisPlaceNames), and the names over the picture.
func _names_page(names: IrisPlaceNames) -> void:
	var box := panel.begin_page("Names")
	var look := {"frame": -1, "place": {}}
	var say := func(text: Callable) -> Callable:
		return func():
			if look.frame != Engine.get_process_frames(): # one ray for all the lines of a refresh
				look.frame = Engine.get_process_frames()
				var at := names.looked_at()
				look.place = {} if at.is_empty() else names.place_now(at[0], at[1])
			var said: String = "" if look.place.is_empty() else text.call(look.place)
			return said if said != "" else "-"
	ui.section(box, "In the centre of the view")
	for line in [["Place", "place"], ["Street", "street"], ["House number", "house_number"], ["Postcode", "postcode"], ["Neighbourhood", "neighbourhood"], ["District", "district"],
			["Town", "town"], ["Region", "region"]]:
		ui.info(box, line[0], say.call(func(p): return p[line[1]]))
	ui.section(box, "Over the picture")
	ui.properties(box, names, ["show_labels", "label_scale"])
	ui.info(box, "Source", func(): return names.directory.attribution if not names.directory.is_empty() else "the tileset has no names")

## Wildfires: lit where the free-fly camera looks.
func _wildfires_page(wildfires: Wildfires) -> void:
	var box := panel.begin_page("Wildfires")
	ui.section(box, "In the centre of the view")
	ui.buttons(box, [["Light a fire", func(): wildfires.ignite_in_view()], ["Burning for 20 min", func(): wildfires.ignite_in_view(1200.0)],
			["Burning for 2 h", func(): wildfires.ignite_in_view(7200.0)]])
	ui.section(box, "All")
	ui.info(box, "Fires", func():
		if wildfires.fires.is_empty():
			return "none"
		return "\n".join(wildfires.fires.map(func(f: Wildfire) -> String:
			return "%d: %s, %.0f ha burnt" % [f.id, ["burning", "out", "burnt earlier"][wildfires.state_of(f)], f.burnt_area() / 1e4])))
	ui.buttons(box, [["Put out", func(): wildfires.fires.map(func(f: Wildfire): wildfires.put_out(f.id))], ["Take away", func(): wildfires.clear()]])
	ui.properties(box, wildfires, ["scorching", "enabled"])


## Effects: the entity effects' settings, test explosions in front of the camera, and the effects demo (a scripted
## battle published by Iris itself, no host needed).
func _effects_page(entities: BaseEntityManager) -> void:
	var box := panel.begin_page("Effects")
	var manager := entities as BaseEntityManager
	ui.section(box, "On entities: afterburner, contrails, missile smoke, dust, smoke columns, fire")
	ui.properties(box, entities, ["effects_enabled", "trail_mode", "contrail_altitude", "munition_motor",
			"effects_scale"])
	ui.section(box, "Aircraft lights: navigation, anti-collision, formation, landing")
	ui.properties(box, entities, ["lights_enabled", "light_brightness"])
	ui.section(box, "Vapour over wings and behind their tips in hard turns, the cone at the speed of sound, and shock waves (humidity: page Atmosphere)")
	ui.properties(box, entities, ["vapour", "shock_waves"])
	ui.section(box, "Rotors and propellers: whether they turn in flight without powerPlantOn, and the dust, snow and spray they raise")
	ui.properties(box, entities, ["rotors_turn_in_flight", "rotor_wash"])
	ui.section(box, "Ships: who decides their height, and their roll and pitch; how much they feel the waves; the waves and trail they make")
	ui.properties(box, entities, ["ship_height", "ship_rotation", "ship_buoyancy", "ship_wake", "deck_carry"])
	ui.section(box, "Detonations (MunitionDetonation events)")
	ui.properties(box, entities, ["detonations_enabled", "detonation_scale"])
	var ahead := func(kind: int, size: float, distance: float) -> void:
		var cam := panel.get_viewport().get_camera_3d()
		if manager == null or cam == null or manager.georeference == null:
			return
		var p := cam.global_position - cam.global_basis.z * distance
		var ecef := IrisFx.engine_to_ecef(manager.georeference, p)
		if kind != DetonationEffect.Kind.AIR:
			# On the ground under that point, when terrain is loaded there
			var service := IrisNodes.hat_hot(panel.get_tree())
			var lla := CesiumGeoreference.ecef_to_lla(ecef[0], ecef[1], ecef[2])
			if service != null:
				var r: HatHotResult = service.query_geodetic(lla[0], lla[1], lla[2] + 3000.0)
				if r.valid and r.hot != null:
					ecef = CesiumGeoreference.lla_to_ecef(lla[0], lla[1], float(r.hot))
					if r.material != null and int(r.material) == HatHotService.MaterialCode.water:
						kind = DetonationEffect.Kind.WATER
		manager.spawn_detonation(ecef, size * manager.detonation_scale, kind)
	ui.buttons(box, [
		["Air burst", func(): ahead.call(DetonationEffect.Kind.AIR, 6.0, 400.0)],
		["Missile hit", func(): ahead.call(DetonationEffect.Kind.GROUND, 6.0, 600.0)],
		["Bomb", func(): ahead.call(DetonationEffect.Kind.GROUND, 18.0, 900.0)],
		["Cannon", func(): ahead.call(DetonationEffect.Kind.GROUND, 1.5, 250.0)],
	])
	ui.section(box, "Demo: a scripted battle in front of the camera (Iris publishes it, no host needed)")
	var demo := panel.get_node_or_null(^"EffectsDemo") as IrisEffectsDemo
	if demo == null:
		demo = IrisEffectsDemo.new()
		demo.name = "EffectsDemo"
		panel.add_child(demo)
	ui.info(box, "Status", func(): return demo.describe())
	ui.buttons(box, [
		["Start", func():
			if manager != null:
				demo.start(manager, panel.get_viewport().get_camera_3d())],
		["Stop", func(): demo.stop()],
	])
	ui.section(box, "People: what each attribute of rpr.Human does, 14 m in front of the camera")
	var people := panel.get_node_or_null(^"PeopleDemo") as IrisPeopleDemo
	if people == null:
		people = IrisPeopleDemo.new()
		people.name = "PeopleDemo"
		panel.add_child(people)
	ui.info(box, "Status", func(): return people.describe())
	ui.buttons(box, [
		["Start", func():
			if manager != null:
				people.start(manager, panel.get_viewport().get_camera_3d(), 14.0)],
		["Stop", func(): people.stop()],
	])
	ui.properties(box, entities, ["people_follow_ground"])
