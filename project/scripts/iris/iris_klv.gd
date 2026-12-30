class_name IrisKlv
extends RefCounted
## Camera metadata of a video frame as a KLV packet: the UAS Datalink Local Set of MISB ST 0601 (SMPTE 336M), which
## players and mapping tools for drone video read. IrisStreaming sends one with every frame of an MPEG-TS stream.
##
## Two steps, because the picture is captured one frame after it was drawn:
## - sample(): where the camera was when the picture was drawn, in ECEF, so the floating origin may move after it;
## - describe(): the sample as items ({name: value}, degrees and metres, see ITEMS), with where the picture's centre and
##   corners meet the loaded terrain;
## and encode() / decode() turn items into a packet and back.
##
## Heights are above the WGS84 ellipsoid (tags 75 and 78), as everywhere in Iris. The tags for heights above mean sea level
## (15, 25) stay out: Iris has no geoid model.

## The Universal Label of the UAS Datalink Local Set.
const KEY := [0x06, 0x0E, 0x2B, 0x34, 0x02, 0x0B, 0x01, 0x01, 0x0E, 0x01, 0x03, 0x01, 0x01, 0x00, 0x00, 0x00]
## Version of ST 0601 the packets follow (tag 65).
const VERSION := 19
## Longest line of sight searched for terrain (m).
const MAX_RANGE := 200000.0

enum Kind { TEXT, UNSIGNED, SIGNED }
## name -> [tag, kind, bytes, range]. UNSIGNED: range = [min, max] over the whole integer range. SIGNED: range = the
## largest value, the most negative integer means "out of range". In the order they are sent.
const ITEMS := {
	"timestamp": [2, Kind.UNSIGNED, 8, null], # Unix time, microseconds: when the picture was drawn
	"platformHeading": [5, Kind.UNSIGNED, 2, [0.0, 360.0]],
	"platformPitch": [6, Kind.SIGNED, 2, 20.0],
	"platformRoll": [7, Kind.SIGNED, 2, 50.0],
	"platform": [10, Kind.TEXT, 127, null],
	"sensor": [11, Kind.TEXT, 127, null],
	"coordinateSystem": [12, Kind.TEXT, 127, null],
	"latitude": [13, Kind.SIGNED, 4, 90.0],
	"longitude": [14, Kind.SIGNED, 4, 180.0],
	"horizontalFov": [16, Kind.UNSIGNED, 2, [0.0, 180.0]],
	"verticalFov": [17, Kind.UNSIGNED, 2, [0.0, 180.0]],
	"relativeAzimuth": [18, Kind.UNSIGNED, 4, [0.0, 360.0]], # the line of sight, from the platform's axes
	"relativeElevation": [19, Kind.SIGNED, 4, 180.0],
	"relativeRoll": [20, Kind.UNSIGNED, 4, [0.0, 360.0]],
	"slantRange": [21, Kind.UNSIGNED, 4, [0.0, 5000000.0]],
	"targetWidth": [22, Kind.UNSIGNED, 2, [0.0, 10000.0]], # what the picture is wide at its centre
	"centerLatitude": [23, Kind.SIGNED, 4, 90.0],
	"centerLongitude": [24, Kind.SIGNED, 4, 180.0],
	"callSign": [59, Kind.TEXT, 127, null],
	"version": [65, Kind.UNSIGNED, 1, null],
	"ellipsoidHeight": [75, Kind.UNSIGNED, 2, [-900.0, 19000.0]],
	"centerEllipsoidHeight": [78, Kind.UNSIGNED, 2, [-900.0, 19000.0]],
	"cornerLatitude1": [82, Kind.SIGNED, 4, 90.0], # upper left, then clockwise
	"cornerLongitude1": [83, Kind.SIGNED, 4, 180.0],
	"cornerLatitude2": [84, Kind.SIGNED, 4, 90.0],
	"cornerLongitude2": [85, Kind.SIGNED, 4, 180.0],
	"cornerLatitude3": [86, Kind.SIGNED, 4, 90.0],
	"cornerLongitude3": [87, Kind.SIGNED, 4, 180.0],
	"cornerLatitude4": [88, Kind.SIGNED, 4, 90.0],
	"cornerLongitude4": [89, Kind.SIGNED, 4, 180.0],
	"platformPitchFull": [90, Kind.SIGNED, 4, 90.0], # instead of tags 6 and 7 where those do not reach
	"platformRollFull": [91, Kind.SIGNED, 4, 90.0],
}
const CORNERS := [Vector2(-1, 1), Vector2(1, 1), Vector2(1, -1), Vector2(-1, -1)]


# ---------------------------------------------------------------------------------------------------- the camera

## What a camera sees now ({} when it cannot say where it is). `view`: the IgView it belongs to, or null. `aspect`: width /
## height of the picture when it is not the camera's viewport's (0: it is).
static func sample(camera: Camera3D, view: IgView = null, aspect := 0.0) -> Dictionary:
	if camera == null or not camera.is_inside_tree() or not camera.get(&"latitude") is float:
		return {}
	var georef := camera.get(&"georeference") as CesiumGeoreference
	if georef == null:
		return {}
	var to_ecef := georef.get_tx_engine_to_ecef().basis.orthonormalized()
	var basis := to_ecef * camera.global_transform.basis.orthonormalized()
	# Tangents of the picture's edges from the camera's axis: any frustum, off-axis ones too
	var p := camera.get_camera_projection()
	var centre := Vector2(p.z.x / p.x.x, p.z.y / p.y.y)
	var half := Vector2(1.0 / p.x.x, 1.0 / p.y.y)
	if aspect > 0.0:
		if camera.keep_aspect == Camera3D.KEEP_HEIGHT:
			half.x = half.y * aspect
		else:
			half.y = half.x / aspect
	var s := {
		"time": Time.get_unix_time_from_system(),
		"lla": PackedFloat64Array([camera.get(&"latitude"), camera.get(&"longitude"), camera.get(&"height")]),
		"right": basis.x, "up": basis.y, "forward": -basis.z,
		"centre": centre, "half": half,
		"sensor": "EO", "platform": "Iris", "callSign": "", "body": [],
	}
	if view != null:
		if view.sensor_kind == IgView.Sensor.IR:
			s.sensor = "IR"
		var entity := view.entity
		if view.kind != IgView.Kind.FREE and entity != null and is_instance_valid(entity):
			s.body = entity.body_axes_ecef()
			s.platform = entity.model if not entity.model.is_empty() else entity.get_sen_class().get_slice(".", 1)
			s.callSign = entity.display_name
	return s


## The items of a sample (see ITEMS). `terrain`: where the lines of sight are cut with the ground (null: without the
## picture's centre and corners).
static func describe(s: Dictionary, terrain: HatHotService = null) -> Dictionary:
	var lla: PackedFloat64Array = s.lla
	var level := _level(lla)
	var centre: Vector2 = s.centre
	var half: Vector2 = s.half
	var los := _ray(s, Vector2.ZERO)
	# A camera on no entity: its platform is level and faces north, so the relative angles are the true ones
	var attached: bool = not s.body.is_empty()
	var body: Array = s.body if attached else level
	var platform := _angles(body[0], body[1], level[0], level[1], level[2])
	var sensor := _angles(los, s.right, body[0], body[1], body[2])
	var fov := Vector2(_span(centre.x, half.x), _span(centre.y, half.y))
	var items := {
		"timestamp": int(float(s.time) * 1e6), "version": VERSION,
		"platform": s.platform, "callSign": s.callSign, "sensor": s.sensor, "coordinateSystem": "Geodetic WGS84",
		"platformHeading": platform.x,
		"latitude": lla[0], "longitude": lla[1], "ellipsoidHeight": lla[2],
		"horizontalFov": fov.x, "verticalFov": fov.y,
		"relativeAzimuth": sensor.x, "relativeElevation": sensor.y, "relativeRoll": fposmod(sensor.z, 360.0),
	}
	if absf(platform.y) <= 20.0 and absf(platform.z) <= 50.0:
		items.platformPitch = platform.y
		items.platformRoll = platform.z
	else:
		items.platformPitchFull = platform.y
		items.platformRollFull = platform.z
	if terrain == null or terrain.georeference == null:
		return items
	var e := CesiumGeoreference.lla_to_ecef(lla[0], lla[1], lla[2])
	var hit := _ground(terrain, e, los)
	if hit.is_empty():
		return items
	items.slantRange = hit.range
	items.targetWidth = 2.0 * half.x / Vector3(centre.x, centre.y, 1.0).length() * hit.range
	items.centerLatitude = hit.lla[0]
	items.centerLongitude = hit.lla[1]
	items.centerEllipsoidHeight = hit.lla[2]
	var corners := {}
	for i in 4:
		var corner := _ground(terrain, e, _ray(s, CORNERS[i]))
		if corner.is_empty():
			return items # one looks past the ground: there is no footprint
		corners["cornerLatitude%d" % (i + 1)] = corner.lla[0]
		corners["cornerLongitude%d" % (i + 1)] = corner.lla[1]
	items.merge(corners)
	return items


## True heading, pitch and roll (degrees) of a sample's camera.
static func attitude(s: Dictionary) -> Vector3:
	var level := _level(s.lla)
	return _angles(s.forward, s.right, level[0], level[1], level[2])


## North, east and down (ECEF) at a latitude and longitude.
static func _level(lla: PackedFloat64Array) -> Array[Vector3]:
	var lat := deg_to_rad(lla[0])
	var lon := deg_to_rad(lla[1])
	return [Vector3(-sin(lat) * cos(lon), -sin(lat) * sin(lon), cos(lat)), Vector3(-sin(lon), cos(lon), 0.0),
			Vector3(-cos(lat) * cos(lon), -cos(lat) * sin(lon), -sin(lat))]


## Direction (ECEF) through a point of the picture: -1..1 from left to right and from bottom to top.
static func _ray(s: Dictionary, at: Vector2) -> Vector3:
	var t: Vector2 = s.centre + at * s.half
	return (s.forward + s.right * t.x + s.up * t.y).normalized()


## Angle (degrees) between the edges centre - half and centre + half.
static func _span(centre: float, half: float) -> float:
	return rad_to_deg(atan(centre + half) - atan(centre - half))


## Heading (0..360), pitch and roll (degrees) of something that points `forward` with its right side `right`, in the
## frame of three axes: ahead, to the right, down.
static func _angles(forward: Vector3, right: Vector3, x: Vector3, y: Vector3, z: Vector3) -> Vector3:
	var f := Vector3(forward.dot(x), forward.dot(y), forward.dot(z))
	var yaw := atan2(f.y, f.x) if Vector2(f.x, f.y).length_squared() > 1e-12 else 0.0
	var pitch := asin(clampf(-f.z, -1.0, 1.0))
	# The right and down sides without roll
	var level := Vector3(-sin(yaw), cos(yaw), 0.0)
	var down := Vector3(sin(pitch) * cos(yaw), sin(pitch) * sin(yaw), cos(pitch))
	var r := Vector3(right.dot(x), right.dot(y), right.dot(z))
	return Vector3(fposmod(rad_to_deg(yaw), 360.0), rad_to_deg(pitch), rad_to_deg(atan2(r.dot(down), r.dot(level))))


## Where a line of sight meets the loaded terrain: {range, lla}, or {}.
static func _ground(terrain: HatHotService, e: PackedFloat64Array, direction: Vector3) -> Dictionary:
	var from := terrain._ecef_to_engine(e)
	var to := terrain._ecef_to_engine(PackedFloat64Array([e[0] + direction.x * MAX_RANGE, e[1] + direction.y * MAX_RANGE,
			e[2] + direction.z * MAX_RANGE]))
	var hit := terrain.raycast_terrain(from, to)
	if hit.is_empty():
		return {}
	var p := terrain._engine_to_ecef(hit.position)
	return {"range": from.distance_to(hit.position), "lla": CesiumGeoreference.ecef_to_lla(p[0], p[1], p[2])}


# ---------------------------------------------------------------------------------------------------- the packet

## Items as an ST 0601 packet. Unknown names and empty texts are left out.
static func encode(items: Dictionary) -> PackedByteArray:
	var body := PackedByteArray()
	for item_name in ITEMS:
		if not items.has(item_name):
			continue
		var value := _value_bytes(ITEMS[item_name], items[item_name])
		if value.is_empty():
			continue
		body.append(ITEMS[item_name][0])
		body.append(value.size()) # < 128: BER short form
		body.append_array(value)
	var packet := PackedByteArray(KEY)
	packet.append_array(_ber(body.size() + 4)) # with the checksum
	packet.append_array(body)
	packet.append_array([1, 2]) # the checksum covers its own tag and length
	var sum := _checksum(packet, packet.size())
	packet.append(sum >> 8)
	packet.append(sum & 0xFF)
	return packet


## The items of a packet encode() made, or {} if it is damaged. Signed values out of range come as NAN.
static func decode(packet: PackedByteArray) -> Dictionary:
	if packet.size() < 22 or packet.slice(0, 16) != PackedByteArray(KEY):
		return {}
	var at := 17
	var length := packet[16]
	if length & 0x80:
		length = 0
		for i in packet[16] & 0x7F:
			length = length << 8 | packet[at]
			at += 1
	if at + length != packet.size() or _checksum(packet, packet.size() - 2) != packet[-2] << 8 | packet[-1]:
		return {}
	var names := {}
	for item_name in ITEMS:
		names[ITEMS[item_name][0]] = item_name
	var items := {}
	while at + 2 <= packet.size():
		var tag := packet[at]
		var size := packet[at + 1]
		if names.has(tag):
			items[names[tag]] = _value_of(ITEMS[names[tag]], packet.slice(at + 2, at + 2 + size))
		at += 2 + size
	return items


static func _value_bytes(item: Array, value: Variant) -> PackedByteArray:
	if item[1] == Kind.TEXT:
		var text := str(value)
		while text.to_utf8_buffer().size() > item[2]:
			text = text.left(-1)
		return text.to_utf8_buffer()
	var bits: int = item[2] * 8
	var n := 0
	if item[1] == Kind.SIGNED:
		var top := (1 << (bits - 1)) - 1
		var v := float(value) / float(item[3])
		n = roundi(v * top) if absf(v) <= 1.0 else -top - 1
	elif item[3] == null:
		n = int(value)
	else:
		var top := (1 << bits) - 1
		n = clampi(roundi((float(value) - item[3][0]) / (item[3][1] - item[3][0]) * top), 0, top)
	var out := PackedByteArray()
	for i in item[2]:
		out.append((n >> (bits - 8 * (i + 1))) & 0xFF)
	return out


static func _value_of(item: Array, bytes: PackedByteArray) -> Variant:
	if item[1] == Kind.TEXT:
		return bytes.get_string_from_utf8()
	var n := 0
	for b in bytes:
		n = n << 8 | b
	if item[3] == null:
		return n
	var bits := bytes.size() * 8
	if item[1] == Kind.UNSIGNED:
		return item[3][0] + float(n) / ((1 << bits) - 1) * (item[3][1] - item[3][0])
	if n >> (bits - 1):
		n -= 1 << bits
	return NAN if n == -(1 << (bits - 1)) else float(n) / ((1 << (bits - 1)) - 1) * item[3]


static func _ber(length: int) -> PackedByteArray:
	if length < 128:
		return PackedByteArray([length])
	if length < 256:
		return PackedByteArray([0x81, length])
	return PackedByteArray([0x82, length >> 8, length & 0xFF])


## ST 0601's running 16 bit sum of the first `count` bytes.
static func _checksum(bytes: PackedByteArray, count: int) -> int:
	var sum := 0
	for i in count:
		sum += bytes[i] << 8 if i % 2 == 0 else bytes[i]
	return sum & 0xFFFF
