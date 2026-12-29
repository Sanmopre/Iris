# Buildings

The buildings of a tileset's detailed districts (made with Blender, see
[spain_tileset_generator](https://github.com/Sanmopre/spain_tileset_generator)) are known to Iris one by one: which one it is,
and whether it stands **intact**, **damaged** (a facade broken open, soot, rubble at its foot) or **collapsed** (parts of its
walls around a heap of rubble).

![The same street with the building intact, damaged and collapsed](../images/buildings_states.jpg)

The buildings of other tiles (without Blender) have no identity: queries over them answer "not set".

## From a host

Iris publishes `buildings` (`iris.BuildingManager`) on the publish bus:

| Member | Use |
|---|---|
| `getBuilding(ref)` | A building by its key, e.g. `w118189874` (OpenStreetMap way) or `r1629989` (relation) |
| `getBuildingAt(position)` | The building that covers a point of the map |
| `getBuildingOnLine(source, destination)` | The first thing on the line, if it is a building: what a camera or a weapon points at |
| `getBuildingsNear(position, radius)` | Up to 1000 buildings, the nearest first |
| `setBuildingState(ref, state)` | Shows it `intact`, `damaged` or `collapsed` |
| `resetBuildings()` | Every building intact again |
| `changedBuildings`, `buildingChanged` | The buildings that are not intact, and the event when one changes |

A `BuildingInfo` has the key, the district, the name (empty when the map has none), the use, the position, the height, the floors and the
year (0: not known), the state and the states it can have.

`getBuildingAt`, `getBuildingsNear` and the states work for the whole tileset, loaded or not. `getBuildingOnLine` sees what Iris
has loaded, as [line of sight](terrain-queries.md#line-of-sight) does.

## Explosions

While `detonationDamage` is on (it is by default), every explosion Iris shows ([Effects](effects.md#explosions)) counts, by the
radius of its fireball and its distance to the building:

| Explosion | Effect |
|---|---|
| Under 5 m: grenades, cannon shells | None |
| The fireball reaches the building | Damaged; collapsed if it was damaged already |
| 12 m or more, within 60 % of the radius | Collapsed at once |

It is a rule for the picture, not a damage model: a host with its own switches `detonationDamage` off and calls
`setBuildingState`.

## In the debug panel

The **Buildings** page (++f3++) shows the building in the centre of the free-fly camera's view, what the surface there is made of
and how far it is, with buttons to damage it, bring it down or restore it.

## How it works

The tileset lists its buildings in `district/buildings.json` and has a small tileset for each other state
(`district/states/`). They are loaded only when needed. When one is asked for, Iris loads it, takes the building
out of the district's tiles and shows the new version in the same frame, usually within a second or two; a state
out of every view changes after 6 s at the latest. Shadows, HAT/HOT, line of sight and the infrared camera then see the new version.
Rubble stays close to the walls, but some of it lies on the pavement. `TileBuildings` (godot_twin) does the work, `IrisBuildings` connects it to Sen, explosions and the panel.

A changed state is not kept: Iris starts with every building intact.
