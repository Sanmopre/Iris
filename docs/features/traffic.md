# Road traffic

Iris can fill the roads around a point with **cars and pedestrians**, to make towns look alive. The traffic is
**visual only**: it is not published on Sen, and hosts do not see it. It is simulated by
[SUMO](https://eclipse.dev/sumo/) (through its C++ library) inside a circle you choose, on the road network of your
tileset, and drawn with ten car models.

It is an optional module: godot_twin's `twin_traffic` GDExtension. Releases include it. Without it the `traffic`
configuration is ignored with a warning and the debug panel has no Traffic page.

## Configuration

`traffic` in `sen_configuration.yaml`:

```yaml
traffic:
  enabled: true
  latitude: 40.4735       # centre of the circle (degrees)
  longitude: -3.5800
  radius: 1500            # metres
  density: mid            # low | mid | high
  # or the numbers instead of density:
  # carDensity: 6         # cars per km of lane (mid: 6)
  # pedestrianDensity: 10 # people per km of walkway (mid: 10)
  # maxCars: 3000
  # maxPedestrians: 2000
```

Absent, or `enabled: false`: no traffic at start (it can still be switched on from the debug panel).

## How it works

- The **road network** is built from the tileset's roads layer the first time an area is used (a few seconds,
  offline: no internet), and cached in `user://twin_traffic`.
- SUMO runs **in real time on a worker thread**; cars and pedestrians are drawn with instanced meshes, on the
  terrain, inside the circle.
- The tileset must have the roads layer (for example from
  [spain_tileset_generator](https://github.com/Sanmopre/spain_tileset_generator)). If it cannot be used, the debug
  panel says why.

## Debug panel

The **Traffic** page (++f3++):

- switches the traffic on and off (switched on with no area configured, it centres on the camera);
- moves the circle to the camera;
- sets the radius (500 m to 3 km) and the densities (low / mid / high presets or sliders) and the draw distances;
- shows the status and the road network of the area.

## Licences

SUMO is EPL-2.0; the car models are the "Generic passenger car pack" by Comrade1280 (CC BY 4.0). Both licences are in
the release's `licenses/` folder.

The traffic module itself is documented in [godot_twin](https://github.com/Sanmopre/godot_twin).
