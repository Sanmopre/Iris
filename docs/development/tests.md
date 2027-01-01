# Tests

Iris' tests are Godot scripts in `project/tests`, run with `godot --path project -s res://tests/<test>.gd`. Each one
prints `ok` / `FAIL` lines and exits with a non-zero code on failure.

## In CI (headless)

`tools/ci/run_tests.sh <names>` runs tests headless, with a copy of the configuration that has no tileset and no
models folder, and fails on a failed check or a script error. CI runs:

| Test | What it checks |
|---|---|
| `test_dead_reckoner` | `SenDeadReckoner`, the port of Sen's dead reckoner |
| `test_entity_time` | Entities in C++ (`SenEntityStates` of sen-gdscript) against the GDScript path: the same places for every algorithm, an uneven network (place by the host's commit time), a host that goes silent, the cost of 1000 entities in both |
| `test_free_view_motion` | A camera that the host moves (`HostCameraMotion`): it keeps its distance to an aircraft it flies along with, straight and in a turn, over an uneven network; cuts are exact at once; it stands where the updates stop |
| `test_tileset_format` | The format number, land-cover classes and materials of a tileset; with `IRIS_SURFACE_CONTRACT` (the build fetches it) that Iris has a code for every material the tileset generator can write |
| `test_quit_dialog` | Esc opens the quit dialog and resumes, Enter and the Quit button quit, Esc leaving a panel field does not open it |
| `test_debug_panel` | The pages are built, F3 and the key left of 1 toggle the panel (also with a field focused), the × and Debug buttons, an editor change reaches its node |
| `test_iris_interface` | Iris' Sen objects, acting as a host: every object and configuration value, status, extensions, an F-18 in `availableEntities` with its model, a view laid out by `viewports`, every method and its errors, remote sets of every writable property |
| `test_hat_hot` | HAT/HOT on synthetic terrain: geodetic and entity requests, every type, model points, persistent requests, the debug drawing's signal |
| `test_line_of_sight` | Line of sight on synthetic terrain: vectors and segments, ranges, the material mask (water), entity boxes (the source's own skipped), entity coordinates, extended answers, errors, the debug drawing's signal |
| `test_request_details` | What HAT/HOT and line of sight answers say besides: mean sea level against the published models, the triangles of entities and people in their pose, opacity, every surface along a line, the host's frame, as a host over Sen |
| `test_collisions` | Collision detection: spheres and boxes against each other, segments against synthetic terrain and the triangles of models, masks, fast movement between two frames, places, enabling; as a host over Sen, the answers and their events |
| `test_buildings` | Buildings of a tileset the test writes, acting as a host: `buildings` over Sen, every method and its errors, the states and their event, explosions; the material of a surface from its id and its land-cover class |
| `test_airports` | The airport database: codes, search, the user's own file and its mistakes; the `airport_manager`'s answers without terrain and measured on synthetic terrain, and as a host over Sen |
| `test_models` | Model descriptors, placement, every articulation motion and Sen end to end, with a model the test writes itself |
| `test_rotors` | Rotors and propellers, with a helicopter the test writes itself: descriptor, blades, turning by engine state, rates and angles, dust and spray by surface, height and speed, spray of wheels |
| `test_ships` | Ships on the water: the hulls of the ship models, how a hull moves on calm water, swell, short waves and waves from the side; over Sen, height and rotation from the host, the waves or both, buoyancy, land, a jump |
| `test_vapour` | Vapour and shock waves: wings measured on a shape, when air makes a cloud, aircraft on a test bus flying straight, turning at 8 g and passing the speed of sound; a trail of smoke without gaps, also after a late update |
| `test_vehicles` | The road vehicles: every model and DIS type, wheels, steering, ground, springs, lamps and doors over Sen |
| `test_effects` | Entities on a test bus: effects switched by every RPR attribute, effect points from a descriptor, a `MunitionDetonation` event shown as an explosion |
| `test_gas_flares` | The flames of refinery flares, on a tile the test makes: the moving shader in place of the still shape, one light each, light groups, the material for the infrared camera |
| `test_effects` | Entities on a test bus: effects and aircraft lights switched by every RPR attribute, where the lamps go on a shape, effect points from a descriptor, a `MunitionDetonation` event shown as an explosion |
| `test_people` | People on a test bus over a floor: the model of each DIS type, every stance, weapon, damage and compliance state, feet that do not slide and stand on the drawn ground, fewer poses out of view, the same step on a computer that follows |
| `test_eo` | The EO module: profiles, optics, stages, enable / disable restoring the camera, 1000 toggles without leaks, several cameras, the Iris glue and the `eo_*` Sen objects |
| `test_environment` | The weather (`netn.*`) and the time of a host: wind, every kind of precipitation, fog, cloud layers, sea state, several objects together, the weather of one place, Iris' own values coming back |
| `test_channels` | Two Iris processes that show one scene: time, date, aircraft and eye identical frame by frame, a host's view, weather, lights, buildings, one explosion; a slow, a lost and a returning channel, strangers refused, the main one going away |
| `test_config_check` | The configuration check: the shipped configuration has no errors; a folder with one mistake of each kind (unknown keys with the closest one, types, enumerators, ranges, duplicated keys, a missing include, `boot.yaml` components, `extensions.yaml` classes and properties) reports each in its file and at its key |
| `test_interface_version` | `IrisInterface.VERSION` is major.minor, the interface's STL files match `FINGERPRINT` (else it prints the new one: bump the version and the changelog), the changelog has the version |
| `test_crash_report` | A marker of a run that is gone becomes a crash zip (report with the backtrace, that run's log, its configuration, Sen minidumps of its time); running processes and this run are left alone; the ten newest reports kept |
| `test_klv` | The KLV metadata: values of MISB ST 0601's own examples, the packet's layout and checksum, true and relative angles for attached, free and off-axis cameras, the ground points on known terrain |
| `test_astronomy`, `test_eye_adaptation` | Sun, moon and stars against known positions; the brightness does not flicker with slow frames |
| `test_ground_cover`, `test_seasons` | Where grass, bushes and stones stand, and that they stay there; the calendar, which trees lose their leaves, the monthly pictures of a tileset. The pictures of the first need a window (or xvfb) |
| `test_tree_views` | Trees at middle distance: which materials the turning card draws, and that it shows a tree from five sides where it stands, lit from the side of the sun and hidden by what is in front of it. Its pictures need a window (or xvfb) |
| `test_plant_wind`, `test_ground_weather`, `test_bounced_light` | Plants in the wind; wet and white ground, snow with thickness and tracks, places with a weather of their own; bounced light. Their pictures need a window (or xvfb), CI tests the rest |
| `test_tile_motion` | Turbines, flags and traffic lights: speeds, looking into the wind, the same way at any frame rate, code for every kind of motion. In a window, pictures: they move with the wind, red and green take turns, a jetty rises with the tide, the same instant is the same picture |
| `test_water_levels` | The tide against the published one of ports, in between them and far from any; floods between the maps' steps; HAT/HOT on a sea with a tide and on a flood |
| `test_chimney_smoke` | The mouths of chimneys in a tile, which homes smoke, how plumes rise, plumes that come and go with their tiles |
| `test_camera_glass` | Rain on the lens or windscreen: wetting, drying, airflow, wipers, what a host sets. In a window, pictures: drops, wiped arcs, ice, dirt, and no change at all where the glass is dry and clean |
| `test_birds` | The birds: models and levels of detail, flocks that feed, fly and land without meeting each other or a roof, the V, seasons, random flocks that suit the place and are the same on every computer |
| `test_town_lights` | The map of the lights of towns, the dome of light over them, lights of distant towns, lamps that tiles carry as points |
| `test_night_lamps`, `test_night_windows`, `test_flood_lights` | Lamps, windows and floodlights found in tiles that the tests make |
| `test_facade_rooms` | Depth in the walls and rooms behind painted windows: which materials get them, what the picture shows near and far (needs a window or xvfb) |
| `test_noise` | The stored noise of the clouds and the water is what its recipes make |
| `test_sky_weather` | Storms, lightning, dust devils, towns and the weather of an area; with a renderer also the clouds' shaders and the shade of a mountain |
| `test_warm_up` | Every shader of the effects is on the list of what is made ready at the start |
| `test_nodes` | The scene's parts found by class, and found again when they are replaced |
| `test_together` | Features at the same time: infrared while the scene's origin moves, models that load late, infrared off and on, heights under a bridge, slow motion, entities found by name |
| `test_ir_effects` | Every shader of an effect says how it shows in infrared (a line of `ir_seen.gdshaderinc`) or is on the list of those that need not; smoke, steam, flames and surfaces in a small scene (needs a window or xvfb) |
| `test_wildfires` | How a fire spreads with wind and slope, the same fire from the same numbers, putting out, burnt areas and their files; with a renderer the pictures and shaders |
| `test_ir`, `test_ir_iris` | The infrared module: sun, bands, materials, surface temperatures over a day; the infrared camera in Iris' scene, zooming and back |
| `test_gimbal` | The camera gimbal: rates and limits, points held while the origin moves, tracking and losing a target, scanning, stabilisation on a banking aircraft, a host's `GimbalView` |
| `test_streaming` | The streaming glue: configuration values, the configured stream starting at load, sources, a bitrate change in place and a restart on other changes, the `stream_*` Sen objects, KLV in `.ts` and not in `.mkv`, 20 start / stop cycles freeing every stream (`IRIS_REQUIRE_STREAMING=1` in CI) |

```bash
GODOT=/path/to/godot tools/ci/run_tests.sh test_iris_interface test_models
```

## With a window and a GPU

Several tests do more when they can render:

| Test | Adds |
|---|---|
| `test_eo` | Images: EO off is bit-identical to a camera that never had it, toggles one per frame without leaking video memory, sun glare and occlusion, narrow zoom, GPU time per profile. `-- shots=<dir> iris` adds Iris' own scene |
| `test_streaming` | Records the window and the free camera, reads them back: size, frame rate against the game's, the camera position in every frame's metadata |
| `test_ir_bands` | Two infrared cameras with different bands at once: each keeps its own picture, hot parts are brighter than what is behind them. A software renderer is enough |
| `test_warm_up` | Shows explosions, flames, smoke, a person, a car and a ship for the first time and counts the pipelines that were still missing: none. A software renderer is enough |
| `test_effects` | `-- <screenshots dir> <utc>`: runs the effects demo and saves screenshots |
| `test_sea_lee` | The sea behind a mole is calm, in front of it and far away it is not; the swell has a lee of its own. A software renderer is enough; without a graphics driver it does nothing |
| `test_sea_time` | The waves across the restart of their time (after an hour): they move on as in any other moment; a swell is as high and runs as it was set. A software renderer is enough; without a graphics driver it does nothing |

`tools/ci/real_tileset.sh` is the test across the seam to the tileset generator: it fetches the district that the generator's own
checks built from real data and lets the exported Iris load it (format, materials, tiles, streets). The build runs it on Linux, also
every night.

Tests that need the local tileset (and some a replay): `test_ig_interface`, `test_camera_terrain`,
`test_ocean`, `test_airport_lights`, `test_flares` (run `tests\replay_a400.bat` first).

## Probes and benchmarks

| Script | What |
|---|---|
| `tests/probe_entities.gd -- <seconds> <period>` | Entities on the bus, positions, distances (with a replay running) |
| `tests/probe_buses.gd -- <seconds> <buses>` | Every object on some buses, from a second process |
| `tests/probe_eo.gd -- <dir>` | EO screenshots of the EO test scene in set situations, with AGC state and per-pass GPU times |
| `tests/probe_eo_iris.gd -- <dir> [profile=..] [zoom=..] [off=<stage>,..]` | EO screenshots on Iris' own scene |
| `tests/bench.gd -- [scenarios] [options]` | Frame-time benchmark ([Performance](performance.md)) |

## The submodules' own tests

- godot_streaming: C++ unit tests (`build/gs_unit_tests`: every working encoder to a file and back, UDP / RTP / SRT
  loopback, the frame ring under threads) and Godot tests on Vulkan, Direct3D 12, OpenGL and headless.
- godot_twin: a headless tile-loading smoke test.
- sen-gdscript: its own GDScript and C++ tests.
