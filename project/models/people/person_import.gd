@tool
extends EditorScenePostImport
## The materials of Iris' people and what they hold when Godot imports them: skin lets light through, hair has soft edges, and
## the infrared camera learns what each is made of.

const MADE_OF := {"head": "skin", "gun_metal": "steel", "gun_polymer": "plastic", "lens": "glass"}


func _post_import(scene: Node) -> Object:
	for node in scene.find_children("*", "MeshInstance3D", true, false):
		var mesh: Mesh = node.mesh
		for i in mesh.get_surface_count():
			var material := mesh.surface_get_material(i) as StandardMaterial3D
			if material == null:
				continue
			material.set_meta(&"surface_material", MADE_OF.get(str(material.resource_name), "clothing"))
			match material.resource_name:
				"head":
					material.subsurf_scatter_enabled = true
					material.subsurf_scatter_skin_mode = true
					material.subsurf_scatter_strength = 0.12
				"opacity":
					material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
					material.alpha_scissor_threshold = 0.35
					material.alpha_antialiasing_mode = BaseMaterial3D.ALPHA_ANTIALIASING_ALPHA_TO_COVERAGE
					material.alpha_antialiasing_edge = 0.2
	return scene
