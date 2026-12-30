# Operator controls

Iris runs unattended when a host drives it, but an operator at the IG machine has a free camera, an orbit camera,
sensor toggles and a debug panel.

## Keys

| Key | Action |
|---|---|
| ++f2++ | Switch the window between the host's main view and the free camera (host views then become insets) |
| ++f4++ | Put the next host view in the main window |
| ++f++ | Orbit camera: attach the free camera to the aircraft nearest the centre of the view; ++f++ again returns to free flight |
| ++f3++ or the key left of ++1++ | Debug mode on / off: labels, the [debug panel](../features/debug-panel.md), hints, HAT/HOT and line-of-sight drawing (off: only the viewports and the entities) |
| ++f6++ | Infrared on the free camera ([Sensors](../features/sensors.md)) |
| ++f7++ | EO camera on the free camera ([EO camera](../features/eo-camera.md)) |
| ++esc++ | Quit dialog: ++enter++ quits, ++esc++ resumes |
| ++alt+enter++ | Full screen on / off (until the next change of `globalConfiguration`) |

## Free camera

| Input | Action |
|---|---|
| Right mouse + mouse | Look around |
| Right mouse + ++w++ ++a++ ++s++ ++d++ | Fly forward, left, back, right |
| Right mouse + ++q++ / ++e++ | Down / up |
| Mouse wheel | Zoom (with the EO camera on, the wheel drives the lens' focal length) |

It moves slower near the ground and never goes below the terrain. Its position is kept as latitude, longitude and
height, so it is precise anywhere on Earth.

## Orbit camera

++f++ attaches the free camera to the aircraft nearest the centre of the view (else the first one) and orbits it.
The orbit keeps the horizon level: heading and pitch are measured in the local east-north-up frame, so the view
does not roll or pitch with the aircraft.

| Input | Action |
|---|---|
| Right mouse + mouse | Turn around the centre |
| Mouse wheel | Closer / farther |
| ++w++ ++a++ ++s++ ++d++ | Move the orbit centre horizontally (along the view's heading) |
| ++q++ / ++e++ | Move the centre down / up; ++shift++ = 5x faster |
| ++r++ | Put the centre back on the entity |
| ++arrow-left++ / ++arrow-right++ (or ++arrow-up++ / ++arrow-down++) | Previous / next entity, by name |
| ++f++ | Back to free flight, from where the camera is |

The camera and the entity use the same dead-reckoned position for the frame, so the entity does not jitter in the
view. If a host view fills the window, ++f++ switches the window to the free camera first.

## Mouse and keyboard focus

The debug panel's sliders, checkboxes and menus never take the keyboard, so ++w++ ++a++ ++s++ ++d++ keep flying
the camera while it is open. A number field takes the keyboard while you type, and gives it back on ++enter++ or a
click outside the panel.
