# Display and views

`display_configuration.yaml` fills `iris.DisplayConfiguration`, published as `display`. It places the host's views
on the screen.

```yaml
displayConfiguration:
  windowSize:
    width: 1920
    height: 1080
  windowPosition:
    x: 0
    y: 0
  viewports:
    - camera: camera_1          # the name of a host view (iris.BaseView object)
      position: { x: 0, y: 0 }
      size: { width: 960, height: 540 }
    - camera: camera_2
      position: { x: 960, y: 0 }
      size: { width: 960, height: 540 }
    - camera: camera_3
      position: { x: 0, y: 540 }
      size: { width: 960, height: 540 }
    - camera: camera_4
      position: { x: 960, y: 540 }
      size: { width: 960, height: 540 }
```

| Member | Behaviour |
|---|---|
| `viewports` | Each entry puts the view named by `camera` at a pixel rectangle of the window. Rectangles are scaled when the window is not `windowSize`. Views in no viewport are hidden |
| `windowSize`, `windowPosition` | Applied to the window when it is windowed |

## Automatic layout

When there are no viewports, or none of their cameras exists, Iris lays the views out itself: one view (the
`IgViewManager.main_view`, else the first by name) fills the window and the others are insets in a column on the
right. ++f4++ puts the next view in the main window, ++f2++ switches the main window to the free camera.

## At run time

A host can write `viewports`, `windowSize` and `windowPosition` over Sen at any time; Iris applies them at once
(see [Objects Iris publishes](../sen/published.md#display-irisdisplayconfiguration)). The views themselves (where
they look, their field of view) come from the host's view objects (`iris.FreeView`, `AttachView`, `GimbalView`): see [Host views](../features/views.md).
