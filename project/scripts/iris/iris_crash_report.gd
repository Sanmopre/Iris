class_name IrisCrashReport
## Crash reports: what a run that did not end cleanly leaves behind, zipped in the log folder.
##
## Every run writes a marker, user://logs/iris-<pid>.running (when it started, the configuration folder, the machine),
## and removes it when Iris quits normally (IrisConfig._exit_tree). At the next start, a marker whose process is gone
## is a run that crashed (or was killed): IrisCrashReport.collect() zips, into user://logs/crash-<date>-<time>.zip:
##   report.txt       when it started and how long it ran, the executable, the machine, the configuration folder, and
##                    the end of its log (where Godot's crash handler prints the backtrace)
##   godot.log        that run's log (Godot rotates it to godot<date>.log when the next run starts)
##   config/*.yaml    its configuration folder as it is now
##   dumps/*.dmp      Sen's minidumps written while it ran (crashReportDir, else the temporary folder's pending/)
## The ten newest reports are kept. The log folder is Godot's user://logs (on Windows
## %APPDATA%\Godot\app_userdata\Iris\logs, on Linux ~/.local/share/godot/app_userdata/Iris/logs).
## One marker per process, so several Iris on one machine (one per channel) each report their own crash.

const LOG_DIR := "user://logs"
## The folder used (tests point it elsewhere).
static var log_dir := LOG_DIR
const KEEP := 10
## Lines of the crashed run's log copied into report.txt.
const TAIL_LINES := 80


## Writes this run's marker. Returns its path ("" if the log folder cannot be written).
static func arm(config_dir: String) -> String:
	DirAccess.make_dir_recursive_absolute(log_dir)
	var pid := OS.get_process_id()
	var path := log_dir.path_join("iris-%d.running" % pid)
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return ""
	f.store_string(JSON.stringify({
		"pid": pid,
		"started": Time.get_unix_time_from_system(),
		"startedText": Time.get_datetime_string_from_system(false, true),
		"executable": OS.get_executable_path(),
		"arguments": " ".join(OS.get_cmdline_args()),
		"configDir": config_dir,
		"os": "%s %s" % [OS.get_name(), OS.get_version()],
		"cpu": "%s (%d threads)" % [OS.get_processor_name(), OS.get_processor_count()],
		"memory": OS.get_memory_info().get("physical", 0),
		"godot": Engine.get_version_info().get("string", ""),
		"crashReportDir": _sen_dump_dir(config_dir),
	}, "  "))
	f.close()
	# The pid in this run's log, so the report finds its log among the rotated ones
	print("IrisCrashReport: run %d" % pid)
	return ProjectSettings.globalize_path(path)


## Removes this run's marker: it ended cleanly.
static func disarm() -> void:
	DirAccess.remove_absolute(log_dir.path_join("iris-%d.running" % OS.get_process_id()))


## Turns the markers of runs that are gone into crash reports. Returns the reports' paths.
static func collect() -> PackedStringArray:
	var reports: PackedStringArray = []
	var own := "iris-%d.running" % OS.get_process_id()
	for file_name in DirAccess.get_files_at(log_dir):
		if not file_name.begins_with("iris-") or file_name.get_extension() != "running" or file_name == own:
			continue
		var marker_path := log_dir.path_join(file_name)
		var marker = JSON.parse_string(FileAccess.get_file_as_string(marker_path))
		if not marker is Dictionary:
			DirAccess.remove_absolute(marker_path)
			continue
		var pid := int(marker.get("pid", 0))
		if pid > 0 and is_running(pid):
			continue # another Iris that is still running
		var report := _write_report(marker)
		DirAccess.remove_absolute(marker_path)
		if not report.is_empty():
			reports.append(report)
	_prune()
	return reports


static func _write_report(marker: Dictionary) -> String:
	var stamp := _local(int(marker.get("started", 0))).replace(":", "").replace(" ", "-")
	var path := log_dir.path_join("crash-%s.zip" % stamp)
	var zip := ZIPPacker.new()
	if zip.open(path) != OK:
		return ""
	var pid := int(marker.get("pid", 0))
	var log_path := _find_log(pid)
	var log_text := FileAccess.get_file_as_string(log_path) if not log_path.is_empty() else ""
	var lines := log_text.split("\n")
	var tail := "\n".join(lines.slice(maxi(0, lines.size() - TAIL_LINES)))
	var ended := FileAccess.get_modified_time(log_path) if not log_path.is_empty() else 0
	var started := int(marker.get("started", 0))
	var crashed := log_text.contains("Program crashed") or log_text.contains("CrashHandlerException") \
		or log_text.contains("Dumping the backtrace")

	var report := PackedStringArray([
		"Iris crash report",
		"",
		"A run of Iris did not end cleanly: %s." % ("Godot's crash handler reported a crash (backtrace below)" if crashed
			else "no crash in its log, so it was killed, lost power, or crashed before the log was written"),
		"",
		"Started:        %s (pid %d)" % [marker.get("startedText", ""), pid],
		"Last log write: %s%s" % [_local(ended) if ended > 0 else "unknown",
			(" (%d s after the start)" % (ended - started)) if ended > 0 and started > 0 else ""],
		"Executable:     %s" % marker.get("executable", ""),
		"Arguments:      %s" % marker.get("arguments", ""),
		"Configuration:  %s" % marker.get("configDir", ""),
		"Machine:        %s; %s; %.1f GB" % [marker.get("os", ""), marker.get("cpu", ""), float(marker.get("memory", 0)) / 1e9],
		"Godot:          %s" % marker.get("godot", ""),
		"Log:            %s" % (ProjectSettings.globalize_path(log_path) if not log_path.is_empty() else "not found (rotated away?)"),
		"",
		"--- The last %d lines of its log ---" % TAIL_LINES,
		tail if not tail.is_empty() else "(no log)",
	])
	_add(zip, "report.txt", "\n".join(report).to_utf8_buffer())
	if not log_text.is_empty():
		_add(zip, "godot.log", log_text.to_utf8_buffer())
	var config_dir := str(marker.get("configDir", ""))
	if not config_dir.is_empty() and DirAccess.dir_exists_absolute(config_dir):
		for file_name in DirAccess.get_files_at(config_dir):
			if file_name.get_extension() in ["yaml", "json"]:
				_add(zip, "config/" + file_name, FileAccess.get_file_as_bytes(config_dir.path_join(file_name)))
	for dump in _dumps(str(marker.get("crashReportDir", "")), started, ended):
		_add(zip, "dumps/" + dump.get_file(), FileAccess.get_file_as_bytes(dump))
	zip.close()
	return ProjectSettings.globalize_path(path)


## A unix time as local "YYYY-MM-DD HH:MM:SS".
static func _local(unix: int) -> String:
	var bias := int(Time.get_time_zone_from_system().get("bias", 0))
	return Time.get_datetime_string_from_unix_time(unix + bias * 60, true)


static func _add(zip: ZIPPacker, name: String, data: PackedByteArray) -> void:
	zip.start_file(name)
	zip.write_file(data)
	zip.close_file()


## Whether a process with this pid runs. On Linux Godot's OS.is_process_running only knows its own children (any
## other pid is "not running", with an error), so there /proc tells.
static func is_running(pid: int) -> bool:
	if DirAccess.dir_exists_absolute("/proc/self"):
		return DirAccess.dir_exists_absolute("/proc/%d" % pid)
	return OS.is_process_running(pid)


## The log of the run with this pid: the newest of Godot's logs that says "IrisCrashReport: run <pid>".
static func _find_log(pid: int) -> String:
	var needle := "IrisCrashReport: run %d" % pid
	var candidates: Array = []
	for file_name in DirAccess.get_files_at(log_dir):
		if file_name.begins_with("godot") and file_name.get_extension() == "log":
			var path := log_dir.path_join(file_name)
			candidates.append([FileAccess.get_modified_time(path), path])
	candidates.sort_custom(func(a, b): return a[0] > b[0])
	for entry in candidates:
		var f := FileAccess.open(entry[1], FileAccess.READ)
		if f == null:
			continue
		# The marker line is near the top of the log
		for i in 400:
			if f.eof_reached():
				break
			if f.get_line().contains(needle):
				return entry[1]
	return ""


## Where Sen puts its minidumps: the kernel's crashReportDir (boot.yaml), else the temporary folder.
static func _sen_dump_dir(config_dir: String) -> String:
	var boot = SenLocalObject.read_yaml(config_dir.path_join("boot.yaml")) if not config_dir.is_empty() \
		and FileAccess.file_exists(config_dir.path_join("boot.yaml")) else null
	if boot is Dictionary and boot.get("kernel") is Dictionary and not str(boot.kernel.get("crashReportDir", "")).is_empty():
		return str(boot.kernel["crashReportDir"])
	for name in ["TEMP", "TMP", "TMPDIR"]:
		if not OS.get_environment(name).is_empty():
			return OS.get_environment(name)
	return "/tmp"


## Minidumps (pending/*.dmp) written between the start and a minute after the last log write.
static func _dumps(dump_dir: String, started: int, ended: int) -> PackedStringArray:
	var found: PackedStringArray = []
	var pending := dump_dir.path_join("pending")
	if dump_dir.is_empty() or not DirAccess.dir_exists_absolute(pending):
		return found
	var until := (ended if ended > 0 else int(Time.get_unix_time_from_system())) + 60
	for file_name in DirAccess.get_files_at(pending):
		if file_name.get_extension() != "dmp":
			continue
		var t := FileAccess.get_modified_time(pending.path_join(file_name))
		if t >= started and t <= until:
			found.append(pending.path_join(file_name))
	return found


## Keeps the newest KEEP reports.
static func _prune() -> void:
	var reports: PackedStringArray = []
	for file_name in DirAccess.get_files_at(log_dir):
		if file_name.begins_with("crash-") and file_name.get_extension() == "zip":
			reports.append(file_name)
	reports.sort()
	for i in maxi(0, reports.size() - KEEP):
		DirAccess.remove_absolute(log_dir.path_join(reports[i]))
