class_name RotorBlades
extends RefCounted
## Gets the rotors of a model ready when it is loaded (IrisModelRegistry, on its worker thread): measures each one and cuts its
## blades from its hub, so that RotorDriver can blur the blades of any model, however it was built.
##
## - What turns with a rotor's nodes or bones is found, and its radius measured from the axis.
## - Its triangles outside the hub go to meshes of their own (meta BLADES: the rotor's number), beside the hub's: the same
##   materials, skin and skeleton.
## - The blades are drawn from above into a picture in polar coordinates (`profile`), summed up along the turn: how much of a
##   circle at a radius is covered between two angles, and in which colour, is then the difference of two of its pixels, which
##   is all that rotor_disc.gdshader needs for blades blurred over any angle.

const BLADES := &"iris_rotor_blades"
const RINGS := 24
const STEPS := 512

## One rotor, measured. All lengths in the model's units and axes, at rest.
class Measured:
	extends Resource
	@export var pivot := Vector3.ZERO
	@export var axis := Vector3.UP
	@export var radius := 0.0
	## Angle that one blade covers at three quarters of the radius (rad).
	@export var blade_angle := 0.1
	## Height of the blades along the axis, over the pivot, for each ring.
	@export var heights := PackedFloat32Array()
	## Null: nothing to blur.
	@export var profile: ImageTexture


## Measures the rotors of `definition` in `scene` and cuts their blades. Returns a Measured for each, null where there is
## nothing that turns.
static func prepare(scene: Node3D, definition: IrisModelDefinition) -> Array[Measured]:
	var out: Array[Measured] = []
	for i in definition.rotors.size():
		out.append(_prepare(scene, definition.rotors[i], i))
	return out


static func _prepare(scene: Node3D, rotor: IrisModelDefinition.Rotor, number: int) -> Measured:
	var parts := _parts(scene, rotor.targets)
	if parts.is_empty():
		return null
	var measured := Measured.new()
	measured.axis = rotor.axis
	measured.pivot = rotor.pivot if rotor.has_pivot else _origin(scene, rotor.targets)
	var pieces := [] # [part, surface, arrays, points (model axes), indices of its triangles]
	var box := AABB()
	for part in parts:
		var mesh: Mesh = part.node.mesh
		for surface in mesh.get_surface_count():
			if mesh is ArrayMesh and (mesh as ArrayMesh).surface_get_primitive_type(surface) != Mesh.PRIMITIVE_TRIANGLES:
				continue
			var arrays := mesh.surface_get_arrays(surface)
			var points := _points(part, arrays)
			var indices := _triangles(part, arrays, points)
			for i in indices:
				box = AABB(points[i], Vector3.ZERO) if box == AABB() else box.expand(points[i])
			if not indices.is_empty():
				pieces.append([part, surface, arrays, points, indices])
	if pieces.is_empty():
		return null
	if rotor.centred:
		measured.pivot = box.get_center()
	# Axes of the disc: x and z in its plane, so that a turn about the axis goes from x towards -z (as Basis(axis, angle) does)
	var frame := frame_of(measured.axis)
	var farthest := 0.0
	for piece in pieces:
		var points: PackedVector3Array = piece[3]
		for i in points.size():
			points[i] = frame.inverse() * (points[i] - measured.pivot)
		piece[3] = points
		for i in piece[4]:
			farthest = maxf(farthest, points[i].x * points[i].x + points[i].z * points[i].z)
	measured.radius = sqrt(farthest)
	if measured.radius < 1e-4 or not rotor.blur:
		return measured
	var inside := measured.radius * rotor.hub
	var picture := _Picture.new(measured.radius)
	var cuts := {} # node -> {surface: [indices of the blades, of the rest]}
	for piece in pieces:
		var points: PackedVector3Array = piece[3]
		var indices: PackedInt32Array = piece[4]
		var blades := PackedInt32Array()
		var paint := _Paint.new((piece[0].node as MeshInstance3D).get_active_material(piece[1]), piece[2])
		for t in range(0, indices.size(), 3):
			var a := points[indices[t]]
			var b := points[indices[t + 1]]
			var c := points[indices[t + 2]]
			var middle := (a + b + c) / 3.0
			if middle.x * middle.x + middle.z * middle.z < inside * inside:
				continue
			blades.append_array([indices[t], indices[t + 1], indices[t + 2]])
			picture.draw(a, b, c, indices[t], indices[t + 1], indices[t + 2], paint)
		var node: MeshInstance3D = piece[0].node
		if not cuts.has(node):
			cuts[node] = {}
		cuts[node][piece[1]] = blades
	if not picture.any:
		return measured
	for node in cuts:
		_cut(scene, node, cuts[node], number)
	picture.finish(measured)
	return measured


## The axes of a disc about `axis`: y is the axis.
static func frame_of(axis: Vector3) -> Basis:
	var side := Vector3.RIGHT if absf(axis.x) < 0.9 else Vector3.BACK
	var z := side.cross(axis).normalized()
	return Basis(axis.cross(z).normalized(), axis, z)


# ------------------------------------------------------------------------------------------------ what turns

## The meshes that turn with `targets`: [{node, to_model}], for skinned ones also {bones: bind -> turns, binds: bind -> Transform3D}.
static func _parts(scene: Node3D, targets: PackedStringArray) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for target_name in targets:
		var target := ArticulationDriver.resolve(scene, target_name)
		if target.has("skeleton"):
			out.append_array(_skinned(scene, target.skeleton, target.bone))
		elif target.has("node"):
			for node in _meshes_under(target.node):
				if node.skin == null or not (node.get_node_or_null(node.skeleton) is Skeleton3D):
					out.append({"node": node, "to_model": to_scene(node, scene)})
	return out


static func _meshes_under(node: Node) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	if node is MeshInstance3D and node.mesh != null and not node.has_meta(BLADES):
		out.append(node)
	for child in node.get_children():
		out.append_array(_meshes_under(child))
	return out


static func _skinned(scene: Node3D, skeleton: Skeleton3D, bone: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var turning := {}
	for b in skeleton.get_bone_count():
		var up := b
		while up >= 0 and up != bone:
			up = skeleton.get_bone_parent(up)
		if up == bone:
			turning[b] = true
	var to_model := to_scene(skeleton, scene)
	for node in _meshes_under(scene):
		if node.skin != null and node.get_node_or_null(node.skeleton) == skeleton:
			var bones := {}
			var binds: Array[Transform3D] = []
			for i in node.skin.get_bind_count():
				var b := node.skin.get_bind_bone(i)
				if b < 0:
					b = skeleton.find_bone(node.skin.get_bind_name(i))
				binds.append(to_model * _rest(skeleton, b) * node.skin.get_bind_pose(i) if b >= 0 else to_model)
				if turning.has(b):
					bones[i] = true
			if not bones.is_empty():
				out.append({"node": node, "to_model": to_model, "bones": bones, "binds": binds})
	# Meshes hung on the bone
	for attachment in skeleton.find_children("*", "BoneAttachment3D", true, false):
		if turning.has(attachment.bone_idx) or turning.has(skeleton.find_bone(attachment.bone_name)):
			var at := to_model * _rest(skeleton, skeleton.find_bone(attachment.bone_name))
			for node in _meshes_under(attachment):
				out.append({"node": node, "to_model": at * to_scene(node, attachment)})
	return out


static func _rest(skeleton: Skeleton3D, bone: int) -> Transform3D:
	return skeleton.get_bone_global_rest(bone) if bone >= 0 else Transform3D.IDENTITY


static func _origin(scene: Node3D, targets: PackedStringArray) -> Vector3:
	for target_name in targets:
		var target := ArticulationDriver.resolve(scene, target_name)
		if target.has("skeleton"):
			return to_scene(target.skeleton, scene) * _rest(target.skeleton, target.bone).origin
		if target.has("node"):
			return to_scene(target.node, scene).origin
	return Vector3.ZERO


## A node's place in the model (the model's own transform left out).
static func to_scene(node: Node, scene: Node) -> Transform3D:
	var t := Transform3D.IDENTITY
	while node != null and node != scene:
		if node is Node3D:
			t = (node as Node3D).transform * t
		node = node.get_parent()
	return t


## The vertices in the model's axes, at rest.
static func _points(part: Dictionary, arrays: Array) -> PackedVector3Array:
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	if not part.has("bones"):
		return (part.to_model as Transform3D) * points
	var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES] if arrays[Mesh.ARRAY_BONES] != null else PackedInt32Array()
	if bones.is_empty():
		return points
	var each := bones.size() / points.size()
	var out := points.duplicate()
	for i in points.size():
		var first := bones[i * each] # the heaviest one: a rotor is rigid
		if part.bones.has(first):
			out[i] = (part.binds[first] as Transform3D) * points[i]
	return out


## The triangles of the surface that turn.
static func _triangles(part: Dictionary, arrays: Array, points: PackedVector3Array) -> PackedInt32Array:
	var indices := _indices(arrays, points.size())
	if not part.has("bones"):
		return indices
	var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES] if arrays[Mesh.ARRAY_BONES] != null else PackedInt32Array()
	if bones.is_empty():
		return PackedInt32Array()
	var each := bones.size() / points.size()
	var out := PackedInt32Array()
	for t in range(0, indices.size(), 3):
		if part.bones.has(bones[indices[t] * each]):
			out.append_array([indices[t], indices[t + 1], indices[t + 2]])
	return out


static func _indices(arrays: Array, vertices: int) -> PackedInt32Array:
	if arrays[Mesh.ARRAY_INDEX] != null and not (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).is_empty():
		return arrays[Mesh.ARRAY_INDEX]
	return PackedInt32Array(range(vertices))


# ------------------------------------------------------------------------------------------------ cutting

## Moves the triangles of the blades (`blades`: surface -> indices) from the node's mesh to one of their own.
static func _cut(scene: Node3D, node: MeshInstance3D, blades: Dictionary, number: int) -> void:
	var mesh := node.mesh
	if mesh.get_blend_shape_count() > 0 if mesh is ArrayMesh else true:
		return
	var rest := ArrayMesh.new()
	var cut := ArrayMesh.new()
	var rest_materials: Array[Material] = []
	var cut_materials: Array[Material] = []
	for surface in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(surface)
		var own := PackedInt32Array(blades.get(surface, PackedInt32Array()))
		var material := node.get_active_material(surface)
		if own.is_empty():
			_add(rest, rest_materials, mesh, surface, arrays, _indices(arrays, arrays[Mesh.ARRAY_VERTEX].size()), material)
			continue
		var gone := {}
		for t in range(0, own.size(), 3):
			gone[Vector3i(own[t], own[t + 1], own[t + 2])] = true
		var left := PackedInt32Array()
		var all := _indices(arrays, arrays[Mesh.ARRAY_VERTEX].size())
		for t in range(0, all.size(), 3):
			if not gone.has(Vector3i(all[t], all[t + 1], all[t + 2])):
				left.append_array([all[t], all[t + 1], all[t + 2]])
		if not left.is_empty():
			_add(rest, rest_materials, mesh, surface, arrays, left, material)
		_add(cut, cut_materials, mesh, surface, arrays, own, material)
	var twin := MeshInstance3D.new()
	twin.name = "%s_blades" % node.name
	twin.mesh = cut
	twin.set_meta(BLADES, number)
	for i in cut_materials.size():
		twin.set_surface_override_material(i, cut_materials[i])
	if node.skin != null:
		twin.skin = node.skin
		twin.transform = node.transform
		node.get_parent().add_child(twin)
		twin.skeleton = node.skeleton
	else:
		node.add_child(twin)
	twin.owner = scene
	for i in node.get_surface_override_material_count():
		node.set_surface_override_material(i, null)
	node.mesh = rest
	for i in rest_materials.size():
		node.set_surface_override_material(i, rest_materials[i])


## A surface with some of the triangles of another, and only the vertices they need.
static func _add(to: ArrayMesh, materials: Array[Material], from: Mesh, surface: int, arrays: Array, indices: PackedInt32Array,
		material: Material) -> void:
	var renamed := {}
	var kept := PackedInt32Array()
	var out_indices := PackedInt32Array()
	out_indices.resize(indices.size())
	for i in indices.size():
		var v := indices[i]
		if not renamed.has(v):
			renamed[v] = kept.size()
			kept.append(v)
		out_indices[i] = renamed[v]
	var vertices: int = arrays[Mesh.ARRAY_VERTEX].size()
	var out := []
	out.resize(Mesh.ARRAY_MAX)
	for kind in Mesh.ARRAY_MAX:
		if kind == Mesh.ARRAY_INDEX or arrays[kind] == null or arrays[kind].is_empty():
			continue
		var values = arrays[kind]
		var each: int = values.size() / vertices
		var picked = values.duplicate()
		picked.resize(kept.size() * each)
		for i in kept.size():
			for k in each:
				picked[i * each + k] = values[kept[i] * each + k]
		out[kind] = picked
	out[Mesh.ARRAY_INDEX] = out_indices
	var flags := (from as ArrayMesh).surface_get_format(surface) if from is ArrayMesh else 0
	to.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out, [], {}, flags & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS)
	to.surface_set_material(to.get_surface_count() - 1, from.surface_get_material(surface))
	materials.append(material)


# ------------------------------------------------------------------------------------------------ the picture

## The colour of a surface's vertices.
class _Paint:
	var color := Color(0.1, 0.1, 0.1)
	var image: Image
	var uvs := PackedVector2Array()

	func _init(material: Material, arrays: Array) -> void:
		var m := material as BaseMaterial3D
		if m == null:
			return
		color = m.albedo_color
		if m.albedo_texture == null or arrays[Mesh.ARRAY_TEX_UV] == null:
			return
		image = m.albedo_texture.get_image()
		if image == null:
			return
		if image.is_compressed() and image.decompress() != OK:
			image = null
			return
		uvs = arrays[Mesh.ARRAY_TEX_UV]

	## (`u`, `v`, `w`: the weights of three vertices)
	func at(a: int, b: int, c: int, u: float, v: float, w: float) -> Color:
		if image == null:
			return color
		var uv := uvs[a] * u + uvs[b] * v + uvs[c] * w
		return image.get_pixel(int(fposmod(uv.x, 1.0) * image.get_width()) % image.get_width(),
				int(fposmod(uv.y, 1.0) * image.get_height()) % image.get_height()) * color


## The blades seen along the axis: RINGS rings of STEPS cells.
class _Picture:
	var any := false
	var _radius := 1.0
	var _count := PackedInt32Array()
	var _color := PackedVector3Array()
	var _height := PackedFloat64Array()
	var _samples := PackedFloat64Array()

	func _init(radius: float) -> void:
		_radius = radius
		_count.resize(RINGS * STEPS)
		_color.resize(RINGS * STEPS)
		_height.resize(RINGS)
		_samples.resize(RINGS)

	func draw(a: Vector3, b: Vector3, c: Vector3, ia: int, ib: int, ic: int, paint: _Paint) -> void:
		any = true
		# Two sides from the corner opposite the longest one: long thin triangles need few points
		var ab := a.distance_squared_to(b)
		var bc := b.distance_squared_to(c)
		var ca := c.distance_squared_to(a)
		if ab >= bc and ab >= ca:
			_fill(c, a, b, ic, ia, ib, paint)
		elif bc >= ca:
			_fill(a, b, c, ia, ib, ic, paint)
		else:
			_fill(b, c, a, ib, ic, ia, paint)

	func _fill(a: Vector3, b: Vector3, c: Vector3, ia: int, ib: int, ic: int, paint: _Paint) -> void:
		var fine := _radius * 0.006
		var nu := clampi(ceili(a.distance_to(b) / fine), 1, 200)
		var nv := clampi(ceili(a.distance_to(c) / fine), 1, 200)
		var paint_every := maxi(nu * nv / 64, 1) # colours change slowly
		var color := Color.BLACK
		var n := 0
		for i in nu + 1:
			var u := (i + 0.0) / nu
			for k in nv + 1:
				var v := (k + 0.0) / nv
				if u + v > 1.0001:
					break
				var p := a + (b - a) * u + (c - a) * v
				if n % paint_every == 0:
					color = paint.at(ia, ib, ic, 1.0 - u - v, u, v).srgb_to_linear()
				n += 1
				var r := sqrt(p.x * p.x + p.z * p.z) / _radius
				var ring := mini(int(r * RINGS), RINGS - 1)
				var cell := ring * STEPS + int(fposmod(atan2(-p.z, p.x) / TAU, 1.0) * STEPS) % STEPS
				_count[cell] += 1
				_color[cell] += Vector3(color.r, color.g, color.b)
				_height[ring] += p.y
				_samples[ring] += 1.0

	func finish(measured: Measured) -> void:
		measured.heights.resize(RINGS)
		var last := 0.0
		for ring in RINGS:
			if _samples[ring] > 0.0:
				last = _height[ring] / _samples[ring]
				if ring > 0 and _samples[ring - 1] == 0.0:
					for inner in ring: # the hub: as high as where the blades begin
						measured.heights[inner] = last
			measured.heights[ring] = last
		var image := Image.create_empty(STEPS + 1, RINGS, false, Image.FORMAT_RGBAF)
		for ring in RINGS:
			var sum := Color(0, 0, 0, 0)
			image.set_pixel(0, ring, sum)
			for i in STEPS:
				var cell := ring * STEPS + i
				if _count[cell] > 0:
					var c := _color[cell] / _count[cell] / STEPS
					sum += Color(c.x, c.y, c.z, 1.0 / STEPS)
				image.set_pixel(i + 1, ring, sum)
		measured.profile = ImageTexture.create_from_image(image)
		# The longest run of covered cells at three quarters of the radius
		var row := (RINGS * 3 / 4) * STEPS
		var run := 0
		var longest := 0
		for i in STEPS * 2:
			run = run + 1 if _count[row + i % STEPS] > 0 else 0
			longest = maxi(longest, mini(run, STEPS))
		measured.blade_angle = TAU * maxi(longest, 1) / STEPS
