# iris_gimbal: pan / tilt gimbals for georeferenced cameras

A self-contained module: a `CameraGimbal` points a cesium_godot camera (`GeoCamera` or `GeoViewCamera`) and moves it
the way a real turret does:

- motors with slew-rate and acceleration limits, and a position loop of finite bandwidth (time-optimal braking near
  the demand, feedforward of the demand's own motion);
- angle limits, or a continuous pan that takes the short way round;
- inertial stabilisation: the line of sight holds in space while the mount banks and turns (or, unstabilised, moves
  with it and is pulled back by the position loop);
- image derotation (level horizon), or the image rolling with the gimbal's axes;
- line-of-sight jitter (stabilisation residual or mount vibration);
- a tracker with measurement latency, noise, lead, coasting through occlusions and losses, re-acquisition.

Iris uses it through `scripts/iris/iris_gimbal.gd` (IrisGimbal) and exposes it on Sen as `iris.Gimbal`
(`types/stl/iris/gimbal.stl`, IrisGimbalSen). The module does not depend on Iris: delete the folder and Iris works
without gimbals.

## Use

```gdscript
var g := CameraGimbal.new($GeoViewCamera, GimbalProfile.from_file("res://addons/iris_gimbal/profiles/turret_15in.json"))
g.target_resolver = func(name): return $Entities.get_node_or_null(name)   # names -> Node3D, for track()

g.look_at(37.2614, -6.9447, 40.0)      # geodetic point, metres above the WGS84 ellipsoid (geo-lock)
g.look_at_ground(37.2614, -6.9447)     # the terrain height there, from the loaded tiles
g.track("F-18_1")                      # an entity; "" = tracking, else the error
g.lock_point()                         # the terrain point at the centre of the image
g.set_angles(30.0, -10.0)              # pan / tilt relative to the mount
g.set_az_el(270.0, -5.0)               # azimuth from true north, elevation from the horizon
g.set_rates(5.0, 0.0)                  # joystick slew; 0, 0 holds
g.scan(90.0, 60.0, -8.0, 3, 2.0, 15.0) # sector scan: centre, width, elevation, bars, spacing, rate
g.stow()
g.release()                            # the camera is its owner's again

# Every frame, after the camera's anchor was placed and before the camera is (GeoViews' PLACERS step):
g.mount_angles = Vector3(heading, pitch, roll)   # where the turret is installed, in the camera's reference frame
g.step(delta)                                    # writes the camera's angles
var status := g.get_status()                     # mode, track state, angles, rates, error, the point looked at
```

## Frames

The camera's reference frame is its anchor's (a `GeoViewCamera` attached to a node) or the local level frame at the
camera (east, up, south: a geodetic `GeoViewCamera`, the `GeoCamera`). The mount is that frame turned by
`mount_angles` (heading, pitch, roll as `GeoViewCamera`'s). Pan turns about the mount's up axis (positive right), tilt
about its right axis (positive up). For the free-fly `GeoCamera` the mount is level and faces north, so pan is the
azimuth.

Directions and points are kept in ECEF, so the floating origin moving (and the engine frame turning with it) changes
nothing. A `GeoCamera` the user turns with the mouse while the gimbal is on: the gimbal holds the new direction.

## Files

| File | What it does |
|---|---|
| `camera_gimbal.gd` (CameraGimbal) | Modes (off, stow, angles, azimuth/elevation, rate, point, track, scan), the servo, stabilisation, derotation, jitter, the tracker (alpha-beta filter on delayed measurements, lead, occlusion by the terrain, coast, loss), terrain queries (the line-of-sight point, ground heights, occlusion) against the tilesets' ray data or colliders. |
| `gimbal_profile.gd` (GimbalProfile) | Mechanics, servo and tracker parameters; JSON profiles, `scan()` lists them. |
| `profiles/*.json` | Airborne turret (15 in), drone 3-axis gimbal, ground PTZ mast, naval EO director. |

## Sen (Iris)

`iris.Gimbal`, one object per camera on Iris' publish bus: `gimbal_free` for the free-fly camera and
`gimbal_<view>` for each host view. Methods: `lookAt(latitude, longitude, altitude)`,
`lookAtGround(latitude, longitude)`, `track(entity)` (Sen object name or marking), `lockPoint()`,
`setAngles(panDeg, tiltDeg)`, `setAzimuthElevation(azimuthDeg, elevationDeg)`, `setRates(panRateDegS, tiltRateDegS)`,
`scan(centerAzimuthDeg, widthDeg, elevationDeg, bars, barSpacingDeg, rateDegS)`, `stow()`, `release()`. Each returns
an error, or nothing when the gimbal took the command. Properties: `profile` and `configuration` (writable: rates,
acceleration, limits, bandwidth, stabilisation, tracker...), `availableProfiles`, `target`, and `status` ten times a
second while the gimbal is on (mode, track state, pan / tilt and rates, azimuth / elevation, error, on target, at
limit, the point looked at and its slant range).

On a host view the mount is the view's own placement: an `AttachedCamera`'s situation on its entity, a
`FreeCamera`'s yaw / pitch / roll. Keys on the free-fly camera: F8 tracks the next entity, Shift+F8 locks the point at
the centre of the image, Ctrl+F8 releases.

## Tests

`tests/test_gimbal.gd` (windowed, Iris' scene) checks the slew limits, settling, geodetic pointing, tracking with
and without lead, coasting and loss, limits, rates, scan, ground lock while the camera moves, the user taking over,
and a turret on a banking aircraft (stabilised against not, derotated against not). `tests/test_iris_interface.gd`
calls `iris.Gimbal` through Sen as a host would.
