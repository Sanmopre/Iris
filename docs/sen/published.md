# Objects Iris publishes

All of them are on the publish bus (`publishBus`, `iris.control` in the shipped configuration), except the entity
extensions. [writable] members can be set by a host; Iris applies the value and shows the result.

## `control` (`iris.IrisControl`)

| Member | Behaviour |
|---|---|
| `interfaceVersion` | Static: the version of the Sen interface Iris implements (`major.minor`). Hosts check the major ([Interface versions](interface-changelog.md)) |
| `availableCameras` | Names of the views Iris renders; updated when a view is added or removed |
| `availableEntities` | `{entity, usingExtension}` for every entity shown. `usingExtension` is true while an `iris.EntityExtension` for that entity reaches Iris through one of its queries |
| `currentQueries` | The Sen queries Iris takes all its objects from ([Objects Iris consumes](consumed.md)) |
| `addNewQuery(query)` | Opens the query and routes its objects. Errors: a duplicate, a query with no `FROM <bus>`, a query Sen rejects |
| `removeQuery(query)` | Closes the query. Objects no other query delivers are removed from Iris |
| `createEntityExtension(entity, bus)` | Publishes `<entity>_extension` on `bus`. Errors: it already exists, no bus |
| `deleteEntityExtension(entity, bus)` | Removes an extension Iris published. Errors: not found, a different bus |
| `lightGroups` | The groups of lights in the loaded tiles, looked up every second |
| `setLightGroup(group, level)`, `resetLightGroups()` | Brightness (0 off .. 1) of a group and everything under it, also in tiles that load later; `lightGroupLevels` has what was set. Error: no name ([Switching lights](../features/world.md#switching-lights)) |
| `setLightArea(area)`, `removeLightArea(name)` | Brightness of the city's lights in a circle on the ground; `lightAreas` has the areas set. Errors: no name, 16 areas already, no such area |
| `globalConfiguration` [writable] | Applied at start and on every remote set ([Global settings](../configuration/global-settings.md)) |
| `deadReckoningConfiguration` [writable] | Applied to the entity manager and every entity shown ([Entities](../features/entities.md#dead-reckoning-and-smoothing)) |
| `entityMappings` | DIS code → model name, any string ([External models](../features/models.md)) |
| `publishBus`, `tileset`, `modelsPath` [static] | From the configuration (`tileset` and `modelsPath` made absolute) |
| `enableStatus` [writable] | `status` is updated only while true |
| `debugMode` [writable] | Iris' own UI on screen (labels, debug panel, loading screen, hints, quit dialog); off: only the viewports and the entities. Starts from `sen_configuration.yaml`; ++f3++ in Iris switches it and the property follows |

## `display` (`iris.DisplayConfiguration`)

| Member | Behaviour |
|---|---|
| `viewports` [writable] | Each viewport's `camera` names a view, placed at that pixel rectangle. Scaled when the window is not `windowSize`; views in no viewport are hidden. When none of the cameras exists, the automatic layout is used |
| `windowSize`, `windowPosition` [writable] | Applied to the window when it is windowed |

See [Display and views](../configuration/display.md).

## `status` (`iris.IrisStatus`)

Every 0.5 s while `enableStatus` is on:

| Group | Contents |
|---|---|
| `memory` | Physical memory (total, free, used, highest used), this process' virtual memory and what the system can still commit, a pressure level (nominal above 20 % free, warning above 10 %) |
| `gpu` | Adapter name, rendering driver, video memory allocated by Godot |
| `cpu` | Processor name and vendor, logical cores, and a usage figure: the share of the frame the main thread was busy |
| `engine` | Frames per second, frame time, game, render CPU, render-thread setup and GPU times |

Godot does not report everything the type has: `dedicatedVRAM`, `cpu.modelId` and `cpu.microcodeRevision` are 0,
`physicalCores` is the logical core count, and GPU values are empty or 0 when Iris runs headless.

## `request_manager` (`ig_interface.RequestManager`)

HAT/HOT queries against the loaded terrain: one-off (`requestHatHot`), and persistent: the host publishes
`ig_interface.PersistentHatHotRequest` objects and Iris answers each in a `<request>_response` object on
`requestsResponsesBus` (static: the publish bus), updated every *n* frames. Line of sight: one-off (`requestSegmentLineOfSight`, `requestVectorLineOfSight`) and
persistent (`LineOfSightSegmentRequest` / `LineOfSightVectorRequest` objects, answered by `LineOfSightResponse`
objects on the same bus). Their answers say which frame they belong to (`answered`). `requestGeoidHeight` converts heights to and
from mean sea level. See [Terrain queries](../features/terrain-queries.md). Collision detection: `CollisionDetectionRequest` objects, each
answered by a `CollisionDetectionResponse` on the same bus, with an event for every touch. See
[Collisions](../features/collisions.md).

## `channels` (`iris.ChannelGroup`)

Only on the main computer of a scene that several computers show. See [Several computers](../features/multi-channel.md).

| Member | Behaviour |
|---|---|
| `mainChannel` [static] | The main computer's channel |
| `frameLock` [writable] | All draw a frame together |
| `channels` | Every other computer: name, address, `absent`, `late` or `inStep`, how long the main one waited for it (ms, average of the last second), how often it was late |

The other computers publish their own objects on `<publishBus>_<channel>`.

## `buildings` (`iris.BuildingManager`)

The single buildings of the tileset's detailed districts. See [Buildings](../features/buildings.md).

| Member | Behaviour |
|---|---|
| `buildingCount` | Buildings with an identity; 0 until the tileset's list has been read, or when it has none |
| `changedBuildings` | `{ref, state}` of every building that is not intact |
| `detonationDamage` [writable] | Explosions damage the buildings they reach |
| `getBuilding(ref)`, `getBuildingAt(position)`, `getBuildingOnLine(source, destination)` | A `BuildingInfo`, or not set |
| `getBuildingsNear(position, radius)` | Up to 1000, the nearest first |
| `setBuildingState(ref, state)` | Intact, damaged or collapsed. Errors: no such building, no such state in the tileset |
| `resetBuildings()` | Every building intact |
| `buildingChanged(ref, state, previous)` | Event: a building was given another state |

## `places` (`iris.PlaceNames`)

What the places of the tileset are called. See [Names of places](../features/places.md).

| Member | Behaviour |
|---|---|
| `available` | The tileset has names; false until they have been read |
| `attribution` | Who made the names |
| `showLabels` [writable] | Writes them over the free view and the host's views |
| `getPlaceAt(position)` | A `PlaceInfo` (street, house number, postcode, areas, in one line too), or not set when the tileset has no names |

## `wildfires` (`iris.WildfireManager`)

Wildfires and burnt land. See [Wildfires](../features/wildfires.md).

| Member | Behaviour |
|---|---|
| `wildfires` | Every fire and burnt area: number, `burning`, `out` or `burntArea`, position, land burnt when its state last changed |
| `ignite(position, burningFor, spread, size)` | Lights a fire, as if it had been burning for so many seconds. Returns its number |
| `extinguish(id)` | The front stops, the flames die down. Error: no such fire |
| `addBurntArea(corners, hoursAgo)` | Land that burnt earlier. Returns its number, 0 for an outline of less than 3 corners |
| `getBurntArea(id)` | Land burnt by now (m2) |
| `remove(id)`, `clear()` | Takes a fire and its burnt land away, or all |
| `wildfireChanged(id, state)` | Event: a fire was lit or is out, a burnt area was added |

## `airport_manager` (`ig_interface.AirportManager`)

The airports of the world for hosts that take off, land and place aircraft: `getAirport`, `findAirports`,
`getTakeOffStart`, `getApproachStart`, and `currentAirports` around the views (within `currentRange`, writable). Runway
heights are measured on the loaded terrain. See [Airports](../features/airports.md).

## `<view>_feedback` (`iris.ViewFeedback`)

One per host view: what Iris does with it. `status` (empty while it renders, else why not: an entity or a sensor not
there yet); with an EO sensor `electroOptic` (focal length range, camera status twice a second); with an IR sensor
`infrared` (field of view, temperature span, air temperature, NUC); for a gimbal view `gimbal` (configuration in use,
target, last error, mode, angles, rates, the point it looks at, track state; ten times a second). Values are written
only when they change. See [Host views](../features/views.md#feedback).

## `stream_window`, `stream_free`, `stream_<view>` (`iris.VideoStream`)

With the streaming module: the video stream of the window, the free camera and every host view. Writable:
`enabled`, `url`, `codec`, `quality`, `width`, `height`, `fps`, `targetBitrateKbps`. Read: `status` once a second.
See [Video streaming](../features/streaming.md#sen-control).

## Entity extensions (`iris.EntityExtension`)

The objects of `extensions.yaml` (on `iris.extensions`), and the ones made with `createEntityExtension`. Iris tracks
them, but does not apply them to rendering yet (`geodeticOffset` and `centerOffset` have no effect).
