# How the sensor pictures are made

Infrared and electro-optical pictures come from real cameras with known faults: lenses that blur, air that shimmers, detectors that are uneven,
electronics that stretch the greys, and an encoder that throws away what does not fit into the data link. This page explains every model that
Iris uses for them, in the order in which the light and the signal pass through it, with its formula, its settings and its limits.

- What the two cameras are for, and how a host uses them: [Sensors](sensors.md) and [EO camera](eo-camera.md).
- How close the pictures come to real ones: [Compared with real footage](#compared-with-real-footage).

![Infrared turret at night, 1.8 km, field of 1.08 degrees](../images/sensor_night_car.jpg){ width="49%" } ![The same turret with its widest field](../images/sensor_night_wide.jpg){ width="49%" }
![Day camera at 9.3 km, field of 0.37 degrees](../images/sensor_day_9km.jpg){ width="49%" } ![The same with its widest field](../images/sensor_day_wide.jpg){ width="49%" }

Code: `project/addons/iris_ir` (infrared), `project/addons/iris_eo` (electro-optical), `project/addons/iris_sensor` (what both share: turbulence, motion, video, symbols).

## The way of the signal

| Step | Infrared | Electro-optical | Shader |
|---|---|---|---|
| 1. The scene | Temperature and emissivity of every surface, by a heat model | Iris' picture in linear light, in electrons | `ir_twin_shader.gd`, `eo optics.comp` |
| 2. Surroundings | Walls, trees and vehicles shelter a surface from the cold sky | In the lighting already | `radiance.comp` |
| 3. The air | Transmission and own radiation in the band | Haze | `radiance.comp`, `optics.comp` |
| 4. Turbulence | The same model in both: shimmer and blur | | `air.comp` |
| 5. Movement | The same model in both: smear during the integration | | `moved.comp` |
| 6. Lens | Diffraction and aberrations | The same, with glare, ghosts, distortion, vignetting | `blur.comp`, `optics.comp` |
| 7. Detector | Lag, noise, fixed pattern, drift, its own reflection, ADC | Shot and read noise, fixed pattern, Bayer mosaic, smear, ADC | `detector.comp`, `sensor.comp` |
| 8. Greys | Histogram, local contrast, detail enhancement, polarity | AGC, knee, gamma, sharpening | `display.comp`, `video.comp` |
| 9. Video | The same model in both: analogue line, or MPEG-2 encoder and decoder | | `analog.comp`, `codec.comp` |
| 10. Symbols | Drawn over the picture | | `turret_symbols.gd` |

Each step is a stage that can be switched off, by itself, from the debug panel, from code or over Sen ([settings](#settings)). To see what one of them does, switch only that
one off.

## The warmth of things

The temperature of a surface comes from a heat model of its material ([Infrared](sensors.md#infrared)). Four things make it look like a real place rather than like a
map of materials:

**Nothing has one temperature.** Soil is damp in places, sand is loose or pressed, asphalt is patched. `IRMaterials.UNEVEN` says how uneven each material is at night (1 sigma):
1.1 K for sand, 1 K for soil, 0.65 K for open land, 0.55 K for grass, 0.5 K for asphalt and concrete, 0.35 K for plaster, 0.12 K for water. The twins draw it from six layers of
noise, from 80 m down to 6 cm, the strongest at 4 m. Layers finer than a pixel drop out, so nothing flickers far away. In the sun the unevenness grows with the
difference between sunlit and shaded ground: 10 % more for each kelvin.

**The aerial photo helps.** By day dark surfaces take more sun and are warmer. At night what is darker in the photo than its surroundings is still a little warmer (up to 1.2 K): it
took more sun, or it is damp or overgrown.

**Ground types peter out.** The land-cover map has squares, and nature has no steps: the edge between two kinds of ground is frayed by up to one square.

**Gardens and paving.** Land that the map calls built up is asphalt here and lawn there. Iris looks at the colour of the photo: grey is paved and keeps the warmth of the day, green and brown is grown
over and cools. That is why streets stand out at night.

**Leaves are as warm as the air.** Wind blows through a crown, so the two sides of a leaf differ little (`IRMaterials.LEAVES`), and trees look soft instead of glittering. The low growth of a land-cover map counts as ground,
not as leaves.

**What stands around a surface counts.** The heat model works in the open, where a surface loses heat to the sky, which is 20 to 60 K colder than the air on a clear night. Under a car,
beside a wall or below a tree part of that sky is hidden. For each pixel Iris looks along eight directions in the depth picture, six steps each, up to `exchange_reach_m` (6 m) away:

```
share hidden in a direction  = sin²(elevation of what stands there over the surface) × nearness
warmer by                    = mean over the directions of  share × (T of what stands there − T of the sky as a black body) × h_r / (h_r + h_c)
mirrored                     = (1 − emissivity) × share hidden × (radiance of the air − radiance of the sky)
```

`h_r` is the heat lost by radiation and `h_c` that lost to the wind, so the effect is strong on a calm clear night and weak in the wind or below clouds. It gives the soft warm borders at the
foot of walls, the warm ground below parked cars, and bare metal that no longer shows a black sky when it stands in a street.

**Cars are thin sheets over a lining.** Behind roof and doors lie foam and cloth, so little warmth reaches the sheet from inside (backing `lined`, 1.5 W/(m² K)). On a calm clear night the roof falls some 5 K
below the air, and is often the coldest thing in the picture, while the sides see half the sky and stay 2 to 3 K below. Paint has no mass to keep the warmth of the day in, so its colour does not matter at night.

**Engines.** A vehicle that runs becomes warm with a time constant of 4 minutes and cools with one of 40 (`GroundVehicleDriver.warmth`, 0 to 1; it runs while it moves, has its lights on, or the host
says so with `powerPlantOn`). Warm, over what the weather makes of it: hood +2 K, +7 K at its middle, grille and bumper +22 K, floor +16 K, tyres +11 K and rims +20 K, end of the exhaust
+40 K, glass +1 K, the rest of the body +1 K. Buses have their engine at the back.

**Seen through a long lens.** Iris draws and moves what is far away in less detail. For a turret that would be wrong: with a field of view of 1° a car at 2 km is as large as one at 25 m. Vehicles and people
therefore count as far away as they look (`EntityBehaviour.apparent_distance`), and show their full model, turning wheels and engine heat there too.

**The climate moves in steps.** An aircraft flies over hills and valleys, but the land it looks at does not change its temperature for that: the model takes a new height of the ground only after 75 m, and a new place
after 10 km.

## The air in between

**Infrared.** Extinction grows with water vapour, aerosols and rain, each with its own scale height, and with the square root of the path for the lines of the gases:

```
tau     = exp(−k d) × exp(−k_line √(d in km))
radiance = tau × surface + (1 − tau) × Planck(T of the air on the way)
```

Distant things therefore do not become dark: they go towards the temperature of the air, and their contrast shrinks. Smoke, dust and steam are mixed in by [their own line](sensors.md#infrared).

**Electro-optical.** See `haze` in the [stages of the EO camera](eo-camera.md#the-pipeline).

## Turbulence

Warm air bends light. Over kilometres through a narrow field of view this is what limits a turret: the picture swims, and details melt. Iris computes it from the geometry of the
view (`iris_sensor/shaders/air.comp`), the same for both cameras:

1. **Strength of the air by height** `h` over the ground (Hufnagel-Valley above, the heated surface layer below):
   `Cn² = s² × (1.0e-13 × (h / 2)^(−4/3) + 2.7e-16 × exp(−h / 1500))`, in m^(−2/3), where `s` is the setting `turbulence` (0 none, 1 a hot day over land, 3 strong).
2. **Fried parameter** of a spherical wave along the slant path, eight steps: `r0 = (0.423 k² ∫ Cn² u^(5/3) dz)^(−3/5)` with `k = 2π / wavelength` and `u` from 0 at the target to 1 at the camera.
   Air near the camera does most of the harm.
3. **Wander** of each part of the image: `tilt² = 0.182 (D / r0)^(5/3) (wavelength / D)²` for a lens of diameter `D`.
4. **Blur** of a short exposure: `blur² = (0.416 wavelength / r0)² − tilt²`.

The wander is not the same everywhere. Patches as wide as the lens, seen at the distance of the target, move each their own way, larger ones together, and the wind across the line of sight carries
them through the picture: that is the shimmer. A longer wavelength suffers less (`r0` grows with the power 6/5), so long-wave infrared stays steadier than the day camera, as in reality.

Settings: `turbulence`, `wind` (from the scene), `aperture_mm` of the profile.

## Movement

The detector collects light for a while: `integration_ms` in infrared, the exposure time in the EO camera. Iris knows the place of every pixel in the frame before (from the depth picture and the two camera poses,
`moved.comp`) and averages along the way that it moved in that time, with up to 24 samples. It comes from the camera's own turning and moving. Things that move by themselves in the scene do not smear.

Uncooled detectors do not integrate; they have a time constant (`time_constant_ms`, 8 to 12 ms) and drag a trail behind hot things.

## Lens

The point spread function is a Gaussian with the width of diffraction and aberrations together:

```
sigma = √( (0.42 × wavelength / D / angle of a pixel)² + aberration_px² + turbulence² )   in pixels
```

`D` is `aperture_mm` of the profile, or focal length over f-number without it. That matters for turrets: at the narrowest of their fields (0.36°) a pixel sees 5 µrad, less than the diffraction of a 170 mm lens in
the infrared, so the picture is soft however good the focus is. Iris gives the same softness for the same lens.

Turrets do not zoom continuously in the infrared. `fields_deg` lists their fixed fields of view, and Iris takes the nearest to what is asked for.

## Detector

| Model | Infrared | Settings |
|---|---|---|
| Noise in time | Normal, each pixel and frame, in radiance, from the noise-equivalent temperature | `netd_mk` |
| Columns and rows | One amplifier per column: streaks that change each frame | `column_noise_mk` |
| Fixed pattern | Each pixel has its own gain and offset | `fpn_gain`, `fpn_offset_mk` |
| Drift | The pattern comes back after a correction | `drift_mk_per_min`, `nuc_interval_s`, `nuc_duration_s` (the shutter that freezes the picture) |
| Narcissus | A cooled detector sees itself in its own lenses: a soft dark patch in the middle | `narcissus_mk` |
| Dead and hot pixels | | `dead_pixel_fraction` |
| ADC | 14 bits over the range of the scene | `adc_bits`, `scene_range_c` |

The detector of the EO camera counts electrons: shot noise `√N`, read noise, dark current, pattern, Bayer mosaic and its demosaicing with their colour noise (`chroma_noise`).

## Greys

A scene has thousands of steps of radiance, a screen 256. How a camera chooses gives its pictures their character more than anything else does:

1. **Plateau histogram.** Grey levels go to the temperatures that are common. No bin may count more than `plateau` of the pixels, so that an even sea or sky does not take all of them.
2. **Linear span.** From the 0.5 to the 99.5 percentile, damped over time (`damping`). A fire or a flare does not stretch it beyond six times the span of most of the picture, unless it fills more than 3 % of it. `histogram_share` mixes the two.
3. **Local contrast.** The picture is divided into 8 × 6 parts. Each has its own clipped histogram table (64 levels, no steeper than `local_limit`), and every pixel takes a mix of the four nearest: the method known as
   CLAHE. `local_share` says how much of it goes into the picture. This is why real turrets show detail on a cold meadow and on a hot engine at once.
4. **Detail enhancement.** What differs from a blurred copy is added again, `detail_gain` times. The width of that blur (`detail_px`) is visible: 2.5 pixels sharpen, 9 pixels leave the dark halo around hot things that is typical of
   turrets. It never adds more than 16 % of the span times `detail_gain`, so hot things get no glowing border.
5. **Level.** A picture that is nearly all of one temperature, a cold meadow with one warm engine, would be all white or all black. With
   `middle` the short side of the span is drawn out until the mean has at least that grey (and at most one minus it).
6. **Polarity and palette.** White hot, black hot, or colours. Nothing of the above is redone: black hot is the same picture turned round.

## Symbols

With `"symbols": "turret"` in its profile a camera draws what the operator of a turret sees: date and UTC, mode, channel, focal length, polarity, the arrow to north, scales of azimuth and elevation, the place and height of the aircraft
and of the target, slant range and the reticle. All of it comes from the camera's real pose and the real distance in the middle of the picture. The letters are made of 5 × 7 dots with a dark border, and small corners show what the next narrower field of view
would see. They are drawn over the finished picture, so the encoder's faults do not reach them. Stage: `symbology`.

## Video

What people know as the look of real footage is to a good part its encoder. Iris has one (`SensorVideo`, `iris_sensor/shaders`), and it works like a real one: it codes, decodes, and predicts the next frame from what it decoded.

**The analogue line** of older cameras (`analog.comp`): limited bandwidth (`line_blur_px`), the echo after an edge (`line_ringing`), lines that start late (`line_jitter_px`), noise with its streaks (`line_noise`), and two fields, whose lines
are 1/50 or 1/60 s apart (`interlaced`): moving edges show a comb.

**The digital encoder** (`search.comp`, `codec.comp`, `rate.comp`):

| Step | How |
|---|---|
| Colour | Luma at full, colour at half the resolution (4:2:0, BT.709) |
| Blocks | Macroblocks of 16 × 16 pixels, transform blocks of 8 × 8 |
| Movement | For each macroblock: a search of ±32 pixels in a picture at a quarter of the size, then ±4 pixels, then half pixels, against the last **decoded** frame |
| Decision | A macroblock unlike anything in the last frame is coded by itself (intra) |
| Transform | Cosine transform of what is left after the prediction |
| Quantiser | The matrix of MPEG-2 for intra blocks, a flat one for the rest: fine detail is thrown away first |
| Rate | The bits of each frame are estimated, a complete one may take four times as many as the others, and the quantiser of the next one follows so that `bitrate_mbps` is kept: fast movement makes the picture coarse, stillness lets it recover |
| Complete frames | Every `gop` frames one is coded by itself. The picture changes a little each time: it "breathes" |
| Deblocking | `deblocking` 0 leaves the blocks of MPEG-2, 1 smooths their edges like H.264 |

The frames between those of a slow sensor (`frame_rate_hz`) repeat the last one.

Not simulated: lost packets, B frames, and the entropy coding itself (its bits are estimated, not written).

## Settings

### Stages

| Infrared (`IrStages`) | EO (`EoStages`) | Step |
|---|---|---|
| `exchange` | | What stands around a surface |
| `turbulence` | `turbulence` | Shimmer and blur of the air |
| `motionBlur` | `motionBlur` | Smear during the integration |
| `localContrast` | | Grey levels of each part of the picture |
| `analogue` | `analogue` | The analogue line |
| `compression` | `compression` | The encoder |
| `symbology` | `symbology` | Symbols (off unless asked for) |

The other stages are listed with [the infrared](sensors.md#infrared) and [the EO camera](eo-camera.md#the-pipeline).

### Profiles

A host chooses a camera with `profile` of its `iris.InfraredSensor` or `iris.ElectroOpticSensor` (a name of this table, or of a file of the configuration folder), and a field of view with `horizontalFovDeg`.

| Profile | Camera |
|---|---|
| `turret_mwir_hd` | Cooled medium-wave turret of about 2009: 1280 × 720, fields of 26.7°, 5.4°, 1.08° and 0.36°, 170 mm lens, MPEG-2 at 3.5 Mbit/s |
| `turret_lwir_1999` | Scanning long-wave turret of the nineties on analogue video: 640 × 480, two fields |
| `drone_lwir_640` | Uncooled camera of a small drone: 640 × 512, long wave |
| `Turret colour HD` (EO) | Day camera of the same turret: 1280 × 720, up to 1004 mm |

Profiles without a `video` section and without the new keys give the same kind of picture as before.

### Keys of an infrared profile

| Key | Meaning |
|---|---|
| `aperture_mm` | Diameter of the lens; 0: focal length over `f_number` |
| `fields_deg` | Fixed horizontal fields of view, the widest first |
| `integration_ms` | Time for which the detector collects light |
| `narcissus_mk` | The detector's own reflection |
| `interlaced` | Two fields |
| `agc.detail_px` | Width of the detail enhancement |
| `agc.local_share`, `agc.local_limit` | Local contrast: its share and how steep it may get |
| `agc.middle` | Grey that the mean of the picture has at least, 0 to 0.5; 0 leaves it where the span puts it |
| `video.bitrate_mbps`, `video.gop`, `video.quantiser`, `video.deblocking` | The encoder |
| `video.line_blur_px`, `video.line_ringing`, `video.line_jitter_px`, `video.line_noise` | The analogue line |
| `symbols` | `reticle` or `turret` |

In EO profiles the keys of the encoder and of the line are in the section `video` without the prefix.

## Compared with real footage

Iris was set against footage of real turrets: for each clip the camera in Iris had the same field of view, slant range, height and turn as the real one. For the clips of 2009 these numbers come from the video itself, which
carries the camera's pose and lens in every frame (MISB ST 0601). The 1999 video has none; its geometry was judged by eye.

The places are not the same. The clips of 2009 show a test range in Alberta, those of 1999 a village on an island in the Caribbean; Iris shows the San Juan reservoir west of Madrid at the same season and sun. So the
pictures were compared by how they look and not pixel by pixel.

| Clip | Camera | Field | Distance | In Iris |
|---|---|---|---|---|
| Night car | Medium wave, black hot, 2009 | 1.08° | 1.6 to 1.8 km | `turret_mwir_hd`, a parked car on a dirt road |
| Vehicle close up | The same | 0.36° | 2.1 to 1.7 km | The same, in a dry meadow |
| Village | Long wave, white hot, 1999 | 2.2° | 1.2 km | `turret_lwir_1999`, houses at a street, before sunrise |
| Day, close | Colour, 2009 | 0.37° | 9.3 km | `Turret colour HD`, car and trees |
| Day, wide | The same | 26.7° | 8.3 km | The same, lake and hills to the horizon |

The village, real on the left (U.S. Coast Guard, public domain) and Iris on the right:

![A village at night through a turret of 1999, real and in Iris](../images/sensor_village.jpg)

The vehicle close up in Iris, at 1.9 km through a field of 0.36°, engine and tyres hot, roof colder than the meadow:

![A car at night from 1.9 km](../images/sensor_night_close.jpg)

### Measured

| Clip | Greys apart, before | Greys apart, now | Spectrum apart, before | Spectrum apart, now | Flicker, real | Flicker, before | Flicker, now |
|---|---|---|---|---|---|---|---|
| Night car | 39.5 | 18.5 | 1.29 | 0.56 | 1.0 | 9.4 | 2.1 |
| Vehicle close up | 23.4 | 14.7 | 1.60 | 0.62 | 2.1 | 17.8 | 2.1 |
| Village | 14.0 | 20.6 | 1.41 | 1.03 | 6.3 | 0.0 | 6.3 |
| Day, close | - | 14.2 | - | 0.46 | 2.1 | - | 1.0 |
| Day, wide | 11.8 | 18.2 | 0.97 | 0.43 | 0.0 | 2.1 | 1.0 |

"Before" is Iris as it was with the infrared profiles `mwir_long_range_1280` (2009) and `lwir_legacy_320` (1999), and with the drone's colour camera by day. No colour camera had a lens as long as
the close day clip needs (0.37°). Sharpness came closer in every clip, noise in every night clip. The grey levels came closer in both night clips of 2009, but not in the village
and the wide day view: there the numbers mostly compare what stands in the picture (a white road and palms, a dark forest and a wide lake).

- **Greys apart**: how far the distribution of grey levels must be moved to become that of the real clip, in steps of 255 (0: the same).
- **Spectrum apart**: root mean square difference of the two power spectra between 2 and 200 cycles per 512 pixels, in powers of ten (0: as sharp and as rich in detail as the real one).
- **Flicker**: change of a pixel from frame to frame in steps of 255, from noise and encoder.

Symbols and borders are left out. The numbers depend on what stands in the picture, so they say whether the character is right, not whether the picture is.

The hour matters as much as the camera. At half past midnight the lawns of the village still hold the day's heat and are lighter than the trees. Just before sunrise, the hour of the
real clip, they have cooled under the clear sky, while the leaves keep to the temperature of the air: light trees, dark lawns and black roofs, in both pictures. The haze of the two
day views is set by hand (`visibility_km` 140 and 110), because nobody wrote down the weather of 2009.

### What still differs

- **Content.** Iris has no pickup truck, so a small SUV stands for it. Real meadows show old tyre tracks, trodden paths and tufts that no data source knows.
- **Edges of roads** are cut sharply; real dirt roads peter out into the grass.
- **Trees** are clear shapes with holes, real ones at night are soft clouds.
- **Warm parts of vehicles** follow simple shapes round the engine. In reality every gap and grille shows.
- **The encoder's mistakes** of a bad radio link (lost packets, torn lines) are not simulated.

### Sources

- Clips of 2009: `Night Flight IR.mpg` and `Day Flight.mpg`, test files of the Motion Imagery Standards Board, from
  [samples.ffmpeg.org](https://samples.ffmpeg.org/MPEG2/mpegts-klv/). They come without a licence, so this page shows none of them.
- Clip of 1999: [NVG/FLIR Footage](https://www.dvidshub.net/video/758421/nvg-flir-footage), U.S. Coast Guard, public domain.
  The appearance of U.S. Department of Defense visual information does not imply or constitute its endorsement.
