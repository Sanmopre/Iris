---
hide:
  - navigation
---

# Iris

**Iris is an image generator (IG) for simulators**, built on [Godot 4.7](https://godotengine.org) and driven over
[Sen](https://github.com/airbus/sen), Airbus' publish/subscribe middleware. A simulation (the *host*) publishes
entities, views and requests on Sen buses. Iris draws them over real-world 3D terrain, with a physically based sky,
clouds, ocean, weather and effects, and answers the host's terrain queries. The images go to the screen, to
simulated sensors (night vision, infrared, a full electro-optical camera model) or out over the network as live
video.

![Iris over southern Spain: 3D Tiles terrain, volumetric clouds, physically based sky](images/eo_off.jpg)

It runs on **Windows x64** and **Linux x86_64**, as a self-contained folder: the executable, its configuration
folder and the libraries it needs. You don't need a Godot editor to run it.

## What Iris does

<div class="grid cards" markdown>

-   :material-earth: **Real-world terrain**

    ---

    3D Tiles tilesets (photogrammetry, CDB exports, city models) placed precisely on the WGS84 globe, with a
    floating origin that keeps millimetre precision anywhere on Earth.

    [:octicons-arrow-right-24: World, sky and weather](features/world.md)

-   :material-airplane: **Entities from Sen**

    ---

    Every RPR `BaseEntity` the host publishes: dead-reckoned and smoothed with a port of Sen's own dead reckoner,
    drawn with external glTF models with moving parts, labelled, and followed by cameras without jitter.

    [:octicons-arrow-right-24: Entities](features/entities.md) · [:octicons-arrow-right-24: Models](features/models.md)

-   :material-fire: **Effects**

    ---

    Afterburners, rocket motors, contrails, dust, smoke columns, fires, flares and chaff, and explosions from
    `munitionDetonation` events (air, ground and water bursts).

    [:octicons-arrow-right-24: Effects](features/effects.md)

-   :material-monitor-multiple: **Host views**

    ---

    The host defines cameras on Sen (`iris.FreeView`, `AttachView`, `GimbalView`): free, attached to an entity, on a gimbal that tracks, with exact
    CIGI-style frustums, pixel replication and mirroring, laid out on screen by the host.

    [:octicons-arrow-right-24: Host views](features/views.md)

-   :material-weather-partly-cloudy: **Sky, clouds and sea**

    ---

    Physically based atmosphere for any date and time, real sun, moon and stars, volumetric clouds, rain, hail and
    snow, FFT ocean waves with breaking shore waves, glowing airport lights.

    [:octicons-arrow-right-24: World](features/world.md)

-   :material-camera-iris: **Sensors**

    ---

    Night vision and a plausible infrared image (white or black hot), and a complete **EO camera simulation**:
    sensor, zoom lens, haze, turbulence, sun glare, noise, AGC and video artifacts.

    [:octicons-arrow-right-24: Sensors](features/sensors.md) · [:octicons-arrow-right-24: EO camera](features/eo-camera.md)

-   :material-broadcast: **Live video streaming**

    ---

    The window, the free camera or any view as H.264 / HEVC / AV1 over SRT, UDP multicast, RTP, RTSP, RTMP or
    WebRTC, or recorded to a file. Encoded on the GPU's hardware encoder, with per-frame metadata.

    [:octicons-arrow-right-24: Video streaming](features/streaming.md)

-   :material-car-multiple: **Road traffic**

    ---

    Optional visual-only cars and pedestrians on the tileset's roads, simulated by SUMO inside a circle you choose.

    [:octicons-arrow-right-24: Road traffic](features/traffic.md)

-   :material-lan-connect: **A Sen interface**

    ---

    Control, display layout, status, HAT/HOT requests, EO cameras and video streams, all as Sen objects a host can
    read and write.

    [:octicons-arrow-right-24: Sen interface](sen/index.md)

</div>

## Where to start

| You want to | Read |
|---|---|
| Run Iris on a machine | [Install a release](getting-started/install.md), then [First run](getting-started/running.md) |
| Drive Iris from your simulation | [Sen interface](sen/index.md) and [Writing a host](sen/hosts.md) |
| Configure terrain, models, quality, layout | [Configuration](configuration/index.md) |
| Stream Iris' images to another machine | [Video streaming](features/streaming.md) |
| Work on Iris itself | [Build from source](getting-started/build.md) and [Development](development/index.md) |

## How it fits together

```mermaid
flowchart LR
    host["Host simulation<br/>(flight model, CGF, replay...)"]
    subgraph sen["Sen buses"]
        result["ig.result<br/>RPR entities, munition events"]
        env["ig.env<br/>views, sensor views"]
        control["iris.control<br/>control, display, status,<br/>request_manager, eo_*, stream_*"]
    end
    subgraph iris["Iris (Godot 4.7)"]
        ents["Entities, models, effects"]
        views["Views and sensors"]
        world["Terrain, sky, clouds, sea"]
        out["Screen / video streams"]
    end
    host --> result & env
    host <--> control
    result --> ents
    env --> views
    control <--> iris
    ents & world --> views --> out
```

Iris is built from three Godot addons, each in its own repository and included as a git submodule:

| Addon | Repository | What it gives Iris |
|---|---|---|
| `cesium_godot` | [godot_twin](https://github.com/Sanmopre/godot_twin) | 3D Tiles, georeference and floating origin, atmosphere, clouds, weather, ocean, airport lights, multi-view cameras, terrain ray queries; optional road traffic (`twin_traffic`) |
| `godot_sen` | [sen-gdscript](https://github.com/Sanmopre/sen-gdscript) | The Sen bridge: the `Sen` autoload, subscriptions, publishing objects from GDScript, the type generator |
| `godot_streaming` | [godot_streaming](https://github.com/Sanmopre/godot_streaming) | Live video streaming and recording with FFmpeg (optional) |

The EO camera module (`project/addons/iris_eo`) is part of Iris itself.
