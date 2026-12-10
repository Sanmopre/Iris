# Model extensions (level 1): glTF + YAML

Status: **partly implemented** (see section 0). This describes how a released Iris (no Godot project, no editor) loads
3D models supplied by users and drives them from Sen: geometry in glTF, everything Iris needs to know about it in a
YAML descriptor next to it.

Iris stays an IG: it renders entities, it does not ship the models of a particular simulation. A user who wants an
F-18 instead of a cube puts `f18.glb` and its descriptor in a models folder outside Iris, points `modelsPath` in
`sen_configuration.yaml` at that folder, and maps DIS entity types to the model in `entity_mappings.yaml`, which
already exists. **No model (`.glb`, `.gltf`) is ever part of the Iris repository or of a release.**

A later level 2 (Godot `.pck` built with an Iris SDK project, for custom shaders and scripts) is out of scope here.

---

## 0. Implementation status

| Part of the design | State | Where |
|---|---|---|
| Models folder from Sen configuration (`modelsPath`, published as `IrisControl.modelsPath` [static], like `tileset`) | **done** | `iris.stl`, `iris_config.gd`, `iris_sen_control.gd` |
| Descriptor: general fields (`irisModel`, `name`, `description`, `author`, `license`, `file`, `preload`) | **done** | `scripts/models/iris_model_definition.gd` |
| Placement (`transform`: `units`, `scale`, `forward`, `up`, `origin`, `rotation`) | **done** | idem |
| Articulated parts (`articulations`): nodes, skeleton bones, glTF animations; rates, clamps, defaults, smoothing | **done** | `scripts/models/articulation_driver.gd` |
| Runtime glTF loading (threaded, cached, swap from the fallback) and precedence over built-in visuals | **done** | `scripts/models/iris_model_registry.gd`, `base_entity_manager.gd` |
| Headless test (a model written by the test itself; the external `f18` too when the models folder has it) | **done** | `project/tests/test_models.gd`, in CI |
| Attached parts (`stations`), damage, lights, effects, thermal, LODs, skins, `animations` (section 6.4) | not yet: the blocks are accepted and ignored with a warning | |
| `modelDirs` (several folders), `--check-model` (section 14), reload without restart | not yet | |
| `nodes`-style `spin` / `blurNode` for rotors | not yet | |

Tested with the Vigilante F/A-18C (`C:/Users/molin/OneDrive/Desktop/Vigilante/output`: `F18C.glb`, 49-bone skeleton,
gear clips, and its descriptor `f18.model.yaml` written for Iris) against the `plane_recording` Sen replay: the three
`F-18 n` aircraft (DIS `1:2:225:1:9:1:1`) show the model, nose forward, gear down; the parts follow
`ArticulatedParametersArray` (rudders, flaps, ailerons, stabilators, canopy, gear).

Known limitations of what is implemented:

* The infrared heat markers of an entity are built when it appears (`Infrared.add_signature`), from the fallback
  visual: an external model that arrives later keeps the fallback's heat shape (section 10 is not implemented).
* `BaseEntityManager.get_entity_size` (labels, default viewpoints) still uses the class cube sizes.
* Entries that scrub the same glTF animation overwrite each other (the last one in the descriptor wins): bind a clip
  from one (part, metric) pair only.
* The skinned mesh and bones come from the glTF as Godot imports it at run time (`GLTFDocument`); textures stay
  uncompressed in video memory (with generated mipmaps).

---

## 1. Goals and non-goals

Goals:

* Load models at run time in an exported Iris, from files next to the executable. No import step, no Godot editor.
* Use the format every 3D tool exports: **glTF 2.0** (`.glb`, or `.gltf` with its `.bin` and textures).
* Describe in data, without code:
  * how the model sits in the entity's body frame (scale, axes, reference point);
  * its **articulated parts** (RPR `ArticulatedParametersArray`: control surfaces, landing gear, turrets, guns...);
  * its **attached parts** (stores on stations);
  * its **damage states**, **lights**, **effect points** (exhaust, smoke, fire), **thermal signature**;
  * optional **levels of detail** and **skins**.
* Keep the YAML files the only entry point (as the rest of the configuration, see `sen_interfaces.md`).
* Report problems clearly (a check mode), never crash or stop on a bad model: fall back to the built-in visual.

Non-goals (level 1):

* Scripts, custom shaders, particle systems, or Godot scenes (`.tscn`) inside a model: level 2.
* Physics or collision: HAT/HOT works on the terrain, not on entities.
* Skeletal animation driven by data other than articulations (crew, pedestrians walking): possible later through
  the same `animation` mechanism (section 6.4), not designed in detail here.

---

## 2. Where models live

**Implemented.** Models live in **one folder outside Iris**, set by `modelsPath` in `sen_configuration.yaml`, exactly
as the tileset is set by `tileset`:

```yaml
# sen_configuration.yaml
tileset: "C:/Repos/spain_tileset_generator/tiles/world/tileset.json"
modelsPath: "C:/Users/molin/OneDrive/Desktop/Vigilante/output"
```

* Absolute, or relative to the configuration folder. Absent: `models/` in the configuration folder, if it exists.
  A folder that does not exist is a warning (no external models), not an error.
* `IrisConfig.models_dir` holds the absolute path; `IrisControl.modelsPath` [static] publishes it on Sen.
* Iris never ships models: release archives copy `config/` (YAML only).

Two layouts, which can be mixed in the same folder:

```
<modelsPath>/
  f18.model.yaml                <name>.model.yaml: descriptors side by side (the model name is the file name)
  F18C.glb                      the geometry it names in `file`
  a400m/                        one folder per model (the model name is the folder name)
    model.yaml
    a400m.glb
```

Rules:

* `name:` in the descriptor overrides the name from the file or folder. Two descriptors with the same name: the last
  one read wins, with a warning.
* Paths inside a descriptor are relative to the descriptor's folder (or absolute).
* The folder is scanned once, at the first use of `IrisModelRegistry.shared()` (when `BaseEntityManager` is ready).

Planned, not implemented: a `modelDirs` list (several folders, later ones winning), for model libraries shared
between configurations.

---

## 3. How a model reaches an entity

```
Sen object (rpr.Aircraft ...) --EntityType--> DIS code "1:2:225:1:9:1:1"
    --entity_mappings.yaml--> model name "f18"
    --model registry--> ModelDefinition (descriptor + loaded glTF scene)
    --instantiate--> SenEntity.visual  (+ an ArticulationDriver reading the Sen object every frame)
```

* `entity_mappings.yaml` does not change: it already maps DIS codes to model names
  (`BaseEntityManager.model_for_dis`, with the trailing-zero fallback).
* The **model registry** (`IrisModelRegistry`, a RefCounted; `IrisModelRegistry.shared()` is the configuration's)
  scans the models folder, parses every descriptor, and loads the glTF **on first use** (or at scan time with
  `preload: true`). `BaseEntityManager.model_registry` can be set to another registry (the test does).
* Order of precedence for an entity's visual:
  1. an external model with that name (this design);
  2. a built-in scene with that name (`BaseEntityManager.model_scenes`, e.g. `flare`);
  3. a built-in scene by class (`class_scenes`);
  4. the cube.

  So a user can also replace a built-in model by giving theirs the same name.
* While a model is loading, the entity shows the fallback; the visual is swapped when the model is ready
  (`IrisModelRegistry.model_loaded`; every entity of that model gets it). A model that fails to load leaves the
  fallback for good, with an error.
* The instance is a `Node3D` named `Model_<name>` (meta `iris_model`), with the glTF scene and an
  `ArticulationDriver` named `Articulations` under it; `SenEntity.articulations` points at the driver.

---

## 4. The descriptor: `model.yaml`

Full example of the design (each block is described in the sections below). Only `file` is required. Implemented:
the general fields, `transform` and `articulations`; the other blocks are read, reported as "not implemented yet"
and ignored. Enumerator names are matched ignoring case and underscores (`LeftAileron`, `leftAileron`,
`left_aileron`); numbers work too. Sen's YAML reader gives scalars as text: Iris converts them.

```yaml
irisModel: 1                      # descriptor format version (Iris refuses versions it does not know)
name: f18                         # default: the folder name
description: "F/A-18C Hornet, US Navy"
author: "Jane Doe"
license: "CC BY 4.0"

file: f18.glb                     # the glTF (glb or gltf)
preload: false                    # load at start instead of at first use

# --- 5. Placement in the body frame
transform:
  units: 1.0                      # metres per glTF unit (0.01 for a model in centimetres)
  scale: 1.0                      # extra uniform scale
  forward: +Z                     # the model's nose direction in glTF axes (glTF convention: +Z)
  up: +Y                          # the model's up in glTF axes
  origin: [0.0, -1.2, 0.5]        # the entity reference point, in model metres (after units)
  rotation: [0, 0, 0]             # extra correction, degrees (yaw, pitch, roll), applied last

# --- 6. Articulated parts
articulations:
  - part: Rudder                  # ArticulatedPartsTypeEnum32 name, or its number (1024)
    node: rudder                  # node name in the glTF
    metric: Azimuth               # ArticulatedTypeMetricEnum32 the driver listens to
    axis: [0, 1, 0]               # rotation axis in the node's parent frame (model axes)
    scale: 1.0                    # multiplies the Sen value (radians for angles, metres for lengths)
    min: -0.52                    # clamps after scaling (radians here)
    max: 0.52
  - part: LeftAileron
    node: aileron_l
    metric: Rotation
    axis: [1, 0, 0]
  - part: RightAileron
    node: aileron_r
    metric: Rotation
    axis: [1, 0, 0]
    scale: -1.0                   # mirrored hinge
  - part: LandingGear
    metric: Position              # 0 retracted .. 1 extended (scaled)
    animation: gear_extend        # scrub a glTF animation instead of moving one node
    scale: 1.0
  - part: SpeedBrake
    node: speedbrake
    metric: Elevation
    axis: [1, 0, 0]
    smoothing: 0.3                # seconds to reach a new value (0 = jump)
  - part: TailHook
    node: hook
    metric: Elevation
    axis: [1, 0, 0]
    default: 0.0                  # value while the entity publishes none for this part

# --- 7. Attached parts (stores)
stations:
  - station: Fuselage_Station1    # StationEnum32 name, or its number (512)
    node: mount_centre            # empty node in the glTF where the store goes
  - station: LeftWingStation1
    node: mount_l1
  - station: RightWingStation1
    node: mount_r1

# --- 8. Damage
damage:
  NoDamage:       { show: [], hide: [wreck] }
  SlightDamage:   { show: [], hide: [wreck], effects: [smoke_small] }
  ModerateDamage: { hide: [wreck], effects: [smoke_large], skin: scorched }
  Destroyed:      { hide: [airframe], show: [wreck], effects: [fire, smoke_large] }

# --- 9. Lights and effect points
lights:
  - kind: Navigation              # NavigationLightsOn
    node: nav_l
    color: [1, 0, 0]
    range: 0                      # 0: a sprite only, no light source
  - kind: Navigation
    node: nav_r
    color: [0, 1, 0]
  - kind: AntiCollision           # AntiCollisionLightsOn, flashing
    node: beacon
    color: [1, 0, 0]
    flash: { period: 1.0, on: 0.1 }
  - kind: Landing                 # LandingLightsOn: a spot light
    node: landing_light
    color: [1, 1, 0.9]
    range: 800
    angle: 15
effects:
  - kind: exhaust                 # engine nozzle: afterburner flame, heat plume
    node: nozzle_l
  - kind: exhaust
    node: nozzle_r
  - { kind: smoke_small, node: fx_centre }
  - { kind: smoke_large, node: fx_centre }
  - { kind: fire, node: fx_centre }

# --- 10. Thermal signature (infrared views)
thermal:
  skin: 0.25                      # default heat of the whole model (0 cold .. 1 hot)
  nodes:
    canopy: 0.15
    nozzle_l: 0.9
    nozzle_r: 0.9
  afterburner: 1.0                # heat of the exhaust effects while AfterburnerOn

# --- 11. Levels of detail
lods:
  - { file: f18.glb,      distance: 0 }
  - { file: f18_lod1.glb, distance: 1500 }   # used beyond 1500 m from the camera
  - { file: f18_lod2.glb, distance: 5000 }
  - { sprite: true,       distance: 20000 }  # a point/sprite beyond 20 km

# --- 12. Skins
skins:
  default: navy_grey
  list:
    navy_grey: { material: body, albedo: skins/navy_grey.png }
    scorched:  { material: body, albedo: skins/scorched.png, roughness: 0.9 }
```

### 4.1 General fields

| Field | Default | Meaning |
|---|---|---|
| `irisModel` | `1` | Descriptor format version. Iris loads versions it knows and refuses newer ones, with an error that names the model. |
| `name` | folder name | The name `entity_mappings.yaml` refers to. |
| `description`, `author`, `license` | `""` | Shown in the debug panel's Entities page and in the check report; `license` is copied into the release notes of a bundle. |
| `file` | required | The glTF of LOD 0. |
| `preload` | `false` | Load at start (no swap from the fallback at first sight; longer start). |

Names of nodes, animations and materials are the names in the glTF (as exported by the tool: Blender object names,
etc.). Iris looks nodes up by name anywhere in the hierarchy; a name must be unique in the file, or written as a path
(`fuselage/rudder`).

---

## 5. Placement: the body frame

The visual of a `SenEntity` lives in the entity body frame in Godot axes: **−Z forward, +X right, +Y up**, origin at
the entity's reference point (the point the RPR `Spatial` position refers to).

glTF assets are Y-up and, by the glTF convention, **face +Z**. Iris converts in this order:

1. `units`: model units to metres.
2. `forward` / `up`: the model's own forward and up axes (any of `±X ±Y ±Z`) are rotated onto Iris' −Z and +Y.
   The defaults (`+Z`, `+Y`) mean a model exported as glTF expects is turned 180° about Y.
3. `origin`: the reference point, **in the model's own (glTF) axes, in metres** (after `units`), is moved to the
   origin. (Read it off the model in Blender or any viewer.)
4. `scale`, then `rotation` (yaw, pitch, roll in degrees) for anything the above cannot express.

The result is one `Node3D` (the model root, `IrisModelDefinition.placement()`) that is `SenEntity.visual`, so dead
reckoning, smoothing, labels and views are unchanged. The F-18 of the test has its nose on +X: `forward: +X`, `up: +Y`.

Where is the reference point? For aircraft, DIS/RPR practice is the centre of the bounding volume or the centre of
gravity; the producer of the Sen data decides. The check mode (section 14) shows the reference point and the axes
over the model so the author can match it.

---

## 6. Articulated parts

### 6.1 What Sen sends

`rpr.PhysicalEntity.ArticulatedParametersArray` is a list of `ArticulatedParameterStruct`:

* `ArticulatedParameterChange`: a counter (ignored by Iris; Iris reads the whole array on every change).
* `PartAttachedTo`: the part this one is attached to (0: the entity). Iris does not need it to place the part: the
  glTF hierarchy already says which node moves with which (a gun under its turret).
* `ParameterValue`: either
  * an **articulated part** (`ArticulatedPartsStruct`): `Class` (`ArticulatedPartsTypeEnum32`, e.g. `Rudder` 1024,
    `LandingGearNose` 3584, `PrimaryTurretNumber1` 4096, `PrimaryGunNumber1` 4416), `TypeMetric`
    (`ArticulatedTypeMetricEnum32`) and `Value` (Float32);
  * or an **attached part** (`AttachedPartsStruct`): `Station` and `StoreType` (section 7).

One part can arrive with several metrics (a turret with `Azimuth` and `AzimuthRate`). Each entry of
`articulations` binds **one (part, metric) pair** to one motion.

### 6.2 Metrics and motions (implemented)

| Metric (`TypeMetric`) | Value | Default motion |
|---|---|---|
| `Position` (1) | metres, or a normalized 0..1 by convention (gear, doors) | `translate` along `axis`, or `animation` |
| `Extension` (3) | metres | `translate` along `axis` |
| `X` (5), `Y` (7), `Z` (9) | metres, along the body axes | `translate` along the model's forward / right / down (DIS axes: X forward, Y right, Z down) |
| `Azimuth` (11) | radians | `rotate` about `axis` (default: the model's up) |
| `Elevation` (13) | radians | `rotate` about `axis` (default: the model's right) |
| `Rotation` (15) | radians | `rotate` about `axis` (default: the model's forward) |
| `*Rate` (2, 4, ... 16) | units per second | integrated every frame into the entry of the matching value metric (an entry written with `AzimuthRate` is the `Azimuth` entry); the value metric, when it arrives, resets the integral |

Each entry binds **one (part, metric) pair** to one motion. Several entries may share a pair (e.g. one gear clip per
leg on `LandingGear`/`Position`).

| Field | Default | Meaning |
|---|---|---|
| `part` | required | `ArticulatedPartsTypeEnum32` name or number (`Rudder`, `LeftFlap`, `LeftStabilatorStabilatorNumber1`, `LandingGear`...) |
| `metric` | required | `ArticulatedTypeMetricEnum32` name or number |
| `node` / `nodes` / `bone` / `bones` | one of these, or `animation` | What moves: names looked up anywhere in the glTF scene, first among **skeleton bones**, then among nodes (`a/b` is a node path from the scene root). `node` and `bone` are synonyms; the plural takes a list (twin rudders) |
| `animation` | | A glTF animation scrubbed at `value x length` (value clamped to 0..1): gear, doors, anything authored in the 3D tool. Its position/rotation/scale tracks are sampled onto their bones or nodes; the AnimationPlayer itself never plays |
| `motion` | from the fields | `rotate`, `translate`, `scale` or `animation`. Default: `animation` with `animation`, `translate` for length metrics, `rotate` for angles. Set it to rotate a part from a `Position` value (a canopy opening 0..1) |
| `axis` | by metric (and then `frame: model`) | The axis, in `frame`. For `scale`, the components set to non-zero select the scaled axes (the value replaces the scale on them) |
| `frame` | `parent` | `parent`: the target's parent frame (rest pose then the motion: `R x rest`); `local`: the target's own axes (`rest x R`); `model`: the glTF scene's axes, through the target's origin, whatever the parents' pose |
| `scale`, `offset` | `1`, `0` | `value = clamp(sen_value * scale + offset, min, max)`; `scale: -1` mirrors a part |
| `min`, `max` | none (`0`, `1` for animations) | Clamp after mapping |
| `default` | `0` | Sen value used while the entity publishes nothing for this pair (also at load) |
| `smoothing` | `0` | Seconds to (about 95 % of the way) reach a new value, hiding the update rate of the Sen data |

Not implemented yet: `spin` / `blurNode` (continuous rotors with a blur disc above a rate).

### 6.3 Driver (implemented)

`ArticulationDriver` (`scripts/models/articulation_driver.gd`), child `Articulations` of the model root:

* `setup()` resolves every entry once (bones, nodes, animation tracks). A missing name is a warning, printed once per
  model; the entry does nothing.
* `bind_proxy()` connects to the generated proxy's `articulatedParametersArray_changed` and applies the current value,
  so it costs nothing while the entity does not change its parts.
* `set_parameters()` takes the whole array (typed structs or their dictionaries). Attached parts (variant key 1) are
  ignored here (section 7). Pairs of the model absent from the array go back to their `default`; pairs of the data
  that the model does not bind are ignored.
* The pose is rebuilt only when a shown value changes: every driven bone and node back to its rest, then the
  animation entries, then the other motions in descriptor order. `_process` runs only while a value is smoothing or
  a rate is non-zero.
* `set_value(part, metric, value)` and `get_values()` serve tests and tools.

Example (the F-18 of the test, `f18.model.yaml`, abridged):

```yaml
irisModel: 1
file: F18C.glb
transform: { units: 1.0, forward: +X, up: +Y }
articulations:
  - { part: Rudder, metric: Azimuth, bones: [lf_rudder_jnt, rt_rudder_jnt], frame: local, axis: [0, 1, 0], min: -0.7854, max: 0.7854 }
  - { part: LeftAileron, metric: Elevation, bone: lf_aileron_outer_jnt, frame: model, axis: [0, 0, 1], scale: -1.0 }
  - { part: RightAileron, metric: Elevation, bone: rt_aileron_outer_jnt, frame: local, axis: [0, 0, 1], scale: -1.0 }
  # gear clips: time 0 = down; RPR Position 1 = extended -> value = 1 - Position; no data = down
  - { part: LandingGear, metric: Position, animation: FWheel, scale: -1.0, offset: 1.0, default: 1.0, smoothing: 1.0 }
  - { part: LandingGear, metric: Position, animation: RLWheel, scale: -1.0, offset: 1.0, default: 1.0, smoothing: 1.0 }
  - { part: LandingGear, metric: Position, animation: RRWheel, scale: -1.0, offset: 1.0, default: 1.0, smoothing: 1.0 }
  # RPR 2.0 has no canopy part: OtherExtendableParts, Position 0 closed .. 1 open
  - { part: OtherExtendableParts, metric: Position, motion: rotate, bone: lantern_jnt, frame: model, axis: [0, 0, 1], scale: 1.0472 }
```

Note on the data: `plane_recording` publishes `LandingGear` with the metric **Elevation** (-1.57 rad, plus its rate)
and launcher azimuths, not `Position`. Which elevation means "extended" depends on the simulation, so the F-18
descriptor does not bind it (the gear shows its default, down). To follow it, add entries such as
`{ part: LandingGear, metric: Elevation, animation: FWheel, scale: <+-0.6366>, offset: <0 or 1> }` once the
convention is known (section 17).

### 6.4 Animations

glTF animations are imported into an `AnimationPlayer`. Iris never plays them on its own clock unless a descriptor
says so; a later addition could bind them to other Sen attributes, e.g.:

```yaml
animations:
  - animation: rotor_idle
    loop: true
    when: { attribute: EngineSmokeOn, equals: true }   # not in version 1
```

---

## 7. Attached parts (stores)

The same array carries `AttachedPartsStruct` entries: `Station` (`StationEnum32`, e.g. `Fuselage_Station1` 512) and
`StoreType` (an RPR entity type).

* `stations` maps a station to an empty node of the glTF (the mount point; its orientation is the store's).
* `StoreType` is turned into a DIS code and goes through `entity_mappings.yaml` like any entity: the store gets the
  model mapped to it (`aim9` above), placed at the mount, with its own descriptor (transform, thermal, LODs).
* A store type of all zeros, or a station absent from the array, removes the store.
* A station not listed in `stations` is ignored (the report lists the stations the data used and the model lacks).

When a store is launched, the simulation usually removes it from the array and publishes a new entity (a munition):
Iris does nothing special, the two are independent.

---

## 8. Damage

`rpr.PhysicalEntity.DamageState` (`DamageStatusEnum32`: `NoDamage`, `SlightDamage`, `ModerateDamage`, `Destroyed`)
selects one entry of `damage`:

* `show`, `hide`: node names made visible or hidden (e.g. a wreck mesh authored in the same glTF).
* `effects`: effect kinds (section 9) switched on, at their `effects` points.
* `skin`: a skin (section 12) applied while in that state.

States without an entry keep the previous look; a model without `damage` looks the same in every state, but Iris
still adds fire and smoke at the model's centre when `Destroyed` (as the built-in visuals do), unless the descriptor
sets `damage: none`.

`FlamesPresent`, `SmokePlumePresent` and `EngineSmokeOn` switch the effects of the same names on, independently of
the damage state.

---

## 9. Lights and effect points

Iris owns the look of lights and effects (sprites, light sources, particles, heat), so they stay consistent and work
in the infrared views; the model only says **where**.

### 9.1 Lights

Each entry of `lights` puts a light at a node. `kind` is the RPR attribute that switches it:

| `kind` | Attribute (`rpr.Aircraft`, `rpr.GroundVehicle`... light flags) |
|---|---|
| `Navigation` | `NavigationLightsOn` |
| `AntiCollision` | `AntiCollisionLightsOn` |
| `Formation` | `FormationLightsOn` |
| `Landing` | `LandingLightsOn` |
| `Spot` | `SpotLightsOn` |
| `Interior` | `InteriorLightsOn` |
| `Head`, `Tail`, `Brake` | the ground vehicle light flags |
| `Running` | `RunningLightsOn` (surface vessels) |
| `Flash` | `FlashLightsOn` |
| `BlackOut` | `BlackOutLightsOn` |
| `Always` | always on |

Fields: `node`, `color`, `intensity`, `range` (0: sprite only, no light source; light sources are expensive, use them
for landing and spot lights), `angle` (spot cone, degrees; the node's −Z is the beam direction), `flash`
(`period`, `on` seconds, `phase`).

Lights reuse the airport-light sprites of godot_twin, so they keep their size at distance and show at night.

### 9.2 Effect points

`effects` places Iris' built-in effects:

| `kind` | Switched by | Look |
|---|---|---|
| `exhaust` | always (heat); flame while `AfterburnerOn` | heat plume in infrared, afterburner flame |
| `contrail` | `TrailingEffectsCode` | condensation trail |
| `smoke_small`, `smoke_large` | damage state, `SmokePlumePresent`, `EngineSmokeOn` | smoke column |
| `fire` | damage state, `FlamesPresent` | flames (and heat) |
| `dust` | ground vehicles moving (`TrailingEffectsCode`) | dust trail |
| `wake` | surface vessels moving | bow wave and wake on the ocean |

The node's −Z is the effect's direction (exhaust out of the nozzle).

---

## 10. Thermal signature

The infrared views (`scripts/sensors/infrared.gd`, `thermal_effect.gd`) draw entities from heat markers on
`Infrared.LAYER`, with a temperature 0 (cold) .. 1 (hot). For external models:

* `thermal.skin`: the heat of the whole model; Iris builds the marker meshes from the model's own meshes (same
  geometry, drawn only by thermal cameras).
* `thermal.nodes`: per-node heat overriding `skin` (canopy, engine bays, nozzles).
* `thermal.afterburner`: the heat of `exhaust` effects while `AfterburnerOn`.
* Without `thermal`, Iris uses the defaults of the built-in visuals for the entity's class.

Later, heat could follow the Sen data (engine power, speed): not in version 1.

---

## 11. Levels of detail

* `lods`: a list of glTF files with the camera distance (metres) from which each one is used. The first must have
  `distance: 0`. All LODs use the same descriptor: node names used by articulations, stations, lights and effects
  should exist in every LOD that needs them (a missing node in a far LOD only disables that motion there).
* `sprite: true` as the last LOD draws the entity as a point sprite beyond that distance (cheap, and visible as a dot
  far away, as a real aircraft is).
* Iris switches with Godot's visibility ranges (`visibility_range_begin/end`, with a fade margin), per view.
* Without `lods`, Godot's automatic mesh LOD (generated at import) is used where the runtime importer provides it.

---

## 12. Skins

* `skins.list`: named material overrides. Each targets a glTF material by name (`material`) and replaces its
  `albedo`, `normal`, `orm` (occlusion-roughness-metallic) textures or scalar values (`color`, `roughness`,
  `metallic`).
* `skins.default`: applied at load.
* The Sen-side **entity extension** (`iris.EntityExtension`, see `sen_interfaces.md`) is where a host picks a skin at
  run time: its skin field selects an entry of `skins.list` by name, and its offsets add to `transform`. This gives
  that object, already published and tracked by Iris, its first visible effect.
* Damage states can switch skins (section 8).

---

## 13. Loading at run time

**Implemented** as described, except: textures are not downsized (`textureLimit` is not read) and there is no
reload. Details of the implementation: `GLTFState.handle_binary_image = HANDLE_BINARY_IMAGE_MODE_EMBED_AS_UNCOMPRESSED`; owners set and
`PackedScene.pack` on the worker thread; mipmaps generated for the material textures; AnimationPlayers deactivated.
`IrisModelRegistry.threaded = false` loads on the calling thread (tests). The F-18 (50 MB glb, 8 textures) loads in
about 1-2 s off the main thread.

* **Importer**: `GLTFDocument.append_from_file()` into a `GLTFState`, then `generate_scene()`. This works in exported
  games: no editor, no `.import` files.
* **Once per model**: the generated scene is packed (`PackedScene.pack`) and cached by the registry; each entity
  instantiates the cached scene. Each LOD file is loaded once.
* **Off the main thread**: loading and parsing runs on a `WorkerThreadPool` task; only the scene instantiation happens
  on the main thread, so a large model does not stall the frame (the same concern as tile loading, see
  `performance.md`). The entity shows its fallback until then.
* **Textures**: runtime glTF textures are not compressed to GPU formats as editor imports are, so they take more video
  memory. Iris generates mipmaps; a descriptor field `textureLimit: 2048` (default) downsizes larger textures at load.
  Authors should keep textures at 2K or below.
* **Materials**: glTF PBR maps to `StandardMaterial3D` (base colour, metallic-roughness, normal, occlusion, emissive,
  alpha modes, double-sided). Extensions the Godot importer supports (e.g. `KHR_texture_transform`,
  `KHR_materials_emissive_strength`) work; others are ignored with a warning. Iris adds nothing to the materials
  except skins and the thermal markers.
* **Shadows**: the model casts shadows like built-in visuals, limited to LOD 0 and 1.
* **Failures**: a missing file, a glTF that does not parse or a descriptor that does not validate disables that model
  (the entity keeps its fallback) with an error naming the file and the reason; Iris keeps running.
* **Reload**: `IrisControl` (or the debug panel) could offer a reload of the model folders without restarting, which
  speeds up authoring: entities using a reloaded model rebuild their visual. Optional for version 1.

---

## 14. Checking a model

Authors have no editor, so Iris needs a mode that tells them what is wrong:

```
Iris -- --check-model config/models/f18
```

Prints and exits:

* descriptor errors (unknown fields, wrong types, unknown enumerator names, an unsupported `irisModel` version);
* glTF errors and importer warnings;
* every node, animation and material name the descriptor uses that the glTF lacks, per LOD;
* the model's size in metres along forward, right and up after `transform` (a 1700 m aircraft means wrong `units`);
* triangle and texture counts per LOD, with warnings above budget (e.g. 100k triangles at LOD 0, 4K textures).

With a window (`--check-model ... --view`) it also shows the model on a turntable, with the reference point, the body
axes, the mount points, light and effect points, and sliders for every articulation, the damage state and the light
flags. That way an author can confirm the setup without a Sen simulation running.

---

## 15. Code changes

| Where | Change | State |
|---|---|---|
| `types/stl/iris/iris.stl`, `sen_types/iris/iris.gd` | `IrisControl.modelsPath : string [static]` (regenerated with `tools/gen_types.sh`) | done |
| `scripts/iris_config.gd` | `models_dir` from `modelsPath` | done |
| `scripts/iris/iris_sen_control.gd` | publishes `modelsPath` | done |
| `scripts/models/iris_model_registry.gd` | Scans the folder, parses descriptors, loads glTF (threaded, cached), builds instances | done |
| `scripts/models/iris_model_definition.gd` | Parsed descriptor; enumerator names resolved through the generated RPR enums (`SenRprEnumerationsV20`) | done |
| `scripts/models/articulation_driver.gd` | Section 6 | done |
| `scripts/entities/base_entity_manager.gd` | `_create_visual` asks the registry first; swaps the visual when an async load ends; binds the driver | done (attached parts: no) |
| `scripts/entities/sen_entity.gd` | `articulations` (the driver) | done |
| `tests/test_models.gd`, CI (`build.yml`, `run_tests.sh` with `modelsPath: ""`) | Headless test: descriptor, placement, every motion, Sen end to end; the external `f18` when present | done |
| `scripts/models/model_lights.gd`, `model_effects.gd` | Sections 8-9 | to do |
| `infrared.gd` | Thermal markers for external models (section 10), rebuilt when the visual is swapped | to do |
| `iris_config.gd` | `modelDirs` and `--check-model` | to do |
| `iris_sen_control.gd` | Entity extension skin and offsets (section 12) | to do |
| `tools/ci/package.sh` | an example model under a free licence, **outside** the release (a separate download), as a template | to do |

---

## 16. Authoring guide (summary for model authors)

1. Export glTF 2.0 binary (`.glb`) from your tool, Y up, model facing +Z (the glTF default), in metres. In Blender:
   *File > Export > glTF 2.0*, "+Y Up" on, apply modifiers.
2. Name every node you want Iris to move, and put the pivot of each moving part on its hinge (the node's origin is the
   pivot). Hinge axes along the node's local axes make the `axis` fields simple.
3. Add empty nodes for mount points, lights and effects; point their −Z where the store, beam or exhaust should point.
4. For complex motions (gear, doors), author an animation from retracted (time 0) to extended (end) and use
   `animation` in the descriptor.
5. Keep LOD 0 under ~100k triangles and textures at 2K or below.
6. Write `model.yaml` (or `<name>.model.yaml` next to the glb) in the folder `modelsPath` points at. Until
   `--check-model` exists, start Iris and read its log: descriptor errors, missing nodes, bones and animations are
   reported there (`IrisModelRegistry: ...`).
7. Map your DIS entity types to the model's name in `entity_mappings.yaml`.

---

## 17. Open questions

* **Reference point convention**: Iris uses the glTF origin when `origin` is absent (implemented); a check view
  should show the difference with the bounding-box centre.
* **Gear and other parts in the data**: the replayed simulation sends `LandingGear` as `Elevation` (radians) rather
  than `Position` 0..1; the descriptor can map either, but the sign convention has to come from the simulation.
* **Normalized Position values**: RPR does not define 0..1 for gear and doors; simulations differ. The `scale`/
  `offset` mapping covers it, but a model library shared between simulations may need per-mapping overrides in
  `entity_mappings.yaml` (e.g. `articulationScale`).
* **Ground clamping**: ground vehicles may need their wheels on the terrain (HAT under each wheel); out of scope here,
  but `stations`-like contact points in the descriptor would allow it later.
* **Licences**: models from third parties often forbid redistribution; Iris never bundles user models, and
  `license` is informational only.
