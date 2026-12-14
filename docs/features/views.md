# Host views

A host defines what Iris shows with `ig_interface.View` objects (and `SensorView`, derived from it) on the
`ig.env` bus. Each one becomes an `IgView` in Iris: a camera in its own viewport, placed on screen by the
[display configuration](../configuration/display.md). Every field of `View` is applied.

![Host views: a main view and insets](../images/ig_host_views.jpg)

## View types

| `viewType` | Where the camera is |
|---|---|
| `FreeCamera` | A geodetic position (latitude, longitude, altitude in metres above the WGS84 ellipsoid) and orientation (yaw from north, pitch up, roll right side down, degrees) |
| `AttachedCamera` | Follows the entity named `entity` (Sen object name, or its marking). Either a **Situation**: a position in the entity frame (x forward, y right, z up, metres) and yaw / pitch / roll relative to the entity; or a **ViewPoint** of the entity's model (pilot's eye, chase...) |
| `OrbitCamera` | On a sphere around the entity (azimuth clockwise from the nose, elevation up, radius), looking at `pointToFocus` (entity frame). `lockYaw` keeps the orbit north-referenced, `lockPitch` and `lockRoll` keep it level |

Attached and orbit views are placed in the same step as the entities, after their dead reckoning for the frame: the
entity does not lag or jitter in its own view.

## Field of view and clipping

| Field | Behaviour |
|---|---|
| `fov` | Unset: the IG default (`IgViewManager.default_vertical_fov`). Set: `left`, `right`, `bottom`, `top` are the edge positions in degrees from the view axis, as in CIGI (left and bottom negative for a centred view); if `right <= left` (or `top <= bottom`) they are read as half-angles instead. Asymmetric (off-axis) frustums are exact: the image is letterboxed to the frustum's aspect, so all four angles hold |
| `clip` | Unset: automatic near and far planes from the height. Set: those distances |
| `projection` | `perspective`, or `orthographicParallel` (vertical extent: the vertical field of view at the orbit radius, or `IgViewManager.orthographic_distance`) |

## Image options

| Field | Behaviour |
|---|---|
| `pixelReplicationMode` | `none`, `1x2`, `2x1`, `2x2` (horizontal × vertical): rendered at 1/n and enlarged |
| `mirror` | Horizontal and / or vertical flip |
| `reorder` | `bringToTop`: drawn above the other insets |

## Sensor views

A `SensorView` adds a `sensorType` and `gain` / `bright` parameters:

| `sensorType` | Image |
|---|---|
| `ir` | A thermal camera ([Sensors](sensors.md#infrared)): white hot, with gain and level from the view |
| `eo` | An [EO camera](eo-camera.md): gain and bright become an exposure compensation; the field of view stays the host's |
| `nvg` | Night vision: an intensified green image with grain |
| `sar` | A grey image |
| `blank` | Nothing |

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

`IrisControl.availableCameras` lists the views Iris renders. Each view can also be
[streamed](streaming.md) (`stream_<view>`) and given an [EO camera](eo-camera.md) (`eo_<view>`).
