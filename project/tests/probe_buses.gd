extends SceneTree
## Lists the objects on Sen buses (run a replay first):
##   godot --headless --path project -s res://tests/probe_buses.gd -- [seconds] [bus...]
## Prints class, names and lineage of every object, and the properties of those that are not RPR entities.

func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var args := OS.get_cmdline_user_args()
	var seconds := float(args[0]) if args.size() >= 1 else 15.0
	var buses := args.slice(1) if args.size() > 1 else PackedStringArray(["ig.result", "ig.env"])
	var sen := root.get_node("Sen") as SenClient
	var subs := []
	for bus in buses:
		var sub := sen.open("SELECT * FROM %s" % bus)
		sub.object_added.connect(func(obj: SenObject):
			print("+ [%s] %s  name=%s local=%s" % [bus, obj.get_sen_class(), obj.get_name(), obj.get_local_name()])
			print("    lineage ", obj.get_class_lineage())
			if not obj.is_a("rpr.BaseEntity"):
				for p in obj.get_property_names():
					print("    %s = %s" % [p, obj.get_property(p)]))
		subs.append(sub)
	await create_timer(seconds).timeout
	quit()
