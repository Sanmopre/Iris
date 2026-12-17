extends SceneTree
## Lists what the loaded tiles say they are made of (meta "surface_material" and "landcover_class_texture" that
## cesium_godot keeps from the glTF material extras), over the configured tileset at the main scene's start view:
##   godot --path project -s res://tests/probe_tile_materials.gd -- [seconds]


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var args := OS.get_cmdline_user_args()
	var seconds := float(args[0]) if args.size() > 0 else 40.0
	var main: Node = load("res://main.tscn").instantiate()
	main.get_node("DebugPanel").start_visible = false
	root.add_child(main)
	var ts: Cesium3DTileset = main.get_node("CesiumGeoreference/LocalTileset")
	var start := Time.get_ticks_msec()
	var quiet := 0
	while quiet <= 60 and Time.get_ticks_msec() - start < seconds * 1000.0:
		await process_frame
		var st: Dictionary = ts.get_frame_stats()
		quiet = quiet + 1 if int(st.get("load_queue", 0)) == 0 and int(st.get("tiles_created", 0)) == 0 else 0
	var counts := {}
	var class_maps := 0
	var tiles := 0
	var batches := 0
	var class_hist := {}
	for tile in ts.get_children():
		if not tile is MeshInstance3D or tile.mesh == null:
			continue
		tiles += 1
		var instances: Array = [tile]
		for b in tile.get_instanced_batches():
			instances.append(b)
			batches += 1
		for inst in instances:
			var mesh: Mesh = inst.mesh if inst is MeshInstance3D else (inst.multimesh.mesh if inst.multimesh else null)
			if mesh == null:
				continue
			for s in mesh.get_surface_count():
				var m: Material = inst.get_surface_override_material(s) if inst is MeshInstance3D else null
				if m == null:
					m = mesh.surface_get_material(s)
				var id := "<none: %s>" % (m.get_class() if m else "null")
				if m is ShaderMaterial and m.shader != null:
					id = "<shader %s>" % (m.shader.resource_path.get_file() if m.shader.resource_path != "" else str(m.shader.get_instance_id()))
				if m != null and m.has_meta(&"surface_material"):
					id = str(m.get_meta(&"surface_material"))
				counts[id] = int(counts.get(id, 0)) + 1
				if m != null and m.has_meta(&"landcover_class_texture"):
					class_maps += 1
					if class_maps <= 3:
						var img: Image = (m.get_meta(&"landcover_class_texture") as Texture2D).get_image()
						for y in range(0, img.get_height(), 8):
							for x in range(0, img.get_width(), 8):
								var c := roundi(img.get_pixel(x, y).r * 255.0)
								class_hist[c] = int(class_hist.get(c, 0)) + 1
	var mm := 0
	var mm_parents := {}
	var mm_materials := {}
	for n in ts.find_children("*", "MultiMeshInstance3D", true, false):
		mm += 1
		var parent_kind := "%s/%s" % [n.get_parent().get_class(), n.get_parent().name.left(12)]
		mm_parents[parent_kind] = int(mm_parents.get(parent_kind, 0)) + 1
		var mesh: Mesh = n.multimesh.mesh if n.multimesh else null
		if mesh != null:
			for s in mesh.get_surface_count():
				var m: Material = n.material_override if n.material_override else mesh.surface_get_material(s)
				var id := "<%s>" % (m.get_class() if m else "null")
				if m != null and m.has_meta(&"surface_material"):
					id = str(m.get_meta(&"surface_material"))
				if m is BaseMaterial3D:
					id += " scissor" if m.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR else ""
					id += " tex" if m.albedo_texture != null else ""
				mm_materials[id] = int(mm_materials.get(id, 0)) + 1
		if mm == 1:
			print("first multimesh: ", n.get_path(), " instances ", n.multimesh.instance_count if n.multimesh else 0)
	print("MultiMeshInstance3D under the tileset: %d" % mm)
	print("  parents: ", mm_parents)
	print("  surface materials: ", mm_materials)
	print("tiles %d, instanced batches %d, surfaces with a class map %d" % [tiles, batches, class_maps])
	print("surfaces by surface_material: ", counts)
	print("class ids sampled in the first class maps: ", class_hist)
	quit(0)
