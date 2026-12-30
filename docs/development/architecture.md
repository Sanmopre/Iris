# Architecture

## Repository

```
Iris/
  project/                    the Godot 4.7.2 project
    main.tscn                 the scene Iris runs
    config/                   the default configuration (YAML)
    scripts/                  Iris' GDScript
      entities/               BaseEntityManager, what entities look like (EntityVisuals), explosions (EntityDetonations), SenEntity,
                              the dead reckoner, effects/, vehicles/, people/, rotors/ (RotorDriver turns the blades, RotorBlades finds and
                              blurs them, RotorWash raises dust, WaterWash marks the water), ships/ (ShipDriver decides height and rotation, ShipMotion floats the hull, ShipSpray at the bow)
      ig/                     IgViewManager, IgView, the sensor-view shader
      iris/                   the Sen objects (IrisSenControl, status, global settings), the glue to the
                              sensors' cameras (IrisSensorHost: IrisEo, IrisIr), gimbals, streaming and their Sen adapters
      models/                 external models: registry, descriptor, articulation driver
      requests/               HAT/HOT service and the RequestManager
      ui/                     debug panel (DebugPanel: the window; Debug*Pages: its pages; DebugEditors: their lines), quit dialog, loading screen, orbit camera, entity views
      iris_config.gd          the IrisConfig autoload
      iris_nodes.gd           finds the scene's parts by class (IrisNodes)
      iris_order.gd           the order in which the parts work in a frame (IrisOrder)
    addons/
      iris_world/             sky, clouds, night lights, weather, sea, rivers (Iris' own)
      iris_sensor/            what the EO and infrared cameras share: SensorCamera, SensorEffect
      iris_eo/, iris_ir/, iris_gimbal/   the EO camera, infrared and gimbal modules (Iris' own)
      cesium_godot, godot_sen, godot_streaming   linked from the submodules
    types/                    Sen type sources: fom/ (RPR, NETN, Link 16), stl/ig_interface, stl/iris
    sen_types/                GDScript generated from types/ (tools/gen_types.sh)
    tests/                    Godot tests, probes and benchmarks
  submodules/                 godot_twin, sen_gdscript, godot_streaming, talos-style
  tools/                      link_addons.py, gen_types.sh, ci/ (CI scripts)
  docs/                       this site
```

## The scene

`main.tscn` holds every part of Iris as a node. Most nodes find what they need by type (`IrisNodes`), so the scene wires very
little by hand.

| Node | Script / class | Role |
|---|---|---|
| `WorldEnvironment`, `Sun`, `Moon` | | Environment and the two celestial lights |
| `CelestialClock`, `CelestialLights`, `Atmosphere`, `VolumetricClouds`, `Ocean` | iris_world ([how it works](world-rendering.md)) | Date and time, sun and moon, sky, clouds, sea |
| `IrisEnvironment` | `iris/iris_environment.gd` | The weather and the time of a host, applied to the nodes above |
| `CesiumGeoreference` / `LocalTileset` | cesium_godot | The globe and the terrain tileset |
| `GeoCamera` | cesium_godot | The free camera; it carries the floating origin |
| `BaseEntityManager` | `entities/base_entity_manager.gd` | Entities, models, effects, explosions |
| `EntityBehaviour`, `GroundVehicleDriver` | `entities/entity_behaviour.gd`, `entities/vehicles/` | What an entity does by itself: wheels, springs, lamps |
| `IgViewManager` | `ig/ig_view_manager.gd` | Host views and their layout |
| `HatHotService`, `IgRequestManager` | `requests/` | Terrain queries and the `request_manager` Sen object |
| `CollisionRequests`, `CollisionService` | `requests/` (made by `IgRequestManager`) | Collision detection for the host's requests |
| `IrisIr` | `iris/iris_ir.gd` | Infrared cameras (an `IrisSensorHost`) |
| `IrisEo` | `iris/iris_eo.gd` | EO cameras (an `IrisSensorHost`) |
| `IrisStreaming` | `iris/iris_streaming.gd` | Video streams (optional module) |
| `IrisSenControl` | `iris/iris_sen_control.gd` | `control`, `display`, `status`, entity extensions |
| `EntityOrbitCamera` | `ui/entity_orbit_camera.gd` | The orbit camera (F) |
| `DebugPanel`, `QuitDialog`, `LoadingScreen` | `ui/` | Operator UI |

Two autoloads come first: **`IrisConfig`** (finds and reads the configuration, sets the tileset on every tileset
node as it enters the tree) and **`Sen`** (sen-gdscript: starts the Sen kernel with `boot.yaml`, runs the
subscriptions).

## A frame

Godot processes nodes by priority (lower first). Iris orders them so that everything a camera sees is where it is
drawn this frame:

| Priority | Who | What |
|---|---|---|
| -2000 | `IrisChannels` | With [several computers](../features/multi-channel.md): the frame's time; a channel waits for the main computer's state |
| 40 | `IgViewManager` | The floating origin follows the main host view |
| 45 | `EntityOrbitCamera` | Takes the entities' dead-reckoned situation for this frame, moves the free camera |
| 50 | `GeoViews` (cesium_godot) | Moves the origin, then calls its placers: entities (`place_on_origin`), then the views attached to them |
| 51 | `IrisChannels` | The main computer sends the state of this frame |
| 60 | `BaseEntityManager` | Entity bookkeeping (placement itself happens in the GeoViews step) |
| 61-62 | Entity effects, flares, trails, explosions; `CollisionRequests` | Anchored to the entities placed this frame |
| 900 | `IrisEo`, `IrisIr` | Scene inputs for the EO and infrared cameras (sun, exposure, height, heat) |
| 1000 | EO and infrared sensors | Per-camera state |
| 1<<30 | godot_streaming's helper | Captures due streams after everything else moved |

With several computers, `IrisChannels` then waits in `RenderingServer.frame_pre_draw` until all are ready. New code keeps the
computers alike by two rules: what moves by itself takes its time from `IrisTime.now()` (in a shader: `IrisTime.shader_time()` as a uniform instead of `TIME`)
and its random numbers from a seed that is the same everywhere; what a host or the panel changes is an exported property of a
node in `IrisChannels.SHARED`, or is added to its `state` (`tests/test_shared_settings.gd` fails when a new setting is in neither).

Rendering then draws every viewport (the window, the host views, the free camera's stream viewport) from the same
world.

## Optional modules

The EO, infrared, gimbal and streaming modules are reached only through `load()`, `ClassDB` and engine singletons, never by
class name in scripts that always run. Removing their addon folder (or not building them) leaves Iris working: the
glue nodes (`IrisEo`, `IrisIr`, `IrisGimbal`, `IrisStreaming`) check `available()` and do nothing.

## Sen in GDScript

sen-gdscript gives GDScript the Sen kernel: subscriptions with queries, typed proxies of remote objects generated
from the type sources, and **publishing objects from GDScript** (`SenLocalObjectBase` subclasses of the generated
`*Base` classes, with `property_set_remotely` signals for host writes). Iris' Sen objects are all GDScript: there is
no compiled Iris package.
