# Performance

**Goal:** a steady 60 fps at 1080p on an RTX 2080 Ti class GPU, without lowering the visual quality.

**Now:** about 11-12 ms per frame (85 fps) at the start and town views, 6.6 ms at the coast, and 11-12 ms (p99
15-18 ms) while flying and turning. The first measurement was 19-25 ms.

The optional modules add little: the EO camera costs about 1 ms per frame at 1080p
([EO camera](../features/eo-camera.md#performance)). A stream of the window or a host view reuses that image and
costs only the GPU conversion and readback. A stream of the free camera renders the scene again, at the stream's
frame rate ([Video streaming](../features/streaming.md#performance)).

## Speed test

Every build of Iris can measure itself, on any computer and any tileset:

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

