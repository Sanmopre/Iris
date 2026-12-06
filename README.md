# Iris

Godot 4.7.2 project (`project/`) with two addons, both from submodules:

| Addon | Submodule | What it gives |
|---|---|---|
| `cesium_godot` | [godot_twin](https://github.com/Sanmopre/godot_twin) (`submodules/godot_twin`) | Georeferenced 3D Tiles, atmosphere, clouds, multi-view cameras |
| `godot_sen` | [sen-gdscript](https://github.com/Sanmopre/sen-gdscript) (`submodules/sen_gdscript`) | Sen bus bridge: the `Sen` autoload and the Sen editor tab |

## Setup

```bash
git clone --recurse-submodules https://github.com/Sanmopre/Iris.git
cd Iris
python tools/link_addons.py   # links both addons into project/addons/
```

The addons' binaries are not in git. Build them in each submodule (see their READMEs), or for
`godot_sen` unzip the release's `bin/` into `submodules/sen_gdscript/project/addons/godot_sen/bin/`. The
binaries must match the submodule commits.

Then open `project/project.godot` with Godot 4.7.2.

## Builds

GitHub Actions (`.github/workflows/build.yml`) builds Windows x64 and Linux x86_64 exports on every push and publishes
a Release for every tag. Sen comes from the [airbus/sen](https://github.com/airbus/sen) releases. See `build.md`.

Run a build against your tileset with `Iris -- --tileset=/path/to/tileset.json`, the `IRIS_TILESET` environment
variable, or an `iris.cfg` next to the executable (`iris.cfg.example` in the archive).

## What is in it

- IG over Sen (`ig_interface`): host views (`View`, `SensorView` on `ig.env`) and a `RequestManager` on
  `ig.control` answering HAT/HOT. Entities are RPR `BaseEntity` objects on `ig.result`.
- Sensors: NVG image effect and a fake infrared (`SensorView` with `sensorType: ir`, or F6 for the free camera).
- Tests in `project/tests` (e.g. `test_ig_interface.gd`, `test_infrared.gd`, `test_formation.gd`); performance in
  `performance.md`.

Architecture and roadmap: `docs/Iris_IG_Architecture_and_Roadmap.pdf` (built by `docs/src/make_roadmap_pdf.py`).
