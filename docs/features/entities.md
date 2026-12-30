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
the jump when an update arrives. `SenDeadReckoner` is a GDScript port of Sen's own `sen::util::DeadReckoner`
(algorithms and smoothing), so Iris moves entities exactly as other Sen applications predict them.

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
  useCommitTimeAsOrigin: false             # not applied (see below)
  algorithm: drRVW                         # not applied: each RPR spatial carries its algorithm
```

A host can change these values at run time; they apply to every entity already shown. `useCommitTimeAsOrigin` is not
applied: sen-gdscript does not expose the producer's commit time, so extrapolation starts when the update is
received.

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
