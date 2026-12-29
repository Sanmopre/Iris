# First run

## 1. Point Iris at your data

Edit `config/sen_configuration.yaml` (next to the executable in a release; `project/config/` in the source tree):

```yaml
# the 3D Tiles tileset.json Iris loads: absolute, relative to the configuration folder, or a web address. "" loads no terrain.
tileset: "D:/terrain/spain/tileset.json"
# the folder of external models (glTF + YAML descriptors). Absent: "models" in the configuration folder.
modelsPath: "D:/iris_models"
```

Both are optional. Without a tileset the globe is empty (sky, clouds and entities, no ground); without models,
entities are drawn with built-in shapes. See [Configuration](../configuration/index.md) for the rest.

## 2. Start a Sen producer

Iris shows what a *host* publishes on Sen. Any program publishing RPR entities on `ig.result` (and, optionally,
views on `ig.env`) works: your simulator, a test script, or a Sen recording
replayed with Sen's `cli_run` and its `replayer` component.

Windows launchers go in the `tests` folder of the repository root. They hold local paths (the Sen release, the
recordings, the Godot executable), so `.gitignore` keeps every `.bat` out of the repository: each machine keeps its
own. The replays take another recording folder as their argument (edit `SEN_RELEASE_DIR` and `RECORDING` at the
top for the defaults):

| Script | What it does |
|---|---|
| `tests\replay_a400.bat` | Replays `sen-recordings/a400`: an A400M (`rpr.Aircraft`) dropping chaff and flares (`rpr.Expendables`) on `ig.result` |
| `tests\replay_planes.bat` | Replays `sen-recordings/simple_planes`: three F-18s over Madrid |
| `tests\demo_gimbal_track.bat` | Iris with gimbal views tracking aircraft of the dogfight recording, then the replay ([Host views](../features/views.md)) |
| `tests\demo_hat_hot.bat` | Iris with an F-16 tumbling over Barajas and its HAT/HOT model points drawn in debug mode ([Terrain queries](../features/terrain-queries.md)) |
| `tests\demo_line_of_sight.bat` | Iris with lines of sight from a tumbling F-16 and from the ground at Barajas, drawn in debug mode ([Terrain queries](../features/terrain-queries.md)) |

Iris and the producer find each other through Sen's `ether` transport, configured in `config/boot.yaml` (the Sen
kernel configuration). On one machine nothing needs changing.

## 3. Run Iris

Start `Iris.exe` (`Iris.x86_64` on Linux), or press ++f5++ in the Godot editor. A loading screen covers the view
while the first tiles load, then fades out. Iris opens full screen by default (`screenMode` in
`global_configuration.yaml`).

Useful command-line options (after `--`, Godot's separator for game arguments):

| Option | |
|---|---|
| `-- --config=<dir>` | Use another configuration folder (also: the `IRIS_CONFIG` environment variable) |
| `-- --channel=<name>` | Show one part of a scene that [several computers](../features/multi-channel.md) show together (`--main-address=<address>`: where the main one is) |
| `--resolution 1920x1080`, `--windowed` | Godot's own window options; they override the configuration's window settings |
| `--rendering-driver vulkan` / `d3d12` | Choose the GPU API |
| `--verbose` | More log output (also FFmpeg's, for streaming) |

## 4. Look around

The free camera is the default view: hold the right mouse button and use ++w++ ++a++ ++s++ ++d++ ++q++ ++e++, turn
the wheel to zoom. Press ++f++ to orbit the aircraft nearest the centre of the view, ++f3++ for the debug panel. All
keys: [Operator controls](controls.md).

When the host publishes views, the first one fills the window and the others are insets; ++f2++ switches between
the host's view and the free camera.

## Configuration folder lookup

Iris takes the first that exists:

1. `-- --config=<dir>` on the command line;
2. the `IRIS_CONFIG` environment variable;
3. `config/` next to the executable (every release has one);
4. the project's `res://config` (an exported game without 3. extracts it to `user://config`).
