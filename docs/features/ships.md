# Ships on the water

Ships ride the waves that Iris shows. They lift their bow to a swell, roll when it comes from the side and slam into a steep sea. The waves break
on their hulls, and the ships make waves of their own: a white bow, the V behind them, and a trail that stays on the sea long after they have
passed.

![A trawler takes a wave on its bow](../images/ships-bow.jpg)

## Who decides what

Where a ship is and where it heads always comes from the host: the `spatial` of its `rpr.SurfaceVessel` (any `rpr.BaseEntity` spatial, dead
reckoned as every other). Two settings say who decides the rest:

| Setting (`BaseEntityManager`, group Ships) | Default | Meaning |
|---|---|---|
| `ship_height` | `WAVES` | The height. `HOST`: as in the spatial. `WAVES`: the ship floats at its waterline on the water that is drawn. `HOST_AND_WAVES`: the movement on the waves is added to the host's height |
| `ship_rotation` | `WAVES` | Roll and pitch, with the same three choices. The heading is the host's in all of them |
| `ship_buoyancy` | 1 | How much ships feel the waves: 1 as in reality, 0 they lie still on the water, up to 2 |
| `ship_wake` | 1 | Strength of the waves, the foam, the spray and the trail that ships make: 0 none, up to 2 |

They are on the **Effects** page of the [debug panel](debug-panel.md), and on [several computers](multi-channel.md) the main one decides for all.
A change is blended over 1.5 seconds.

- With `HOST` for both, a host with a ship model of its own keeps full control: the ship is shown exactly where and how it says. Such a ship makes
  waves and a trail as well, and is kept dry inside.
- The host's height counts from the ellipsoid. A host that does not know the height of the sea there does not have to: with `WAVES` Iris finds
  the water under the ship, up to 120 m above or below, also under a bridge. That is the sea, a river or a lake.
- On land, in a dry dock say, the host decides. So it does for a submarine (`rpr.SubmersibleVessel`) well under the water; at the surface it floats like a
  ship.
- The entity itself is moved, so its label, the cameras on it, its effects and the answers to a host's questions follow.

### What stands on a ship

A host places a helicopter, people or a vehicle on a deck with the height it knows, and Iris lifts and tilts the ship with waves
the host does not know. So Iris carries along what stands on a ship it floats: an entity whose place is within 0.5 m of the deck
(of the ship's model, at the host's pose of the ship) moves and turns with the deck exactly; between 0.5 m and 3 m above it the
share falls to nothing, so an aircraft that lifts off leaves the ship's movement smoothly. An entity higher up, or beside the ship,
is not touched. With `HOST` for both settings nothing is carried, because the ship is where the host says.

The host can also ask: a [HAT/HOT request](terrain-queries.md#heights-over-a-ship) over a ship answers with the deck as drawn, its movement on
the waves included. A host that lands aircraft on a deck does so: it asks at the wheels, and puts the aircraft on the height it is told. Such
an aircraft stands on the deck as it is shown already, so Iris does not lift it a second time: while a host asks for heights at points over a
ship, and for 5 seconds after, nothing is carried along on that ship. `deck_carry` (`BaseEntityManager`, group Ships) decides otherwise: `ALWAYS`
carries whatever is asked, `NEVER` does not carry at all.

## How it floats

Iris measures the hull from the ship's model: the shape of its underside, how deep it lies, how much water it pushes away. The hull is then carried
by 27 columns of water (9 along, 3 across), each as high as the waves are there at that moment. So a long ship hardly notices waves that toss a
small boat, and each rolls at a pace of its own. The water that moves with the hull makes it heavier and brakes it. In a turn a ship leans
outwards, a fast boat inwards; a planing boat lifts its bow.

Any [model of your own](models.md) floats like this. It lies with its origin at the waterline if part of it is below the origin, otherwise about a
third of its height deep. `hull` in its `model.yaml` says it better:

```yaml
hull:
  waterline: 0              # height of the waterline in the model (m)
  draft: 5.4                # how deep it lies (m), for a model that ends at the water
  metacentric_height: 1.2   # small: slow, wide rolls; large: quick, stiff ones (m)
```

## The water around it

Around each of the four nearest ships Iris works out the water on the graphics card, in a square four times as long as the ship:

- **Its own waves.** The hull pushes the water aside at the bow and lets it back in at the stern. Every wave length then travels at its own speed, which gives
  the V with its feathered arms and the waves across it. A slow ship makes short waves, a fast one long ones.
- **Waves that meet the hull.** The hull holds the water down where it lies, so waves run up its side, bounce back and leave calmer water behind it.
  A bow that falls into a wave throws foam, and spray that flies up on both sides and drifts off with the wind (seen up to 1.2 km away).
- **Dry inside.** No water is drawn inside the hulls of the eight nearest ships.

![A trawler in rough sea: breaking bow waves and the trail](../images/ships-wake.jpg)

## The trail

Behind the square the trail goes on. It is fixed to the sea, not to the ship: it keeps every bend, and stays when the ship is gone.

| Part | Lasts |
|---|---|
| White water at the stern, over bubbles that make the sea greener | about 15 s |
| A carpet of foam that tears into a net, longest at its rims | minutes: 120 s to fade by two thirds, less for a small boat |
| A smooth lane without small waves, which slowly widens | 20 minutes to fade by two thirds, gone after an hour |
| The V of waves, with crests that break here and there | some kilometres |

It is drawn sharply within 1 km of the camera and more coarsely to 6 km.

## Ships that come with Iris

Thirteen ships with complete hulls, chosen by the [DIS type](models.md) of the entity (kind 1, domain 3):

| Category | Ships |
|---|---|
| 81 passenger | `ferry`, `cruise_ship` (subcategories 1 and 5), `fast_ferry` (3) |
| 82 dry cargo | `cargo_ship`, `bulk_carrier` (2), `container_ship` (3, 4), `ferry` (5) |
| 83 tanker | `tanker` |
| 84 support | `tug` |
| 85 private motorboat | `motorboat`, `open_boat` (1) |
| 86 private sailboat | `yacht` |
| 87 fishing | `trawler` |
| 1 aircraft carrier | `cvn-68`, see below |

Change the list in `entity_mappings.yaml`. The ships are Iris' own work (`tools/ships`, `tools/carrier`).

### The aircraft carrier

![An F/A-18E on its approach to the carrier, over its trail](../images/carrier-approach.jpg)

`cvn-68` is a ship of the Nimitz class, 332 m long, drawn after photographs and published measures. Its reference point is the middle of the
ship at the waterline, and the flight deck lies 18.6 m above that. A host moves its machines with the `articulatedParametersArray`:

| Part (`ArticulatedPartsTypeEnum32`) | `Position` 1 | `Extension` 3 | Value |
|---|---|---|---|
| `DeckElevator1`, `DeckElevator2` | Elevators 1 and 2 | Elevators 3 and 4 | 0 up, 1 down at the hangar; 15 s |
| `JetBlastDeflector1`, `JetBlastDeflector2` | Of catapults 1 and 2 | Of catapults 3 and 4 | 0 flat, 1 raised; 5 s |
| `Catapult1`, `Catapult2` | Shuttles 1 and 2 | Shuttles 3 and 4 | 0 at the start, 1 at the end of the track |
| `ArrestorWires1` to `ArrestorWires3` | Wires 1 to 3, from the stern | Of `ArrestorWires1`: wire 4 | 0 across the deck, 1 pulled out 104 m |
| `PrimaryLauncher1` to `4`, `PrimaryDefenseSystems1` to `3` | | | `Azimuth` 11, radians: launchers and guns |

Its radars turn by themselves. [TALOS](https://github.com/Sanmopre/Talos) sails it and has aircraft take off from it and land on it: it finds the deck
with HAT/HOT, as [above](#what-stands-on-a-ship).

## Limits

- The waves of a ship move other ships only while both are among the four nearest to the camera.
- Rivers and lakes are flat, so ships lie still on them, and neither the V nor the trail is drawn there.
- Waves run through piers and quays; they end at the coast.
- Four ships near the camera cost graphics time. `ship_wave_resolution` 256 on the `Ocean` node takes a quarter of it, `ship_waves` off all of it.
