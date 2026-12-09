# Builds and releases of Iris (GitHub Actions)

`.github/workflows/build.yml` builds Iris for **Windows x64** and **Linux x86_64** on every push and pull request
(workflow artifacts, kept 14 days) and publishes a **GitHub Release** for every pushed tag (any name, e.g. `0.0.2`).
Pushes that change only `docs/**` or `*.md` do not build. Versions: Godot 4.7.2, Sen 0.7.2
(from [airbus/sen](https://github.com/airbus/sen)), runners `windows-2022` and `ubuntu-22.04`.

## Current state (2026-12-09)

* **Releases**: [`0.0.1`](https://github.com/Sanmopre/Iris/releases/tag/0.0.1),
  [`0.0.2`](https://github.com/Sanmopre/Iris/releases/tag/0.0.2),
  [`0.0.3`](https://github.com/Sanmopre/Iris/releases/tag/0.0.3),
  [`0.0.4`](https://github.com/Sanmopre/Iris/releases/tag/0.0.4) and
  [`0.0.5`](https://github.com/Sanmopre/Iris/releases/tag/0.0.5), each with `Iris-<tag>-windows-x64.zip` and
  `Iris-<tag>-linux-x64.tar.gz`. `0.0.3` is the first release whose exported game publishes the RequestManager on
  `ig.control` (answers HAT/HOT); in `0.0.1` and `0.0.2` the type sources were not in git, so it did not.
  `0.0.4` is the first whose exported game shows entities from other processes (e.g. `replay_a400.bat`): before it,
  the bundled FOM types were named after their bundle folders (`fom_1.Aircraft`, not `rpr.Aircraft`), so remote
  objects arrived untyped and were skipped. It also lets the debug panel (Entities page) change the Sen query at run
  time. `0.0.5` is the first with the `iris` Sen interface (`control`, `display`, `status` and the RequestManager on
  `iris.control`) and the `config/` folder next to the executable (see [sen_interfaces.md](sen_interfaces.md)).
* **Layout**: the submodules are `submodules/godot_twin` ([Sanmopre/godot_twin](https://github.com/Sanmopre/godot_twin),
  formerly Godot-Digital-Twin) and `submodules/sen_gdscript` ([Sanmopre/sen-gdscript](https://github.com/Sanmopre/sen-gdscript)).
  `python tools/link_addons.py` links their addons (and re-creates links that point to an old place).
* **Sen type sources in the project**: `project/types/` (FOM XML, ig_interface and iris STL), referred to with `res://`
  paths. `tools/gen_types.sh` generates `project/sen_types/{fom,ig,iris}`; CI runs it and checks the result against git.
* **Verified locally** on the current `main`: a Windows export publishes `request_manager`, `control`, `display` and `status` on `iris.control`; the smoke
  test and the CI tests pass.

## What a build contains

| Part | Comes from | Built by | Windows | Linux |
|---|---|---|---|---|
| Godot project (`project/`) | this repo | Godot export (`project/export_presets.cfg`) | `Iris.exe`, `Iris.console.exe`, `Iris.pck` | `Iris.x86_64`, `Iris.pck` |
| `cesium_godot` GDExtension | `submodules/godot_twin` | `tools/ci/build_cesium.sh` (SCons + cesium-native + vcpkg) | `GodotDigitalTwin.windows.template_release.x86_64.dll` | `libGodotDigitalTwin.linux.template_release.x86_64.so` |
| `godot_sen` GDExtension | `submodules/sen_gdscript` | `build.bat` (MSVC 14.44) / `build.sh` (GCC 12) | `godot_sen.dll` | `libgodot_sen.so` |
| Sen runtime (`core`, `kernel`, `util`, `spdlog`, `ether`) | airbus/sen release, checked against `SHA256SUMS` | `tools/ci/fetch_sen.sh` | `*.dll` | `*.so` (RUNPATH `$ORIGIN`) |
| Sen type sources | `project/sen_types/*/sen_sources/` (generated from `project/types/`) | `tools/gen_types.sh` | inside `Iris.pck` | inside `Iris.pck` |
| Licences | Sen, sen-gdscript, godot-cpp, godot_twin | `tools/ci/package.sh` | `licenses/` | `licenses/` |

Godot copies each GDExtension's library and its `[dependencies]` next to the executable, so the archive is a
self-contained folder. The tileset is not shipped: `Iris -- --tileset=<path>`, `IRIS_TILESET` or `iris.cfg` next to the
executable (the `IrisConfig` autoload, `project/scripts/iris_config.gd`).

Toolchains match the Sen release, because Sen passes STL objects between libraries: MSVC toolset **14.44** on Windows
(`vcvarsall.bat x64 -vcvars_ver=14.44`), **GCC 12** on Ubuntu 22.04 (Sen needs glibc 2.35+).

## Pipeline (one job per OS, then the release)

1. Checkout with submodules; on Linux, GCC 12 and the build packages.
2. Sen release (cached by version).
3. `cesium_godot`: restored from the cache by godot_twin commit; otherwise built, with cesium-native and vcpkg
   restored from their own cache (`~/.ezvcpkg` on both runners).
4. `godot_sen`: restored by sen-gdscript commit and Sen version; otherwise built.
5. Godot 4.7.2 and export templates (cached).
6. **Import**: `link_addons.py --copy`, then two `--import` runs (the first registers the extensions' classes).
7. **Sen types**: `tools/gen_types.sh`; on Linux, `git diff --exit-code -- project/sen_types` fails the build if the
   generated GDScript in git does not match `project/types`.
8. **Tests**: `tools/ci/run_tests.sh test_dead_reckoner test_quit_dialog test_debug_panel test_iris_interface` (headless, no tileset; a
   failure or a `SCRIPT ERROR` fails the build).
9. **Export** (`--export-release`). The presets export `sen_types/*/sen_sources/*` and `config/*.yaml` (non-resource
   files) and exclude
   `tests/*` and `types/*`.
10. **Smoke test** (`tools/ci/smoke_test.sh`): runs the export headless for 300 frames. Fails if an extension does not
    load, the Sen kernel does not start, the Sen types do not load, `request_manager`, `control`, `display` or `status` is not published on
    `iris.control`,
    or a script error is printed.
11. **Package** (`tools/ci/package.sh`): zip (Windows) or tar.gz (Linux, keeps the executable bit), with
    `config/` (the YAML configuration, read before the copy in the .pck), `iris.cfg.example` and `licenses/`; uploaded as an artifact.
12. **Release** (tags only): downloads both artifacts and creates the GitHub Release.

Actions are on their Node 24 versions (checkout v7, setup-python v7, cache v6, upload-artifact v7, download-artifact v8).

## Scripts

| Script | What |
|---|---|
| `tools/link_addons.py [--copy]` | Links (or, in CI, copies) the addons into `project/addons`; also links godot_twin's test project |
| `tools/gen_types.sh` | Sen GDScript types and source copies from `project/types` (`GODOT` = the Godot executable) |
| `tools/ci/fetch_sen.sh` | Downloads and checks the Sen release |
| `tools/ci/build_cesium.sh` | Builds `cesium_godot` (template_release) |
| `tools/ci/install_godot.sh` | Godot editor and export templates, sets `$GODOT` |
| `tools/ci/run_tests.sh <tests>` | Headless tests from `project/tests` |
| `tools/ci/smoke_test.sh <dir>` | Starts the export and checks the log |
| `tools/ci/package.sh <dir> <os>` | Archive for the release |

## Build times and caches

Cold (no cache): about 35–70 min on Windows and 45–60 min on Linux, mostly cesium-native and vcpkg. With the caches
and an unchanged godot_twin commit: about 10–20 min. A new godot_twin commit rebuilds `cesium_godot` on top of the
cached cesium-native (about 17–21 min). Caches: `gh cache list -R Sanmopre/Iris`; delete a bad one with
`gh cache delete <key>`.

A push to a branch cancels that branch's running build (`concurrency`); tag builds are never cancelled. Do not push
while a cold build is running unless you mean to restart it.

## What the CI runs taught (fixed)

1. cesium-native with GCC 12 fails on a false `-Werror=use-after-free` (`ReferenceCounted.h`):
   `tools/ci/build_cesium.sh` adds `-Wno-use-after-free` on Linux.
2. `libGodotDigitalTwin.linux.*.so` linked but did not load (`undefined symbol ... StringHelpers::splitOnCharacter`):
   static library order. Fixed in godot_twin `9e2a3d2`. The smoke test catches this kind of failure.
3. cesium-native's vcpkg (ezvcpkg) lives in `~/.ezvcpkg` on both runners (CesiumBuildUtils first looks at
   `<drive>:\.ezvcpkg`, which does not exist there). The trim step fails if the folder is missing, so a wrong path
   cannot save a cache without vcpkg.
4. `std::bad_cast` when the Sen kernel starts on Linux, only with cesium_godot loaded too: `libGodotDigitalTwin.so`
   exported the symbols of everything it links statically (libstdc++, spdlog, fmt, ...), and the Sen libraries bound
   to some of them. Fixed in godot_twin `f60fbc4` (`-Wl,--exclude-libs,ALL`); sen-gdscript keeps default visibility
   (`9879c1f`). To debug a crash like this again, run the export under `gdb -batch` with `catch throw` and `bt`.
5. The exported game could not publish its own Sen objects because the type sources were not in the export (not in
   git, and non-resource files are not exported by default). Now: sources in `project/types`, copies generated in CI,
   `include_filter` in the presets, and the smoke test checks the RequestManager.

## Local notes

* Sen's Linux libraries (`libcore.so.0.7.2`, `libkernel.so.0.7.2`, `libutil.so.0.7.2`, `libspdlog.so.1.17`,
  `libether.so`) carry `RUNPATH $ORIGIN/../lib:$ORIGIN/`, so Sen finds `ether` next to `libkernel`; sen-gdscript copies
  them into `bin/` under their SONAMEs and links `libgodot_sen.so` with `RUNPATH $ORIGIN`.
* godot_twin keeps LF in the working tree (`.gitattributes`), so Godot re-imports do not show as changes.
* The Linux build has only run headless in CI so far; it still needs a try on a Linux desktop with Vulkan.

## Possible next steps

A debug export (console, `--export-debug`); logs to file; more tests in CI (the windowed ones need a GPU: a
self-hosted runner, or Mesa lavapipe under Xvfb); CI in the two submodule repos (addon zips per commit); a Linux
AppImage or `.desktop` file. See `planning.md`.
