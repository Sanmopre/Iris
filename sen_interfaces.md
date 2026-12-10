# Sen interfaces of Iris

The Sen objects Iris publishes and the ones it consumes: what works now, and what is still missing. Iris uses
two STL packages and the RPR FOM:

| Package | Sources | Generated GDScript | Role |
|---|---|---|---|
| `ig_interface` | `project/types/stl/ig_interface/*.stl` | `project/sen_types/ig` | Shared with the Unreal IG: views, RequestManager, HAT/HOT and line-of-sight requests |
| `iris` | `project/types/stl/iris/*.stl` | `project/sen_types/iris` | Iris' own control interface. It is the Unreal IG's `mirror` package (sen_link) renamed to `iris` |
| RPR FOM 2.0 / NETN | `project/types/fom/**` | `project/sen_types/fom` | Entities (`rpr.BaseEntity` and derived classes) |

`tools/gen_types.sh` regenerates the three folders. Iris uses no compiled Sen package: sen_gdscript parses the
sources when the kernel starts (`sen/publish/extra_type_dirs` lists `sen_types/ig` and `sen_types/iris`). Exported
builds load the copies bundled under `sen_types/*/sen_sources/`.

## The `iris` package (from sen_link's `mirror`)

The Unreal IG's STL files were copied with `mirror` renamed to `iris`:

| sen_link (`mirror`) | Iris (`iris`) | Status |
|---|---|---|
| `mirror.stl`: `mirror.MirrorControl` | `iris.stl`: `iris.IrisControl` | **Implemented** |
| `display.stl`: `mirror.DisplayConfiguration` | `display.stl`: `iris.DisplayConfiguration` | **Implemented** |
| `status.stl`: `mirror.MirrorStatus` | `status.stl`: `iris.IrisStatus` | **Implemented** |
| `common.stl` | `common.stl` | Types only |
| `entity_extension.stl`: `mirror.EntityExtension` | `entity_extension.stl`: `iris.EntityExtension` | Published and tracked; not applied to rendering |
| `cinematic_camera.stl`: `mirror.CinematicCamera` | not imported | Left out on purpose |
| `database.stl`: `mirror.Database` | not imported | Left out on purpose |

The renamed types have different names, so their hashes differ from the `mirror` ones. A host written for the
Unreal IG has to use the `iris.*` class names and the `iris.*` buses. The structure of every type is unchanged.

## Configuration (`project/config/`)

The folder has the same layout as the Unreal IG's `Config/`, with `mirror` renamed to `iris`. The `IrisConfig`
autoload looks for it in this order: `-- --config=<dir>`, `IRIS_CONFIG`, `config/` next to the executable
(`tools/ci/package.sh` puts one in every release archive), and `res://config`. An exported game with no
`config/` folder next to it extracts the copy in the .pck to `user://config`.

| File | Used for |
|---|---|
| `boot.yaml` | Sen kernel configuration (ether). `IrisConfig` passes it to the Sen autoload, which is why `IrisConfig` is now listed first among the autoloads |
| `config.yaml` | Includes the five files below. Read once, then given to the objects |
| `sen_configuration.yaml` | `publishBus` (`iris.control`), `tileset`, `modelsPath`, `currentQueries`, `enableStatus` |
| `global_configuration.yaml` | `IrisControl.globalConfiguration`. `screenMode` is `windowedFullscreen` (the Unreal file had `windowed`), so Iris keeps opening full screen as before |
| `dead_reckoning_configuration.yaml` | `IrisControl.deadReckoningConfiguration` |
| `entity_mappings.yaml` | `IrisControl.entityMappings` |
| `display_configuration.yaml` | `iris.DisplayConfiguration` (`display`) |
| `extensions.yaml` | `iris.EntityExtension` objects published when Iris starts. The format is a kernel config's `objects` list, filled by Sen's YAML loader. In the Unreal IG a kernel `build` component publishes them, which needs a compiled package; Iris publishes them from GDScript instead |

Objects are filled through Sen's own YAML loader (`SenLocalObject.load_yaml`, which uses `adaptVariant`), so
enumerators can be given by name and `"true"` or `1920` reach the property with its real type. `SenLocalObject.read_yaml`
on its own is not enough for this: it returns untyped scalars, and `"false"` would convert to `true`.

## Objects Iris publishes

Everything except the extensions goes on the publish bus (`publishBus`, `iris.control` by default), as in sen_link.
`project/scripts/iris/iris_sen_control.gd` (node `IrisSenControl` in `main.tscn`) publishes them.

### `control` (`iris.IrisControl`)

| Member | Behaviour in Iris |
|---|---|
| `availableCameras` | Names of the views Iris renders. Updated when a view is added or removed |
| `availableEntities` | `{entity, usingExtension}` for every entity shown. `usingExtension` is true while an `iris.EntityExtension` for that entity reaches Iris through one of its queries |
| `currentQueries` | The Sen queries Iris takes all its objects from (see below) |
| `addNewQuery(query)` | Opens the query and routes its objects. Returns an error for a duplicate, for a query with no `FROM <bus>`, and for one that Sen rejects (it waits `query_check_time`, 0.3 s, for that rejection) |
| `removeQuery(query)` | Closes the query. Objects that no other query delivers are removed from Iris |
| `createEntityExtension(entity, bus)` | Publishes `<entity>_extension` on `bus`. Errors: already exists, no bus |
| `deleteEntityExtension(entity, bus)` | Removes an extension Iris published. Errors: not found, different bus |
| `globalConfiguration` [writable] | Applied when Iris starts and on every remote set (see below) |
| `deadReckoningConfiguration` [writable] | Applied to the entity manager and to every entity already shown |
| `entityMappings` | Each DIS code is given a model (`BaseEntityManager.entity_models`). The model's scene, if there is one, is used as the entity's visual |
| `publishBus` [static] | From the configuration |
| `tileset` [static] | Iris-only (not in sen_link's `MirrorControl`): the tileset Iris loads, from `sen_configuration.yaml` (a relative path is made absolute against the configuration folder; `""` loads no terrain). The YAML files are Iris' only configuration: `--tileset`, `IRIS_TILESET` and `iris.cfg` are gone |
| `modelsPath` [static] | Iris-only: the folder of external models (glTF + YAML descriptor, see `models_extensions.md`), from `sen_configuration.yaml` (a relative path is made absolute against the configuration folder; absent: `models` in the configuration folder if there is one). Iris ships no models |
| `currentTimestamp` | Time since the Unix epoch, set every frame. sen_link uses the kernel time instead |
| `enableStatus` [writable] | `status` is updated only while this is true |

`globalConfiguration` → Godot (`scripts/iris/iris_global_settings.gd`):

- `timeDilation` → `Engine.time_scale`; `maxFPS` → `Engine.max_fps`; `vsync` → the window's V-Sync;
  `outputHDR` → the window's HDR output, when this Godot version has it.
- `screenMode` → the window mode; `resolution` → the window size (windowed only). Window settings are skipped
  when the command line sets the window itself (`--resolution`, `--windowed`, ...) or when running headless.
- `superResolution`: every method maps to FSR 2. `screenPercentage` sets the 3D scale, and
  `optimalScreenPercentage` keeps the project's own scale.
- Scalability (`epic` is the project's current settings):
  - shadows → atlas size and soft-shadow quality
  - post-processing → SSAO quality
  - global illumination → SSIL quality
  - textures → anisotropic filtering
  - anti-aliasing → MSAA 2x at `cinematic`
  - view distance → the 3D Tiles maximum screen-space error

`deadReckoningConfiguration` → `BaseEntityManager`: `smoothing`, `maxDistance`, `maxDeltaTimeMilliseconds`,
`smoothingIntervalMilliseconds`, the position and orientation convergence times, and the two dampings.

### `display` (`iris.DisplayConfiguration`)

| Member | Behaviour in Iris |
|---|---|
| `viewports` [confirmed, writable] | The host's layout of the views. Each viewport's `camera` names a view, which is placed at that pixel rectangle. Rectangles are scaled when the window is not `windowSize`, and views in no viewport are hidden. When none of the cameras exists, Iris uses its automatic layout (main view plus insets); F2 still switches to free-fly |
| `windowSize`, `windowPosition` [writable] | Applied to the window when it is windowed |

### `status` (`iris.IrisStatus`)

Updated every `status_period` (0.5 s) while `enableStatus` is on (`scripts/iris/iris_status_sampler.gd`):

- `memory`
  - physical: total, free and used from the OS, and the highest used value seen
  - virtual: this process' memory and the memory the system can still commit
  - pressure: from the free fraction (nominal above 20 %, warning above 10 %)
- `gpu`: adapter name, rendering driver, VRAM allocated by Godot
- `cpu`: processor name and vendor, logical cores, and a usage figure: the share of the frame the main thread was busy
- `engine`: fps, frame time, and thread times (game, render CPU, render-thread setup, GPU)

### Other objects Iris publishes

- `request_manager` (`ig_interface.RequestManager`) is now on the publish bus (`iris.control`). It was on
  `ig.control` before; set `IgRequestManager.bus` to override. It answers HAT/HOT one-off and persistent requests
  (`GeodeticHatHotResponse`, `EntityHatHotResponse` and `EntityHatHotExtendedResponse` objects).
- The `iris.EntityExtension` objects listed in `extensions.yaml` (on `iris.extensions`), and the ones created with
  `createEntityExtension`.

## Objects Iris consumes

From `currentQueries`. They replace the entity and view managers' own subscriptions
(`set_external_feed(true)`). An object that several queries deliver is handled once.

| Default query | Objects | Handled by |
|---|---|---|
| `SELECT rpr.BaseEntity FROM ig.result` | RPR entities | `BaseEntityManager` (dead reckoning, visuals, models) |
| `SELECT * FROM ig.env` | `ig_interface.View`, `SensorView` | `IgViewManager` |
| `SELECT * FROM iris.extensions` | `iris.EntityExtension` | `availableEntities.usingExtension` |
| `SELECT * FROM iris.control` | Iris' own objects (as in sen_link) | Not used |
| `SELECT * FROM dcs.mission` | Kept from the Unreal config | Nothing in Iris uses them yet |

## Verification

- `project/tests/test_iris_interface.gd` (headless, in CI): runs as a host on the bus. It checks:
  - every object and its configuration values
  - the status values
  - the extensions
  - an RPR F-18 that shows up in `availableEntities` with its extension and model `f18`
  - a view that shows up in `availableCameras` and is laid out by `viewports`
  - every method and its errors
  - remote sets of every writable property, and that Iris applied them
- From a second process (over ether, `tests/probe_buses.gd -- 10 iris.control iris.extensions`): all objects and
  values are visible.
- A Windows export with `tools/ci/smoke_test.sh`, which now also requires `control`, `display` and `status` on
  `iris.control`. It was run with the configuration in the .pck and with a `config/` folder next to the
  executable.

## What is missing

**Left out on purpose**

- `iris.CinematicCamera` and `iris.Database`: their STL files were not imported.

**Partly implemented**

- **Entity extensions** are published and tracked, but Iris does not apply them: `skin`, `geodeticOffset`,
  `centerOffset` and `metadata` have no effect on rendering.
- **Entity models**: only `flare` has a scene (`model_scenes`). The other models (f18, a400m, cvn74, ...) are drawn
  as the default cubes until their scenes are added. An unmapped DIS code falls back to the same code with its
  trailing fields set to 0.
- **globalConfiguration**: `overallQuality`, `reflectionQuality` (Godot 4.7 has no SSR quality setting),
  `visualEffectQuality`, `foliageQuality` and `shadingQuality` are not applied. Every super-resolution method maps
  to FSR 2.
- **deadReckoningConfiguration**: `useCommitTimeAsOrigin` and `algorithm` are not applied. Each RPR spatial carries
  its own algorithm, and sen_link ignores this field for RPR classes too.
- **IrisStatus**: Godot does not report these, so they are approximations or 0:
  - `dedicatedVRAM` is 0
  - `cpu.modelId` and `cpu.microcodeRevision` are 0
  - `physicalCores` is the logical core count
  - `cpu.usage` is the main thread's busy share of the frame, not process CPU time
  - GPU name and render times are empty or 0 when headless

**Not implemented**

- **Munition events**: sen_link has a `MunitionEventSourceManager` (`base.MunitionEventSource`); Iris does not
  handle them.
- **Line of sight**: `RequestManager.requestSegmentLineOfSight` and `requestVectorLineOfSight` fail with "not
  implemented".
- **Debug panel**: its Entities page shows IrisControl's queries but does not edit them. Edit them through
  `addNewQuery` / `removeQuery` instead.

**Limitations and differences from sen_link**

- **sen_gdscript**: two subscriptions with the same query text in one process collide ("already a source with the
  same interest specification"). Iris never opens a query twice, and a host in another process is not affected.
  An in-process test has to use different query text (the test uses one query per class).
- **Changes for existing hosts**: `request_manager` moved from `ig.control` to `iris.control`. Hosts that look for
  it on `ig.control` need `publishBus: "ig.control"` in `sen_configuration.yaml`, or the new bus.
