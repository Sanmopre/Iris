class_name IrisChannelSettings
extends RefCounted
## What this computer is in a scene shown on several (channel_configuration.yaml: multiChannel, IrisChannels). The same file goes
## on every computer; `Iris -- --channel=<name>` says which of its channels a computer shows, and --main-address=<address>
## where the main one is.

enum Role {
	ALONE, ## the scene is on this computer only
	MAIN, ## the others show what this one shows
	CHANNEL, ## follows the main computer
}

const DEFAULT_PORT := 47810

var role := Role.ALONE
## This computer's channel.
var name := ""
var main_address := "127.0.0.1"
var port := DEFAULT_PORT
var frame_lock := true
## Seconds the others wait for a computer that is late, before they go on without it.
var longest_wait := 0.25
## Channel name -> {orientation: Vector3 (yaw, pitch, roll), fov: Dictionary or null}
var channels := {}


static func read(config: Dictionary) -> IrisChannelSettings:
	var out := IrisChannelSettings.new()
	var given: Variant = config.get("multiChannel")
	var values: Dictionary = given if given is Dictionary else {}
	var named = IrisSpeedTest.option("--channel")
	if not named and str(values.get("enabled", "false")).to_lower() not in ["true", "1", "yes", "on"]:
		return out
	var list = values.get("channels")
	for entry in (list if list is Array else []):
		if entry is Dictionary and entry.has("name"):
			out.channels[str(entry.name)] = {"orientation": _orientation(entry.get("orientation")), "fov": _fov(entry.get("fov"))}
	var main := str(values.get("main", "")).strip_edges()
	if main.is_empty():
		main = str(out.channels.keys()[0]) if not out.channels.is_empty() else "main"
	out.name = str(named if named else values.get("channel", "")).strip_edges()
	if out.name.is_empty():
		out.name = main
	if RegEx.create_from_string("^[A-Za-z][A-Za-z0-9_]*$").search(out.name) == null:
		push_error("IrisChannels: '%s' is no name for a channel (letters, digits and _): Iris runs alone" % out.name)
		return out
	out.role = Role.MAIN if out.name == main else Role.CHANNEL
	var address = IrisSpeedTest.option("--main-address")
	out.main_address = str(address if address else values.get("mainAddress", out.main_address)).strip_edges()
	out.port = clampi(int(str(values.get("port", out.port))), 1, 65535)
	out.frame_lock = str(values.get("frameLock", "true")).to_lower() in ["true", "1", "yes", "on"]
	out.longest_wait = clampf(float(str(values.get("longestWaitMilliseconds", out.longest_wait * 1000.0))) / 1000.0, 0.0, 10.0)
	return out


## The bus this computer publishes its own objects on. Those of a channel are apart, so that a host finds one control
## object, the main one.
func publish_bus(bus: String) -> String:
	return "%s_%s" % [bus, name] if role == Role.CHANNEL else bus


static func _orientation(v: Variant) -> Vector3:
	var d: Dictionary = v if v is Dictionary else {}
	return Vector3(float(str(d.get("yaw", 0.0))), float(str(d.get("pitch", 0.0))), float(str(d.get("roll", 0.0))))


static func _fov(v: Variant) -> Variant:
	if not v is Dictionary:
		return null
	var out := {}
	for edge in ["left", "right", "bottom", "top"]:
		out[edge] = float(str(v.get(edge, 0.0)))
	return out
