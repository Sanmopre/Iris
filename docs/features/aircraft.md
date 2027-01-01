# Aircraft

Iris comes with an airliner of its own: a twin jet for 180 passengers, 37.6 m long and 35.8 m wide, with every control surface, the high-lift
devices and the landing gear as parts that move. A host shows it with an `rpr.Aircraft` of a civilian DIS type and moves its parts with the
`articulatedParametersArray`.

![The airliner on its approach: flaps out, landing gear down, its doors about to close](../images/airliner-approach.jpg)

| DIS type | Model |
|---|---|
| `1:2:0:87:32:0:0` (large civilian aircraft, twin jet), any other of `1:2:0:87` | `airliner` |
| `1:2:0:88` (heavy) | `airliner`, as the closest model |

Change the list in `entity_mappings.yaml`. The airliner is Iris' own work (`tools/aircraft`); its airline does not exist.

## Where it is

The reference point is on the centre line of the cabin, 17 m behind the nose. The wheels stand 3.72 m below it: on a runway, the height in the
spatial is that of the runway plus 3.72 m.

## Moving parts

| Part (`ArticulatedPartsTypeEnum32`) | Metric | Value | Range |
|---|---|---|---|
| `LeftAileron` 1120, `RightAileron` 1152 | `Elevation` 13 | Radians, trailing edge down | ±0.44 |
| `LeftStabilatorStabilatorNumber1` 1408, `RightStabilatorStabilatorNumber2` 1440 (elevators) | `Elevation` 13 | Radians, trailing edge down | −0.52 to 0.30 |
| `Rudder` 1024 | `Azimuth` 11 | Radians, trailing edge to the right | ±0.52 |
| `LeftFlap` 1056, `RightFlap` 1088 | `Position` 1 | 0 in, 1 full: they slide back and turn down | 0 to 1, 14 s |
| `LeftLeadingEdgeFlapSlat` 1536, `RightLeadingEdgeFlapSlat` 1568 | `Position` 1 | 0 in, 1 out | 0 to 1, 9 s |
| `SpeedBrake` 3136 (five spoilers on each wing) | `Position` 1 | 0 closed, 1 up (50°) | 0 to 1, 1.2 s |
| `LandingGear` 3072 | `Position` 1 | 0 up, 1 down (without a value: down) | 0 to 1, 11 s |
| `LandingGearNose` 3584 | `Azimuth` 11 | Radians, the nose wheels to the left | ±1.3 |
| `LandingGear` 3072, `LandingGearNose` 3584 | `Rotation` 15 | Radians the main wheels and the nose wheels have rolled | |

Flaps, slats, spoilers and landing gear take the time in the table for their whole way, however suddenly the value changes, so a host can send
0 and 1 only. A host that has these positions from its own systems sends them as they are; they may run slower than that.

The landing gear moves in the right order: the doors open, the legs swing while their side stays fold, and the doors close again. The rear doors of
the nose wheel stay open while it is down. The fans turn while the engines run (`powerPlantOn`), and
[lamps](effects.md#aircraft-lights), [contrails](effects.md) and [vapour](vapour.md) have their places on the wings and engines.

![The main landing gear on its way into the belly](../images/airliner-gear.jpg)

Behind the glass of the cockpit are seats, sidesticks, the pedestal, the overhead panel and screens that glow at night. The cabin is not
modelled: its windows are dark.

![The cockpit behind its glass](../images/airliner-cockpit.jpg)

## The carrier fighter

`fa-18e` (`1:2:225:1:9:5`) is there for [the aircraft carrier](ships.md#the-aircraft-carrier): an F/A-18E with all that moves on a deck. It is
drawn more simply than the airliner. Its reference point is 10.35 m behind the nose, and with the struts out the wheels touch 2.05 m below it.

| Part | Metric | Value |
|---|---|---|
| `LeftAileron`, `RightAileron`, `LeftFlap`, `RightFlap`, `LeftLeadingEdgeFlapSlat`, `RightLeadingEdgeFlapSlat`, `Left…` and `RightStabilator…` | `Elevation` 13 | Radians |
| `Rudder` | `Azimuth` 11 | Radians, both fins |
| `LandingGear` | `Position` 1 | 0 up, 1 down |
| `LandingGearNose`, `LandingGearLeftMain`, `LandingGearRightMain` | `Extension` 3 | How far the strut is pressed in, metres: at most 0.32 and 0.40 |
| The same three | `Rotation` 15 | Radians that the wheels have turned |
| `LandingGearNose` | `Azimuth` 11 | Radians, nose wheels |
| `TailHook`, `OtherExtendableParts` (launch bar), `WingOrRotorFold`, `TankOrApcHatch` (canopy) | `Position` 1 | 0 up or closed, 1 down, folded or open |
| `OtherAircraftControlSurfaces` | `Position` 1, `Extension` 3 | Nozzles, left and right: 0 narrow, 1 wide |
