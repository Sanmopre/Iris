# Iris

An image generator (IG) on Godot 4.7.2, driven over [Sen](https://github.com/airbus/sen).

**Documentation: https://www.santiagomoliner.com/Iris/** (built from `docs/` with MkDocs Material). Downloads:
[Releases](https://github.com/Sanmopre/Iris/releases).

The Godot project is in `project/`, with addons from submodules:

| Addon | Submodule | What it gives |
|---|---|---|
| `cesium_godot` | [godot_twin](https://github.com/Sanmopre/godot_twin) (`submodules/godot_twin`) | Georeferenced 3D Tiles, atmosphere, clouds, weather, ocean, airport lights, multi-view cameras, terrain ray queries |
| `godot_sen` | [sen-gdscript](https://github.com/Sanmopre/sen-gdscript) (`submodules/sen_gdscript`) | Sen bus bridge: the `Sen` autoload, publishing from GDScript, objects filled from YAML, the type generator |
| `godot_streaming` (optional) | [godot_streaming](https://github.com/Sanmopre/godot_streaming) (`submodules/godot_streaming`) | Live video streaming and recording of viewports, on FFmpeg |

Contents: [Setup](#setup) · [Running](#running) · [Configuration](#configuration) · [Sen interface](#sen-interface) ·
[External models](#external-models) · [Features](#features) · [Tests](#tests) · [Builds and releases](#builds-and-releases) ·
[Performance](#performance) · [Roadmap](#roadmap)

## Setup

```bash
git clone --recurse-submodules https://github.com/Sanmopre/Iris.git
cd Iris
python tools/link_addons.py               # links the addons into project/addons/ (and godot_twin's test project)
GODOT=/path/to/godot tools/gen_types.sh   # Sen types from project/types (needs the godot_sen binaries)
```

The addons' binaries are not in git. Build them in each submodule (see their READMEs), or for `godot_sen` unzip the
release's `bin/` into `submodules/sen_gdscript/project/addons/godot_sen/bin/`. The binaries must match the submodule
commits. Then open `project/project.godot` with Godot 4.7.2. Road traffic is optional: build it with
`submodules/godot_twin/traffic/build.sh` and run `link_addons.py` again (it links `twin_traffic` once it is built).
Video streaming is optional too: build it with `submodules/godot_streaming/build.bat` (Windows) or `build.sh` (Linux)
and run `link_addons.py` again (it links `godot_streaming` once it is built).

## Running

1. Set the tileset and the models folder in `project/config/sen_configuration.yaml` (a build reads `config/` next to
   the executable). Neither is shipped.
2. Start a Sen producer, e.g. the recording replay (it runs Sen's `cli_run` with `ether` and the `replayer`;
   edit `SEN_RELEASE_DIR` and `RECORDING` at the top, or pass another recording folder as the argument):

   | Script | Recording | What it shows |
   |---|---|---|
   | `tests\replay_a400.bat` | `sen-recordings/a400` | An A400M (`rpr.Aircraft`) dropping chaff and flares (`rpr.Expendables`) on `ig.result` |

   The launchers in `tests\` are local (every `.bat` is ignored by git); see `docs/getting-started/running.md`.

3. Run Iris (Play in the editor, or the exported `Iris.exe` / `Iris.x86_64`).

Operator keys: F3 debug mode (labels, debug panel with every scene setting, hints; off by default, then the screen
shows only the viewports and the entities), Esc quit dialog (Enter quits, Esc resumes), F2 free camera (right
mouse + WASD/QE, wheel zoom; slower near the ground, never below the terrain), F6 infrared and F7 EO camera on the
free camera (with EO the wheel zoom drives the lens' focal length).

Orbit camera (F): attaches the free camera to the aircraft nearest the centre of the view and orbits it with the horizon
kept level (it does not roll or pitch with the aircraft). Right mouse turns around it, the wheel changes the distance,
WASD/QE move the orbit centre (Shift faster), R puts the centre back on the aircraft, the arrow keys switch to the
previous / next aircraft, and F again returns to free flight from where the camera is. The camera never goes below the
terrain.

## Configuration

Iris reads its whole configuration from YAML files in a configuration folder, the same layout as the Unreal IG's
`Config/`. The `IrisConfig` autoload (`project/scripts/iris_config.gd`, listed before `Sen`) finds it in this order:
`-- --config=<dir>`, the `IRIS_CONFIG` environment variable, `config/` next to the executable, the project's
`res://config` (copied out to `user://config` in an exported game without one).

| File | Contents |
|---|---|
| `boot.yaml` | Sen kernel configuration (loads `ether`); passed to the Sen autoload |
| `config.yaml` | Includes the five files below; read once and given to the objects |
| `sen_configuration.yaml` | `publishBus` (`iris.control`), `tileset`, `modelsPath`, `traffic`, `currentQueries`, `enableStatus` |
| `global_configuration.yaml` | `IrisControl.globalConfiguration`: time dilation, max FPS, V-Sync, HDR, window mode and resolution, scalability, super resolution |
| `dead_reckoning_configuration.yaml` | `IrisControl.deadReckoningConfiguration` |
| `entity_mappings.yaml` | `IrisControl.entityMappings`: DIS entity type -> model name |
| `display_configuration.yaml` | `iris.DisplayConfiguration`: window size and position, view layout (viewports) |
| `extensions.yaml` | `iris.EntityExtension` objects published at start (a kernel config's `objects` list, filled by Sen's YAML loader) |

* `tileset`: the 3D Tiles `tileset.json` Iris loads, absolute or relative to the configuration folder; `""` loads no
  terrain. It replaces the url of every `Cesium3DTileset` in the scene.
* `traffic`: road traffic, cars and pedestrians on the tileset's roads inside a circle (`enabled`, `latitude`,
  `longitude`, `radius`, `density: low | mid | high` or `carDensity` / `pedestrianDensity`, `maxCars`,
  `maxPedestrians`). Visual only, nothing on Sen. Needs godot_twin's optional `twin_traffic` module
  (`submodules/godot_twin/traffic/build.sh`, then `python tools/link_addons.py`); without it the section is ignored
  with a warning. The road network is built from the local tileset the first time an area is used and cached in
  `user://twin_traffic`. At run time, the debug panel's **Traffic** page (F3) switches it on and off (on with no
  area: around the camera), moves the circle to the camera, sets the radius (500 m to 3 km) and the densities
  (low / mid / high presets or sliders) and draw distances, and shows its status. See `scripts/iris/iris_traffic.gd`.
* `modelsPath`: the folder of external models ([External models](#external-models)), absolute or relative to the
  configuration folder; absent: `models/` in the configuration folder if it exists. A missing folder is a warning.

How `globalConfiguration` maps to Godot (`scripts/iris/iris_global_settings.gd`): `timeDilation` -> `Engine.time_scale`,
`maxFPS` -> `Engine.max_fps`, `vsync` and `outputHDR` -> the window; `screenMode` and `resolution` -> the window
(skipped when the command line sets the window, or headless); every `superResolution` method maps to FSR 2
(`screenPercentage` = 3D scale); scalability levels map to shadow atlas and soft-shadow quality, SSAO, SSIL, anisotropic
filtering, MSAA (`cinematic` anti-aliasing) and the 3D Tiles maximum screen-space error (view distance). `epic` is the
project's own settings. Not applied: `overallQuality`, `reflectionQuality`, `visualEffectQuality`, `foliageQuality`,
`shadingQuality`; `useCommitTimeAsOrigin` and `algorithm` of the dead-reckoning configuration (each RPR spatial
carries its own algorithm).

## Sen interface

### Types

The type sources are part of the project, in `project/types/`, and `project.godot` refers to them with `res://` paths:

| Sources | Generated into | What |
|---|---|---|
| `types/fom/{base,rpr,netn,link16}`, `types/fom/mapping/*.xml` | `sen_types/fom` | HLA FOMs (RPR 2.0, NETN, Link 16) and their Sen mappings: entities, weather |
| `types/stl/ig_interface/*.stl`, `types/stl/codegen_settings.json` | `sen_types/ig` | `ig_interface` (shared with the Unreal IG): RequestManager, HAT/HOT and line-of-sight requests |
| `types/stl/iris/*.stl`, `types/stl/iris/sensors/*.stl` | `sen_types/iris` | `iris`: Iris' control interface (the Unreal IG's `mirror` package from sen_link, renamed): IrisControl, DisplayConfiguration, IrisStatus, EntityExtension; the host's views (FreeView, AttachView, GimbalView) and sensors (ElectroOpticSensor, InfraredSensor); ViewFeedback |

`tools/gen_types.sh` regenerates the three folders. The generated GDScript is in git; the copies of the sources the
generator writes to `sen_types/*/sen_sources/` are build output, which exported games load at startup to publish
Iris' own objects. CI regenerates the types and fails if the GDScript in git is out of date. FOM sources: RPR FOM 2.0
(SISO) and NETN (NATO, [AMSP-04/NETN-FOM](https://github.com/AMSP-04/NETN-FOM)), see the `source.txt` files.
`iris.CinematicCamera` and `iris.Database` (from sen_link) are left out on purpose.

### Objects Iris publishes (on `publishBus`, `iris.control` by default)

`control` (`iris.IrisControl`):

| Member | Behaviour |
|---|---|
| `availableCameras` | Names of the views Iris renders |
| `availableEntities` | `{entity, usingExtension}` for every entity shown; `usingExtension` while an `iris.EntityExtension` for it reaches Iris through one of its queries |
| `currentQueries`, `addNewQuery(query)`, `removeQuery(query)` | The Sen queries Iris takes all its objects from; editable at run time (errors for duplicates, queries without `FROM <bus>`, queries Sen rejects) |
| `createEntityExtension(entity, bus)`, `deleteEntityExtension(entity, bus)` | Publish / remove `<entity>_extension` |
| `globalConfiguration`, `deadReckoningConfiguration` [writable] | Applied at start and on every remote set |
| `entityMappings` | DIS code -> model (`BaseEntityManager.entity_models`); an unmapped code falls back to the same code with its trailing fields set to 0 |
| `publishBus`, `tileset`, `modelsPath` [static] | From the configuration (`tileset` and `modelsPath` are Iris-only, made absolute) |
| `enableStatus` [writable] | `status` is updated only while true |

`display` (`iris.DisplayConfiguration`): `viewports` [writable] place each named view at a pixel rectangle (scaled
with the window; views in no viewport are hidden; with none of the cameras present, the automatic layout of a main
view plus insets); `windowSize`, `windowPosition` [writable].

`status` (`iris.IrisStatus`), every 0.5 s while `enableStatus` is on: memory (physical, virtual, pressure), GPU
(adapter, driver, VRAM used by Godot), CPU (name, cores, main-thread busy share of the frame) and engine timings (fps,
frame, game, render CPU, GPU). Godot does not report dedicated VRAM, CPU model/microcode or physical cores: those are
0 or approximations.

`request_manager` (`ig_interface.RequestManager`): HAT/HOT one-off and persistent requests (geodetic, entity,
entity extended) and line of sight (one-off and persistent segment / vector requests). It moved from `ig.control` to the publish bus; hosts that
look for it on `ig.control` need `publishBus: "ig.control"`.

`<view>_feedback` (`iris.ViewFeedback`): what Iris does with each host view: why it does not render yet (an entity
or sensor not there), its EO camera (focal length range, status: gain, exposure time, f-number, FOV, sun visibility,
level, focus, GPU time), its IR camera (FOV, span, air temperature, NUC) and its gimbal (profile, configuration,
target, error, mode, angles, rates, the point looked at). Written only when values change.

`stream_window`, `stream_free`, `stream_<view>` (`iris.VideoStream`, with the streaming module): live video of the
window (UI included), of the free-fly camera (rendered again, no UI) and of every view. Writable: `enabled`, `url`
(SRT, UDP multicast, RTP, RTSP, RTMP, WHIP, or a file), `codec`, `quality`, `width`, `height`, `fps`,
`targetBitrateKbps` (changed in place; any other change restarts the stream); read: `status` once a second
(connected, encoder, size, fps, bitrate, dropped frames, encode time, error). Every frame carries SEI metadata (JSON:
Unix time in ns, frame number, the camera's latitude, longitude, height, heading, pitch, FOV).

The entity extensions of `extensions.yaml` (on `iris.extensions`) are published and tracked, but not applied to
rendering yet (the offsets).

### Objects Iris consumes (`currentQueries`)

| Query | Objects | Used by |
|---|---|---|
| `SELECT rpr.BaseEntity FROM ig.result` | RPR entities | `BaseEntityManager`: dead reckoning (every RPR algorithm, port of Sen's `DeadReckoner`) and smoothing, visuals, labels, articulated parts |
| `SELECT base.MunitionEventSource FROM ig.result` | `base.MunitionEventSource` | `BaseEntityManager`: an explosion for every `munitionDetonation` event (air, ground or water burst, sized from the result code) |
| `SELECT * FROM ig.env` | `iris.BaseView` (`FreeView`, `AttachView`, `GimbalView`), `iris.BaseSensor` (`ElectroOpticSensor`, `InfraredSensor`) | `IgViewManager`: free, attached and gimbal views; fov, clip, mirror, insets; each view through the sensor its `sensorObject` names |
| `SELECT * FROM iris.extensions` | `iris.EntityExtension` | `availableEntities.usingExtension` |
| `SELECT * FROM iris.control`, `SELECT * FROM dcs.mission` | Kept from the Unreal configuration | Not used yet |

Known limits: munition fire events are not shown; sen_gdscript cannot open the same query text
twice in one process (Iris never does).

## External models

Iris ships no 3D models. Entities whose DIS type maps to a model get it from glTF files next to a YAML descriptor, in
the folder `modelsPath` points at; everything else keeps the built-in visuals (flares for expendables, cubes by class).

```
DIS type "1:2:225:1:9:1:1" --entity_mappings.yaml--> model "f18" --models folder--> f18/model.yaml --file:--> f18.glb
DIS type "1:2:225:1:3:3:0" --entity_mappings.yaml--> model "f16" (any F-16: "1:2:225:1:3:0:0") --> f16/model.yaml --> f16.glb
```

### Layout

```
<modelsPath>/
  f18/                one folder per model: the model name is the folder name
    model.yaml        the descriptor
    f18.glb           any glb/gltf the descriptor names in `file`
    README.md, preview.png, ...   anything else is ignored
  f16/                F-16C (the JSBSim host's aircraft): flaperons driven by both the flap and aileron parts
    model.yaml
    f16.glb
  sedan/              cars (no articulations: wheels are plain nodes)
    model.yaml
    sedan.glb
  a400m.model.yaml    or a descriptor file: the model name is the file name
```

The models folder in use (`Desktop/iris_models`) holds the F/A-18C and F-16C (Vigilante packs) and ten cars
(`compact`, `coupe`, `hatchback`, `minivan`, `offroad`, `pickup`, `sedan`, `sport`, `suv`, `wagon`: "Generic
passenger car pack" by Comrade1280, CC BY 4.0), each folder with a README on its size, bones or moving nodes.

`name:` in a descriptor overrides the name. Paths in a descriptor are relative to its folder. The glTF loads at run
time (`GLTFDocument`, no import step) on a worker thread the first time an entity needs it (`preload: true`: at
start), is cached, and replaces the entity's fallback visual when ready. Descriptor errors, a missing file or a glTF
that does not load leave the entity on its fallback, with an error in the log; missing node, bone or animation names
are warnings.

### Descriptor

```yaml
irisModel: 1                 # descriptor format version
description: "F/A-18C Hornet"
file: f18.glb                # required
preload: false
transform:                   # glTF scene -> entity body frame (-Z forward, +X right, +Y up)
  units: 1.0                 # metres per glTF unit
  scale: 1.0
  forward: +X                # the model's nose and up, in glTF axes (glTF convention: +Z, +Y)
  up: +Y
  origin: [0, 0, 0]          # the entity reference point, model axes, metres
  rotation: [0, 0, 0]        # extra yaw, pitch, roll, degrees
articulations:               # RPR ArticulatedParametersArray -> parts of the model
  - { part: Rudder, metric: Azimuth, bones: [lf_rudder_jnt, rt_rudder_jnt], frame: local, axis: [0, 1, 0], min: -0.7854, max: 0.7854 }
  - { part: LeftAileron, metric: Elevation, bone: lf_aileron_outer_jnt, frame: model, axis: [0, 0, 1], scale: -1.0 }
  - { part: LandingGear, metric: Position, animation: FWheel, scale: -1.0, offset: 1.0, default: 1.0, smoothing: 1.0 }
  - { part: OtherExtendableParts, metric: Position, motion: rotate, bone: lantern_jnt, frame: model, axis: [0, 0, 1], scale: 1.0472 }
```

Each articulation binds one (part, metric) pair of the Sen data to one motion:

| Field | Default | Meaning |
|---|---|---|
| `part`, `metric` | required | `ArticulatedPartsTypeEnum32` / `ArticulatedTypeMetricEnum32` name (case and `_` ignored) or number. A rate metric (`AzimuthRate`...) is integrated into the entry of its value metric |
| `node` / `nodes` / `bone` / `bones` | | Skeleton bones or nodes to move, looked up by name anywhere in the glTF (`a/b`: node path) |
| `animation` | | A glTF animation scrubbed at `value x length` (value clamped to 0..1): gear, doors |
| `motion` | from the fields | `rotate` (angles), `translate` (lengths), `scale`, `animation` |
| `axis`, `frame` | by metric, `parent` | Axis of the motion in the target's `parent` frame, its own (`local`) axes, or the glTF scene's (`model`) axes. Defaults: Azimuth about up, Elevation about right, Rotation about forward; X/Y/Z along forward/right/down |
| `scale`, `offset`, `min`, `max` | 1, 0, none | `value = clamp(sen_value * scale + offset, min, max)` (radians for angles) |
| `default` | 0 | Sen value while the entity publishes nothing for the pair |
| `smoothing` | 0 | Seconds to reach a new value |

The `ArticulationDriver` (child `Articulations` of the model, `SenEntity.articulations`) listens to the entity's
`articulatedParametersArray` and rebuilds the pose only when a value changes. Not implemented yet: attached parts
(stores), damage states (beyond their effects), lights, thermal signature from the model (the infrared heat shape stays the
fallback's), levels of detail, skins, `--check-model`. Code: `project/scripts/models/`; test: `tests/test_models.gd`.

Authoring: export glTF 2.0 binary in metres; put each moving part's pivot on its hinge; for multi-part motions
(gear) author an animation from time 0 to the end and bind it with `animation`; keep LOD 0 under ~100k triangles and
textures at 2K or below (runtime textures are not GPU-compressed).

## Features

- IG over Sen: host views and sensors (`iris.FreeView`, `AttachView`, `GimbalView`, `ElectroOpticSensor`,
  `InfraredSensor` on `ig.env`) and the `RequestManager` (`ig_interface`) answering HAT/HOT.
- Iris' own objects (`iris` package): control, display, status, view feedback, entity extensions.
- Entities: every RPR `BaseEntity`, dead-reckoned and smoothed, with labels; external glTF models with articulated
  parts; expendables drawn as flares.
- Effects: afterburner flames, contrails, missile motor trails, damage smoke and fire, vehicle dust, and explosions
  from `munitionDetonation` events (air, ground, water). Settings in `BaseEntityManager` (Effects group) and the
  debug panel's Effects page (F3), which also spawns test explosions and runs a demo (two jets, missiles, a burning
  wreck, a tank) on a local bus. Effect points per model: `effects` in the descriptor (`models_extensions.md` 9.2).
- World: 3D Tiles terrain, sky and lighting for any date and time, volumetric clouds, rain/hail/snow, FFT ocean and
  shore waves, airport lights.
- Sensors: a fake infrared (white/black hot; F6, or the fallback of an `iris.InfraredSensor` without the IR module).
- EO camera simulation (optional module `project/addons/iris_eo`, see its README): sensor, zoom lens, haze and
  turbulence, sun glare (veil, bloom, diffraction spikes, ghosts, blooming, CCD smear, occlusion by buildings),
  noise and fixed pattern, AGC, video artifacts; data-driven camera profiles (`addons/iris_eo/profiles`, and the
  configuration folder's `eo_profiles/`). F7 on the free camera, `iris.ElectroOpticSensor` objects for host views,
  the debug panel's EO page (every setting and stage). About 1 ms per frame at 1080p
  on an RTX 2080 Ti. Without the folder Iris runs as before, with no EO camera.
- Video streaming (optional submodule `godot_streaming`, see its README): the window, the free-fly camera and the
  views as H.264 / HEVC / AV1 / MJPEG over SRT, UDP multicast, RTP, RTSP, RTMP or WebRTC (WHIP), or recorded to a
  file. Encoded on the GPU's hardware encoder when there is one, on its own threads (the frame never waits for it).
  Set up in `sen_configuration.yaml` (`streaming`), by the host (`iris.VideoStream`) or on the debug panel's
  Streaming page. Watch with e.g. `ffplay -fflags nobuffer "srt://<iris host>:9000"`. Without the module Iris runs as
  before.
- Operator UI: loading screen, debug panel, quit dialog, labels, HAT/HOT and line-of-sight drawing, shown only in
  debug mode (`debugMode`, F3); free camera.

## Tests

Godot tests are in `project/tests`. Headless ones run in CI through `tools/ci/run_tests.sh <names>` (a copy of the
configuration with no tileset and no models folder): `test_dead_reckoner`, `test_quit_dialog`, `test_debug_panel`, `test_hat_hot`, `test_line_of_sight` (terrain queries
on synthetic terrain),
`test_iris_interface` (Iris' Sen objects, acting as a host), `test_models` (descriptor, placement, every motion and
Sen end to end, with a model the test writes itself; it also checks the `f18` when the configured models folder has
one), `test_effects` (effect points, detonation classification, every attribute and event path; run with a window
and the tileset, `-- <screenshots dir> <utc>`, it also runs the demo and saves screenshots), `test_streaming` (the
streaming glue and its Sen objects; with a window it records the window and the free-fly camera and reads them back;
skipped without the module unless `IRIS_REQUIRE_STREAMING=1`, as in CI), `test_traffic` (road traffic on godot_twin's test town; skipped without the module unless
`IRIS_REQUIRE_TRAFFIC=1`, as in CI) and `test_eo` (the EO camera module and its Iris glue; with a window it also
checks the images, sun glare and GPU time, `-- shots=<dir> iris` adds Iris' own scene). `tests/probe_eo.gd` takes EO
screenshots of its test scene. `tests/probe_traffic.gd` takes screenshots of the configured traffic. The others need a window and the local tileset, some a replay (`test_flares`: run `tests\replay_a400.bat` first), e.g.
`test_ig_interface`, `test_infrared`, `test_camera_terrain`, `test_ocean`, `test_airport_lights`.
Probes: `tests/probe_entities.gd` (entities on the bus, positions, distances) and `tests/probe_buses.gd`.

```bash
GODOT=/path/to/godot tools/ci/run_tests.sh test_iris_interface test_models
godot --headless --path project -s res://tests/probe_entities.gd -- 30 5   # with a replay running
```

## Builds and releases

`.github/workflows/build.yml` builds **Windows x64** and **Linux x86_64** on every push and pull request (artifacts
kept 14 days) and publishes a **GitHub Release** for every pushed tag. Pushes that change only `docs/**` or `*.md` do
not build. Versions: Godot 4.7.2, Sen 0.7.2 ([airbus/sen](https://github.com/airbus/sen) releases, checked against
`SHA256SUMS`), runners `windows-2022` and `ubuntu-22.04`. Toolchains match the Sen release, because Sen passes STL
objects between libraries: MSVC toolset 14.44 on Windows, GCC 12 on Ubuntu 22.04 (glibc 2.35+).

| Part | Comes from | Built by |
|---|---|---|
| Godot project | `project/` | Godot export (`project/export_presets.cfg`): `Iris.exe` / `Iris.x86_64`, `Iris.pck` |
| `cesium_godot` GDExtension | `submodules/godot_twin` | `tools/ci/build_cesium.sh` (SCons + cesium-native + vcpkg) |
| `godot_sen` GDExtension | `submodules/sen_gdscript` | `build.bat` (MSVC) / `build.sh` (GCC 12) |
| `twin_traffic` GDExtension and SUMO (road traffic, optional) | `submodules/godot_twin/traffic` | `traffic/build.sh`: SUMO release (Windows) or source build (Linux) |
| Sen runtime (`core`, `kernel`, `util`, `spdlog`, `ether`) | airbus/sen release | `tools/ci/fetch_sen.sh` |
| Sen type sources | `project/sen_types/*/sen_sources/` | `tools/gen_types.sh`, inside `Iris.pck` |
| Configuration, licences | `project/config/`, Sen, sen-gdscript, godot-cpp, godot_twin | `tools/ci/package.sh`: `config/`, `licenses/` |

Pipeline, per OS: checkout with submodules; Sen release (cached); `cesium_godot`, `twin_traffic` (then
`traffic/tests/run_cli_test.sh`) and `godot_sen` (cached by submodule commit); Godot and export templates; import (`link_addons.py --copy`, two `--import` runs); Sen types (`gen_types.sh`,
then `git diff --exit-code` on Linux); headless tests; export; **smoke test** (`tools/ci/smoke_test.sh`: the export
runs 300 frames headless and must load its extensions and types, start the Sen kernel and publish
`request_manager`, `control`, `display` and `status`); package (zip / tar.gz); release on tags. The archive is a
self-contained folder; Windows needs the MSVC 2015-2022 x64 runtime, Linux a Vulkan driver.

Cold builds take about 35-70 min (Windows) and 45-60 min (Linux), mostly cesium-native and vcpkg; with caches and an
unchanged godot_twin commit, 10-20 min. A push cancels the same branch's running build; tag builds are never
cancelled. Caches: `gh cache list -R Sanmopre/Iris`.

| Script | What |
|---|---|
| `tools/link_addons.py [--copy]` | Links (CI: copies) the addons into `project/addons` |
| `tools/gen_types.sh` | Sen GDScript types and source copies from `project/types` |
| `tools/ci/fetch_sen.sh`, `build_cesium.sh`, `install_godot.sh` | Sen release, `cesium_godot`, Godot |
| `tools/ci/run_tests.sh <tests>` | Headless tests |
| `tools/ci/smoke_test.sh <dir>`, `package.sh <dir> <os>` | Smoke test of an export, release archive |

Lessons from CI: GCC 12 needs `-Wno-use-after-free` for cesium-native; the Linux `cesium_godot` must link its static
libraries as a group (godot_twin `6ee9965`) and hide their symbols (`--exclude-libs,ALL`, godot_twin `b3ce562`),
otherwise the Sen kernel fails with `std::bad_cast`; sen-gdscript keeps default visibility (`8d2bfbd`); exported games
need the Sen type sources in the export (`include_filter` in the presets). The Linux build has only run headless so
far.

## Performance

Goal: a steady 60 fps at 1080p on an RTX 2080 Ti class GPU without lowering the visual quality. Measured with
`project/tests/bench.gd` (windowed, vsync off, fixed camera scenarios over Huelva: `start`, `town`, `coast`, `fly`,
`spin`; A/B options such as `noshadow`, `noclouds`, `noocean`, `sse=<n>`; `shots=<dir>` for screenshots):

```
godot --path project -s res://tests/bench.gd --resolution 1920x1080 -- [scenarios] [options]
```

Now about 11-12 ms (85 fps) at the start and town views, 6.6 ms at the coast, and 11-12 ms with p99 15-18 ms while
flying and turning (from 19-25 ms at the first measurement). `tests/profile_triangles.gd` and
`tests/profile_water.gd` profile tile triangles and water.

## Roadmap

`docs/Iris_IG_Architecture_and_Roadmap.pdf` (built by `docs/src/make_roadmap_pdf.py`) has the architecture and the
phases. Next steps, in order:

1. **Release 0.1.0**: logs to file, warnings for ignored configuration values, a configuration check, licences and
   attributions, a run on a clean Windows PC and a Linux desktop.
2. **IG control over Sen**: IG modes and status (to agree with the hosts), commit-time dead reckoning, time of day
   from `ig_interface.CelestialSphere`, MSL heights in requests.
3. **Scale**: an entity-count benchmark, dead reckoning in C++, compressed textures on the GPU, a performance budget
   checked per release.
4. **What the trainee sees**: external models for the common entity types, entity state (damage, lights,
   afterburner, attached parts), ground clamping, weather from NETN-METOC, visibility and several cloud layers, night
   lighting.
5. Later: terrain queries independent of the views, model hot parts in IR, KLV video metadata, weapon fire effects,
   multi-channel (sync, warping, blending), hardening and delivery.

Done recently: debug mode (all operator UI off by default), the physical thermal IR camera, host views with gimbals
and sensors, persistent HAT/HOT requests, line of sight, HAT/HOT and line of sight drawn in debug mode.

Open decisions: IG control/status in the shared `ig_interface` or an Iris-only package; Windows first or Linux too
for the first release. Models need a licence that allows the intended use; Iris never
bundles them.
