# Iris

An image generator (IG) on Godot 4.7.2, driven over [Sen](https://github.com/airbus/sen). The Godot project is in
`project/`, with two addons from submodules:

| Addon | Submodule | What it gives |
|---|---|---|
| `cesium_godot` | [godot_twin](https://github.com/Sanmopre/godot_twin) (`submodules/godot_twin`) | Georeferenced 3D Tiles, atmosphere, clouds, ocean, multi-view cameras |
| `godot_sen` | [sen-gdscript](https://github.com/Sanmopre/sen-gdscript) (`submodules/sen_gdscript`) | Sen bus bridge: the `Sen` autoload, publishing from GDScript, the type generator |

## Setup

```bash
git clone --recurse-submodules https://github.com/Sanmopre/Iris.git
cd Iris
python tools/link_addons.py          # links both addons into project/addons/ (and godot_twin's test project)
GODOT=/path/to/godot tools/gen_types.sh   # Sen types from project/types (needs the godot_sen binaries)
```

The addons' binaries are not in git. Build them in each submodule (see their READMEs), or for
`godot_sen` unzip the release's `bin/` into `submodules/sen_gdscript/project/addons/godot_sen/bin/`. The
binaries must match the submodule commits.

Then open `project/project.godot` with Godot 4.7.2.

## Sen types

The type sources are part of the project, in `project/types/`, and `project.godot` refers to them with `res://` paths:

| Sources | Generated into | What |
|---|---|---|
| `types/fom/{base,rpr,netn,link16}`, `types/fom/mapping/*.xml` | `sen_types/fom` | HLA FOMs (RPR 2.0, NETN, Link 16) and their Sen mappings: entities, weather |
| `types/stl/ig_interface/*.stl`, `types/stl/codegen_settings.json` | `sen_types/ig` | `ig_interface` (the same package as the Unreal IG): views, RequestManager, terrain and line-of-sight requests |
| `types/stl/iris/*.stl` | `sen_types/iris` | `iris`: Iris' control interface (the Unreal IG's `mirror` package, renamed): IrisControl, DisplayConfiguration, IrisStatus, EntityExtension |

`tools/gen_types.sh` regenerates the three folders. The generated GDScript is in git; the copies of the sources that the
generator puts in `sen_types/*/sen_sources/` are not (build output). Exported games load those copies at startup to
publish Iris' own objects (RequestManager, IrisControl...). CI regenerates the types and fails if the GDScript in git is out of
date. FOM sources: RPR FOM 2.0 (SISO) and NETN (NATO, [AMSP-04/NETN-FOM](https://github.com/AMSP-04/NETN-FOM)), see
the `source.txt` files.

## Builds

GitHub Actions (`.github/workflows/build.yml`) builds Windows x64 and Linux x86_64 exports on every push and publishes
a Release for every tag. Each build runs the headless tests and a smoke test of the exported game (extensions load,
Sen kernel starts, the RequestManager and Iris' control, display and status objects are published). Sen comes from the
[airbus/sen](https://github.com/airbus/sen) releases. See `build.md`.

Iris reads its configuration (Sen kernel, publish bus and queries, display layout, quality, dead reckoning, entity
mappings) from the YAML files in `project/config/`, the same layout as the Unreal IG's `Config/`; a build reads
`config/` next to the executable. See `sen_interfaces.md`.

The tileset is not shipped: set the one Iris loads with `tileset` in `config/sen_configuration.yaml` (absolute, or
relative to `config/`). Neither are 3D models: point `modelsPath` there at a folder of glTF models with their YAML
descriptors (`models_extensions.md`); entities without one keep the built-in visuals. Release archives include the
project's `config/` as the default configuration.

## What is in it

- IG over Sen (`ig_interface`): host views (`View`, `SensorView` on `ig.env`) and a `RequestManager` on
  `iris.control` answering HAT/HOT (line of sight not yet).
- Iris' own objects (`iris` package) on `iris.control`: `control` (cameras, entities, Sen queries editable at run
  time, global and dead-reckoning configuration, entity mappings), `display` (view layout, window) and `status`
  (memory, CPU, GPU, frame times). Objects, behaviour and what is missing: `sen_interfaces.md`. Entities are RPR `BaseEntity` objects on `ig.result`,
  dead-reckoned and smoothed; expendables are drawn as flares.
- World: 3D Tiles terrain, sky and lighting for any date and time, volumetric clouds, rain/hail/snow, FFT ocean,
  airport lights.
- Sensors: NVG image effect and a fake infrared (`SensorView` with `sensorType: ir`, or F6 for the free camera).
- Operator keys: F3 debug panel (every scene setting), Esc quit dialog (Enter quits, Esc resumes), F2 free camera
  (right mouse + WASD/QE, wheel zoom; slower near the ground, never below the terrain).
- Tests in `project/tests` (e.g. `test_ig_interface.gd`, `test_infrared.gd`, `test_camera_terrain.gd`); performance
  in `performance.md`.

Documents: `docs/Iris_IG_Architecture_and_Roadmap.pdf` (architecture and roadmap, built by
`docs/src/make_roadmap_pdf.py`), `planning.md` (next steps), `build.md` (CI and releases), `performance.md`.
