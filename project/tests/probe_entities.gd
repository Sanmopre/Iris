extends SceneTree
## Headless probe of the entities on a Sen bus (run a replay first):
##   godot --headless --path project -s res://tests/probe_entities.gd -- [seconds] [period]
## Every `period` seconds prints each entity with a spatial: class, name, position, speed, and the
## distances between the aircraft.

func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var args := OS.get_cmdline_user_args()
	var seconds := float(args[0]) if args.size() >= 1 else 60.0
	var period := float(args[1]) if args.size() >= 2 else 5.0
	var manager := BaseEntityManager.new()
	manager.verbose = true
	manager.show_labels = false
	root.add_child(manager)
	var start := Time.get_ticks_msec() * 0.001
	var next := start + 1.0
	while Time.get_ticks_msec() * 0.001 - start < seconds:
		await process_frame
		var now := Time.get_ticks_msec() * 0.001
		if now < next:
			continue
		next = now + period
		var t := now
		var aircraft: Array[SenEntity] = []
		print("t=%.0f s" % (now - start))
		for e in manager.get_entities():
			e.advance(t)
			if not e.has_spatial:
				continue
			var lla := e.get_lla()
			var s := e.reckoner.situation(t)
			print("  %-26s %-20s %9.5f %9.5f %7.0f m  %5.0f m/s" % [e.display_name, e.get_sen_class(), lla[0], lla[1], lla[2], s.velocity.length()])
			if e.is_sen_class("rpr.Aircraft"):
				aircraft.append(e)
		for i in aircraft.size():
			for j in range(i + 1, aircraft.size()):
				var a := aircraft[i].ecef
				var b := aircraft[j].ecef
				print("    %s <-> %s: %.0f m" % [aircraft[i].display_name, aircraft[j].display_name,
						Vector3(a[0] - b[0], a[1] - b[1], a[2] - b[2]).length()])
	quit()
