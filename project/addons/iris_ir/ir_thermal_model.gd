class_name IRThermalModel
extends RefCounted
## Surface temperatures of every material, for every orientation, in the sun and in shade, from the physics of the
## day so far: a transient one-dimensional heat-conduction model per (material, orientation, sun or shade) column,
## driven by the weather of an IREnvironment.
##
## Column: the material's outer layer (or the ground to 1 m) on N nodes, implicit Euler in time (stable for long
## steps), a Thomas solve per step. Surface energy balance (linearised about the last temperature each step):
##   absorbed sun     (1 - albedo) (DNI cos(i) [not in shade] + DHI (1 + cos t)/2 + GHI rho_g (1 - cos t)/2)
##   long-wave in     eps (L_sky (1 + cos t)/2 + sigma T_air^4 (1 - cos t)/2)     (surroundings at the air's temperature)
##   long-wave out    eps sigma T^4
##   convection       h_c (T - T_air), h_c = 5.7 + 3.8 v (McAdams); leaves and thin sheets couple twice as well
##   evaporation      f h_c (L_v / c_p) (q_sat(T) - q_air): dew when negative (every surface condenses)
##   rain             wet (f = 1) and cooled towards the wet bulb by the falling water
## Back of the layer: the ground's annual mean at 1 m (ground), the bulk water temperature (water: mixed, effective
## conductivity of a stirred layer), a room (indoor: h 7.7 W/m2K to indoor_c), the outside air (air: sheets, leaves,
## panels; convection and long-wave exchange), or a body at 37 C under clothing (body) or bare (skin).
##
## Orientations: horizontal, and 45 and 90 degree tilts facing N, NE, E, SE, S, SW, W, NW (17); the state texture
## holds, per material row and orientation column, the surface temperature in the sun (R) and in permanent shade (G).
##
## spin_up(env, utc) starts from a plausible profile 36 h before `utc` and integrates to it (the diurnal history the
## surfaces carry: the morning lag, the evening release); advance(env, utc) continues from the last state.
## Both run on a worker thread when started with start_*(); results are published under a mutex.

signal updated

const LAYERS := 10
const BINS := 17
const SPIN_UP_HOURS := 36.0
const LV_CP := 2.45e6 / 1005.0 # latent heat over the air's heat capacity, K per (kg/kg)
const GROUND_ALBEDO := 0.2
const H_INDOOR := 7.7
const H_LINED := 1.5 # W/(m² K), 2 cm of foam and cloth
const H_BODY := 8.0
const H_SKIN := 30.0 # bare skin: the blood brings the heat to it
const BODY_K := 310.15
const FLAME_K := 1300.0 # the flame of a flare: hot gas and soot, all through
const SIGMA := 5.670374e-8
const P_AIR := 101325.0
## Forcing fields (IREnvironment.forcing)
enum { F_DNI, F_DHI, F_EL, F_AZ, F_TAIR, F_LSKY, F_QAIR, F_WIND, F_RAIN, F_TIN, F_TDEEP, F_TWATER, F_TWB, F_WET }

var materials: IRMaterials
## Seconds of simulated time per step while advancing in real time (longer gaps take several steps).
var max_step_s := 600.0

var _time := NAN # UTC of the state
var _climate := ""
var _temps := PackedFloat64Array() # [column * LAYERS + node]
var _ncols := 0
# Per material: capacities, conductances, bottom kind and the surface parameters
var _cap := [] # Array[PackedFloat64Array] per material, LAYERS
var _cond := [] # Array[PackedFloat64Array] per material, LAYERS - 1
var _bottom := PackedInt32Array() # 0 Dirichlet deep ground, 1 Dirichlet water, 2 indoor, 3 air, 4 body, 5 bare skin, 6 burning gas
var _eps := PackedFloat64Array()
var _absorb := PackedFloat64Array()
var _evap := PackedFloat64Array()
var _hfactor := PackedFloat64Array()
var _snow := -1
var _tilt_cos := PackedFloat64Array()
var _tilt_sin := PackedFloat64Array()
var _bin_az := PackedFloat64Array()

var _mutex := Mutex.new()
var _published := PackedFloat32Array() # [material][bin] (T_sun, T_shade)
var _published_time := NAN
var _task := -1
var _busy := false
var last_run_ms := 0.0


func _init(p_materials: IRMaterials = null) -> void:
	materials = p_materials if p_materials != null else IRMaterials.new()
	_build()


static func bin_tilt_azimuth(bin: int) -> Vector2:
	if bin == 0:
		return Vector2(0.0, 0.0)
	var tilt := 45.0 if bin <= 8 else 90.0
	return Vector2(deg_to_rad(tilt), deg_to_rad(float((bin - 1) % 8) * 45.0))


func _build() -> void:
	var n := materials.count()
	_ncols = n * BINS * 2
	_cap.clear()
	_cond.clear()
	_bottom.resize(n)
	_eps.resize(n)
	_absorb.resize(n)
	_evap.resize(n)
	_hfactor.resize(n)
	for m in n:
		var p := materials.get_material(materials.ids[m])
		var backing: String = p.backing
		var k: float = p.k
		var rho_c: float = p.rho * p.c
		var dz := PackedFloat64Array()
		dz.resize(LAYERS - 1)
		if backing in ["ground", "water"] or p.thickness <= 0.0:
			# 5 mm at the surface, growing geometrically to 1 m (2 m of stirred water)
			var depth := 2.0 if backing == "water" else 1.0
			var first := 0.005
			var r := _ratio_for(depth, first, LAYERS - 1)
			var d := first
			for i in LAYERS - 1:
				dz[i] = d
				d *= r
			if backing == "water":
				# Stirred by wind and convection: an effective conductivity that keeps the surface within about a
				# degree of the bulk, as measured diurnal sea surface cycles are (cool skin and calm-day warming)
				k = 600.0
			_bottom[m] = 1 if backing == "water" else 0
		else:
			for i in LAYERS - 1:
				dz[i] = p.thickness / float(LAYERS - 1)
			_bottom[m] = {"indoor": 2, "air": 3, "body": 4, "skin": 5, "fire": 6, "lined": 7}.get(backing, 2)
		var cap := PackedFloat64Array()
		cap.resize(LAYERS)
		var cond := PackedFloat64Array()
		cond.resize(LAYERS - 1)
		for i in LAYERS:
			var left := dz[i - 1] if i > 0 else 0.0
			var right := dz[i] if i < LAYERS - 1 else 0.0
			cap[i] = rho_c * 0.5 * (left + right)
		for i in LAYERS - 1:
			cond[i] = k / dz[i]
		_cap.append(cap)
		_cond.append(cond)
		_eps[m] = p.eps_lw
		# What is not reflected nor transmitted (glass and greenhouse film let most of the sun through)
		_absorb[m] = maxf(1.0 - float(p.albedo) - float(p.get("tau", 0.0)), 0.0)
		_evap[m] = p.evap
		# Leaves: a thin boundary layer couples them to the air twice as well as large surfaces
		_hfactor[m] = 2.0 if materials.ids[m] == "vegetation" else 1.0
	_snow = materials.row("snow") if materials.has("snow") else -1
	_tilt_cos.resize(BINS)
	_tilt_sin.resize(BINS)
	_bin_az.resize(BINS)
	for b in BINS:
		var ta := bin_tilt_azimuth(b)
		_tilt_cos[b] = cos(ta.x)
		_tilt_sin[b] = sin(ta.x)
		_bin_az[b] = ta.y


static func _ratio_for(total: float, first: float, count: int) -> float:
	# r such that first * (r^count - 1) / (r - 1) = total
	var lo := 1.0001
	var hi := 3.0
	for _i in 60:
		var mid := (lo + hi) * 0.5
		var s := first * (pow(mid, count) - 1.0) / (mid - 1.0)
		if s > total:
			hi = mid
		else:
			lo = mid
	return (lo + hi) * 0.5


func column(m: int, bin: int, shade: int) -> int:
	return (m * BINS + bin) * 2 + shade


func has_state() -> bool:
	_mutex.lock()
	var ok := not _published.is_empty()
	_mutex.unlock()
	return ok


func state_time() -> float:
	_mutex.lock()
	var t := _published_time
	_mutex.unlock()
	return t


## The published table: for material row m and orientation bin b, [2 * (m * BINS + b)] = T_sun, [+1] = T_shade (K).
func get_table() -> PackedFloat32Array:
	_mutex.lock()
	var t := _published
	_mutex.unlock()
	return t


func surface_temperature(material: String, bin: int, shaded: bool) -> float:
	var t := get_table()
	var i := 2 * (materials.row(material) * BINS + bin) + (1 if shaded else 0)
	return t[i] if i < t.size() else NAN


func is_busy() -> bool:
	return _busy


## Spins up (when the climate changed, the state is missing or `utc` is not a little after the state's time) or
## advances to `utc` on a worker thread. Returns false while a previous run is still going.
func request(env: IREnvironment, utc: float) -> bool:
	if _busy:
		return false
	var key := env.climate_key()
	var spin := key != _climate or is_nan(_time) or utc < _time - 1.0 or utc - _time > 6.0 * 3600.0
	if not spin and utc - _time < 1.0:
		return true
	_busy = true
	var snapshot := env.duplicate_env()
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
	_task = WorkerThreadPool.add_task(_run.bind(snapshot, utc, spin, key), false, "IR thermal model")
	return true


## Waits for the run on the worker thread, if one was started, and lets it go. Every WorkerThreadPool task has to
## be waited for: one left at exit crashes Godot when it quits. IRScene calls it when it leaves the tree.
func finish() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		_busy = false


## Runs on the calling thread (tests, headless tools).
func run_now(env: IREnvironment, utc: float, force_spin := false) -> void:
	var key := env.climate_key()
	var spin := force_spin or key != _climate or is_nan(_time) or utc < _time - 1.0 or utc - _time > 6.0 * 3600.0
	_run(env, utc, spin, key)


func _run(env: IREnvironment, utc: float, spin: bool, key: String) -> void:
	var start := Time.get_ticks_usec()
	if spin:
		_spin_up(env, utc)
	else:
		_advance(env, utc)
	_climate = key
	var table := PackedFloat32Array()
	table.resize(materials.count() * BINS * 2)
	for m in materials.count():
		for b in BINS:
			table[2 * (m * BINS + b)] = _temps[column(m, b, 0) * LAYERS]
			table[2 * (m * BINS + b) + 1] = _temps[column(m, b, 1) * LAYERS]
	_mutex.lock()
	_published = table
	_published_time = utc
	_mutex.unlock()
	last_run_ms = (Time.get_ticks_usec() - start) / 1000.0
	_busy = false
	call_deferred(&"emit_signal", &"updated")


func _spin_up(env: IREnvironment, utc: float) -> void:
	var t0 := utc - SPIN_UP_HOURS * 3600.0
	var f0 := env.forcing(t0)
	_temps.resize(_ncols * LAYERS)
	for m in materials.count():
		var bottom := f0[F_TWATER] if _bottom[m] == 1 else (f0[F_TDEEP] if _bottom[m] == 0 else f0[F_TAIR])
		var top := f0[F_TWATER] if _bottom[m] == 1 else f0[F_TAIR]
		if _bottom[m] == 2:
			bottom = f0[F_TIN]
		elif _bottom[m] >= 4:
			bottom = BODY_K
		if _bottom[m] == 6:
			top = FLAME_K
			bottom = FLAME_K
		for b in BINS:
			for s in 2:
				var base := column(m, b, s) * LAYERS
				for i in LAYERS:
					_temps[base + i] = lerpf(top, bottom, float(i) / float(LAYERS - 1))
	_time = t0
	# Long steps through the first day and a half, short ones for the last three hours
	_integrate(env, utc - 3.0 * 3600.0, 1800.0)
	_integrate(env, utc, 300.0)


func _advance(env: IREnvironment, utc: float) -> void:
	_integrate(env, utc, max_step_s)


func _integrate(env: IREnvironment, until: float, step: float) -> void:
	while _time < until - 0.5:
		var dt := minf(step, until - _time)
		# Forcing at the middle of the step
		_step(env.forcing(_time + dt * 0.5), dt)
		_time += dt


func _step(f: PackedFloat64Array, dt: float) -> void:
	var dni := f[F_DNI]
	var dhi := f[F_DHI]
	var el := f[F_EL]
	var az := f[F_AZ]
	var t_air := f[F_TAIR]
	var l_sky := f[F_LSKY]
	var q_air := f[F_QAIR]
	var rain := f[F_RAIN]
	var wet := f[F_WET]
	var hc0 := 5.7 + 3.8 * minf(f[F_WIND], 10.0)
	var ghi := dni * maxf(sin(el), 0.0) + dhi
	var l_ground := SIGMA * pow(t_air, 4.0)
	var sin_el := sin(el)
	var cos_el := cos(el)
	var rain_k := 1000.0 * 4186.0 * rain / 3.6e6 # W/m2K towards the wet bulb
	var a := PackedFloat64Array()
	a.resize(LAYERS)
	var b := PackedFloat64Array()
	b.resize(LAYERS)
	var c := PackedFloat64Array()
	c.resize(LAYERS)
	var d := PackedFloat64Array()
	d.resize(LAYERS)
	var cp := PackedFloat64Array()
	cp.resize(LAYERS)
	var dp := PackedFloat64Array()
	dp.resize(LAYERS)
	for m in materials.count():
		if _bottom[m] == 6:
			continue # (from _spin_up)
		var cap: PackedFloat64Array = _cap[m]
		var cond: PackedFloat64Array = _cond[m]
		var eps := _eps[m]
		var absorb := _absorb[m]
		var evap := 1.0 if rain > 0.0 else maxf(_evap[m], wet)
		var hc := hc0 * _hfactor[m]
		var kind := _bottom[m]
		for bin in BINS:
			var ct := _tilt_cos[bin]
			var st := _tilt_sin[bin]
			var cos_i := sin_el * ct + cos_el * st * cos(az - _bin_az[bin])
			var sky_view := 0.5 * (1.0 + ct)
			var diffuse := dhi * sky_view + ghi * GROUND_ALBEDO * (1.0 - sky_view)
			var l_in := eps * (l_sky * sky_view + l_ground * (1.0 - sky_view))
			for shade in 2:
				var sw := absorb * (diffuse + (dni * maxf(cos_i, 0.0) if shade == 0 else 0.0))
				var base := ((m * BINS + bin) * 2 + shade) * LAYERS
				var tp := _temps[base]
				# Surface balance, linear in T: Q = q0 + q1 T
				var tp3 := tp * tp * tp
				var rad1 := 4.0 * eps * SIGMA * tp3
				var es := IREnvironment.saturation_pa(tp)
				var qs := 0.622 * es / (P_AIR - 0.378 * es)
				var dqs := 0.622 * IREnvironment.saturation_slope(tp) / P_AIR
				var f_evap := evap if qs >= q_air else maxf(evap, 0.25)
				var le := f_evap * hc * LV_CP
				if kind == 1 and tp <= 273.15:
					le *= 0.3
				var q1 := -(rad1 + hc + le * dqs + rain_k)
				var q0 := sw + l_in + 3.0 * eps * SIGMA * tp3 * tp + hc * t_air - le * (qs - dqs * tp - q_air) \
						+ rain_k * f[F_TWB]
				# Tridiagonal system
				b[0] = cap[0] / dt + cond[0] - q1
				c[0] = -cond[0]
				d[0] = cap[0] / dt * tp + q0
				for i in range(1, LAYERS - 1):
					a[i] = -cond[i - 1]
					b[i] = cap[i] / dt + cond[i - 1] + cond[i]
					c[i] = -cond[i]
					d[i] = cap[i] / dt * _temps[base + i]
				var last := LAYERS - 1
				a[last] = -cond[last - 1]
				c[last] = 0.0
				match kind:
					0, 1:
						a[last] = 0.0
						b[last] = 1.0
						d[last] = f[F_TWATER] if kind == 1 else f[F_TDEEP]
					2:
						b[last] = cap[last] / dt + cond[last - 1] + H_INDOOR
						d[last] = cap[last] / dt * _temps[base + last] + H_INDOOR * f[F_TIN]
					3:
						# The back face: sheltered (an attic, the inside of a pole), half the wind's convection,
						# long-wave exchange with surroundings at the air's temperature
						var hb := 0.5 * hc + 4.0 * eps * SIGMA * t_air * t_air * t_air
						b[last] = cap[last] / dt + cond[last - 1] + hb
						d[last] = cap[last] / dt * _temps[base + last] + hb * t_air
					7:
						# Sheet over a lining (the roof, doors and hood of a car): little reaches it from behind, so a clear night
						# sky cools it below the air
						b[last] = cap[last] / dt + cond[last - 1] + H_LINED
						d[last] = cap[last] / dt * _temps[base + last] + H_LINED * t_air
					_:
						var h_body := H_SKIN if kind == 5 else H_BODY
						b[last] = cap[last] / dt + cond[last - 1] + h_body
						d[last] = cap[last] / dt * _temps[base + last] + h_body * BODY_K
				# Thomas
				cp[0] = c[0] / b[0]
				dp[0] = d[0] / b[0]
				for i in range(1, LAYERS):
					var den := b[i] - a[i] * cp[i - 1]
					cp[i] = c[i] / den
					dp[i] = (d[i] - a[i] * dp[i - 1]) / den
				var t_next := dp[LAYERS - 1]
				_temps[base + LAYERS - 1] = t_next
				for i in range(LAYERS - 2, -1, -1):
					t_next = dp[i] - cp[i] * t_next
					_temps[base + i] = t_next
				if _snow == m:
					# Snow stays at or below melting (the melt water's latent heat is not modelled)
					for i in LAYERS:
						_temps[base + i] = minf(_temps[base + i], 273.15)
