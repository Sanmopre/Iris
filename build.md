# Windows and Linux builds of Iris, built by GitHub Actions: plan

Status: implemented (`.github/workflows/build.yml`, `tools/ci/`). Sections 2–8 are the plan as written; section 0 lists what
the implementation settled. Target: Godot 4.7.2, Sen 0.7.2 (from [airbus/sen](https://github.com/airbus/sen)),
Windows x64 and Ubuntu x86_64. One build for each OS on every push, uploaded as workflow artifacts, and a GitHub Release
for every pushed tag (any name, e.g. `0.0.1`).

## Current state, to pick this up later

**Where things are (end of 2026-12-06)**

* **Release `0.0.1`**: tag `0.0.1` = `main` = `356dda5` (old layout, submodules at the repo root). The tag run
  (Actions run `47696787667`) passed on Windows. On Linux it failed once on a network error (vcpkg could not download
  `ktx`: `curl: (92) HTTP/2 stream ... CANCEL`), and that job was re-run (attempt 2). Check
  <https://github.com/Sanmopre/Iris/releases/tag/0.0.1>: it should list `Iris-0.0.1-windows-x64.zip` and
  `Iris-0.0.1-linux-x64.tar.gz`. If the release is missing, run `gh run rerun 47696787667 -R Sanmopre/Iris --failed`.
  If that is not possible, delete and push the tag again: `git push origin :0.0.1 && git push origin 0.0.1`.
* **Restructure (done locally, NOT pushed yet)**: branch `submodules-folder`, one commit on top of `356dda5`:
  * `Godot-Digital-Twin` -> `submodules/godot_twin`. The GitHub repo is already renamed to
    [Sanmopre/godot_twin](https://github.com/Sanmopre/godot_twin); GitHub redirects the old URL.
  * `sen-gdscript` -> `submodules/sen_gdscript`. The repo keeps its name, Sanmopre/sen-gdscript.
  * `.gitmodules`, the workflow, `tools/ci/*`, `tools/link_addons.py`, README and performance.md use the new paths.
    `.git/modules/godot_twin` and `.git/modules/sen_gdscript` were moved by hand, and the `project/addons` junctions
    were re-created (`python tools/link_addons.py`).
  * To finish: `git push origin submodules-folder:main`. Its first `main` run is cold, about 60 min, because the cache
    paths changed (cache versions depend on the paths). Then run `git switch main && git pull` locally.
  * Sections 1–8 below still describe the old paths (they are the original plan).
* **Submodule commits pinned by Iris** (all pushed to their `master`):
  * sen-gdscript `9879c1f`: CMake for Windows and Linux, `build.sh`, Linux entries in `godot_sen.gdextension`,
    README, default symbol visibility on Linux.
  * godot_twin `f60fbc4` (on top of `629a331`): Linux links the cesium static libraries as a group, with
    `--no-undefined` and `--exclude-libs,ALL`.
  * Your local `submodules/godot_twin` checkout is on the unpushed branch `geo-camera-zoom` (`978b952`, plus modified
    `.import` files). Before Iris pins it, rebase it on `f60fbc4` (or merge `origin/master`). Otherwise the Linux link
    fixes are lost.
* **Your uncommitted Iris work is untouched**: debug panel replacing the weather panel (the deletion of
  `weather_panel.gd` is still staged), `main.tscn`, `project.godot` and test changes, `project/assets/models/`,
  `sen_upgrade.md`, `task.txt`. None of it is in `0.0.1`. Commit it when it is ready. It goes on top of the restructure.
* **Clean-up left**: remote branch `ci/debug` (temporary gdb debug workflow) and `ci/build` (merged into `main`) can be
  deleted: `git push origin --delete ci/debug ci/build`. Two git worktrees in the Claude scratchpad
  (`git worktree list`, then `git worktree prune` once they are gone).
* **Verified**: both CI jobs build, export, start the exported game headless (smoke test: GDExtensions load and the
  Sen kernel starts) and package. Windows was also exported and run locally.

**What the CI runs taught (already fixed)**

1. cesium-native with GCC 12 fails on a false `-Werror=use-after-free` (`ReferenceCounted.h`):
   `tools/ci/build_cesium.sh` adds `-Wno-use-after-free` on Linux.
2. `libGodotDigitalTwin.linux.*.so` linked but did not load (`undefined symbol ... StringHelpers::splitOnCharacter`):
   static library order. Fixed in godot_twin `9e2a3d2`. The smoke test catches this kind of failure.
3. cesium-native's vcpkg (ezvcpkg) lives in `~/.ezvcpkg` on both runners (CesiumBuildUtils first looks at
   `<drive>:\.ezvcpkg`, which does not exist there). The workflow caches `~/.ezvcpkg`, and the trim step fails if the
   folder is missing, so a wrong path cannot save a cache without vcpkg.
4. `std::bad_cast` when the Sen kernel starts on Linux, but only with cesium_godot loaded too (a gdb run of the export
   without it started fine). `libGodotDigitalTwin.so` exported the symbols of everything it links statically
   (libstdc++ from godot-cpp's `use_static_cpp`, spdlog, fmt, tinyxml2, ...), and the Sen libraries bound to some of
   them. Fixed in godot_twin `f60fbc4` with `-Wl,--exclude-libs,ALL`. sen-gdscript also dropped
   `-fvisibility=hidden` (`9879c1f`). The smoke test now fails on `could not start the Sen kernel`. To debug a crash
   like this again, run the export under `gdb -batch` with `catch throw` and `bt` (see the history of branch `ci/debug`).
5. A push to a branch cancels that branch's running build (`concurrency`). Do not push while a cold cesium-native build
   (30–60 min) is running unless you mean to restart it.

**Build times**: cold (no cache) about 35 min on Windows and about 60 min on Linux, mostly cesium-native and vcpkg.
With the `cesium-native-*` cache and an unchanged godot_twin commit, the export path takes about 10–15 min.
Caches: `gh cache list -R Sanmopre/Iris`. Delete a bad one with `gh cache delete <key>`.

**Known limitations of CI builds**

* IG types (`project/sen_types/ig/sen_sources/`) are not in git, so the build cannot publish `ig_interface` objects
  (see section 0).
* `project.godot` `[sen] codegen/fom_dirs` and `fom_mappings` point at `C:/Users/.../types/fom/...`. godot_sen reads
  them **at run time** too (`could not load Sen types: FOM types: File was not found ... mapping.xml`), so FOM-typed objects
  only work where those paths exist. Next step: bundle the FOM/mapping files into the project (if they may be public)
  or make the paths configurable like the tileset.
* The tileset is not shipped. Pass it with `--tileset=`, `IRIS_TILESET` or `iris.cfg`.
* Uncommitted local work (debug panel replacing the weather panel, test changes, `project/assets/models/`) is not
  part of `0.0.1`.

**Possible next steps**: `tools/package.sh` in sen-gdscript for a Linux addon zip; CI in the two submodule repos;
a debug export (console, `--export-debug`); Linux AppImage or `.desktop` file.

## 0. Implementation notes

* **Sen Linux libraries** (from `sen-0.7.2-x86_64-linux-gnu-12.3.0-release.tar.gz`, read with an ELF parser):
  `libcore.so.0.7.2`, `libkernel.so.0.7.2`, `libutil.so.0.7.2`, `libspdlog.so.1.17`, `libether.so`. They all carry
  `RUNPATH $ORIGIN/../lib:$ORIGIN/`, so Sen finds `ether` next to `libkernel` with no code change (3.1.2 settled).
  sen-gdscript copies them into `bin/` under their SONAMEs and links `libgodot_sen.so` with `RUNPATH $ORIGIN`.
* **Windows** builds with the same CMake file (checked locally with MSVC 14.44); `build.bat` is unchanged.
* **Tileset**: the `IrisConfig` autoload (`project/scripts/iris_config.gd`) sets the url of every `Cesium3DTileset`
  before it loads, from `-- --tileset=<path>`, `IRIS_TILESET` or `iris.cfg` next to the executable. `main.tscn` is unchanged.
* **Export presets** (`project/export_presets.cfg`): the Windows export also writes `Iris.console.exe`, which the smoke
  test uses to read the log.
* **CI scripts**: `tools/ci/fetch_sen.sh`, `build_cesium.sh`, `install_godot.sh`, `smoke_test.sh`, `package.sh`, and
  `tools/link_addons.py --copy`.
* **Not in CI builds: the IG types.** `project/sen_types/ig/sen_sources/` is gitignored on purpose, so a CI build cannot
  publish `ig_interface.RequestManager` and the IG views (it logs `unknown class ig_interface.RequestManager`). The
  RPR/FOM entities and the rest work. Local exports include the sources. To ship them from CI, store them in a private
  place (a repository secret holding an archive, or a private repo checked out with a token) and unpack them before the
  export step.
* **Releases**: every pushed tag (e.g. `0.0.1`) runs the `release` job, which attaches `Iris-<tag>-windows-x64.zip` and
  `Iris-<tag>-linux-x64.tar.gz`.

## 1. What a build of Iris contains

An Iris export is the Godot project plus the native parts it loads at runtime:

| Part | Comes from | How it is built today | Windows | Linux |
|---|---|---|---|---|
| Godot project (`project/`) | this repo | – | `Iris.exe` + `Iris.pck` | `Iris.x86_64` + `Iris.pck` |
| `cesium_godot` GDExtension | submodule `godot_twin` | SCons + vcpkg (cesium-native), `build.bat` | `GodotDigitalTwin.windows.template_*.x86_64.dll` | `libGodotDigitalTwin.linux.template_*.x86_64.so` (the `.gdextension` already lists it) |
| `godot_sen` GDExtension | submodule `sen-gdscript` | CMake, Windows only (`build.bat`, MSVC 14.44) | `godot_sen.dll` | **not yet built**: `libgodot_sen.so` |
| Sen runtime (`core`, `kernel`, `util`, `spdlog`, `ether`) | airbus/sen release | copied by hand from a local release folder (`SEN_RELEASE_DIR`) | `*.dll` | `*.so` |
| Godot export templates 4.7.2 | godotengine | installed in the editor | `windows_*_x86_64.exe` | `linux_*.x86_64` |

Godot copies each GDExtension's library and the files under `[dependencies]` next to the exported executable, so
once the two `.gdextension` files list Linux entries, a normal export produces a self-contained folder.

## 2. Sen: use the airbus/sen releases

Sen publishes prebuilt binaries for both platforms. These are the assets of
[0.7.2](https://github.com/airbus/sen/releases/tag/0.7.2) (checked with `gh release view 0.7.2 -R airbus/sen`):

```
sen-0.7.2-amd64-windows-msvc-19.44.35230.0-release.zip
sen-0.7.2-x86_64-linux-gnu-12.3.0-release.tar.gz
SHA256SUMS
(+ -relwithdebinfo, -symbols, and -debug on Linux)
```

CI downloads the `-release` archive for its OS, checks it against `SHA256SUMS`, extracts it and sets `SEN_RELEASE_DIR`.
This replaces the hard-coded local release folder. The Sen version is pinned in one place (`SEN_VERSION` in the
workflow, see 6) and moved by hand when sen-gdscript is upgraded.

Toolchains have to match the release, because Sen passes STL objects between libraries:

* **Windows:** MSVC 19.44 = toolset **14.44**. The `windows-2022` runner ships VS 2022 17.14, which has it. Select it
  explicitly (`vcvarsall.bat x64 -vcvars_ver=14.44`, as `build.bat` already does), so that a runner image update does
  not change it without notice.
* **Linux:** GCC **12.3** with the C++11 libstdc++ ABI. That is `gcc-12` on **Ubuntu 22.04**. Sen states that it needs
  glibc 2.35+, which is exactly 22.04, so building on `ubuntu-22.04` also gives the widest range of distributions
  the build runs on (22.04, 24.04, Debian 12+).

Building Sen from source (Conan 2 + the `sen_gcc` / `sen_msvc` profiles, 30–60 min) is only a fallback, for when Iris
needs a Sen commit that has no release yet. It would be a separate, cached job (key: Sen commit + OS) that installs to a
prefix and uploads it as an artifact for the rest of the pipeline. It is not part of the first version.

## 3. Changes needed before Linux works

### 3.1 sen-gdscript (submodule): Linux build

1. **`CMakeLists.txt`**
   * Find the package in both layouts: `<release>/lib/cmake/sen` (layout from 0.7.0 on, according to Sen's docs) and
     `<release>/cmake/sen` (the layout the current check expects). Use `find_package(sen CONFIG PATHS ...)` instead of
     the hard `FATAL_ERROR` on one path.
   * Keep the MSVC-only settings (`CMAKE_MSVC_RUNTIME_LIBRARY`, `/EHsc /bigobj ...`, `NOMINMAX`) inside `if(MSVC)` /
     `if(WIN32)`. On Linux add `-fPIC` (shared library default) and `-fvisibility=hidden`.
   * Set `GODOTCPP_TARGET` from a cache variable instead of forcing `editor`, so CI can build `template_release`.
     (The `.gdextension` currently points every target at the same `godot_sen.dll`. That can stay, see 3.1.3.)
   * Install step: copy `$<TARGET_FILE:godot_sen>` and the Sen runtime libraries **for the current OS**. On Windows
     they come from `bin/*.dll`, on Linux from `lib/lib*.so*`. The exact file names of the Linux libraries are not
     documented. Read them from the extracted tarball in the first CI run, then hard-code the list (as the DLL list is
     hard-coded today).
   * Linux RPATH: `set_target_properties(godot_sen PROPERTIES BUILD_RPATH "$ORIGIN" INSTALL_RPATH "$ORIGIN")`, so that
     `libgodot_sen.so` finds the Sen libraries next to it, both in `addons/godot_sen/bin/` and next to the exported
     executable.
2. **`src/runtime/sen_runtime.cpp`.** On Windows, `SetDllDirectoryW` + `PATH` make Sen's plugin loading (`ether`)
   find the bundled DLLs. Linux has no runtime equivalent, because `LD_LIBRARY_PATH` is read only at process start.
   Options, in order of preference:
   * Check with `readelf -d` whether the Sen libraries in the tarball have `RUNPATH $ORIGIN`. If they do, `dlopen("libether.so")`
     called from `libkernel.so` already searches the folder `libkernel.so` is in. No code change is needed.
   * If not, load plugins by **absolute path** (pass the full path of the extension's folder to the kernel's plugin
     configuration), or `dlopen(RTLD_GLOBAL)` `ether` from the extension before the kernel starts.
   * As a last resort, add a `run_iris.sh` launcher that sets `LD_LIBRARY_PATH` to its own folder.
3. **`godot_sen.gdextension`**: add Linux entries:
   ```ini
   linux.editor.x86_64  = "res://addons/godot_sen/bin/libgodot_sen.so"
   linux.debug.x86_64   = "res://addons/godot_sen/bin/libgodot_sen.so"
   linux.release.x86_64 = "res://addons/godot_sen/bin/libgodot_sen.so"

   [dependencies]
   linux.x86_64 = { "res://addons/godot_sen/bin/libcore.so" : "", ... }   # names from 3.1.1
   ```
4. **`build.sh`** next to `build.bat`. It runs the same CMake configure and build with `CC=gcc-12 CXX=g++-12` and Ninja.
   CI calls `build.bat` / `build.sh` rather than repeating the commands. Developers build locally the same way.
5. `tools/package.sh`: also produce `sen-gdscript-<version>-linux-x64.tar.gz` (optional, for users of the addon on its own).

### 3.2 godot_twin (submodule)

Already supports Linux (README, `.gdextension`). Two things are needed for CI:

* A non-interactive entry point for each OS (`build.bat` exists, plus a `build.sh`): create the venv, `pip install scons
  cmake ninja pkgconf`, then `scons arch=x86_64 target=template_release production=yes` (and `template_debug` for
  debug exports and the editor).
* **The vcpkg binary cache.** The first cesium-native build compiles all vcpkg dependencies and takes most of the
  pipeline time. Point `VCPKG_DEFAULT_BINARY_CACHE` at a folder that `actions/cache` saves (see 5). Check whether
  `CesiumBuildUtils.py` passes the environment through to vcpkg; if not, add that.
* Linux system packages for the native build (to confirm in the first run): `build-essential gcc-12 g++-12 pkg-config
  libx11-dev libxext-dev` (Sen also lists `libxext-dev`), plus `nasm` if a vcpkg port asks for it.

### 3.3 Iris (this repo)

1. **`project/export_presets.cfg`** with two presets, committed:
   * `Windows Desktop`: `export_path="../build/windows/Iris.exe"`, x86_64, embed PCK off.
   * `Linux`: `export_path="../build/linux/Iris.x86_64"`, x86_64.
   * Exclude `tests/*`, `sen_types/*/sen_sources/*` and editor-only files from the export filters.
   * The default is a release export. A second pair of presets (or `--export-debug`) gives debug builds with the console.
2. **`tools/link_addons.py --copy`**: in CI, copy the addons into `project/addons/` instead of linking them. A copy is
   simpler for the export, and on Windows runners junctions need no extra rights but a copy has no surprises either.
3. **The tileset path is hard-coded** (`main.tscn`: `url = "C:/Repos/spain_tileset_generator/tiles/world/tileset.json"`).
   A build on another machine finds no terrain. Make it configurable, in order of precedence:
   command line `-- --tileset=<path>` (`OS.get_cmdline_user_args()`), environment variable `IRIS_TILESET`, a
   `iris.cfg` next to the executable, then the default in the scene. The tileset data stays outside the build (it is
   large and local). The release notes say where to point it.
4. **Commit `project/assets/models/`** (29 MB, untracked today). Without it, the CI export misses the models. If it
   grows, move it to Git LFS (`.gitattributes`: `*.glb filter=lfs diff=lfs merge=lfs -text`) and use
   `actions/checkout` with `lfs: true`.
5. Check that the generated GDScript types in `project/sen_types/` that runtime code uses are committed. Only
   `sen_sources/` is ignored, and the export does not need it.
6. The `[sen] codegen/*` paths in `project.godot` are editor-only (type generator). They do not affect the export.

## 4. Pipeline

```
push / PR / tag
   │
   ├── build-windows (windows-2022) ─┐
   │     checkout (submodules: recursive)
   │     restore caches: vcpkg, Sen archive, godot-cpp objects
   │     Sen release zip → SEN_RELEASE_DIR
   │     cesium_godot: scons template_release (+ template_debug)
   │     godot_sen: build.bat (MSVC 14.44)
   │     link_addons.py --copy
   │     Godot 4.7.2 headless: --import, then --export-release "Windows Desktop"
   │     smoke test: Iris.exe --headless --quit-after 300
   │     upload artifact Iris-windows-x64-<sha>.zip
   │                                   │
   ├── build-linux (ubuntu-22.04) ────┤  same steps, gcc-12, Sen tar.gz, "Linux" preset
   │                                   │
   └── release (tags v* only) ────────┘  download both artifacts, create GitHub Release, attach zip + tar.gz
```

The two OS jobs form one matrix job (`matrix.os`). Paths, archive names and build scripts come from `matrix.include`,
so the steps are written once.

**Godot on the runner.** Download `Godot_v4.7.2-stable_<os>.zip` and `Godot_v4.7.2-stable_export_templates.tpz` from
the [godot-builds](https://github.com/godotengine/godot-builds/releases) release `4.7.2-stable`, and extract the
templates into the templates folder (`~/.local/share/godot/export_templates/4.7.2.stable/` on Linux,
`%APPDATA%\Godot\export_templates\4.7.2.stable\` on Windows). Cache both by version. Exporting needs no GPU:
`--headless` uses the dummy renderer. The `.godot/` import cache comes from `godot --headless --import` beforehand.
Without it, the first export can miss imported resources.

**Smoke test.** Start the exported executable with `--headless` and quit after a few frames. This catches a library
that does not load (missing `.so`, a wrong RPATH, an MSVC runtime mismatch), which is the most likely failure. A
GDExtension that fails to load prints `Can't open dynamic library` to stderr: fail the job on that string. The Sen
kernel starting without peers must not block or fail. Visual tests (`project/tests/*`) need a GPU and a tileset, so they
stay local.

**Triggers.**

```yaml
on:
  push:
    branches: ["**"]
    tags: ["v*"]
  pull_request:
  workflow_dispatch:
concurrency:
  group: build-${{ github.ref }}
  cancel-in-progress: true
```

Artifacts from branches are kept for 14 days (`retention-days`). Tags create a permanent Release. Pushes that change
only `docs/**` or `*.md` skip the build (`paths-ignore`).

## 5. Caching (what makes "every commit" affordable)

| Cache | Key | Saves |
|---|---|---|
| vcpkg binary cache (cesium-native deps) | `vcpkg-${{ runner.os }}-${{ hashFiles('godot_twin/**/vcpkg.json') }}-<godot_twin submodule SHA>` | the dependency builds: the longest step (tens of minutes on the first run) |
| built `cesium_godot` libraries | `cesium-${{ runner.os }}-<godot_twin SHA>` | skips SCons entirely when the submodule did not move |
| built `godot_sen` + Sen libraries | `godotsen-${{ runner.os }}-<sen-gdscript SHA>-<SEN_VERSION>` | the same for the Sen addon |
| Sen release archive | `sen-${{ runner.os }}-<SEN_VERSION>` | the download |
| Godot editor + templates | `godot-4.7.2-${{ runner.os }}` | about 1 GB of downloads |

Read the submodule SHAs with `git rev-parse HEAD:godot_twin` in a first step and write them to `$GITHUB_OUTPUT`.
Most Iris commits only change GDScript, scenes or assets. With these keys, those builds restore both extensions and
only run the Godot export: a few minutes per OS.

GitHub keeps 10 GB of cache per repository and evicts the least recently used entries. The vcpkg cache is the large one.
If it is evicted too often, move it to a release asset or a package registry.

## 6. Draft workflow (`.github/workflows/build.yml`)

```yaml
name: build
on:
  push: { branches: ["**"], tags: ["v*"], paths-ignore: ["docs/**", "**/*.md"] }
  pull_request: { paths-ignore: ["docs/**", "**/*.md"] }
  workflow_dispatch:
concurrency: { group: "build-${{ github.ref }}", cancel-in-progress: true }

env:
  GODOT_VERSION: "4.7.2"
  SEN_VERSION: "0.7.2"

jobs:
  build:
    strategy:
      fail-fast: false
      matrix:
        include:
          - os: windows-2022
            platform: windows
            preset: "Windows Desktop"
            sen_asset: sen-0.7.2-amd64-windows-msvc-19.44.35230.0-release.zip
            godot_zip: Godot_v4.7.2-stable_win64.exe.zip
            out: build/windows
          - os: ubuntu-22.04
            platform: linux
            preset: "Linux"
            sen_asset: sen-0.7.2-x86_64-linux-gnu-12.3.0-release.tar.gz
            godot_zip: Godot_v4.7.2-stable_linux.x86_64.zip
            out: build/linux
    runs-on: ${{ matrix.os }}
    defaults: { run: { shell: bash } }
    steps:
      - uses: actions/checkout@v4
        with: { submodules: recursive, lfs: true }

      - id: shas
        run: |
          echo "gdt=$(git rev-parse HEAD:godot_twin)" >> "$GITHUB_OUTPUT"
          echo "sgd=$(git rev-parse HEAD:sen-gdscript)"       >> "$GITHUB_OUTPUT"

      - if: runner.os == 'Linux'
        run: sudo apt-get update && sudo apt-get install -y gcc-12 g++-12 ninja-build pkg-config libx11-dev libxext-dev

      # --- Sen ---
      - uses: actions/cache@v4
        with: { path: sen, key: "sen-${{ runner.os }}-${{ env.SEN_VERSION }}" }
      - name: Fetch Sen
        run: |
          if [ ! -d sen ]; then
            gh release download "$SEN_VERSION" -R airbus/sen -p "${{ matrix.sen_asset }}" -p SHA256SUMS -D sen-dl
            (cd sen-dl && grep "${{ matrix.sen_asset }}" SHA256SUMS | sha256sum -c -)
            mkdir sen && cd sen
            case "${{ matrix.sen_asset }}" in *.zip) unzip -q ../sen-dl/*.zip ;; *) tar xzf ../sen-dl/*.tar.gz ;; esac
          fi
          echo "SEN_RELEASE_DIR=$(cd sen/* && pwd)" >> "$GITHUB_ENV"   # adjust if the archive has no top folder
        env: { GH_TOKEN: "${{ github.token }}" }

      # --- cesium_godot ---
      - uses: actions/cache@v4
        id: cesium
        with:
          path: godot_twin/godot_digital_twin/addons/cesium_godot/lib
          key: cesium-${{ runner.os }}-${{ steps.shas.outputs.gdt }}
      - if: steps.cesium.outputs.cache-hit != 'true'
        uses: actions/cache@v4
        with: { path: vcpkg-cache, key: "vcpkg-${{ runner.os }}-${{ steps.shas.outputs.gdt }}", restore-keys: "vcpkg-${{ runner.os }}-" }
      - if: steps.cesium.outputs.cache-hit != 'true'
        run: ./godot_twin/build.sh   # build.bat on Windows (via matrix), template_release + template_debug
        env: { VCPKG_DEFAULT_BINARY_CACHE: "${{ github.workspace }}/vcpkg-cache" }

      # --- godot_sen ---
      - uses: actions/cache@v4
        id: godotsen
        with:
          path: sen-gdscript/project/addons/godot_sen/bin
          key: godotsen-${{ runner.os }}-${{ steps.shas.outputs.sgd }}-${{ env.SEN_VERSION }}
      - if: steps.godotsen.outputs.cache-hit != 'true' && runner.os == 'Windows'
        shell: cmd
        run: sen-gdscript\build.bat
      - if: steps.godotsen.outputs.cache-hit != 'true' && runner.os == 'Linux'
        run: sen-gdscript/build.sh

      # --- Godot export ---
      - uses: actions/cache@v4
        with: { path: godot, key: "godot-${{ env.GODOT_VERSION }}-${{ runner.os }}" }
      - run: ./tools/ci/install_godot.sh "${{ matrix.godot_zip }}"   # editor into ./godot, templates into the user folder, sets $GODOT
      - run: python tools/link_addons.py --copy
      - run: |
          mkdir -p "${{ matrix.out }}"
          "$GODOT" --headless --path project --import
          "$GODOT" --headless --path project --export-release "${{ matrix.preset }}"
      - run: ./tools/ci/smoke_test.sh "${{ matrix.out }}"
      - uses: actions/upload-artifact@v4
        with:
          name: Iris-${{ matrix.platform }}-x64-${{ github.sha }}
          path: ${{ matrix.out }}
          retention-days: 14

  release:
    if: startsWith(github.ref, 'refs/tags/v')
    needs: build
    runs-on: ubuntu-latest
    permissions: { contents: write }
    steps:
      - uses: actions/download-artifact@v4
      - run: |
          (cd Iris-windows-* && zip -qr ../Iris-${GITHUB_REF_NAME}-windows-x64.zip .)
          tar czf Iris-${GITHUB_REF_NAME}-linux-x64.tar.gz -C Iris-linux-* .
          gh release create "$GITHUB_REF_NAME" Iris-*.zip Iris-*.tar.gz --generate-notes -R "$GITHUB_REPOSITORY"
        env: { GH_TOKEN: "${{ github.token }}" }
```

Helper scripts it expects, all new: `tools/ci/install_godot.sh`, `tools/ci/smoke_test.sh`, `godot_twin/build.sh`,
`sen-gdscript/build.sh`, and `--copy` in `tools/link_addons.py`. The tar archive keeps the executable bit on
`Iris.x86_64`. A zip made on Windows would lose it.

## 7. Order of work

1. **Linux locally first** (WSL2 Ubuntu 22.04 or a VM): extract the Sen tarball, write `sen-gdscript/build.sh`, make the
   CMake changes from 3.1, build, open the project in Godot 4.7.2 for Linux, check that the `Sen` autoload starts and
   that `replay_a400`-style data arrives over `ether`. This settles the RUNPATH and plugin-loading question (3.1.2)
   before any CI work.
2. Build `cesium_godot` on Linux the same way and record the apt packages it needed.
3. Iris changes: export presets, `link_addons.py --copy`, configurable tileset path, commit the models.
4. Manual exports on both OSes. Run each on a clean machine or VM, without Godot or Sen installed. On Windows check
   that the only external requirement is the VC++ 2015–2022 redistributable.
5. CI: Windows job first (it is the known toolchain), then Linux, then caching, then the tag release job.
6. Later: CI in the two submodule repos, which publish their addon zips per commit. Iris would then download the
   matching build by submodule SHA instead of compiling. Same result as the cache, but shared with other projects that
   use the addons.

## 8. Risks and open questions

* **Linux Sen library names and RUNPATH**: unknown until the tarball is inspected (3.1.1, 3.1.2).
* **The submodules are separate repos** (`Sanmopre/godot_twin`, `Sanmopre/sen-gdscript`). If either becomes
  private, the checkout needs a token with read access (`token:` on `actions/checkout`, from a PAT or deploy key
  secret).
* **First cesium-native build time** on hosted runners (2 cores on Linux, 4 on Windows): possibly over an hour without
  a cache. The job limit is 6 h, so it fits, but the cache matters.
* **MSVC toolset drift**: if `windows-2022` drops 14.44, the Windows job fails at `vcvarsall`. The fix is to install
  the toolset component in the job or to move to the Sen release built with the newer toolset.
* **Linux users need Vulkan** (Forward+ renderer). Godot prints a clear error otherwise. Mention it in the release notes.
* **Network**: `ether` needs multicast/UDP on the host. Unchanged from Windows, but Linux firewalls (ufw) may need a rule.
* **Licences**: ship `licenses/` (Sen Apache-2.0 + its third-party notices, godot-cpp MIT, Cesium Native Apache-2.0)
  next to the executable in both archives, as `tools/package.sh` already does for the Windows addon zip.
