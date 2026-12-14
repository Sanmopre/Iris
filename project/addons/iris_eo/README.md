# iris_eo: EO camera simulation

Makes a Godot `Camera3D`'s image look and behave like a real electro-optical (TV) turret or gimbal camera: sensor,
lens, sun glare, electronics and video, from the rendered linear HDR colour and depth. Everything is in this folder;
nothing in it knows Iris or Sen, and deleting the folder leaves the host working (Iris then has no EO camera).

| File | What |
|---|---|
| `eo_sensor.gd` | `EOSensor` (Node): the entry point. Drives one camera; saves and restores its settings |
| `eo_effect.gd` | `EOCompositorEffect`: the GPU pipeline (compute shaders, after the transparent pass, before tonemapping) |
| `eo_shaders.gd` | `EOShaders`: the GLSL of every pass |
| `eo_profile.gd` | `EOProfile` (Resource): a camera model, loaded from JSON (or `.tres`) |
| `eo_symbology.gd` | `EOSymbology` (Control): the overlay (reticle, FOV, exposure, focus, sun), drawn on top, not in the image |
| `profiles/*.json` | Profiles: `Generic HD daylight EO (colour)`, `Generic long-range EO (mono, narrow FOV)`, `Legacy CCD tracker (mono, PAL interlaced)` |

Not simulated: thermal IR, exact NIR / SWIR spectra, full radiometric accuracy (the scene's colours are taken as
they are; the sensor model turns them into electrons with a single luminance scale).

## Use

```gdscript
var eo := EOSensor.new()
eo.camera = $Camera3D                 # or add the sensor as the camera's child
eo.profile_name = "Generic long-range EO (mono, narrow FOV)"
add_child(eo)
eo.enabled = true                     # or eo.enable() / eo.disable() / eo.toggle()
eo.focal_length_mm = 800.0            # zoom; or set_zoom(x), set_horizontal_fov_deg(deg)
```

- **Enable / disable at run time**, from code, the inspector, a `toggle_key`, or any host adapter. Enabling saves
  the camera's `fov`, `keep_aspect`, projection, `environment`, `attributes`, `compositor` and the viewport's 3D
  scaling (`scaling_3d_mode`, `scaling_3d_scale`, `use_taa`), then applies the EO ones; disabling puts them back as
  they were. Disabled, the effect is `enabled = false` on the compositor and does no work; the output is
  bit-identical to a camera that never had a sensor (tested). The GPU resources are made on the first enabled frame
  and kept, so toggling allocates nothing (tested: thousands of toggles, one per frame, no video memory change).
  Freeing the sensor while it is on restores the camera too.
- While on: the camera gets a copy of its environment (kept in step with the original twice a second) with a linear
  tonemap, exposure 1, no glow (the EO bloom replaces it), no adjustments, and no fog while the haze stage is on;
  `CameraAttributesPractical` with no auto exposure and no DOF (both are done in the pipeline); the scene's own
  compositor effects first, then the EO effect; a frustum projection with the lens' vertical field of view; and the
  3D rendered at the sensor's resolution (bilinear: a temporal upscaler or TAA would average the noise away).
- **Several cameras**: one `EOSensor` each, each with its own effect, profile and settings.
- **Inputs**: only the colour and depth buffers, the camera, and the sun: `sun_light` (a `DirectionalLight3D`; the
  first one in the scene if not set), or `sun_override` with `sun_direction` / `sun_irradiance` pushed by the host.
  `scene_luminance_scale` says what 1.0 in the colour buffer is in cd/m² (default 30000: a white surface in
  sunlight); a host with pre-exposed lighting sets it every frame (Iris: `1 / (pi * Atmosphere.exposure)`).
  `camera_height_m` and `up_vector` give the haze its density with height.
- **Status**: `get_status()` returns `gain_db`, `exposure_time_s`, `f_number` (auto-iris included), `fov_deg`,
  `focal_length_mm`, `sun_visibility`, `mean_level`, `focus_m`, `gpu_ms`, `profile`, `enabled` (the GPU state is
  read back asynchronously every 10 frames).
- **Symbology**: `stage_symbology` shows the overlay on a canvas layer of the camera's viewport. `get_symbology()`
  returns it; subclass `EOSymbology` and override `_draw_symbology(status)` for another one.

## Pipeline and stages

In order, on the GPU. Every stage has a switch (`stage_<name>`, `set_stage(name, on)`, `set_stages({...})`,
`set_all_stages(on)`); a stage the profile lacks is skipped whatever its switch (Bayer on a mono sensor, smear with
`smear: 0`...).

| Stage | Effect |
|---|---|
| `geometry` | Field of view from the focal length and the sensor height, FOV = 2 atan(s / 2f), focal length clamped to the zoom range; rendering at the sensor's resolution. Off: the camera's own field of view (the focal length then follows it, for the lens values) |
| `exposure` | The scene in electrons: luminance x pi x transmission / (4 N²) x pixel area x QE x exposure time x gain |
| `haze` | From depth: T = exp(-beta d), beta = 3.912 / visibility, denser near the ground (scale height, slant path); path radiance tinted and brighter toward the sun (Henyey-Greenstein phase) |
| `turbulence` | Heat shimmer: moving distortion and blur growing with distance and focal length |
| `blur` | Lens PSF (Gaussian, sigma per profile, wide to tele) |
| `depth_of_field` | Circle of confusion from depth, focus distance (or autofocus on the centre) and f-number |
| `distortion` | Brown-Conrady radial, k1 (wide to tele) and k2 |
| `vignetting` | Light fall-off toward the corners (wide to tele) |
| `chromatic_aberration` | Lateral: red and blue scaled about the centre (colour sensors) |
| `veiling_glare` | Stray light from the sun, also off frame: on-axis fraction, half angle, lens hood cut-off, gradient toward the sun's side |
| `bloom` | Energy-conserving wide PSF wings of every bright area (a mip chain); Godot's glow is off |
| `starburst` | Diffraction spikes: N blades give N spikes when N is even, 2N when odd, rotated with the blades; on the sun, and scaled down (`other_sources`) on other bright areas |
| `ghosts` | Lens flare ghosts on the line from the sun through the centre, aperture-shaped, tinted, scaled by the sun's visibility; and of other bright areas |
| `blooming` | Charge above full well spilling into neighbours: along the columns (CCD) or every way |
| `smear` | CCD vertical smear: a column's light leaking into its transfer register (bright streak through the sun) |
| `spectral` | Mono sensors: the profile's R, G, B weights |
| `bayer` | RGGB mosaic, then a Malvar-He-Cutler demosaic, as camera ISPs do (slight false colour on fine detail) |
| `noise` | Shot noise (Poisson as Gaussian), dark current, read noise |
| `fixed_pattern` | Static PRNU, DSNU and column offsets (seeded per camera) |
| `defects` | Dead and hot pixels (seeded; hot pixels grow with exposure time) |
| `agc` | Automatic gain control: exposure time first, gain above it, auto-iris below the shortest time; centre-weighted, sun included; `exposure_compensation_ev`. Manual mode: `manual_gain_db`, `exposure_time_s` |
| `response` | AGC response time (off: the AGC jumps to its target) |
| `quantization` | ADC bits, full-well clipping, output bits |
| `sharpening` | Unsharp masking with edge halos |
| `compression` | Block artifacts (8x8 DC and gradient, 4:2:0 chroma) |
| `interlacing` | Alternate fields, the other field from the previous frame (combing on motion) |
| `symbology` | The overlay (CPU, not in the image) |

**Sun glare.** The sun's visibility is measured every frame from the depth buffer on a ring of samples over the
disk (0 hidden .. 1 fully seen), smoothed, and scales the halo, starburst, ghosts and blooming of the sun: they fade
as the sun goes behind a building and come back as it comes out. The veil depends on the angle between the sun and
the axis even with the sun out of the frame (up to the hood angle). The AGC meters the sun too, so the image
darkens when it enters the frame. Blooming and smear come from the sun's real energy over its few pixels: a narrow
field of view (big sun disk) blooms much more than a wide one.

**Narrow fields of view.** The camera gets a frustum projection, not `Camera3D.fov` (limited to 1°), so the
long-range profile's 0.2° works; Godot's reverse-Z depth keeps its precision at any field of view.

## Profiles

JSON files in `profiles/` (and any folder in `profile_dirs`), listed by `available_profiles()`, loaded by name or
path with `load_profile()`, switched at any time. Keys are the `EOProfile` property names; they may be grouped in
sections (`sensor`, `optics`, `glare`, `exposure`, `video`, `atmosphere`), which are only for reading. `"name"` is
the profile's name. Unknown keys are reported as warnings. Vectors and colours are `[x, y, z]` lists; `gain_mode` is
`"auto"` or `"manual"`. Lengths in the image are in sensor pixels (scaled when rendering at another resolution).
Values with `_wide` / `_tele` follow log(focal length) between the two ends of the zoom. Loading a profile puts the
zoom at the wide end and the focus on auto; the first profile also sets the atmosphere (visibility, turbulence),
later ones keep the scene's.

| Section | Keys |
|---|---|
| sensor | `sensor_width_px`, `sensor_height_px`, `pixel_pitch_um` (sensor size, hence FOV), `mono`, `spectral_weights`, `bayer`, `adc_bits`, `quantum_efficiency`, `full_well_e`, `read_noise_e`, `dark_current_e_s`, `prnu`, `dsnu_e`, `column_fpn_e`, `dead_pixel_fraction`, `hot_pixel_fraction`, `hot_pixel_dark_e_s`, `defect_seed`, `smear` (ratio at 1/50 s; 0 = CMOS), `blooming`, `blooming_vertical` (1 = CCD columns) |
| optics | `focal_length_min_mm`, `focal_length_max_mm`, `f_number_wide`, `f_number_tele`, `lens_transmission`, `aperture_blades`, `blade_rotation_deg`, `psf_sigma_wide_px`, `psf_sigma_tele_px`, `distortion_k1_wide`, `distortion_k1_tele`, `distortion_k2`, `vignetting_wide`, `vignetting_tele`, `chromatic_aberration_px` |
| glare | `veiling_glare`, `veil_angle_deg`, `hood_angle_deg`, `veil_gradient`, `bloom`, `halo`, `halo_radius_px`, `starburst`, `starburst_length_px`, `starburst_width_px`, `ghosts` (up to 8 `{position, size, intensity, tint}`), `other_sources`, `bright_threshold`, `sun_disk` |
| exposure | `gain_mode`, `shutter_min_s`, `shutter_max_s`, `gain_max_db`, `auto_iris_max_f_number` (0 = fixed iris), `manual_shutter_s`, `manual_gain_db`, `agc_target`, `agc_response_s` |
| video | `gamma`, `knee_point`, `knee_slope`, `black_level`, `saturation`, `contrast` (S-curve, 0-1), `sharpening`, `sharpening_radius_px`, `compression`, `interlaced`, `output_bits` |
| atmosphere | `visibility_km`, `haze_brightness`, `haze_scale_height_m`, `haze_tint`, `turbulence` |

The comments in `eo_profile.gd` give each value's meaning and unit. A new camera: copy a profile, change it, drop it
in a profile folder. `EOProfile.save_json(path)` writes one from code (the round trip keeps every value).

## Run-time parameters (EOSensor)

| Property | |
|---|---|
| `enabled`, `camera`, `profile_name` / `profile`, `profile_dirs` | On / off, the camera, the profile (by name, or an `EOProfile`) |
| `focal_length_mm` | Zoom (clamped to the profile); also `set_zoom()`, `set_horizontal_fov_deg()`, `get_fov_deg()`, `focal_length_range()` |
| `focus_distance_m` | 0 = autofocus on the centre |
| `gain_mode`, `manual_gain_db`, `exposure_time_s`, `exposure_compensation_ev` | AGC or manual |
| `visibility_km`, `turbulence` | Atmosphere (0 = none) |
| `stage_*` | The stages above |
| `sun_light`, `find_sun`, `sun_override`, `sun_direction`, `sun_irradiance`, `scene_luminance_scale`, `up_vector`, `camera_height_m` | Scene inputs |
| `render_at_sensor_resolution`, `max_render_scale`, `replace_scene_fog`, `toggle_key` | Rendering |

Signals: `enabled_changed(enabled)`, `profile_changed(profile)`.

## External control (Iris and Sen)

The module has no network code; a host adapter sets the properties above. In Iris, `IrisEo`
(`scripts/iris/iris_eo.gd`) is that glue and `IrisEoSen` (`scripts/iris/iris_eo_sen.gd`) publishes one
`iris.EoCamera` object (`project/types/stl/iris/eo.stl`) per camera on the publish bus: `eo_free` for the free-fly
camera and `eo_<view>` for every host view.

| `iris.EoCamera` member | EOSensor |
|---|---|
| `camera` [static] | "free" or the view's name |
| `enabled` [writable] | `enabled` (EO and thermal exclude each other on a camera) |
| `profile` [writable], `availableProfiles` | `load_profile()`, `available_profiles()` |
| `focalLengthMm`, `horizontalFovDeg` [writable]; `focalLengthMinMm`, `focalLengthMaxMm` | `focal_length_mm`, `set_horizontal_fov_deg()`, `focal_length_range()` |
| `focusDistanceM` [writable] | `focus_distance_m` (0 = auto) |
| `gainMode` (`automatic` / `manual`), `manualGainDb`, `exposureTimeS`, `exposureCompensationEv` [writable] | the exposure properties |
| `visibilityKm`, `turbulence` [writable] | the atmosphere properties |
| `stages` [writable] (`EoStages`: one bool per stage, camelCase) | `set_stage()` |
| `status` (`EoStatus`, every 0.5 s while enabled) | `get_status()`: gain, exposure time, f-number, FOV, sun visibility, mean level, focus, GPU time |

Iris writes back what the camera really uses (clamped values), so the host reads the result of its writes. Host
views (`SensorView` with `sensorType: eo`) get an EO camera automatically, keeping the host's field of view
(`stages.geometry` off; the focal length follows the view); the SensorView's `gain` and `bright` become an exposure
compensation (log2 gain + 2 x bright EV).

## Performance

Measured on the reference GPU (RTX 2080 Ti), 1920x1080, vsync off and no frame cap (`tests/test_eo.gd`), the sun in
view:

| Profile | GPU time per frame |
|---|---|
| Generic HD daylight EO (colour) | 1.05-1.12 ms |
| Generic long-range EO (mono, narrow FOV) | 0.76-0.79 ms |
| Legacy CCD tracker (mono, PAL interlaced) | 0.41-0.42 ms (768x576 sensor) |
| HD profile on Iris' own scene (`main.tscn`, Huelva) | 0.96-0.97 ms |

Per pass (HD, sun in view, `effect.profile_passes = true`, which splits the passes and adds its own overhead: 1.4 ms
in all): optics 0.25, blur 0.15 (both directions), down 0.06, flare 0.32 (0.25 of it the starburst of other bright
areas), meter 0.10, up 0.04, sensor 0.25, ISP 0.08, video 0.16 ms. With vsync or a frame cap the GPU lowers its clock
and the same work reports up to about 3 times longer.

## Limits

- Exposure is simulated in the pipeline (electrons, AGC), not with `CameraAttributesPhysical`: Godot's physical
  camera exposure needs physical light units, a project-wide setting, and would change the host's whole lighting.
- The vertical field of view follows the sensor; the horizontal one is the viewport's aspect ratio (a 4:3 sensor on
  a 16:9 window shows more on the sides rather than letterboxing).
- The colour buffer is taken as the scene's radiance (one luminance scale); the haze adds to whatever the host's sky
  and aerial perspective already do. A host that draws its own atmosphere should start with `visibility_km = 0`
  and add haze only when it wants more than its sky gives (Iris does).
- Sun occlusion uses the depth buffer: what is drawn hides the sun (clouds drawn as a compositor effect without
  depth do not).

## Tests

- `tests/test_eo.gd` (headless in CI: profiles, optics, stages, enable / disable restore, toggles, two cameras, the
  Iris glue and Sen adapter; windowed: images, toggles one per frame, sun glare, narrow zoom, GPU time; `iris`: on
  Iris' own scene).
- `tests/probe_eo.gd`: screenshots of the test scene (`tests/eo_test_scene.gd`) in set situations (sun in view,
  behind the tower, glints, zoom, night, stages), with the AGC state and per-pass times:
  `godot --path project -s res://tests/probe_eo.gd -- <dir> [shots] [profile=<name>] [passes]`.
