# Collision detection

A host asks Iris whether its vehicles touch something, and Iris tells it, frame by frame: a wing tip that scrapes a facade, a
rotor in a tree, a bumper against a wall, two aircraft too close to each other. It does what the collision detection of
[CIGI](https://cigi.sourceforge.io/) does (segments and volumes, version 3.3 and 4.0), over Sen.

![A car between a parked one and a gate, in debug mode](../images/collisions.jpg)

Iris only reports. It moves nothing and damages nothing: what a collision means is up to the host.

## Asking

The host publishes an `ig_interface.CollisionDetectionRequest` on a bus Iris queries (`ig.env` with the default
`currentQueries`), as many as it likes, usually one per vehicle:

| Property | |
|---|---|
| `owner` | What everything below is fixed to: an entity (`name`, and `offset` from its reference point), or a place on the Earth with its orientation |
| `enabled` | CIGI's *Collision Detection Enable*. Off: its segments are not tested and nothing is reported, but its volumes still count for the requests of others |
| `segments` | Lines that collide with surfaces |
| `volumes` | Spheres and boxes that collide with the volumes of other owners |
| `reporting` | `everyFrame` (as CIGI: an event in every frame a collision lasts) or `beginAndEnd` |

The host may change it at any time. Positions are in the owner's axes, in metres: `x` forward, `y` right, `z` **up** (CIGI has
`z` down).

### Segments

A segment has an `id`, `enabled`, its two ends (`start`, `end`), a `materialMask` and `materials`.

It hits the terrain and what stands on it as a [line of sight](terrain-queries.md#line-of-sight) does, with the same mask, and
the triangles of the models of other entities (`dynamicObject`), in the pose they are shown in. Never its own owner's model. Two
things differ from a line of sight: a crown of a tree counts from its outside on, and entities are not boxes (only models that
bend are: people).

`materials` narrows it to what surfaces are made of (`ig_interface.Material`, see [Materials](terrain-queries.md#materials)):
only `water` for a hull, only `asphalt` and `concrete` for a wheel. Other surfaces are passed. Empty: every material. Most models
do not say what they are made of and count as `unknown`.

### Volumes

A volume has an `id`, `enabled`, its `centre`, its `orientation` and a `shape`: a sphere (`radius`) or a box (`depth`, `width`,
`height`). Volumes touch volumes, never the terrain or a model: that is what segments are for. Those of one owner do not touch
each other.

With a place as the owner a volume guards a spot on the map: a gate, a parking bay, a forbidden zone.

## What comes back

Iris answers in a `CollisionDetectionResponse` named `<request>_response` on the `request_manager`'s `requestsResponsesBus`:

| | |
|---|---|
| `ownerFound` | The entity is there and shown; else nothing is tested |
| `segmentCollisions`, `volumeCollisions` | What is touched now |
| event `segmentCollision` | `segmentId`, `phase`, `contactedEntity` (not set: the terrain or something on it), `material`, `distance` from the segment's start, and more than CIGI tells: `position` and `normal` |
| event `volumeCollision` | `volumeId`, `phase`, `contactedEntity` (not set: a place), `contactedRequest` and `contactedVolumeId` |

`phase` is `began`, `ongoing` or `ended`. Of all that a segment goes through, the hit nearest to its start is reported. Two
volumes that touch are reported by both requests, if both are enabled.

Which building was hit: ask [`buildings`](buildings.md) for the one at `position`.

## Fast movement

Between two frames a fast entity could jump over a thin wall. Iris also tests the way from one frame to the next, up to 500 m; a
longer jump is taken as a new place. What was only touched on the way is reported for one frame (`began`, then `ended`).

## Limits

- Of the terrain, collisions see what [terrain queries](terrain-queries.md#how-it-works) see: with a query layer, the ground, buildings,
  trees, walls and other built things anywhere, but not lamp posts, parked cars, balconies or awnings. Without one, only the tiles shown.
- A segment that lies wholly inside a building or under the ground crosses no surface and hits nothing.
- The turning of an owner on the way between two frames is followed for models and volumes; against the terrain, the ways of a
  segment's ends and middle are tested.
- 100 entities with two segments and a volume each take about 9 ms a frame on a slow machine. The first hit on a model prepares
  its triangles, which can take a few hundredths of a second for a very detailed one.
- With [several computers](multi-channel.md) the main one answers.

## Seeing them

In debug mode (++f3++, or `IrisControl.debugMode`) segments and volumes are drawn over the scene: **white**, **grey** when their
request is not enabled, **red** while they touch something, with a red cross at the point hit.

`project/tests/demo_collisions.gd` shows it in a square of Madrid: a car with feelers all around drives past a parked car and a gate (a sphere) up to a wall.

```
godot --path project -s res://tests/demo_collisions.gd --resolution 1600x900 -- [lat=<deg>] [lon=<deg>] [heading=<deg>]
```
