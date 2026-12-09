# Iris: review and next steps

Status on 2026-12-07, after release `0.0.2`. Items marked **[done]** were finished after the review, on `main`
(not released yet); the rest is still a plan.
Sources reviewed: this repo (scripts, scenes, tests, CI, `build.md`, `performance.md`, `sen_upgrade.md`, `task.txt`),
the roadmap generator `docs/src/make_roadmap_pdf.py`, and both submodules (`godot_twin`, `sen_gdscript`).

## 1. Where Iris stands

| Area | State |
|---|---|
| Builds | Windows x64 and Linux x86_64 exported by CI on every push, Release on every tag (`0.0.1`, `0.0.2`). Headless tests in CI; smoke test: extensions load, Sen kernel starts, Sen types load, RequestManager published. |
| Sen link (sen_gdscript) | Consume any type; **publish** typed objects from GDScript (properties, events, methods, checked properties), types loaded at runtime with compiled-identical hashes, objects filled **from YAML**. Windows and Linux. |
| IG interface (ig_interface) | Host `View` / `SensorView` on `ig.env` (attached, orbit, free; fov, clip, mirror, insets). `RequestManager` on `ig.control`: HAT/HOT one-shot and persistent. Line of sight: types generated, methods answer "not implemented". |
| Entities | Every RPR BaseEntity from `ig.result`, dead-reckoned (all RPR algorithms + smoothing), cubes by class, flares for Expendables, labels. |
| World | 3D Tiles (Huelva, Madrid/Barajas), atmosphere and sky for any date, volumetric clouds, rain/hail/snow, FFT ocean and shore waves, airport lights. ~85 fps at 1080p (`performance.md`). |
| Sensors | NVG image effect, fake IR (white/black hot) per SensorView or F6. |
| Operator UI | Loading screen, debug panel (F3), Esc quit dialog, free camera (speed follows the height above the terrain, never below it). |
| Tests | 12 Godot tests in `project/tests` (most need a window and the local tileset; run locally only), plus a benchmark, two profilers and two Sen probes. |

The roadmap PDF puts phases 0–6 at 10–50 % done. Phase 0 (IG control over Sen) is the one blocking a site integration.

## 2. Review findings (things to fix, not features)

Ordered by impact.

1. **[done]** **Release builds cannot publish the IG objects.** No type sources ship in an export:
   `project/sen_types/ig/sen_sources/` is gitignored, `project/sen_types/fom/` was generated before sen_gdscript
   bundled sources (it has no `sen_sources/` at all), and `export_presets.cfg` has an empty `include_filter`, so
   `*.stl / *.xml / *.json / *.cfg` would not be exported anyway. Effect: in `0.0.2` the `RequestManager` is not
   published (`unknown class ig_interface.RequestManager`), and FOM runtime types fail to load. Entities and views
   still work (their types come from the peers).
   *Fixed:* the sources are in `project/types/`, `tools/gen_types.sh` generates the types and the copies exports
   load, the presets export them, and the smoke test checks that `request_manager` is published.
2. **[done for the types]** **Machine-specific paths** in `project.godot` (`[sen] codegen/fom_dirs`, `fom_mappings` =
   `C:/Users/molin/OneDrive/...`) and the tileset path in `main.tscn`. The tileset is solved at run time
   (`IrisConfig`); the FOM paths are now `res://types/...`. The tileset path in `main.tscn` stays a development
   default (the tileset lives outside the repo).
3. **Release defaults are debug defaults.** The debug panel opens on start (`start_visible = true`), the window starts
   fullscreen at 1920×1080, and Esc offers to quit. On an IG display channel, an operator pressing Esc should
   not be able to close a channel by accident.
4. **[done: removed]** **The F-18 model** (`project/assets/models/f18`, 29 MB) is **CC BY-NC-SA 4.0**: non-commercial and share-alike.
   It ships in every release (`all_resources` export) but is not used by any scene, and its attribution is not in the
   archive's `licenses/`. Decide: keep it (non-commercial use only, add the attribution to `licenses/`), or replace it
   with a model whose licence allows the intended use.
5. **[done]** **Stale documents.** `sen_upgrade.md` says "plan only", and `task.txt` asks for YAML-filled objects; both are done in
   sen_gdscript (`0662bb6` publish, `9ff0d7b` YAML). The roadmap PDF's repository map still lists `WeatherPanel` and
   the old submodule paths, and its risk table still says "Windows only for sen-gdscript". `build.md` sections 1–8
   use the old paths. *Fixed:* README, `build.md` (rewritten for the current pipeline), the roadmap PDF and
   `sen_upgrade.md` (marked implemented) are up to date. `task.txt` is still in the working tree (not in git).
6. **[done]** **CI gaps.** The actions run on deprecated Node 20 (warnings on every job). None of `project/tests` runs in CI.
   The smoke test does not check that Sen types load or that the `RequestManager` is published. *Fixed:* Node 24
   actions, headless tests (`test_dead_reckoner`, `test_quit_dialog`, `test_debug_panel`), a check that the generated
   types match `project/types`, and a stricter smoke test.
7. **[done, except Linux desktop]** **Developer friction.**
   * Running Godot on a submodule project rewrites `.import` files with other line endings (a `git status` that is
     never clean). A `.gitattributes` with `*.import text eol=lf` (and the same for `.tscn`, `.tres`, `.gd`) in
     godot_twin fixes it. *Fixed* (`* text=auto eol=lf`).
   * `tools/link_addons.py` links `project/addons` but not `submodules/godot_twin/test_project/addons/cesium_godot`
     (it pointed at the old path until it was re-created by hand). *Fixed:* it links it too and re-creates stale links.
   * The Linux build has only been tried headless in CI, never on a Linux desktop with Vulkan.
8. **Dead reckoning uses the receive time**, not the producer's commit time (`sen_dead_reckoner.gd`); with network
   jitter, entities stutter. The roadmap already lists this.

## 3. Next steps, in order

Sizes are for one developer. Each step ends with a test that can run without the developer's machine.

### Step 1 — A release a site can actually run (≈ 1–2 weeks)

Goal: `0.1.0` installs on a clean PC, publishes the RequestManager, and needs no edits to the project.

| # | Work | Where |
|---|---|---|
| 1.1 | **[done]** **Type sources in the export.** Regenerate `sen_types/fom` with the current generator so it writes `sen_sources/`; decide whether the IG and FOM sources may be public. If yes, commit them; if not, store an archive as a repository secret (or a private repo checked out with a token) and unpack it in CI before the export. Add `sen_types/*/sen_sources/*` to the presets' `include_filter`. | Iris, CI |
| 1.2 | **[partly done]** **IG configuration file.** The YAML files in `config/` (`IrisConfig`, see `sen_interfaces.md`) are the only configuration: tileset, publish bus and queries, window mode and resolution, quality, dead reckoning, entity mappings, display layout (`iris.cfg` is gone). Still to cover: the FOM/STL inputs (relative to the executable or the project), window mode and resolution, `debug_panel` (off in releases), `quit_confirm` / Esc behaviour (off on display channels), log file path. (The absolute FOM paths in `project.godot` are gone.) | Iris |
| 1.3 | **Logs to file** (`user://logs` or next to the executable), including Sen's spdlog output, which today only goes to stdout. | Iris, sen_gdscript |
| 1.4 | **[done]** **Smoke test checks more**: types loaded, `request_manager` published on `ig.control` (the export can query its own bus), no script errors. | `tools/ci/smoke_test.sh` |
| 1.5 | **Licences and attribution** (the F-18 is removed): add a `licenses/ATTRIBUTION.txt` that lists models and data (OSM ODbL, IGN/ESA CC BY for the tileset); release notes say which data is not shipped. | Iris, CI |
| 1.6 | **[done]** **CI hygiene**: actions on Node 24 versions; run the tests that need neither a GPU nor the tileset (`test_dead_reckoner` and sen_gdscript's `test_yaml` are headless already; `test_quit_dialog` needs `main.tscn` without its tileset) in CI. | CI |
| 1.7 | **[done]** **Docs tidy-up**: mark `sen_upgrade.md` done (or move it into sen_gdscript's docs), delete `task.txt`, regenerate the roadmap PDF (repository map, risks, progress), update `build.md` sections 1–8 to the `submodules/` paths. | Iris |
| 1.8 | **[done]** **Developer friction**: `.gitattributes` in godot_twin; `link_addons.py` also links the godot_twin test project. | godot_twin, Iris |

Exit: tag `0.1.0`; on a clean Windows PC and a Linux desktop, unpack, set `tileset` in `config/sen_configuration.yaml`, run
`replay_a400`-style data and a HAT/HOT request from another machine.

### Step 2 — Finish Phase 0: IG control over Sen (≈ 3–4 weeks)

| # | Work | Notes |
|---|---|---|
| 2.1 | **Commit-time dead reckoning**: sen_gdscript exposes the producer's commit time on property updates (the remote object already has `getLastCommitTime()`); `SenDeadReckoner` uses it as origin (Sen's `useCommitTimeAsOrigin`). | Removes jitter under network delay. Test: replay with injected latency. |
| 2.2 | **Line of sight** on the RequestManager: segment and vector requests, one-shot and persistent, with the `Cesium3DTileset.raycast` path HAT/HOT already uses; material mask from the request. | Types already generated (`line_of_sight_requests.gd`). Test: extend `test_ig_interface.gd`. |
| 2.3 | **Time of day from Sen**: consume `ig_interface.CelestialSphere` (already generated, unused) into `CelestialClock` (date, time, time scale). | Same as the Unreal IG; agree the bus. |
| 2.4 | **IG control and status**: agree with the host side whether `ig_interface` gets IgControl/IgStatus or Iris adds a small STL package (roadmap section 5). Then an `IgController` node: modes (standby / operate / reset / shutdown), database selection, status with frame counter and frame time, published every frame. The quit dialog and Esc become "operator UI" that the mode can disable. | Needs a decision with the hosts first. |

Exit (from the roadmap): a test host switches Iris to operate, sets the time, reads IgStatus, and gets LOS answers.

### Step 3 — Phase 1: what the trainee sees (≈ 8–12 weeks)

| # | Work | Notes |
|---|---|---|
| 3.1 | **Model library by RPR EntityType** (kind/domain/country/category/subcategory/specific with wildcards → scene), data-driven (YAML or `.tres`), falling back to the class cubes. First models (with licences that allow the intended use): A400M, a fighter, helicopter, truck, ship, human, munition. Heat signatures (IR) follow the models. | `BaseEntityManager.class_scenes` is the hook today. |
| 3.2 | **Entity state**: appearance bits (damage, smoke, flames, lights, afterburner, gear), articulated parts → named nodes, attached parts. | Needs models with named nodes. |
| 3.3 | **Ground clamping** for ground vehicles and humans: height and slope from the terrain under them. GeoCamera's new `terrain_height_now()` and `HatHotService` already do the vertical ray; batch it per frame. | |
| 3.4 | **Weather from NETN-METOC** (types already generated, `weather.xml` mapping): cloud layers, coverage, wind, precipitation; a **visibility / fog** control in godot_twin's Atmosphere consistent with the aerial perspective. | The debug panel stays the manual override. |
| 3.5 | **Performance budget as a regression check**: the A400 recording over Huelva at 1080p/60; `bench.gd`, `profile_triangles.gd`, `profile_water.gd` with thresholds. The remaining items in `performance.md` (town p99, single-sided tree cards). | |

Exit: the A400 recording flown from the cockpit view with a real model, weather from a METOC object, at a steady 60 Hz.

### Later (unchanged from the roadmap PDF, in its order)

* **Phase 2 — terrain queries**: a resolution guarantee that does not depend on what the view loaded (load the finest
  tile under the query on demand, or a height service over the DEM), entity collision as Sen events, batched requests.
* **Phase 3 — effects and lighting**: WeaponFire / MunitionDetonation effects, entity lights, smoke/fire from
  appearance, contrails, wakes, night culture lights, wet/snowy surfaces, sea state from METOC.
* **Phase 4 — multi-channel**: one Iris per channel on several PCs, frame sync, warping and edge blending, quality
  presets per channel.
* **Phase 5 — sensors**: NVG halos and light points, IR from land-cover classes and model signatures, EO zoom.
* **Phase 6 — hardening and delivery**: image regression tests, latency measurement, soak tests, failure handling
  (host or bus loss), installer, operator manual, interface control document.
* **Database track** (spain_tileset_generator): more airports and areas, KTX2/meshopt/implicit tiling, buildings,
  tree species, land-cover classes for sensors and queries.

## 4. Decisions

Taken (2026-12-07):

1. **The type sources are in the public repo** (`project/types/`: ig_interface STL, RPR 2.0 / NETN / Link 16 FOM XML,
   with their `source.txt`).
2. **The F-18 model is removed** (CC BY-NC-SA). Future models need a licence that allows the intended use.

Still open:

3. **IG control/status**: extend the shared `ig_interface` (Unreal IG too) or an Iris-only package?
4. **Target hardware for the release**: Linux desktops in scope now, or Windows first?
5. **Operator UI in production**: Esc quit, debug panel and free camera off by default in releases, on with a flag?
