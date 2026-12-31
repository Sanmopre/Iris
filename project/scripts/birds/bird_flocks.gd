class_name BirdFlocks
## What the birds do: on the ground and up again together (Ground), sailing in circles (Soarers), in a V across the sky (Passage), swifts
## that race between the roofs (Swifts), clouds of starlings at dusk (Swarm), storks on a church (Nest).

const NO_PLACE := -1e6


## The way of the leader of a flock around now, so that each bird finds its own place on it: those in front are a little ahead on the same
## way, those behind follow it, and a turn runs through the flock.
class Way:
	const STEPS := 14
	var first := 0.0
	var step := 0.1
	var at := PackedVector3Array()
	var speed := PackedVector3Array() # m/s
	var pull := PackedFloat32Array() # sideways, to the right (m/s2)

	func _init(leader: Callable, time: float, around: float) -> void:
		step = maxf(around, 0.2) * 2.0 / (STEPS - 3)
		first = time - around - step
		for i in STEPS:
			at.append(leader.call(first + i * step))
		speed.resize(STEPS)
		pull.resize(STEPS)
		for i in range(1, STEPS - 1):
			speed[i] = (at[i + 1] - at[i - 1]) / (2.0 * step)
			var turn := (at[i + 1] + at[i - 1] - at[i] * 2.0) / (step * step)
			var v := speed[i]
			pull[i] = (turn.z * v.x - turn.x * v.z) / maxf(sqrt(v.x * v.x + v.z * v.z), 1.0)

	## [place, velocity, bank] of a bird that is `offset` (right, up, ahead) from the leader at this time.
	func follow(time: float, offset: Vector3) -> Array:
		var fast := maxf(speed[STEPS / 2].length(), 2.0)
		var u := clampf((time + offset.z / fast - first) / step, 1.0, STEPS - 2.001)
		var i := int(u)
		u -= i
		var p := at[i].cubic_interpolate(at[i + 1], at[i - 1], at[mini(i + 2, STEPS - 1)], u)
		var v := speed[i].lerp(speed[i + 1], u)
		var flat := maxf(sqrt(v.x * v.x + v.z * v.z), 0.01)
		p.x += -v.z / flat * offset.x
		p.z += v.x / flat * offset.x
		p.y += offset.y
		return [p, v, clampf(-atan(lerpf(pull[i], pull[i + 1], u) / 9.81), -1.15, 1.15)]


## How a bird of this kind beats its wings: [where in the beat, how far]. It rows for a while and glides for a while (KINDS: "glide").
static func wingbeat(kind: Dictionary, time: float, own: float) -> Vector2:
	var often: float = kind.beat * (0.93 + 0.14 * own)
	var rests := 0.0
	if kind.glide > 0.0:
		var turn := fposmod(time / float(kind.bout) * (0.85 + 0.3 * own) + own * 11.0, 1.0)
		var edge: float = 0.12 / kind.bout
		rests = smoothstep(1.0 - kind.glide - edge, 1.0 - kind.glide, turn) * (1.0 - smoothstep(1.0 - edge, 1.0, turn))
	return Vector2(fposmod(time * often + own, 1.0) * TAU, kind.flap * (1.0 - rests))


## A flock that feeds on the ground, takes off together, flies some rounds over the roofs and comes down again, there or at another open
## place nearby.
class Ground:
	extends BirdGroup
	const OPEN := 6.0 # metres around a place on the ground that must be free
	var survey: BirdSurvey
	var spots: Array[Vector3] = [] # where it comes down
	var normals: Array[Vector3] = []
	var outline := PackedVector2Array() # it comes down only inside, if there is one
	var _tries := 0
	var _seats: Array[Vector2i] = []
	var _probes: Array[GroundHeight] = []
	var _kind := {}
	var _time := 0.0 # of the flight that _leader() is asked for
	var _from := Vector3.ZERO
	var _to := Vector3.ZERO
	var _round := 0

	func _init(owner: Birds, species_name: String, ref_name: String, lat: float, lon: float, height: float, how_many: int) -> void:
		super(owner, species_name, ref_name, lat, lon, height)
		_kind = Birds.KINDS[species]
		count = how_many
		radius = 100.0
		survey = BirdSurvey.new(self, 9, 18.0)
		# Everyone has a seat of its own in a loose grid, on the ground and in the air
		var side := int(ceilf(sqrt(count * 1.9)))
		for k in side * side:
			_seats.append(Vector2i(k % side, k / side) - Vector2i(side, side) / 2)
		var order := {}
		for s in _seats:
			order[s] = Vector2(s).length() / side + 0.7 * chance(s.x * 97 + s.y, 3)
		_seats.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return order[a] < order[b])
		_seats.resize(count)
		for i in count:
			var probe := GroundHeight.new()
			probe.step = 0.5
			_probes.append(probe)

	func prepare() -> void:
		if not survey.done or _tries >= 40 or spots.size() >= 3:
			return
		# An open place: as high as what is around it, and nothing that cars or water need
		for attempt in 2:
			var p := Vector2(chance(_tries, 1) - 0.5, chance(_tries, 2) - 0.5) * 110.0
			_tries += 1
			if not outline.is_empty() and not Geometry2D.is_point_in_polygon(p, outline):
				continue
			var hit := BirdSurvey.look(self, p)
			if is_nan(hit.y) or hit.surface in ["water", "asphalt", "road_paint", "roof_tile", "solar_panel", "glass", "wetland", "metal_sheet", "vegetation"] or (survey.built > 0.1 and hit.y > survey.lowest() + 3.0): # (the last: a flat roof)
				continue
			var heights := PackedFloat32Array()
			for k in 8:
				var q := p + Vector2.from_angle(k * TAU / 8.0) * (OPEN if k % 2 == 0 else OPEN * 0.5)
				heights.append(BirdSurvey.look(self, q).y - hit.y)
			var level := true
			for y in heights:
				level = level and absf(y) < 1.2 # (NAN: no)
			if level:
				var slope := Vector3((heights[4] - heights[0]) / (2.0 * OPEN), 1.0, (heights[6] - heights[2]) / (2.0 * OPEN)).normalized()
				spots.append(Vector3(p.x, hit.y, p.y))
				normals.append(slope)
				break

	func reach() -> float:
		return super() if not spots.is_empty() else 0.0

	## Where the flock is on the ground in this round: at one of the places that it can reach in one flight from the first.
	func _spot_of(round_: int) -> int:
		var k := int(chance(round_, 14) * spots.size())
		return k if spots[0].distance_to(spots[k]) < float(_kind.speed) * float(_kind.away) * 0.16 else 0

	func _leader(t: float) -> Vector3:
		var s := clampf(t / _time, 0.0, 1.0)
		var out := smoothstep(0.0, 0.3, s) * (1.0 - smoothstep(0.72, 1.0, s))
		var wide := minf(float(_kind.wide) * (0.75 + 0.5 * chance(_round, 5)), float(_kind.speed) * _time * 0.16)
		var side := 1.0 if chance(_round, 6) < 0.5 else -1.0
		var a := chance(_round, 7) * TAU + side * t * float(_kind.speed) / wide
		var at := _from.lerp(_to, smoothstep(0.1, 0.9, s))
		at.x += out * wide * (cos(a) + 0.38 * sin(t * 0.31 + _round))
		at.z += out * wide * (sin(a) + 0.38 * cos(t * 0.27 + _round * 2.0))
		var climb := clampf(3.6 / _time, 0.12, 0.3)
		var rise := smoothstep(0.0, climb, s) * (1.0 - smoothstep(1.0 - climb * 1.2, 1.0, s))
		var clear := survey.top(at.x, at.z)
		at.y = lerpf(at.y, maxf(clear, at.y) + float(_kind.high) * (0.7 + 0.6 * chance(_round, 8)) + 2.5 * sin(t * 0.4 + _round), rise)
		return at

	func place(time: float, sun: float, _month: int) -> void:
		drift = Vector3.ZERO
		if spots.is_empty():
			return
		var stays: float = _kind.stays * (0.7 + 0.6 * chance(0, 11))
		_time = _kind.away * (0.8 + 0.4 * chance(0, 12))
		var cycle := stays + _time
		var t := time + chance(0, 13) * cycle
		_round = int(floorf(t / cycle))
		t -= _round * cycle
		var here := _spot_of(_round)
		var there := _spot_of(_round + 1)
		_from = spots[here]
		_to = spots[there]
		var lift := t - stays # > 0: in the air
		var apart: float = _kind.apart
		var way: Way = null
		var deep := sqrt(count * 1.9) * apart * 0.7
		var turned := 0.0
		var ahead_off := Vector3.FORWARD # which way they go up, and come down
		var ahead_on := Vector3.FORWARD
		if lift > -0.1:
			# The seats lie in the air as they lay on the ground, and turn until they lie so again where the flock comes down
			var off := _leader(1.8) - _leader(1.2)
			var on := _leader(_time - 1.2) - _leader(_time - 1.8)
			ahead_off = Vector3(off.x, 0.0, off.z).normalized()
			ahead_on = Vector3(on.x, 0.0, on.z).normalized()
			turned = lerp_angle(atan2(off.x, -off.z), atan2(on.x, -on.z), smoothstep(0.1, 0.9, lift / _time))
			way = Way.new(_leader, lift, minf(deep / float(_kind.speed) + 0.3, 3.0))
		for i in awake(sun):
			var own := chance(i, 15)
			var seat := Vector3((_seats[i].x + 0.5 * (chance(i, 16) - 0.5)) * apart, 0.0, (_seats[i].y + 0.5 * (chance(i, 17) - 0.5)) * apart)
			# Those in front go up first and come down first, so nobody has to pass another one
			var leaves := 0.15 + 0.1 * own + 0.9 * (0.5 - seat.dot(ahead_off) / deep * 0.35)
			var lands := _time - 0.2 + 0.1 * own - 0.9 * (0.5 + seat.dot(ahead_on) / deep * 0.35)
			var up := clampf((lift - leaves) / 2.4, 0.0, 1.0)
			var down := clampf((lands - lift) / 2.6, 0.0, 1.0)
			var air := minf(up * up * (3.0 - 2.0 * up), down * down * (3.0 - 2.0 * down))
			if air <= 0.0:
				var landed := lift > leaves
				_on_ground(i, _to if landed else _from, normals[there if landed else here], seat, time, own, minf(leaves - lift, 60.0) if not landed else 60.0)
				continue
			var from := _feed(i, seat, time, own, 0.0)
			var foot := _from if lift < _time * 0.5 else _to
			var g := foot + Vector3(from[0].x, _height(i, foot, normals[here if lift < _time * 0.5 else there], from[0]), from[0].z)
			var in_air := seat.rotated(Vector3.UP, turned)
			var f: Array = way.follow(lift, Vector3(in_air.x + 0.3 * apart * sin(time * 0.9 + own * 40.0), (chance(i, 18) - 0.5) * minf(count * 0.12, 3.5) * apart + 0.3 * apart * sin(time * 1.1 + own * 60.0), -in_air.z))
			var at := g.lerp(f[0], air)
			var rising := lift - leaves < lands - lift
			var rate := (1.0 if rising else -1.0) * (6.0 * up * (1.0 - up) / 2.4 if rising else 6.0 * down * (1.0 - down) / 2.6)
			var v: Vector3 = f[1] * air + (f[0] - g) * rate
			if v.length_squared() < 1.0:
				v = v + (from[1] as Vector3) * (1.0 - air) * 1.5
			var beat := BirdFlocks.wingbeat(_kind, time, own)
			var effort := 1.0 - air # it rows hard to get up, and to brake
			fly(at, v, float(f[2]) * air, beat.x + effort * TAU * 0.5, lerpf(beat.y, 1.05, minf(effort * 2.0, 1.0)), 0.0, own, 0.5 * effort)

	## What a bird does on the ground: [place beside the middle, where it looks, step, walks, pecks]
	func _feed(i: int, seat: Vector3, time: float, own: float, still: float) -> Array:
		var period: float = _kind.pause * (0.7 + 0.8 * own)
		var k := int(floorf(time / period + own * 9.0))
		var t := (time / period + own * 9.0 - k) * period
		var room: float = _kind.apart * 0.36
		var a := Vector3(chance(i, k * 2 + 1000) - 0.5, 0.0, chance(i, k * 2 + 1001) - 0.5) * 2.0 * room
		var b := Vector3(chance(i, k * 2 + 1002) - 0.5, 0.0, chance(i, k * 2 + 1003) - 0.5) * 2.0 * room
		var way := b - a
		var takes := way.length() / float(_kind.walk)
		var on := clampf(t / maxf(takes, 0.01), 0.0, 1.0)
		var walks := 1.0 if on < 1.0 else 0.0
		var peck := 0.0
		if walks == 0.0 and own < 0.8 and still <= 0.0:
			peck = pow(maxf(sin((t - takes) * (3.2 + own * 2.0)), 0.0), 2.0) * float(sin((t - takes) * 0.9 + own * 30.0) > -0.3)
		return [seat + a + way * on, way, on * way.length() / float(_kind.step) * TAU, walks, peck]

	func _height(i: int, foot: Vector3, normal: Vector3, p: Vector3) -> float:
		var y := -(normal.x * p.x + normal.z * p.z) / maxf(normal.y, 0.3)
		var at := foot + Vector3(p.x, y, p.z)
		if at.distance_squared_to(eye) < 45.0 * 45.0 and node.is_inside_tree():
			var here := node.transform * at
			var above := node.transform.basis.y
			_probes[i].ask(here, above)
			if _probes[i].found:
				y += clampf(_probes[i].offset(here, above), -0.8, 0.8)
		return y

	func _on_ground(i: int, foot: Vector3, normal: Vector3, seat: Vector3, time: float, own: float, before: float) -> void:
		var f := _feed(i, seat, time, own, 1.0 if before < 0.8 else 0.0) # (they stop and look up before they go)
		var p: Vector3 = f[0]
		var hop := 0.0
		if _kind.hops and f[3] > 0.0:
			hop = absf(sin(f[2] * 0.5)) * 0.03
		var way: Vector3 = f[1]
		var facing := Basis(Vector3.UP, atan2(-way.x, -way.z))
		stand(foot + Vector3(p.x, _height(i, foot, normal, p) + hop, p.z), facing, f[2], 0.0 if _kind.hops else f[3], f[4], own)


## Birds that sail for themselves: gulls over the shore, storks in the warm air. Each has a height of its own, so they never meet.
class Soarers:
	extends BirdGroup
	var survey: BirdSurvey
	var _kind := {}

	func _init(owner: Birds, species_name: String, ref_name: String, lat: float, lon: float, height: float, how_many: int, wide: float) -> void:
		super(owner, species_name, ref_name, lat, lon, height)
		_kind = Birds.KINDS[species]
		count = how_many
		radius = wide + 60.0
		survey = BirdSurvey.new(self, 7, radius / 3.0)

	func place(time: float, sun: float, _month: int) -> void:
		var clear := survey.highest() if survey.found > 0 else 0.0
		for i in awake(sun):
			var own := chance(i, 1)
			var speed: float = _kind.speed * (0.9 + 0.2 * own)
			var side := 1.0 if chance(i, 2) < 0.5 else -1.0
			var r: float = _kind.wide * (0.6 + 0.8 * chance(i, 3))
			var wide := (radius - 60.0) * (0.3 + 0.7 * chance(i, 4))
			var wander := 0.32 * speed / wide # the middle of its circles goes round too
			var a := side * time * speed / r + own * 60.0
			var b := time * wander + chance(i, 5) * TAU
			var v := Vector3(-sin(a) * side, 0.0, cos(a) * side) * speed + Vector3(-sin(b), 0.0, cos(b)) * 0.32 * speed
			var swing := time * 0.11 + own * 40.0
			var at := Vector3(cos(b) * wide + cos(a) * r, clear + float(_kind.high) + i * 1.7 + 0.8 * sin(swing), sin(b) * wide + sin(a) * r)
			v.y = 0.8 * 0.11 * cos(swing)
			var beat := BirdFlocks.wingbeat(_kind, time, own)
			fly(at, v, -side * atan(speed * speed / (r * 9.81)), beat.x, beat.y, 0.06 + 0.05 * sin(time * 0.7 + own * 9.0), own)


## A flock that crosses the sky in a V, or a slanting line: geese and cranes from October to March, high up and southwards in autumn, northwards
## in spring; at other times gulls on the way to where they sleep.
class Passage:
	extends BirdGroup
	const EVERY := 210.0 # s between two of them
	var length := 0.0

	func _init(owner: Birds, ref_name: String, lat: float, lon: float, height: float, wide: float) -> void:
		super(owner, "goose", ref_name, lat, lon, height)
		radius = wide
		count = 1

	func reach() -> float:
		return birds.reach + radius

	static func kind_of(month: int, dice: float) -> String:
		if month >= 10 or month <= 3:
			return "goose" if dice < 0.45 else ("crane" if dice < 0.8 else "gull")
		return "gull"

	func place(time: float, sun: float, month: int) -> void:
		var t := time + chance(0, 1) * EVERY
		var k := int(floorf(t / EVERY))
		t -= k * EVERY
		species = kind_of(month, chance(k, 2))
		var kind: Dictionary = Birds.KINDS[species]
		var speed: float = kind.speed * 1.12
		count = int(9 + 24 * pow(chance(k, 3), 1.4)) if species != "gull" else 7 + int(8 * chance(k, 3))
		if sun < -4.0 and species == "gull": # geese and cranes travel by night too
			return
		var course := deg_to_rad(200.0 if month >= 8 or month == 1 else 25.0) + (chance(k, 4) - 0.5) * 0.7 # clockwise from north
		if species == "gull":
			course = chance(k, 4) * TAU
		var way := Vector3(sin(course), 0.0, -cos(course))
		var right := Vector3(-way.z, 0.0, way.x)
		var middle_at := right * (chance(k, 5) - 0.5) * radius * 1.1
		var high: float = (70.0 + 110.0 * chance(k, 6)) if species != "gull" else (45.0 + 45.0 * chance(k, 6))
		var s := (t - EVERY * 0.5) * speed
		if absf(s) > radius * 1.5 + 300.0:
			drift = Vector3.ZERO
			return
		drift = way * speed
		var span: float = kind.span
		var even := chance(k, 7) < 0.75 # else one line
		var short := 0.45 + 0.55 * chance(k, 8)
		var left := 0
		var other := 0
		for i in int(ceilf(count * minf(birds.amount, 1.0))):
			var own := chance(i + k * 50, 9)
			var side := 1.0
			var rank := i
			if even and i > 0:
				if i % 2 == 0 and other < count * 0.5 * short:
					other += 1
					rank = other
					side = -1.0
				else:
					left += 1
					rank = left
			# A little less far out than a span, and a wave that runs slowly down the line
			var wave := sin(time * 0.35 - rank * 0.45 + side) * minf(rank * 0.09, 0.8)
			var p := middle_at + way * (s - rank * span * 0.98 + 0.25 * span * sin(time * 0.21 + own * 50.0) * minf(rank, 1.0)) \
					+ right * (side * rank * span * 0.92 + wave * span) + 14.0 * right * sin(s * 0.004 + k)
			p.y = high + 0.35 * span * sin(time * 0.29 + own * 30.0) + 3.0 * sin(s * 0.006 + k) - rank * 0.05
			var beat := BirdFlocks.wingbeat(kind, time - rank * 0.09, 0.4 + 0.2 * own) # the beat too runs down the line
			fly(p, (way + right * 14.0 * 0.004 * cos(s * 0.004 + k)) * speed, 0.06 * sin(time * 0.5 + own * 20.0), beat.x, beat.y, 0.0, own)


## Swifts, here from April to August, that race over the roofs in parties when the sun is low.
class Swifts:
	extends BirdGroup
	var survey: BirdSurvey
	var _party := 0

	func _init(owner: Birds, ref_name: String, lat: float, lon: float, height: float, how_many: int) -> void:
		super(owner, "swift", ref_name, lat, lon, height)
		count = how_many
		radius = 130.0
		survey = BirdSurvey.new(self, 7, 40.0)

	func _leader(t: float) -> Vector3:
		var a := chance(_party, 1) * TAU
		var at := Vector3(sin(t * 0.17 + a) * 75.0 + sin(t * 0.41 + a * 3.0) * 28.0, 0.0, sin(t * 0.13 + a * 2.0) * 75.0 + cos(t * 0.37 + a) * 28.0)
		at.y = (survey.highest() if survey.found > 0 else 12.0) + 9.0 + 5.0 * _party + 3.5 * sin(t * 0.29 + a * 5.0)
		return at

	func place(time: float, sun: float, month: int) -> void:
		if month < 4 or month > 8:
			return
		var kind: Dictionary = Birds.KINDS.swift
		var n := int(ceilf(count * minf(birds.amount, 1.0) * smoothstep(-7.0, -2.0, sun) * lerpf(1.0, 0.35, smoothstep(12.0, 30.0, sun))))
		var way: Way = null
		for i in n:
			if i % 7 == 0:
				_party = i / 7
				way = Way.new(_leader, time, 0.9)
			var own := chance(i, 2)
			var k := i % 7
			var f := way.follow(time, Vector3((k % 3 - 1) * 1.7 + 0.5 * sin(time * 0.9 + own * 30.0), (k % 2) * 1.2 + 0.4 * cos(time * 1.1 + own * 17.0), 5.0 - k * 1.9))
			var beat := BirdFlocks.wingbeat(kind, time, own)
			fly(f[0], f[1], f[2], beat.x, beat.y, 0.0, own)


## Some hundred starlings that turn over the place where they sleep, from October to February when the sun goes down.
class Swarm:
	extends BirdGroup
	var survey: BirdSurvey

	func _init(owner: Birds, ref_name: String, lat: float, lon: float, height: float, how_many: int) -> void:
		super(owner, "starling", ref_name, lat, lon, height)
		count = how_many
		radius = 200.0
		survey = BirdSurvey.new(self, 7, 60.0)

	func reach() -> float: # a cloud is seen farther than one bird
		return minf(birds.reach, 900.0)

	func _leader(t: float) -> Vector3:
		var a := chance(0, 1) * TAU
		return Vector3(sin(t * 0.083 + a) * 95.0 + sin(t * 0.21 + a * 3.0) * 30.0, (survey.highest() if survey.found > 0 else 12.0) + 34.0 + 9.0 * sin(t * 0.17 + a * 5.0),
				cos(t * 0.071 + a * 2.0) * 95.0 + cos(t * 0.19 + a) * 30.0)

	func place(time: float, sun: float, month: int) -> void:
		if month > 2 and month < 10:
			return
		var kind: Dictionary = Birds.KINDS.starling
		var n := int(count * minf(birds.amount, 1.0) * smoothstep(-6.0, -4.0, sun) * (1.0 - smoothstep(7.0, 11.0, sun)))
		if n == 0:
			return
		var way := Way.new(_leader, time, 2.6)
		# The cloud is drawn out, pressed together and turned over all the time
		var long := 15.0 + 7.0 * sin(time * 0.23)
		var wide := 11.0 + 5.0 * sin(time * 0.31 + 1.0)
		var tall := 5.5 + 2.5 * sin(time * 0.27 + 2.0)
		var turn := time * 0.22
		for i in n:
			var own := chance(i, 2)
			var a := i * 2.39996 + turn # evenly through a ball
			var z := 1.0 - 2.0 * fposmod(i * 0.754877, 1.0)
			var r := pow((i + 0.5) / count, 0.4)
			var flat := sqrt(1.0 - z * z) * r
			var bend := flat * cos(a)
			var f := way.follow(time, Vector3(bend * wide, z * r * tall + 2.2 * sin(bend * 2.0 + time * 0.6) + 0.3 * sin(time * 1.3 + own * 40.0), flat * sin(a) * long))
			var beat := BirdFlocks.wingbeat(kind, time, own)
			fly(f[0], f[1], f[2], beat.x, beat.y, 0.0, own)


## A pair of storks on a church: the nest on its highest point, one bird on it, the other on the warm air above. They leave in August.
class Nest:
	extends BirdGroup
	var outline := PackedVector2Array()
	var _top := Vector3(0.0, NO_PLACE, 0.0)
	var _looks := 0
	var _looked_at := -100.0

	func _init(owner: Birds, ref_name: String, lat: float, lon: float, height: float, how_many: int) -> void:
		super(owner, "stork", ref_name, lat, lon, height)
		count = how_many
		radius = 90.0

	## Finds the highest point of the church, again as finer tiles come.
	func prepare() -> void:
		var now := Time.get_ticks_msec() * 0.001
		if _looks >= 4 or eye.length() > 900.0 or now - _looked_at < 3.0:
			return
		_looked_at = now
		_looks += 1
		var best := Vector3(0.0, NO_PLACE, 0.0)
		for i in 40:
			best = _higher(best, Birds.spot(outline, i, number))
		for i in 16 if best.y > NO_PLACE else 0:
			best = _higher(best, Vector2(best.x, best.z) + Vector2.from_angle(i * 2.4) * 0.35 * sqrt(i + 1.0))
		if best.y == NO_PLACE:
			_looks = 0
			return
		if best.y > _top.y + 0.1:
			_looks = mini(_looks, 2)
		_top = best

	func _higher(best: Vector3, p: Vector2) -> Vector3:
		var y: float = BirdSurvey.look(self, p).y
		return Vector3(p.x, y, p.y) if y > best.y else best

	func place(time: float, sun: float, month: int) -> void:
		if _top.y == NO_PLACE:
			return
		var own := chance(1, 1)
		_add("nest", Basis(Vector3.UP, own * TAU), _top - Vector3.UP * 0.12, Vector4(0.0, 0.0, 0.0, own))
		if birds.amount <= 0.0 or month > 8:
			return
		var preens := smoothstep(0.75, 0.9, sin(time * 0.07 + own * 9.0)) * 0.35
		stand(_top + Vector3(0.12, 0.2, 0.05), Basis(Vector3.UP, own * 9.0 + 0.5 * sin(time * 0.021)), 0.0, 0.0, preens, own)
		if count > 1 and sun > 4.0:
			var r := 38.0 + 16.0 * sin(time * 0.043)
			var a := time * 9.5 / 42.0
			var beat := BirdFlocks.wingbeat(Birds.KINDS.stork, time, own)
			fly(_top + Vector3(cos(a) * r, 34.0 + 10.0 * sin(time * 0.031), sin(a) * r), Vector3(-sin(a), 0.0, cos(a)) * 9.5, -0.2, beat.x, beat.y, 0.0, 0.7)
