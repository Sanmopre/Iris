# Objects Iris consumes

Iris takes every object it shows from the queries in `currentQueries` (`sen_configuration.yaml`). A host can change
them at run time with `IrisControl.addNewQuery` and `removeQuery`. An object that several queries deliver is handled
once.

| Default query | Objects | Used by |
|---|---|---|
| `SELECT rpr.BaseEntity FROM ig.result` | RPR entities | `BaseEntityManager`: dead reckoning, visuals, models, articulations, effects, labels ([Entities](../features/entities.md)) |
| `SELECT base.MunitionEventSource FROM ig.result` | Munition event sources | An explosion for every `munitionDetonation` event ([Effects](../features/effects.md#explosions)) |
| `SELECT * FROM ig.env` | `iris.BaseView` (`FreeView`, `AttachView`, `GimbalView`) and `iris.BaseSensor` (`ElectroOpticSensor`, `InfraredSensor`); `ig_interface.PersistentHatHotRequest`, `ig_interface.CollisionDetectionRequest`, `ig_interface.HostFrame`; `ig_interface.CelestialSphere`, `netn.Weather` and its subclasses | `IgViewManager` ([Host views](../features/views.md)); `IgRequestManager` ([Terrain queries](../features/terrain-queries.md#persistent-requests), [Collision detection](../features/collisions.md)); `IrisEnvironment` ([Time of day](../features/world.md#time-of-day), [Weather from the host](../features/world.md#weather-from-the-host)) |
| `SELECT * FROM iris.extensions` | `iris.EntityExtension` | `availableEntities.usingExtension` |
| `SELECT * FROM iris.control`, `SELECT * FROM dcs.mission` | | Kept from the Unreal IG's configuration; not used yet |

## Entity attributes Iris uses

| RPR attribute | Use |
|---|---|
| `spatial` | Position, orientation, velocities and the dead-reckoning algorithm. Height, roll and pitch of ships come from the waves unless a [setting](../features/ships.md#who-decides-what) leaves them to the host |
| `entityType` | DIS type → model ([External models](../features/models.md)) |
| `marking` | The label |
| `articulatedParametersArray` | Moving parts of external models; indicators and doors of [road vehicles](../features/vehicles.md); speed or angle of [rotors and propellers](../features/rotors.md#how-fast-they-turn) |
| `powerPlantOn` | [Rotors and propellers](../features/rotors.md#how-fast-they-turn) turn |
| `headLightsOn`, `spotLightsOn`, `tailLightsOn`, `brakeLightsOn`, `runningLightsOn`, `interiorLightsOn`, `formationLightsOn`, `antiCollisionLightsOn`, `hatchState`, `rampDeployed` | Lamps and doors of [road vehicles](../features/vehicles.md) |
| `afterburnerOn`, `engineSmokeOn`, `trailingEffectsCode`, `smokePlumePresent`, `flamesPresent`, `damageState` | [Effects](../features/effects.md) |
| `navigationLightsOn`, `antiCollisionLightsOn`, `formationLightsOn`, `landingLightsOn` | [Aircraft lights](../features/effects.md#aircraft-lights) |

## Known limits

- **Munition fire events** are not shown (only detonations).
- **sen-gdscript** cannot open the same query text twice in one process. Iris never does; a host in another process
  is not affected.
- The producer's **commit time** is not available, so dead reckoning starts when an update is received.
