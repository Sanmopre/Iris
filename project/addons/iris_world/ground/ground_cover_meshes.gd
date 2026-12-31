extends RefCounted
## The meshes of GroundCover that are drawn by code: tufts of grass, flowers, thistles, leaves. Made once, always the same.


## Collects blades, stalks and petals.
class Builder:
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedFloat32Array() # CUSTOM1: COLOR is what an instance brings
	var uvs := PackedVector2Array()
	var middles := PackedFloat32Array()
	var indices := PackedInt32Array()

	func add(p: Vector3, n: Vector3, c: Color, uv: Vector2, middle: Vector2) -> int:
		points.append(p)
		normals.append(n)
		colors.append_array([c.r, c.g, c.b])
		uvs.append(uv)
		middles.append(middle.x)
		middles.append(middle.y)
		return points.size() - 1

	## A ribbon along `line`, `widths` wide, that ends in a point where the width is 0. CUSTOM0: its middle line.
	func ribbon(line: PackedVector3Array, widths: Array, side: Vector3, color: Color) -> void:
		var before := -1
		var pointed := false
		for i in line.size():
			var along := (line[mini(i + 1, line.size() - 1)] - line[maxi(i - 1, 0)]).normalized()
			var n := side.cross(along).normalized()
			var v := float(i) / (line.size() - 1)
			var middle := Vector2(line[i].x, line[i].z)
			var now: int
			if widths[i] > 0.0:
				now = add(line[i] - side * widths[i] * 0.5, n, color, Vector2(0, v), middle)
				add(line[i] + side * widths[i] * 0.5, n, color, Vector2(1, v), middle)
			else:
				now = add(line[i], n, color, Vector2(0.5, v), middle)
				pointed = true
			if before >= 0:
				indices.append_array([before, before + 1, now] if pointed else [before, before + 1, now, before + 1, now + 1, now])
			before = now

	func done() -> ArrayMesh:
		var a := []
		a.resize(Mesh.ARRAY_MAX)
		a[Mesh.ARRAY_VERTEX] = points
		a[Mesh.ARRAY_NORMAL] = normals
		a[Mesh.ARRAY_CUSTOM1] = colors
		a[Mesh.ARRAY_TEX_UV] = uvs
		a[Mesh.ARRAY_CUSTOM0] = middles
		a[Mesh.ARRAY_INDEX] = indices
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a, [], {},
				Mesh.ARRAY_CUSTOM_RG_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT | Mesh.ARRAY_CUSTOM_RGB_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT)
		return mesh


## A tuft of grass 1 m tall (the shader makes it smaller): `blades` of `steps` parts.
static func tuft(blades: int, steps: int, spread: float, width: float, bend: float, seed := 1) -> ArrayMesh:
	var r := RandomNumberGenerator.new()
	r.seed = seed
	var b := Builder.new()
	for i in blades:
		var a := (i + r.randf() * 0.8) / blades * TAU
		var way := Vector3(cos(a), 0, sin(a))
		var foot := way.rotated(Vector3.UP, r.randf_range(-1, 1)) * spread * sqrt(r.randf())
		var high := r.randf_range(0.5, 1.0) if i > 0 else 1.0
		var lean := bend * r.randf_range(0.35, 1.2)
		var side := way.cross(Vector3.UP).rotated(Vector3.UP, r.randf_range(-0.7, 0.7))
		var line := PackedVector3Array()
		var widths := []
		for s in steps + 1:
			var t := float(s) / steps
			line.append(foot + way * lean * t * t * high + Vector3.UP * high * (t - 0.18 * lean * t * t))
			widths.append(width * (1.0 - pow(t, 2.2)) if s < steps else 0.0)
		b.ribbon(line, widths, side, Color(r.randf(), r.randf(), r.randf()))
	return b.done()


const STALK := Color(0.10, 0.17, 0.04)

## Stalks with a flower at the end. kind: 0 poppy, 1 daisy, 2 crown daisy, 3 spike (viper's bugloss, lavender).
static func flower(kind: int, stalks: int, seed := 1) -> ArrayMesh:
	var r := RandomNumberGenerator.new()
	r.seed = seed + kind * 17
	var b := Builder.new()
	var high: float = [0.42, 0.16, 0.45, 0.55][kind]
	for i in stalks:
		var a := r.randf() * TAU
		var way := Vector3(cos(a), 0, sin(a))
		var top := way * high * r.randf_range(0.08, 0.4) + Vector3.UP * high * r.randf_range(0.7, 1.0)
		var foot := way * 0.03
		var half := (foot + top) * 0.5 - way * 0.02
		var side := way.cross(Vector3.UP)
		b.ribbon(PackedVector3Array([foot, half, top]), [0.004, 0.003, 0.002], side, STALK)
		for leaf in 2:
			var la := a + r.randf_range(-2.0, 2.0)
			var lw := Vector3(cos(la), 0.35, sin(la)).normalized()
			b.ribbon(PackedVector3Array([half * 0.5, half * 0.5 + lw * high * 0.14, half * 0.5 + lw * high * 0.26 - Vector3.UP * 0.01]),
					[0.004, high * 0.045, 0.0], lw.cross(Vector3.UP).normalized(), STALK * 1.4)
		if kind == 3:
			for k in 14:
				var t := k / 13.0
				var at := top.lerp(half, t * 0.62)
				var pa := k * 2.4
				var out := Vector3(cos(pa), 0.45, sin(pa)).normalized()
				var long := 0.012 + 0.016 * t
				b.ribbon(PackedVector3Array([at, at + out * long, at + out * long * 1.7]), [0.006, 0.014, 0.0], out.cross(Vector3.UP).normalized(),
						Color(0.16, 0.10, 0.52).lerp(Color(0.36, 0.13, 0.46), r.randf()))
			continue
		var petals: int = [5, 8, 11][kind]
		var radius: float = [0.040, 0.011, 0.024][kind]
		var color: Color = [Color(0.72, 0.030, 0.012), Color(0.82, 0.82, 0.80), Color(0.84, 0.56, 0.02)][kind]
		var tilt := (Vector3.UP + way * r.randf_range(0.1, 0.7)).normalized()
		var x := tilt.cross(Vector3(0.3, 0.1, 0.9)).normalized()
		var z := x.cross(tilt)
		for k in petals:
			var pa := TAU * (k + 0.3 * r.randf()) / petals
			var out := x * cos(pa) + z * sin(pa)
			var rise: float = [0.55, 0.15, 0.2][kind]
			var line := PackedVector3Array([top + out * radius * 0.12, top + (out + tilt * rise).normalized() * radius * 0.65, top + (out + tilt * rise * 0.7).normalized() * radius])
			var widths := [radius * 0.25, radius * [1.15, 0.5, 0.5][kind], radius * [0.7, 0.25, 0.25][kind]]
			if kind > 0: # too small to see their shape
				line.remove_at(1)
				widths = [radius * 0.2, radius * 0.55]
			b.ribbon(line, widths, tilt.cross(out).normalized(), color * r.randf_range(0.82, 1.05))
		var eye: Color = [Color(0.02, 0.02, 0.02), Color(0.80, 0.52, 0.03), Color(0.74, 0.42, 0.02)][kind]
		for k in 2:
			var q := (x if k == 0 else z) * radius * 0.28
			b.ribbon(PackedVector3Array([top + tilt * radius * 0.2 - q, top + tilt * radius * 0.34, top + tilt * radius * 0.2 + q]), [radius * 0.3, radius * 0.6, radius * 0.3],
					(z if k == 0 else x), eye)
	return b.done()


## A thistle 1 m tall: spiny leaves, branches, round heads. the shader dries it in summer.
static func thistle(seed := 1) -> ArrayMesh:
	var r := RandomNumberGenerator.new()
	r.seed = seed
	var b := Builder.new()
	var green := Color(0.17, 0.22, 0.12)
	var tips: Array[Vector3] = []
	var stem := func(from: Vector3, to: Vector3, wide: float):
		var way := (to - from).normalized()
		var side := way.cross(Vector3(0.31, 0.2, 0.93)).normalized()
		for turn in 2:
			b.ribbon(PackedVector3Array([from, from.lerp(to, 0.5), to]), [wide, wide * 0.8, wide * 0.6], side.rotated(way, turn * PI / 2), green)
		var n := int(from.distance_to(to) / 0.055)
		for k in n:
			var t := (k + 0.5) / n
			var a := k * 2.4 + r.randf()
			var out := (side.rotated(way, a) + way * 0.55).normalized()
			var long := lerpf(0.20, 0.06, clampf(from.lerp(to, t).y, 0, 1)) * r.randf_range(0.7, 1.1)
			var at := from.lerp(to, t)
			var across := out.cross(way).normalized()
			var line := PackedVector3Array()
			var widths := []
			for s in 6: # teeth
				var u := s / 5.0
				line.append(at + out * long * u + Vector3.DOWN * long * 0.35 * u * u)
				widths.append(0.0 if s == 5 else long * (0.10 if s % 2 == 0 else 0.42) * (1.1 - u * 0.8))
			b.ribbon(line, widths, across, green * r.randf_range(0.85, 1.25))
	var top := Vector3(0.03, 0.72, 0.02)
	stem.call(Vector3.ZERO, top, 0.018)
	tips.append(top + Vector3(0.02, 0.24, 0.0))
	stem.call(top, tips[0], 0.011)
	for i in 5:
		var a := i * 2.4 + r.randf() * 0.5
		var from := top * r.randf_range(0.45, 0.95)
		var to := from + Vector3(cos(a) * 0.2, r.randf_range(0.18, 0.32), sin(a) * 0.2)
		stem.call(from, to, 0.010)
		tips.append(to)
	for tip in tips:
		var big := r.randf_range(0.022, 0.030)
		for k in 18: # the spiny ball
			var u := (k + 0.5) / 18.0
			var a := k * 2.39996
			var y := 1.0 - 1.7 * u
			var out := Vector3(sqrt(maxf(1.0 - y * y, 0.0)) * cos(a), y, sqrt(maxf(1.0 - y * y, 0.0)) * sin(a))
			var across := out.cross(Vector3(0.2, 0.9, 0.37)).normalized()
			b.ribbon(PackedVector3Array([tip + out * big * 0.35, tip + out * big, tip + out * big * 1.75]), [big * 0.8, big * 0.62, 0.0], across, Color(0.20, 0.24, 0.13))
		for k in 12: # the purple brush
			var a := k * 2.4
			var out := Vector3(cos(a) * 0.45, 1.0, sin(a) * 0.45).normalized()
			b.ribbon(PackedVector3Array([tip + Vector3.UP * big * 0.7, tip + Vector3.UP * big * 0.7 + out * big * 1.7]), [big * 0.2, big * 0.45], out.cross(Vector3(0.4, 0.1, 0.9)).normalized(),
					Color(0.44, 0.09, 0.42))
	return b.done()


## Fallen leaves: a handful on 40 cm.
static func litter(leaves: int, seed := 1) -> ArrayMesh:
	var r := RandomNumberGenerator.new()
	r.seed = seed
	var b := Builder.new()
	for i in leaves:
		var a := r.randf() * TAU
		var at := Vector3(r.randf_range(-0.2, 0.2), r.randf_range(0.004, 0.012), r.randf_range(-0.2, 0.2))
		var along := Vector3(cos(a), r.randf_range(-0.12, 0.30), sin(a)).normalized() * r.randf_range(0.028, 0.045)
		var side := along.cross(Vector3.UP).normalized().rotated(along.normalized(), r.randf_range(-0.5, 0.5))
		var wide := along.length() * 0.62
		b.ribbon(PackedVector3Array([at - along, at - Vector3.UP * 0.003, at + along]), [wide * 2.0, wide * 2.0, wide * 2.0], side, Color(r.randf(), r.randf(), r.randf()))
	return b.done()


## Crossed cards with cell `cell` of cards.webp (4 x 2), `wide` m.
static func cards(cell: int, wide: float, count := 3) -> ArrayMesh:
	var b := Builder.new()
	var u := Vector2(cell % 4, cell / 4)
	for i in count:
		var a := PI * i / count + 0.3
		var side := Vector3(cos(a), 0, sin(a)) * wide * 0.5
		var n := side.cross(Vector3.UP).normalized()
		var first := b.points.size()
		for c in [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]:
			b.add(side * (c.x * 2.0 - 1.0) + Vector3.UP * wide * c.y, (n * 0.4 + Vector3.UP).normalized(), Color.WHITE,
					(u + Vector2(lerpf(0.004, 0.996, c.x), lerpf(0.996, 0.004, c.y))) / Vector2(4, 2), Vector2.ZERO)
		b.indices.append_array([first, first + 1, first + 2, first, first + 2, first + 3])
	return b.done()
