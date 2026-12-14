# Sensors: night vision and infrared

Iris has three sensor images: an image-effect **night vision** (and SAR / blank modes) for `SensorView`s, a
plausible **infrared** camera, and a full **[EO camera](eo-camera.md)** simulation. They are image effects on the
rendered scene, not radiometric simulations: they look right for training, quickly.

## Infrared

![Infrared by day](../images/ir_day.jpg){ width="49%" } ![Infrared by night](../images/ir_night.jpg){ width="49%" }

`Infrared` (`project/scripts/sensors/infrared.gd`) turns any camera into a thermal camera:

- ++f6++ on the free camera;
- a `SensorView` with `sensorType: ir` from the host (its `gain` and `bright` set the image's gain and level).

How the image is made (`ThermalEffect`), in two GPU passes:

1. **Temperature per pixel** (0 cold .. 1 hot):
    - **sky**: cold, warmer towards the horizon (a longer path through warm air); clouds warmer than clear sky;
    - **ground**: a base temperature by material, guessed from the colour (vegetation, water, bare or built),
      different by day and by night (water is the coolest by day and the warmest at night), plus **solar loading**:
      surfaces facing the sun and not in shadow are warmer; the image's detail is kept;
    - **heat sources**: every entity gets **heat markers** by class, meshes only thermal cameras draw: the skin, a hot
      engine with its exhaust plume, very hot flares;
    - **air**: everything fades towards the air's temperature with distance.
2. **The sensor**: slight optical blur, glare around hot spots, **white hot or black hot**, gain and level around the
   typical ground temperature (a simple automatic gain control), noise with fixed-pattern column stripes, vignette.

Entity labels are not drawn in thermal views. A camera is either thermal or EO, never both: switching one on
switches the other off.

## Night vision, SAR, blank

For `SensorView`s with `sensorType` `nvg`, `sar` or `blank`, the view's image goes through a screen shader
(`sensor_view.gdshader`):

| Mode | Image |
|---|---|
| `nvg` | An intensified green image with grain |
| `sar` | A grey image |
| `blank` | Nothing |

`gain` multiplies the contrast and `bright` offsets the level, in every mode.

## EO

`sensorType: eo` gives the view a complete EO camera simulation: see [EO camera](eo-camera.md).
