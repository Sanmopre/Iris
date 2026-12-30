# Sen interface

Iris is driven over [Sen](https://github.com/airbus/sen), a publish/subscribe middleware: programs publish
**objects** (typed, with properties, methods and events) on named **buses**, and others subscribe to them with
**queries**. Iris both reads objects (entities, views) and publishes its own (control, status, requests, EO cameras,
video streams).

## Buses

| Bus | Direction | Objects |
|---|---|---|
| `ig.result` | Host → Iris | RPR entities (`rpr.BaseEntity` and derived), `base.MunitionEventSource` |
| `ig.env` | Host → Iris | Views (`iris.FreeView`, `AttachView`, `GimbalView`), sensors (`iris.ElectroOpticSensor`, `InfraredSensor`), persistent HAT/HOT requests (`ig_interface.PersistentHatHotRequest`), collision detection (`ig_interface.CollisionDetectionRequest`), the host's frame number (`ig_interface.HostFrame`), the time (`ig_interface.CelestialSphere`) and the weather (`netn.Weather` and its subclasses) |
| `iris.control` (`publishBus`) | Iris → host, writable by the host | `control`, `display`, `status`, `request_manager` and the `<request>_response` objects, `eo_*`, `stream_*` |
| `iris.extensions` | Both | `iris.EntityExtension` |

The bus names come from the [configuration](../configuration/index.md): what Iris reads is `currentQueries` (the
host can change it at run time), and where Iris publishes is `publishBus`.

- [Objects Iris publishes](published.md): everything a host can read and write on Iris.
- [Objects Iris consumes](consumed.md): what Iris takes from the host.
- [Writing a host](hosts.md): how to drive Iris from a simulation.

## Type packages

Iris uses two STL packages and the RPR FOM. Their sources are part of the project, and the GDScript Iris uses is
generated from them:

| Package | Sources | Generated into | Role |
|---|---|---|---|
| `ig_interface` | `project/types/stl/ig_interface/*.stl` | `project/sen_types/ig` | Shared with the Unreal IG: `RequestManager`, HAT/HOT and line-of-sight requests, collision detection |
| `iris` | `project/types/stl/iris/*.stl` | `project/sen_types/iris` | Iris' own interface: `IrisControl`, `DisplayConfiguration`, `IrisStatus`, `EntityExtension` (the Unreal IG's `mirror` package, renamed), the host's views and sensors, `ViewFeedback`, `VideoStream` |
| RPR FOM 2.0, NETN, Link 16 | `project/types/fom/{rpr,netn,link16}` | `project/sen_types/fom` | Entities, interactions, weather |
| `base` (Iris) | `project/types/fom/base/Base.xml`, `mapping/mapping.xml` | `project/sen_types/fom` | `base.MunitionEventSource` and `base.CollisionEventSource`: RPR interactions as Sen events |

The interface is versioned: Iris publishes `IrisControl.interfaceVersion`, and every change is in
[Interface versions](interface-changelog.md). The [Interface reference](reference/interface.md) lists every type,
property, method and event, generated from the STL by Sen's `sen generate mkdocs`; the same reference is a
[browsable page](reference/browse/index.html) and, with the buses and conventions, the
[Interface Control Document](../Iris_Sen_ICD.pdf) (PDF).

`tools/gen_types.sh` regenerates the three folders. Iris uses **no compiled Sen package**: sen-gdscript parses the
type sources when the kernel starts, and an exported Iris loads the copies bundled in its `.pck`. A host compiles the
same STL files with Sen's code generator to talk to Iris.

### Where the FOM files come from

| Files | Origin | Terms |
|---|---|---|
| `fom/rpr`, `fom/link16` | SISO: RPR FOM 2.0 (SISO-STD-001.1-2015), Link 16 module (SISO-STD-002-2021), unmodified | Royalty-free licence for any use, with the attribution *"Reprinted with permission from SISO Inc."* |
| `fom/netn` | NATO MSG: [NETN-FOM](https://github.com/AMSP-04/NETN-FOM), unmodified | CC BY-ND 4.0: redistributed unchanged, with attribution |
| `fom/base`, `fom/mapping/mapping.xml` | Iris | Iris' own |

Each folder's `source.txt` has the details, and release archives carry the notices in `licenses/`.

### `iris` package files

| File | Types |
|---|---|
| `iris.stl` | `IrisControl` |
| `display.stl` | `DisplayConfiguration` |
| `status.stl` | `IrisStatus` |
| `entity_extension.stl` | `EntityExtension` |
| `common.stl` | Shared types: configurations, quality levels, screen modes, positions, orientations... |
| `view.stl` | `BaseView`, `AttachView`, `FreeView`; `FoV`, `Clip`, `MirrorMode` |
| `gimbal.stl` | `GimbalView`, `GimbalFunction` (and its functions), `GimbalJoystick`, `GimbalConfiguration`, `GimbalFeedback`, `GimbalStatus` |
| `sensors/sensor.stl` | `BaseSensor` |
| `sensors/eo.stl` | `ElectroOpticSensor`, `EoStages`, `EoStatus`, `EoGainMode`, `ElectroOpticFeedback` |
| `sensors/ir.stl` | `InfraredSensor`, `IrStages`, `IrStatus`, `IrGainMode`, `IrPalette`, `InfraredFeedback` |
| `feedback.stl` | `ViewFeedback` |
| `streaming.stl` | `VideoStream`, `VideoStreamStatus`, `VideoCodec`, `VideoQuality` |

!!! note "Coming from the Unreal IG"
    The `iris` types are the Unreal IG's `mirror` types (from sen_link) with the package renamed, so the structure
    of every type is the same but the names and hashes differ: a host written for the Unreal IG has to use the
    `iris.*` class names and buses. `mirror.CinematicCamera` and `mirror.Database` were left out on purpose.
