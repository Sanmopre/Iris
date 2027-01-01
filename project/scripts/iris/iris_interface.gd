class_name IrisInterface
## Version of the Sen interface Iris implements: the iris and ig_interface packages (project/types/stl), published as
## IrisControl.interfaceVersion. "major.minor": the major changes when a host written for the previous version may break
## (a type, property, method or event removed, renamed or changed in type or meaning), the minor when something is only
## added. Hosts read IrisControl.interfaceVersion and check the major.
##
## FINGERPRINT is the SHA-256 of the STL files the version describes (fingerprint()). tests/test_interface_version.gd
## fails when they change and FINGERPRINT does not: bump VERSION (major or minor, see above), write the change in
## docs/sen/interface-changelog.md, regenerate the interface reference (tools/gen_docs.sh) and paste the new fingerprint
## the test prints. Iris' configuration types (types/stl/iris/config) are not part of the interface.

const VERSION := "1.11"
const FINGERPRINT := "d7a6799aa949b9d17f39b97d181adaa8282c969605735f9b71832ae05c3d14ed"
## The bus of Iris' own objects when the configuration (publishBus) names none.
const DEFAULT_BUS := "iris.control"
## The STL packages of the interface, under res://types/stl.
const PACKAGES: PackedStringArray = ["ig_interface", "iris"]
## Folders under the packages that are not interface (the configuration's types).
const EXCLUDED: PackedStringArray = ["iris/config"]


## The major part of VERSION (or of another "major.minor").
static func major(version := VERSION) -> int:
	return int(version.get_slice(".", 0))


## SHA-256 of the interface's STL files: their paths under res://types/stl and their text (line ends as LF), sorted
## by path. Comments count: they are the interface's documentation.
static func fingerprint(root := "res://types/stl") -> String:
	var files: PackedStringArray = []
	for package in PACKAGES:
		_collect(root, package, files)
	files.sort()
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	for relative in files:
		var text := FileAccess.get_file_as_string(root.path_join(relative)).replace("\r\n", "\n")
		ctx.update(("%s\n" % relative).to_utf8_buffer())
		ctx.update(text.to_utf8_buffer())
	return ctx.finish().hex_encode()


static func _collect(root: String, relative: String, out: PackedStringArray) -> void:
	if relative in EXCLUDED:
		return
	var dir := root.path_join(relative)
	for file_name in DirAccess.get_files_at(dir):
		if file_name.get_extension() == "stl":
			out.append(relative.path_join(file_name))
	for sub in DirAccess.get_directories_at(dir):
		_collect(root, relative.path_join(sub), out)
