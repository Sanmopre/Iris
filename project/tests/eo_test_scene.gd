class_name EOTestScene
extends Node3D
## A small procedural scene for the EO camera tests (test_eo.gd, probe_eo.gd), unrelated to Iris' world: flat
## ground with a noise texture, rows of buildings out to 6 km, a tower to hide the sun behind, a glossy pond for
## sun glints, a physical sky and a sun. Godot's own conventions (tonemap AgX, glow on), nothing of Iris.

var camera: Camera3D
var sun: DirectionalLight3D
var tower: MeshInstance3D
## A truck-sized box 3 km away on the ground, for narrow fields of view.
var target: MeshInstance3D
var world: WorldEnvironment


func _ready() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = Sky.new()
	env.sky.sky_material = PhysicalSkyMaterial.new()
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.glow_enabled = true
	env.glow_intensity = 0.4
	env.glow_bloom = 0.03
	env.fog_enabled = true
	env.fog_density = 0.00003
	world = WorldEnvironment.new()
	world.environment = env
	add_child(world)

	sun = DirectionalLight3D.new()
	sun.name = "Sun"
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 3000.0
	add_child(sun)
	set_sun(180.0, 25.0)

	var noise := FastNoiseLite.new()
	noise.frequency = 0.02
	var tex := NoiseTexture2D.new()
	tex.noise = noise
	tex.seamless = true
	tex.width = 512
	tex.height = 512
	var ground_mat := StandardMaterial3D.new()
	ground_mat.albedo_color = Color(0.32, 0.36, 0.22)
	ground_mat.albedo_texture = tex
	ground_mat.uv1_scale = Vector3(400, 400, 1)
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(40000, 40000)
	ground.mesh = plane
	ground.material_override = ground_mat
	add_child(ground)

	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in 160:
		var b := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(rng.randf_range(8, 30), rng.randf_range(6, 40), rng.randf_range(8, 30))
		b.mesh = box
		var m := StandardMaterial3D.new()
		var g := rng.randf_range(0.25, 0.8)
		m.albedo_color = Color(g, g * rng.randf_range(0.85, 1.0), g * rng.randf_range(0.75, 1.0))
		m.roughness = rng.randf_range(0.4, 0.9)
		b.material_override = m
		var d := rng.randf_range(150, 6000)
		var a := rng.randf_range(-0.7, 0.7)
		b.position = Vector3(sin(a) * d, box.size.y * 0.5, -cos(a) * d)
		add_child(b)

	# The tower stands in front of the camera, to the left: tests hide the sun behind it
	tower = MeshInstance3D.new()
	var t := BoxMesh.new()
	t.size = Vector3(30, 400, 30)
	tower.mesh = t
	tower.position = Vector3(-300, 200, -600)
	var tm := StandardMaterial3D.new()
	tm.albedo_color = Color(0.5, 0.5, 0.55)
	tower.material_override = tm
	add_child(tower)

	# A glossy pond: glints of the sun
	var pond := MeshInstance3D.new()
	var pp := PlaneMesh.new()
	pp.size = Vector2(500, 300)
	pond.mesh = pp
	pond.position = Vector3(150, 0.2, -700)
	var wm := StandardMaterial3D.new()
	wm.albedo_color = Color(0.05, 0.08, 0.1)
	wm.metallic = 1.0
	wm.roughness = 0.03
	pond.material_override = wm
	add_child(pond)

	target = MeshInstance3D.new()
	var tb := BoxMesh.new()
	tb.size = Vector3(8, 3, 3)
	target.mesh = tb
	target.position = Vector3(-2290, 1.5, -1940) # outside the buildings' sector: a clear line of sight
	var tgm := StandardMaterial3D.new()
	tgm.albedo_color = Color(0.7, 0.2, 0.15)
	target.material_override = tgm
	add_child(target)
	var mast := MeshInstance3D.new()
	var mb := BoxMesh.new()
	mb.size = Vector3(0.4, 12, 0.4)
	mast.mesh = mb
	mast.position = Vector3(-2284, 6, -1940)
	mast.material_override = tm
	add_child(mast)

	camera = Camera3D.new()
	camera.name = "Camera"
	camera.position = Vector3(0, 30, 0)
	camera.fov = 50.0
	camera.near = 0.5
	camera.far = 40000.0
	add_child(camera)
	camera.current = true


## Sun at an azimuth (degrees clockwise from -Z, the camera's default view) and elevation.
func set_sun(azimuth_deg: float, elevation_deg: float) -> void:
	var az := deg_to_rad(azimuth_deg)
	var el := deg_to_rad(elevation_deg)
	var to_sun := Vector3(sin(az) * cos(el), sin(el), -cos(az) * cos(el))
	sun.global_transform = Transform3D(Basis.looking_at(-to_sun, Vector3.UP if absf(to_sun.y) < 0.99 else Vector3.FORWARD), Vector3.ZERO)


## Points the camera at a point.
func look_at_point(p: Vector3) -> void:
	camera.look_at(p, Vector3.UP)


## Points the camera at an azimuth / elevation (degrees, same convention as set_sun).
func look(azimuth_deg: float, elevation_deg: float) -> void:
	var az := deg_to_rad(azimuth_deg)
	var el := deg_to_rad(elevation_deg)
	var dir := Vector3(sin(az) * cos(el), sin(el), -cos(az) * cos(el))
	camera.look_at(camera.global_position + dir, Vector3.UP)
