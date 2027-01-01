class_name WildfireSmoke
extends MeshInstance3D
## The smoke column of one wildfire: puffs that left the burning land one after the other, rise (Briggs 1975: the height follows from the
## heat of the fire and the wind) and go with the wind of their time. Where each is follows from the fire and the time alone. The graphics card adds them up
## into a small volume a few times a second, with the sun and the sky that reach each part of it, and the shade on the land.

const CELLS := Vector3i(112, 44, 56)
const SHADE := 96
## Seconds that a puff is seen, and how many there are at once.
const LIFE := 840.0
const PUFFS := 240
const STEP := LIFE / PUFFS
## Light lost for each kilogram that burns (m2): 15 g of smoke, 9 m2 each.
const SMOKE := 135.0
## Flames heat the air: buoyancy (m4/s3) of each kilogram burnt in a second.
const LIFT := 53.0
## The air above stops it (m).
const CEILING := 2600.0
## While it is young, a puff is so many, each from another place of the front; they have run together after MERGED seconds.
const PARTS := 10
const MERGED := 75.0

const CODE := """#version 450
#define STEP_ %d
layout(local_size_x = 4, local_size_y = 4, local_size_z = STEP_ == 2 ? 1 : 4) in;
struct Puff { vec4 at; vec4 what; }; // place and radius; light lost per metre in its middle, K over the air
layout(set = 0, binding = 0, std430) readonly buffer Puffs { Puff puffs[]; };
layout(set = 0, binding = 1, std140) uniform Box {
	vec4 corner;  // w: how many puffs
	vec4 box;     // w: slice of the shade
	vec4 sun;     // the way to it in the box's axes
	vec4 shade;   // middle of the shade's picture (length, width), side, height of its plane
	vec4 heading; // of the box on the land
} k;
#if STEP_ == 0
layout(set = 0, binding = 2, rgba16f) uniform writeonly image3D into;
#elif STEP_ == 1
layout(set = 0, binding = 2, rgba16f) uniform writeonly image3D into;
layout(set = 0, binding = 3) uniform sampler3D from;
#else
layout(set = 0, binding = 2, rgba8) uniform writeonly image2DArray into;
layout(set = 0, binding = 3) uniform sampler3D from;
#endif

vec3 place(vec3 u) { // 0..1 of the volume -> metres in the box
	float w = u.z * 2.0 - 1.0;
	return k.corner.xyz + k.box.xyz * vec3(u.x * u.x, pow(u.y, 1.6), 0.5 * sinh(w * 1.8184465) / 3.0);
}

vec3 cells(vec3 p) {
	vec3 u = (p - k.corner.xyz) / k.box.xyz;
	float w = u.z * 2.0;
	return vec3(sqrt(clamp(u.x, 0.0, 1.0)), pow(clamp(u.y, 0.0, 1.0), 1.0 / 1.6), 0.5 + 0.5 * asinh(clamp(w, -1.0, 1.0) * 3.0) / 1.8184465);
}

#if STEP_ > 0
// Light that is left after the way out of the smoke.
float left(vec3 p, vec3 way, int steps) {
	float lost = 0.0;
	float s = 0.0;
	float stride = 18.0;
	for (int i = 0; i < steps; i++) {
		vec3 q = p + way * (s + stride * 0.5);
		vec3 u = (q - k.corner.xyz) / k.box.xyz;
		if (u.y > 1.0 || u.x < 0.0 || u.x > 1.0 || abs(u.z) > 0.5) {
			if (u.y > 1.0) { break; }
		} else if (u.y > 0.0) {
			lost += textureLod(from, cells(q), 0.0).r * stride;
		}
		s += stride;
		stride *= 1.28;
	}
	return lost;
}
#endif

void main() {
	ivec3 id = ivec3(gl_GlobalInvocationID);
#if STEP_ == 0
	ivec3 size = imageSize(into);
	vec3 p = place((vec3(id) + 0.5) / vec3(size));
	vec3 cell = abs(place((vec3(id) + 1.0) / vec3(size)) - place(vec3(id) / vec3(size)));
	float least = max(cell.x, max(cell.y, cell.z)) * 1.25;
	float rho = 0.0;
	float warm = 0.0;
	int n = int(k.corner.w);
	for (int i = 0; i < n; i++) {
		vec3 d = p - puffs[i].at.xyz;
		float r = max(puffs[i].at.w, least) * 1.2; // (its rim is thin: the shader skips what is quite empty)
		float q = 1.0 - dot(d, d) / (r * r);
		if (q > 0.0) {
			float here = puffs[i].what.x * pow(puffs[i].at.w / r, 3.0) * q * q;
			rho += here;
			warm += here * puffs[i].what.y;
		}
	}
	if (id.x == 0 || id.z == 0 || any(equal(id, size - 1))) {
		rho = 0.0; // the box ends where there is none
	}
	imageStore(into, id, vec4(rho, rho > 1e-7 ? min(warm / rho, 2000.0) : 0.0, 1.0, 1.0));
#elif STEP_ == 1
	ivec3 size = imageSize(into);
	vec3 u = (vec3(id) + 0.5) / vec3(size);
	vec4 c = textureLod(from, u, 0.0);
	vec3 p = place(u);
	float sun = left(p, k.sun.xyz, 13);
	float sky = left(p, vec3(0.0, 1.0, 0.0), 9);
	// Light is scattered many times in it: it gets deeper than in a straight line
	imageStore(into, id, vec4(c.rg, 0.65 * exp(-sun * 0.55) + 0.35 * exp(-sun * 0.12), 0.25 + 0.75 * exp(-sky * 0.18)));
#else
	ivec2 size = imageSize(into).xy;
	if (any(greaterThanEqual(id.xy, size))) {
		return;
	}
	vec2 land = ((vec2(id.xy) + 0.5) / vec2(size) - 0.5) * k.shade.z + k.shade.xy; // east and south of the fire
	vec3 p = vec3(dot(land, k.heading.xy), k.shade.w, dot(land, vec2(-k.heading.y, k.heading.x)));
	float stride = k.box.y / max(k.sun.y, 0.12) / 40.0;
	float lost = 0.0;
	for (int i = 0; i < 40; i++) {
		vec3 q = p + k.sun.xyz * (float(i) + 0.5) * stride;
		vec3 v = (q - k.corner.xyz) / k.box.xyz;
		if (v.x > 0.0 && v.x < 1.0 && abs(v.z) < 0.5 && v.y > 0.0 && v.y < 1.0) {
			lost += textureLod(from, cells(q), 0.0).r * stride;
		}
	}
	imageStore(into, ivec3(id.xy, int(k.box.w)), vec4(vec3(exp(-lost * 0.7)), 1.0));
#endif
}
"""

## Seconds between two bakes.
var pause := 0.25
var fire: Wildfire
## The picture of the shade in the land's axes: middle (x east, z south of the fire) and side (m).
var shade_middle := Vector2.ZERO
var shade_side := 1.0
## Smoke is there.
var there := false

var _material := ShaderMaterial.new()
var _puffs := {} # number -> Puff
var _baked := -INF
var _wrapper := Texture3DRD.new()
var _heading := 0.0
var _gpu := {} # used on the render thread alone
static var _programs := {} # the same: [shader, pipeline] by step
static var _sampler := RID()
static var _mask: Shader


class Puff:
	var from := Vector3.ZERO ## metres east, up and south of the middle of the fire
	var parts := PackedVector3Array() ## the places it comes from
	var at := 0.0 ## seconds after the start
	var lost := 0.0 ## light lost (m2)
	var lift := 0.0
	var wide := 0.0
	var moved := Vector2.ZERO ## Wildfire.air_way() then
	var turn := Vector2.ZERO
	var wind := 0.0


func _init(of: Wildfire) -> void:
	fire = of
	mesh = BoxMesh.new()
	_material.shader = preload("wildfire_smoke.gdshader")
	_material.set_shader_parameter(&"grain", IrisFx.grain())
	_material.set_shader_parameter(&"smoke", _wrapper)
	material_override = _material
	var mask := IrisFx.cloud_mask(_material)
	if mask != null:
		if _mask == null:
			_mask = Shader.new()
			_mask.code = mask.shader.code.replace("const float COARSE = 1.0;", "const float COARSE = 3.0;")
		mask.shader = _mask
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	layers = IrisFx.EFFECT_LAYERS
	visible = false


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and not _gpu.is_empty():
		_wrapper.texture_rd_rid = RID()
		var gpu := _gpu
		RenderingServer.call_on_render_thread(func() -> void:
			var rd := RenderingServer.get_rendering_device()
			for key in ["raw", "done", "puffs", "box"]:
				if gpu.has(key):
					rd.free_rid(gpu[key]))


## The puff with number k, or null when nothing burnt then.
func puff(k: int) -> Puff:
	if _puffs.has(k):
		return _puffs[k]
	var rng := IrisFx.random(["wildfire smoke", fire.seed, k])
	var at := k * STEP
	var p := Puff.new()
	p.at = at
	# Every fourth comes from land behind the front that only smoulders: white, and too cool to rise high
	var smoulders := k % 4 == 0 or at > fire.put_out
	var source := fire.burning_at(minf(at, fire.put_out), 90.0 if smoulders else 0.0, 700.0 if smoulders else 60.0, rng, PARTS)
	if source.is_empty():
		p = null
	else:
		p.parts = source.places
		for part in p.parts:
			p.from += part / PARTS
		var burns: float = source.rate * (0.035 if smoulders else 1.0) # kg/s
		if at > fire.put_out:
			burns *= exp((fire.put_out - at) / 240.0)
		p.lost = burns * SMOKE * STEP * rng.randf_range(0.75, 1.3)
		p.lift = clampf(burns * LIFT * (0.25 if smoulders else 0.7) * rng.randf_range(0.7, 1.35), 40.0, 90000.0)
		p.wide = 20.0 + minf(sqrt(source.area) * 0.18, 70.0)
		p.moved = fire.air_way(at)
		p.turn = Vector2.from_angle(rng.randf() * TAU) * sqrt(rng.randf())
		p.wind = maxf(fire.wind_at(at).length(), 1.2)
	_puffs[k] = p
	return p


## [{at (metres east, up, south of the fire), radius, lost (per metre, in its middle), warm (K)}, ...] of a puff at a time of the fire.
func states_of(p: Puff, now: float) -> Array:
	var age := now - p.at
	var up := 1.6 * pow(p.lift, 1.0 / 3.0) * pow(p.wind, -1.0 / 3.0) * pow(age, 2.0 / 3.0)
	up = CEILING * (1.0 - exp(-up / CEILING))
	var way := fire.air_way(now) - p.moved
	# Higher up the wind is stronger
	way *= 0.75 + 0.45 * up / CEILING
	var radius := p.wide + 0.30 * up + 0.035 * way.length()
	var aside := p.turn * radius * 0.55
	var at := p.from + Vector3(way.x + aside.x, up, way.y + aside.y)
	var last := 1.0 - smoothstep(0.6, 1.0, age / LIFE)
	var lost := p.lost * last * smoothstep(0.0, 3.0, age)
	if age >= MERGED:
		return [_state(at, radius, lost, p)]
	var out := []
	var together := smoothstep(0.1, 1.0, age / MERGED)
	var small := radius * lerpf(0.55, 1.0, together)
	for part in p.parts:
		out.append(_state(at + (part - p.from) * (1.0 - together), small, lost / PARTS, p))
	return out


static func _state(at: Vector3, radius: float, lost: float, p: Puff) -> Dictionary:
	var mixed := p.wide * 0.55 / radius
	return {"at": at, "radius": radius, "lost": lost / (0.957 * radius * radius * radius), "warm": 420.0 * mixed * mixed * clampf(p.lift / 3000.0, 0.1, 1.0)}


## sun: the way to it in the land's axes.
func update(now: float, sun: Vector3, glow: float, slice: int, shades: RID, renders: bool) -> void:
	_material.set_shader_parameter(&"glow", glow)
	var air := fire.air_way(now)
	_material.set_shader_parameter(&"drift", Vector3(air.x, now * 5.0, air.y))
	var mask := _material.next_pass as ShaderMaterial
	if mask != null:
		mask.set_shader_parameter(&"glow", glow)
		mask.set_shader_parameter(&"drift", Vector3(air.x, now * 5.0, air.y))
	if absf(now - _baked) < pause:
		return
	_baked = now
	var last := floori(now / STEP)
	var states := []
	for k in _puffs.keys():
		if k < last - PUFFS or k > last:
			_puffs.erase(k)
	for k in range(maxi(last - PUFFS + 1, 0), last + 1):
		var p := puff(k)
		if p != null:
			for s: Dictionary in states_of(p, now):
				if s.lost > 1e-7:
					states.append(s)
	there = not states.is_empty()
	visible = there
	if not there or not renders:
		return
	_bake(states, sun, slice, shades)


func _bake(states: Array, sun: Vector3, slice: int, shades: RID) -> void:
	# The box lies along the way of the smoke
	var far := Vector2.ZERO
	for s: Dictionary in states:
		far += Vector2(s.at.x, s.at.z)
	if far.length() > 200.0 * states.size() or _heading == 0.0:
		_heading = snappedf(far.angle(), deg_to_rad(4.0)) + 1e-4
	var along := Vector2.from_angle(_heading)
	var low := Vector3(INF, INF, INF)
	var top := -low
	var data := PackedFloat32Array()
	for s: Dictionary in states:
		var p := Vector3(Vector2(s.at.x, s.at.z).dot(along), s.at.y, Vector2(s.at.x, s.at.z).dot(Vector2(-along.y, along.x)))
		low = low.min(p - Vector3.ONE * (s.radius * 1.25 + 40.0))
		top = top.max(p + Vector3.ONE * (s.radius * 1.25 + 40.0))
		data.append_array([p.x, p.y, p.z, s.radius, s.lost, s.warm, 0.0, 0.0])
	var half := maxf(-low.z, top.z)
	var corner := (Vector3(low.x, maxf(low.y, -500.0), 0.0) / 50.0).floor() * 50.0
	var box := (Vector3(top.x - corner.x, top.y - corner.y, half * 2.0) / 100.0).ceil() * 100.0
	for m: ShaderMaterial in [_material, _material.next_pass]:
		if m != null:
			m.set_shader_parameter(&"box", box)
			m.set_shader_parameter(&"corner", corner)
			m.set_shader_parameter(&"heading", along)
	var reach := maxf(box.x + absf(corner.x), maxf(box.y + absf(corner.y), box.z))
	custom_aabb = AABB(-Vector3.ONE * reach, Vector3.ONE * reach * 2.0)
	# The shade falls away from the sun
	var flat := Vector2(sun.x, sun.z) / maxf(sun.y, 0.12)
	var from := Vector2(INF, INF)
	var to := -from
	for x: float in [corner.x, corner.x + box.x]:
		for z: float in [-half, half]:
			for y: float in [0.0, minf(box.y, 2000.0)]:
				var q := along * x + Vector2(-along.y, along.x) * z - flat * y
				from = from.min(q)
				to = to.max(q)
	shade_middle = ((from + to) / 2.0).snappedf(25.0)
	shade_side = minf(ceilf(maxf(to.x - from.x, to.y - from.y) / 200.0) * 200.0, 14000.0)
	var turned := Vector3(Vector2(sun.x, sun.z).dot(along), maxf(sun.y, 0.12), Vector2(sun.x, sun.z).dot(Vector2(-along.y, along.x))).normalized()
	var k := PackedFloat32Array([corner.x, corner.y, corner.z, states.size(), box.x, box.y, box.z, slice,
			turned.x, turned.y, turned.z, 0.0, shade_middle.x, shade_middle.y, shade_side, 0.0, along.x, along.y, 0.0, 0.0])
	RenderingServer.call_on_render_thread(_compute.bind(data.to_byte_array(), k.to_byte_array(), shades))


func _compute(puffs: PackedByteArray, box: PackedByteArray, shades: RID) -> void:
	var rd := RenderingServer.get_rendering_device()
	if _programs.is_empty():
		for step in 3:
			var source := RDShaderSource.new()
			source.source_compute = CODE % step
			var spirv := rd.shader_compile_spirv_from_source(source)
			if spirv.compile_error_compute != "":
				push_error("WildfireSmoke: " + spirv.compile_error_compute)
				return
			var shader := rd.shader_create_from_spirv(spirv, "wildfire_smoke_%d" % step)
			_programs[step] = [shader, rd.compute_pipeline_create(shader)]
		var linear := RDSamplerState.new()
		linear.min_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
		linear.mag_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
		_sampler = rd.sampler_create(linear)
	if _programs.size() < 3:
		return
	if _gpu.is_empty():
		for key in ["raw", "done"]:
			var f := RDTextureFormat.new()
			f.texture_type = RenderingDevice.TEXTURE_TYPE_3D
			f.width = CELLS.x
			f.height = CELLS.y
			f.depth = CELLS.z
			f.format = RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT
			f.usage_bits = RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_TO_BIT
			_gpu[key] = rd.texture_create(f, RDTextureView.new())
		_gpu.puffs = rd.storage_buffer_create((PUFFS + ceili(MERGED / STEP) * PARTS + PARTS) * 32)
		_gpu.box = rd.uniform_buffer_create(box.size())
		_wrapper.set_deferred(&"texture_rd_rid", _gpu.done)
	rd.buffer_update(_gpu.puffs, 0, puffs.size(), puffs)
	rd.buffer_update(_gpu.box, 0, box.size(), box)
	for step in (3 if shades.is_valid() else 2):
		var into: RID = [_gpu.raw, _gpu.done, shades][step]
		var uniforms: Array[RDUniform] = [_uniform(RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER, 0, [_gpu.puffs]),
				_uniform(RenderingDevice.UNIFORM_TYPE_UNIFORM_BUFFER, 1, [_gpu.box]), _uniform(RenderingDevice.UNIFORM_TYPE_IMAGE, 2, [into])]
		if step > 0:
			uniforms.append(_uniform(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 3, [_sampler, _gpu.raw]))
		var set := UniformSetCacheRD.get_cache(_programs[step][0], 0, uniforms)
		var list := rd.compute_list_begin()
		rd.compute_list_bind_compute_pipeline(list, _programs[step][1])
		rd.compute_list_bind_uniform_set(list, set, 0)
		if step == 2:
			rd.compute_list_dispatch(list, SHADE / 4, SHADE / 4, 1)
		else:
			rd.compute_list_dispatch(list, CELLS.x / 4, CELLS.y / 4, CELLS.z / 4)
		rd.compute_list_end()


## When no fire is left that could need them.
static func free_programs() -> void:
	RenderingServer.call_on_render_thread(func() -> void:
		var rd := RenderingServer.get_rendering_device()
		for program: Array in _programs.values():
			rd.free_rid(program[0]) # (with its pipeline)
		if _sampler.is_valid():
			rd.free_rid(_sampler)
		_sampler = RID()
		_programs = {})


static func _uniform(type: RenderingDevice.UniformType, binding: int, ids: Array) -> RDUniform:
	var u := RDUniform.new()
	u.uniform_type = type
	u.binding = binding
	for id: RID in ids:
		u.add_id(id)
	return u
