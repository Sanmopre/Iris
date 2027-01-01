# Interface versions

Iris publishes the version of the Sen interface it implements as `IrisControl.interfaceVersion` (a static property
of the `control` object on `publishBus`). The interface is the two STL packages Iris implements, `iris` and
`ig_interface` (`project/types/stl`); the RPR FOM has its own versions.

The version is `major.minor`:

- The **major** changes when a host written for the previous version may break: a type, property, method or event
  removed or renamed, a type or unit changed, or a meaning changed.
- The **minor** changes when something is only added: a new class, property, method, event, enumerator or optional
  field. A host written for 1.0 works with 1.3.

**A host checks the major** when it discovers `control`, and stops (or warns) if it is not the one it was written for:

```cpp
// C++ host (the iris package generated with add_sen_package)
auto control = /* iris::IrisControlInterface* from api.selectAllFrom<iris::IrisControlInterface>("iris.control") */;
const std::string version = control->getInterfaceVersion();
if (version.substr(0, version.find('.')) != "1")
{
  // written for interface 1.x
}
```

Before 1.0 the property did not exist: a host that finds no `interfaceVersion` talks to Iris 0.0.8 or older.

The [interface reference](reference/interface.md), the [browsable reference](reference/browse/index.html) and the
[Interface Control Document](../Iris_Sen_ICD.pdf) (PDF) are generated from the STL of the version below it, by
Sen's own generators (`tools/gen_docs.sh`).

The test `tests/test_interface_version.gd` keeps the version honest: it fails when the interface's STL files change
and `IrisInterface.FINGERPRINT` (`project/scripts/iris/iris_interface.gd`) is not updated with them, so every change
to the interface goes through a version and an entry here.

## 1.14

Added (a host written for 1.13 works unchanged):

- `iris.InfraredSensor.profile` and `iris.ElectroOpticSensor.profile`: which camera it is, by the name of a profile (`turret_mwir_hd`,
  `Turret colour HD`, one of the configuration folder).
- `iris.InfraredSensor.horizontalFovDeg` and `turbulence`.
- `iris.IrStages`: `exchange`, `turbulence`, `motionBlur`, `localContrast`, `analogue`, `compression`; `iris.EoStages`: `motionBlur`,
  `analogue`.

## 1.13

Added (a host written for 1.12 works unchanged):

- `iris.PlaceNames`, published as `places`: what a point of the map is called (`getPlaceAt`: street, house number, postcode, neighbourhood,
  district, town, region, country, and the square, park or building there), and the names written over the picture (`showLabels`).
  See [Names of places](../features/places.md).

## 1.12

Added (a host written for 1.11 works unchanged):

- Class `WeatherDetails`, on the bus of the environment: what the netn weather has no words for. `snowLine` (the height where snow
  begins), `ice` (patches on roads and runways), `lensClouds` over the mountains and `seaFog`. Each may be left out.
  See [Snow line, ice, lens clouds and sea fog](../features/world.md#snow-line-ice-lens-clouds-and-sea-fog).

Changed in behaviour, not in the types: the cloud types altocumulus, altostratus, cirrocumulus and cirrostratus of
`netn.TroposphereLayer` have pictures of their own. Before, they were shown as stratocumulus, stratus and cirrus. The road
conditions of `netn.LandSurface` that speak of ice put ice on the ground.

## 1.11

Added (a host written for 1.10 works unchanged):

- `WildfireManager` (`wildfires` on the publish bus): lights wildfires, puts them out and shows burnt areas. See
  [Wildfires](../features/wildfires.md).

## 1.10

Added (a host written for 1.9 works unchanged; a view that sets no `glass` looks as before while it is dry, and gets drops on its
lens when it rains):

- `BaseView.glass` (`ViewGlass`): what stands before a view: nothing, the lens of a camera or a windscreen with wipers
  (`GlassKind`, `WiperMode`), its ice and its dirt. See [Rain on the lens or windscreen](../features/world.md#rain-on-the-lens-or-windscreen).

## 1.9

Added (a host written for 1.8 works unchanged; files of `deadReckoningConfiguration` without the new key keep working):

- `DeadReckoningConfiguration.maxUpdateAgeMilliseconds`: a moving entity whose producer says nothing for that long stands still
  instead of moving on for ever (0, the default: never).
- `DeadReckoningConfiguration.useCommitTimeAsOrigin` is applied now, and on by default: an update counts from the instant its
  producer committed it. The producer's clock need not be Iris'.
- `IrisStatus.entities` (`EntityInfo`): entities shown, stale ones, and how unevenly their updates come.
- `IrisStatus.requests` (`RequestInfo`): the standing requests and whether Iris keeps up with them.

Changed in behaviour, not in the types: the standing answers (heights, lines of sight) about an entity now hold for the frame that
is drawn, not for the one before; and they share a time per frame, so a host that asks for more than fits gets its answers late
instead of slowing every frame. See [Entities](../features/entities.md) and [Terrain queries](../features/terrain-queries.md).

## 1.8

Added (a host written for 1.7 works unchanged; entities are now hit at their models' triangles and not at the box around them):

- Heights above mean sea level: `HatHotResponseBody.hotMeanSeaLevel`, `LineOfSight.heightMeanSeaLevel`, `HeightReference` with
  `GeodeticHatHotRequest.heightReference` and `BaseLineOfSightRequest.heightReference`, `RequestManager.requestGeoidHeight`.
- `ig_interface.HostFrame` (host), and `AnswerFrame` in `answered` of `GeodeticHatHotResponse`, `EntityHatHotResponse` and
  `LineOfSightResponse`: the host's frame, Iris' frame and the time an answer holds for.
- `BaseLineOfSightRequest.allSurfaces` and `minimumOpacity`, `LineOfSightSegmentRequest.hitDestinationEntity`,
  `LineOfSight.pointOnEntity` and `opacity`.
- `LineOfSightOptions` with `RequestManager.requestSegmentLineOfSightWith` and `requestVectorLineOfSightWith`: all of it once.

See [Terrain queries](../features/terrain-queries.md).

## 1.7

Added (a host written for 1.6 works unchanged):

- `ig_interface.CollisionDetectionRequest` (host) and `CollisionDetectionResponse` (Iris): the collision detection of CIGI. Segments
  against the terrain and the models of entities, volumes against volumes, masks by kind and by material, events in every frame or
  at the beginning and the end. See [Collision detection](../features/collisions.md).

## 1.6

Only the descriptions changed (a host written for 1.5 works unchanged):

- `iris.CPUInfo.physicalCores` and `modelId`, `iris.GPUInfo.dedicatedVRAM` and `iris.MemoryStatus.total` are 0 when Iris does not know
  them, as `microcodeRevision` already was; `iris.CPUInfo.brand` and `vendor` are then empty. Until Iris 0.0.8 `physicalCores`
  repeated `logicalCores`.

## 1.5

Added (a host written for 1.4 works unchanged):

- `iris.ChannelGroup`, published as `channels` by the main computer of a scene that several computers show: which ones are there, in
  step or late, and the frame lock (`frameLock`). See [Several computers](../features/multi-channel.md).
- The types `iris.ChannelState`, `ChannelInfo` and `ChannelInfos`.

## 1.4

Added (a host written for 1.3 works unchanged):

- `iris.BuildingManager`, published as `buildings`: the single buildings of the tileset's detailed districts. Which one is at a
  place or on a line of sight, its name, use, height, floors and year, and its state: intact, damaged or collapsed
  (`setBuildingState`, `resetBuildings`, the event `buildingChanged`, `changedBuildings`). Explosions damage buildings while
  `detonationDamage` is on. See [Buildings](../features/buildings.md).
- `ig_interface.Material` in HAT/HOT and line-of-sight answers now says what the surface is made of (asphalt, brick, glass,
  grass...) where the tileset knows it. Until 1.3 it was only `water` or `unknown`; both are still answered.
- `iris.IrisControl.setLightGroup(group, level)` and `resetLightGroups()`: switch or dim a group of lights, such as the
  PAPI of a runway, an airport, the warning lights of tall structures or a district. `lightGroups` has the groups of the
  loaded tiles, `lightGroupLevels` what was set.
- `iris.IrisControl.setLightArea(area)` and `removeLightArea(name)`: the same for the street lamps, windows and rooms in a
  circle on the ground (`iris.LightArea`). `lightAreas` has the areas set.
- The types `iris.LightGroupLevel`, `LightGroupLevels`, `LightArea` and `LightAreas`.

## 1.3

Added (a host written for 1.2 works unchanged):

- `ig_interface.AirportManager`, published as `airport_manager` on `publishBus`, with the types of
  `ig_interface/airports.stl`: airports, their runways, and where aircraft start on them
  ([Airports](../features/airports.md)).

## 1.2

Added (a host written for 1.1 works unchanged):

- Iris reads `ig_interface.CelestialSphere`: the date and time of the host ([Time of day](../features/world.md#time-of-day)).
  The type is the same; until now nothing read it.

Outside the two packages, Iris now also reads the weather of the NETN FOM (`netn.Weather` and its subclasses,
[Weather from the host](../features/world.md#weather-from-the-host)).

## 1.1

Added (a host written for 1.0 works unchanged):

- `iris.EngineInfo.targetFramesPerSecond`: the rate Iris holds (`maxFPS`, or the display's refresh rate with
  `vsync`, the lower of the two; 0 = none).
- `iris.EngineInfo.lateFrames`: frames since Iris started that took longer than 1.5 target periods (missed frames).
- `iris.EngineInfo.longestFrameTime`: the longest frame since the previous status update (milliseconds).

## 1.0

The first versioned interface (Iris 0.1.0). Everything published until 0.0.8, plus:

- `iris.IrisControl.interfaceVersion` (static): this version.
