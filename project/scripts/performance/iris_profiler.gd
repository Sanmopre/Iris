class_name IrisProfiler
extends RefCounted
## Where the main thread's time goes: a tree of zones per frame, for the performance test (IrisPerformanceTest).
##
## Code marks what it wants to see by name:
##
##   IrisProfiler.begin(&"Entities: dead reckoning")
##   ...
##   IrisProfiler.end()
##
## Zones nest. Every begin() needs its end() on all ways out of a function: mark at the call, or around a part without
## `return` or `await`. The text before the colon is the part of Iris the zone counts for. While no test runs (`on` is
## false) both calls return at once.
##
## Nodes need no zones: IrisFrameProfiler times every `_process` by itself. Zones say what happens inside one.


class Zone:
	var name: StringName
	var children := {}  # StringName -> Zone
	var usec := 0  # in this frame, what happened inside included
	var calls := 0

	func child(zone_name: StringName) -> Zone:
		var c: Zone = children.get(zone_name)
		if c == null:
			c = Zone.new()
			c.name = zone_name
			children[zone_name] = c
		return c


## Whether zones are recorded. Changed between frames only (IrisFrameProfiler).
static var on := false
## Milestones of the start: name -> milliseconds since the engine started.
static var milestones := {}

static var _open: Array[Zone] = []
static var _since: PackedInt64Array = []
## Zones since the last node was timed: they belong to the node that is being timed now.
static var _pending := Zone.new()
static var _any_pending := false
## While a timeline is recorded: [name, depth, from (usec), to (usec)] of every zone.
static var _spans: Array = []
static var _record_spans := false


static func begin(zone: StringName) -> void:
	if not on:
		return
	_any_pending = true
	_open.append((_pending if _open.is_empty() else _open[-1]).child(zone))
	_since.append(Time.get_ticks_usec())


static func end() -> void:
	if not on or _open.is_empty():
		return
	var now := Time.get_ticks_usec()
	var zone: Zone = _open.pop_back()
	var from := _since[-1]
	_since.resize(_since.size() - 1)
	zone.usec += now - from
	zone.calls += 1
	if _record_spans and now - from >= 20:
		_spans.append([zone.name, _open.size() + 1, from, now])


## Notes when something of the start happened (once per name).
static func milestone(what: String) -> void:
	if not milestones.has(what):
		milestones[what] = Time.get_ticks_usec() / 1000.0
