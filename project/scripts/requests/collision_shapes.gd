class_name CollisionShapes
## Whether two volumes of collision requests touch: spheres and boxes, each in a frame of its own (metres).

## A volume: `radius` of a sphere (then `half` is zero) or `half` the sizes of a box along its own axes.
class Shape:
	var radius := 0.0
	var half := Vector3.ZERO
	## The volume from its owner's reference point (axes: x right, y up, z back).
	var local := Transform3D.IDENTITY

	func is_box() -> bool:
		return half != Vector3.ZERO

	## Radius of the sphere around it.
	func reach() -> float:
		return half.length() if is_box() else radius

	## Its smallest half size: movement in shorter steps does not jump over it.
	func thinnest() -> float:
		return minf(half.x, minf(half.y, half.z)) if is_box() else radius


## Whether `a`, placed by `a_in_b` in the frame of `b`, touches `b`, which stands in the middle of that frame.
static func touch(a: Shape, b: Shape, a_in_b: Transform3D) -> bool:
	if a_in_b.origin.length() > a.reach() + b.reach():
		return false
	if not a.is_box() and not b.is_box():
		return true
	if not a.is_box():
		return _sphere_box(a_in_b.origin, a.radius, b.half)
	if not b.is_box():
		return _sphere_box(a_in_b.affine_inverse().origin, b.radius, a.half)
	return _box_box(a.half, b.half, a_in_b)


static func _sphere_box(centre: Vector3, radius: float, half: Vector3) -> bool:
	return centre.distance_squared_to(centre.clamp(-half, half)) <= radius * radius


## Separating axes: the faces of both boxes and the products of their edges.
static func _box_box(a: Vector3, b: Vector3, a_in_b: Transform3D) -> bool:
	var axes := [a_in_b.basis.x, a_in_b.basis.y, a_in_b.basis.z]
	var t := a_in_b.origin
	for i in 3:
		if absf(t[i]) > b[i] + absf(axes[0][i]) * a.x + absf(axes[1][i]) * a.y + absf(axes[2][i]) * a.z:
			return false
		var axis: Vector3 = axes[i]
		if absf(t.dot(axis)) > a[i] + absf(axis.x) * b.x + absf(axis.y) * b.y + absf(axis.z) * b.z:
			return false
	for i in 3:
		for j in 3:
			var unit := Vector3.ZERO
			unit[j] = 1.0
			var axis: Vector3 = (axes[i] as Vector3).cross(unit)
			if axis.length_squared() < 1e-8:
				continue # parallel edges: the faces have decided
			var reach_a := absf(axis.dot(axes[0])) * a.x + absf(axis.dot(axes[1])) * a.y + absf(axis.dot(axes[2])) * a.z
			var reach_b := absf(axis.x) * b.x + absf(axis.y) * b.y + absf(axis.z) * b.z
			if absf(t.dot(axis)) > reach_a + reach_b:
				return false
	return true
