# Build from source

Iris is a Godot 4.7.2 project (`project/`) with native addons in git submodules. The addons' binaries are not in
git: build them once per checkout (or take them from a release).

## Clone

```bash
git clone --recurse-submodules https://github.com/Sanmopre/Iris.git
cd Iris
```

| Submodule | Path | Addon |
|---|---|---|
| [godot_twin](https://github.com/Sanmopre/godot_twin) | `submodules/godot_twin` | `cesium_godot` (required), `twin_traffic` (optional) |
| [sen-gdscript](https://github.com/Sanmopre/sen-gdscript) | `submodules/sen_gdscript` | `godot_sen` (required) |
| [godot_streaming](https://github.com/Sanmopre/godot_streaming) | `submodules/godot_streaming` | `godot_streaming` (optional) |

## Build the addons

Each submodule's README has the details. In short:

=== "Windows"

    ```bat
    :: cesium_godot (SCons + cesium-native + vcpkg; long the first time)
    cd submodules\godot_twin && build.bat && cd ..\..
    :: godot_sen (MSVC 14.44, the toolset of the Sen release), or unzip a sen-gdscript release's bin/ into
    :: submodules\sen_gdscript\project\addons\godot_sen\bin\
    call submodules\sen_gdscript\build.bat
    :: optional: video streaming (fetches FFmpeg 8.1 LGPL first)
    bash submodules/godot_streaming/tools/fetch_ffmpeg.sh
    call submodules\godot_streaming\build.bat
    :: optional: road traffic (SUMO)
    bash submodules/godot_twin/traffic/build.sh
    ```

=== "Linux"

    ```bash
    tools/ci/build_cesium.sh                     # cesium_godot
    submodules/sen_gdscript/build.sh             # godot_sen (GCC 12, as the Sen release)
    submodules/godot_streaming/build.sh          # optional: video streaming (fetches FFmpeg itself)
    submodules/godot_twin/traffic/build.sh       # optional: road traffic (builds SUMO from source)
    ```

The binaries must match the submodule commits: rebuild after updating a submodule.

## Link the addons and generate the Sen types

```bash
python tools/link_addons.py               # links the addons into project/addons/ (junctions on Windows)
GODOT=/path/to/godot tools/gen_types.sh   # Sen types from project/types (needs the godot_sen binaries)
```

`link_addons.py` links `cesium_godot` and `godot_sen` always, and the optional `twin_traffic` and
`godot_streaming` only when they are built (an extension whose library is missing would make Godot report errors at
every start). Run it again after building an optional addon. With `--copy` it copies instead of linking (CI).

`gen_types.sh` turns the Sen type sources in `project/types/` into GDScript in `project/sen_types/`. The generated
GDScript is in git; run it after changing an STL or FOM file. CI fails when the GDScript in git is out of date.

## Open the project

Open `project/project.godot` with **Godot 4.7.2** (the editor of the same version as the export templates). Run the
main scene (`main.tscn`) with ++f5++.

On Windows, the editor finds the Sen runtime libraries (`ether`, loaded by `boot.yaml`) through `PATH`: add
`project/addons/godot_sen/bin` to `PATH` before starting the editor, as `tools/ci/run_tests.sh` does.

## Export

Use the presets in `project/export_presets.cfg` (`Windows Desktop`, `Linux`), or let CI do it: every tag builds
and publishes a release ([CI and releases](../development/ci.md)). `tools/ci/package.sh` turns an export into the
release archive (configuration folder and licences added).
