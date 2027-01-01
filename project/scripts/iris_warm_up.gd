class_name IrisWarmUp
extends Node3D
## Makes the graphics card ready for the effects while Iris loads. Godot builds the pipelines of a shader when
## the first object with it appears, and that picture waits for them: about half a second at the first explosion.
## Godot builds them in the background for objects that are not visible, so one hidden object is made here for
## each shader of the effects, one in each frame. They stay: when a view starts to use something new (bounced light,
## reflections, another antialiasing), Godot builds other pipelines, in the background too, for all objects there are.
##
## A new effect goes into SHAPES: its shader, whether it has a cloud mask, and the kind of mesh it is on (a
## pipeline depends on what the mesh stores). test_warm_up.gd shows effects and counts the pipelines that were
## still missing.

enum Shape {
	QUAD,     ## Godot's own simple shapes: they all store the same
	NO_TANGENT, ## a mesh of positions, normals and texture places
}

const SHAPES := [
	["res://scripts/entities/effects/explosion.gdshader", true, Shape.QUAD],
	["res://scripts/entities/effects/flare_core.gdshader", true, Shape.QUAD],
	["res://scripts/entities/effects/flare_smoke.gdshader", true, Shape.QUAD],
	["res://scripts/entities/effects/smoke_tube.gdshader", true, Shape.QUAD],
	["res://scripts/entities/effects/afterburner.gdshader", true, Shape.QUAD],
	["res://scripts/entities/effects/aircraft_light.gdshader", true, Shape.QUAD],
	["res://scripts/entities/effects/chimney_smoke.gdshader", true, Shape.QUAD],
	["res://scripts/entities/vapour/vapour.gdshader", true, Shape.QUAD],
	["res://scripts/entities/vapour/shock_shell.gdshader", false, Shape.QUAD],
	["res://scripts/entities/rotors/rotor_wash.gdshader", true, Shape.QUAD],
	["res://scripts/entities/rotors/rotor_disc.gdshader", true, Shape.NO_TANGENT],
	["res://scripts/entities/ships/ship_spray.gdshader", false, Shape.QUAD],
	["res://scripts/weather/lightning.gdshader", true, Shape.NO_TANGENT],
	["res://scripts/weather/dust_devil.gdshader", true, Shape.QUAD],
	["res://scripts/wildfires/wildfire_flames.gdshader", true, Shape.QUAD],
	["res://scripts/wildfires/wildfire_smoke.gdshader", true, Shape.QUAD],
	["res://scripts/entities/vehicles/vehicle_contact.gdshader", false, Shape.NO_TANGENT],
	["res://scripts/entities/effects/entity_weather.gdshader", false, Shape.QUAD],
	["res://addons/iris_world/atmosphere/precipitation_draw.gdshader", false, Shape.QUAD],
	["res://addons/iris_world/atmosphere/night_light_points.gdshader", false, Shape.QUAD],
	["res://addons/iris_world/water/falling_water.gdshader", false, Shape.QUAD],
]

## One model of each kind that comes with Iris: a person, a car and a ship. Their materials have pipelines too.
const MODELS := ["man_01", "generic_hatchback_2011", "yacht"]

## Drawn frames before the first object is made: the pipelines of the first picture come first.
const WAIT := 5

var _start := 0
var _last := 0 # drawn frame in which the last object was made
var _done := false
var _shapes := 0 # done
var _models := 0


func _ready() -> void:
	if RenderingServer.get_rendering_device() == null:
		queue_free()
		return
	visible = false
	_start = Engine.get_frames_drawn()


## One shader or model in each drawn frame, so that what loads at the same time is not held up.
func _process(_delta: float) -> void:
	var frame := Engine.get_frames_drawn()
	if frame < _start + WAIT or frame == _last:
		return
	if _shapes < SHAPES.size():
		_add_shape(SHAPES[_shapes])
		_shapes += 1
		_last = frame
	elif _models < MODELS.size():
		if _add_model(MODELS[_models]):
			_models += 1
			_last = frame
	elif frame >= _last + 2: # Godot starts on the pipelines when it draws the next frame
		_done = true
		set_process(false)


func is_done() -> bool:
	return _done


func _add_shape(entry: Array) -> void:
	var material := ShaderMaterial.new()
	material.shader = load(entry[0])
	if entry[1]:
		IrisFx.cloud_mask(material)
	var instance := MeshInstance3D.new()
	instance.mesh = QuadMesh.new() if entry[2] == Shape.QUAD else _without_tangents()
	instance.material_override = material
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_keep(instance)


## Adds a hidden object that does nothing, and that the infrared camera leaves alone.
func _keep(node: Node3D) -> void:
	node.process_mode = Node.PROCESS_MODE_DISABLED
	for part: Node in [node] + node.find_children("*", "GeometryInstance3D", true, false):
		part.set_meta(&"ir_ignore", true)
	add_child(node)


## False while the model loads.
func _add_model(model_name: String) -> bool:
	var registry := IrisModelRegistry.shared()
	if registry.request(model_name):
		_keep(registry.instantiate(model_name))
		return true
	return not registry.is_loading(model_name) # there is none, or it failed


static func _without_tangents() -> ArrayMesh:
	var arrays := QuadMesh.new().get_mesh_arrays()
	arrays[Mesh.ARRAY_TANGENT] = null
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
