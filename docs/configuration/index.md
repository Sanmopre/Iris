# Configuration

Iris reads its whole configuration from YAML files in one folder, with the same layout as the Unreal IG's
`Config/` (with the `mirror` package renamed `iris`). Nothing is set in the Godot project for a deployment: change
the YAML files next to the executable.

## Where the folder is

The `IrisConfig` autoload (`project/scripts/iris_config.gd`, loaded before the `Sen` autoload) takes the first of:

1. `-- --config=<dir>` on the command line;
2. the `IRIS_CONFIG` environment variable;
3. `config/` next to the executable (every release has one);
4. the project's `res://config`; an exported game without 3. extracts its built-in copy to `user://config`.

## Files

| File | Contents |
|---|---|
| `boot.yaml` | The Sen kernel configuration: which transport components to load (`ether`). Given to the Sen autoload |
| `config.yaml` | Includes the five files below; read once and handed to the objects that use it |
| `sen_configuration.yaml` | Iris' own settings: `publishBus`, `tileset`, `modelsPath`, `streaming`, `currentQueries`, `enableStatus`, `debugMode` |
| `global_configuration.yaml` | `IrisControl.globalConfiguration`: time dilation, frame cap, V-Sync, HDR, window, quality levels, super resolution. See [Global settings](global-settings.md) |
| `dead_reckoning_configuration.yaml` | `IrisControl.deadReckoningConfiguration`: smoothing of entity motion. See [Entities](../features/entities.md#dead-reckoning-and-smoothing) |
| `entity_mappings.yaml` | `IrisControl.entityMappings`: DIS entity type → model name. See [External models](../features/models.md) |
| `display_configuration.yaml` | `iris.DisplayConfiguration`: window size and position, and where each view goes. See [Display and views](display.md) |
| `channel_configuration.yaml` | `multiChannel`: one scene on [several computers](../features/multi-channel.md) |
| `extensions.yaml` | `iris.EntityExtension` objects published at start |
| `eo_profiles/*.json` (optional) | Extra EO camera profiles. See [EO camera](../features/eo-camera.md#profiles) |

The files with a Sen object behind them (`globalConfiguration`, `deadReckoningConfiguration`, `entityMappings`,
`displayConfiguration`) are loaded through Sen's own YAML loader, so values reach the object with their real types:
enumerators by name, `"true"` as a boolean, `1920` as an integer. A host can change the same values at run time
through Sen ([Objects Iris publishes](../sen/published.md)).


## Checking a configuration

Every key of these files is described in STL (`project/types/stl/iris/config/configuration.stl`, see the
[configuration reference](reference.md)), and Sen's generator turns that STL into JSON schemas
(`project/schemas/`, `tools/gen_schemas.sh`). Iris checks the folder against them:

- **At every start**: each problem goes to the log as a warning, and Iris starts anyway (a value that does not fit
  keeps its default).
- **On demand**, without starting anything else:

    ```console
    Iris.console.exe --headless --check-config -- --config=D:\site\config     (Windows)
    ./Iris.x86_64 --headless --check-config -- --config=/opt/site/config      (Linux)
    ```

    ```text
    Iris --check-config: D:/site/config
      error: global_configuration.yaml: globalConfiguration.general.vsnc: unknown key; did you mean vsync? (known: maxFPS, outputHDR, timeDilation, vsync)
      error: display_configuration.yaml: displayConfiguration.viewports[0].size.width: 0 is below the minimum 1.0
      warning: sen_configuration.yaml: tileset: D:/terrain/tileset.json does not exist: Iris shows no terrain
    Iris --check-config: 2 error(s), 1 warning(s)
    ```

    The exit code is 0 when there are no errors (warnings allowed), 1 with errors, 2 when there is no configuration
    folder. Without `--config` it checks the folder Iris would use.

What it finds: keys that do not exist (with the closest one), values of the wrong type (text where a number goes,
fractions where whole milliseconds go), enumerators that do not exist, numbers out of their range, keys given twice in
one file (the YAML loader keeps one of them without a word), included files that are missing, Sen components and
their settings in `boot.yaml`, classes and properties of the objects in `extensions.yaml`, and (warnings) a tileset or
models folder that is not there.

## `sen_configuration.yaml`

```yaml
# Where Iris publishes its own objects: control, display, status, request_manager, eo_*, stream_*
publishBus: "iris.control"

# The 3D Tiles tileset.json Iris loads (absolute, relative to this folder, or a web address). "" loads no terrain.
tileset: "D:/terrain/spain/tileset.json"

# Where tiles from the web are kept, how much of them, and for how many hours without asking the server again
tilesetCachePath: "D:/tile_cache"
tilesetCacheMegabytes: 10240
tilesetCacheCheckHours: 24

# The folder of external models (glTF + YAML descriptors). Absent: "models" in this folder, if there is one.
modelsPath: "D:/iris_models"

# Live video (optional module): see Features > Video streaming
streaming:
  - source: free
    url: "srt://0.0.0.0:9000?mode=listener"
    codec: h264
    width: 1280
    height: 720
    fps: 30
    enabled: true

# The Sen queries Iris takes every object from. A host can add and remove queries at run time.
currentQueries:
  - "SELECT rpr.BaseEntity FROM ig.result"
  - "SELECT base.MunitionEventSource FROM ig.result"
  - "SELECT * FROM ig.env"
  - "SELECT * FROM iris.extensions"

# IrisStatus is updated only while this is true
enableStatus: true
debugMode: false
```

| Key | Default | Meaning |
|---|---|---|
| `publishBus` | `ig.control` | The bus of Iris' own objects. The shipped configuration uses `iris.control` |
| `tileset` | `""` | The terrain. `"auto"`, as shipped: `spain_tileset_generator/tiles/world/tileset.json` next to Iris, in a folder above it, or in a folder `Repos` of the drive or the user. It replaces the url of every `Cesium3DTileset` in the scene; `""` hides them |
| `tilesetCachePath` | `tile_cache` in Iris' user data folder | Where tiles from the web are kept. [Terrain from a web server](../features/world.md#terrain-from-a-web-server) |
| `tilesetCacheMegabytes` | `10240` | The largest size of that folder; the tiles not used for longest go first. `0`: nothing is kept |
| `tilesetCacheCheckHours` | `24` | Tiles younger than this are used without asking the server. `0`: always ask |
| `modelsPath` | `models/` if it exists | External models; a missing folder is a warning. `"auto"`, as shipped: a folder `iris_models` in the same places or on the desktop |
| `streaming` | none | Video streams started at load. Ignored without the `godot_streaming` module. [Video streaming](../features/streaming.md#configuration) |
| `currentQueries` | the list above | [Objects Iris consumes](../sen/consumed.md) |
| `enableStatus` | `true` | Whether `status` (`iris.IrisStatus`) is updated |
| `debugMode` | `false` | Iris' own UI on screen: entity and view labels, the [debug panel](../features/debug-panel.md), the loading screen, hints, the quit dialog. Off: only the viewports and the entities. A host changes it at run time with `IrisControl.debugMode`; ++f3++ in Iris switches it too |

## `boot.yaml`

```yaml
load:
  - name: ether
    group: 5
```

The Sen kernel components Iris loads. `ether` is Sen's network transport: Iris and the host find each other on the
network through it. See Sen's documentation for the transport options.

## `extensions.yaml`

`iris.EntityExtension` objects published on `iris.extensions` when Iris starts, in the format of a Sen kernel
configuration's `objects` list:

```yaml
objects:
  - name: F-18_1_extension
    class: iris.EntityExtension
    entity: "F-18_1"
    bus: iris.extensions
```

Iris tracks them (`IrisControl.availableEntities` shows `usingExtension` for the entity), but does not apply them
to rendering yet: the offsets have no visible effect.
