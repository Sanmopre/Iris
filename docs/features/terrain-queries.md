# Terrain queries (HAT/HOT)

Hosts often need the terrain under a point: to put vehicles on the ground, to check clearance, to know if a
munition hit water. Iris answers **HAT** (height above terrain) and **HOT** (height of terrain) queries against the
terrain it has loaded, through the `ig_interface.RequestManager` it publishes as `request_manager` on the publish
bus.

## Requests

| Method | Answer |
|---|---|
| `requestHatHot(request)` | A `HatHotResponseBody`, at once, from the terrain loaded now |
| `requestPersistentHatHot(request, publishInformation, updatePeriod)` | Publishes a response object named `publishInformation.name` on `publishInformation.bus` (`GeodeticHatHotResponse`, `EntityHatHotResponse`, or `EntityHatHotExtendedResponse` for an extended entity request), and updates its `response` every `updatePeriod` IG frames, as CIGI's update period. A new request with the same name and bus replaces the old one |
| `deleteRequest(publishInformation)` | Unpublishes that response object |
| `requestSegmentLineOfSight`, `requestVectorLineOfSight` | Not implemented yet: they fail with "not implemented" |

Requests are **geodetic** (a latitude, longitude and height) or **entity** requests (the point under an entity,
looked up by Sen object name; extended entity requests also report contact points).

## What comes back

| Request type | Filled |
|---|---|
| `hat` | `hat`: height of the query point above the terrain (metres; negative = under the terrain) |
| `hot` | `hot`: ellipsoid height of the terrain (metres) |
| `extended` | `hat`, `hot`, `material` and `normal` (azimuth clockwise from north, elevation above the horizontal; 90° = flat) |

`material` is `water` for surfaces drawn with a tileset's water material (sea, rivers, lakes), and the default
material otherwise.

!!! warning "Heights are ellipsoid heights"
    HAT/HOT heights are WGS84 ellipsoid heights, like the tileset's geometry and entity positions, not heights above
    mean sea level.

## How it works

A ray along the local vertical (the ellipsoid normal) at the query's latitude and longitude, from high above down,
against the tiles shown now. The tiles' triangles and a BVH are built on the tile loading threads, so a query costs
about 0.03 ms and nothing on the main thread.

!!! note "Only loaded terrain answers"
    Iris queries what it has loaded for its views. Points far from every camera may have no tiles (the response is
    not valid: "no terrain loaded under the point") or only coarse ones (less accurate heights). Terrain queries
    independent of the views are on the [roadmap](../development/roadmap.md).

## Used inside Iris

The same service classifies explosions: a ground impact over water becomes a water burst
([Effects](effects.md#explosions)). The debug panel's **Requests** page shows the service's and the request
manager's settings.
