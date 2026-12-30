# Performance

**Goal:** a steady 60 fps at 1080p on an RTX 2080 Ti class GPU, without lowering the visual quality.

**Now:** about 11-12 ms per frame (85 fps) at the start and town views, 6.6 ms at the coast, and 11-12 ms (p99
15-18 ms) while flying and turning. The first measurement was 19-25 ms.

The optional modules add little: the EO camera costs about 1 ms per frame at 1080p
([EO camera](../features/eo-camera.md#performance)). A stream of the window or a host view reuses that image and
costs only the GPU conversion and readback. A stream of the free camera renders the scene again, at the stream's
frame rate ([Video streaming](../features/streaming.md#performance)).

## Performance test

It measures everything Iris spends time on, by itself, in about ten minutes, and writes a page to read and a file to compare:

```bash
Iris --gpu-profile -- --performance-test                               # the tileset of the configuration
Iris --gpu-profile -- --performance-test --tileset=<tileset.json> --label="new trees"
```

On Windows, `performance_test.bat` next to `Iris.exe` does it with a double click; it takes the zips of La Latina as
`speed_test.bat` does.

| Part (`--only=`) | |
|---|---|
| `world` | The views of the speed test: from the air, over the roofs, in the streets, turning, flying |
| `conditions` | A street by day, by night, in the rain, through the infrared and the EO camera |
| `effects` | The slowest view with one effect off at a time: what each costs, and how sure that is |
| `sen` | A host in a second process publishes 100, 400 and 1000 aircraft over Sen, asks for heights and lines of sight, and opens views; then the battle demo |
| (always) | The steps of the start, the loading of the terrain |

Every scenario is measured twice. First as it is: these are the frame times reported. Then it is taken apart:

- **Main thread**: the time of every node's `_process`, by class, the engine's own work and the drawing commands. All of the frame is
  accounted for. Inside the larger nodes, zones tell more.
- **Graphics card**: the time of every step (shadows, SSAO, opaque objects, water, haze, upscaling...). The names come from the
  engine and need its option `--gpu-profile` before `--`; without it the steps are told apart roughly. The engine then prints them every second, too.

Looking inside costs time itself, most where there are thousands of nodes (many aircraft). The parts of a frame are therefore given in
proportion to the undisturbed frame; the tables and timelines of a scenario show what was measured.

The results are in `performance-reports/<time>` next to Iris (or in its user folder):

| File | |
|---|---|
| `report.html` | The page, in the TALOS style. One file with everything in it, to open or to send |
| `run.json` | All results. `metrics` has every number by a fixed name, with its unit, which direction is better, and its standard error |
| `trace.json` | The timeline of a usual and of the slowest frame of each scenario, for [ui.perfetto.dev](https://ui.perfetto.dev) |

**Comparing.** A run compares itself with the newest earlier one of the same computer, window, tileset and length, and stands
where that one stood. Any other `run.json` can be dropped on the page. A number counts as changed from 3 %, 0.1 of its unit
and three standard errors. `python tools/performance/compare.py <before> <now>` does the same in a terminal and exits with 1 if
something got worse.

| Option | |
|---|---|
| `--performance-test=<folder>` | Where the reports go |
| `--only=<parts>` | Some of the parts above, or single views: `"--only=world/street 1,world/flight"` |
| `--label=<text>` | A name for the run |
| `--baseline=<run.json>` | The run to compare with, or `none` |
| `--inside` | The host runs inside Iris instead of in a second process |
| `--quick`, `--at`, `--views` | As for the speed test |

**A new piece of work** is told apart from the rest of its node with `IrisProfiler.begin(&"Part: what it does")` and
`IrisProfiler.end()` around it (they cost nothing to speak of while no test runs). A new class gets its part in
`IrisFrameProfiler.PARTS`, and an effect that can be switched off its line in `IrisPerformanceTest._switch_off`.

## Speed test

The short version, without Sen and without looking inside a frame. Its zip is small enough to send:

```bash
Iris -- --speed-test                                # the tileset of the configuration
Iris -- --speed-test --tileset=<tileset.json>       # another one (absolute path)
```

It takes about four minutes. Iris finds the detailed district of the tileset and measures it from the air, over the roofs, from
three streets, while turning and in a flight, with V-Sync and the frame limit off. The slowest still view is measured again without
shadows, SSIL, SSAO, glow and clouds, and at half the resolution, to see what each costs. The results are one zip, in
`speed-test-results` next to Iris (or in its user folder): `results.txt`, `results.json` and a picture of every view.

On Windows, `speed_test.bat` next to `Iris.exe` does it with a double click; with the files `madrid_la_latina_1.zip` to `_3.zip`
in the same folder it unpacks and uses that tileset.

| Option | |
|---|---|
| `--speed-test=<folder>` | Where the results go |
| `--views=<results.json>` | Stand exactly where an earlier run stood, to compare two versions |
| `--at=<lat>,<lon>` | The middle of the views, for a tileset without a district |
| `--quick` | A few frames per view, to try it out |

## Benchmark

`project/tests/bench.gd` measures fixed camera scenarios over Huelva, windowed with vsync off:

```bash
godot --path project -s res://tests/bench.gd --resolution 1920x1080 -- [scenarios] [options] [shots=<dir>]
```

| Scenarios (comma separated, default all) | |
|---|---|
| `start`, `town`, `coast` | Still views: they wait until the tiles have loaded, then record 300 frames |
| `fly`, `spin` | The camera moves while frames are recorded, tile loading included, so p99 and max show the hitches |

Options (comma separated) switch one thing off or change it, for A/B tests: `noshadow`, `nossao`, `nossil`,
`noglow`, `noclouds`, `noocean`, `nofsr`, `nophysics`, `notreeshadow`, `shadowfilter=<0-5>`, `shadowdist=<m>`,
`worst`, `url=<tileset.json>`, `utc=<ISO time>`, `sse=<n>`, `treerange=<m>`.

For each scenario it prints:

- frame time (average, p50, p95, p99, max) and fps;
- GPU time and render-thread CPU time;
- time in `_process`, which covers every script including the tileset update;
- draw calls, objects, primitives;
- the tileset's own work;
- the slowest frames, with a breakdown of where their time went.

A tile's work shows up in the frame it ran in, but frame time is measured at the next `process_frame`. A spike can therefore appear one row late.

`tests/profile_triangles.gd` profiles the tiles' triangles, and `tests/profile_water.gd` profiles the water.


## What keeps Iris smooth

- **Stored noise** (`IrisNoise`, `addons/iris_world/noise`): Godot's `NoiseTexture3D` and `NoiseTexture2D` make their picture at every start, on
  the main thread. The noise of the clouds and the water is made once, by `tools/noise/make_noise.gd`. Run it after a change in the recipes.
- **Warm-up** (`IrisWarmUp`): Godot builds a shader's pipelines when the first object with it appears, and that frame waits. A hidden object for each
  effect, a person, a car and a ship make it do so in the background while Iris loads. They stay in the scene: when a view starts to use something
  new, Godot builds the pipelines this needs for the objects there are. **A new effect shader goes on its list**; `test_warm_up` fails if it is missing.
- **Models on a thread of their own** (`IrisModelRegistry`): one after the other. Do not load imported scenes on Godot's worker threads
  (`load_threaded_request`, `WorkerThreadPool`): loading waits for shaders that the same threads compile, and several at once can lock up for good.
- **Out of view** (`EntityBehaviour.in_view`): what no camera sees may be updated less often. It asks every camera that draws, not only the free one.

Looked at and left out, with Godot 4.8:

| Feature | Why not |
|---|---|
| Occlusion culling | The scene's origin follows the camera, so every occluder moves in every frame. Godot would rebuild its scene of occluders all the time and test against an old one |
| Rendering on a separate thread | The waves, the clouds' shadow and others call the `RenderingDevice` from the main thread, which Godot refuses then |
| Shader baker of the export | Saves about 3 s at the first start on a computer only, and needs a graphics card where Iris is built |
| Compute shaders compiled in advance | All of them together take 0.05 s to compile |
