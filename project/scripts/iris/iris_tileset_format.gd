class_name IrisTilesetFormat
## What Iris knows of the tilesets it shows beyond 3D Tiles: the format number that spain_tileset_generator's tiler writes into every
## tileset.json (asset.extras.digital_twin.format; its contract/tileset.md says what the number covers) and the surface materials and
## land-cover classes that come with the tileset (materials.json, landcover_classes.json, read by SurfaceMaterials).
##
## A tileset with a higher number than KNOWN was made by a tiler newer than this Iris: it is shown, with a warning, because
## something in it may mean another thing than Iris takes it for. A tileset without a number was made before the tiler wrote one.

## The format this Iris was written for.
const KNOWN := 1

## What the last tileset looked at said: {url, format (0: none), generator, materials: ids without a code, warnings}.
static var last := {}


## Reads the tileset's own words (a local tileset.json; a web address is not fetched for it) and tells what does not fit.
static func look_at(url: String) -> Dictionary:
	var out := {"url": url, "format": 0, "generator": "", "materials": PackedStringArray(), "warnings": PackedStringArray()}
	last = out
	if url.is_empty() or url.contains("://") and not url.begins_with("file://"):
		return out
	var path := url.trim_prefix("file:///") if url.begins_with("file:///") and url.substr(9, 1) == ":" else url.trim_prefix("file://")
	var text := FileAccess.get_file_as_string(path)
	var doc: Variant = JSON.parse_string(text) if not text.is_empty() else null
	if not doc is Dictionary or not doc.get("asset") is Dictionary:
		return out
	var asset: Dictionary = doc.asset
	out.generator = str(asset.get("generator", ""))
	var about: Variant = asset.get("extras", {}).get("digital_twin") if asset.get("extras") is Dictionary else null
	if about is Dictionary:
		out.format = int(about.get("format", 0))
	if out.format > KNOWN:
		out.warnings.append("the tileset has format %d (%s), this Iris was written for %d: update Iris, or parts of it may be shown or answered wrongly" % [
			out.format, out.generator, KNOWN])
	var unknown := SurfaceMaterials.load_tileset(path.get_base_dir())
	out.materials = unknown
	if not unknown.is_empty():
		out.warnings.append("the tileset names surface materials that this Iris has no code for (%s): answers about them say 'unknown'" % ", ".join(unknown))
	return out
