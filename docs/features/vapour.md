# Vapour and shock waves

A fast aircraft makes its own clouds. Air that is sucked over a wing, spun behind its tip or stretched near the speed of sound expands and
cools, and where it gets colder than its dew point, its water becomes a cloud that is gone again a moment later. Iris draws them on every
aircraft with wings, your [own models](models.md) included.

![A fighter in a hard turn, with cloud over its wings and white threads behind their tips](../images/vapour-turn.jpg)

## What there is to see

| Effect | When |
|---|---|
| Cloud over the wings, and vortices from the wing roots of fighters | Hard turns and pull-ups: at 60 % humidity from about 5 g in a fighter, in damp air earlier. Under the wing when it pushes down |
| Threads behind the wing tips | The same turns, a little earlier; also slow flight at a high angle in damp air, such as a landing in drizzle. They stay longer in damp air |
| Cone of cloud around the aircraft | Mach 0.93 to 1.1, clearest just below the speed of sound. It moves back along the aircraft as the speed grows, and a second one forms at the tail |
| Shock waves | Above Mach 1: faint lines from the nose, the wings and the tail, swept back further the faster it flies |

![The cone of cloud around a fighter near the speed of sound](../images/vapour-cone.jpg)

## Where it comes from

**Nothing has to be published.** The g and the Mach number come from the entity's `spatial`: from its acceleration if the host sends one, else
from how the velocity changes between updates. A host that sends an aircraft less than about four times a second shows hard turns late.

**The air** comes from the weather:

- the humidity and the temperature at the ground, from `humidity` and `temperature` of the host's
  [weather objects](world.md) or `humidity` and `air_temperature` of `Atmosphere`. With `humidity` 0 Iris takes 60 % in clear air, and more in
  haze, rain, fog and clouds;
- the height: it gets colder and thinner with it, and drier above 2 km, so there is little vapour high up. The speed of sound falls too;
- the wind, which the speed is measured against.

**The wings** are read from the model: their span, edges and height. Threads start at the wing tips, or at the `vortex`
[effect points](models.md#effect-points) of the descriptor. The weight on each square metre of wing is that of a fighter for the DIS
categories 1 and 2, and follows from the span for others. Helicopters, balloons and airships have none of these effects.

## Settings

In the Effects group of `BaseEntityManager` and on the **Effects** page of the [debug panel](debug-panel.md):

| Setting | Default | Meaning |
|---|---|---|
| `vapour` | 1 | 1 as in reality; up to 3: also in drier air and gentler turns; 0 none |
| `shock_waves` | 1 | How clear the shock waves are, up to 5; 0 none |

Several computers that show one scene draw the same.

## Known limits

- Not in the picture of the infrared camera.
- Humidity and temperature are the same everywhere: those of [weather of one place](world.md#weather-of-one-place) do not count yet.
- Shock waves darken or brighten what is behind them; they do not bend the light.
- An aircraft without a model gets a guess at its wings.
- Clouds and cones are drawn within 15 km of a camera, shock waves within 4 km.
