# Sensors: infrared and EO

Iris has two sensor images, set for a host view by the sensor object its `sensorObject` names
([Host views](views.md#sensors)): **infrared** (`iris.InfraredSensor`) and a full **[EO camera](eo-camera.md)**
simulation (`iris.ElectroOpticSensor`).

## Infrared

![Infrared by day](../images/ir_day.jpg){ width="49%" } ![Infrared by night](../images/ir_night.jpg){ width="49%" }

The infrared module (`project/addons/iris_ir`, see its README) turns any camera into a thermal camera, from the temperature and the
emissivity of every surface:

- ++f6++ on the free camera, ++shift+f6++ for the next camera profile;
- a host view whose `sensorObject` is an `iris.InfraredSensor`: the sensor's gain, level, palette, polarity, span, visibility
  and stages drive its sensor chain.

Each camera works in the band of its profile (8–14, 8–12, 3.6–4.9 or 3.4–5.0 µm as shipped); up to eight different bands at once.

**What surfaces are made of.** The IR module takes the temperature and the emissivity of every surface from its material:
the tileset names one in each glTF material (`extras.surface_material`, an id of the tileset's `materials.json`), the
terrain by its land cover. Surfaces without a name count as `generic`, and look alike. The detailed districts made with Blender name
all of theirs, down to painted and bare metal, skin and clothes. The module's `IRMaterials` has the same table built in. `IRSensor.view`
(`TEMPERATURE`, `EMISSIVITY`) shows what each surface got.
[Snow on the ground](world.md#wet-and-white-ground) has the temperature and emissivity of snow, and surfaces that are still wet after
rain stay cool while they dry.

**What is hot by itself.** Engines, exhaust plumes, flares and explosions have a set temperature by class of entity
(`IrisIr.signatures`); fast aircraft are warmed by the air.

Entity labels are not drawn in thermal views. A camera is either thermal or EO, never both: switching one on
switches the other off.

Smoke, steam, dust, condensation trails, spray, explosions, flames and lightning are in the picture as they are in the infrared: smoke is nearly clear, more so in
long wave than in medium wave; steam and spray are as thick as for the eye; flames and fresh [burnt land](wildfires.md) are the hottest things there. Lamps do not show,
their warm glass does. Grass, puddles, snow, ice and trees without leaves follow the season and the weather as by day.

Seas, lakes, rivers and floods have the same waves, foam, tide and wakes as by day, in which the cold sky shows. Snow, water, dust and mud on vehicles, aircraft and
ships are there too: snow is as cold as the snow on the ground, and dust on bare metal makes it look warmer, because bare metal mirrors the sky. The day is as cold or
as warm as `air_temperature` of `Atmosphere` says (a host, or [the weather of a real day](world.md#the-weather-of-a-real-day)); while nobody has set it, as usual at
the place in that season.

**Which camera.** `profile` of the `iris.InfraredSensor` names one: an uncooled one, a cooled turret with fixed fields of view and MPEG-2 video, a turret of the nineties on
analogue video, or your own file. `horizontalFovDeg` and `turbulence` set the zoom and the air.

[How the sensor pictures are made](sensor-models.md) explains every model with its formulas, and compares the result with real footage.

## EO

A view whose `sensorObject` is an `iris.ElectroOpticSensor` gets a complete EO camera simulation: see
[EO camera](eo-camera.md).
