class_name IrisStatusSampler
extends RefCounted
## Fills the properties of iris.IrisStatus (status.stl) from what Godot reports about the machine and the engine.
##
##   gpu    brand = video adapter name, rhi = rendering driver (vulkan, d3d12, opengl3), allocatedVRAM = video memory
##          Godot has allocated. dedicatedVRAM: Godot does not report it (0).
##   cpu    brand = processor name, vendor from it; logicalCores = OS.get_processor_count(). Godot reports no physical
##          core count, model, microcode or process CPU time: physicalCores = logicalCores, modelId and
##          microcodeRevision 0, usage = % of the frame the main thread spent in process + physics,
##          usageRelative = usage / logicalCores.
##   memory physicalMemory from OS.get_memory_info() (total = physical, available = free, used = total - free,
##          peaked = most used seen); virtualMemory: used and peaked = this process' memory as Godot counts it (static
##          memory), available = memory the system can still commit (OS "available", page file included), total =
##          used + available. memoryPressureStatus from the available fraction: nominal > 20 %,
##          warning > 10 %, critical below.
##   engine framesPerSecond, deltaTime (ms), threadTime (ms): game = process + physics, render = CPU time of the
##          window's rendering, rhi = frame setup on the render thread, gpu = GPU time of the window's rendering.

const GB := 1024.0 * 1024.0 * 1024.0

var _peak_physical_used := 0.0
var _measuring: RID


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
	return {
		"brand": brand,
		"vendor": vendor,
		"modelId": 0,
		"microcodeRevision": 0,
		"physicalCores": cores,
		"logicalCores": cores,
		"usage": usage,
		"usageRelative": usage / maxf(cores, 1),
	}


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
	}
