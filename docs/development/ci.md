# CI and releases

`.github/workflows/build.yml` builds **Windows x64** and **Linux x86_64** on every push and pull request (artifacts
kept 14 days) and publishes a **GitHub Release** for every pushed tag. Pushes that change only the documentation
(`docs/**`, `*.md`, `mkdocs.yml`) do not build; they publish this site instead (`.github/workflows/docs.yml`).

Versions: Godot 4.7.2, Sen 0.7.2 ([airbus/sen](https://github.com/airbus/sen) releases, checked against
`SHA256SUMS`), runners `windows-2022` and `ubuntu-22.04`. The toolchains match the Sen release, because Sen passes
STL objects between libraries: MSVC toolset 14.44 on Windows, GCC 12 on Ubuntu 22.04 (glibc 2.35+).

| Part | Comes from | Built by |
|---|---|---|
| Godot project | `project/` | Godot export (`project/export_presets.cfg`): `Iris.exe` / `Iris.x86_64`, `Iris.pck` |
| `cesium_godot` | `submodules/godot_twin` | `tools/ci/build_cesium.sh` (SCons + cesium-native + vcpkg) |
| `godot_sen` | `submodules/sen_gdscript` | `build.bat` (MSVC) / `build.sh` (GCC 12) |
| `godot_streaming` and FFmpeg (optional) | `submodules/godot_streaming` | `build.bat` / `build.sh`, with FFmpeg 8.1 LGPL shared (BtbN builds); then its C++ unit tests |
| `talos_style` | `submodules/talos-style` | nothing to build |
| Sen runtime | airbus/sen release | `tools/ci/fetch_sen.sh` |
| Sen type sources | `project/sen_types/*/sen_sources/` | `tools/gen_types.sh`, inside `Iris.pck` |
| Configuration, licences | `project/config/`, every component | `tools/ci/package.sh`: `config/`, `licenses/` |

## The style

The look of the interface and of this site is [talos-style](https://github.com/Sanmopre/talos-style), in
`submodules/talos-style`. `.github/workflows/style.yml` looks for a newer release every hour (one with the same first number, in which no name was removed): it checks that the parts
Iris uses are still there, makes the PDFs of `docs/` again (`tools/gen_pdfs.sh`) and pushes both to the branch
`style-update`, where the whole build runs. An hour later it merges the branch into `main` if that build passed, and
fails if it did not, so a broken style never reaches `main` (`tools/ci/update_style.sh`). Nothing in Iris holds a
copy of it. By hand: `python submodules/talos-style/tools/update.py` (`--major` for a release that removes names), `tools/gen_pdfs.sh`, and commit.
The [browsable interface reference](../sen/reference/browse/index.html) takes it through `docs/sen/reference/browse.css`,
which lies over the CSS of Sen's generator.

## Pipeline, per OS

1. Checkout with submodules (recursive).
2. The Sen release (cached).
3. `cesium_godot`, `godot_sen` and `godot_streaming` (then its unit tests): each cached by its submodule commit.
4. Godot and its export templates (cached).
5. Import: `link_addons.py --copy`, two `--import` runs (the first registers the extensions' classes).
6. Sen types: `gen_types.sh`, then on Linux `git diff --exit-code` on `project/sen_types` (the GDScript in git must
   match the sources).
7. Headless tests ([Tests](tests.md)).
8. Export, then a **smoke test** (`tools/ci/smoke_test.sh`): the export runs 300 frames headless and must load its
   extensions and types, start the Sen kernel and publish `request_manager`, `control`, `display` and `status`.
9. Package (zip / tar.gz) and, on a tag, the release.

Cold builds take about 35-70 min (Windows) and 45-60 min (Linux), mostly cesium-native and vcpkg; with warm caches,
10-20 min. A push cancels the same branch's running build; tag builds are never cancelled.

## Making a release

1. Add a section for the version to `docs/changelog.md` (`## <version>`); the release takes its notes from there.
2. Tag and push: `git tag 0.1.0 && git push origin 0.1.0`.
3. CI builds both platforms, runs the tests and the smoke test, and publishes the release with
   `Iris-<version>-windows-x64-setup.exe`, `Iris-<version>-windows-x64.zip`, `iris_<version>_amd64.deb` and
   `Iris-<version>-linux-x64.tar.gz`.

When the interface's STL changed, `test_interface_version` fails until `IrisInterface.VERSION`, the
[interface changelog](../sen/interface-changelog.md) and `FINGERPRINT` are updated; then run `tools/gen_docs.sh` (the
reference pages and `docs/Iris_Sen_ICD.pdf`) and `tools/gen_schemas.sh`, and commit what they write.

## Scripts

| Script | What |
|---|---|
| `tools/link_addons.py [--copy]` | Links (CI: copies) the addons into `project/addons` |
| `tools/gen_types.sh` | Sen GDScript types and source copies from `project/types` |
| `tools/gen_schemas.sh` | The configuration's JSON schemas (`project/schemas`) with `sen generate json`; CI fails if they are stale |
| `tools/gen_docs.sh [--no-pdf]` | The interface and configuration reference (`sen generate mkdocs`, `html`) and the ICD (`sen generate typst`); CI fails if the text is stale |
| `tools/gen_pdfs.sh [icd \| roadmap]` | The PDFs of `docs/` in the TALOS style (`pip install typst reportlab`); the workflow `style` runs it when the style changes |
| `tools/ci/fetch_sen.sh`, `build_cesium.sh`, `install_godot.sh` | The Sen release, `cesium_godot`, Godot |
| `tools/ci/run_tests.sh <tests>` | Headless tests |
| `tools/ci/smoke_test.sh <dir>` | Smoke test of an export: `--check-config` on its configuration, then a run that publishes Iris' objects, the speed test and the performance test on a tiny tileset |
| `tools/performance/compare.py <before> <now>` | Compares two runs of the [performance test](performance.md#performance-test) |
| `tools/ci/package.sh <dir> <os>` | The release archive, with the Microsoft C++ runtime on Windows and the ICD; the installer when Inno Setup (`tools/installer/iris.iss`) or `dpkg-deb` (`tools/installer/build_deb.sh`) is there |

## Lessons from CI

- GCC 12 needs `-Wno-use-after-free` for cesium-native.
- The Linux `cesium_godot` must link its static libraries as a group and hide their symbols
  (`--exclude-libs,ALL`); otherwise the Sen kernel fails with `std::bad_cast`. sen-gdscript keeps default
  visibility.
- Exported games need the Sen type sources in the export (`include_filter` in the presets).
- godot_streaming on Linux links with an old-style RPATH (`--disable-new-dtags`), so FFmpeg's libraries find each
  other next to the extension.
