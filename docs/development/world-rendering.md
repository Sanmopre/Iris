# How the world is drawn

Sky, clouds, night lights, weather and water are Iris' own addon, `project/addons/iris_world`. The tile loader
([godot_twin](https://github.com/Sanmopre/godot_twin)) brings the terrain and says which tiles are in view; `iris_world` draws the rest.
Until December 2026 this code was part of the loader (its history is there, up to commit 0ca55944). What a user sees and sets is in [World, sky and weather](../features/world.md);
this page is for who changes the code.

It takes three things from the loader: `TileNodes` (what is drawn now), `TileMaterials` (lines added to the shaders of the tiles) and
`GeoViews` (the scene's origin, placed once a frame).

## Sky, sun, moon and stars (atmosphere)

Iris includes a physically based atmosphere in `addons/iris_world/atmosphere/`:
- the sky (Hillaire 2020): blue by day, sunsets, twilight, and a moonlit sky at night;
- haze over distant terrain (aerial perspective);
- the real sun and moon positions for any date, time and place, including the moon's phase;
- about 9000 real stars (Yale Bright Star Catalogue);
- automatic exposure, so day, twilight and night all look right.

### Requirements

- **Forward+ or Mobile renderer.** The sky uses compute shaders. With the Compatibility renderer, or `--headless`, the `Atmosphere` node turns itself off and the scene keeps its normal sky.
- **The camera stays at the engine origin, and the georeference origin follows it.** All the sky maths assumes that the camera is at `(0, 0, 0)` and that +Y is "up" at the camera. The addon's **`GeoCamera`** does this for you ([how](https://github.com/Sanmopre/godot_twin#readme));
  - keep the `CesiumGeoreference`'s **Frame Type** on *Local Horizontal (East-Up-South)*, the default.

### Tuning (Atmosphere exports)

| Group | Export | Default | Meaning |
|---|---|---|---|
| Light levels | `sun_illuminance_lux` | 120000 | Sunlight above the atmosphere |
| | `full_moon_illuminance_lux` | 0.3 | Full-moon light above the atmosphere (scaled by phase) |
| | `milky_way_brightness` | 1 | 1 = as bright as in nature (5e-4 cd/m² where it is brightest) |
| | `moon_max_display` | 1.6 | Brightest the Moon's disc is drawn, so that its seas can be seen |
| | `airglow_luminance` | 0.0002 | Faint glow of the moonless sky; raise it for brighter nights |
| Exposure | `exposure_key` | 0.85 | Brightness of a white surface at noon |
| | `day_brightness` | 1.6 | How much brighter the picture is developed by day, as cameras do (1 = not at all); nights and sensors do not change |
| | `adaptation` | 0.65 | 0 = fixed exposure (black nights), 1 = nights as bright as day |
| | `min_brightness` | 0.03 | Lowest brightness of a white surface at night; 0 = physically dark |
| | `adaptation_speed` | 1.5 | Eye adaptation speed (1/s); 0 = instant |
| | `ambient_scale` | 1 | Sky light on surfaces; a little over 1 stands for the light that sunlit walls and paving throw into shaded streets (leave it at 1 with **BouncedLight**) |
| | `exposure_override` | 0 | If > 0, fixed exposure in display units per lux |
| Display | `sun_disk_scale` | 0.02 | Brightness of the sun disk (1 = physical, blinding) |
| | `star_brightness` | 1 | Star brightness multiplier |
| | `moon_scale` | 1 | Moon disk brightness multiplier |
| Aerial perspective | `aerial_perspective_strength` | 1 | Haze over terrain: 0 = off, 1 = physical |
| | `aerial_perspective_max_steps` | 16 | Haze ray-march quality |
| Weather | `visibility` | 0 | Meteorological visibility (m) near the ground, from haze (Koschmieder, 3.912 / extinction); 0 = clear air |
| | `haze_top`, `haze_fade` | 1500, 300 | Height (m) up to which the haze is uniform, and how fast it thins above |
| | `fog_visibility` | 0 | Visibility (m) inside the fog layer; 0 = no fog |
| | `fog_base`, `fog_top` | 0, 800 | Fog layer base and top (m above the ellipsoid) |

The haze is part of the air (its LUTs are rebuilt when it changes): the sky, the sunlight and the aerial perspective all see it. The fog layer is a spherical shell drawn analytically in the aerial perspective pass, lit by the sun, moon and sky through it (diffuse transmission) and by the city's light from below (`ground_glow_luminance`, set by NightLights); inside it, the light and the exposure dim as under an overcast.

The air itself (Rayleigh, Mie, ozone, ground albedo, thickness) is in the `AtmosphereParameters` resource.

Three more nodes work with it:
- **EyeAdaptation** (`atmosphere`, `camera`) brightens the image of one camera by up to `max_gain` when most of it is dark, by day only: the Atmosphere exposes for ground in the sun, which leaves a narrow street in the shade almost black. It uses the camera's automatic exposure, so what is rendered, and what the sensors read, stays the same.
- **BouncedLight** (`atmosphere`, `georeference`, `tileset`, `camera`) adds the light that sunlit surfaces throw at each other, the share of the sky that each place sees, and windows that reflect the street. It is worked out around the camera while the scene runs (nothing baked), and works with the floating origin, which Godot's SDFGI does not. See the head of `atmosphere/bounced_light.gd` for how. Set `ambient_scale` to 1 with it. It changes the shader behind the tiles' `StandardMaterial3D`s, not the materials themselves. Forward+ only.
- **NightLights** lights street lamps, painted windows and rooms. A room is a glTF material with an emissive picture and `extras.lit_share` (0..1): it is dark by day, and lit at night while at least that share of all windows is.

From scripts:
- `Atmosphere.scene_illuminance_lux` and `Atmosphere.exposure` give the current light level;
- `CelestialLights` gives:
  - `sun_direction` / `moon_direction` (engine space);
  - `sun_azimuth_elevation` / `moon_azimuth_elevation` (degrees);
  - `moon_phase`.

## Volumetric clouds

`addons/iris_world/clouds/` adds a volumetric cloud layer around the globe, lit by the atmosphere (sun, moon and sky) and hazed like the terrain. The cloud shape and ray march follow SunshineClouds2 (MIT, see `LICENSE_SunshineClouds2.txt`). The noise lives in Earth-fixed space, so the clouds stay put while the floating origin moves, and drift with the wind in simulated time.

Add a **VolumetricClouds** node next to the `Atmosphere` node and set its `atmosphere`, `georeference` and `clock`. It adds its compositor effect to the same WorldEnvironment, after the haze.

| Group | Export | Default | Meaning |
|---|---|---|---|
| Layer | `cloud_type` | cumulus | The main layer's type: cumulus, stratocumulus, stratus, cumulonimbus |
| | `cloud_floor`, `cloud_ceiling` | 1500, 6000 | Cloud base and top, metres above the ellipsoid |
| | `coverage` | 0.82 | ~0.7 scattered, ~0.85 broken, 1 overcast |
| | `density`, `extinction`, `sharpness` | 1, 0.04, 1 | Cloud density and edge softness |
| | `wind` | (8, 2) | m/s towards east (x) and north (y) |
| Lighting | `anisotropy`, `powder`, `ambient_strength` | 0.6, 0.5, 1 | Silver lining, dark edges, sky light |
| Quality | `resolution_divider` | 2 | Cloud buffer resolution: 1 full, 2 half, 4 quarter |
| | `max_distance` | 150000 | Clouds further than this (m) are not drawn |
| | `accumulation` | 0.8 | Temporal smoothing; 0 = off |
| More layers | `extra_layers` | [] | `CloudLayer` resources: type, amount (FEW, SCT, BKN, OVC, which sets the coverage), base, top, density. Up to three volumetric layers in all, and one cirrus layer, drawn as a sheet at its base |
| | `cirrus_opacity`, `cirrus_scale` | 0.55, 40000 | Cirrus sheet opacity and streak size (m) |
| Shadows | `shadow_strength` | 0.9 | How much the clouds' shadow darkens the sunlit ground; 0 = off |
| | `shadow_extent`, `shadow_map_size` | 40000, 512 | Side (m) and resolution of the shadow map, a square under the camera |

```gdscript
clouds.extra_layers = [
	CloudLayer.make(CloudLayer.Type.STRATOCUMULUS, CloudLayer.Amount.BROKEN, 1200.0, 1700.0),
	CloudLayer.make(CloudLayer.Type.CIRRUS, CloudLayer.Amount.SCATTERED, 9000.0, 9500.0),
]
```

The cloud shadow map holds the sunlight's transmittance through every layer, for a square on the plane of the lowest cloud base; the aerial perspective pass darkens the sunlit share of each surface with it, and the clouds' shadow at the camera dims the exposure and greys the ambient light.

After a camera jump, call `reset_history()` on the node to discard the temporal history.

**Storms.** A `CUMULONIMBUS` layer is not cut out of noise like the others: `storm_at()` in `cloud_shaders.gd` finds the storm a point belongs
to (the middle of a `WeatherArea`, or one of a grid of 48 km squares, some of them empty) and `storm_density()` gives it a tower, an anvil and
a dome. `storms_near()` works out the same storms in GDScript with the same `storm_hash()`: change both together. `scripts/weather/lightning.gd`
asks it, decides each flash from the storm's id and the time (`flash_of()`, no state), and hands what glows to `VolumetricClouds.flashes`.

**Lenses, sea fog and the map of the world.** `IrisRelief` reads heights and coasts from `clouds/data/relief.png` and `world_relief.png` (made by
`tools/make_relief_data.py`), on a worker thread. `VolumetricClouds._with_lenses()` turns a `LENTICULAR` layer into single lenses in the
lee of the peaks around the camera; each is a layer of the march with its own place, size and number of plates. `SEA_FOG` gets a picture of the
distance to the coast around the camera (`coast_map`, only in shaders built with `VALLEYS`). `CloudLayer.is_sheet()` says what `sheet()` draws instead of the march.

**Veils.** Rain, haze and fog of an area, scene-wide rain, the air over towns (`IrisTowns`, from the map of night lights) and the
mist in the valleys are layers of the march too (`VEIL`, `VALLEY`), with a colour, a slant for falling rain and the strength of its rainbow.

**The clouds around the camera.** Water, glass and wet ground mirror the engine's radiance cubemap, which only the sky shader fills, so clouds that
exist only in a compositor effect are missing there. `PANORAMA` is the march once more, into a small picture of all directions above the horizon
(across the azimuth, up the root of the elevation), an eighth of its rows in each frame. `atmosphere_sky.gdshader` lays it over the sky in the cubemap
pass only; the light of the surroundings comes from the same cubemap and greys with it.

## Shade in the air (sunbeams)

`SunShade` (`atmosphere/sun_shade.gd`, made by the Atmosphere) knows for any point whether the sun reaches it:

1. An orthographic camera draws the land from above, 64 km wide, once every 4 km of flight or when tiles have come in; `HEIGHTS` turns its depth into a
   1024 x 1024 map of heights.
2. `SHADE` finds for each texel the height below which it lies in the shade of the ground, for the sun as it stands: ten passes, each
   twice as far towards the sun. It runs again when the sun has moved 0.1°.
3. The clouds' shadow maps say what they leave of the light: the one of 40 km, and a coarse one of 160 km drawn every sixth frame.

`LOOK_UP` has the functions for shaders (`light_past_ground`, `light_past_clouds`), `add_uniforms()` their four bindings. The aerial perspective stays as it is,
evenly lit; a pass at half the resolution (`SHADED`) follows each ray in 20 steps and adds up the light that is *missing* there, and the full picture
takes it out, from neighbours at the same distance. `VALLEYS` makes a map of the lowest ground within 1.3 km for the mist.
Light shafts between houses need finer shadows: near the camera, in haze and less than 200 m above the ground, Godot's volumetric fog draws them from the sun's shadow map.

## Night lights

`addons/iris_world/atmosphere/night_lights.gd`: add a **NightLights** node and set its `atmosphere`, `tileset` and `clock`. As the sun goes below `lights_on_elevation` (2°) it lights what the tiles already carry:

- **Street lamps**: instanced models (EXT_mesh_gpu_instancing) at least `min_lamp_height` tall, made of `lamp_surfaces` (the tiler's `surface_material` `light`) and not already emissive; the post may be of another material when the light is right above its foot. The lamp's head glows (`lamp_luminance`, cd/m²), each lamp gets a glow sprite that stays a few pixels wide and fades out at `sprite_fade` (m), and the `lamp_lights` lamps nearest the camera get a SpotLight3D (`lamp_intensity`, cd, inverse square) that lights the street below; each light follows its lamp's tile every frame (the floating origin moves the world under the camera). On screen the head and glow are at most `lamp_max_display` and a white street under a lamp at most `lamp_pool_max_display`, so the raised night exposure does not turn them into glare.
- **Points of light** (`night/light_points.gd`): the tiler writes every street lamp and shop as a light of its own (groups `city/street_lamps`, `city/shops`), so all lamps of a town are known, not only those whose models are loaded. They have the colour of their street, and their `light_intensity` says how high they hang (8 m × √(intensity / 9)). Where a tileset has them they take over from the models.
- **Pools of light** (`night/light_pools.gd`, `pool_map_size`): a map around the camera of the light that all lamps without a real light throw on level ground, drawn from above in one go. It holds four squares, 768 m to 49 km wide, and the height of the lamps, so that roofs stay dark. It is drawn again when the camera has moved on or lamps come or go. The materials of the tiles add it through `TileMaterials` (order 5).
- **Distant towns** (`night/town_map.gd`): `data/town_lights.png` holds the light seen by satellites and the height of the ground (Iberia and its surroundings, 15″), `world_lights.png` the light of the whole Earth (4′). `night/far_towns.gd` scatters points of light from it where no tiles are (`far_towns`), hidden behind the Earth's horizon. `night/town_glow.gd` works out the dome of light (single scattering in air and haze after Garstang, on a worker thread, again every 1.5 km), which the sky's shader adds (`town_glow`, 1 = physical, but at most `town_glow_max_display` straight up on screen). It gives 5.7e-3 cd/m² over the centre of Madrid and 1e-4 in the mountains 60 km away.
- **Lit windows**: textured `window_surfaces` (plaster, stone, brick facades) get an additive pass that lights the glass of their texture (dark, bluish texels; plain facades have none). A share of windows lights up by the local solar time (`window_lit_by_hour`), chosen per window, wall and building; some are cooler (LED, TV). `window_luminance` (cd/m²), at most `window_max_display` on screen.
- **Lanterns**: every other lamp whose glass is a transparent or emissive material of `lamp_surfaces`, also when it is merged into the mesh of a tile, as in detailed districts. Each one gets an OmniLight3D (`lantern_intensity`, cd, reach `lantern_range`) that lights the walls and the street around it, up to `lantern_distance` from the camera. Flat panels at least `min_panel_width` wide are the lamps of tall road lights and get a SpotLight3D that lights the road below.
- **Floodlights**: the tileset's own lights whose group ends in one of `flood_groups` (`airport/<code>/apron`, the lamps on the tall masts of an airport) light the ground: one SpotLight3D for each mast, in the middle of its lamps and the way their lenses face (`flood_intensity`, cd, reach `flood_range`), with shadows near the camera (`flood_shadow_distance`).
- **Road tunnels** (`night/tunnel_lights.gd`): the lamps of tunnels (group `tunnel/lamps`) burn day and night. The 40 nearest within 130 m get a SpotLight3D (`tunnel_intensity`, cd) that shines down from their panel, so that the street over the tunnel stays dark, and a weak OmniLight3D that only the walls and ceilings of the tunnel see. By day the picture is exposed for the sun, in which a real lamp would be drawn black, so a white road under a lamp is kept between `tunnel_min_display` and `tunnel_max_display` on screen.
- **City glow**: the lamps around the camera light the fog and the clouds from below (`Atmosphere.ground_glow_luminance`); `exposure_weight` of their light counts in the exposure (little of it, or moonlight and stars would be black), and on screen they are at most `ground_glow_max_display`, so the night stays readable.

**Switching.** `set_light_group(group, level)` dims or switches off (0) a group: `city/street_lamps`, `city/windows`,
`district/<name>` for a detailed district, or any group of the tileset's own lights ([Airports](../features/airports.md)).
`set_light_area(name, latitude, longitude, radius, level)` does so for the street lamps, lanterns, windows and rooms in a circle
on the ground, up to 16 of them; `clear_light_area(name)` gives the light back. Lamp heads and rooms are switched mesh by mesh,
by its middle. Runway and warning lights follow their groups only.

Everything is in physical units times the Atmosphere's exposure: invisible by day, in proportion to the moonlight at night.

## Ocean (sea and surf)

`addons/iris_world/water/ocean/` draws the sea of a [tiler](https://github.com/Sanmopre/spain_tileset_generator) water layer (sea bodies tagged `osm_id = "coastline"` in the tile metadata) with FFT ocean waves and surf on the beaches; rivers and lakes keep the tileset's `water_material`. Needs the Forward+ or Mobile renderer.

Add an **Ocean** node and set its `tileset`, `georeference` and (optionally) `atmosphere`. It:

- gives each sea tile `ocean_material.tres` as it loads;
- runs a GPU wave generator (`fft/`, from [GodotOceanWaves](https://github.com/2Retr0/GodotOceanWaves) by 2Retr0, MIT, see `fft/LICENSE`): four cascades (1500, 250, 67 and 17 m) of a JONSWAP/TMA spectrum, sampled by the tile UV (metres east/north). The sea triangles are coarse, so the waves shade the surface (normals, foam) instead of moving it. Each cascade fades out where it gets finer than a pixel and becomes surface roughness, so the sea does not sparkle from altitude;
- sets the sea state from `sea_wind` (m/s: 5 slight, 10 moderate, 15 rough, 20+ very rough; default 12), or the Atmosphere's wind when stronger, which also gives the direction;
- adds a **ShoreField** that finds the coastline (open edges of the sea tiles; a ray through the terrain just outside tells the coast from a cut between tiles) and which of it is **beach**: sand (`beach_classes`) in the land-cover map of the terrain just inside the edge, with nothing built on it. Jump flooding turns both into distances in an 8 km square around the camera, and rays over the water give the share of the open sea's waves that arrives at each beach (none in a harbour or behind a mole). Needs `build_ray_data` (with `create_physics_meshes` alone it finds the coast but no beaches);
- draws **surf** on those beaches, and nowhere else. The fronts slow down and close up as the water gets shallow, each wave is a different height along its crest and breaks where that is ~0.8 of the depth, so the white water starts in patches; it leaves foam that dissolves into a torn net, and runs up and down over wet sand. Near the camera the wave mesh rises with it. Material parameters: `surf_period`, `surf_height` (calm and rough sea), `beach_slope` (a flatter beach breaks the waves farther out), `surf_width`, `swash_width`, `wet_sand_color`, `shallow_color`;
- draws all foam but the surf's with one picture, `foam.png` (`tools/ocean/make_foam.py`): the shader only knows how much of the water is under foam, and `foam_look()` tears that into a carpet or a net;
- adds a **WakeField**: the trails of ships. `add_wake(node, length, beam)` follows a node (its −Z is the bow) and records its track fixed to the Earth, in stretches of 48 points. `wake.gdshader` draws them from above into two pictures around the camera (2 km at 1 m, 12 km at 6 m a pixel): foam, the smooth lane, and the height of the ship's waves (Kelvin's pattern). A stretch is one mesh whose shader lets it age, so a long trail costs no work per frame. `release_wake(id)` when the ship goes: its trail stays and fades. A jump (the node placed elsewhere at once) ends the track and starts a new one;
- gives the **swell** a cascade of its own (4700 m, 256 waves a side): a narrow peak at `swell_period` around `swell_from`, scaled so that its significant height is the one asked for. The shore field has a second lee for it, since it comes from elsewhere;
- makes the waves of **lakes** in two small cascades (37 and 7.3 m) that only run while inland water is in view. `add_water()` takes another water material: it gets the ships' waves and wakes too;
- moves the whole sea with the **tide** (`tide_now`). `SeaTides` adds up the harmonic constituents of the ports around, nearest first, for the time of `clock`. Low water shows the sea floor of the tiles; the shader lets go of the surf's film there;
- takes the water's own **colours** from the tileset (`SeaColours`, `sea/colours.png`);
- adds **ShipWaves** (`ships/`): the water around the four nearest ships, stepped 30 times a second on the sea's clock by compute shaders. `ship_load.glsl` lets the hull (a map of its underside, `ShipHull`) push the water, `ship_spectrum.glsl` moves every wave length on at its own speed (deep water, exact, by FFT), `ship_resolve.glsl` makes foam and the pictures that `ocean.gdshader` adds to the sea. `sea_probe.glsl` reads the height of all waves under each ship's hull; the answer comes back a frame or two later and is carried on to the present. What ships do with it: [Ships on the water](../features/ships.md).

The ocean material carries the meta `water = true`, for tools that classify surfaces (e.g. terrain height queries).

## Weather (rain, hail, snow)

The `Atmosphere` node's **Weather** group (precipitation type, intensity, wind speed and direction, particle scale)
drives a `Precipitation` node: two particle boxes per eyepoint that tile space around each camera and move with the
camera's ECEF displacement, so the floating origin does not drag them.

**GroundWeather** (`atmosphere`, `georeference`, `tileset`, `camera`) is what they do to the ground, the roofs and everything else of the tiles:

- three stores, `wetness`, `puddles` and `snow_depth`, that the Atmosphere's rain and snow fill and that dry or thaw (`speed` times faster than
  in reality; `thaw`; `automatic` off keeps them as set; `fixed_wetness`, `fixed_puddles`, `fixed_snow_depth` from 0 on override them);
- a picture from above of the tiles, 256 m wide with 25 cm pixels, taken again when the camera has moved 40 m or tiles have loaded. It says what is
  sheltered, and where the ground is lower than around it: that is where puddles are. Cameras elsewhere, and farther than 128 m, have no shelter;
- `extras.surface_material` decides how much a surface takes (`KINDS`): no puddles on walls and leaves, no water on glass, little snow on people. The map
  sees vegetation with holes, so part of the rain falls through trees;
- its lines go into the shader behind each StandardMaterial3D through **TileMaterials**, which BouncedLight uses as well. A node with the four methods
  described there can add its own.

- **thick snow** (`thick_snow`): the vertices of what looks up go up by the depth, and those of its edges with them; the fragment shades the rim. The
  meta `plant` and `MOST_SNOW` say what carries less. Vehicles have the same in `vehicle_move.gdshaderinc` (`snowed`);
- **snow line** (`Atmosphere.snow_line`, `line_width`, `north_slopes`): `gw_lined()` in the shaders and `_above_line()` in GDScript are the same rule: change
  both together. `ground_at(latitude, longitude, height)` needs the height for it;
- **ice** (`ice`, `fixed_ice`): `gw_all()` gives it with the other three. It freezes by `air_temperature`;
- **tracks** (`tracks`): whoever moves over the ground calls `press_snow(from, to, width, shoe)`. **SnowTracks** keeps the newest 6144 marks with their
  places on the Earth and draws those within 32 m of the camera into a picture from above (3 cm a pixel), which the same lines read.

Test: `test_ground_weather.gd` in `project/tests` (needs a window or xvfb).

**PlantWind** (`atmosphere`, `georeference`, `tileset`) moves the trees and crops of the tiles in the Atmosphere's wind: trunks lean and swing, boughs
rise and fall, leaves flutter, gusts travel through the streets and run over the fields.

- `breeze` (2 m/s) is the least wind the plants feel, `strength` scales the movement, and they follow a change of the wind within `easing` seconds;
- it also works on tilesets made before it. While a tile loads, the loader (`Utils/TilePlants`) takes the plants by the names of their materials
  (`Bark_*`, `Foliage_*`, `crop_*`, `tree`...) and finds where each stands: an instanced model at its origin, trees merged into the mesh of the tile
  by their trunks. The foot and the height go to `CUSTOM1`, and the material gets the meta `plant` (1 wood, 2 leaves);
- the movement depends on the place in the plant at rest and on nothing else, so leaves stay on their boughs and shadows under their
  trees, also where a simpler tree casts them. Set `shared_time` every frame for the same movement on several computers;
- not moved: the pictures of trees from about 170 m on (TreeViews, below), hedges and potted plants. Rays, line of sight and collision shapes know the plants at rest.

Test: `test_plant_wind.gd` (its pictures need a window or xvfb).

**TreeViews** (`georeference`, `tileset`, `addons/iris_world/ground`) draws the trees from about 100 to 170 m on, and the woods around the area: one card
that turns to the camera and shows the tree from the side from which it is seen.

- The tileset has the pictures, 64 per tree from all over the upper half of the sky (spain_tileset_generator, `docs/guide/vegetation.md`, "Trees at a
  distance"). The loader puts them on the material as the metas `tree_views...`. The card blends the three pictures nearest to its direction and moves
  each by the depth it stores, so nothing jumps when the camera flies past;
- the pictures hold colours without light, and normals: sun, sky, shade, snow and seasons work as on the near trees, and the shadow is the tree's as the
  sun sees it. The card writes the depth of the tree, so trees grow into each other and into slopes (not in tiles that are only
  seen from 400 m on, whose materials are called `..._distant`: every hidden card of a wood would have to be worked out);
- every tree has a green of its own, by its place on the Earth, near and far alike: several computers show the same;
- an older tileset has no pictures and shows three crossed cards, and so does a program without this node;
- the infrared camera draws a scene of its own, with the crossed cards.

Test: `test_tree_views.gd` (its pictures need a window or xvfb).

**GroundDetail**, **Seasons** and **GroundCover** (`addons/iris_world/ground`) make the ground up close.

- GroundDetail and Seasons put their lines into the materials of the tiles through TileMaterials: terrain is what has the meta
  `landcover_class_texture`, plants are told apart by `plant_name`, the name of their glTF material (`DECIDUOUS`, `EVERGREEN` and `FIELDS` in `seasons.gd`
  say which name means what: add a new species there);
- the scans carry no colour, only lighter and darker than their mean, so the photo keeps its colour at every distance;
- GroundCover draws the terrain from above twice (192 m and 1152 m wide) on a layer of its own. GroundDetail then writes whole numbers instead of a colour: the
  photo's colour and the land-cover class. What stands on top of the terrain writes no numbers, and nothing grows there;
- a compute shader goes through the candidates of a lattice that is fixed to the Earth and writes those that the maps allow into MultiMeshes that are
  drawn indirectly. It runs again when the camera has moved half a metre. The processor never sees a plant;
- a new kind is an entry in `KINDS` with a mesh of **one** surface. Meshes keep their colour in `CUSTOM1`, because `COLOR` brings the colour of the ground;
- below every blade of grass Godot's contact shadows left a black dot. While there is a meadow around the camera, GroundCover makes their
  `surface_thickness` smaller;
- the infrared camera draws the same plants, from the shaders of their own (`INFRARED_SURFACE`).

The scans and models come from [Poly Haven](https://polyhaven.com) (CC0); `tools/ground/` makes the textures and the models from them.

Test: `test_ground_cover.gd` and `test_seasons.gd`.

**On vehicles, aircraft and ships.** `EntityWeather` follows the weather where an entity is and keeps its water, dust, mud and snow. Iris' own road
vehicles show them in their shaders (instance uniforms `weathered`, `stance.w`, `snowed`); `EntityWeatherLooks` lays a `material_overlay` over
all others, only while there is something to show. Drops are in `wet_surface.gdshaderinc`, timed by the clock that all computers share.

**The weather of a real day.** `RealWeather` asks `GfsArchive` for the fields around the camera (byte ranges of the files, decoded by `Grib2Field`:
only the packing that GFS uses), `WeatherReport.make()` turns them into layers, rain and snow, and `RealWeather` publishes those as netn objects and an
`iris.WeatherDetails`. So Iris receives them as from any host, and `send_weather.gd` is such a host.

## Windows of simple buildings

**FacadeRooms** (`tileset`) gives depth to the walls of buildings whose windows are part of a picture (all buildings outside the detailed districts):

- the tileset's materials say how the picture is laid out (`extras.facade`, on the material as the meta `facade`: bays, storeys, sill, head, width of a
  window, metres across and up, kind), and the red part of the roughness picture is the depth: 1 the wall, 0.5 half a metre, below that glass;
- up to `relief_distance` the shader follows the line of sight into that depth, so windows are set back and their sides are seen;
- up to `room_distance` it works out a room behind each pane: walls, floor, a door, pictures, furniture; offices are wide, with desks and ceiling lamps.
  The mirror image of the street stays in the glass in front of it;
- it adds no geometry. Rays, shadows and the infrared picture know the flat wall. Walls of older tilesets have no such data and stay as they are;
- by night `NightLights` takes the grid of the windows from the same data, so a lit window is exactly one window.

Test: `test_facade_rooms.gd` (its pictures need a window or xvfb).

**TileMotion** (`atmosphere`, `tileset`) moves what the tileset marks with `extras.motion`: turbines, flags, windsocks, wires, washing, fountains and traffic
lights.

- The loader keeps the word and its numbers as metas `motion` and `motion_values` of the material. The lines for each word are in
  `motion/tile_motion_shaders.gd`; TileMaterials puts them behind the StandardMaterial3D, and `ir_twin_shader.gd` behind the infrared twin;
- it uses the gusts and the noise of PlantWind, so a flag and the tree beside it feel the same gust;
- all of it is a function of `shared_time`, but for how far the rotors have turned (`turned`) and where they look (`facing`), which follow a changing
  wind and are sent to the other computers;
- a new word needs its lines there, its reach in `TileMotion.REACH` (else it vanishes at the edge of the view) and the tileset generator's
  `docs/guide/moving.md`.

Tests: `test_tile_motion.gd` and, for the smoke, `test_chimney_smoke.gd`. **ChimneySmoke** (`scripts/entities/effects`) finds the discs marked `smoke`
and `steam` in the tiles and draws a plume over each: one box whose shader follows the ray through a volume of billows. The plume rises after
Briggs (height with the time to the power of 2/3).

**CameraGlass** (`atmosphere`, `georeference`, `camera`) is the rain on the lens or windscreen: one compositor effect before the meter of EyeAdaptation, for all
views that have a glass (`glasses`: render target -> numbers). Drops sit in the cells of three grids, whose
numbers come from the cell, the time and two ways (`run_down`, `blown`), so channels draw the same ones. A windscreen's drops are fixed to the axes of the anchor. A dry and
clean lens switches the effect off. Test: `test_camera_glass.gd`.

**Birds** (`tileset`, `georeference`, `atmosphere`, `clock`, `hat_hot_service`; `project/scripts/birds`) draws the [birds](../features/birds.md):

- one `BirdGroup` for each flock, with one multimesh per model and level of detail (about 6000, 2400 and 280 triangles); what the kinds of
  flocks do is in `BirdFlocks`;
- a group's `place(time, sun, month)` works out where all its birds are from the time alone. The leader's way is worked out once per frame,
  each bird finds its own place on it. Near groups are placed in every frame, others in every third;
- random flocks belong to squares of the globe (320 m, and 2.4 km for those that cross the sky): the square's number decides which there are,
  `BirdSurvey` finds out with terrain queries what is there, at most 0.9 ms per frame;
- wings, legs and necks move in the vertex shader (`bird_move.gdshaderinc`, four numbers per bird). The material's meta `ir_move`
  names that file, so that the infrared twin of the material moves alike.

Test: `test_birds.gd`.

### Places with a weather of their own

`Atmosphere.areas` takes **WeatherArea** resources: a circle, an ellipse or a rectangle (`latitude`, `longitude`, `half_size`, `is_round`) with a
soft border (`edge`), and the weather inside it.

```gdscript
var storm := WeatherArea.new()
storm.latitude = 47.1
storm.longitude = 11.3
storm.half_size = Vector2(12000, 12000)
storm.own_clouds = true
storm.clouds = [CloudLayer.make(CloudLayer.Type.CUMULUS, CloudLayer.Amount.OVERCAST, 3600.0, 10500.0)]
storm.precipitation = Precipitation.Type.RAIN
storm.rain_top = 3700.0
atmosphere.areas = [storm]
```

- What an area does not set (`own_clouds` off, `AS_THE_SCENE`, 0 or -1) is as in the rest of the scene.
- `own_clouds` pushes the scene's volumetric layers aside. Haze, fog and the curtain of rain or snow are marched together with the clouds, so they are seen
  from outside and are right for every camera. They cast no shadows. `VolumetricClouds.MAX_DRAWN` layers are drawn, `MAX_HOLES` areas push clouds aside, the nearest first.
- The particles follow the weather at each camera (`Atmosphere.precipitation_at()`).
- Each area has its own stores of film, puddles and snow (`GroundWeather.ground_at()`); the shaders show the `MOST_PLACES` nearest.
- `pack()` and `unpack()` carry an area to another computer.
- Cirrus, the wind that moves the clouds, and the sea are the scene's.

## Rivers and lakes

Surfaces whose glTF material has `extras.water = true` (the water layer) take the tileset's **`water_material`** instead of the glTF material. Iris comes with `addons/iris_world/water/realistic_water_material.tres`: smallcableboi's [realistic water shader](https://godotshaders.com/shader/realistic-water-with-traced-and-simple-reflection-and-refraction-v2/) (CC0), with screen-space reflection and refraction, adapted to the tile UVs (metres east/north) and to the river flow in `UV2`. The shore foam (`edge_effect`) is off.

How much of the bed is hidden comes with the tiles: the alpha of `COLOR_0` at each vertex (0 = the bed shows, 1 = unknown depth). Where it is below 1, the bed shows through the shallows and the colour deepens with the water; `turbidity` (how murky), `shallow_colour`, `deep_colour`, `river_colour` and `river_absorption` tune it, and from `depth_far` metres away the reading of the depth picture is replaced by the alpha alone. Where it is 1, or the tiles have no `COLOR_0`, the colour comes from `water_colour` / `water_colour_mix`, as in older tilesets. A flow in `UV2` longer than 1 is falling water: the part over 1 (up to 1) is how much of it is white with foam.

## Floods

`FloodWater` (`water/flood/`) reads the tileset's `flood/levels.bin`: the height of the surface for the 10, 100 and 500 year floods, under the ground where it is dry. One mesh of rings around the camera (the ocean's) takes its height from that grid in the vertex shader, so the terrain itself draws the shore. The heights stay 32 bit floats, read with `texelFetch` and mixed by hand: half floats would step by 0.5 m at 600 m.

## Wildfires

`scripts/wildfires/`, and the shader code for the land in `addons/iris_world/fire/`:

- `WildfireSpread` works out once, on a worker, when the front reaches each of 128 x 128 squares (the quickest way first, 16 directions). Everything drawn follows
  from that map and the time, so a fire can be shown from any moment on and is the same on every computer of a group. When the wind changes by more than 20 degrees
  or 2 m/s, `Wildfires` notes it with the fire, and the rest is worked out anew from that second.
- The map goes to the materials of the tiles as a texture array (global uniform `fire_maps`; `fire_ground.gdshaderinc` reads it). `WildfireShaders` adds the lines for burnt
  ground, leaves and wood through TileMaterials, and the same for the thermal twins; `GroundCover` shortens and blackens its grass.
- `WildfireSmoke` adds up to 240 puffs into a volume of 112 x 44 x 56 cells on the graphics card twice a second, with the light that reaches each cell and a picture
  of the shade on the land. The shader follows the ray through it and cuts the billows out of it. Its cloud mask runs with steps three times as long.
- Flames are one MultiMesh; each tongue knows when the front comes and how long it burns.

## Limits

- **Camera above the atmosphere (more than about 100 km):** the space view (glow along the Earth's edge) is not done yet.
- **Transparent materials** are drawn after the haze effect, so they don't get haze.
- No terrain shadows in the haze (light shafts).
