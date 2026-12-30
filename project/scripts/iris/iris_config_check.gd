class_name IrisConfigCheck
## Checks Iris' configuration folder against the JSON schemas Sen generates from the STL (tools/gen_schemas.sh):
##   config.yaml and its includes  res://schemas/iris_config.json  (iris.config.Configuration)
##   boot.yaml                     res://schemas/sen_config.json   (the Sen kernel configuration: kernel, load)
##   extensions.yaml               res://schemas/sen_config.json   (objects: classes of the iris package)
## Reports unknown keys (with the closest known one), values of the wrong type, enumerators that do not exist, numbers
## out of range, duplicated keys (which the YAML loader merges without a word), included files that are missing, and
## (warnings) a tileset or models folder that is not there.
##
## Sen's schemas leave objects open (no additionalProperties); here every object is closed: a struct or a class has
## exactly the fields its STL declares, so any other key is a typo. Scalars may arrive as strings (Sen's YAML loader
## does not type them): "1920" is an integer, "true" a boolean.
##
## IrisConfig runs it at every start (problems go to the log as warnings) and `Iris --check-config` runs only it: it
## prints the report and exits with 0 (no errors), 1 (errors) or 2 (no configuration folder).

const IRIS_SCHEMA := "res://schemas/iris_config.json"
const SEN_SCHEMA := "res://schemas/sen_config.json"
## Keys of an object entry that are not properties of its class.
const OBJECT_KEYS: PackedStringArray = ["name", "class", "bus"]
## Top-level keys of a Sen kernel configuration besides the schema's (kernel, load, build).
const KERNEL_EXTRA_KEYS: PackedStringArray = ["include", "objects"]

## One problem: {"level": "error" | "warning", "file": file name, "path": "a.b[2].c", "message": text}
const Config := preload("res://scripts/iris_config.gd")

var problems: Array[Dictionary] = []

var _defs := {}
var _file := ""


## Checks the folder; returns the problems (also in `problems`).
func check(config_dir: String) -> Array[Dictionary]:
	problems.clear()
	if not _load_schemas():
		return problems
	var main := config_dir.path_join("config.yaml")
	var configuration: Dictionary = _defs.get("iris.config.Configuration", {})
	if FileAccess.file_exists(main):
		_check_main(config_dir, main, configuration)
	else:
		_problem("error", "config.yaml", "", "missing: Iris reads its configuration from config.yaml")
	var boot := config_dir.path_join("boot.yaml")
	if FileAccess.file_exists(boot):
		_check_kernel(boot)
	var extensions := config_dir.path_join("extensions.yaml")
	if FileAccess.file_exists(extensions):
		_check_objects(extensions)
	return problems


func error_count() -> int:
	return problems.filter(func(p): return p.level == "error").size()


## The problems as lines: "error: display_configuration.yaml: displayConfiguration.viewports[0].camer: unknown key ...".
func report() -> PackedStringArray:
	var lines: PackedStringArray = []
	for p in problems:
		var where: String = p.file + (": " + p.path if not p.path.is_empty() else "")
		lines.append("%s: %s: %s" % [p.level, where, p.message])
	return lines


func _load_schemas() -> bool:
	for path in [IRIS_SCHEMA, SEN_SCHEMA]:
		var text := FileAccess.get_file_as_string(path)
		var parsed = JSON.parse_string(text) if not text.is_empty() else null
		if not parsed is Dictionary:
			_problem("error", path.get_file(), "", "cannot read the schema (run tools/gen_schemas.sh)")
			return false
		var defs = parsed.get("$defs", {})
		for key in defs:
			_defs[key] = defs[key]
		if path == SEN_SCHEMA:
			_defs["#kernel"] = {"type": "object", "properties": parsed.get("properties", {})}
	return true


## A file of config.yaml's set: its values against iris.config.Configuration (each file holds some of its keys).
func _check_file(path: String, schema: Dictionary) -> void:
	_file = path.get_file()
	_check_duplicates(path)
	var values = _read(path)
	if values == null:
		return
	_validate(values, schema, "")


func _check_kernel(path: String) -> void:
	_file = path.get_file()
	_check_duplicates(path)
	var values = _read(path)
	if not values is Dictionary:
		return
	var root: Dictionary = _defs["#kernel"].duplicate(true)
	for key in KERNEL_EXTRA_KEYS:
		root.properties[key] = {}
	_validate(values, root, "")


## extensions.yaml: objects of the iris package's classes (name, class, bus and the class' properties).
func _check_objects(path: String) -> void:
	_file = path.get_file()
	_check_duplicates(path)
	var values = _read(path)
	if not values is Dictionary:
		return
	for key in values:
		if str(key) != "objects":
			_unknown(str(key), "", PackedStringArray(["objects"]))
	var objects = values.get("objects", [])
	if not objects is Array:
		_problem("error", _file, "objects", "must be a list")
		return
	var names := {}
	for i in objects.size():
		var entry = objects[i]
		var at := "objects[%d]" % i
		if not entry is Dictionary:
			_problem("error", _file, at, "must be a map (name, class, bus and the class' properties)")
			continue
		var object_name := str(entry.get("name", ""))
		if object_name.is_empty():
			_problem("error", _file, at, "has no name")
		elif names.has(object_name):
			_problem("error", _file, at + ".name", "%s is used twice" % object_name)
		names[object_name] = true
		var cls := str(entry.get("class", ""))
		var schema: Dictionary = _defs.get(cls, {})
		if schema.is_empty() or not schema.has("x-is-interface"):
			_problem("error", _file, at + ".class", "%s is not a class of the iris or ig_interface packages" % cls)
			continue
		var closed := schema.duplicate(true)
		for key in OBJECT_KEYS:
			closed.properties[key] = {"type": "string"}
		closed.erase("required")
		_validate(entry, closed, at)


func _read(path: String) -> Variant:
	var values = SenLocalObject.read_yaml(path)
	if values == null:
		_problem("error", path.get_file(), "", "cannot be read as YAML (see the error above)")
	return values


## config.yaml and the files it includes. The YAML loader merges the includes into config.yaml's values (and fails
## on a missing one), so each included file is checked alone, and config.yaml's own keys from a copy without include.
func _check_main(config_dir: String, main: String, configuration: Dictionary) -> void:
	_file = "config.yaml"
	_check_duplicates(main)
	var merged := {}
	var origin := {}
	for included in _includes(main):
		var path := config_dir.path_join(included)
		if not FileAccess.file_exists(path):
			_problem("error", "config.yaml", "include", "%s does not exist" % included)
			continue
		_check_file(path, configuration)
		var values = SenLocalObject.read_yaml(path)
		if values is Dictionary:
			merged.merge(values, true)
			for key in values:
				origin[str(key)] = included
	_file = "config.yaml"
	var copy := OS.get_user_data_dir().path_join("config_check_main.yaml")
	var f := FileAccess.open(copy, FileAccess.WRITE)
	if f != null:
		f.store_string(_without_includes(main))
		f.close()
		var own = SenLocalObject.read_yaml(copy)
		DirAccess.remove_absolute(copy)
		if own is Dictionary:
			own["include"] = Array(_includes(main))
			_validate(own, configuration, "")
			merged.merge(own, true)
		elif own != null:
			_problem("error", "config.yaml", "", "must be a map of keys")
		else:
			_problem("error", "config.yaml", "", "cannot be read as YAML (see the error above)")
	_check_paths(config_dir, merged, origin)


## config.yaml's text without its include: block.
static func _without_includes(main: String) -> String:
	var kept: PackedStringArray = []
	var inside := false
	for line in FileAccess.get_file_as_string(main).split("\n"):
		var text := line.strip_edges()
		if not text.is_empty() and not text.begins_with("#") and not line.begins_with(" ") and not line.begins_with("-"):
			inside = text.begins_with("include:")
		if not inside:
			kept.append(line)
	return "\n".join(kept)


## The files config.yaml includes (its `include:` list, read from the text: the loader replaces it by their values).
static func _includes(main: String) -> PackedStringArray:
	var files: PackedStringArray = []
	var inside := false
	for line in FileAccess.get_file_as_string(main).split("\n"):
		var text := line.strip_edges()
		if text.is_empty() or text.begins_with("#"):
			continue
		if not line.begins_with(" ") and not line.begins_with("-"):
			inside = text.begins_with("include:")
			continue
		if inside and text.begins_with("- "):
			files.append(text.trim_prefix("- ").strip_edges().trim_prefix("\"").trim_suffix("\"").trim_prefix("'").trim_suffix("'"))
	return files


## Warnings for paths that are not there (the same resolution as IrisConfig).
func _check_paths(config_dir: String, values: Dictionary, origin: Dictionary) -> void:
	var tileset := str(values.get("tileset", "")).strip_edges()
	if tileset == "auto":
		if Config.find_near(config_dir, Config.AUTO_TILESET).is_empty():
			_problem("warning", origin.get("tileset", "config.yaml"), "tileset", "auto: no %s found near Iris: Iris shows no terrain" % Config.AUTO_TILESET)
	elif not tileset.is_empty() and not tileset.contains("://"):
		var path := tileset if tileset.is_absolute_path() else config_dir.path_join(tileset)
		if not FileAccess.file_exists(path):
			_problem("warning", origin.get("tileset", "config.yaml"), "tileset", "%s does not exist: Iris shows no terrain" % tileset)
	var models := str(values.get("modelsPath", "")).strip_edges()
	if models == "auto":
		if Config.find_near(config_dir, Config.AUTO_MODELS).is_empty():
			_problem("warning", origin.get("modelsPath", "config.yaml"), "modelsPath", "auto: no folder %s found near Iris: entities show placeholders" % Config.AUTO_MODELS)
	elif not models.is_empty():
		var path := models if models.is_absolute_path() else config_dir.path_join(models)
		if not DirAccess.dir_exists_absolute(path):
			_problem("warning", origin.get("modelsPath", "config.yaml"), "modelsPath", "%s does not exist: entities show placeholders" % models)


# --- Validation ---------------------------------------------------------------------------------------------------

func _validate(value: Variant, schema: Dictionary, path: String) -> void:
	var known := {}
	var is_object := [false]
	_apply(value, schema, path, problems, known, is_object)
	if value is Dictionary and is_object[0]:
		for key in value:
			if not known.has(str(key)):
				_unknown(str(key), path, PackedStringArray(known.keys()))


## Applies a schema to a value: errors to `out`, the object's declared keys to `known`.
func _apply(value: Variant, schema: Dictionary, path: String, out: Array, known: Dictionary, is_object: Array) -> void:
	if schema.has("$ref"):
		var target := str(schema["$ref"]).trim_prefix("#/$defs/")
		if _defs.has(target):
			_apply(value, _defs[target], path, out, known, is_object)
		else:
			out.append(_make("error", path, "schema: unknown type %s" % target))
			return
	if schema.has("type") and not _type_ok(value, schema["type"], schema):
		out.append(_make("error", path, "%s is not %s" % [_show(value), _type_name(schema["type"], schema)]))
		return
	if schema.has("enum"):
		var names: Array = schema["enum"]
		if not str(value) in names.map(func(n): return str(n)):
			var hint := _closest(str(value), PackedStringArray(names.map(func(n): return str(n))))
			out.append(_make("error", path, "%s is not one of %s%s" % [_show(value), ", ".join(names),
				("; did you mean %s?" % hint) if not hint.is_empty() else ""]))
			return
	if schema.has("const") and str(value) != str(schema["const"]):
		out.append(_make("error", path, "must be %s" % schema["const"]))
	if _is_number(value):
		var number := float(str(value))
		if schema.has("minimum") and number < float(schema["minimum"]):
			out.append(_make("error", path, "%s is below the minimum %s" % [_show(value), schema["minimum"]]))
		if schema.has("maximum") and number > float(schema["maximum"]):
			out.append(_make("error", path, "%s is above the maximum %s" % [_show(value), schema["maximum"]]))
	if value is Array:
		if schema.has("maxItems") and value.size() > int(schema["maxItems"]):
			out.append(_make("error", path, "has %d items, at most %d" % [value.size(), int(schema["maxItems"])]))
		if schema.has("minItems") and value.size() < int(schema["minItems"]):
			out.append(_make("error", path, "has %d items, at least %d" % [value.size(), int(schema["minItems"])]))
		if schema.has("items"):
			for i in value.size():
				_validate_into(value[i], schema["items"], "%s[%d]" % [path, i], out)
		if schema.has("uniqueKeys"):
			_unique(value, schema["uniqueKeys"], path, out)
	if value is Dictionary:
		if schema.has("properties"):
			is_object[0] = true
			var properties: Dictionary = schema["properties"]
			for key in properties:
				known[key] = true
				if value.has(key):
					_validate_into(value[key], properties[key], _join(path, key), out)
		for key in schema.get("required", []):
			if not value.has(key):
				out.append(_make("error", path, "%s is missing" % key))
	if schema.has("oneOf"):
		var passed := false
		for branch in schema["oneOf"]:
			var trial: Array = []
			_validate_into(value, branch, path, trial)
			if trial.is_empty():
				passed = true
				break
		if not passed:
			out.append(_make("error", path, "%s fits none of the allowed forms" % _show(value)))
	for branch in schema.get("allOf", []):
		if branch.has("if"):
			var trial: Array = []
			_apply(value, branch["if"], path, trial, {}, [false])
			if trial.is_empty() and branch.has("then"):
				_apply(value, branch["then"], path, out, known, is_object)
		else:
			_apply(value, branch, path, out, known, is_object)


## Validates a value on its own (its object closed) into `out`.
func _validate_into(value: Variant, schema: Dictionary, path: String, out: Array) -> void:
	var known := {}
	var is_object := [false]
	_apply(value, schema, path, out, known, is_object)
	if value is Dictionary and is_object[0]:
		for key in value:
			if not known.has(str(key)):
				var hint := _closest(str(key), PackedStringArray(known.keys()))
				out.append(_make("error", _join(path, str(key)), "unknown key%s (known: %s)" % [
					("; did you mean %s?" % hint) if not hint.is_empty() else "", ", ".join(known.keys())]))


func _unique(items: Array, keys: Array, path: String, out: Array) -> void:
	for pointer in keys:
		var key := str(pointer).trim_prefix("/")
		var seen := {}
		for i in items.size():
			if items[i] is Dictionary and items[i].has(key):
				var v := str(items[i][key])
				if seen.has(v):
					out.append(_make("error", "%s[%d].%s" % [path, i, key], "%s is used twice (also [%d])" % [v, seen[v]]))
				seen[v] = i


func _type_ok(value: Variant, type: Variant, schema: Dictionary) -> bool:
	if type is Array:
		for t in type:
			if _type_ok(value, t, schema):
				return true
		return false
	match str(type):
		"object":
			return value is Dictionary
		"array":
			return value is Array
		"null":
			return value == null
		"boolean":
			return value is bool or (value is String and value.strip_edges().to_lower() in ["true", "false", "yes", "no", "on", "off"])
		"string":
			return value is String or value is int or value is float or value is bool
		"integer":
			return _is_integer(value)
		"number":
			var element: Dictionary = schema.get("x-element-type", {})
			if str(element.get("type", "")) == "integer":
				return _is_integer(value)
			return _is_number(value)
	return true


func _type_name(type: Variant, schema: Dictionary) -> String:
	if type is Array:
		return " or ".join(type.map(func(t): return _type_name(t, schema)))
	match str(type):
		"object":
			return "a map"
		"array":
			return "a list"
		"boolean":
			return "true or false"
		"integer":
			return "a whole number"
		"number":
			var element: Dictionary = schema.get("x-element-type", {})
			var unit := str(schema.get("x-unit", ""))
			var kind := "a whole number" if str(element.get("type", "")) == "integer" else "a number"
			return kind + (" (%s)" % unit if not unit.is_empty() else "")
	return "a " + str(type)


static func _is_integer(value: Variant) -> bool:
	if value is int:
		return true
	if value is float:
		return value == floorf(value)
	return value is String and value.strip_edges().is_valid_int()


static func _is_number(value: Variant) -> bool:
	if value is int or value is float:
		return true
	return value is String and value.strip_edges().is_valid_float()


# --- Duplicate keys -----------------------------------------------------------------------------------------------

## Keys given twice in the same map. The YAML loader keeps one of them without a warning, so they are only seen in the
## text: block maps and lists ("- key: value") by indentation; flow maps ({...}) are not looked into.
func _check_duplicates(path: String) -> void:
	var file := path.get_file()
	var key_line := RegEx.create_from_string("^( *)(- +)?(\"[^\"]*\"|'[^']*'|[^\\s#'\"\\-{\\[][^:#]*?)\\s*:(\\s|$)")
	var dash_line := RegEx.create_from_string("^( *)- ")
	var scopes: Array = [] # [indent, {key: line}]
	var lines := FileAccess.get_file_as_string(path).split("\n")
	for n in lines.size():
		var line := lines[n].trim_suffix("\r")
		var stripped := line.strip_edges()
		if stripped.is_empty() or stripped.begins_with("#"):
			continue
		var m := key_line.search(line)
		if m == null:
			var dash := dash_line.search(line)
			if dash != null:
				var item_indent := dash.get_string(1).length() + 2
				while not scopes.is_empty() and scopes[-1][0] >= item_indent:
					scopes.pop_back()
			continue
		var indent := m.get_string(1).length()
		if not m.get_string(2).is_empty():
			indent += m.get_string(2).length()
			while not scopes.is_empty() and scopes[-1][0] >= indent:
				scopes.pop_back()
			scopes.append([indent, {}])
		else:
			while not scopes.is_empty() and scopes[-1][0] > indent:
				scopes.pop_back()
			if scopes.is_empty() or scopes[-1][0] != indent:
				scopes.append([indent, {}])
		var key := m.get_string(3).strip_edges().trim_prefix("\"").trim_suffix("\"").trim_prefix("'").trim_suffix("'")
		var seen: Dictionary = scopes[-1][1]
		if seen.has(key):
			_problem("error", file, "line %d" % (n + 1), "%s is given twice (also on line %d); one of them is ignored" % [key, seen[key]])
		else:
			seen[key] = n + 1


# --- Problems -----------------------------------------------------------------------------------------------------

func _unknown(key: String, path: String, known: PackedStringArray) -> void:
	var hint := _closest(key, known)
	problems.append(_make("error", _join(path, key), "unknown key%s (known: %s)" % [
		("; did you mean %s?" % hint) if not hint.is_empty() else "", ", ".join(known)]))


func _make(level: String, path: String, message: String) -> Dictionary:
	return {"level": level, "file": _file, "path": path, "message": message}


func _problem(level: String, file: String, path: String, message: String) -> void:
	problems.append({"level": level, "file": file, "path": path, "message": message})


static func _join(path: String, key: String) -> String:
	return key if path.is_empty() else "%s.%s" % [path, key]


static func _show(value: Variant) -> String:
	if value is String:
		return "\"%s\"" % value
	if value is Dictionary:
		return "a map"
	if value is Array:
		return "a list"
	return str(value)


## The known name closest to `name` (letters in common, case ignored), or "" if none is close.
static func _closest(name: String, known: PackedStringArray) -> String:
	var best := ""
	var best_score := 0.5
	for candidate in known:
		var score := name.to_lower().similarity(candidate.to_lower())
		if score > best_score:
			best_score = score
			best = candidate
	return best
