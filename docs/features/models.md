# External 3D models

Iris comes with road vehicles ([Cars, vans, lorries and buses](vehicles.md)) and people ([People](people.md)). For everything else you give it a folder of **glTF 2.0** models, each with a small **YAML descriptor** that tells
Iris how to place it and which parts Sen moves. Models load at run time: no Godot editor, no import step, no rebuild.

```
DIS type "1:2:225:1:9:1:1" --entity_mappings.yaml--> model "f18" --models folder--> f18/model.yaml --file:--> f18.glb
DIS type "1:2:225:1:3:3:0" --entity_mappings.yaml--> model "f16" (any F-16: "1:2:225:1:3:0:0") --> f16/model.yaml --> f16.glb
```

## From DIS type to model

`entity_mappings.yaml` maps DIS entity types (`kind:domain:country:category:subcategory:specific:extra`) to model
names:

```yaml
entityMappings:
  - disCodeList: ["1:2:225:1:9:1:1"]
    model: f18
  # F-16 Fighting Falcon (subcategory 3), any version: the zeroed code matches every specific and extra
  - disCodeList: ["1:2:225:1:3:0:0", "1:2:225:1:3:1:4"]
    model: f16
  - disCodeList: ["8:2:225:2:1:0:0"]
    model: flare
```

An entity whose exact code is not listed tries the same code with its trailing fields zeroed (extra, then specific,
subcategory, category), so a zeroed code works as a wildcard for a whole family.

The shipped `entity_mappings.yaml` also maps civilian land vehicles (country 0, SISO-REF-010) to car models of
those names that come with Iris: cars by body style, buses, lorries, police, ambulance and taxi
([which vehicle is shown](vehicles.md#which-vehicle-is-shown)).

`model` is a free string (`iris.EntityMapping.model`): name your models whatever you like (`my_tanker`,
`f18_low_vis`, ...) and map DIS codes to those names; there is no fixed list. The name is looked up in the models
folder (below), then among the models and groups of models that come with Iris (`project/models`), then among its built-in visuals (`flare`). An entity whose model name matches nothing shows its
placeholder.

## The models folder

`modelsPath` in `sen_configuration.yaml` (absolute, or relative to the configuration folder; default `models/` in
it):

```
<modelsPath>/
  f18/                one folder per model: the model name is the folder name
    model.yaml        the descriptor
    f18.glb           any glb/gltf the descriptor names in `file`
    README.md, preview.png, ...   anything else is ignored
  sedan/
    model.yaml
    sedan.glb
  a400m.model.yaml    or a descriptor file: the model name is the file name
```

`name:` in a descriptor overrides the name. Paths in a descriptor are relative to its folder.

## The descriptor

```yaml
irisModel: 1                 # descriptor format version
description: "F/A-18C Hornet"
file: f18.glb                # required
preload: false               # true: load at start instead of on first use
transform:                   # glTF scene -> entity body frame (-Z forward, +X right, +Y up)
  units: 1.0                 # metres per glTF unit
  scale: 1.0
  forward: +X                # the model's nose and up, in glTF axes (glTF convention: +Z, +Y)
  up: +Y
  origin: [0, 0, 0]          # the entity reference point, model axes, metres
  rotation: [0, 0, 0]        # extra yaw, pitch, roll, degrees
articulations:               # RPR ArticulatedParametersArray -> parts of the model
  - { part: Rudder, metric: Azimuth, bones: [lf_rudder_jnt, rt_rudder_jnt], frame: local, axis: [0, 1, 0], min: -0.7854, max: 0.7854 }
  - { part: LeftAileron, metric: Elevation, bone: lf_aileron_outer_jnt, frame: model, axis: [0, 0, 1], scale: -1.0 }
  - { part: LandingGear, metric: Position, animation: FWheel, scale: -1.0, offset: 1.0, default: 1.0, smoothing: 1.0 }
  - { part: OtherExtendableParts, metric: Position, motion: rotate, bone: lantern_jnt, frame: model, axis: [0, 0, 1], scale: 1.0472 }
rotors:                      # what turns by itself (see Rotors and propellers)
  - { kind: propeller, node: prop, rpm: 2400 }
hull:                        # a ship's hull (see Ships on the water)
  waterline: 0
effects:                     # where Iris' built-in effects go (see Effects)
  - { kind: exhaust, bone: turbine_jnt, offset: 0.65, size: 0.48 }
lights:                      # where its lamps are (see Lights)
  - { kind: navigation_left, position: [0.4, 0.1, -5.7] }
```

### Articulated parts

Each articulation binds one (part, metric) pair of the entity's `articulatedParametersArray` to one motion:

| Field | Default | Meaning |
|---|---|---|
| `part`, `metric` | required | `ArticulatedPartsTypeEnum32` / `ArticulatedTypeMetricEnum32` name (case and `_` ignored) or number. A rate metric (`AzimuthRate`...) is integrated into the entry of its value metric |
| `node` / `nodes` / `bone` / `bones` | | Skeleton bones or nodes to move, looked up by name anywhere in the glTF (`a/b`: node path) |
| `animation` | | A glTF animation scrubbed at `value × length` (value clamped to 0..1): landing gear, doors |
| `motion` | from the fields | `rotate` (angles), `translate` (lengths), `scale`, `animation` |
| `axis`, `frame` | by metric, `parent` | Axis of the motion in the target's `parent` frame, its own (`local`) axes, or the glTF scene's (`model`) axes. Defaults: Azimuth about up, Elevation about right, Rotation about forward; X/Y/Z along forward/right/down |
| `scale`, `offset`, `min`, `max` | 1, 0, none | `value = clamp(sen_value × scale + offset, min, max)` (radians for angles) |
| `default` | 0 | Value while the entity publishes nothing for the pair |
| `smoothing` | 0 | Seconds to reach a new value: fast at first, then slower |
| `travel` | 0 | Seconds from `min` to `max` at a steady speed, as a motor moves landing gear and flaps. It replaces `smoothing` |

The `ArticulationDriver` (child `Articulations` of the model) listens to the entity's `articulatedParametersArray`
and rebuilds the pose only when a value changes.

### Rotors

`rotors` says which nodes or bones are rotors and propellers. They turn with the engine, blur when they are fast, and raise dust, snow and
spray: [Rotors and propellers](rotors.md).

### Hulls

`hull` says how a ship lies in the water, for what its shape does not tell: [Ships on the water](ships.md#how-it-floats).

### Effect points

`effects` places the [built-in effects](effects.md) on the model:

| `kind` | Used for |
|---|---|
| `exhaust` | Afterburner flame, rocket motor flame and smoke, engine smoke, the hot plume in infrared |
| `contrail` | Condensation trails (else the exhaust points) |
| `vortex` | Where the wings draw threads of [vapour](vapour.md) in hard turns (`size`: their width at birth, metres; else the wing tips) |
| `smoke_small`, `smoke_large` | Smoke columns |
| `fire` | Flames |
| `dust` | Dust trail of ground vehicles |
| `wheel_spray` | Spray behind the wheels of ground vehicles and aircraft on wet ground (`size`: width, metres) |
| `wake` | The [trail](ships.md#the-trail) a ship leaves on the sea (`size`: the waterline beam, metres) |

Where: `node`, `bone`, or `position` (`[x, y, z]` in the axes and units of the glb: `transform` moves it with the model); `direction` (default: the
node's −Z), `offset` (metres along the direction), `size`. Without `effects`, Iris puts an exhaust at the tail of
aircraft and munitions, smoke and fire at the centre, dust and spray at the rear bottom of vehicles (spray below the middle of aircraft) and, on surface vessels, a wake at the centre (beam: a sixth
of the length).

### Lights

`lights` places the lamps of [Aircraft lights](effects.md#aircraft-lights), as many of each kind as you like:

| `kind` | Switched by |
|---|---|
| `navigation_left`, `navigation_right`, `navigation_tail` | `navigationLightsOn` |
| `beacon` (red, flashes), `strobe` (white, double flash) | `antiCollisionLightsOn` |
| `formation` (a strip, 0.8 m long) | `formationLightsOn` |
| `landing` (a beam) | `landingLightsOn` |

Where: `node`, `bone` or `position`, `direction` and `offset`, as for effect points; `direction` is where the lamp shines (default: that
of its kind). `color` (`[r, g, b]`, 0 to 1) and `intensity` (candela) replace those of the kind. On an aircraft, a kind that
the descriptor does not place gets its usual lamps; other platforms have only the lamps placed here.

## Loading

The glTF loads with Godot's `GLTFDocument` on a worker thread the first time an entity needs it (`preload: true`: at
start), is cached, and replaces the entity's fallback visual when ready. Descriptor errors, a missing file or a glTF
that does not load leave the entity on its fallback, with an error in the log. Missing node, bone or animation names
are warnings.

## Authoring tips

- Export glTF 2.0 binary (`.glb`) in metres.
- Put each moving part's pivot on its hinge.
- For multi-part motions (gear), author one animation from time 0 to the end and bind it with `animation`.
- Keep the model under about 100k triangles (Iris makes the simpler versions for the distance itself) and textures at 2K or below: textures are not GPU-compressed at run
  time.

## Not implemented yet

Attached parts (stores), damage states beyond their effects, a thermal signature from the model (the
infrared heat shape stays the generic one), levels of detail, skins.
