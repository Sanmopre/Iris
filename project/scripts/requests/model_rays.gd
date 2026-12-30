class_name ModelRays
## Rays against the models of entities as they are shown: their triangles, in the pose of their moving parts. For line of
## sight (LineOfSightService) and collision detection (CollisionService).
##
## A model that bends (people) is cut into the pieces its bones carry, once per mesh; each piece then moves with its bone. At
## joints, where a triangle hangs on two bones, it goes with the one that holds it most.
##
## Of a model with coarser versions for the distance (visibility ranges) the finest counts. The discs that stand for turning
## rotors do not.

const _PIECES := &"ray_pieces"


## A piece of a mesh that follows one bone.
class Piece:
	var bone_name := ""
	var bone := -1 # when it has no name
	var triangles: TriangleMesh # in the bone's frame
	var surfaces: PackedInt32Array # of each triangle
	var box: AABB


## The first surface between two points of an entity's frame (the entity node's): {} or position, normal (that frame), surface
## material (an ig_interface.Material), color and opacity. `materials`: only these count, if there are any. Surfaces less
## opaque than `minimum_opacity` do not count.
static func hit(entity: SenEntity, a: Vector3, b: Vector3, materials: Array = [], minimum_opacity := 0.0) -> Dictionary:
	var best := {}
	if not is_instance_valid(entity.visual):
		return best
	var meshes := entity.visual.find_children("*", "MeshInstance3D", true, false)
	if entity.visual is MeshInstance3D:
		meshes.append(entity.visual)
	for node: MeshInstance3D in meshes:
		if node.mesh == null or not node.is_visible_in_tree() or node.has_meta(&"iris_rotor_disc") or node.visibility_range_begin > 0.0:
			continue
		var skeleton := node.get_node_or_null(node.skeleton) as Skeleton3D if node.skin != null else null
		if skeleton != null:
			var placed := _placed(skeleton, entity)
			for piece: Piece in _pieces(node):
				var bone := skeleton.find_bone(piece.bone_name) if not piece.bone_name.is_empty() else piece.bone
				if bone >= 0:
					_nearest(node, piece.triangles, piece.box, piece.surfaces, placed * skeleton.get_bone_global_pose(bone), a, b,
						materials, minimum_opacity, best)
			continue
		var placed := _placed(node, entity)
		var box := node.get_aabb()
		if _passes(box, placed, a, b):
			var triangles := node.mesh.generate_triangle_mesh() # (kept by the mesh)
			if triangles != null:
				_nearest(node, triangles, box, PackedInt32Array(), placed, a, b, materials, minimum_opacity, best)
	return best


## Where a node is in the entity's frame.
static func _placed(node: Node3D, entity: Node3D) -> Transform3D:
	var out := Transform3D.IDENTITY
	var up: Node = node
	while up != null and up != entity:
		if up is Node3D:
			out = (up as Node3D).transform * out
		up = up.get_parent()
	return out


static func _passes(box: AABB, placed: Transform3D, a: Vector3, b: Vector3) -> bool:
	if is_zero_approx(placed.basis.determinant()):
		return false
	var inverse := placed.affine_inverse()
	var from := inverse * a
	var to := inverse * b
	box = box.grow(0.001) # (flat ones)
	return box.has_point(from) or box.has_point(to) or box.intersects_segment(from, to) != null


## `best` becomes the first triangle that counts, if it is nearer to `a`.
static func _nearest(node: MeshInstance3D, triangles: TriangleMesh, box: AABB, surfaces: PackedInt32Array, placed: Transform3D,
		a: Vector3, b: Vector3, materials: Array, minimum_opacity: float, best: Dictionary) -> void:
	if not _passes(box, placed, a, b):
		return
	var inverse := placed.affine_inverse()
	var to := inverse * b
	var forward := (b - a).normalized()
	var start := a
	for passed in 64:
		var found := triangles.intersect_segment(inverse * start, to)
		if found.is_empty():
			return
		var position: Vector3 = placed * (found.position as Vector3)
		if not best.is_empty() and position.distance_squared_to(a) >= (best.position as Vector3).distance_squared_to(a):
			return
		var face := int(found.face_index)
		var surface := surfaces[face] if face >= 0 and face < surfaces.size() else HatHotService._surface_of_face(node, face)
		var drawn := node.get_active_material(surface) if surface >= 0 else null
		var said: Variant = SurfaceMaterials.code_of(SurfaceMaterials.id_of({}, drawn))
		var material: int = said if said != null else SenBasicTypes.Material_.unknown
		var color := SurfaceMaterials.color_of(drawn)
		var opacity := SurfaceMaterials.opacity_of(drawn) * (1.0 - node.transparency)
		if (materials.is_empty() or material in materials) and opacity >= minimum_opacity:
			best.merge({"position": position, "normal": (inverse.basis.transposed() * (found.normal as Vector3)).normalized(),
				"material": material, "color": color, "opacity": opacity}, true)
			return
		start = position + forward * 0.002
		if (b - start).dot(forward) <= 0.0:
			return


## The pieces of a mesh that bends. Kept with the mesh, for the skin it was cut with.
static func _pieces(node: MeshInstance3D) -> Array:
	var kept: Array = node.mesh.get_meta(_PIECES, [])
	if not kept.is_empty() and kept[0] == node.skin:
		return kept[1]
	var skin := node.skin
	var faces := {} # number in the skin -> PackedVector3Array
	var of := {} # -> PackedInt32Array
	for surface in node.mesh.get_surface_count():
		if node.mesh is ArrayMesh and (node.mesh as ArrayMesh).surface_get_primitive_type(surface) != Mesh.PRIMITIVE_TRIANGLES:
			continue
		var arrays := node.mesh.surface_get_arrays(surface)
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		if points.is_empty() or arrays[Mesh.ARRAY_BONES] == null or arrays[Mesh.ARRAY_WEIGHTS] == null:
			continue
		var bones := PackedInt32Array(arrays[Mesh.ARRAY_BONES])
		var weights := PackedFloat32Array(arrays[Mesh.ARRAY_WEIGHTS])
		var each := bones.size() / points.size()
		var held := PackedInt32Array() # the bone that holds a point most
		var by := PackedFloat32Array()
		held.resize(points.size())
		by.resize(points.size())
		for i in points.size():
			for k in range(i * each, (i + 1) * each):
				if weights[k] > by[i]:
					by[i] = weights[k]
					held[i] = bones[k]
		var order: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array(range(points.size()))
		for t in range(0, order.size() - 2, 3):
			var p := order[t]
			var q := order[t + 1]
			var r := order[t + 2]
			var bind := held[p]
			if held[q] == held[r] or by[q] > by[p]:
				bind = held[q]
			if bind >= skin.get_bind_count():
				continue
			if not faces.has(bind):
				faces[bind] = PackedVector3Array()
				of[bind] = PackedInt32Array()
			var pose := skin.get_bind_pose(bind)
			faces[bind].append_array(PackedVector3Array([pose * points[p], pose * points[q], pose * points[r]]))
			of[bind].append(surface)
	var out := []
	for bind: int in faces:
		var piece := Piece.new()
		piece.bone_name = skin.get_bind_name(bind)
		piece.bone = skin.get_bind_bone(bind)
		piece.triangles = TriangleMesh.new()
		if not piece.triangles.create_from_faces(faces[bind]):
			continue
		piece.surfaces = of[bind]
		piece.box = AABB(faces[bind][0], Vector3.ZERO)
		for p: Vector3 in faces[bind]:
			piece.box = piece.box.expand(p)
		out.append(piece)
	node.mesh.set_meta(_PIECES, [skin, out])
	return out
