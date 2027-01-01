class_name VehicleModel
extends RefCounted
## What GroundVehicleDriver knows of one vehicle of Iris' own (project/models, made by tools/vehicles/build_vehicles.py): the
## `vehicle` block of its descriptor, and the materials that all vehicles of the model share (what differs between two of them
## is in instance uniforms, so the renderer draws them together).

const SHADER := preload("res://scripts/entities/vehicles/vehicle.gdshader")
const GLASS := preload("res://scripts/entities/vehicles/vehicle_glass.gdshader")
const HALO := preload("res://scripts/entities/vehicles/vehicle_halo.gdshader")
const CONTACT := preload("res://scripts/entities/vehicles/vehicle_contact.gdshader")
const LOOK := "res://scripts/entities/vehicles/vehicle_look.gdshaderinc"
const SHARED := "res://models/shared/"
## From here on the far mesh is shown (m): a tenth of the triangles, no interior, no blended glass.
const FAR := 70.0
const FAR_MARGIN := 6.0
## Kinds of the shader (vehicle_move.gdshaderinc), from 10 on.
const LAMPS := {"low": 0, "high": 1, "day": 2, "tail": 3, "brake": 4, "left": 5, "right": 6, "reverse": 7, "fog_front": 8, "fog_rear": 9,
	"plate_lamp": 10, "beacon_a": 11, "beacon_b": 12, "position": 13, "taxi": 14, "interior": 15}

class Wheel:
	var index := 0
	var pivot := Vector3.ZERO
	var radius := 0.33
	var steers := false

class Door:
	var index := 0
	var name := ""

static var _models := {} # name -> VehicleModel

var name := ""
var length := 4.5
var width := 1.8
var height := 1.5
var mass := 1400.0
var wheels: Array[Wheel] = []
var doors: Array[Door] = []
var lamps := {} # kind -> Array[Vector3], model axes
var wheelbase := 2.6
var track := 1.5
var front_axle := 1.3
var rear_axle := -1.3
var radius := 0.33
## The joint of an articulated bus (m, along the body), and from it to the axle behind it; 0: none.
var joint := -1000.0
var tail_length := 0.0
## The colours to choose from: "" (cars), "classic", "commercial", or one colour.
var palette: Variant = ""

var _materials := {} # surface name -> ShaderMaterial
var _contact: ArrayMesh


## The model of an instance made by IrisModelRegistry.instantiate(), or null if it is not one of these vehicles.
static func of(definition: IrisModelDefinition) -> VehicleModel:
	if definition == null or not definition.raw.get("vehicle") is Dictionary:
		return null
	if not _models.has(definition.name):
		_models[definition.name] = VehicleModel.new(definition)
	return _models[definition.name]


func _init(definition: IrisModelDefinition) -> void:
	name = definition.name
	var v: Dictionary = definition.raw.vehicle
	length = float(v.get("length", length))
	width = float(v.get("body_width", width))
	height = float(v.get("height", height))
	mass = float(v.get("mass", mass))
	palette = v.get("paint", "")
	var pivots := PackedVector3Array()
	var axes: Array[Vector4] = []
	pivots.resize(32)
	axes.resize(32)
	axes.fill(Vector4.ZERO)
	var steered := 0.0
	var fixed := 0.0
	var steered_count := 0
	var fixed_count := 0
	for w in v.get("wheels", []):
		var wheel := Wheel.new()
		wheel.index = int(w.index)
		wheel.pivot = _vector(w.pivot)
		wheel.radius = float(w.radius)
		wheel.steers = str(w.steers) == "true"
		wheels.append(wheel)
		pivots[8 + wheel.index] = wheel.pivot
		axes[8 + wheel.index] = Vector4(1, 0, 0, 1.0 if wheel.steers else 0.0)
		if wheel.steers:
			steered += wheel.pivot.z
			steered_count += 1
		track = absf(wheel.pivot.x) * 2.0
	joint = float(v.get("joint", joint))
	for wheel in wheels:
		if not wheel.steers and wheel.pivot.z > joint:
			fixed += wheel.pivot.z
			fixed_count += 1
		elif not wheel.steers:
			tail_length = joint - wheel.pivot.z
	if steered_count > 0 and fixed_count > 0:
		front_axle = steered / steered_count
		rear_axle = fixed / fixed_count
		wheelbase = front_axle - rear_axle
	if not wheels.is_empty():
		radius = wheels[0].radius
	for d in v.get("doors", []):
		var door := Door.new()
		door.index = int(d.index)
		door.name = str(d.name)
		doors.append(door)
		pivots[24 + door.index] = _vector(d.pivot)
		var axis := _vector(d.axis)
		axes[24 + door.index] = Vector4(axis.x, axis.y, axis.z, float(d.open))
	if v.get("steering_wheel") is Dictionary:
		pivots[1] = _vector(v.steering_wheel.pivot)
		var axis := _vector(v.steering_wheel.axis)
		axes[1] = Vector4(axis.x, axis.y, axis.z, 0.0)
	for l in v.get("lamps", []):
		var kind := str(l.kind)
		if not lamps.has(kind):
			lamps[kind] = []
		lamps[kind].append(_vector(l.at))

	var body := _material(SHADER, pivots, axes, &"vehicle_paint")
	body.set_shader_parameter(&"glyphs", load(SHARED + "glyphs.png"))
	body.set_shader_parameter(&"body_size", Vector2(length, height))
	if not str(v.get("livery", "")).is_empty():
		body.set_shader_parameter(&"livery", load(SHARED + "%s.png" % v.livery))
		body.set_shader_parameter(&"has_livery", true)
	var tyres := body.duplicate() as ShaderMaterial
	tyres.set_meta(&"surface_material", "rubber")
	_materials = {
		"body": body,
		"far": body,
		"tyres": tyres,
		"glass": _material(GLASS, pivots, axes, &"glass"),
		"halo": _material(HALO, pivots, axes, &""),
	}
	(_materials.glass as ShaderMaterial).set_shader_parameter(&"body_size", Vector2(length, height))
	(_materials.halo as ShaderMaterial).set_meta(&"ir_ignore", true)
	# Panes are drawn after what is behind them, the glare after the panes
	(_materials.halo as ShaderMaterial).render_priority = 2


## Gives the meshes of an instance their materials and the distances at which they are shown: [near, far].
func dress(instance: Node) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	for part in ["near", "far"]:
		var mesh := instance.find_child(part, true, false) as MeshInstance3D
		if mesh == null:
			continue
		if not mesh.mesh.has_meta(&"vehicle"):
			mesh.mesh.set_meta(&"vehicle", true)
			for s in mesh.mesh.get_surface_count():
				mesh.mesh.surface_set_material(s, _materials.get(_surface_name(mesh.mesh, s), _materials.body))
		if part == "near":
			mesh.visibility_range_end = FAR
			mesh.visibility_range_end_margin = FAR_MARGIN
		else:
			mesh.visibility_range_begin = FAR
			mesh.visibility_range_begin_margin = FAR_MARGIN
		# Doors, a bent bus and the glare reach out of the mesh
		mesh.extra_cull_margin = 1.5 if tail_length == 0.0 else 4.0
		out.append(mesh)
	return out


## Darkens the ground under an instance (vehicle_contact.gdshader): added next to its near mesh, shown as far as that one.
func add_contact(near: MeshInstance3D) -> MeshInstance3D:
	if _contact == null:
		_contact = _make_contact(near.get_aabb())
	var shade := MeshInstance3D.new()
	shade.name = "contact"
	shade.mesh = _contact
	shade.transform = near.transform
	shade.layers = near.layers
	shade.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	shade.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	shade.visibility_range_end = FAR
	shade.visibility_range_end_margin = FAR_MARGIN
	shade.set_meta(&"ir_ignore", true)
	near.get_parent().add_child(shade)
	return shade


func _make_contact(box: AABB) -> ArrayMesh:
	const EDGE := 0.35
	var middle := box.position.z + box.size.z * 0.5
	var half := Vector2(width, box.size.z) * 0.5
	var rows := 12 if tail_length > 0.0 else 1
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for row in rows + 1:
		var z := lerpf(-half.y - EDGE, half.y + EDGE, float(row) / rows)
		for x: float in [-half.x - EDGE, half.x + EDGE]:
			tool.set_uv(Vector2(x, z))
			tool.set_normal(Vector3.UP)
			tool.add_vertex(Vector3(x, 0.02, middle + z))
	for row in rows:
		for i: int in [0, 1, 2, 1, 3, 2]:
			tool.add_index(row * 2 + i)
	var material := ShaderMaterial.new()
	material.shader = CONTACT
	material.set_shader_parameter(&"half_size", half)
	material.set_shader_parameter(&"joint_z", joint)
	# High above the ground the light gets in from the sides
	material.set_shader_parameter(&"strength", 0.8 if height < 2.4 else 0.7)
	material.render_priority = -1
	material.set_meta(&"ir_ignore", true)
	tool.set_material(material)
	return tool.commit()


static func _surface_name(mesh: Mesh, surface: int) -> String:
	var material := mesh.surface_get_material(surface)
	return material.resource_name if material != null else ""


func _material(shader: Shader, pivots: PackedVector3Array, axes: Array[Vector4], surface: StringName) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = shader
	m.set_shader_parameter(&"part_pivot", pivots)
	m.set_shader_parameter(&"part_axis", axes)
	m.set_shader_parameter(&"wheelbase", wheelbase)
	m.set_shader_parameter(&"rear_axle", rear_axle)
	m.set_shader_parameter(&"joint_z", joint)
	if surface != &"":
		m.set_meta(&"surface_material", String(surface))
	# The infrared twins move alike and carry the same snow, water and dust (IRScene)
	m.set_meta(&"ir_move", LOOK)
	return m


static func _vector(v: Array) -> Vector3:
	return Vector3(float(v[0]), float(v[1]), float(v[2]))


# ------------------------------------------------------------------------------------------ what differs

# sRGB, metal flakes, share among the cars of a Spanish street
const COLOURS := [
	[Color("e9ebea"), 0.0, 30], [Color("14161a"), 0.7, 14], [Color("4b5056"), 0.9, 15], [Color("8e9296"), 1.0, 9], [Color("c3c6c8"), 1.0, 9],
	[Color("1c2c4c"), 0.8, 7], [Color("2d5a93"), 0.7, 4], [Color("9c1520"), 0.4, 6], [Color("6b1a22"), 0.7, 2], [Color("4c3a30"), 0.8, 1],
	[Color("b9ab94"), 0.8, 1], [Color("2f4a3a"), 0.7, 1], [Color("c8641e"), 0.6, 1],
]
const CLASSIC := [
	[Color("ddd8c8"), 0.0, 6], [Color("7e1f1f"), 0.0, 4], [Color("a9adad"), 0.6, 4], [Color("28456b"), 0.2, 4], [Color("3d4f3c"), 0.0, 2],
	[Color("8a6f4a"), 0.3, 2], [Color("20242a"), 0.0, 2],
]
const COMMERCIAL := [
	[Color("e9ebea"), 0.0, 80], [Color("8e9296"), 0.8, 6], [Color("1f3f78"), 0.2, 5], [Color("a51d1d"), 0.0, 4], [Color("d0a020"), 0.0, 3],
	[Color("24272b"), 0.5, 2],
]


## The paint of the vehicle called `key`: linear colour and metal flakes.
func paint_of(key: String) -> Vector4:
	if palette is Array:
		return Vector4(float(palette[0]), float(palette[1]), float(palette[2]), 0.0)
	var from: Array = {"classic": CLASSIC, "commercial": COMMERCIAL}.get(str(palette), COLOURS)
	var random := IrisFx.random([key, "paint"])
	var total := 0
	for c in from:
		total += c[2]
	var at := random.randi() % total
	for c in from:
		at -= c[2]
		if at < 0:
			var linear := (c[0] as Color).srgb_to_linear()
			return Vector4(linear.r, linear.g, linear.b, c[1])
	return Vector4(0.8, 0.8, 0.8, 0.0)


## The number plate of the vehicle called `key`, in the two numbers the shader reads: the marking if it is one, else a Spanish
## plate made from the name.
static func plate_of(key: String, marking: String) -> Vector2i:
	const LETTERS := "BCDFGHJKLMNPRSTVWXYZ"
	var text := marking.to_upper().replace(" ", "").replace("-", "")
	var expression := RegEx.create_from_string("^[0-9]{4}[A-Z]{3}$")
	if expression.search(text) == null:
		var random := IrisFx.random([key, "plate"])
		text = "%04d" % (random.randi() % 10000)
		text += ["G", "H", "J", "K", "L", "M", "N"][random.randi() % 7]
		for i in 2:
			text += LETTERS[random.randi() % LETTERS.length()]
	return Vector2i(pack_text(text.left(4)), pack_text(text.substr(4)))


## Up to four letters and digits, six bits each (63: nothing).
static func pack_text(text: String) -> int:
	var out := 0
	for i in 4:
		var c := text.unicode_at(i) if i < text.length() else 32
		var code := c - 48 if c >= 48 and c <= 57 else (c - 55 if c >= 65 and c <= 90 else 63)
		out |= code << (6 * i)
	return out
