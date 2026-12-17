# Terrain queries (HAT/HOT)

Hosts often need the terrain under a point: to put vehicles on the ground, to check clearance, to know if a
munition hit water. Iris answers **HAT** (height above terrain) and **HOT** (height of terrain) queries against the
terrain it has loaded, through the `ig_interface.RequestManager` it publishes as `request_manager` on the publish
bus.

## Requests

| Method | Answer |
|---|---|
| `requestHatHot(request)` | A `HatHotResponseBody`, at once, from the terrain loaded now |
| `requestSegmentLineOfSight`, `requestVectorLineOfSight` | Not implemented yet: they fail with "not implemented" |

## Persistent requests

For a point to follow over time, the host publishes an `ig_interface.PersistentHatHotRequest` (`request`: the same
variant as `requestHatHot`'s; `updatePeriod`: in IG frames, as CIGI's update period) on a bus Iris queries (`ig.env`
with the default `currentQueries`). Iris answers it in a response object named `<request>_response` on the
`request_manager`'s `requestsResponsesBus` (the publish bus): a `GeodeticHatHotResponse`, an `EntityHatHotResponse`,
or an `EntityHatHotExtendedResponse` for an entity request with model points. The response carries `requestName`, the
`request` answered and the latest `response`, updated every `updatePeriod` frames.

An entity request (`EntityHatHotRequest`) may also give `modelPoints`: up to 10 named points of the entity (`name`,
`x` right, `y` forward, `z` up, metres from its reference point), such as wheels or skids. Each is answered with the
request's type in the response's `contactPointsVal`, in the order of `contactPointsDef` (the points). Without
`modelPoints`, an extended request is answered at Iris' own contact points for the entity's class
(`IgRequestManager.contact_points`; none by default). `requestHatHot` ignores `modelPoints` (it answers one point).

The host may change the request at any time: the response answers the new one at once (it is published again when
its class changes, e.g. from a geodetic to an entity request). Unpublishing the request removes its response.
Persistent line-of-sight requests (`LineOfSightSegmentRequest`, `LineOfSightVectorRequest`) follow the same pattern
with a `LineOfSightResponse`, but Iris does not answer them yet.

## Request types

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
