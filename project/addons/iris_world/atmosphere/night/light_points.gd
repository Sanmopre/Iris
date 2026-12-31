extends RefCounted
## The lamps of a town that its tiles carry as points of light (spain_tileset_generator, "Street lighting"): material extras light with
## the group city/street_lamps or city/shops. They are there for the whole town at once, 20 km away too, while the models of the
## lamps are only loaded near the camera. Each has the colour of its street, and how strong it is says how high it hangs.

const Tiles := preload("tile_reader.gd")
const SHADER := preload("../night_light_points.gdshader")
const SHOPS := "city/shops"
## Side of the cells in which lamps are looked up (m).
const CELL := 100.0
## Intensity (light_intensity) of a lamp 8 m high; it grows with the square of the height.
const INTENSITY_8M := 9.0

var count := 0

var _night: NightLights
var _pixels := {}
var _pixels_of := 0
var _batches := {} # [mesh instance id, surface] -> batch: {key, node, mesh, places, height, group, color, cells, material}


func _init(night: NightLights) -> void:
	_night = night


func is_empty() -> bool:
	return _batches.is_empty()


func groups() -> Array:
	return _batches.values().map(func(b: Dictionary) -> String: return b.group)


## The share of its light that a group gives now: the street lamps all night, the shops while they are open.
func open_share(group: String) -> float:
	if not group.begins_with(SHOPS):
		return 1.0
	var kind := group.get_file()
	return _night.glow.room_light(0.03 if kind == "always" else 0.2 if kind == "evening" else 0.42, _night.lit_fraction)


func add(node: MeshInstance3D) -> void:
	var mesh := Tiles.mesh_of(node)
	if mesh == null:
		return
	for s in mesh.get_surface_count():
		var m := mesh.surface_get_material(s) as ShaderMaterial
		if m == null or not m.has_meta(&"emissive_strength") or m.get_shader_parameter(&"intensity") == null:
			continue
		var group := str(m.get_meta(&"light_group", ""))
		var key := [node.get_instance_id(), s]
		if not (group.begins_with(NightLights.STREET_LAMPS) or group.begins_with(SHOPS)) or _batches.has(key):
			continue
		var places: PackedVector3Array = Tiles.points_of(mesh, s).positions
		var color: Variant = m.get_shader_parameter(&"color")
		var c := Color(color.x, color.y, color.z) if color is Vector3 else (color as Color).srgb_to_linear() if color is Color else Color.WHITE
		var height := 8.0 * sqrt(float(m.get_shader_parameter(&"intensity")) / INTENSITY_8M)
		var cells := {}
		for i in places.size():
			var cell := Vector3i((places[i] / CELL).floor())
			if not cells.has(cell):
				cells[cell] = PackedInt32Array()
			cells[cell].append(i)
		var sprite := ShaderMaterial.new()
		sprite.shader = SHADER
		sprite.set_shader_parameter(&"color", Vector3(c.r, c.g, c.b))
		node.set_surface_override_material(s, sprite)
		_batches[key] = {"key": key, "node": node, "mesh": _night.pools.batch(places, height), "places": places, "height": height,
				"group": group, "color": c, "cells": cells, "material": sprite}
		count += places.size()
		var gone := _remove.bind(node)
		if not node.tree_exiting.is_connected(gone):
			node.tree_exiting.connect(gone, CONNECT_ONE_SHOT)


func _remove(node: MeshInstance3D) -> void:
	for key in _batches.keys():
		if key[0] == node.get_instance_id():
			count -= (_batches[key].places as PackedVector3Array).size()
			_batches.erase(key)


## What LightPools draws.
func pools() -> Array:
	var out := []
	for b in _batches.values():
		if (b.node as Node3D).is_visible_in_tree():
			out.append({"key": b.key, "mesh": b.mesh, "node": b.node, "color": b.color,
					"brightness": snappedf(_night.light_level(b.group) * open_share(b.group), 0.02)})
	return out


## The street lamps lit within `radius` of `point`, in no order: [squared distance, world position, node, local transform of the light,
## brightness 0..1, colour, height above the street].
func near(point: Vector3, radius: float) -> Array:
	var found := []
	for b in _batches.values():
		var node: Node3D = b.node
		var level := _night.light_level(b.group)
		if level <= 0.0 or not b.group.begins_with(NightLights.STREET_LAMPS) or not node.is_visible_in_tree():
			continue
		var xf := node.global_transform
		var local := xf.affine_inverse() * point
		var down := (xf.basis.inverse() * Vector3.DOWN).normalized()
		var basis := Basis.looking_at(down, Vector3.RIGHT if absf(down.x) < 0.9 else Vector3.UP)
		var low := Vector3i(((local - Vector3.ONE * radius) / CELL).floor())
		var high := Vector3i(((local + Vector3.ONE * radius) / CELL).floor())
		for x in range(low.x, high.x + 1):
			for y in range(low.y, high.y + 1):
				for z in range(low.z, high.z + 1):
					for i: int in b.cells.get(Vector3i(x, y, z), PackedInt32Array()):
						var p: Vector3 = b.places[i]
						var d2 := p.distance_squared_to(local)
						if d2 < radius * radius:
							var at := xf * p
							var here := level * _night.area_level(at)
							if here > 0.0:
								found.append([d2, at, node, Transform3D(basis, p), here, b.color, b.height])
	return found


## The street lamps within `radius` of a place, by cells of 100 m: [how many, height of the nearest cell (world)].
func around(point: Vector3, radius: float) -> Array:
	var lamps := 0
	var best := INF
	var height := 0.0
	for b in _batches.values():
		if not b.group.begins_with(NightLights.STREET_LAMPS) or _night.light_level(b.group) <= 0.0:
			continue
		var node: Node3D = b.node
		var local := node.global_transform.affine_inverse() * point
		for cell: Vector3i in b.cells:
			var list: PackedInt32Array = b.cells[cell]
			var d := ((Vector3(cell) + Vector3.ONE * 0.5) * CELL).distance_squared_to(local)
			if d < radius * radius:
				lamps += list.size()
			if d < best:
				best = d
				height = (node.global_transform * (b.places[list[0]] as Vector3)).y
	return [lamps, height, best < INF]


## The pixels of the map of towns in which the tiles have street lamps -> true.
func map_pixels(map: Object) -> Dictionary:
	var g: Node3D = _night.atmosphere.celestial_lights.georeference
	if _pixels_of != _batches.size():
		_pixels_of = _batches.size()
		_pixels = {}
		var back: Transform3D = g.get_tx_ecef_to_engine().affine_inverse()
		for b in _batches.values():
			if not b.group.begins_with(NightLights.STREET_LAMPS):
				continue
			var xf: Transform3D = b.node.global_transform
			for cell: Vector3i in b.cells:
				var e: Vector3 = back.basis * (xf * (b.places[b.cells[cell][0]] as Vector3))
				var lla := GeoViewCamera.ecef_to_lla(e.x + g.get(&"ecefX"), e.y + g.get(&"ecefY"), e.z + g.get(&"ecefZ"))
				_pixels[map.pixel(lla[0], lla[1])] = true
	return _pixels


func update(exposure: float, extinction: float) -> void:
	for b in _batches.values():
		var size := _night.sprite_size * (0.4 if b.group.begins_with(SHOPS) else 1.0)
		# A lamp seen from the side sends about a fifth of its light down
		var strength: float = _night.lamp_intensity * 0.2 * pow(b.height / 8.0, 2.0)
		var m: ShaderMaterial = b.material
		m.set_shader_parameter(&"energy", PI * strength / (size * size * 0.25) * exposure * _night.night * _night.light_level(b.group) * open_share(b.group))
		m.set_shader_parameter(&"brightest", _night.lamp_max_display * _night.night * (0.4 if b.group.begins_with(SHOPS) else 1.0))
		m.set_shader_parameter(&"size", size)
		m.set_shader_parameter(&"extinction", extinction)
		_night.areas.give_to(m)
