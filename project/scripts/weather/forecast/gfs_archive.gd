class_name GfsArchive
extends RefCounted
## The American weather forecast GFS (NOAA), from its free archive on Amazon's servers: no account, no key. It goes from January
## 2021 to some hours ago, and with the newest forecast 16 days ahead. Every 3 hours, every half degree (about 50 km).
##
## Of a file of some 150 MB only the needed fields are fetched, about 6 MB for each 3 hours; they stay in user://weather. All
## functions that fetch wait for the network: call them on a thread.
##
## https://registry.opendata.aws/noaa-gfs-bdp-pds (open data of the U.S. government, no limits on its use; NOAA is to be named).

const HOST := "noaa-gfs-bdp-pds.s3.amazonaws.com"
const CACHE := "user://weather"
const STEP := 3 * 3600
const CYCLE := 6 * 3600
const FIRST := 1609459200 # 2021-01-01
const LAST_HOUR := 384
## Folders had no atmos/ before this day.
const ATMOS_FROM := 1616371200 # 2021-03-22
## Megabytes kept on the disk.
const MOST_KEPT := 400
const TIMEOUT := 20.0
## Pressure (hPa) of the levels whose clouds are read.
const LEVELS: Array[int] = [1000, 975, 950, 925, 900, 850, 800, 750, 700, 650, 600, 550, 500, 450, 400, 350, 300, 250, 200, 150]
## Name in a column -> how the index of the files calls it.
const FIELDS := {
	"pressure": "PRMSL:mean sea level", "visibility": "VIS:surface", "ground": "HGT:surface", "snow": "SNOD:surface",
	"temperature": "TMP:2 m above ground", "humidity": "RH:2 m above ground", "wind_east": "UGRD:10 m above ground",
	"wind_north": "VGRD:10 m above ground", "rain": "PRATE:surface", "is_snow": "CSNOW:surface", "unstable": "CAPE:surface",
	"freezing": "HGT:0C isotherm", "land": "LAND:surface", "east_850": "UGRD:850 mb", "north_850": "VGRD:850 mb",
	"east_500": "UGRD:500 mb", "north_500": "VGRD:500 mb",
}

## What went wrong with the last fetch, or empty.
var error := ""
## Share of the fields of the last fetch that are there, for who waits.
var progress := 0.0
## Set to stop a fetch.
var cancelled := false

var _http: HTTPClient
var _newest := 0 # newest cycle that is there, as far as known


## The 3-hour step at or before a time (Unix seconds).
static func step_before(time: float) -> int:
	return floori(time / STEP) * STEP


## The run of the model and the hour of its forecast for a step: the third or sixth hour of the last run before it, or a later one of `newest`.
static func run_of(step: int, newest := 0) -> Vector2i:
	var cycle := floori((step - STEP) / float(CYCLE)) * CYCLE
	if newest > 0:
		cycle = mini(cycle, newest)
	return Vector2i(cycle, (step - cycle) / 3600)


static func path_of(run: Vector2i) -> String:
	var t := Time.get_datetime_dict_from_unix_time(run.x)
	return "/gfs.%04d%02d%02d/%02d/%sgfs.t%02dz.pgrb2.0p50.f%03d" % [t.year, t.month, t.day, t.hour,
			"atmos/" if run.x >= ATMOS_FROM else "", t.hour, run.y]


## Wanted records of an index file: name -> Vector2i(first byte, last byte; -1: to the end).
static func records(index: String) -> Dictionary:
	var wanted := {}
	for key in FIELDS:
		wanted[FIELDS[key]] = key
	for level in LEVELS:
		wanted["TCDC:%d mb" % level] = "cover_%d" % level
	var out := {}
	var open := "" # the record whose end is the next one's start
	for line in index.split("\n", false):
		var part := line.split(":")
		if part.size() < 6:
			continue
		var from := int(part[1])
		if open != "" and from > out[open].x:
			out[open].y = from - 1
			open = ""
		var key: String = wanted.get(part[3] + ":" + part[4], "")
		# The value of the hour itself, not an average or an extreme
		if key != "" and not out.has(key) and (part[5] == "anl" or part[5].ends_with(" hour fcst")) and not "-" in part[5]:
			out[key] = Vector2i(from, -1)
			open = key
	return out


## The fields of a step: name -> Grib2Field, empty with an `error`. Waits for the network.
func fetch(step: int, south := -90.0) -> Dictionary:
	error = ""
	progress = 0.0
	if step < FIRST + STEP:
		error = "the archive begins on 1 January 2021"
		return {}
	if _newest == 0:
		_newest = floori(Time.get_unix_time_from_system() / CYCLE) * CYCLE
	var run := run_of(step, _newest)
	var index := PackedByteArray()
	# The newest runs take some hours until they are there
	for attempt in 8:
		if run.y > LAST_HOUR:
			break
		index = _piece(path_of(run) + ".idx")
		if not index.is_empty() or cancelled or error != "404":
			break
		error = ""
		run = Vector2i(run.x - CYCLE, run.y + CYCLE / 3600)
		_newest = mini(_newest, run.x) if step > _newest else _newest
	if index.is_empty():
		if error in ["", "404"]:
			error = "the archive has nothing for %s" % Time.get_datetime_string_from_unix_time(step, true)
		return {}
	var wanted := records(index.get_string_from_ascii())
	var messages := {}
	for key in wanted:
		if cancelled:
			error = "stopped"
			return {}
		var bytes := _piece(path_of(run), wanted[key])
		if bytes.is_empty():
			return {}
		messages[key] = bytes
		progress = float(messages.size()) / wanted.size()
	var keys := messages.keys()
	var read := []
	read.resize(keys.size())
	var task := WorkerThreadPool.add_group_task(func(i: int) -> void: read[i] = Grib2Field.read(messages[keys[i]], south), keys.size(), 3, false, "Fields of the forecast")
	WorkerThreadPool.wait_for_group_task_completion(task)
	var out := {}
	for i in keys.size():
		if read[i].error.is_empty():
			out[keys[i]] = read[i]
		else:
			push_warning("GfsArchive: %s of %s: %s" % [keys[i], path_of(run), read[i].error])
	if not out.has("cover_500"):
		error = "the file has no clouds"
		return {}
	return out


## What the fields tell at a place: name -> number, "cover" (percent at each of LEVELS), "around" (height and snow (m) of the
## points of the grid around: Array of Vector2).
static func column(fields: Dictionary, latitude: float, longitude: float) -> Dictionary:
	var out := {"around": []}
	for key in FIELDS:
		out[key] = fields[key].at(latitude, longitude) if fields.has(key) else NAN
	var cover := PackedFloat32Array()
	for level in LEVELS:
		var field: Grib2Field = fields.get("cover_%d" % level)
		var v := field.at(latitude, longitude) if field != null else 0.0
		cover.append(0.0 if is_nan(v) else clampf(v, 0.0, 100.0))
	out["cover"] = cover
	var snow: Grib2Field = fields.get("snow")
	var ground: Grib2Field = fields.get("ground")
	if snow != null and ground != null:
		var x := roundi(fposmod(longitude - snow.west, 360.0) / snow.step.x)
		var y := roundi((snow.north - latitude) / snow.step.y)
		for j in range(-2, 3):
			for i in range(-2, 3):
				var depth := snow.point(x + i, y + j)
				if not is_nan(depth):
					out.around.append(Vector2(ground.point(x + i, y + j), depth))
		if is_nan(out.snow): # by the sea some points have none
			out.snow = 0.0
			for a in out.around:
				out.snow += a.y / out.around.size()
	return out


# --- Files --------------------------------------------------------------------------------

func _piece(path: String, span := Vector2i(0, -1)) -> PackedByteArray:
	var file := "%s/%s.%d" % [CACHE, path.trim_prefix("/").replace("/", "_"), span.x]
	if FileAccess.file_exists(file):
		return FileAccess.get_file_as_bytes(file)
	var answer := PackedByteArray()
	for attempt in 3:
		answer = _ask(path, span)
		if not answer.is_empty() or cancelled or error == "404":
			break
		_http = null
		OS.delay_msec(500 * (attempt + 1))
	if answer.is_empty():
		return answer
	error = ""
	DirAccess.make_dir_recursive_absolute(CACHE)
	var out := FileAccess.open(file + ".part", FileAccess.WRITE)
	if out != null:
		out.store_buffer(answer)
		out.close()
		DirAccess.rename_absolute(file + ".part", file)
	return answer


func _ask(path: String, span: Vector2i) -> PackedByteArray:
	var none := PackedByteArray()
	if _http == null or _http.get_status() != HTTPClient.STATUS_CONNECTED:
		_http = HTTPClient.new()
		_http.read_chunk_size = 262144
		_use_proxy(_http)
		if _http.connect_to_host(HOST, 443, _certificates()) != OK or not _wait([HTTPClient.STATUS_RESOLVING, HTTPClient.STATUS_CONNECTING]) \
				or _http.get_status() != HTTPClient.STATUS_CONNECTED:
			error = "no connection to %s" % HOST
			return none
	var headers := PackedStringArray(["User-Agent: Iris", "Accept: */*"])
	if span != Vector2i(0, -1):
		headers.append("Range: bytes=%d-%s" % [span.x, str(span.y) if span.y >= 0 else ""])
	if _http.request(HTTPClient.METHOD_GET, path, headers) != OK or not _wait([HTTPClient.STATUS_REQUESTING]):
		error = "%s does not answer" % HOST
		return none
	var code := _http.get_response_code()
	var out := PackedByteArray()
	while _http.get_status() == HTTPClient.STATUS_BODY:
		_http.poll()
		var piece := _http.read_response_body_chunk()
		if piece.is_empty():
			if cancelled:
				return none
			OS.delay_msec(2)
		out.append_array(piece)
	if code == 404 or code == 403: # (without the right to list its files the server says 403 for a missing one)
		error = "404"
		return none
	if code != 200 and code != 206:
		error = "%s answers %d" % [HOST, code]
		return none
	if span.y >= 0 and out.size() != span.y - span.x + 1:
		error = "cut off"
		return none
	return out


func _wait(states: Array) -> bool:
	var start := Time.get_ticks_msec()
	while _http.get_status() in states:
		_http.poll()
		OS.delay_msec(2)
		if cancelled or Time.get_ticks_msec() - start > TIMEOUT * 1000.0:
			return false
	return _http.get_status() in [HTTPClient.STATUS_CONNECTED, HTTPClient.STATUS_BODY]


## Behind a proxy (HTTPS_PROXY) as other programs do it.
static func _use_proxy(http: HTTPClient) -> void:
	var proxy := OS.get_environment("HTTPS_PROXY") if OS.has_environment("HTTPS_PROXY") else OS.get_environment("https_proxy")
	proxy = proxy.trim_prefix("http://").trim_suffix("/")
	if ":" in proxy and not "@" in proxy:
		http.set_https_proxy(proxy.get_slice(":", 0), int(proxy.get_slice(":", 1)))


## Certificates of the company's own (SSL_CERT_FILE), or Godot's.
static func _certificates() -> TLSOptions:
	var file := OS.get_environment("SSL_CERT_FILE")
	if file != "":
		var own := X509Certificate.new()
		if own.load(file) == OK:
			return TLSOptions.client(own)
	return TLSOptions.client()


## Deletes the oldest files when there are too many. Nothing may be fetching.
static func tidy() -> void:
	var files := []
	var total := 0
	for name in DirAccess.get_files_at(CACHE) if DirAccess.dir_exists_absolute(CACHE) else PackedStringArray():
		var path := CACHE + "/" + name
		var size := FileAccess.get_size(path)
		files.append([FileAccess.get_modified_time(path), size, path])
		total += size
	files.sort()
	for f in files:
		if total <= MOST_KEPT * 1000000:
			break
		DirAccess.remove_absolute(f[2])
		total -= f[1]
