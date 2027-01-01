# EO camera

The EO module (`project/addons/iris_eo`) makes a camera's image look and behave like a real **electro-optical (TV)
turret or gimbal camera**: sensor, zoom lens, atmosphere, sun glare, electronics and video. It works from the
rendered linear HDR colour and depth, on the GPU, in about 1 ms per frame at 1080p.

Iris' default look is a **drone gimbal camera**: colour, a 4.5-48 mm zoom, slight barrel distortion and vignetting,
a punchy contrast curve, light sharpening and compression, and no on-screen symbology.

=== "EO camera (drone gimbal profile)"

    ![Iris through the EO camera: sun star and veiling glare, contrast curve, vignetting, barrel distortion](../images/eo_drone.jpg)

=== "Plain camera"

    ![The same view with the EO camera off](../images/eo_off.jpg)

Same view and moment, with and without the EO camera: the sun gets its diffraction star (7 blades: 14 spikes), the
veil and the bloom; the AGC exposes for the bright sky; the lens adds barrel distortion and vignetting; the video
stage adds a contrast curve, saturation and sharpening.

## Using it

| How | What |
|---|---|
| ++f7++ | EO camera on / off on the free camera. While on, the mouse wheel drives the focal length (wide end at zoom 1, long end at the largest zoom) |
| A host view whose `sensorObject` is an `iris.ElectroOpticSensor` | The view gets an EO camera, set up by the sensor object ([below](#sen-control)). If the view sets its `fov`, that field of view wins over the lens |
| The debug panel's **EO** page | On / off, profile, status, every setting and stage of the free camera's EO camera |

A camera is either EO or thermal: switching one on switches the other off. Off, the camera is exactly what it was:
the module saves the camera's field of view, projection, environment, attributes, compositor and the viewport's 3D
scaling when it turns on, and puts them back when it turns off.

## The pipeline

Every stage runs on the GPU, in this order, and each one can be switched off (from the panel, from code or from
Sen). A stage the profile lacks is skipped whatever its switch (Bayer on a mono sensor, smear on a CMOS sensor...).

| Stage | Effect |
|---|---|
| `geometry` | Field of view from the focal length and the sensor height, FOV = 2 atan(s / 2f), the focal length clamped to the zoom range; rendering at the sensor's resolution |
| `exposure` | The scene in electrons: luminance × π × transmission / (4 N²) × pixel area × QE × exposure time × gain |
| `haze` | From depth: T = exp(−βd), β = 3.912 / visibility, denser near the ground; path radiance tinted and brighter toward the sun |
| `turbulence` | Heat shimmer: moving distortion and blur growing with distance and focal length |
| `blur` | The lens' point spread function, from wide to tele |
| `depth_of_field` | Circle of confusion from depth, focus distance (or autofocus on the centre) and f-number |
| `distortion` | Brown-Conrady radial distortion, k1 (wide to tele) and k2 |
| `vignetting` | Light fall-off toward the corners |
| `chromatic_aberration` | Lateral: red and blue scaled about the centre (colour sensors) |
| `veiling_glare` | Stray light from the sun, also with the sun off frame (up to the lens hood's angle) |
| `bloom` | Energy-conserving wide wings around every bright area |
| `starburst` | Diffraction spikes: N blades give N spikes when N is even, 2N when odd, rotated with the blades |
| `ghosts` | Lens flare ghosts on the line from the sun through the centre, aperture-shaped and tinted |
| `blooming` | Charge above full well spilling into neighbours: along the columns (CCD) or every way |
| `smear` | CCD vertical smear: a bright streak through the sun |
| `spectral` | Mono sensors: the profile's R, G, B weights |
| `bayer` | RGGB mosaic, then a Malvar-He-Cutler demosaic as camera ISPs do |
| `noise` | Shot noise, dark current, read noise |
| `fixed_pattern` | Static pixel and column non-uniformity |
| `defects` | Dead and hot pixels (hot pixels grow with exposure time) |
| `agc` | Automatic gain control: exposure time first, gain above it, auto-iris below the shortest time; centre-weighted, sun included. Or manual gain and exposure |
| `response` | The AGC's response time |
| `quantization` | ADC bits, full-well clipping, output bits |
| `sharpening` | Unsharp masking with edge halos |
| `motion_blur` | Smear while the shutter is open and the camera turns |
| `analogue` | The analogue line of old cameras: bandwidth, echoes, late lines, noise |
| `compression` | The video encoder: MPEG-2 or H.264-like blocks, motion vectors, a rate that is kept ([how it works](sensor-models.md#video)). Profiles without a bit rate keep the simple block artifacts (8×8, 4:2:0 chroma) |
| `interlacing` | Alternate fields (combing on motion) |
| `symbology` | An overlay with the reticle, field of view, exposure, focus and sun (off by default in Iris) |

### Sun glare

The sun's visibility is measured every frame from the depth buffer over the disk (0 hidden .. 1 fully seen), and
scales the halo, starburst, ghosts and blooming: they fade as the sun goes behind a building and come back as it
comes out. The veil depends on the angle between the sun and the camera axis even with the sun out of the frame. The
AGC meters the sun too, so the image darkens when it enters the frame. Blooming and smear come from the sun's real
energy over its few pixels: a narrow field of view (a big sun disk) blooms much more than a wide one.

### Narrow fields of view

The camera gets a frustum projection, not Godot's `Camera3D.fov` (limited to 1°), so a long-range lens' 0.2° works;
Godot's reverse-Z depth keeps its precision at any field of view.

## Profiles

A profile is a camera model: sensor, optics, glare, exposure, video and atmosphere values, in a JSON file. Iris
ships five:

| Profile | What it is |
|---|---|
| **Drone gimbal camera (colour)** | Iris' default: 1080p colour, 4.5-48 mm f/2.8-4.2 zoom, a contrasty drone-camera look |
| Generic HD daylight EO (colour) | A clean HD colour daylight camera |
| Generic long-range EO (mono, narrow FOV) | A monochrome long-range camera, down to a fraction of a degree |
| Turret colour HD | The day camera of an airborne turret: 1280×720, 13.5-1004 mm, shimmer, MPEG-2, turret symbols |
| Legacy CCD tracker (mono, PAL interlaced) | A 768×576 interlaced CCD camera, with smear and blooming |

More profiles go in `eo_profiles/` in the configuration folder (and any folder in `profile_dirs`). Copy a profile,
change it, drop it there: it appears in the list.

```json
{
  "name": "My turret camera",
  "sensor":   { "sensor_width_px": 1920, "sensor_height_px": 1080, "pixel_pitch_um": 3.3, "mono": false },
  "optics":   { "focal_length_min_mm": 4.5, "focal_length_max_mm": 48.0, "f_number_wide": 2.8, "f_number_tele": 4.2 },
  "exposure": { "gain_mode": "auto", "agc_target": 0.36 },
  "video":    { "gamma": 0.45, "knee_point": 0.82, "saturation": 1.2, "contrast": 0.35, "sharpening": 0.55, "compression": 0.06 },
  "atmosphere": { "visibility_km": 25, "turbulence": 0.2 }
}
```

Keys are the `EOProfile` property names; the sections are only for reading. Values ending in `_wide` / `_tele`
follow log(focal length) between the two ends of the zoom. Unknown keys are reported as warnings.

| Section | Keys |
|---|---|
| sensor | `sensor_width_px`, `sensor_height_px`, `pixel_pitch_um`, `mono`, `spectral_weights`, `bayer`, `adc_bits`, `quantum_efficiency`, `full_well_e`, `read_noise_e`, `dark_current_e_s`, `prnu`, `dsnu_e`, `column_fpn_e`, `dead_pixel_fraction`, `hot_pixel_fraction`, `hot_pixel_dark_e_s`, `defect_seed`, `smear`, `blooming`, `blooming_vertical` |
| optics | `focal_length_min_mm`, `focal_length_max_mm`, `f_number_wide`, `f_number_tele`, `lens_transmission`, `aperture_blades`, `blade_rotation_deg`, `psf_sigma_wide_px`, `psf_sigma_tele_px`, `distortion_k1_wide`, `distortion_k1_tele`, `distortion_k2`, `vignetting_wide`, `vignetting_tele`, `chromatic_aberration_px` |
| glare | `veiling_glare`, `veil_angle_deg`, `hood_angle_deg`, `veil_gradient`, `bloom`, `halo`, `halo_radius_px`, `starburst`, `starburst_length_px`, `starburst_width_px`, `ghosts`, `other_sources`, `bright_threshold`, `sun_disk` |
| exposure | `gain_mode`, `shutter_min_s`, `shutter_max_s`, `gain_max_db`, `auto_iris_max_f_number`, `manual_shutter_s`, `manual_gain_db`, `agc_target`, `agc_response_s` |
| video | `gamma`, `knee_point`, `knee_slope`, `black_level`, `saturation`, `contrast`, `sharpening`, `sharpening_radius_px`, `compression`, `interlaced`, `output_bits`, `chroma_noise`, `bitrate_mbps`, `gop`, `deblocking`, `line_blur_px`, `line_ringing`, `line_jitter_px`, `line_noise`, `symbols` (`reticle` or `turret`) |
| atmosphere | `visibility_km`, `haze_brightness`, `haze_scale_height_m`, `haze_tint`, `turbulence` |

The comments in `addons/iris_eo/eo_profile.gd` give each value's meaning and unit.

!!! note "Haze in Iris"
    Iris' atmosphere already draws aerial perspective, so Iris starts EO cameras with no EO haze
    (`visibility_km = 0`) to avoid counting the air twice. A host adds haze through `visibilityKm` for a hazy day
    (5-20 km).

## Sen control

The host publishes an `iris.ElectroOpticSensor` (`project/types/stl/iris/sensors/eo.stl`) on `ig.env` and names it
in a view's `sensorObject`; `IrisEoSen` applies it to that view's EO camera whenever it changes. Several views can
share one sensor.

| Member | Meaning |
|---|---|
| `focalLengthMm`, `horizontalFovDeg` | Zoom: a focal length (clamped to the lens' range) if > 0, else a horizontal field of view if > 0, else the widest |
| `profile` | Which camera it is: the name of a profile; empty: Iris' choice |
| `focusDistanceM` | 0 = autofocus |
| `gainMode` (`automatic` / `manual`), `manualGainDb`, `exposureTimeS` (0: 2 ms), `exposureCompensationEv` | Exposure |
| `visibilityKm`, `turbulence` | Atmosphere (0 = none) |
| `stages` | Unset: every stage on. Set: one boolean per pipeline stage (camelCase: `depthOfField`, `veilingGlare`...) |

What the camera really uses comes back in the view's feedback (`<view>_feedback.electroOptic`, on the publish bus):
the lens' focal length range and, twice a second, the status: gain, exposure time, f-number, horizontal and vertical
FOV, sun visibility, mean level, focus distance, GPU time.

## Performance

On an RTX 2080 Ti at 1920×1080, with the sun in view:

| Profile | GPU time per frame |
|---|---|
| Drone gimbal camera (colour) | about 1.0 ms |
| Generic HD daylight EO (colour) | 1.05-1.12 ms |
| Generic long-range EO (mono, narrow FOV) | 0.76-0.79 ms |
| Legacy CCD tracker (mono, PAL interlaced) | 0.41-0.42 ms |

## Limits

- Not simulated: thermal IR (see [Infrared](sensors.md#infrared)), exact NIR / SWIR spectra, full radiometric
  accuracy (the scene's colours are taken as they are, with one luminance scale).
- The vertical field of view follows the sensor; the horizontal one is the viewport's aspect ratio (a 4:3 sensor on
  a 16:9 window shows more on the sides rather than letterboxing).
- Sun occlusion uses the depth buffer: clouds drawn without depth do not hide the sun from the glare stages.
- The module's own reference: `project/addons/iris_eo/README.md`.
