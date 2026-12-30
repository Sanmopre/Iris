# Terrain queries (HAT/HOT, line of sight)

Hosts often need the terrain under a point: to put vehicles on the ground, to check clearance, to know if a
munition hit water; or whether one point sees another. Iris answers **HAT** (height above terrain), **HOT** (height
of terrain) and **line of sight** queries anywhere in the tileset, whatever its cameras look at, through the `ig_interface.RequestManager` it
publishes as `request_manager` on the publish bus.

## Requests

| Method | Answer |
|---|---|
| `requestHatHot(request)` | A `HatHotResponseBody`, at once |
| `requestSegmentLineOfSight(source, destination, materialMask, responseCoordinateSystem)` | A `LineOfSightResponseList`, at once (see [Line of sight](#line-of-sight)); fails for an unknown entity |
| `requestVectorLineOfSight(source, azimuth, elevation, minRange, maxRange, materialMask, responseCoordinateSystem)` | The same, along a direction |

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
Persistent line-of-sight requests (`LineOfSightSegmentRequest`, `LineOfSightVectorRequest`) follow the same pattern:
Iris answers each in a `LineOfSightResponse` `<request>_response` on `requestsResponsesBus`, setting its
`latestResponse` and emitting `newResponse` every `updatePeriod` frames, from the request as it is then (a change
is answered at once); unpublishing the request removes the response. `extended` adds the colour, normal and
material of each surface hit.

## Request types

Requests are **geodetic** (a latitude, longitude and height) or **entity** requests (the point under an entity,
looked up by Sen object name; extended entity requests also report contact points).

## What comes back

| Request type | Filled |
|---|---|
| `hat` | `hat`: height of the query point above the terrain (metres; negative = under the terrain) |
| `hot` | `hot`: ellipsoid height of the terrain (metres) |
| `extended` | `hat`, `hot`, `material` and `normal` (azimuth clockwise from north, elevation above the horizontal; 90° = flat) |

`material` is what the surface is made of, see [Materials](#materials).

!!! warning "Heights are ellipsoid heights"
    HAT/HOT heights are WGS84 ellipsoid heights, like the tileset's geometry and entity positions, not heights above
    mean sea level.

## Materials

The tileset says what each surface is made of (its materials carry an id, and the terrain has a map of land-cover classes).
Iris answers with the nearest `ig_interface.Material`, in extended HAT/HOT answers and in extended line-of-sight answers:

| In the tileset | Answer |
|---|---|
| asphalt, concrete, brick, glass, gravel, sand, soil, grass, snow, rock, wood, steel, aluminium, rubber, plastic | The same |
| Road paint | `paint` |
| Paving stones, stone | `rock` |
| Plastered walls | `cement` |
| Roof tiles, porcelain | `clay` |
| Sheet metal; painted metal | `metal`; `metalPainted` |
| Awnings, clothes | `fabric` |
| Trees and bushes | `vegetationGeneric` |
| Wetland | `mud` |
| Lamps, solar panels | `glass` |
| Sea, rivers, lakes | `water` |
| Terrain whose class is not known | `soil` |
| Something the tileset does not name | `unknown` (`HatHotService.default_material`) |

The debug panel's **Buildings** page shows the tileset's own name of the surface in the centre of the view.

## How it works

A ray along the local vertical (the ellipsoid normal) at the query's latitude and longitude, from high above down,
against one of two things:

- **The query layer**, when the tileset has one: the folder `query/` next to its `tileset.json`. It holds the ground,
  water, buildings, other built things and tree crowns without pictures, in small files that are read when a query first
  needs them (those near the start ahead of time). It answers anywhere in the tileset, where no camera has ever looked,
  and always the same for the same point.
- **The tiles shown now**, for a tileset without one and for terrain from a web server. Points far from every camera may
  have no tiles (the response is not valid: "no terrain loaded under the point") or only coarse ones (less accurate
  heights).

!!! tip "Making the query layer"
    The [tileset generator](https://github.com/Sanmopre/spain_tileset_generator) makes it with every tileset. For a
    tileset made before: `tiler query --out <tileset folder>`, which takes seconds. Run it again after changing a layer.

Street furniture (lamps, signs, parked cars) and the small parts of buildings, such as balconies, are not in the layer.

| Setting of the node `HatHotService` | |
|---|---|
| `source` | `AUTO` (as above), `TILES` (only the tiles shown) or `LAYER` (only query layers), for comparisons |
| `foliage_depth` | metres of leaves a line of sight goes through before they hide what is behind: 1.5 |
| `layer_memory` | memory for the files of a query layer, in MB: 512 |

## Line of sight

A line of sight runs from its `source` to its `destination` (segment) or along a direction from `minRange` to
`maxRange` (vector: azimuth and elevation from true north and the local horizon for a geodetic source, from the
entity's forward axis and horizontal plane for an entity source). Sources and destinations are geodetic points or
entity points (`name`, and `offset`: `x` forward, `y` right, `z` up, metres). It stops at the first surface the
`materialMask` lets block it:

| Surface | Blocks when the mask has |
|---|---|
| Ground, with its roads | `solidGround` or `softGround` |
| Water | `water` |
| Buildings | `building` |
| Other built things: walls and fences, railways, pylons, bridge parts | `object` or `streamedObject` |
| Trees | `biomeTree` |
| Bushes | `biomeBush` |
| Entities: the box around the model | `dynamicObject` |

Entities in front of the terrain hit are all reported, nearest first; the source's and the destination's own
entities are skipped, and a segment ends 25 cm short of its destination so that the ground a destination stands on
does not hide it. Leaves are not solid: a line of sight goes through 1.5 m of them (`foliage_depth`) before it stops, so
it passes the thin edge of a crown; trunks stop it at once. Crowns are simple shapes of the right place and size, not
single leaves. Particles are not hit.

!!! note "Tilesets without a query layer"
    Only the tiles shown are seen, and all their surfaces count as one kind: they block when the mask has any of
    `solidGround`, `softGround`, `building`, `object` or `streamedObject` (water surfaces: `water`). Trees and bushes are
    not hit, and terrain that is not loaded yet is seen through.

The answer is one `LineOfSight` per hit (`visible` false, `entityCollided` for an entity, `intersection` and
`range`), or a single one with `visible` true when nothing was hit. Points are given in the
`responseCoordinateSystem`: geodetic, or the source entity's axes (a geodetic source always answers in geodetic).

## Compared with CIGI

HAT/HOT and line of sight answer what CIGI's packets (3.3 and 4.0) ask for, except:

| CIGI | Iris |
|---|---|
| Heights and altitudes above mean sea level | Above the WGS84 ellipsoid |
| Periodic answers carry the number of the host's frame they belong to | They carry no frame or time |
| Line of sight: a minimum opacity (*Alpha Threshold*) below which a surface does not count | Every surface counts |
| One answer for each surface along the line | The entities in front of the first terrain that blocks, and that; nothing behind it |
| Entities are hit at their polygons | At the box around the model, with no colour or material of its own |
| A destination inside the model of an entity is occluded, by that entity | The destination's own entity is skipped |
| Points relative to the entity that was hit | Relative to the source entity |
| Single requests can be extended | Only persistent ones; the methods give no colour, normal or material |

## Seeing the queries

In debug mode (++f3++, or `IrisControl.debugMode`) Iris draws every query it answers, persistent, one-off or its
own. HAT/HOT: a **green** dot at the query point, a **white** line along the ray down to the terrain and a **red**
dot where it hits (no line or red dot when there is no terrain under the point). Line of sight: a **green** dot at
the source, a **white** line to the destination or the maximum range, and a **red** dot at every point hit. Each point shows its latest
answer; points not queried again for half a second go away. The dots keep about the same size on screen and are
drawn over the scene.

`project/tests/demo_hat_hot.gd` shows it: an F-16 held still 14 m above runway 36L at Madrid-Barajas, turning,
pitching and rolling in place, with one persistent request of ten model points (nose, tail, fin, wingtips, gear,
canopy, belly) answered every frame, and each point's HAT on screen:

```
godot --path project -s res://tests/demo_hat_hot.gd --resolution 1600x900 -- [lat=<deg>] [lon=<deg>] [height=<m>]
```

`project/tests/demo_line_of_sight.gd` does the same for line of sight: the tumbling F-16, an F-18 held still 60 m
north of it, and four persistent requests: below the F-16's nose, along it, from a ground observer to the F-16 (the
F-18 in the way) and a scan from the ground whose azimuth the script sweeps every frame. The readout lists the
answers as the response objects carry them.

On Windows, `tests\demo_hat_hot.bat` and `tests\demo_line_of_sight.bat` start them (local launchers, see
[Running](../getting-started/running.md)).

## Used inside Iris

The same service classifies explosions: a ground impact over water becomes a water burst
([Effects](effects.md#explosions)). The debug panel's **Requests** page shows the service's and the request
manager's settings.
