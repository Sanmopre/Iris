extends SceneTree
## Test of the crash reports (IrisCrashReport), headless, in a folder of its own:
##   godot --headless --path project -s res://tests/test_crash_report.gd
## A marker of a run that is gone becomes a crash-<date>.zip with its report (backtrace from its log), its log, its
## configuration and the Sen minidumps of its time; a marker of a process still running is left alone; this run's own
## marker comes and goes with arm() / disarm(); only the ten newest reports are kept.

var _failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  ", "ok  " if ok else "FAIL", " ", what)
	if not ok:
		_failures += 1


func _write(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()


func _dead_pid() -> int:
	var pid := 4000001
	while IrisCrashReport.is_running(pid):
		pid += 7
	return pid


func run() -> void:
	var dir := "user://crash_report_test"
	if DirAccess.dir_exists_absolute(dir):
		for f in DirAccess.get_files_at(dir):
			DirAccess.remove_absolute(dir.path_join(f))
	DirAccess.make_dir_recursive_absolute(dir)
	var dumps := ProjectSettings.globalize_path("user://crash_report_test_dumps")
	DirAccess.make_dir_recursive_absolute(dumps.path_join("pending"))
	IrisCrashReport.log_dir = dir

	var now := int(Time.get_unix_time_from_system())
	var dead := _dead_pid()
	var config_dir := ProjectSettings.globalize_path("res://config")
	_write(dir.path_join("iris-%d.running" % dead), JSON.stringify({
		"pid": dead, "started": now - 120, "startedText": "2026-12-17 10:00:00", "executable": "C:/Iris/Iris.exe",
		"arguments": "--fullscreen", "configDir": config_dir, "os": "Windows 10", "cpu": "Test CPU (8 threads)",
		"memory": 16e9, "godot": "4.7.2", "crashReportDir": dumps}))
	# A marker of a process that still runs (this one, under another name): not a crash
	_write(dir.path_join("iris-1.running"), JSON.stringify({"pid": OS.get_process_id(), "started": now}))
	_write(dir.path_join("godot2026-12-17T10.02.00.log"), "Godot Engine v4.7.2\nIrisCrashReport: run %d\nworking\n" % dead
		+ "CrashHandlerException: Program crashed\nEngine version: Godot Engine v4.7.2\nDumping the backtrace.\n"
		+ "[0] IrisFx::explode (iris_fx.cpp:42)\n-- END OF BACKTRACE --\n")
	_write(dir.path_join("godot2026-12-17T09.00.00.log"), "Godot Engine v4.7.2\nIrisCrashReport: run 12\n")
	_write(dumps.path_join("pending/0a1b.dmp"), "MDMP")
	for i in 11:
		_write(dir.path_join("crash-2020-01-%02d-000000.zip" % (i + 1)), "old")

	var reports := IrisCrashReport.collect()
	check(reports.size() == 1, "one report for the run that is gone (%d)" % reports.size())
	check(not FileAccess.file_exists(dir.path_join("iris-%d.running" % dead)), "its marker removed")
	check(FileAccess.file_exists(dir.path_join("iris-1.running")), "the marker of a running process kept")
	if reports.size() == 1:
		var zip := ZIPReader.new()
		check(zip.open(reports[0]) == OK, "the report is a zip (%s)" % reports[0].get_file())
		var files := zip.get_files()
		print("    ", ", ".join(files))
		check("report.txt" in files and "godot.log" in files, "report.txt and the run's log")
		check("config/config.yaml" in files and "config/sen_configuration.yaml" in files, "its configuration")
		check("dumps/0a1b.dmp" in files, "the Sen minidump of its time")
		var report := zip.read_file("report.txt").get_string_from_utf8()
		check(report.contains("Godot's crash handler reported a crash"), "the report says it crashed")
		check(report.contains("IrisFx::explode"), "the backtrace in the report")
		check(report.contains("pid %d" % dead) and report.contains("Test CPU"), "the run and the machine in the report")
		check(zip.read_file("godot.log").get_string_from_utf8().contains("run %d" % dead), "the log of that run, not another")
		zip.close()
		check(reports[0].get_file().begins_with("crash-"), "named crash-<date>-<time>.zip")
	var kept := Array(DirAccess.get_files_at(dir)).filter(func(f): return f.begins_with("crash-"))
	check(kept.size() == IrisCrashReport.KEEP, "the newest %d reports kept (%d)" % [IrisCrashReport.KEEP, kept.size()])
	check(not FileAccess.file_exists(dir.path_join("crash-2020-01-01-000000.zip")), "the oldest removed")

	var marker := IrisCrashReport.arm(config_dir)
	check(not marker.is_empty() and FileAccess.file_exists(marker), "arm() writes this run's marker")
	var data = JSON.parse_string(FileAccess.get_file_as_string(marker))
	check(data is Dictionary and int(data.pid) == OS.get_process_id() and data.configDir == config_dir, "with its pid and configuration")
	check(IrisCrashReport.collect().is_empty(), "this run's own marker is no crash")
	IrisCrashReport.disarm()
	check(not FileAccess.file_exists(marker), "disarm() removes it")

	IrisCrashReport.log_dir = IrisCrashReport.LOG_DIR
	print("test_crash_report: %s" % ("PASS" if _failures == 0 else "%d FAILED" % _failures))
	quit(0 if _failures == 0 else 1)
