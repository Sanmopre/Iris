extends SceneTree
## Prints the IR thermal model's surface temperatures (iris_ir IRThermalModel) for a place and times, and its run
## time: godot --headless --path project -s res://tests/probe_ir_model.gd -- [lat] [lon] [YYYY-MM-DDTHH:MM:SS UTC]...

const SHOW := ["asphalt", "concrete", "soil", "grass", "vegetation", "water", "roof_tile", "metal_sheet", "plaster",
		"glass", "sand", "rock"]


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var env := IREnvironment.new()
	env.latitude = float(args[0]) if args.size() > 0 else 37.25
	env.longitude = float(args[1]) if args.size() > 1 else -6.93
	var times: Array = args.slice(2) if args.size() > 2 else ["2026-12-15T12:30:00", "2026-12-15T05:00:00", "2026-07-15T12:30:00"]
	for when in times:
		var utc := Time.get_unix_time_from_datetime_string(when)
		var model := IRThermalModel.new()
		model.run_now(env, utc)
		var f := env.forcing(utc)
		print("== %s UTC  air %.1f C (range %s), dew %.1f C, sun el %.1f deg, DNI %.0f, DHI %.0f, L_sky %.0f W/m2; %.0f ms" % [
			when, f[IRThermalModel.F_TAIR] - 273.15, env.air_range_c(utc), env.dew_point_at_c(utc),
			rad_to_deg(f[IRThermalModel.F_EL]), f[IRThermalModel.F_DNI], f[IRThermalModel.F_DHI],
			f[IRThermalModel.F_LSKY], model.last_run_ms])
		print("  %-12s %8s %8s %8s %8s %8s" % ["material", "flat sun", "flat shd", "S wall", "N wall", "W wall"])
		for id in SHOW:
			print("  %-12s %8.1f %8.1f %8.1f %8.1f %8.1f" % [id,
				model.surface_temperature(id, 0, false) - 273.15, model.surface_temperature(id, 0, true) - 273.15,
				model.surface_temperature(id, 13, false) - 273.15, model.surface_temperature(id, 9, false) - 273.15,
				model.surface_temperature(id, 15, false) - 273.15])
	quit(0)
