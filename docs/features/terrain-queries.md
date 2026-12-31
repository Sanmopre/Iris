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
| `requestSegmentLineOfSightWith(source, destination, options)`, `requestVectorLineOfSightWith(source, azimuth, elevation, minRange, maxRange, options)` | The same two with everything a persistent request can ask for (`LineOfSightOptions`) |
| `requestGeoidHeight(lat, lon)` | How far mean sea level is above the ellipsoid there (metres), see [Heights](#heights) |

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
is answered at once); unpublishing the request removes the response. `extended` adds the colour, opacity, normal and
material of each surface hit.

### Which frame an answer belongs to

Every response object says in `answered` which moment it holds for: `igFrame` (Iris' own frame), `time` (UTC of Iris' computer) and
`hostFrame`. For the last one the host publishes one `ig_interface.HostFrame` object on a bus Iris queries (`ig.env` with the default
`currentQueries`; `ig.result` only gives entities), counts its `frame` up in every frame of its own, and commits it together with the
entities it moves. Iris gives back the number it had last
received, so the host knows for which of its positions the answer holds. Without such an object `hostFrame` is not set.

Persistent requests are answered after the entities have taken their place for the frame (`IrisOrder.REQUESTS`), so an answer that
names an entity holds for where that entity is drawn in the frame of `igFrame`, not for where it was a frame before. A new request
is answered at once and again in its first frame.

### How much time requests may take

Answering runs on the thread that draws. `IgRequestManager.standing_budget_msec` (4 ms, 0: no limit) is the time the persistent
requests get in a frame: those that waited longest come first, and what does not fit is answered in the next frames. One-time requests
are always answered at once. Iris says how it keeps up in `IrisStatus.requests`: `standing` (how many persistent requests there are),
`late` (how many were due and not answered in the last frame), `lateFrames` (how many frames the oldest of them waits) and
`worstLateFrames`. A host that sees `late` stay above 0 asks more than fits: a longer `updatePeriod` or fewer requests bring it back.

## Request types

Requests are **geodetic** (a latitude, longitude and height) or **entity** requests (the point under an entity,
looked up by Sen object name; extended entity requests also report contact points).

## What comes back

| Request type | Filled |
|---|---|
| `hat` | `hat`: height of the query point above the terrain (metres; negative = under the terrain) |
| `hot` | `hot`: height of the terrain above the ellipsoid (metres); `hotMeanSeaLevel`: above mean sea level |
| `extended` | `hat`, `hot`, `hotMeanSeaLevel`, `material` and `normal` (azimuth clockwise from north, elevation above the horizontal; 90° = flat) |

`material` is what the surface is made of, see [Materials](#materials).

## Heights

Heights are above the **WGS84 ellipsoid**, like the tileset's geometry and entity positions, unless the name says `MeanSeaLevel`. In
Madrid mean sea level is 51 m above the ellipsoid, south of India 107 m below it.

- Answers give both: `hot` and `hotMeanSeaLevel`; the height in `intersection` and `heightMeanSeaLevel` for a line of sight.
- A host that has heights above mean sea level sets `heightReference` to `meanSeaLevel` in its request (HAT/HOT at a point on the
  Earth, line of sight). It then holds for the points the host gives, never for the answers.
- `requestGeoidHeight` gives the difference at a place, to convert anything else.

Mean sea level is the geoid EGM2008, and in Spain EGM08-REDNAP, the one Spanish maps and the tilesets are made with
(© Instituto Geográfico Nacional de España, CC BY 4.0).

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
| Olive groves, vineyards, orchards, arable land | `soil` |
| Flames (gas flares) | `fire` |
| Terrain whose class is not known | `soil` |
| Something the tileset does not name, or names "generic" | `unknown` (`HatHotService.default_material`) |

The list of ids belongs to the tileset generator (`contract/surface_materials.json` there). A tileset brings its own land-cover
classes (`landcover_classes.json`) and list of materials (`materials.json`) next to its `tileset.json`, and Iris reads them when it
opens the tileset: the classes replace the built-in ones, and a material without a code in Iris is named in a warning at the start
(`IrisConfig: warning: the tileset names surface materials ...`) and answered as `unknown`. The build of Iris compares its codes
with the generator's list (`test_tileset_format`), and loads the tileset that the generator built from real data that day
(`tools/ci/real_tileset.sh`).

### The format of a tileset

The generator writes a format number into every `tileset.json` (`asset.extras.digital_twin.format`, described in its
`contract/tileset.md`) and raises it when a program written for the old number would show a new tileset wrongly. Iris knows
`IrisTilesetFormat.KNOWN` (1), prints the number at the start (`IrisConfig: tileset format 1 (tiler 0.2.0)`) and warns about a higher
one. A tileset from before the number is shown as it is.

### Heights over a ship

HAT/HOT sees the deck of a ship that Iris floats (`HatHotService.ship_decks`, on): over a `rpr.SurfaceVessel` within 600 m the answer
is the deck where Iris draws it, with the waves, not the sea or the ground under it. So a host can ask where the deck is before it
sets a helicopter down. See [ships](ships.md).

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
| Entities: their models as they are shown | `dynamicObject` |

Entities in front of the terrain hit are all reported, nearest first, each at the first triangle of its model that the line meets,
with parts that move and people in the pose they are shown in. The source's and the destination's own entities are skipped, and a segment ends 25 cm short of its destination so that the ground a destination stands on
does not hide it. Leaves are not solid: a line of sight goes through 1.5 m of them (`foliage_depth`) before it stops, so
it passes the thin edge of a crown; trunks stop it at once. Crowns are simple shapes of the right place and size, not
single leaves. Particles are not hit.

!!! note "Tilesets without a query layer"
    Only the tiles shown are seen, and all their surfaces count as one kind: they block when the mask has any of
    `solidGround`, `softGround`, `building`, `object` or `streamedObject` (water surfaces: `water`). Trees and bushes are
    not hit, and terrain that is not loaded yet is seen through.

The answer is one `LineOfSight` per hit (`visible` false, `entityCollided` for an entity, `intersection` and
`range`), or a single one with `visible` true when nothing was hit. Points are given in the
`responseCoordinateSystem`: geodetic, or the source entity's axes (a geodetic source always answers in geodetic). A hit on an entity
also has `pointOnEntity`, the point in the axes of the entity hit.

![Lines of sight over and through a car to a person, and through a building, in debug mode](../images/line_of_sight.jpg)

A persistent request, or the `options` of a one-off one, may also ask for:

| | |
|---|---|
| `extended` | The `color`, `opacity`, `normal` and `material` of each surface hit |
| `allSurfaces` | Every surface along the line to its end, nearest first: the near and the far side of a building or an entity, the ground behind it. A tree's crown counts once. At most 100 |
| `minimumOpacity` | Surfaces less opaque than this do not count: 0.5 looks through the window of a car. From 0 (all count) to 1. The opacity is that of the surface's material; holes in its picture are not looked at. In a query layer everything is opaque |
| `hitDestinationEntity` | The entity the destination belongs to can hide it too (segments only) |
| `heightReference` | See [Heights](#heights) |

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
