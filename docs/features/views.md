# Host views

A host defines what Iris shows with view objects of the `iris` package (`project/types/stl/iris/view.stl` and
`gimbal.stl`) on the `ig.env` bus. Each one becomes an `IgView` in Iris: a camera in its own viewport, placed on
screen by the [display configuration](../configuration/display.md). Views and sensors are published by the host: Iris
only reads them, and publishes what it does with them in a separate [feedback object](#feedback).

![Host views: a main view and insets](../images/ig_host_views.jpg)

## View classes

All views derive from `iris.BaseView`; the class says where the camera is.

| Class | Where the camera is |
|---|---|
| `iris.FreeView` | `position`: latitude, longitude (degrees) and altitude (metres above the WGS84 ellipsoid); `orientation`: yaw from north, pitch up, roll right side down (degrees) |
| `iris.AttachView` | Follows the entity named `entity` (Sen object name, or its marking). `situation`: a position in the entity frame (x forward, y right, z up, metres) and yaw / pitch / roll relative to the entity |
| `iris.GimbalView` | A pan / tilt gimbal at `position` on the entity named `entity`, whose camera Iris aims: see [Gimbal views](#gimbal-views) |

Attached and gimbal views are placed in the same step as the entities, after their dead reckoning for the frame: the
entity does not lag or jitter in its own view.

A free view that the host moves goes on between two updates, with the speed measured over the last ones and the
smoothing of the [dead reckoning](entities.md), so an aircraft it flies along with stands still in the picture. It is
carried on from the third update on one course: a view set once, or cut to another place, is at once exactly where the
host says. When the updates stop, it returns to the last place given. For a camera fixed to an entity, `AttachView` is
still the better choice: it needs no updates. `IgViewManager.smooth_free_views` switches this off.

## Common fields (`iris.BaseView`)

| Field | Behaviour |
|---|---|
| `fov` | Unset: the IG default (`IgViewManager.default_vertical_fov`), or the sensor's lens. Set: `left`, `right`, `bottom`, `top` are the edge positions in degrees from the view axis, as in CIGI (left and bottom negative for a centred view); if `right <= left` (or `top <= bottom`) they are read as half-angles instead. Asymmetric (off-axis) frustums are exact: the image is letterboxed to the frustum's aspect, so all four angles hold |
| `clip` | Unset: automatic near and far planes from the height. Set: those distances (metres) |
| `mirror` | `none`, `horizontal`, `vertical` or `both` |
| `sensorObject` | Empty: a plain image. Else the Sen name of a sensor object (`iris.ElectroOpticSensor`, `iris.InfraredSensor`) the view looks through; until it appears the view shows a plain image and its feedback says it is waiting |

## Sensors

Sensor objects derive from `iris.BaseSensor` (`project/types/stl/iris/sensors/`) and are published by the host on
`ig.env`, like the views. Several views can share one sensor; changing the sensor changes all of them.

| Class | Image |
|---|---|
| `iris.ElectroOpticSensor` | An [EO camera](eo-camera.md#sen-control): lens (focal length or field of view), focus, gain and exposure, atmosphere, turbulence, image stages |
| `iris.InfraredSensor` | A [thermal camera](sensors.md#infrared): gain and level (automatic or manual), palette, black hot, temperature span, visibility, image stages |

If the view sets `fov`, the view's field of view wins over the sensor's lens.

## Gimbal views

An `iris.GimbalView` is a camera on a pan / tilt gimbal (the `addons/iris_gimbal` module), simulated by
Iris: rate and acceleration limited servos, angle limits, stabilisation, a tracker. The host says what it should do,
not where it points:

| Field | Behaviour |
|---|---|
| `configuration` | Unset: the default profile. Set: the gimbal's limits, rates, stabilisation and tracker settings |
| `function` | What the gimbal does: `GimbalAngles` (pan, tilt in the entity frame), `GimbalAzimuthElevation` (from north and the horizon), `GimbalLookAt` (a geodetic point), `GimbalTrack` (an entity by name), `GimbalLockPoint` (the ground point under the boresight now), `GimbalRates` (pan and tilt rates), `GimbalStow` |
| `joystick` | `x`, `y` in -1..1, as a joystick's axes: outside a small dead zone they drive the pan and tilt rates (deflection × the top rates) and override `function`; on release the gimbal goes back to `function` |

A function that cannot run yet (an entity not there, no ground under the boresight) is retried; the reason is in
the feedback's `gimbal.error`.

## Feedback

For every view Iris publishes `<view>_feedback` (`iris.ViewFeedback`, on the publish bus):

| Member | Contents |
|---|---|
| `view` | The view's name |
| `status` | Empty while the view renders, else why not (`waiting for entity 'F-18_1'`, `waiting for sensor 'eo_1'`...) |
| `electroOptic` | With an EO sensor: the lens' focal length range and what the camera really uses |
| `infrared` | With an IR sensor: the field of view, temperature span, air temperature and NUC state |
| `gimbal` | For gimbal views: the configuration in use, the target, the last error and the gimbal's status (mode, angles, rates, the point it looks at, track state) |

## On the screen

- With a host layout (`displayConfiguration.viewports`), each view goes where the host puts it; views in no viewport
  are hidden.
- Without one, the main view (`IgViewManager.main_view`, else the first by name) fills the window and the others are
  insets in a column on the right. ++f4++ cycles the main view; ++f2++ switches the window to the free camera (the
  host views become insets).
- While a host view fills the window, the free camera does not render: it follows that view, so the floating origin
  and the sky stay where the host looks. The origin moves only when the view is farther than `recenter_distance`
  from it (moving it re-places every tile).

All views share the same world: terrain tiles are selected for every view together, and entities, clouds, effects
and the sky appear in all of them.

## For hosts

`IrisControl.availableCameras` lists the views Iris renders. Each view can also be [streamed](streaming.md)
(`stream_<view>`).
