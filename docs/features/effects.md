# Effects

Iris adds effects to entities from their RPR attributes, and explosions from munition events. Everything is
switched by what the host publishes: there is nothing to script.

## Entity effects

Each physical entity gets an `EntityEffects` node (`project/scripts/entities/effects/entity_effects.gd`):

| Effect | Switched by | Where |
|---|---|---|
| Afterburner flame (and its light) | `Platform.afterburnerOn` | `exhaust` points |
| Rocket motor flame and smoke trail | Guided munitions (DIS kind 2, category 1) while they fly | `exhaust` points |
| Contrail | `trailingEffectsCode` (aircraft; see the contrail mode below) | `contrail` points, else `exhaust` |
| Dust trail | `trailingEffectsCode` (ground vehicles, while moving) | `dust` points |
| Engine smoke | `engineSmokeOn` | `exhaust` points |
| Smoke column | `smokePlumePresent`, damage (slight: small; moderate or destroyed: large) | `smoke_*` points |
| Fire | `flamesPresent`, `damageState` destroyed | `fire` points |

Points come from the model's descriptor ([effect points](models.md#effect-points)); without them, Iris places an
exhaust at the tail, smoke and fire at the centre and dust at the bottom, from the visual's bounds.

**Contrails** have four modes (`trail_mode`): `OFF`, `PUBLISHED` (only when `trailingEffectsCode` says so),
`HIGH_ALTITUDE` (published, or above `contrail_altitude`), `ALWAYS`.

**Trails outlive their entity.** Contrails, smoke and dust trails are anchored in ECEF (they stay put while the
floating origin moves) and fade out after the entity is gone, instead of vanishing with it.

## Flares and chaff

`rpr.Expendables` entities are drawn as **burning decoy flares**: a white-hot core that stays a few pixels wide far
away, a flickering light that lights the smoke, the aircraft and the ground at night (and barely matters at noon),
and a trail of puffs that burn for a fraction of a second, then turn to smoke that grows, drifts with the wind, rises
and fades. When the flare entity is removed, it goes out and the trail stays until the smoke has faded.

## Explosions

Every `munitionDetonation` event of a `base.MunitionEventSource` object that Iris' queries deliver
(`SELECT base.MunitionEventSource FROM ig.result`) is shown where it went off (`DetonationEffect`):

| Kind | Look |
|---|---|
| Air burst (proximity fuse, air hit) | Fireball, sparks and a dark puff of smoke hanging in the air |
| Ground impact | Fireball, debris and dirt thrown up, a ring of dust, a rising column of smoke |
| Water impact | A white column of spray and mist, a small flash |

The kind and size come from the detonation's result code and munition type, and the surface from the terrain under
the point (a [HAT query](terrain-queries.md): an impact near the ground on water becomes a water burst). The size (the fireball radius: 2 m for a cannon
shell or small rocket, 6 m for an air-to-air missile, 12 m for a 500 lb bomb, 25 m for a 2000 lb bomb) scales
everything. Each explosion lights its surroundings with a flash.

## Settings and demo

Effect settings are in `BaseEntityManager`'s Effects group: `effects_enabled`, `trail_mode`, `contrail_altitude`,
`munition_motor`, `effects_scale` (size), `detonations_enabled` and `detonation_scale`. The [debug panel](debug-panel.md)'s **Effects** page edits them live, spawns test explosions
of each kind and size, and runs a **demo** on a local bus: two jets with afterburners and contrails, missiles, a
burning wreck and a tank, without any host.
