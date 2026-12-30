class_name HatHotResult
extends RefCounted
## The answer to one HAT/HOT query (HatHotService), shaped like ig_interface.HatHotResponseBody.
##
## hat:  height of the query point above the terrain below it (metres; negative = under the terrain).
## hot:  height of the terrain (metres; ellipsoid height, as the tileset geometry and SenEntity positions use).
## material: an ig_interface.Material code (SenBasicTypes.Material_).
## normal: terrain normal as azimuth (degrees clockwise from north) and elevation (degrees above the local
##         horizontal plane; 90 = flat ground).
## What is filled depends on the request type (ig_interface.HatHotRequestType): hat -> hat, hot -> hot and hot_sea_level,
## extended -> all of them. The other fields stay null.

var valid := false
var hat = null          # float or null
var hot = null          # float or null
var hot_sea_level = null # float: the same above mean sea level (Geoid), or null
var material = null     # int (SenBasicTypes.Material_) or null
var normal_azimuth = null    # float (degrees) or null
var normal_elevation = null  # float (degrees) or null

## Why the query is not valid ("" when valid): no terrain loaded under the point, unknown entity, ...
var error := ""

# --- extra information (not part of the Sen response), useful for debugging and tools
## The query point (latitude, longitude in degrees, ellipsoid height in metres).
var query_lla := PackedFloat64Array()
## The terrain point found below it (same convention), empty when not valid.
var terrain_lla := PackedFloat64Array()
## The terrain point in ECEF (metres), empty when not valid.
var terrain_ecef := PackedFloat64Array()
## The node hit (a Cesium3DTile, or any MeshInstance3D owning the collider), or null.
var hit_node: Node3D


static func invalid(reason: String) -> HatHotResult:
	var r := HatHotResult.new()
	r.error = reason
	return r


## The values as an ig_interface.HatHotResponseBody dictionary (for the Sen layer).
func to_response_body() -> Dictionary:
	return {
		"valid": valid,
		"hat": hat,
		"hot": hot,
		"material": material,
		"normal": null if normal_azimuth == null else {"azimuth": normal_azimuth, "elevation": normal_elevation},
		"hotMeanSeaLevel": hot_sea_level,
	}


func _to_string() -> String:
	if not valid:
		return "<HatHot invalid: %s>" % error
	return "<HatHot hat=%s hot=%s material=%s normal=%s/%s>" % [hat, hot, material, normal_azimuth, normal_elevation]
