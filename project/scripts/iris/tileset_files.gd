class_name TilesetFiles
## The JSON files that lie beside the tiles of a tileset, on this computer or on the web.


## The content of the file, or null when it cannot be read. `node`: any node of the scene, for the request over the web.
static func json(node: Node, url: String) -> Variant:
	if not (url.begins_with("http://") or url.begins_with("https://")):
		var path := url.trim_prefix("file:///") if OS.get_name() == "Windows" else url.trim_prefix("file://")
		return JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
	var request := HTTPRequest.new()
	request.use_threads = true
	node.add_child(request)
	var parsed: Variant = null
	if request.request(url) == OK:
		var answer: Array = await request.request_completed
		if answer[0] == HTTPRequest.RESULT_SUCCESS and answer[1] == 200:
			var body: PackedByteArray = answer[3]
			if body.size() > 2 and body[0] == 0x1f and body[1] == 0x8b: # stored gzipped
				body = body.decompress_dynamic(-1, FileAccess.COMPRESSION_GZIP)
			parsed = JSON.parse_string(body.get_string_from_utf8())
	request.queue_free()
	return parsed
