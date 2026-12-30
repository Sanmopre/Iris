class_name IrisStatusSampler
extends RefCounted
## Fills the properties of iris.IrisStatus (status.stl) from what Godot reports about the machine and the engine.
##
##   gpu    brand = video adapter name, rhi = rendering driver (vulkan, d3d12, opengl3), allocatedVRAM = video memory
##          Godot has allocated. dedicatedVRAM: Godot does not report it (0).
##   cpu    brand = processor name, vendor from it; logicalCores = OS.get_processor_count(). physicalCores,
##          modelId and microcodeRevision: from /proc/cpuinfo on Linux; elsewhere Godot does not know them (0). usage = % of the frame the main thread spent in process + physics,
##          usageRelative = usage / logicalCores.
##   memory physicalMemory from OS.get_memory_info() (total = physical, available = free, used = total - free,
##          peaked = most used seen); virtualMemory: used and peaked = this process' memory as Godot counts it (static
##          memory), available = memory the system can still commit (OS "available", page file included), total =
##          used + available. memoryPressureStatus from the available fraction: nominal > 20 %,
##          warning > 10 %, critical below.
##   engine framesPerSecond, deltaTime (ms), threadTime (ms): game = process + physics, render = CPU time of the
##          window's rendering, rhi = frame setup on the render thread, gpu = GPU time of the window's rendering.
##          targetFramesPerSecond = Engine.max_fps, or the screen's refresh rate with V-Sync, the lower; lateFrames =
##          frames (counted by frame(), every frame, in real time: Godot smooths its delta) longer than 1.5 target
##          periods; longestFrameTime = the longest frame since the previous engine_info().

const GB := 1024.0 * 1024.0 * 1024.0

static var _cpu := {} # physicalCores, modelId, microcodeRevision
var _peak_physical_used := 0.0
var _measuring: RID
var _last_frame_usec := 0
var _late_frames := 0
var _longest_usec := 0


## The rate Iris holds (frames per second; 0 = none): Engine.max_fps, or the screen's refresh rate with V-Sync.
static func target_fps() -> int:
	var fps := Engine.max_fps
	if DisplayServer.get_name() != "headless" and DisplayServer.window_get_vsync_mode() != DisplayServer.VSYNC_DISABLED:
		var refresh := roundi(DisplayServer.screen_get_refresh_rate())
		if refresh > 0:
			fps = refresh if fps <= 0 else mini(fps, refresh)
	return maxi(fps, 0)


## Called every frame: counts the late frames (real time between calls longer than 1.5 target periods).
func frame(now_usec := Time.get_ticks_usec()) -> void:
	if _last_frame_usec > 0:
		var interval := now_usec - _last_frame_usec
		_longest_usec = maxi(_longest_usec, interval)
		var fps := target_fps()
		if fps > 0 and interval > 1.5e6 / fps:
			_late_frames += 1
	_last_frame_usec = now_usec


## Late frames counted so far.
func late_frames() -> int:
	return _late_frames


func gpu_info() -> Dictionary:
	var driver := ""
	if RenderingServer.has_method(&"get_current_rendering_driver_name"):
		driver = RenderingServer.call(&"get_current_rendering_driver_name")
	else:
		driver = str(ProjectSettings.get_setting("rendering/rendering_device/driver", ""))
	return {
		"brand": RenderingServer.get_video_adapter_name(),
		"rhi": driver,
		"dedicatedVRAM": 0.0,
		"allocatedVRAM": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / GB,
	}


func cpu_info(usage := 0.0) -> Dictionary:
	var brand := OS.get_processor_name()
	var lower := brand.to_lower()
	var vendor := "GenuineIntel" if "intel" in lower else "AuthenticAMD" if "amd" in lower \
		else "Apple" if "apple" in lower else "ARM" if "arm" in lower else ""
	var cores := OS.get_processor_count()
	if _cpu.is_empty():
		_cpu = parse_cpuinfo(FileAccess.get_file_as_string("/proc/cpuinfo") if OS.get_name() == "Linux" else "")
	return {
		"brand": brand,
		"vendor": vendor,
		"modelId": _cpu.modelId,
		"microcodeRevision": _cpu.microcodeRevision,
		"physicalCores": _cpu.physicalCores,
		"logicalCores": cores,
		"usage": usage,
		"usageRelative": usage / maxf(cores, 1),
	}


## What Linux says of the processor; 0 for what it does not say. Cores are told apart by socket and core number: their
## hardware threads are listed one by one.
static func parse_cpuinfo(text: String) -> Dictionary:
	var out := {"physicalCores": 0, "modelId": 0, "microcodeRevision": 0}
	var cores := {}
	var socket := "0"
	for line in text.split("\n"):
		var value := line.get_slice(":", 1).strip_edges()
		match line.get_slice(":", 0).strip_edges():
			"physical id":
				socket = value
			"core id":
				cores[socket + "/" + value] = true
			"model":
				out.modelId = value.to_int()
			"microcode":
				out.microcodeRevision = value.hex_to_int()
	out.physicalCores = cores.size()
	return out


func memory_info() -> Dictionary:
	var info := OS.get_memory_info()
	var total := maxf(float(info.get("physical", -1)), 0.0) / GB
	var available := maxf(float(info.get("free", -1)), 0.0) / GB
	var commit_available := maxf(float(info.get("available", -1)), 0.0) / GB
	var process_used := OS.get_static_memory_usage() / GB
	var used := maxf(total - available, 0.0)
	_peak_physical_used = maxf(_peak_physical_used, used)
	var pressure := SenStatus.MemoryPressureStatus.unknown
	if total > 0.0:
		var fraction := available / total
		pressure = SenStatus.MemoryPressureStatus.nominal if fraction > 0.2 \
			else SenStatus.MemoryPressureStatus.warning if fraction > 0.1 else SenStatus.MemoryPressureStatus.critical
	return {
		"memoryPressureStatus": pressure,
		"physicalMemory": {"available": available, "used": used, "peaked": _peak_physical_used, "total": total},
		"virtualMemory": {
			"available": commit_available,
			"used": process_used,
			"peaked": OS.get_static_memory_peak_usage() / GB,
			"total": process_used + commit_available,
		},
	}


## Main thread busy time over the frame, %.
func main_thread_usage(delta: float) -> float:
	var busy := Performance.get_monitor(Performance.TIME_PROCESS) + Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)
	return clampf(busy / maxf(delta, 1e-6) * 100.0, 0.0, 100.0)


func engine_info(viewport: Viewport, delta: float) -> Dictionary:
	var rid := viewport.get_viewport_rid()
	if rid != _measuring:
		RenderingServer.viewport_set_measure_render_time(rid, true)
		_measuring = rid
	var game := (Performance.get_monitor(Performance.TIME_PROCESS) + Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)) * 1000.0
	return {
		"framesPerSecond": clampi(roundi(Engine.get_frames_per_second()), 0, 65535),
		"deltaTime": delta * 1000.0,
		"threadTime": {
			"game": game,
			"render": RenderingServer.viewport_get_measured_render_time_cpu(rid),
			"rhi": RenderingServer.get_frame_setup_time_cpu(),
			"gpu": RenderingServer.viewport_get_measured_render_time_gpu(rid),
		},
		"targetFramesPerSecond": clampi(target_fps(), 0, 65535),
		"lateFrames": _late_frames,
		"longestFrameTime": _take_longest() / 1000.0,
	}


func _take_longest() -> int:
	var longest := _longest_usec
	_longest_usec = 0
	return longest
