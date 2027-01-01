# World, sky and weather

The world comes from the `cesium_godot` addon of [godot_twin](https://github.com/Sanmopre/godot_twin). Iris sets it
up in `main.tscn` and exposes its settings on the [debug panel](debug-panel.md).

## Terrain: 3D Tiles

- **Tilesets.** Any `tileset.json` on disk or [on a web server](#terrain-from-a-web-server) (photogrammetry, CDB exports, city models; for example the output of
  [spain_tileset_generator](https://github.com/Sanmopre/spain_tileset_generator)). `tileset` in
  `sen_configuration.yaml` names it. Tiles load on worker threads, with level-of-detail selection for every view
  together, vertex colours and per-feature metadata.
- **Floating origin.** A georeference keeps the world origin at the camera, so everything stays precise anywhere on
  Earth (engine coordinates are 32-bit; positions are kept as ECEF doubles).
- **View distance.** The 3D Tiles maximum screen-space error sets how detailed distant terrain is. The
  `viewDistanceQuality` level changes it ([Global settings](../configuration/global-settings.md)).
- **Soft changes of detail.** A finer or simpler version of a tile fades in over the old one (`lod_fade_seconds` of the
  node `LocalTileset`, 0.4 s).
- **Loading screen.** While the first tiles load, a loading screen with a progress bar covers the view. The progress
  is paced by how long the last start took (kept in `user://loading.cfg`); it reaches 100 % only when no tile has
  loaded for a while.

Tilesets of the tileset generator reach 200 km past their area with coarse land, coasts and sea, so that the horizon is a real one. It
costs little: a few dozen tiles are loaded at a time. The generator's option `--horizon` sets the distance.

## Terrain from a web server

`tileset` can be an address, so one machine holds the tiles and any number of Iris load what their cameras need:

```yaml
tileset: "https://tiles.example.org/world/tileset.json"
```

Any web server that gives out files will do. To try it on one computer, in the folder of the `tileset.json`:

```
python -m http.server 8003
```

The address is then `http://127.0.0.1:8003/tileset.json`.

**The cache.** Iris keeps the tiles on disk (`tilesetCachePath`, up to `tilesetCacheMegabytes`), so a place seen before
loads without downloading it again. At every start it asks the server whether the `tileset.json` changed. If it did,
or once a tile is older than `tilesetCacheCheckHours`, Iris asks for the tile again, and the server sends it only if it
is a new one. A tileset rebuilt without a new root `tileset.json` shows up after those hours at the latest; to see it at
once, delete the folder.

**Without the server** Iris uses the tiles on disk, whatever their age. For those it does not have, it keeps trying for
five minutes; after that, the place stays coarse until Iris starts again.

**A password.** `https://name:password@tiles.example.org/...` works with servers that ask for one (basic
authentication). It is not in the log, in what Iris publishes or in the cache, but it is in the configuration file.
Over plain `http` anybody on the way can read it.

The debug panel shows the downloads on its **Rendering** page.

## Atmosphere, sun, moon and stars

- A **physically based sky** (Hillaire 2020): blue by day, sunsets, twilight, a moonlit sky at night.
- **Aerial perspective**: haze over distant terrain, coloured by the sun's position.
- The **real sun and moon** positions for any date, time and place, including the moon's phase, and about **9000
  real stars** (Yale Bright Star Catalogue). The `CelestialClock` keeps the date and time (UTC); its `time_scale`
  speeds it up for time-lapses.
- **Automatic exposure**, so day, twilight and night all look right. The lights are in physical units, pre-exposed:
  a flare or an explosion at night lights its surroundings, at noon it barely shows.

## Visibility and fog

The Atmosphere's **Weather** group also sets how far you see:

| Setting | Default | Meaning |
|---|---|---|
| `visibility` | 0 | Meteorological visibility (m) near the ground, from haze; 0 = clear air |
| `haze_top` | 1500 | Height (m) up to which the haze is uniform (it thins above) |
| `fog_visibility` | 0 | Visibility (m) inside the fog layer; 0 = no fog |
| `fog_base`, `fog_top` | 0, 800 | Fog layer base and top (m above the ellipsoid) |

Haze and fog are part of the sky, the aerial perspective and the clouds alike: from above the fog, buildings and
hills poke out of a white sea; inside it, the light dims and the exposure follows. At night the fog glows with the
city's light. The EO sensor keeps its own visibility.

**Mist in the valleys** lies on the floor of real valleys, found from the terrain itself, and leaves the ridges free:

| Setting | Default | Meaning |
|---|---|---|
| `valley_fog_visibility` | 0 | Visibility (m) in the mist; 0 = none. 200 to 500 looks like a dawn in autumn |
| `valley_fog_depth` | 90 | How deep it is in a valley (m); on plains it is thinner |

**Desert dust** (calima) takes the blue out of the light: the sky turns yellow to orange, the sun pale, the land brown. A host gives it
with the haze types `dust` and `sand`.

| Setting | Default | Meaning |
|---|---|---|
| `dust_visibility` | 0 | Visibility (m) in the dust; 0 = none. 10000: a yellow haze, 2000: an orange sky |
| `dust_top` | 3000 | Height (m) up to which the dust reaches |

**Brown air over towns**: on calm days a low dome of haze hangs over large towns, seen best from outside. Iris takes the towns
from its map of night lights (Iberia and its surroundings), so no tiles are needed there. `town_haze` (0.4; 0 = none) sets how bad the day is; wind and rain clear it.

**Dust devils** turn over bare dry fields on hot sunny days with little wind (node `DustDevils`: `amount`, `warm`, `most_wind`).

## Sunbeams and the shade of mountains

Clouds and mountains keep the sun from the air behind them, not only from the ground: beams fan out under broken clouds, and valleys
lie in blue shade at sunrise while the peaks are lit. Mountains also shade the land beyond the 6 km of the sun's shadow map.

| Setting | Default | Meaning |
|---|---|---|
| `sunbeams` | 1 | Shade in the air; 1 = as in reality, 0 = off |
| `mountain_shade` | 1 | Mountains take part, in the air and on distant land |
| `street_beams` | 1 | Light shafts between houses and trees within 250 m, in haze, dust and mist |

The beams need something in the air to show: with `visibility` around 10 to 30 km they are strongest. The terrain within 32 km counts;
Iris draws it from above into a map of heights, again after every 4 km of flight.

## Volumetric clouds

Up to three cloud layers and a cirrus sheet around the globe, lit by the sun, the moon and the sky and hazed like
the terrain, drifting with the wind. Their shadows darken the sunlit ground, and an overcast greys the light.

| Setting | Default | Meaning |
|---|---|---|
| `cloud_type` | cumulus | The main layer: one of the [kinds of cloud](#kinds-of-cloud) |
| `cloud_floor`, `cloud_ceiling` | 1500, 6000 | Cloud base and top, metres above the ellipsoid |
| `coverage` | 0.82 | About 0.7 scattered, 0.85 broken, 1 overcast |
| `density`, `extinction`, `sharpness` | 1, 0.04, 1 | Cloud density and edge softness |
| `wind` | (8, 2) | m/s towards east (x) and north (y) |
| `resolution_divider` | 2 | Cloud buffer resolution: 1 full, 2 half, 4 quarter |
| `max_distance` | 150000 | Clouds farther than this (m) are not drawn |
| `extra_layers` | none | More layers: type, amount (FEW, SCT, BKN, OVC), base, top |
| `shadow_strength` | 0.9 | Cloud shadows on the ground; 0 = off |
| `reflection_size` | 384 | Width of the picture of the clouds for reflections; 0 = reflections show a clear sky |
| `halo` | 1 | Ring of 22° around the sun or the moon in cirrus, with the two bright spots beside a low sun |
| `rainbow` | 1 | Rainbow opposite the sun in sunlit rain |

**In reflections**: the sea, lakes, wet streets and windows mirror the clouds, and the light of the sky under an overcast is grey. Iris
draws the clouds all around the camera into a small picture for that, some rows in each frame.

On the debug panel, the **Weather** page has the main settings and the **Clouds** page adds and removes layers.

### Kinds of cloud

| Type | Looks like | Usual height (m) |
|---|---|---|
| `CUMULUS`, `STRATOCUMULUS`, `STRATUS`, `CUMULONIMBUS` | Heaps, rolls, a grey lid, [storms](#thunderstorms) | 500 to 12000 |
| `ALTOCUMULUS` | Mackerel sky: rows of small white puffs | 3000 to 5000 |
| `ALTOSTRATUS` | An even grey veil, with the sun as a blurred patch in it | 3000 to 6000 |
| `LENTICULAR` | Smooth lenses, one or several on top of each other, that stand still in the lee of mountains while the wind blows through them | 4000 to 7000 |
| `SEA_FOG` | Banks of fog on the sea that reach a little over the coast and into bays | 0 to 200 |
| `CIRRUS` | Streaks of ice | 8000 to 10000 |
| `CIRROCUMULUS` | Fine ripples and grains, high up | 7000 to 9000 |
| `CIRROSTRATUS` | A thin white veil with a halo around the sun | 8000 to 10000 |

The last three are thin sheets: one of them is drawn at a time. Lens clouds look for the mountains around the camera, and sea fog for the
coast, in a map of the world's heights that comes with Iris; where there are no mountains there are no lenses.

## Thunderstorms

A cloud layer of the type **cumulonimbus** is made of single storms: a tower with heads like a cauliflower, up to an **anvil** that drifts
downwind, and a dark flat base. In a [weather of one place](../sen/consumed.md) it is one storm in the middle of the area; as a
layer of the whole scene there is a storm here and there, more with the amount. Give it the height of a real one: base 1500 to
2000 m, top 10000 to 13000 m. Rain hangs from it in curtains that the wind slants.

**Lightning** comes with it (node `Lightning`): most flashes light the cloud from within, some go to the ground with a branched channel and
light the land around.

| Setting | Default | Meaning |
|---|---|---|
| `flashes_per_minute` | 9 | For each storm; 0 = no lightning |
| `ground_share` | 0.35 | The share that goes to the ground |
| `brightness` | 1 | 1 = as in reality: a flicker by day, the whole land at night |

Several computers showing one scene draw the same flashes. **Storm ahead** on the debug panel's **Weather** page puts a storm 35 km in front
of the camera.

## Night

After sunset the city lights up from the tileset's own data. **Every street lamp lights the ground under it**, from the street
in front of the camera to the far end of the town: the nearest ones with a real light, all others with a cheap pool of light
of the same size. Each street has the colour of its lamps, sodium orange, warm or neutral white. **Shop windows and signs** shine until
the shops close, bars until late. **Windows** of the building facades light up, more in the evening than at 4 am (local solar time). The
city's light **glows on the fog and the clouds**. The exposure keeps the scene readable, so lamps and windows stand out without glare.

Towns are seen from far away: beyond the loaded tiles their **lights go on to the horizon**, up to 160 km, and a **dome of light**
stands over them in the sky. Both come from what satellites see at night (Iberia in detail, the dome anywhere on Earth), so near a big city
the stars fade, and in the mountains the sky is dark. Settings on the debug panel's **Lights** page (Night lights).

The **Milky Way** is where it belongs among the stars, from the map of the Gaia satellite. The **Moon** is NASA's map of the real one: it shows its
true phase, tilt and slow rocking, and a thin crescent shows the rest of the disc in the light of the Earth.

Detailed districts have their own pictures of **lit rooms** behind the windows, in four groups that go on and off with
the same share of lit windows.

## Bounced light and reflections

Sunlit walls and paving light the shaded side of a street, in their own colour, and places that see little of the sky
(narrow streets, courtyards, under a balcony) get less of its light. **Windows reflect the street** in front of them, also
the part behind the camera, instead of an empty sky. At night the light of lamps bounces the same way.

The node `BouncedLight` works it out while Iris runs, nothing is baked. It draws small pictures of the surroundings (one a
frame, about 20 in all), turns them into two boxes of voxels around the camera (192 m wide with 1 m voxels, 768 m wide
with 4 m voxels) and follows rays through them. It does so again when the camera has moved on, when the sun has moved half
a degree, or when tiles have loaded. Farther away than the larger box, surfaces get the light of the whole sky.

| Setting | Default | Meaning |
|---|---|---|
| `enabled` | on | Bounced light and reflections |
| `strength` | 1 | 1 = as in reality, 0 = none |
| `reflections` | on | Windows and other smooth surfaces reflect the surroundings |
| `mirror_distance` | 4 | New pictures for the reflections every so many metres |
| `volume_distance` | 16 | The light is worked out again every so many metres |
| `sun_step` | 0.5 | ... and when the sun has moved by so many degrees |

They are on the debug panel's **Lights** page. The quality levels `globalIlluminationQuality: low` and
`reflectionQuality: low` switch them off ([Global settings](../configuration/global-settings.md#scalability-levels)). It
takes about 350 MB of video memory. Models of entities get it too.

## Shadows and shade

The sun's shadow map covers up to 6 km, so it cannot hold what is only a few centimetres high. Two features of Godot 4.8 add
that at close range:

- **Contact shadows**: small shadows where things touch, such as kerbs, ledges, wheels, feet and leaves. They are found on the
  screen, from the picture's own depths: only what is in the picture casts one. `shadowQuality` in the
  [global settings](../configuration/global-settings.md) sets their length, and `medium` and `low` switch them off. A light
  can do without them (`shadow_contact_shadows_allow` of the light).
- **Shade with the colour of its surroundings** (multi-bounce occlusion): in a corner, light goes to and fro between the
  walls, so a light wall stays light there and a dark one gets dark. The project setting is
  `rendering/lights_and_shadows/multi_bounce_occlusion/enabled`; it is read once, at start.

## Shade by day

The Atmosphere exposes for ground in the full sun. In a narrow street most of the image is in the shade, up to five
times darker, so the main camera **adapts**: it brightens such an image by up to `max_gain` (node `EyeAdaptation`), and
leaves bright images and the night as they are. It works on the finished image, so sensors are not affected.

Clouds over a street count no more than blue sky (`sky_cap`), so they do not darken it. Images that are mostly sky keep
their clouds as they are. Near the ground the sun itself gets the shadow of the clouds over the camera, so houses' shade
does not get it a second time; from 80 m to 400 m away the shadows of other clouds appear on the ground as before.

## Precipitation and wind

The Atmosphere's **Weather** group (precipitation type: rain, hail or snow; intensity; wind speed and direction;
particle scale) drives particles around every camera. They follow each camera's motion in ECEF, so the floating
origin does not drag them.

## Trees and crops in the wind

The trees, orchards, vines and fields of the tiles move in the same wind: trunks lean and swing, boughs rise and fall, leaves flutter, and gusts
travel through a street or run over a field of corn. Their shadows move with them, and so does the picture of the infrared camera. It works
on tilesets made before this version.

The node `PlantWind` does it, on the debug panel's **Weather** page:

| Setting | Default | Meaning |
|---|---|---|
| `breeze` | 2 m/s | The least wind in the trees while no host gives one: air is seldom quite still |
| `strength` | 1 | How much they move, compared with what is natural for the wind |
| `easing` | 3 s | How long they take to follow a change of the wind |

Trees farther away than about 170 m are pictures and stand still, as do hedges and potted plants. Heights and lines of sight take the trees at rest.

## The ground close up

The aerial photo of the terrain has pixels of 25 or 50 cm. Up close, scanned surfaces lie over it: grass, dry grass, soil, grit, stones, pine needles,
leaves, sand and rock. The land-cover map of the tileset says what is where, and the photo gives the colour, so from the air nothing changes. Steep
ground becomes rock, seen from the side instead of a stretched photo. Node `GroundDetail`, debug panel page **Weather**:

| Setting | Default | Meaning |
|---|---|---|
| `strength` | 1 | How much of the scans shows; 0 is the photo alone |
| `relief` | 0.9 | How deep the light finds the surface |
| `rock` | 1 | Rock on steep ground |

## Grass, bushes and stones

Around the camera there is what a photo from above cannot show: grass and wild oats, poppies, daisies and thistles, low bushes, ferns, fallen leaves and
twigs under trees, stones, boulders, and ledges of rock on steep slopes with rubble at their feet. The photo decides where: grass where it is green or
straw, bushes where it is dark, boulders where it is pale. All of it takes the colour of the ground there. Nothing grows on roads, roofs and water.

- The grass moves in the wind of [the trees](#trees-and-crops-in-the-wind), and a helicopter close to the ground lays it flat in waves that run outwards.
- Every plant and stone has its place on the Earth: it is there again when you come back, and on every computer of a
  [multi-channel](multi-channel.md) display.
- It reaches 150 m for grass, 260 m for bushes and 560 m for ledges, around the main camera. Other views, heights and lines of sight know only the ground.

`foliageQuality` of the [global settings](../configuration/global-settings.md) sets how much there is: nothing at `low`, everything from `epic`. The node
is `GroundCover`; `detail` (0 to 1) is the same on the debug panel. From 700 m above the ground on it does nothing.

## Seasons

The date of the simulation decides what the land looks like: meadows are green in spring and straw in summer, corn grows, ripens and is ploughed under,
broad-leaved trees turn yellow in autumn, stand bare in winter and get fresh leaves in spring, fruit trees blossom. Pines, holm oaks and olive trees stay green.
Without data of its own the ground follows a calendar for the climate of inner Spain, moved by the latitude; the Atlantic north keeps its green summer,
and south of the equator it is the other half of the year.

Tilesets of spain_tileset_generator made since January 2027 carry the greenness of every month, measured by the Sentinel-2 satellites (`seasons/` beside
`tileset.json`). Then the ground follows it field by field: irrigated land stays green in August. A tileset over the web has only the calendar.

Node `Seasons`, debug panel page **Weather**: `strength` (0 is the photo as it was taken) and `fixed_day`, a day of the year to show whatever the date is.
Trees of older tilesets keep one picture for all seasons far away.

## Windows with rooms behind them

Buildings outside the detailed districts carry pictures of windows. Near the camera Iris sets those windows back in the wall and shows a room behind the
glass: homes with furniture, offices with desks and lamps in the ceiling. Move along a street and the rooms move behind their windows. It needs a
tileset made with the façades of this version; older ones look as before.

The node `FacadeRooms` does it, on the debug panel's **Light** page:

| Setting | Default | Meaning |
|---|---|---|
| `relief_distance` | 90 m | Up to here windows are set back in the wall |
| `room_distance` | 260 m | Up to here there are rooms; farther away the glass is dark |
| `room_brightness` | 0.5 | How bright the rooms are by day, compared with the wall outside |
| `steps` | 14 | More is sharper and slower |
| `enabled` | on | |

## Wet and white ground

Rain and snow change what they fall on: the terrain, streets, roofs, trees, street furniture and parked cars of the tiles.

- **Rain** darkens surfaces and makes them shine. Walls get less of it than the ground, more on the side the wind comes from.
  **Puddles** fill where the ground is low, along kerbs and in worn hollows, and mirror the street; drops make rings on them.
- **Snow** covers what looks up, in patches at first, and hides stains and road markings. Steep roofs keep less of it.
- What is **under a roof**, an awning, a bridge or a balcony stays dry; under trees some of it gets through. This is known up
  to 128 m from the camera; farther away everything that looks up gets wet or white.
- **Afterwards** the ground dries, faster with sun and wind, the puddles last. Snow melts to slush and puddles.

The node `GroundWeather` does it, on the debug panel's **Weather** page:

| Setting | Default | Meaning |
|---|---|---|
| `automatic` | on | The rain and snow of the Atmosphere fill and empty the three values below. Off: they stay as you set them |
| `wetness`, `puddles` | 0 | 0 to 1: the film of water, and how full the puddles are |
| `snow_depth` | 0 | Snow on level ground (m, up to 0.5) |
| `speed` | 5 | How many times faster than in reality. In reality (1) heavy rain wets a street in 2 minutes and fills its puddles in 20, and heavy snow covers it in 10 |
| `thaw` | 1 | Snow that melts in an hour when none falls (cm); 0 = frost, it stays |
| `enabled` | on | |

If it already rains or snows when Iris starts, the ground starts as after an hour of it. Puddles and patches are fixed to the
Earth, so they are in the same place on every computer.

### Snow line and ice

- `snow_line` of the Atmosphere is the height above the sea where snow begins (m; below 0: none). Above it rain falls as snow and the
  snow lies, below it it rains. The border is about 180 m wide and uneven: patches first, then a closed cover.
- On slopes to the north the snow reaches down 180 m farther (`north_slopes`), and on sunny ones it ends higher.
- `ice` of `GroundWeather` (0 to 1) lays ice in patches on roads, runways and other hard ground: dark and smooth where water froze,
  grey where it is rough. With `automatic` on, water on the ground freezes by itself when the air is below zero.

### Thickness, tracks and vehicles

Snow is not only a colour: it raises what it lies on by its depth. Roofs, kerbs, walls, benches and parked cars get a white edge
that grows with it, boughs carry a line of it, and level ground rises. Glass, leaves and thin things keep less.

- **Tracks.** Wheels roll two lines with the blocks of the tread into it, and feet leave the marks of ball and heel, where they
  step. The newest 6,000 marks stay, in a square of 64 m around the camera they are drawn; 5 cm of new snow fill them, and
  they go with the snow.
- **Road vehicles** (`rpr.GroundVehicle`) get white on their roofs, bonnets and boots, less the
  farther and faster they drive. They also get [wet, dusty and muddy](vehicles.md#rain-dust-mud-and-snow).
- **Aircraft, ships and external vehicles** carry snow, water and dust too, in a thin layer over their own materials. An aircraft
  that takes off loses its snow.

| Setting of `GroundWeather` | Default | Meaning |
|---|---|---|
| `thick_snow` | on | Off: snow is only a colour |
| `tracks` | on | Wheels and feet leave tracks |

Limits: heights and lines of sight know the
ground without its snow; a track is a shade and a hollow in the look of the snow, not in its shape.

## Rain on the lens or windscreen

When it rains, drops gather on the glass before the image. They bend what is behind them, grow, run down in streaks and leave a film.
The node `CameraGlass` does it, for the main image, the computers of a wall, and every view of a host:

- A **lens** turns with its camera. A **windscreen** is fixed to what carries the camera, so the look turns behind it, and two
  wipers sweep it.
- **Airflow**: from about 15 m/s the air pushes the drops, from 40 m/s it drives them outwards in lines, and tears the large
  ones off: above 100 m/s little stays. A gimballed camera of a fast aircraft has almost no water in front of it.
- After the rain the glass dries in a minute and a half, in 12 s at 30 m/s.
- **Ice** grows in from the edges, **dirt** (dust, specks, streaks) shines against the sun. Both are set, not simulated.

| Setting | Default | Meaning |
|---|---|---|
| `kind` | lens | What stands before the main image: none, a lens, or a windscreen |
| `automatic`, `wetness` | on, 0 | The rain at the camera wets the glass; off: `wetness` (0 to 1) stays as you set it |
| `fixed_airspeed` | -1 | Speed of the air at the glass (m/s); below 0 that of the camera, against the wind |
| `wipers` | automatic | Off, intermittent (every 5 s), slow, fast, or as fast as the rain needs |
| `ice`, `dirt` | 0 | 0 to 1 |
| `enabled` | on | |

A host sets it per view with `glass` of `iris.BaseView` (`ViewGlass`). Without it, the main image has the glass set in Iris, and the camera
of a sensor its own lens. Infrared cameras have no glass.

## Things that move by themselves

Tilesets made after 31 December 2026 say what moves in them (the material's `extras.motion`, described in the tileset generator's
`docs/guide/moving.md`); older ones stand still, as before. The wind is that of the Atmosphere, with the gusts that trees feel.

- **Wind turbines** look into the wind and turn: from about 2 m/s, at full speed from 8 m/s, stopped in a storm. Small ones turn faster.
- **Flags** hang in calm air and fly in wind, **windsocks** fill (level from 15 knots), **power lines, wires, garlands and washing** swing.
- **Fountains**: the jets fall, the water ripples.
- **Traffic lights** go through a round of 60 s: green, amber, all red, the crossing street; those for walkers blink before red. One after the other along a
  street, as a green wave. They follow no traffic, and no host sets them.
- **Moored ships and floating jetties** rise and fall with the [tide](#ocean), and sway a little in the swell.
- **Chimneys** smoke and **cooling towers** steam: the plume rises, bends with the wind and widens, steam dries sooner in dry air. Chimneys
  of homes only smoke when it is cold, about one in three at 0 °C.

| Node | Setting | Default | Meaning |
|---|---|---|---|
| `TileMotion` | `breeze` | 2 m/s | The least wind |
| | `easing`, `turbine_easing` | 3 s, 60 s | How long flags and wires take to follow the wind, and turbines its direction |
| | `turbine_speed` | 16 | Revolutions a minute of a rotor of 90 m at full power |
| | `traffic_lights` | on | Off: the lamps stay as the tileset has them |
| | `enabled` | on | |
| `ChimneySmoke` | `strength` | 1 | How dense |
| | `homes` | 0.35 | Share of the homes' chimneys that smoke at 0 °C |
| | `most` | 24 | Plumes drawn at once, the nearest and largest first |
| | `enabled` | on | |

All computers that show a scene draw the same moment of it. Heights, lines of sight and collisions know the things at rest.
Smoke and steam are not in the infrared picture, and cast no shadow.

## Ocean

The sea of the tileset's water layer gets **FFT ocean waves**: four cascades (1500, 250, 67 and 17 m) of a
JONSWAP/TMA spectrum, with whitecaps and foam. Each cascade fades into surface roughness where it gets finer than a
pixel, so the sea does not sparkle from altitude. The sea state follows `sea_wind` (m/s: 5 slight, 10 moderate, 15
rough, 20+ very rough), or the Atmosphere's wind when stronger.

On **beaches**, waves come in, close up, break in patches, leave foam that dissolves, and run up and down the wet sand.
The sea state sets their height. A beach is sand in the terrain's land-cover map next to the sea, with nothing built on it, that
the open sea reaches: quays, piers, moles, rocks and harbour basins have no surf. Iris finds the coast from the sea tiles' open
edges and builds the distances to the coast and to the beaches in an 8 km square around the camera.

**Quays and moles** stop the waves. Behind them the water is calm, as far as the wind of the moment leaves it in their lee: turn the
wind and another basin gets the swell. Ships feel the same calm water. The tiles say which walls reach down to the sea
floor (the property `solid_outline`); piers on piles let the waves through. `lee_strength` of the ocean's material sets how much
calmer it gets, 0 switches it off.

Around an area of the tileset generator the sea goes on in the horizon, as the same water.

**Swell** comes from a storm far away: long, smooth waves with a direction of their own, whatever the wind here. The wind's waves run on top of
them. Ships ride them, moles keep them out, and the surf gets slower and higher.

**Tides** raise and lower the sea. By default Iris works out the astronomical tide of the place and the hour from the measured
tides of 38 ports of the Peninsula, the Balearic and Canary Islands, Ceuta and Melilla: up to 4.5 m between low and high water in the north, a few
centimetres in the Mediterranean. Low water bares wet sand on the beaches and the foot of quays and piers. Moored ships and floating jetties go up
and down with it, and HAT/HOT requests get the sea's height of the moment. It needs a tileset whose sea floor rises to the beach
(`sea/sea.json`); in older ones the sea stays at its mean height. Weather raises the real sea too, by some decimetres: that is not in it.

**Colours**: in such a tileset the water shows what the aerial photo shows without its surf and boats: sand in the shallows, rock, dark seagrass,
and the brown water off a river's mouth.

| Setting of `Ocean` | Default | Meaning |
|---|---|---|
| `swell_height` | 1 m | Significant height of the swell; 0: none |
| `swell_period` | 11 s | Between two crests: 7 s from nearby, 20 s from the other side of an ocean |
| `swell_from` | 300° | Direction it comes from |
| `tide_mode` | automatic | Automatic, fixed (`tide` metres over the mean sea) or none |

All of them are in the debug panel, page World. A host sets them with [`netn.WaterSurface`](#weather-from-the-host). Real values of an hour can be read
from the free forecasts of the Copernicus Marine Service, which needs an account; Iris does not fetch them itself.

## Rivers, lakes and dams

`InlandWater` (node of `main.tscn`) moves the water of rivers, lakes and reservoirs:

- **Ripples** as steep as the wind makes them. Gusts run over the water as dark patches, between them it lies smooth.
- **Current**: the surface of a river drifts downstream, faster where it falls. At bridge piers and rocks it heaps up, parts and leaves a
  wake. The tiles say where they stand (property `in_water`).
- **Dams**: water falls down the spillway and foams in the basin at its foot.
- **Waves on lakes** and wide rivers, as high as the wind raises them over a few kilometres of water: a few centimetres in a breeze, a third
  of a metre in a storm. Ships rock on them.
- **Wakes**: ships leave their V of waves and a trail of foam here as on the sea.

| Setting | Meaning |
|---|---|
| `wave_strength` | How steep the ripples are; 1 is natural for the wind, 0 flat |
| `breeze` | Wind on the water (m/s) when the weather has less; 0: only the weather's |
| `gusts` | How uneven the wind is on the water, 0 to 1 |
| `current` | Speed of the rivers (m/s) |
| `lake_waves` | How high the lakes' waves are; 1 is natural for the wind, 0 leaves only ripples |
| `wakes` | How many piers and rocks have a wake, the nearest ones; 0 is the cheapest, 48 the most |
| `dam_discharge` | Share of the spillway's gates that are open, 0 (dry) to 1. They open from the middle outwards |

All of it follows from the time, the wind and the place, so computers that share a scene draw the same water. The infrared camera shows
falling water at every gate, whether it is open or not. The reeds and rocks on the shores and the wet banks are in the tiles; they need a
tileset made with this version of the tileset generator or a newer one. Older ones still get ripples and current.

Iris can run for days: the waves repeat after an hour (every wave turns a whole number of times in it), and the time the wave
shaders count with starts again there without a jump, so its 32 bit number never loses the phase of the short waves.

## Floods

`FloodWater` (node of `main.tscn`) lets the rivers over their banks. Its water stands as high as Spain's official flood maps say (SNCZI), for
the flood that comes once in 10, 100 and 500 years: brown, with eddies and streaks of foam where it runs fast. Ships leave wakes in it,
helicopters blow it up in spray, and HAT/HOT requests answer with its surface.

| Setting | Default | Meaning |
|---|---|---|
| `flood` | 0 | 0: none; 1: the 10 year flood, 2: 100 years, 3: 500 years. Between them the water is between them, so it can rise and fall |
| `current` | 1 | How fast it runs, compared with what its slope gives |

It needs a tileset with flood maps (`flood/flood.json`, in areas of Spain whose rivers were studied); anywhere else the setting does nothing.
Limits: the maps have cells of 25 m, buildings don't dam the water, it does not get into rooms, and nothing floats away. The infrared camera shows it as water.

## Runway and warning lights

The lamps of the tileset (glTF `extras`: `light`) stay points of light at any distance, and behave as the real ones do:

- **PAPI**: each of the four units is white above its angle and red below it, 3.5° down to 2.5°. On a 3° slope the
  pilot sees two white and two red; four red mean too low, four white too high. The angle is that of each camera, so every view
  sees its own colours, and a sensor of another aircraft too.
- **Runway lights** show each direction its colours: green threshold towards the approach, red end from the runway, the
  yellow and red of the last part of the runway.
- **Warning lights**: red lamps on wind turbines, pylons, masts, chimneys and tall buildings. Those of the tall ones flash 40
  times a minute, all together, by the computer's UTC time: images side by side flash in step when their clocks agree.
  Wind turbines flash white by day.

How far a lamp is seen follows its strength and the haze and fog. `light_emission_scale` of the node `LocalTileset`
makes them all brighter. The tileset needs to be made with a tiler that writes the behaviour of the lamps (its README, "Lights");
the lamps of older tilesets shine to all sides, as before.

## Refinery flares

Tiles of refineries carry flares with a still flame (surface material `flame`, layer `industry` of the
[tileset generator](https://github.com/Sanmopre/spain_tileset_generator)). The node `GasFlares` (`scripts/entities/effects/gas_flares.gd`)
gives each one a flame that moves and a light at the burner that flickers and, at night, lights up the units around it. The movement
follows the scene's clock, so it is the same on every computer of a wall. The flares are the light group `industry/flares`, and the
infrared camera shows them as burning gas.

## Switching lights

A host switches or dims lights through the [`control` object](../sen/published.md):

- `setLightGroup(group, level)`: a **group**, by its path. `airport/SVQ/09-27/papi` is one PAPI, `airport/SVQ/09-27` a
  runway, `airport/SVQ` an airport, `obstruction` all the warning lights, `district/<name>` a detailed district,
  `city/street_lamps` and `city/windows` the rest of the city, `tunnel/lamps` the lamps of road tunnels, `heliport/<code>/perimeter` the
  lights of a helicopter pad, `heliport/<code>/windsock` the lamp at its windsock. `lightGroups` lists those in the loaded tiles.
  `resetLightGroups()` turns everything on again.
- `setLightArea(area)`: the street lamps, lanterns, windows and rooms in a **circle on the ground**, such as a
  neighbourhood without power. Up to 16 areas; `removeLightArea(name)` gives the light back. Runway and warning lights follow
  their groups only.

The debug panel's **Lights** page has buttons for the main groups.

## Time of day

Set the date and time on the debug panel's **Time** page (UTC, ±1 h / ±6 h steps, a time-lapse button), or through
the `CelestialClock` node.

A host sets them with an `ig_interface.CelestialSphere` object on `ig.env`: `currentTime` (UTC) and `frozen`, which stops the
clock. Between two updates the clock runs on by itself, and it is only set again when it is off by more than half a second,
so one update a second is enough. When the object goes away, the clock runs on from there.

## Weather from the host

A host sets the weather with the objects of [NETN-METOC](https://github.com/AMSP-04/NETN-FOM) on `ig.env`:

| Object | Property | In Iris |
|---|---|---|
| `netn.Weather`, `netn.LandSurface`, `netn.WaterSurface` | `wind` | Wind of the precipitation, the sea, the clouds, the trees and the crops. `direction` is where it comes from |
| | `humidity`, `temperature` | When aircraft make [vapour](vapour.md): those of everywhere, not of one place |
| | `precipitation` | Rain (also freezing rain), hail or snow; 8 mm/h or more is the full intensity |
| | `visibilityRange` | `visibility`, the haze |
| `netn.LandSurface` | `snow` | Its `depth` lies on the ground, whatever falls. See [Wet and white ground](#wet-and-white-ground) |
| | `moisture` | Dry, wet (small puddles), flooded or heavily flooded (large ones), whatever falls |
| | `haze` of the kind fog, ice fog, steam fog or mist | The fog layer, with `visibilityRange` as the visibility in it, or else the one that follows from `density` |
| `netn.WaterSurface` | `seaState` | `sea_wind`. A stronger wind still raises the sea further |
| | `swell` | Height, period (or the one that follows from the wavelength) and direction of the swell. `direction` is where it runs to |
| | `tide` | Height of the sea over its mean, instead of the automatic tide |
| `netn.TroposphereLayer` | `cloud`, `layer` | A cloud layer: up to three, and one sheet of cirrus. `noCloud` in every layer is a clear sky |
| | `haze` of those kinds, `layer` | The fog layer, with its base and top |
| | `wind` | The drift of the clouds, instead of the wind at the ground |

Several objects are put together as NETN says: the average wind, snow before hail before rain with the average intensity, the
shortest visibility. What no object says keeps Iris' own value, which also comes back when the objects are gone.

### Weather of one place

An object with a `geoReference` counts only there: a storm over one town, fog in a valley, snow in the mountains.

![A storm of 12 km over the mountains, inside of it, and a place with snow on the ground](../images/weather_places.jpg)

| `geoReference` | The place |
|---|---|
| `GeodeticCircle` | Its circle |
| `GeodeticQuadrangle` | Its rectangle |
| `GeodeticPolygon` | An ellipse or a rectangle around it, whichever is closer to its shape |
| `GeodeticLocation` | 5 km around it |
| An entity or a feature | Not used |

- Objects with the same `geoReference` are one weather, put together as above. What they do not say is as everywhere else.
- Clouds, rain, haze and fog of a place are seen from outside too. The rain hangs below the clouds like a curtain, and the clouds
  cast their shadow. Every camera has the rain or snow of the place where it is, and the infrared camera sees it too.
- The ground gets wet or white there, and only there.
- The weather begins softly: the border is a fifth of the radius wide, from 300 m to 4 km, and uneven.
- NETN says that conditions that overlap are averaged. Here a place takes the place of the weather of everywhere, as a clear
  sky around a storm would halve it otherwise. Where two places overlap, the later one counts.
- Up to 4 places wet or whiten the ground, and up to 10 layers of clouds, rain, haze and fog are drawn. The nearest ones go first.
- The sea, sheets of cirrus and the drift of the clouds are the same everywhere.

### Snow line, ice, lens clouds and sea fog

NETN has no words for these. A host publishes an object of the class `iris.WeatherDetails` on `ig.env`, for the whole scene; each property
may be left out:

| Property | In Iris |
|---|---|
| `snowLine` | Height above the sea (m) where snow begins. See [Snow line and ice](#snow-line-and-ice) |
| `ice` | Ice on roads and runways, 0 to 1 |
| `lensClouds` | `base`, `thickness` and `amount` of lens clouds over the mountains |
| `seaFog` | `thickness` and `amount` of the fog on the sea |

`iceCondition` of `netn.LandSurface` puts ice on the ground as well, also for one place.

### The weather of a real day

Iris can take the weather of a chosen day and hour from the American forecast model GFS: wind, clouds, rain, snow, the snow on the ground, the snow
line, visibility and temperature at the camera. It is free, needs no account, and goes from 2021 to two weeks from now.

- `iris.exe -- --weather=2021-01-09T12:00` starts with that day (UTC); on the debug panel, the **Weather** page has a field for it.
- A host process of its own sends it to any Iris over Sen, without a window:
  `godot --headless --path project -s res://scripts/weather/send_weather.gd -- --weather=2021-01-09T12:00 --place=40.42,-3.70`

The date of the scene changes with it, and the weather follows the clock from hour to hour. The files come from the archive
[NOAA GFS](https://registry.opendata.aws/noaa-gfs-bdp-pds) over the internet, about 6 MB for three hours of weather, and are kept on the disk. The model
has one value for every 50 km: it knows the front that passes, not the shower over one village. On several computers only the main one asks.

Not used yet: pressure, tides, currents and waves. Heights above mean sea level are taken as heights above the ellipsoid.
