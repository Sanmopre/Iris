# Release notes

Downloads: [GitHub Releases](https://github.com/Sanmopre/Iris/releases). Each release has a Windows x64 zip and a
Linux x86_64 tar.gz ([Install a release](getting-started/install.md)). The release page takes its notes from the
matching section below.

## Unreleased

**New host interface for views and sensors** (breaking for hosts).

- **Views** are `iris` classes (`types/stl/iris/view.stl`, `gimbal.stl`) derived from `iris.BaseView` (`fov`, `clip`,
  `mirror`, `sensorObject`): `iris.FreeView`, `iris.AttachView` and `iris.GimbalView`. `ig_interface.View` and
  `SensorView` are gone, and so are orbit views, model viewpoints, the orthographic projection, pixel replication,
  `reorder`, and the NVG / SAR / blank sensor images. [Host views](features/views.md)
- **Sensors** are host objects too (`types/stl/iris/sensors/`): `iris.ElectroOpticSensor` and `iris.InfraredSensor`,
  derived from `iris.BaseSensor`, named by a view's `sensorObject`; several views can share one. They replace the
  `eo_<view>` objects (`iris.EoCamera`).
- **Gimbal views**: the host gives a `function` (angles, azimuth / elevation, look at a point or the ground, track an
  entity, lock the ground point, rates, scan, stow, release), a `profile` and `configuration`, and may steer with a
  `joystick` (x, y). They replace the `gimbal_<view>` objects (`iris.Gimbal`) and their methods.
- **Feedback**: Iris publishes `<view>_feedback` (`iris.ViewFeedback`) for every view: why it does not render yet,
  its EO / IR camera's status, its gimbal's state.
- `iris` STL files restyled and documented; `IrisControl.currentTimestamp` and the entity extensions' `skin` and
  `metadata` removed.
- **Units and ranges**: the `iris` STLs use Sen quantities for every physical value (metres, millimetres,
  kilometres, seconds, milliseconds, hertz, degrees, degrees per second, microradians, degrees Celsius), with ranges
  where they make sense (angles, fields of view, fractions, gains). A host value outside its range is saturated by
  Sen and reported as an error. `iris.ElevationDeg` is now -90 .. 90, and the gimbal feedback's `azimuthDeg` is
  -180 .. 180 (it was 0 .. 360). Every type, field, property and function is documented.
- **Entity mappings take any model name**: `iris.EntityMapping.model` is a string, and the `iris.EntityModel` enum is
  gone. A mapping names a model of the models folder (or a built-in visual such as `flare`) by its name, whatever it
  is, so adding a model needs no change to the interface. [External models](features/models.md)
- The physical IR module no longer crashes Godot on quit: the thermal model's worker-thread run is waited for when
  the IR scene leaves the tree.

## 0.0.7

**Effects, an EO camera simulation, live video streaming, and this documentation site.**

- **Effects**: afterburner flames, rocket motor flames and smoke, contrails, dust, engine smoke, smoke columns and fire,
  switched by RPR attributes; explosions from `munitionDetonation` events (air, ground and water bursts); an Effects
  page on the debug panel with test explosions and a demo battle. [Effects](features/effects.md)
- **EO camera** (`project/addons/iris_eo`): a physically based electro-optical camera on any camera: sensor, zoom
  lens, haze, turbulence, sun glare (veil, bloom, diffraction star, ghosts, blooming, smear, occlusion by buildings),
  Bayer demosaic, noise, AGC, sharpening, compression, interlacing. Four profiles; Iris defaults to a drone gimbal
  camera look. ++f7++ on the free camera, `SensorView` `sensorType: eo` for host views, an EO page on the debug panel,
  and `iris.EoCamera` Sen objects (`eo_free`, `eo_<view>`). About 1 ms per frame at 1080p.
  [EO camera](features/eo-camera.md)
- **Video streaming** (new submodule [godot_streaming](https://github.com/Sanmopre/godot_streaming)): the window, the
  free camera and every host view as H.264 / HEVC / AV1 / MJPEG over SRT, UDP multicast, RTP, RTSP, RTMP or WebRTC
  (WHIP), or recorded to .mkv / .mp4 / .ts. Hardware encoding (NVENC, Quick Sync, AMF, VAAPI, Media Foundation),
  capture on the GPU without stalling Iris, per-frame metadata (time, camera position and attitude). Set up in
  `sen_configuration.yaml` (`streaming`), by the host (`iris.VideoStream` objects `stream_<source>`) or on the debug
  panel's Streaming page. HEVC needs a GPU encoder (the bundled LGPL FFmpeg has no software HEVC encoder).
  [Video streaming](features/streaming.md)
- **Documentation site**: [www.santiagomoliner.com/Iris](https://www.santiagomoliner.com/Iris/), built with MkDocs
  Material and published to GitHub Pages.
- The release archive's `licenses/` folder now includes FFmpeg's (LGPL-2.1+) and godot_streaming's.
- **`base` FOM module rewritten for Iris**: `base.MunitionEventSource` and `base.CollisionEventSource` keep their
  names and events, so hosts and recordings still match. The radio classes (`base.RadioEventSource`,
  `base.Link16RadioTransmitter`) and the radio events of `rpr.RadioTransmitter` were removed: Iris never used them.
- SISO and NATO attributions for the FOM files, in their folders and in the release's `licenses/`.

New Sen types: `iris.EoCamera` (`eo.stl`) and `iris.VideoStream` (`streaming.stl`).

## 0.0.6

- **External models**: glTF + YAML descriptors loaded at run time, chosen by DIS type, with articulated parts driven
  from Sen. F-16 mapping for every F-16 version.
- **Orbit camera** on entities (++f++); entity labels just above the visual, hidden by clouds and terrain.
- **Road traffic** (godot_twin's optional `twin_traffic` module, SUMO): visual-only cars and pedestrians on the
  tileset's roads; `traffic` in `sen_configuration.yaml`; a Traffic page on the debug panel.
- `replay_planes.bat`: three F-18s over Madrid.

## 0.0.5

- **Iris' Sen interface**: the `iris` package (control, display, status, entity extensions) and the YAML
  configuration folder, with the Unreal IG's layout.
- The tileset comes from `sen_configuration.yaml` only (`--tileset`, `IRIS_TILESET` and `iris.cfg` removed).

## 0.0.4

- Entities from other processes in exported builds; the Sen query editable at run time.

## 0.0.3

- Sen type sources in the project (`project/types`) and `tools/gen_types.sh`; CI checks the generated types, runs
  headless tests and a stricter smoke test.

## 0.0.2 and earlier

The first builds: 3D Tiles terrain, sky, clouds, ocean, weather and airport lights from godot_twin; RPR entities over
Sen with dead reckoning; host views from `ig_interface`; HAT/HOT requests; NVG and infrared sensors; the debug panel
and the quit dialog; Windows and Linux builds in CI.
