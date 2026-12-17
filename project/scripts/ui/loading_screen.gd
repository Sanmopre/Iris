class_name LoadingScreen
extends CanvasLayer
## Covers the view with the Iris icon and a progress bar while the first tiles load, then fades out.
## It picks up where the boot splash (the same icon on the same background) leaves off.
##
## The progress is an estimate, paced by how long the last run took to load (kept in user://loading.cfg, with
## its tile count): time against that duration, slowing down near the end if loading takes longer. On the first
## run (nothing cached) the tile count against `default_expected_tiles` also pushes it. It reaches 100 % only
## when loading has really finished: no tile loaded or created for `settle_frames` frames in a row.

const BACKGROUND := Color("0b1020")
const ACCENT := Color("5b6cff")
const ACCENT_2 := Color("22d3ee")
const ICON := preload("res://assets/boot_splash.png")
const CACHE := "user://loading.cfg"

@export var tileset: Cesium3DTileset
## Frames without tile activity that count as "loaded".
@export var settle_frames := 60
## Gives up and hides after this many seconds.
@export var timeout := 120.0
## Expected tile count and loading time when nothing is cached yet.
@export var default_expected_tiles := 900
@export var default_expected_seconds := 20.0

var _root: Control
var _bar: ProgressBar
var _label: Label
var _shown := 0.0
var _quiet := 0
var _start := -1
var _expected := 900
var _expected_seconds := 20.0
var _cached := false
var _done := false


func _ready() -> void:
	layer = 128
	_load_expected()
	_build()
	IrisDebug.watch(self, func(on: bool): visible = on)
	if tileset == null:
		_finish()


func _process(delta: float) -> void:
	if _done:
		return
	if _start < 0:
		_start = Time.get_ticks_msec()  # from the first frame: the scene's startup stall is not counted
	var elapsed := (Time.get_ticks_msec() - _start) / 1000.0
	var st: Dictionary = tileset.get_frame_stats()
	var nodes := int(st.get("tile_nodes", 0))
	var busy := int(st.get("load_queue", 0)) > 0 or int(st.get("tiles_created", 0)) > 0
	_quiet = 0 if busy or nodes == 0 else _quiet + 1

	if (_quiet >= settle_frames and nodes > 0) or elapsed > timeout:
		if elapsed <= timeout:
			_save_expected(nodes, elapsed)
		_finish()
		return
	# estimate: time against the last run's duration (slowing down past it), tiles against its count as a floor
	var f := elapsed / maxf(_expected_seconds, 1.0)
	var by_time := 0.95 * f if f <= 1.0 else 0.95 + 0.04 * (1.0 - exp(-(f - 1.0) * 2.0))
	# tiles arrive in bursts: only a guide when there is no cached duration to pace by
	var by_tiles := 0.0 if _cached else 0.6 * clampf(float(nodes) / maxf(_expected, 1.0), 0.0, 1.0)
	var target := minf(0.99, maxf(by_time, by_tiles))
	_shown = maxf(_shown, lerpf(_shown, target, clampf(delta * 3.0, 0.0, 1.0)))
	_bar.value = _shown * 100.0
	_label.text = "Loading terrain…  %d tiles" % nodes if nodes > 0 else "Loading terrain…"


func _finish() -> void:
	_done = true
	set_process(false)
	_label.text = "Ready"
	var tween := create_tween()
	tween.tween_property(_bar, "value", 100.0, 0.25)
	tween.tween_property(_root, "modulate:a", 0.0, 0.5)
	tween.tween_callback(queue_free)


func _build() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP  # nothing behind reacts while loading
	add_child(_root)

	var bg := ColorRect.new()
	bg.color = BACKGROUND
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(bg)

	# The icon exactly where the boot splash draws it (centred, native size), the bar and label below it
	var icon := TextureRect.new()
	icon.texture = ICON
	icon.set_anchors_preset(Control.PRESET_CENTER)
	icon.offset_left = -ICON.get_width() / 2.0
	icon.offset_top = -ICON.get_height() / 2.0
	icon.offset_right = ICON.get_width() / 2.0
	icon.offset_bottom = ICON.get_height() / 2.0
	_root.add_child(icon)

	_bar = ProgressBar.new()
	_bar.show_percentage = false
	_bar.set_anchors_preset(Control.PRESET_CENTER)
	_bar.offset_left = -180.0
	_bar.offset_right = 180.0
	_bar.offset_top = ICON.get_height() / 2.0 + 36.0
	_bar.offset_bottom = _bar.offset_top + 6.0
	var back := StyleBoxFlat.new()
	back.bg_color = Color(1, 1, 1, 0.08)
	back.set_corner_radius_all(3)
	var fill := StyleBoxFlat.new()
	fill.bg_color = ACCENT.lerp(ACCENT_2, 0.5)
	fill.set_corner_radius_all(3)
	_bar.add_theme_stylebox_override(&"background", back)
	_bar.add_theme_stylebox_override(&"fill", fill)
	_root.add_child(_bar)

	_label = Label.new()
	_label.text = "Loading terrain…"
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.set_anchors_preset(Control.PRESET_CENTER)
	_label.offset_left = -200.0
	_label.offset_right = 200.0
	_label.offset_top = _bar.offset_bottom + 12.0
	_label.offset_bottom = _label.offset_top + 24.0
	_label.add_theme_color_override(&"font_color", Color(1, 1, 1, 0.55))
	_label.add_theme_font_size_override(&"font_size", 14)
	_root.add_child(_label)


func _load_expected() -> void:
	_expected = default_expected_tiles
	_expected_seconds = default_expected_seconds
	var cfg := ConfigFile.new()
	if cfg.load(CACHE) == OK:
		_cached = true
		_expected = int(cfg.get_value("tiles", "expected", default_expected_tiles))
		_expected_seconds = float(cfg.get_value("tiles", "seconds", default_expected_seconds))


func _save_expected(nodes: int, seconds: float) -> void:
	if nodes <= 0:
		return
	var cfg := ConfigFile.new()
	cfg.set_value("tiles", "expected", nodes)
	cfg.set_value("tiles", "seconds", snappedf(seconds, 0.1))
	cfg.save(CACHE)
