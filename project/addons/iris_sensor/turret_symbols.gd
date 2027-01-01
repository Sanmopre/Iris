class_name SensorTurretSymbols
extends Control
## What the crew of an airborne turret reads in the picture: date and time, the channel and its focal length, north, where the aircraft is
## and what it looks at, the scales of the turret's angles, the reticle. Drawn on a raster of 720 lines in blocky letters with a dark
## edge, as video generators do. The numbers come from `sensor.place` (see SensorCamera), empty ones are left out.

## The letters: 5 x 7 dots, a row each, the highest bit to the left.
const LETTERS := {
	"0": [14, 17, 19, 21, 25, 17, 14], "1": [4, 12, 4, 4, 4, 4, 14], "2": [14, 17, 1, 2, 4, 8, 31], "3": [31, 2, 4, 2, 1, 17, 14],
	"4": [2, 6, 10, 18, 31, 2, 2], "5": [31, 16, 30, 1, 1, 17, 14], "6": [6, 8, 16, 30, 17, 17, 14], "7": [31, 1, 2, 4, 8, 8, 8],
	"8": [14, 17, 17, 14, 17, 17, 14], "9": [14, 17, 17, 15, 1, 2, 12], "A": [14, 17, 17, 31, 17, 17, 17], "B": [30, 17, 17, 30, 17, 17, 30],
	"C": [14, 17, 16, 16, 16, 17, 14], "D": [28, 18, 17, 17, 17, 18, 28], "E": [31, 16, 16, 30, 16, 16, 31], "F": [31, 16, 16, 30, 16, 16, 16],
	"G": [14, 17, 16, 23, 17, 17, 15], "H": [17, 17, 17, 31, 17, 17, 17], "I": [14, 4, 4, 4, 4, 4, 14], "J": [7, 2, 2, 2, 2, 18, 12],
	"K": [17, 18, 20, 24, 20, 18, 17], "L": [16, 16, 16, 16, 16, 16, 31], "M": [17, 27, 21, 21, 17, 17, 17], "N": [17, 17, 25, 21, 19, 17, 17],
	"O": [14, 17, 17, 17, 17, 17, 14], "P": [30, 17, 17, 30, 16, 16, 16], "Q": [14, 17, 17, 17, 21, 18, 13], "R": [30, 17, 17, 30, 20, 18, 17],
	"S": [15, 16, 16, 14, 1, 1, 30], "T": [31, 4, 4, 4, 4, 4, 4], "U": [17, 17, 17, 17, 17, 17, 14], "V": [17, 17, 17, 17, 17, 10, 4],
	"W": [17, 17, 17, 21, 21, 21, 10], "X": [17, 17, 10, 4, 10, 17, 17], "Y": [17, 17, 17, 10, 4, 4, 4], "Z": [31, 1, 2, 4, 8, 16, 31],
	":": [0, 12, 12, 0, 12, 12, 0], ".": [0, 0, 0, 0, 0, 12, 12], "-": [0, 0, 0, 31, 0, 0, 0], "+": [0, 4, 4, 31, 4, 4, 0],
	"/": [0, 1, 2, 4, 8, 16, 0], "*": [12, 18, 18, 12, 0, 0, 0], "%": [24, 25, 2, 4, 8, 19, 3],
}
const MONTHS := ["JAN", "FEB", "MAR", "APR", "MAY", "JUN", "JUL", "AUG", "SEP", "OCT", "NOV", "DEC"]
const ADVANCE := 14.0
const DOT := 2.0

var sensor: SensorCamera
@export var color := Color(0.93, 0.93, 0.93)
@export var edge := Color(0.05, 0.05, 0.05, 0.95)

var _wait := 0.0
var _dark: Array[Rect2] = []
var _light: Array[Rect2] = []


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(delta: float) -> void:
	_wait -= delta
	if _wait <= 0.0:
		_wait = 1.0 / 15.0
		queue_redraw()


# --- Pieces (in the 720 lines) ------------------------------------------------------------------------------

func _bar(x: float, y: float, w: float, h: float) -> void:
	_dark.append(Rect2(x - 1.0, y - 1.0, w + 2.0, h + 2.0))
	_light.append(Rect2(x, y, w, h))


## at: the left end of the line of letters, in the middle of their height. Right-aligned if `to_left`.
func _write(at: Vector2, text: String, to_left := false) -> void:
	var x := at.x - (text.length() * ADVANCE - 4.0 if to_left else 0.0)
	for letter in text.to_upper():
		var rows: Array = LETTERS.get(letter, [])
		for row in rows.size():
			var bits: int = rows[row]
			var start := -1
			for column in 6:
				var on := column < 5 and bits & (16 >> column) != 0
				if on and start < 0:
					start = column
				elif not on and start >= 0:
					_bar(x + start * DOT, at.y + (row - 3.5) * DOT, (column - start) * DOT, DOT)
					start = -1
		x += ADVANCE


func _framed(at: Vector2, text: String, width := 0.0) -> void:
	var w := maxf(text.length() * ADVANCE + 4.0, width)
	_write(at + Vector2(w - text.length() * ADVANCE - 2.0 if width > 0.0 else 3.0, 0.0), text)
	_bar(at.x - 2.0, at.y - 11.0, w, 1.0)
	_bar(at.x - 2.0, at.y + 11.0, w, 1.0)
	_bar(at.x - 2.0, at.y - 11.0, 1.0, 22.0)
	_bar(at.x - 3.0 + w, at.y - 11.0, 1.0, 22.0)


# --- The whole ----------------------------------------------------------------------------------------------

func _draw() -> void:
	if sensor == null:
		return
	_dark.clear()
	_light.clear()
	var s := size.y / 720.0
	var w := size.x / s
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(s, s))
	_lay_out(w, sensor.place, sensor.get_symbol_data())
	for r in _dark:
		draw_rect(r, edge)
	for r in _light:
		draw_rect(r, color)


func _lay_out(w: float, place: Dictionary, data: Dictionary) -> void:
	var right := w - 18.0
	var mid := roundf(w * 0.5)
	if place.has("time"):
		var t := Time.get_datetime_dict_from_unix_time(int(place.time))
		_write(Vector2(18, 30), "%02d%s%d" % [t.day, MONTHS[t.month - 1], t.year])
		_write(Vector2(18, 50), "%02d:%02d:%02d" % [t.hour, t.minute, t.second])
		_write(Vector2(18, 70), "UTC+0.0")
	_framed(Vector2(194, 30), "AUTO" if data.get("auto", true) else "MAN")
	_framed(Vector2(mid - 14.0, 30), str(data.get("channel", "")))
	_write(Vector2(w - 398.0, 30), str(roundi(float(data.get("focal_mm", 0.0)))))
	_write(Vector2(w - 206.0, 30), str(data.get("polarity", "")))
	if place.has("range"):
		_framed(Vector2(w - 126.0, 30), str(roundi(float(place.range))), 112.0)
	# What the next narrower field of view would show
	var next := float(data.get("next_field", 0.0))
	if next > 0.02 and next < 0.9:
		for x in [-1.0, 1.0]:
			for y in [-1.0, 1.0]:
				var corner := Vector2(mid + x * w * 0.5 * next, 360.0 + y * 360.0 * next).round()
				_bar(corner.x - (9.0 if x > 0.0 else 0.0), corner.y, 9.0, 1.0)
				_bar(corner.x, corner.y - (6.0 if y > 0.0 else 0.0), 1.0, 6.0)
	# The turret's angles: tens of degrees
	if place.has("depression"):
		_scale_down(-float(place.depression))
		_scale_across(mid, float(place.get("relative_azimuth", 0.0)))
	if place.has("azimuth"):
		_north(Vector2(74, 138), deg_to_rad(-float(place.azimuth)))
	if place.has("latitude"):
		_write(Vector2(18, 650), "ACFT")
		_write(Vector2(32, 670), _angle(place.latitude, 2, "N", "S"))
		_write(Vector2(18, 690), _angle(place.longitude, 3, "E", "W"))
		_write(Vector2(240, 670), "%03d*" % (roundi(float(place.get("heading", 0.0))) % 360))
		_write(Vector2(226, 690), "%dFT" % roundi(float(place.get("height", 0.0)) / 0.3048))
	if place.has("target_latitude"):
		_write(Vector2(right, 650), "TGT", true)
		_write(Vector2(right, 670), _angle(place.target_latitude, 2, "N", "S"), true)
		_write(Vector2(right, 690), _angle(place.target_longitude, 3, "E", "W"), true)
		_write(Vector2(w - 350.0, 670), "%03d*" % (roundi(float(place.get("azimuth", 0.0))) % 360))
		_write(Vector2(w - 350.0, 690), "%.1fKM" % (float(place.range) * 0.001))
		_write(Vector2(w - 238.0, 690), "LOS")
		_write(Vector2(w - 510.0, 690), "%dFT" % roundi(float(place.target_height) / 0.3048))
	# Reticle: four T, open in the middle
	for side in [-1.0, 1.0]:
		_bar(mid - 13.0, 359.0 + side * 33.0, 26.0, 1.0)
		_bar(mid, 359.0 + (side * 33.0 if side < 0.0 else 14.0), 1.0, 19.0)
		_bar(mid + side * 33.0, 346.0, 1.0, 26.0)
		_bar(mid + (side * 33.0 if side < 0.0 else 16.0), 359.0, 17.0, 1.0)


## 54:46.87N
func _angle(degrees: float, digits: int, plus: String, minus: String) -> String:
	var a := absf(degrees)
	var whole := int(a)
	var minutes := (a - whole) * 60.0
	if minutes >= 59.995:
		whole += 1
		minutes = 0.0
	return "%0*d:%05.2f%s" % [digits, whole, minutes, plus if degrees >= 0.0 else minus]


func _scale_down(elevation: float) -> void:
	var tens := elevation / 10.0
	var first := clampi(roundi(tens) + 1, -7, 2)
	for i in 4:
		var y := 272.0 + i * 80.0
		var label := first - i
		if i > 0:
			_write(Vector2(36, y), "%s%02d-" % ["-" if label < 0 else " ", absi(label)])
		if i < 3:
			_bar(82, y + 40.0, 4, 2)
	var mark := clampf(272.0 + (first - tens) * 80.0, 272.0, 512.0)
	_bar(24, mark, 8, 2)
	_bar(95, mark, 8, 2)


func _scale_across(mid: float, azimuth: float) -> void:
	var tens := azimuth / 10.0
	var first := floori(tens) - 2
	var x0 := mid - (tens - first) * 80.0
	for i in 5:
		var x := x0 + i * 80.0
		_bar(x, 642, 2, 7)
		_write(Vector2(x - 12.0, 661), "%02d" % posmod(first + i, 36))
		if i < 4:
			_bar(x + 40.0, 642, 2, 3)
	_bar(mid - 1.0, 631, 2, 8)
	_bar(mid - 1.0, 671, 2, 8)


func _north(at: Vector2, angle: float) -> void:
	var along := Vector2(sin(angle), -cos(angle))
	var across := Vector2(-along.y, along.x)
	_write(at + Vector2(-5, 0), "N")
	for part: Array in [[-38.0, -16.0], [14.0, 34.0]]:
		var a: Vector2 = at + along * part[0]
		var b: Vector2 = at + along * part[1]
		draw_line(a, b, edge, 5.0)
		draw_line(a, b, color, 2.5)
	var tip := at + along * 36.0
	for side in [-1.0, 1.0]:
		draw_line(tip, tip - along * 11.0 + across * side * 8.0, edge, 4.5)
		draw_line(tip, tip - along * 11.0 + across * side * 8.0, color, 2.0)
