class_name EOSymbology
extends Control
## Symbology overlay of an EOSensor, drawn over the image (not part of the image pipeline): a reticle, the field
## of view and zoom, exposure, focus and the sun's visibility. Replace it by hiding it (stage_symbology = false)
## and drawing your own, or by subclassing and overriding _draw_symbology().

var sensor: EOSensor
@export var color := Color(1.0, 1.0, 1.0, 0.9)
@export var shadow := Color(0.0, 0.0, 0.0, 0.6)
@export var font_size := 14

var _refresh := 0.0
var _status := {}


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(delta: float) -> void:
	_refresh -= delta
	if _refresh <= 0.0 and sensor != null:
		_refresh = 0.2
		_status = sensor.get_status()
		queue_redraw()


func _draw() -> void:
	_draw_symbology(_status)


func _line(a: Vector2, b: Vector2, width := 1.5) -> void:
	draw_line(a + Vector2(1, 1), b + Vector2(1, 1), shadow, width + 1.0)
	draw_line(a, b, color, width)


func _text(at: Vector2, text: String, align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0) -> void:
	var font := get_theme_default_font()
	draw_string(font, at + Vector2(1, 1), text, align, width, font_size, shadow)
	draw_string(font, at, text, align, width, font_size, color)


func _draw_symbology(s: Dictionary) -> void:
	var r := get_rect()
	var c := r.size * 0.5
	var u := r.size.y / 1080.0
	# Reticle: a cross with a gap and a centre dot
	var gap := 14.0 * u
	var arm := 60.0 * u
	for d in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
		_line(c + d * gap, c + d * (gap + arm))
	draw_circle(c, 1.6 * u, color)
	# Corner brackets of the image
	var m := 40.0 * u
	var b := 50.0 * u
	for corner in [Vector2(0, 0), Vector2(1, 0), Vector2(0, 1), Vector2(1, 1)]:
		var p := Vector2(lerpf(m, r.size.x - m, corner.x), lerpf(m, r.size.y - m, corner.y))
		var sx := 1.0 if corner.x == 0 else -1.0
		var sy := 1.0 if corner.y == 0 else -1.0
		_line(p, p + Vector2(b * sx, 0))
		_line(p, p + Vector2(0, b * sy))
	if s.is_empty():
		return
	var fov: Vector2 = s.get("fov_deg", Vector2.ZERO)
	var line := font_size * 1.4
	var x := m + 8.0 * u
	var y := m + b + line
	_text(Vector2(x, y), "EO  %s" % s.get("profile", ""))
	var focal: float = s.get("focal_length_mm", 0.0)
	_text(Vector2(x, y + line), ("FOV %.2f x %.2f deg   f %" + (".1f" if focal < 10.0 else ".0f") + " mm  f/%.1f") % [fov.x, fov.y, focal, s.get("f_number", 0.0)])
	var t: float = s.get("exposure_time_s", 0.0)
	var shutter := ("1/%d s" % roundi(1.0 / t)) if t > 0.0 and t < 0.5 else "%.2f s" % t
	_text(Vector2(x, y + 2.0 * line), "%s  %s  %+.1f dB" % [
		"AGC" if sensor != null and sensor.gain_mode == EOSensor.GainMode.AUTO else "MAN", shutter, s.get("gain_db", 0.0)])
	var focus: float = s.get("focus_m", 0.0)
	_text(Vector2(x, y + 3.0 * line), "FOCUS %s%s" % ["AUTO " if sensor != null and sensor.focus_distance_m <= 0.0 else "",
		("%.0f m" % focus) if focus < 1.0e4 else "INF"])
	if sensor != null:
		_text(Vector2(x, y + 4.0 * line), "VIS %.0f km   SUN %.0f %%" % [sensor.visibility_km, 100.0 * float(s.get("sun_visibility", 1.0))])
	# Zoom scale on the right: where the focal length is between the wide and tele ends
	if sensor != null and sensor.profile != null:
		var lo := sensor.profile.focal_length_min_mm
		var hi := sensor.profile.focal_length_max_mm
		var fz := clampf(log(sensor.focal_length_mm / lo) / log(maxf(hi / lo, 1.0001)), 0.0, 1.0)
		var top := Vector2(r.size.x - m - 10.0 * u, c.y - 120.0 * u)
		var bottom := Vector2(top.x, c.y + 120.0 * u)
		_line(top, bottom)
		_line(top + Vector2(-6, 0) * u, top + Vector2(6, 0) * u)
		_line(bottom + Vector2(-6, 0) * u, bottom + Vector2(6, 0) * u)
		var mark := bottom.lerp(top, fz)
		_line(mark + Vector2(-14, 0) * u, mark + Vector2(-2, 0) * u, 2.5)
		_text(top + Vector2(-40 * u, -8 * u), "N")
		_text(bottom + Vector2(-40 * u, 20 * u), "W")
