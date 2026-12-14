# Install a release

Releases are on the [GitHub Releases page](https://github.com/Sanmopre/Iris/releases). Every release has two
archives:

| Archive | Platform |
|---|---|
| `Iris-<version>-windows-x64.zip` | Windows 10/11, x64 |
| `Iris-<version>-linux-x64.tar.gz` | Linux x86_64, glibc 2.35 or newer (built on Ubuntu 22.04) |

Unpack it anywhere. The folder is self-contained:

```
Iris-<version>-windows-x64/
  Iris.exe                  the executable (Linux: Iris.x86_64)
  Iris.pck                  the game data
  *.dll / *.so              Godot extensions and their libraries: cesium_godot, godot_sen and the Sen runtime,
                            twin_traffic and SUMO (road traffic), godot_streaming and FFmpeg (video streaming)
  config/                   the configuration Iris reads at start (YAML)
  licenses/                 licences of everything included
```

## Requirements

| | Minimum | Reference machine |
|---|---|---|
| GPU | A Vulkan or Direct3D 12 GPU (Iris uses Godot's Forward+ renderer) | NVIDIA RTX 2080 Ti |
| Driver | A current vendor driver; on Linux a Vulkan driver (Mesa or NVIDIA) | |
| Windows runtime | Microsoft Visual C++ 2015-2022 x64 redistributable | |

On the reference machine Iris renders 1080p in about 11-12 ms a frame (85 fps) over the test area with its full
visual settings (see [Performance](../development/performance.md)).

Hardware video encoding (for [streaming](../features/streaming.md)) uses NVENC on NVIDIA, Quick Sync on Intel, AMF on
AMD and VAAPI on Linux when they are there; otherwise a software encoder takes over.

## Next

[First run](running.md): set the tileset and models folder in `config/sen_configuration.yaml` and start a Sen
producer.
