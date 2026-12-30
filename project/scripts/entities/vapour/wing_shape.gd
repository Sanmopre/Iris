class_name WingShape
extends RefCounted
## The wings of an aircraft, read from the triangles of its model: where the vapour of AircraftVapour goes. IrisModelRegistry has it
## measured once, on its loading thread.
##
## A wing is taken for a trapezoid: its edges and the height of its upper side are straight lines over the distance from the
## middle of the aircraft. The lines are fitted so that engines, pylons and tanks, which hide the edges here and there, do not move them.
##
## The result, in the body frame (-Z ahead, +X right, +Y up; metres):
##   half_span  from the middle to the tip          root       where the wing leaves the body
##   front, back, top   Vector2: at the middle, and its change for each metre outwards: z of the edges, y of the upper side
##   nose, tail z of the ends of the aircraft       middle     y of the body's axis
##   left, right        the wing tips
## Empty for a shape without wings.

## Where IrisModelRegistry keeps it on a model.
const META := &"iris_wings"
const STATIONS := 28
## A strip of a wing so many times as long as the next one outwards is not wing: the body, an engine.
const LONGER := 1.7


static func measure(scene: Node, placement: Transform3D) -> Dictionary:
	var corners := PackedVector3Array()
	_collect(scene, placement, corners)
	if corners.size() < 3:
		return {}
	var box := AABB(corners[0], Vector3.ZERO)
	for p in corners:
		box = box.expand(p)
	var middle := box.get_center().x
	var half := box.size.x * 0.5
	if half < 0.5:
		return {}
	# What of every strip along the aircraft is filled: [z from, z to, highest y]
	var strips: Array[Array] = []
	strips.resize(STATIONS)
	for i in STATIONS:
		strips[i] = []
	var step := half / STATIONS
	for t in range(0, corners.size() - 2, 3):
		var a := corners[t]
		var b := corners[t + 1]
		var c := corners[t + 2]
		var from := minf(a.x, minf(b.x, c.x)) - middle
		var to := maxf(a.x, maxf(b.x, c.x)) - middle
		if to < 0.0:
			continue
		for i in range(maxi(ceili(from / step - 0.5), 0), mini(floori(to / step - 0.5), STATIONS - 1) + 1):
			var cut := _cut(a, b, c, middle + (i + 0.5) * step)
			if not cut.is_empty():
				strips[i].append(cut)
	# From the tip inwards, the piece that goes on where the last one was
	var at := PackedFloat64Array()
	var fronts := PackedFloat64Array()
	var backs := PackedFloat64Array()
	var tops := PackedFloat64Array()
	var last := []
	for i in range(STATIONS - 1, -1, -1):
		var best := []
		var most := 0.0
		for piece in _joined(strips[i], box.size.z * 0.004):
			var overlap: float = minf(piece[1], last[1]) - maxf(piece[0], last[0]) if not last.is_empty() else piece[1] - piece[0]
			if overlap > most:
				most = overlap
				best = piece
		if best.is_empty() or best[1] - best[0] < box.size.z * 0.01:
			continue
		if not last.is_empty() and best[1] - best[0] > (last[1] - last[0]) * LONGER:
			continue
		last = best
		at.append((i + 0.5) * step)
		fronts.append(best[0])
		backs.append(best[1])
		tops.append(best[2])
	if at.size() < 5:
		return {}
	var out := shape_of_bounds(box)
	out["half_span"] = half
	out["root"] = at[at.size() - 1] - step * 0.5
	out["front"] = _line(at, fronts)
	out["back"] = _line(at, backs)
	out["top"] = _line(at, tops)
	var places := AircraftLights.find_places(scene, placement)
	out["left"] = places.get("left", out.left)
	out["right"] = places.get("right", out.right)
	return out


## A likely shape for a visual without a model.
static func shape_of_bounds(box: AABB) -> Dictionary:
	var half := box.size.x * 0.5
	var c := box.get_center()
	var length := box.size.z
	return {
		"half_span": half, "root": minf(half * 0.25, length * 0.08),
		"front": Vector2(c.z - length * 0.1, 0.4), "back": Vector2(c.z + length * 0.14, 0.05), "top": Vector2(c.y, 0.0),
		"nose": box.position.z, "tail": box.end.z, "middle": c.y,
		"left": c + Vector3(-half, 0.0, length * 0.12), "right": c + Vector3(half, 0.0, length * 0.12),
	}


## Where a triangle crosses the plane x = `x`.
static func _cut(a: Vector3, b: Vector3, c: Vector3, x: float) -> Array:
	var low := INF
	var high := -INF
	var top := -INF
	for edge in [[a, b], [b, c], [c, a]]:
		var p: Vector3 = edge[0]
		var q: Vector3 = edge[1]
		if (p.x - x) * (q.x - x) > 0.0 or p.x == q.x:
			continue
		var at := p.lerp(q, (x - p.x) / (q.x - p.x))
		low = minf(low, at.z)
		high = maxf(high, at.z)
		top = maxf(top, at.y)
	return [low, high, top] if high >= low else []


static func _joined(pieces: Array, gap: float) -> Array:
	pieces.sort_custom(func(p, q): return p[0] < q[0])
	var out := []
	for p in pieces:
		if not out.is_empty() and p[0] <= out[-1][1] + gap:
			out[-1][1] = maxf(out[-1][1], p[1])
			out[-1][2] = maxf(out[-1][2], p[2])
		else:
			out.append(p.duplicate())
	return out


## The straight line through most of the points: the median of the slopes between any two (Theil and Sen).
static func _line(at: PackedFloat64Array, values: PackedFloat64Array) -> Vector2:
	var slopes := PackedFloat64Array()
	for i in at.size():
		for j in i:
			slopes.append((values[i] - values[j]) / (at[i] - at[j]))
	slopes.sort()
	var slope := slopes[slopes.size() / 2]
	var starts := PackedFloat64Array()
	for i in at.size():
		starts.append(values[i] - slope * at[i])
	starts.sort()
	return Vector2(starts[starts.size() / 2], slope)


## The corners of every triangle, three by three, in the body frame.
static func _collect(node: Node, to_body: Transform3D, corners: PackedVector3Array) -> void:
	var here := to_body * (node as Node3D).transform if node is Node3D else to_body
	if node is MeshInstance3D and node.mesh != null and not node.has_meta(RotorBlades.BLADES):
		for surface in node.mesh.get_surface_count():
			if node.mesh is ArrayMesh and node.mesh.surface_get_primitive_type(surface) != Mesh.PRIMITIVE_TRIANGLES:
				continue
			var arrays: Array = node.mesh.surface_get_arrays(surface)
			var vertices: PackedVector3Array = here * (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array)
			var indices = arrays[Mesh.ARRAY_INDEX]
			if indices is PackedInt32Array and not indices.is_empty():
				for i in indices:
					corners.append(vertices[i])
			else:
				corners.append_array(vertices)
	for child in node.get_children():
		_collect(child, here, corners)
