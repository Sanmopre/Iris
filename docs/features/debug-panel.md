# Debug panel

++f3++ (or the key left of ++1++, on any keyboard layout) switches Iris' debug mode on and off. On, the debug panel
opens: **live editors for every scene setting**, with the entity and view labels and the rest of Iris' own UI; off,
the screen shows only the viewports and the entities. The debug mode also starts from `debugMode` in
`sen_configuration.yaml`, and a host sets it with `IrisControl.debugMode`, which also shows what ++f3++ did. Changes
apply at once. The × in the panel's title bar closes it; a small "Debug" button stays in the corner.

The editors are built from the nodes' exported properties, so every setting a node exposes appears without extra
work, and values that change by themselves (the clock, the camera, the lights) are re-read while the panel is open.

| Page | What it has |
|---|---|
| **Weather** | Precipitation (rain, hail, snow), its intensity and particle scale, wind speed and direction; cloud coverage, density, floor, ceiling and wind; sea wind, its direction and whitecaps |
| **Time** | The UTC date and time, −6 h … +12 h steps, a time-lapse button; every `CelestialClock` setting |
| **Lights** | The celestial lights (sun, moon) and each light's colour and energy; the night lights, and buttons that switch groups of lights |
| **Atmosphere** | The atmosphere and its medium parameters (scattering, absorption...) |
| **Clouds** | Every volumetric cloud setting (layer, lighting, quality) |
| **Water** | The ocean, its shader, and the tileset's water shader for rivers and lakes |
| **Environment** | The WorldEnvironment: tonemapping, SSAO, SSIL, glow, fog... |
| **Camera** | The free camera's position and settings, and its lens (field of view, near, far) |
| **Rendering** | The viewport (3D scale, anti-aliasing...), the engine (frame cap...) and the tileset (screen-space error, loading) |
| **Entities** | The number of entities, the orbit camera, the Sen query in use and unknown types, re-subscribe, every entity setting |
| **Effects** | Entity effects (on / off, contrail mode and altitude, munition motors, size), [rotors](rotors.md) (turning in flight, how much dust they raise), [ships](ships.md) (host or waves, buoyancy, wake), [vapour and shock waves](vapour.md), detonations (on / off, scale, test explosions), and the demo: a scripted battle in front of the camera that Iris publishes itself, no host needed; [people](people.md) who show every posture |
| **Views** | The host views and the view manager's settings |
| **EO** | The [EO camera](eo-camera.md) of the free camera: on / off (F7), status, profiles, every setting and stage |
| **IR** | The [infrared camera](sensors.md#infrared) of the free camera: on / off (F6), profiles, status, settings and stages |
| **Streaming** | [Video streams](streaming.md): encoders, the window's and the free camera's streams (start, stop, keyframe), the views' streams |
| **Requests** | The [HAT/HOT](terrain-queries.md) service and the request manager |

Pages for optional modules (EO, IR, Streaming) appear only when the module is installed.

While the panel is open, ++w++ ++a++ ++s++ ++d++ still fly the camera: sliders, checkboxes and menus never take
the keyboard. A number field takes it while you type and gives it back on ++enter++ or a click outside.
