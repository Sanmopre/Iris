# Wildfires

Fires that run over the land: a front of flames with a column of smoke, embers behind it, and burnt land with black trees. By day, at night
and for [infrared cameras](sensors.md), e.g. for rescue and firefighting scenes.

![The front of a wildfire runs through a pine wood](../images/wildfire-day.jpg)

The same moment in an infrared camera. It sees through most of the smoke:

![The same front in infrared, with the hot ground behind it](../images/wildfire-infrared.jpg)

![At night the fire lights the land and its smoke](../images/wildfire-night.jpg)

![The smoke column over the reservoir](../images/wildfire-far.jpg)

Six hours later:

![Burnt land with black trees](../images/wildfire-burnt.jpg)

## How a fire spreads

Iris works out at once when the front reaches each place around the point where it was lit, from

- **what grows there** (the land cover of the tileset): dry grass burns fast and low, woods slowly and high. Water, roads, rock and buildings do
  not burn, and a wide road or a river stops a front;
- **the wind** of the [weather](world.md): the fire runs with it as a long ellipse, and slowly against it. When the wind turns, the front turns with it;
- **the slope**: twice as fast for each 10 degrees uphill.

A fire of 20 minutes has burnt some 10 to 40 hectares. It stays inside its square of land (`size`, 2.4 km at first); the front is known every 1/128 of
that, and its edge frays by itself below that. Behind the front, the ground smoulders for about half an hour. The smoke rises with the heat of the
fire, bends with the wind, and throws its shade on the land.

Fires do not spread to buildings, and rain does not put them out: the host does.

## From a host

Iris publishes `wildfires` (`iris.WildfireManager`) on the publish bus:

| Member | Use |
|---|---|
| `ignite(position, burningFor, spread, size)` | Lights a fire. `burningFor` (s): it is shown as if it had started so long ago; `spread`: 1 = as fast as the land and the wind give |
| `extinguish(id)` | The front stops, the flames die down, the land stays burnt |
| `addBurntArea(corners, hoursAgo)` | Land that burnt earlier, without a fire |
| `getBurntArea(id)` | Land burnt by now (m2) |
| `remove(id)`, `clear()` | As if it had never been there |
| `wildfires`, `wildfireChanged` | What there is, and the event when a fire is lit or out |

On the debug panel, the page **Wildfires** lights a fire in the centre of the view. The [other computers of a group](multi-channel.md) show the same
fires.

## Burnt areas from EFFIS

The European forest fire information system ([EFFIS](https://forest-fire.emergency.copernicus.eu)) publishes the outlines of burnt areas. Save them as GeoJSON
(latitude and longitude, EPSG:4326) and read the file with `Wildfires.load_burnt_areas(path)`, or send each outline with `addBurntArea`. The age of each one comes
from its `FIREDATE`. Fresh burnt land is black; it is not green again after months.

## Settings

Node `Wildfires`:

| Property | Default | |
|---|---|---|
| `enabled` | on | |
| `scorching` | 1 | How black burnt land is (0: as before) |

Up to 4 fires and burnt areas are drawn at once, the nearest ones.
