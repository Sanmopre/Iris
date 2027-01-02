# Rotors and propellers

Rotors and propellers of the [models you give Iris](models.md) turn as the host says, and raise what lies under them: dust from sand and
earth, powder snow, spray from water, cuttings from grass. Close to loose ground a hovering helicopter disappears in its own dust.

![A helicopter hovers low over the beach of Barceloneta, half hidden in the sand it blows up](../images/rotor-sand.jpg)

## Which parts turn

Iris ships no aircraft, so the model's `model.yaml` says which of its nodes or bones are rotors:

```yaml
rotors:
  - { kind: main_rotor, node: MainRotor, rpm: 395 }
  - { kind: tail_rotor, bone: tail_rotor_jnt, rpm: 3584 }
  - { kind: propeller, nodes: [Prop_L, Spinner_L] }
```

That is all most models need: which way it turns about, its size and its shape are read from the model.

| Field | Default | Meaning |
|---|---|---|
| `kind` | `main_rotor` | `main_rotor`, `tail_rotor`, `propeller`, or `other` (a radar, a fan: it turns and blows nothing) |
| `node` / `nodes` / `bone` / `bones` | required | What turns, looked up by name anywhere in the glTF, with everything below it |
| `axis` | by kind | Axis in the model's axes. Main rotor: up; tail rotor: to the right; propeller: forward. It turns counterclockwise for someone whom the axis points at |
| `pivot` | origin of the node or bone | A point on the axis in the model's axes and units, or `center`: the middle of what turns. For models whose nodes all have their origin at the nose |
| `rpm` | from the size | Full speed. Negative: the other way round. Without it, the usual speed of the blade tips (main rotor 215 m/s, tail rotor 205 m/s, propeller 230 m/s) |
| `spin_up` | 20, propeller 4 | Seconds from standing to full speed; slowing down takes half as long again |
| `part` | by kind | The RPR part whose rate says how fast it turns (below); propellers are numbered in the order of the list |
| `disc_load` | 35, propeller 90 | Weight that a square metre of the disc carries (kg), which makes the wind. A light helicopter 15, a heavy one 70; 0: it blows nothing up |
| `hub` | 0.13 | Share of the radius that is hub and stays sharp when the blades blur |
| `blur` | `true` | `false`: the blades stay sharp at any speed |

The nodes below a rotor turn with it. Do not bind the rotor's own node to an [articulation](models.md#articulated-parts) as well: tilt the
node above it (a tilt rotor's nacelle, a rotor head).

## How fast they turn

| Speed | From the entity (`rpr.Platform`) |
|---|---|
| Full speed, reached and left slowly | `powerPlantOn` |
| Full speed | in flight, whatever `powerPlantOn` says (many hosts do not send it): higher than 1 m above the ground, or faster than 25 m/s. `rotors_turn_in_flight` switches this off |
| As published | `articulatedParametersArray`: the part `helicopterMainRotor`, `helicopterTailRotor` or `propellerNumber1` to `propellerNumber4` with a rate (`rotationRate`, `azimuthRate` or `elevationRate`, rad/s) |
| At an angle | the same part with `rotation`, `azimuth` or `elevation` (rad) |
| Standing | none of these; also a wreck (`damageState` destroyed) on the ground |

An entity whose engine runs when Iris first sees it turns at full speed from the start.

Slow blades are drawn as they are. Fast ones are blurred over the angle they pass in one frame, worked out from the model's own blades: their
width, colours and the stripes on their tips. Blades cast shadows at any speed.

## What they blow up

The wind on the ground comes from the size of the disc and the weight it carries. It fades with the height (little is left four rotor diameters
up) and as the aircraft moves on: in slow flight the cloud trails behind, in fast flight there is none. A propeller blows along the ground behind it.

| Ground | What is raised |
|---|---|
| Sand | A dense cloud; near the ground some of it goes round through the rotor and hides the aircraft and the view from it |
| Earth, gravel | Less, in the colour of earth |
| Grass, plants | A thin haze, and cuttings |
| Asphalt, concrete, roofs | Next to nothing |
| Wet ground ([weather](world.md)) | No dust; a little spray from a wet runway |
| Snow | A white cloud; less when the snow is wet |
| Sea, rivers, lakes | Spray, with ripples and streaks of foam running outwards on the water |
| The deck of a ship | Nothing |

![Spray and foam under a helicopter over the sea](../images/rotor-water.jpg)

The surface comes from the tileset, as in the [terrain queries](terrain-queries.md). The cloud drifts with the wind, is lit by the sun, stays
where it was raised, and settles within 12 seconds after the aircraft has gone. Several computers that show one scene draw the same one.

`rotor_wash` makes it thicker or thinner (0 to 3, 1 as in reality, 0 none). Both settings are in the group Rotors of `BaseEntityManager` and on
the **Effects** page of the [debug panel](debug-panel.md).

![A helicopter raises powder snow in front of the castle of Manzanares el Real](../images/rotor-snow.jpg)

Wheels raise spray too: see [Effects](effects.md#entity-effects).

## Known limits

- Not on ground vehicles (`rpr.GroundVehicle`): aircraft, ships, submarines, spacecraft and munitions can have rotors.
- Dust, snow and spray are not in the picture of the infrared camera, and there the blades are not blurred.
- The cloud passes through walls, and it is drawn only: it does not stop [line-of-sight queries](terrain-queries.md).
- A rotor does not bend trees and grass or push other entities.
- Dust is looked for within 3.5 km of a camera, and blades turn within 5 km.
