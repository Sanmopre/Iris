# Install a release

Releases are on the [GitHub Releases page](https://github.com/Sanmopre/Iris/releases). Every release has an
installer and an archive per platform:

| File | Platform |
|---|---|
| `Iris-<version>-windows-x64-setup.exe` | Windows 10/11, x64: installer |
| `Iris-<version>-windows-x64.zip` | Windows 10/11, x64: unpack and run |
| `iris_<version>_amd64.deb` | Ubuntu 22.04 or newer, Debian 12: package |
| `Iris-<version>-linux-x64.tar.gz` | Linux x86_64, glibc 2.35 or newer: unpack and run |

## Windows installer

Run `Iris-<version>-windows-x64-setup.exe`. It asks whether to install for all users (administrator:
`C:\Program Files\Iris`, and a Windows Firewall rule so hosts on other PCs reach Iris over Sen) or for the current
user only (`%LOCALAPPDATA%\Programs\Iris`, no administrator; Windows asks about the firewall at the first start).
The Start menu gets **Iris**, **Check the configuration**, **Configuration folder**, **Logs and crash reports**, the
**Interface Control Document** and the documentation.

- The configuration is `config\` next to `Iris.exe`, writable by the users. An upgrade keeps it as it is; the
  release's own configuration is in `config.default\` to compare with. Uninstalling leaves `config\`.
- Silent: `Iris-<version>-windows-x64-setup.exe /VERYSILENT [/CURRENTUSER] [/DIR=D:\Iris] [/TASKS="firewall"]`.

## Debian / Ubuntu package

```console
sudo apt install ./iris_<version>_amd64.deb
iris                                    # or Iris from the applications menu
iris --headless --check-config          # check /etc/iris
```

Iris goes to `/opt/iris`, its configuration to `/etc/iris` (`/opt/iris/config` points there). An upgrade keeps the
changes made in `/etc/iris` (dpkg asks about files the release changed too). `sudo apt remove iris` uninstalls it.

## Archives

Unpack anywhere. The folder is self-contained:

```
Iris-<version>-windows-x64/
  Iris.exe                  the executable (Linux: Iris.x86_64); Iris.console.exe prints to the console
  Iris.pck                  the game data
  *.dll / *.so              Godot extensions and their libraries: cesium_godot, godot_sen and the Sen runtime,
                            godot_streaming and FFmpeg (video streaming), and on Windows the Microsoft C++ runtime
  config/                   the configuration Iris reads at start (YAML)
  docs/Iris_Sen_ICD.pdf     the Sen Interface Control Document
  licenses/                 licences of everything included
```

## Requirements

| | Minimum | Reference machine |
|---|---|---|
| GPU | A Vulkan or Direct3D 12 GPU (Iris uses Godot's Forward+ renderer) | NVIDIA RTX 2080 Ti |
| Driver | A current vendor driver; on Linux a Vulkan driver (Mesa or NVIDIA) | |
| Windows runtime | Included (the Microsoft C++ runtime next to `Iris.exe`) | |

On the reference machine Iris renders 1080p in about 11-12 ms a frame (85 fps) over the test area with its full
visual settings (see [Performance](../development/performance.md)).

Hardware video encoding (for [streaming](../features/streaming.md)) uses NVENC on NVIDIA, Quick Sync on Intel, AMF on
AMD and VAAPI on Linux when they are there; otherwise a software encoder takes over.

## Next

The [Operator manual](operator-manual.md) for running Iris on a site; [First run](running.md): set the tileset and models folder in `config/sen_configuration.yaml` and start a Sen
producer.
