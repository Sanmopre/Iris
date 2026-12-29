# Sensors: infrared and EO

Iris has two sensor images, set for a host view by the sensor object its `sensorObject` names
([Host views](views.md#sensors)): **infrared** (`iris.InfraredSensor`) and a full **[EO camera](eo-camera.md)**
simulation (`iris.ElectroOpticSensor`).

## Infrared

![Infrared by day](../images/ir_day.jpg){ width="49%" } ![Infrared by night](../images/ir_night.jpg){ width="49%" }

`Infrared` (`project/scripts/sensors/infrared.gd`) turns any camera into a thermal camera:

- ++f6++ on the free camera;
- a host view whose `sensorObject` is an `iris.InfraredSensor`. With the physical IR module (`addons/iris_ir`, see
  `IR.md`) the sensor's gain, level, palette, polarity, span, visibility and stages drive its sensor chain; without it
  this image-effect camera is the fallback (gain, level and black hot from the sensor).

**What surfaces are made of.** The IR module takes the temperature and the emissivity of every surface from its material:
the tileset names one in each glTF material (`extras.surface_material`, an id of the tileset's `materials.json`), the
terrain by its land cover. Surfaces without a name count as `generic`, and look alike. The detailed districts made with Blender name
all of theirs, down to painted and bare metal, skin and clothes. The module's `IRMaterials` has the same table built in. `IRSensor.view`
(`TEMPERATURE`, `EMISSIVITY`) shows what each surface got.
[Snow on the ground](world.md#wet-and-white-ground) has the temperature and emissivity of snow, and surfaces that are still wet after
rain stay cool while they dry.

How the image of the simple thermal look is made (`ThermalEffect`), in two GPU passes:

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

## EO

A view whose `sensorObject` is an `iris.ElectroOpticSensor` gets a complete EO camera simulation: see
[EO camera](eo-camera.md).
