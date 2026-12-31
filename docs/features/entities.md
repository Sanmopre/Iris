# Entities and dead reckoning

Iris draws every RPR `BaseEntity` its queries deliver (`SELECT rpr.BaseEntity FROM ig.result` by default):
aircraft, ground vehicles, ships, people, munitions, expendables. `BaseEntityManager`
(`project/scripts/entities/base_entity_manager.gd`) creates one `SenEntity` node per object and keeps it on the
globe.

People move by themselves as the host's attributes say: [People](people.md).

## Placement

- Positions are kept as **ECEF doubles** (`BaseEntity.spatial`) and turned into engine coordinates every frame,
  relative to the floating origin (the camera), so entities are precise to the millimetre anywhere on Earth.
- The entity's body frame in Godot axes is −Z forward, +X right, +Y up. RPR orientation (ψ, θ, φ relative to ECEF)
  is converted to it.
- Placement happens in the camera placement step (`GeoViews`), right before the cameras are placed: a camera
  attached to an entity sees this frame's position, not last frame's, so attached views do not lag or jitter.

## Dead reckoning and smoothing

Hosts publish positions at their own rate (often 5-30 Hz, sometimes less). Between updates Iris extrapolates each
entity with **the algorithm its RPR spatial names** (static, FPW, RPW, RVW, FVW, FPB, RPB, RVB, FVB), and smooths
the jump when an update arrives.

This runs **in C++**, in sen-gdscript's `SenEntityStates`, with Sen's own library (`sen::util`), so Iris moves entities
exactly as other Sen applications predict them. An update goes from Sen straight into it: no script runs per update or
per entity, only one call per frame. Where the extension has no `SenEntityStates` (an older sen-gdscript), or with
`BaseEntityManager.native_dead_reckoning` off, the GDScript port of the same library does it (`SenDeadReckoner`), as
before; the tests compare the two.

**The time of an update is the instant its host committed it**, not the frame in which Iris saw it. Over a network
updates arrive unevenly, and stamped at arrival a fast aircraft was drawn up to 4 m back and forth and its speed swung
by 2 to 4 %. The host's clock need not be Iris': Iris takes the smallest difference it has seen as the difference of
the two clocks (the fastest update counts as not delayed), follows a drift of the clocks, and starts again when the
host's clock is set. What remains is the delay of the fastest update, which is steady. `IrisStatus.entities` tells how
much later than the fastest the updates came (`meanUpdateDelay`, `maxUpdateDelay`).

`dead_reckoning_configuration.yaml` (`IrisControl.deadReckoningConfiguration`):

```yaml
deadReckoningConfiguration:
  smoothing: true                          # smooth the jumps between updates
  maxDistance: 100000.0                    # no smoothing for jumps bigger than this (m): teleports
  maxDeltaTimeMilliseconds: 1000           # no smoothing after a gap longer than this
  smoothingIntervalMilliseconds: 20.0      # integration step of the smoothed solution
  positionConvergenceTimeMilliseconds: 500.0
  positionDamping: 1.0
  orientationConvergenceTimeMilliseconds: 50.0
  orientationDamping: 20.0
  useCommitTimeAsOrigin: true              # updates count from when the host committed them (false: from when they arrive)
  algorithm: drRVW                         # not applied: each RPR spatial carries its algorithm
  maxUpdateAgeMilliseconds: 0              # a moving entity stands still after so long without an update (0: never)
```

A host can change these values at run time; they apply to every entity already shown.

**A host that says nothing more.** Sen removes the objects of a host that leaves the bus, and Iris removes their entities.
A host that stays on the bus but stops updating (it hangs, or its simulation is paused without freezing the entities) is
different: its entities move on as their last update says, a fast aircraft 150 km in ten minutes. With
`maxUpdateAgeMilliseconds` a moving entity stands still once its last update is that old, and `IrisStatus.entities.stale`
counts it; its next update moves it again. It is 0 by default, because a host may rightly stay silent for long: Sen sends
a property only when it changes, and a ship on a straight course needs no update for minutes. Set it to a little more
than the longest silence of your hosts (12000 for hosts that repeat every 5 s, as DIS does).

## Visuals

The visual of an entity is chosen in this order:

1. **An external model**, when its DIS entity type maps to one in `entity_mappings.yaml` and the models folder has
   it ([External 3D models](models.md)). An unmapped code falls back to the same code with its trailing fields set
   to 0, so `1:2:225:1:3:0:0` matches every F-16 version.
2. **A scene by class**: the most specific class of the entity's lineage found in `BaseEntityManager.class_scenes`.
   `rpr.Expendables` uses the burning flare scene, for example.
3. **A cube** sized and coloured by class (`class_cube_sizes`, `class_colors`).

While an external model loads (the first time it is needed), the entity shows its fallback.

Road vehicles then move by themselves: wheels, springs, lamps ([Cars, vans, lorries and buses](vehicles.md)).

## Labels

Each entity gets a label just above its visual along the local vertical: the RPR marking when the class has one,
else the Sen object name. Labels are on their own render layer, so sensor cameras (infrared) do not draw them.

## Entity views strip

`EntityViews` (`project/scripts/ui/entity_views.gd`, not in the main scene by default) is a node you can add to get a
strip of chase cameras along the bottom of the window, one per entity of chosen classes (up to `max_views`), in the
order of their names.

## Signals for scripts

`BaseEntityManager` emits `entity_added(entity)`, `entity_removed(entity)` and `detonation_shown(ecef, size, kind)`,
so other scripts can react to entities (a HUD, an effect, a test). `SenEntity` exposes the Sen object and its typed
proxy, the class lineage, the DIS type and model name, `get_lla()`, the visual, the label and the articulations.
