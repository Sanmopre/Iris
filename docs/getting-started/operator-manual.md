# Operator manual

What a site needs to install, configure, run and look after Iris. Integrators writing a host also need the
[Sen interface](../sen/index.md) and its [Interface Control Document](../Iris_Sen_ICD.pdf) (PDF).

## Install and upgrade

Use the installer of the platform ([Install a release](install.md)): `Iris-<version>-windows-x64-setup.exe` or
`iris_<version>_amd64.deb`. Installing a newer release over an older one is the upgrade: the program is replaced, the
configuration is kept.

After an upgrade:

1. Read the release notes ([Release notes](../changelog.md)), and for the hosts the
   [interface versions](../sen/interface-changelog.md): a new **major** version means a host may need changes.
2. Compare the site's configuration with the release's (Windows: `config\` with `config.default\`; Debian: dpkg
   shows the differences when it asks about a file).
3. Check the configuration (below).

## Configure

The configuration is one folder of YAML files ([Configuration](../configuration/index.md)): `config` next to the
executable (`/etc/iris` with the Debian package). The first things to set, in `sen_configuration.yaml`:

| Key | What |
|---|---|
| `tileset` | The 3D Tiles `tileset.json` of the terrain |
| `modelsPath` | The folder of external 3D models (glTF and `model.yaml`) |
| `currentQueries` | Where the hosts publish (by default `ig.result` for entities, `ig.env` for views and requests) |
| `publishBus` | Where Iris publishes its own objects (`iris.control`) |

The window, the viewports and the rendering quality are in `display_configuration.yaml` and
`global_configuration.yaml`. Every key is listed in the [Configuration reference](../configuration/reference.md).

### Check it

```console
Iris.console.exe --headless --check-config        (Windows, in the Iris folder; or Start menu > Iris > Check the configuration)
iris --headless --check-config                    (Debian package)
```

It reports keys that do not exist, wrong types, values out of range, enumerators that do not exist, keys given twice,
missing files, and a tileset or models folder that is not there; the exit code is 0 when there are no errors. Iris
also checks at every start and writes the problems to its log. See
[Checking a configuration](../configuration/index.md#checking-a-configuration).

## Run

- **One channel**: start Iris (Start menu, `Iris.exe`, `iris`). It joins the Sen network (the `ether` transport of
  `boot.yaml`), shows the terrain and waits for hosts.
- **Several channels on one machine**: one Iris per channel, each with its own configuration folder:
  `Iris.exe -- --config=D:\iris\channel_left` (or `IRIS_CONFIG=...`).
- **Network**: hosts on other PCs need Sen's discovery and data ports open (the Windows installer adds a firewall
  rule for Iris when installed for all users; otherwise allow Iris when Windows asks). Hosts and Iris must load the
  same Sen transport, on the same network.
- **Keys**: Iris shows only the viewports by default. ++F3++ switches the debug mode (labels, the debug panel, hints);
  ++esc++ asks to quit. See [Operator controls](controls.md).

To see that a host reaches Iris: with the debug mode on, the debug panel lists the entities and views; a host can
read `IrisControl.availableEntities` and `availableCameras`, and the `status` object (frame rate, memory).

## Logs and crash reports

| Platform | Folder |
|---|---|
| Windows | `%APPDATA%\Godot\app_userdata\Iris\logs` (Start menu > Iris > Logs and crash reports) |
| Linux | `~/.local/share/godot/app_userdata/Iris/logs` |

- `godot.log` is the log of the current run; the previous runs' logs are `godot<date>.log` (Godot keeps the last
  five). Configuration problems, missing models, Sen errors and Godot's own messages are there.
- `crash-<date>-<time>.zip` is written at the start after a run that did not end cleanly (a crash, or a run that was
  killed or lost power). It holds a `report.txt` (when it ran, the machine, and the end of its log with the crash's
  backtrace), that run's whole log, its configuration and Sen's minidumps of that time. The ten newest are kept.
  **Send the zip** when reporting a problem.

## Uninstall

Windows: Start menu > Iris > Uninstall Iris (or Settings > Apps); the `config` folder stays. Debian:
`sudo apt remove iris` (`sudo apt purge iris` also removes `/etc/iris`).

## Troubleshooting

| Symptom | Look at |
|---|---|
| Black or empty world | `tileset` in `sen_configuration.yaml`: `--check-config` warns when the file is not there |
| Entities are boxes | `modelsPath` and `entity_mappings.yaml` ([External models](../features/models.md)) |
| No entities at all | The host publishes on a bus of `currentQueries`, both load `ether`, the firewall |
| A setting has no effect | `--check-config`: a misspelled key is ignored at run time |
| Iris closes on its own | The newest `crash-*.zip` in the log folder |
| A host stops working after an upgrade | `IrisControl.interfaceVersion` and the [interface versions](../sen/interface-changelog.md) |
