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
| `sen_configuration.yaml` | Iris' own settings: `publishBus`, `tileset`, `modelsPath`, `traffic`, `streaming`, `currentQueries`, `enableStatus`, `debugMode` |
| `global_configuration.yaml` | `IrisControl.globalConfiguration`: time dilation, frame cap, V-Sync, HDR, window, quality levels, super resolution. See [Global settings](global-settings.md) |
| `dead_reckoning_configuration.yaml` | `IrisControl.deadReckoningConfiguration`: smoothing of entity motion. See [Entities](../features/entities.md#dead-reckoning-and-smoothing) |
| `entity_mappings.yaml` | `IrisControl.entityMappings`: DIS entity type → model name. See [External models](../features/models.md) |
| `display_configuration.yaml` | `iris.DisplayConfiguration`: window size and position, and where each view goes. See [Display and views](display.md) |
| `extensions.yaml` | `iris.EntityExtension` objects published at start |
| `eo_profiles/*.json` (optional) | Extra EO camera profiles. See [EO camera](../features/eo-camera.md#profiles) |

The files with a Sen object behind them (`globalConfiguration`, `deadReckoningConfiguration`, `entityMappings`,
`displayConfiguration`) are loaded through Sen's own YAML loader, so values reach the object with their real types:
enumerators by name, `"true"` as a boolean, `1920` as an integer. A host can change the same values at run time
through Sen ([Objects Iris publishes](../sen/published.md)).

## `sen_configuration.yaml`

```yaml
# Where Iris publishes its own objects: control, display, status, request_manager, eo_*, stream_*
publishBus: "iris.control"

# The 3D Tiles tileset.json Iris loads (absolute, or relative to this folder). "" loads no terrain.
tileset: "D:/terrain/spain/tileset.json"

# The folder of external models (glTF + YAML descriptors). Absent: "models" in this folder, if there is one.
modelsPath: "D:/iris_models"

# Road traffic (optional module): see Features > Road traffic
traffic:
  enabled: true
  latitude: 40.4735
  longitude: -3.5800
  radius: 1500
  density: mid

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
| `tileset` | `""` | The terrain. It replaces the url of every `Cesium3DTileset` in the scene; `""` hides them |
| `modelsPath` | `models/` if it exists | External models; a missing folder is a warning |
| `traffic` | off | Visual-only cars and pedestrians. Ignored, with a warning, without the `twin_traffic` module. [Road traffic](../features/traffic.md) |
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
