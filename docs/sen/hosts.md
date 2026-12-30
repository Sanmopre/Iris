# Writing a host

A *host* is any program that publishes on Sen what Iris should show: a flight simulator, a computer-generated forces
tool, a recording replay, a test script. This page is the checklist for driving Iris from one.

## 1. Join the same Sen network

Iris loads Sen's `ether` transport (`config/boot.yaml`). Load it in the host too; on one machine or one LAN they find
each other with no further setup.

Then find Iris' `control` object (`iris.IrisControl` on `iris.control`) and check its `interfaceVersion`: the major
must be the one the host was written for ([Interface versions](interface-changelog.md)).

## 2. Publish entities

Publish RPR FOM objects (any class derived from `rpr.BaseEntity`: `rpr.Aircraft`, `rpr.GroundVehicle`,
`rpr.SurfaceVessel`, `rpr.Human` ([People](../features/people.md)), `rpr.Munition`, `rpr.Expendables`...) on **`ig.result`**. Iris needs:

| Attribute | Why |
|---|---|
| `spatial` | Where the entity is. Any RPR spatial variant; its algorithm is the dead reckoning Iris applies between updates, so publish velocities (and accelerations) for smooth motion at low update rates |
| `entityType` | The DIS type, to pick a model ([External models](../features/models.md)) |
| `marking` | The label (else the object name) |

Optional: `articulatedParametersArray` for moving parts, and the appearance attributes that switch
[effects](../features/effects.md) (`afterburnerOn`, `trailingEffectsCode`, `damageState`...) and turn rotors and propellers (`powerPlantOn`).
Road vehicles turn their wheels, brake and lean by themselves; lamps, indicators and doors are switched by
[attributes of `rpr.GroundVehicle`](../features/vehicles.md#what-the-host-switches).

For explosions, publish a `base.MunitionEventSource` object on `ig.result` and emit `munitionDetonation` events.

## 3. Define views (optional)

Without views, Iris shows its free camera. To decide what Iris shows, publish view objects on **`ig.env`**:
`iris.FreeView`, `iris.AttachView` (attached to an entity) or `iris.GimbalView` (a gimbal on an entity, aimed by a
function: angles, a point, an entity to track... or a joystick), with exact frustums. Give a view a sensor by
publishing an `iris.ElectroOpticSensor` or `iris.InfraredSensor` on `ig.env` and naming it in the view's
`sensorObject` ([Host views](../features/views.md)). Lay them out by writing `display.viewports`
([Display and views](../configuration/display.md)).

## 4. Use Iris' objects (optional)

On `iris.control`:

- **`control`**: read `availableCameras` and `availableEntities`; change quality and window settings
  (`globalConfiguration`), dead reckoning; add or remove queries.
- **`status`**: watch Iris' frame rate, frame times and memory.
- **`request_manager`**: ask for terrain heights ([Terrain queries](../features/terrain-queries.md)).
- **`airport_manager`**: ask for airports and runways, and where an aircraft starts on a runway or on its final
  approach ([Airports](../features/airports.md)).
- **`<view>_feedback`**: what Iris does with each view: why it does not render yet, its sensor's and gimbal's state
  ([Host views](../features/views.md#feedback)).
- **`stream_<view>`**: stream each view over the network ([Video streaming](../features/streaming.md#sen-control)).

To use them from C++, generate the `iris` and `ig_interface` packages from `project/types/stl` with Sen's code
generator, as for any STL package.

```mermaid
sequenceDiagram
    participant H as Host
    participant S as Sen (ether)
    participant I as Iris
    H->>S: publish rpr.Aircraft "F-18_1" on ig.result
    S->>I: object added (SELECT rpr.BaseEntity FROM ig.result)
    I-->>S: control.availableEntities += F-18_1
    H->>S: publish iris.AttachView "camera_1" (entity F-18_1, sensorObject eo_1) on ig.env
    H->>S: publish iris.ElectroOpticSensor "eo_1" on ig.env
    S->>I: view and sensor added
    I-->>S: control.availableCameras += camera_1; camera_1_feedback, stream_camera_1
    H->>S: stream_camera_1.url = "udp://239.0.0.1:5000"; enabled = true
    S->>I: remote set
    I-->>S: stream_camera_1.status (running, connected, encoder...)
    loop every update
        H->>S: F-18_1.spatial (position, velocity, orientation)
        S->>I: Iris dead-reckons and smooths between updates
    end
```

## Examples

- **`project/tests/test_iris_interface.gd`**: acts as a host from GDScript, in the same process: publishes an
  entity, views and a sensor, calls every method of `control`, writes every writable property and checks that Iris applied
  it.
- **Recordings**: Sen's `cli_run` with the `replayer` component replays a recorded bus (`tests\replay_a400.bat`, a local launcher: see [Running](../getting-started/running.md)).
