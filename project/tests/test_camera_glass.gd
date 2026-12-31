extends SceneTree
## Test of CameraGlass: how a glass gets wet and dries, the airflow, the wipers, what a host sets, and pictures: drops bend what is
## behind them, a clean dry lens changes nothing, wipers clear their arc, ice and dirt are seen, the same instant is the same picture.
##
## Needs a RenderingDevice (a window or xvfb) for the pictures; headless, only the first part is tested.
##
## Usage (exit code 0 = pass, 1 = fail):
##   godot --path project --resolution 320x180 --script res://tests/test_camera_glass.gd

## Two pictures that differ by less are the same (the edges are smoothed a little differently in every frame).
const SAME := 0.002

var _failures: Array[String] = []
var _glass: CameraGlass


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_water()
	_test_host()
	if RenderingServer.get_rendering_device() != null:
		await _test_pictures()
	else:
		print("[glass] no RenderingDevice: no pictures")
	print("[glass] %s" % ("PASS" if _failures.is_empty() else "FAIL: " + ", ".join(_failures)))
	quit(0 if _failures.is_empty() else 1)


func _test_water() -> void:
	var air := Atmosphere.new()
	var g := CameraGlass.new()
	g.atmosphere = air
	g.fixed_airspeed = 0.0
	var glass := CameraGlass.Glass.new()
	g._started = true
	g._advance(glass, 10.0)
	_check(glass.wetness == 0.0, "dry without rain")
	air.precipitation = Precipitation.Type.RAIN
	air.precipitation_intensity = 0.8
	for i in 20:
		g._advance(glass, 1.0)
	_check(glass.wetness > 0.7, "20 s of heavy rain wet it (%.2f)" % glass.wetness)
	_check(glass.run_down > 0.5 and glass.blown == 0.0, "the water runs down")
	g.fixed_airspeed = 60.0
	g._advance(glass, 1.0)
	_check(glass.blown > 0.5, "and is driven by the air")
	air.precipitation_intensity = 0.0
	g.fixed_airspeed = 0.0
	var fast := CameraGlass.Glass.new()
	fast.wetness = glass.wetness
	g._advance(glass, 5.0)
	g.fixed_airspeed = 40.0
	g._advance(fast, 5.0)
	_check(glass.wetness < 1.0 and fast.wetness < glass.wetness, "it dries, faster in the wind")
	const W := CameraGlass.Wipers
	_check(CameraGlass.wipers_for(W.AUTOMATIC, 0.0) == W.OFF and CameraGlass.wipers_for(W.AUTOMATIC, 0.2) == W.INTERMITTENT
			and CameraGlass.wipers_for(W.AUTOMATIC, 1.0) == W.FAST and CameraGlass.wipers_for(W.SLOW, 1.0) == W.SLOW, "automatic wipers go as fast as the rain needs")
	g.free()
	air.free()


## iris.ViewGlass as a view gets it.
func _test_host() -> void:
	var given := IgView._glass_settings({"kind": 2, "wipers": 4, "ice": 0.3, "dirt": 7.0})
	_check(given == {"kind": CameraGlass.Kind.WINDSCREEN, "wipers": CameraGlass.Wipers.FAST, "ice": 0.3, "dirt": 1.0}, "a host's glass: kind, wipers, ice and dirt")
	_check(IgView._glass_settings({"kind": 1, "wipers": 0, "ice": 0.0, "dirt": 0.0}).wipers == CameraGlass.Wipers.AUTOMATIC, "automatic is the first mode over Sen")
	_check(IgView._glass_settings(null).is_empty(), "not set: as in Iris")


func _test_pictures() -> void:
	var scene := Node3D.new()
	root.add_child(scene)
	var air := Atmosphere.new() # (it is not in the scene: only its environment is used)
	var world := WorldEnvironment.new()
	world.environment = Environment.new()
	world.environment.background_mode = Environment.BG_COLOR
	world.environment.background_color = Color(0.4, 0.5, 0.6)
	world.compositor = Compositor.new()
	scene.add_child(world)
	air.world_environment = world
	var camera := Camera3D.new()
	scene.add_child(camera)
	for i in 24: # stripes, to see what bends
		var stripe := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(0.5, 30, 0.1)
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.albedo_color = Color.BLACK if i % 2 else Color.WHITE
		box.material = material
		stripe.mesh = box
		stripe.position = Vector3(i - 12, 0, -10)
		scene.add_child(stripe)
	_glass = CameraGlass.new()
	_glass.camera = camera
	_glass.atmosphere = air
	_glass.automatic = false
	_glass.fixed_airspeed = 0.0
	_glass.shared_time = 100.0
	_glass.enabled = false
	scene.add_child(_glass)
	var bare := await _picture(10)
	_glass.enabled = true
	_check(_change(bare, await _picture()) < SAME, "a dry, clean lens changes nothing")
	_glass.wetness = 0.7
	var wet := await _picture()
	_check(_change(bare, wet) > 0.01, "drops on the lens (%.3f)" % _change(bare, wet))
	_check(_change(wet, await _picture()) < SAME, "the same instant is the same picture")
	_glass.kind = CameraGlass.Kind.WINDSCREEN
	_glass.wetness = 0.8
	_glass.wipers = CameraGlass.Wipers.OFF
	_glass.shared_time = 100.7
	var unwiped := _change(bare, await _picture())
	_glass.wipers = CameraGlass.Wipers.FAST
	var wiped := _change(bare, await _picture())
	_check(wiped < unwiped * 0.8, "wipers clear the windscreen (%.3f, without %.3f)" % [wiped, unwiped])
	_glass.kind = CameraGlass.Kind.LENS
	_glass.wetness = 0.0
	_glass.ice = 0.5
	_check(_change(bare, await _picture()) > 0.01, "ice")
	_glass.ice = 0.0
	_glass.dirt = 1.0
	_check(_change(bare, await _picture()) > 0.001, "dirt")
	_glass.kind = CameraGlass.Kind.NONE
	_check(_change(bare, await _picture()) < SAME, "no glass: nothing")
	_glass.kind = CameraGlass.Kind.LENS
	_glass.show_on(root, camera, {"kind": CameraGlass.Kind.LENS, "ice": 1.0}, null)
	_check(_change(bare, await _picture()) > 0.05, "a view with a glass of its own")
	_glass.leave(root, camera)
	scene.queue_free()
	air.free()
	await process_frame


func _picture(frames := 3) -> Image:
	for i in frames:
		await process_frame
	return root.get_texture().get_image()


## Mean difference of two pictures, 0 to 1.
func _change(a: Image, b: Image) -> float:
	var x := a.duplicate() as Image
	x.convert(Image.FORMAT_L8)
	var y := b.duplicate() as Image
	y.convert(Image.FORMAT_L8)
	return float(x.compute_image_metrics(y, true).mean) / 255.0


func _check(ok: bool, what: String) -> void:
	print("[glass] %s: %s" % ["ok" if ok else "FAILED", what])
	if not ok:
		_failures.append(what)
