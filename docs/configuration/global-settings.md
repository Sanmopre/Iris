# Global settings

`global_configuration.yaml` fills `IrisControl.globalConfiguration`. Iris applies it at start and every time a
host writes the property over Sen (`project/scripts/iris/iris_global_settings.gd`).

```yaml
globalConfiguration:
  general:
    timeDilation: 1.0
    maxFPS: 60.0
    outputHDR: false
    vsync: true
  scalability:
    overallQuality            : epic
    viewDistanceQuality       : epic
    antiAliasingQuality       : epic
    postProcessingQuality     : epic
    shadowQuality             : epic
    globalIlluminationQuality : epic
    reflectionQuality         : epic
    textureQuality            : epic
    visualEffectQuality       : cinematic
    foliageQuality            : epic
    shadingQuality            : epic
  resolution:
    screenMode: windowedFullscreen
    resolution:
      width: 1920
      height: 1080
  superResolution:
    method: dlss
    screenPercentage: 67.0
    optimalScreenPercentage: true
```

## How each value maps to Godot

| Value | Godot | Notes |
|---|---|---|
| `general.timeDilation` | `Engine.time_scale` | Slows down or speeds up Iris' own clock (effects, clouds, waves) |
| `general.maxFPS` | `Engine.max_fps` | 0 = no cap |
| `general.vsync` | The window's V-Sync mode | |
| `general.outputHDR` | The window's HDR output | When the Godot version and the display support it |
| `resolution.screenMode` | The window mode | `windowed`, `windowedFullscreen`, `fullscreen` |
| `resolution.resolution` | The window size | Windowed only |
| `superResolution.method` | FSR 2 | Every method (`tsr`, `dlss`, `fsr`, `xess`) maps to Godot's FSR 2 |
| `superResolution.screenPercentage` | The 3D render scale | Ignored when `optimalScreenPercentage` is true (the project's own scale is kept) |

Window settings are skipped when the command line sets the window itself (`--resolution`, `--windowed`...) and when
Iris runs headless.

### Scalability levels

Levels: `low`, `medium`, `high`, `epic`, `cinematic`. `epic` is the project's own settings: the level Iris is tuned for. Lower levels trade quality for speed:

| Value | What it changes |
|---|---|
| `shadowQuality` | Shadow atlas size and soft-shadow quality. From `high`, [contact shadows](../features/world.md#shadows-and-shade); longer ones at `epic` and `cinematic` |
| `postProcessingQuality` | SSAO quality |
| `globalIlluminationQuality` | SSIL quality. `low` also switches the [bounced light](../features/world.md#bounced-light-and-reflections) off |
| `reflectionQuality` | `low`: windows reflect the sky only, not the street |
| `visualEffectQuality` | How finely clouds, [sunbeams](../features/world.md#sunbeams-and-the-shade-of-mountains) and the clouds in reflections are drawn; `low` also leaves out the light shafts between houses |
| `textureQuality` | Anisotropic filtering |
| `foliageQuality` | [Grass, bushes and stones](../features/world.md#grass-bushes-and-stones) around the camera: none at `low`, all from `epic`. The [scanned ground](../features/world.md#the-ground-close-up) up close: from `medium` |
| `antiAliasingQuality` | MSAA 2x at `cinematic` |
| `viewDistanceQuality` | The 3D Tiles maximum screen-space error: how detailed distant terrain is |

Not applied: `overallQuality`, `shadingQuality`.
