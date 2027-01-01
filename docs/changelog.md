# Release notes

Downloads: [GitHub Releases](https://github.com/Sanmopre/Iris/releases). Each release has a Windows x64 zip and a
Linux x86_64 tar.gz ([Install a release](getting-started/install.md)). The release page takes its notes from the
matching section below.

## Unreleased

- **Infrared and day cameras like real turrets**: shimmer and blur of warm air, smear while the camera turns, diffraction of the real lens, grey levels for each part of the
  picture, ground that is not equally warm everywhere, surfaces sheltered from the cold sky, warm engines and tyres, and the faults of the video itself: an MPEG-2 encoder
  with motion vectors and a fixed rate, or the analogue line of old cameras. New cameras (`turret_mwir_hd`, `turret_lwir_1999`, `drone_lwir_640`, `Turret colour HD`) with the symbols of a
  turret; a host chooses one with `profile`. Vehicles and people keep their full detail however far away they are, when a long lens shows them large.
  Lenses below 19 degrees no longer load all the land around in its finest detail: a field of 1 degree loads in seconds instead of running out of memory. The infrared climate no longer jumps
  while an aircraft flies over hills, and cars have cold roofs at night.
  [How the sensor pictures are made](features/sensor-models.md)
- **Fixed on Windows**: smoke, dust, spray, water and other effects whose shaders serve the infrared camera did not compile there, because of Windows line ends.
- **Swell and tides**: long smooth waves from storms far away, with a direction of their own, and a sea that rises and falls as in the nearest ports: low water
  bares beaches and quays, moored ships and jetties move with it. A host sets both with `netn.WaterSurface`. New tilesets are needed for the
  tide. [Ocean](features/world.md#ocean)
- **The sea's real colours** in new tilesets: sand, rock and dark seagrass through the shallows, brown water off river mouths.
- **Waves and wakes on lakes and rivers**: the wind raises waves, ships rock on them and leave a wake. [Rivers, lakes and dams](features/world.md#rivers-lakes-and-dams)
- **Floods**: rivers leave their banks as high as Spain's official maps say for 10, 100 and 500 years. The setting is `flood` of
  `FloodWater`. [Floods](features/world.md#floods)
- **Names of places**: Iris knows the town, district, street and house number of any point. A host asks for them (`iris.PlaceNames`, object
  `places`), and they can be written over the picture. It needs a new tileset. [Names of places](features/places.md)
- **Trees at middle distance** are pictures from all sides instead of crossed cards: round from everywhere, lit by the sun of the moment, each
  with a green of its own. New tilesets have them, and with them towns and woods in the first 25 km around their area. Near trees are no longer
  black. [TreeViews](development/world-rendering.md)
- **More kinds of cloud**: mackerel skies, high ripples, grey and white veils, lens clouds over mountains and banks of sea fog. The middle and
  high clouds of a host have their own look now. [Kinds of cloud](features/world.md#kinds-of-cloud)
- **The weather of a real day**: `--weather=2021-01-09T12:00` takes wind, clouds, rain and snow of that hour from the free American forecast, for
  days since 2021 and up to two weeks ahead. [The weather of a real day](features/world.md#the-weather-of-a-real-day)
- **Snow line and ice**: snow begins at a height and reaches farther down on north slopes, and ice lies in patches on roads and runways.
  [Snow line and ice](features/world.md#snow-line-and-ice)
- **Wet, dusty, muddy and snowy vehicles**, and aircraft and ships with water, dust and snow on them.
  [Rain, dust, mud and snow](features/vehicles.md#rain-dust-mud-and-snow)
- **Wildfires**: fronts of flame that run with the wind and up the slopes over what grows there, their smoke columns, and burnt land with embers and black
  trees, by day, at night and in infrared. A host lights and puts them out; burnt areas of earlier fires can be shown too. [Wildfires](features/wildfires.md)
- **The infrared camera sees what the eye sees**: smoke, steam, dust under rotors, condensation trails, spray, explosions, gas flares and lightning show as they do in
  the infrared; grass, puddles and trees without leaves are there; closed dam gates no longer show falling water.
  The sea, lakes and floods have their waves there, and vehicles, aircraft and ships the snow, water and dust on them. Cars no longer get hotter as their wheels turn.
  A fire or a flare in the picture no longer washes out the land around it. [Infrared](features/sensors.md)
- **An aircraft carrier** of the Nimitz class (`cvn-68`) with elevators, blast deflectors, catapults and wires that move, and an F/A-18E
  (`fa-18e`) for its deck. [The aircraft carrier](features/ships.md#the-aircraft-carrier)
- **Aircraft stand exactly on a deck** whose height the host asked for: Iris lifted them with the waves a second time, by some centimetres.
  [What stands on a ship](features/ships.md#what-stands-on-a-ship)
- **The waves of ships have the right height at any frame rate**: between 30 and 60 frames a second, and below 30, they ran slower than the
  ship and stood too high.
- **Sharp ground up close**: scanned grass, soil, stones, sand and rock lie over the aerial photo and take its colour, and steep ground is rock.
  [The ground close up](features/world.md#the-ground-close-up)
- **Grass, flowers, bushes, stones and boulders** stand around the camera, move in the wind and are laid flat by helicopters. `foliageQuality`
  sets how much there is. [Grass, bushes and stones](features/world.md#grass-bushes-and-stones)
- **Seasons**: meadows, crops and broad-leaved trees follow the date of the simulation. [Seasons](features/world.md#seasons)
- **Birds**, wherever the camera is: pigeons, sparrows, starlings and magpies that feed, take off and land together, gulls, swifts and storks,
  and geese and cranes that cross the sky in a V. The setting `random_birds` switches them on and off. [Birds](features/birds.md)
- **Free views move smoothly**: a camera that the host moves itself (`iris.FreeView`) goes on between the host's updates, as entities do. An
  aircraft it flew along with shook in the picture, by 3 to 4 m at 20 updates a second. [Host views](features/views.md)
- **A real horizon**: new tilesets of the tileset generator go on for 200 km around their area, with mountains, coasts and the sea. The sea no
  longer changes colour in a straight line where its tiles end.
- **Rivers and lakes live**: wind ripples and gusts, a current that parts at bridge piers and rocks, and in new tilesets wet banks, reeds
  and rocks along the shore. [Rivers, lakes and dams](features/world.md#rivers-lakes-and-dams)
- **Calm harbours**: quays and moles stop the waves, and the water behind them is calm, for ships too. [Ocean](features/world.md#ocean)
- **Dams let water out**: spillways with gates, falling water and intake towers in new tilesets; `dam_discharge` of `InlandWater` opens the gates.
- **Rooms behind the windows**: buildings outside the detailed districts have windows that are set back in the wall, with rooms behind the glass
  that move as you pass. It needs a tileset made with the new façades. [Windows with rooms behind them](features/world.md#windows-with-rooms-behind-them)
- **Thunderstorms**: the cloud type cumulonimbus is a real storm now, a tower with an anvil that drifts downwind, a dark base and
  slanted curtains of rain, seen from any side. Lightning lights the cloud from within and strikes the ground. From outside, the weather of one place
  looked like a box. [Thunderstorms](features/world.md#thunderstorms)
- **Sunbeams**: clouds and mountains throw their shade into the air: beams under broken clouds, blue valleys at sunrise, light shafts in a dusty
  street. Mountains shade the land beyond 6 km too.
- **Clouds in reflections**: the sea, lakes, wet streets and windows mirror the clouds. They showed a clear sky, even in the rain.
- **Desert dust, mist in the valleys, dust devils**: a calima turns the sky orange (also from a host: haze of the types `dust` and `sand`), mist lies in the
  valleys at dawn, and dust devils turn over dry fields.
- **Rainbows, halos and brown air over towns**: a rainbow opposite the sun in sunlit rain, a ring around the sun in thin high cloud, and a
  dome of haze over large towns on calm days.
- `visualEffectQuality` works: it sets how finely clouds and sunbeams are drawn.
- **Cities at night from the air**: every street lamp lights the ground under it, not only the 48 nearest ones, and each street has its own colour
  of light. Shop windows and signs shine until the shops close. Towns go on beyond the loaded terrain as lights up to the horizon, with a dome of light
  over them. New tilesets of the tileset generator have a lamp on every street of a town and the shops; with older ones the lamps they have are used.
  [Night](features/world.md#night)
- **Milky Way and a real Moon**: the Milky Way from the Gaia satellite's map, and the Moon from NASA's, with its true tilt, phase and earthshine.
  New credits: `addons/iris_world/atmosphere/data/CREDITS.md`.
- **No more white flashes in detailed towns**: single spots of buildings flashed white for one frame. They came from triangles without width in the
  tiles; the tile loader repairs them as it loads, so tilesets do not have to be made again.
- **Godot 4.8**: Iris is built with Godot 4.8 (it was 4.7.2).
- **An airliner of Iris' own**: a twin jet with slats, flaps, spoilers, ailerons, elevators, rudder, and landing gear that folds away behind
  its doors. The host moves all of it with RPR articulated parameters. [Aircraft](features/aircraft.md)
- **Parts that a motor moves**: `travel` in a model's descriptor gives a part a steady speed, for landing gear and flaps.
  [Articulated parts](features/models.md#articulated-parts)
- **Iris starts sooner**: the noise of the clouds and of still water is stored with Iris. It was made again at every start, which took several
  seconds before the first picture. The pictures are the same.
- **No stall at the first explosion**: while Iris loads, the graphics card gets ready for explosions, smoke, flames, spray, vapour, rain, people,
  cars and ships. The first of each made the picture stand still for up to a second. Iris' own models also load in the background now; a big one
  stopped the picture for a moment.
- **People and vehicles that no camera sees** take less time: people get 8 poses a second, and wheels, springs and lamps move in every eighth
  frame. Where they are is still worked out in every frame.
- **Thousands of vehicles**: beyond about 1300 vehicles (half of that with the infrared camera), some lost their paint, lamps and turning wheels.
  There is room for four times as many.
- **Errors name the script line**: the logs and crash reports of a released Iris say in which script and line an error happened.
- **Contact shadows**: the sun draws small shadows where things touch: under kerbs, ledges, wheels, feet, bollards and leaves, finer than
  the shadow map can. `shadowQuality` sets their length; `medium` and `low` leave them out.
  [Shadows and shade](features/world.md#shadows-and-shade)
- **Shade keeps the colour of what is around it**: in corners and under eaves, light walls stay light, as the light that bounces between
  them does in reality. They came out too grey and too dark.
- **Hair and leaves in the distance**: cut-out pictures of people and of a host's own models keep their share of holes at every distance (a small difference).
- **Ships ride the waves**: height, roll and pitch of `rpr.SurfaceVessel` come from the sea that Iris shows, from the host, or from both, by two
  settings; the position is always the host's. Waves break on the hulls and bounce back, bows throw foam and spray, and every ship makes its own V of
  waves. **They float by default now**: set `ship_height` and `ship_rotation` to `HOST` if your host moves its ships on waves of its own.
  [Ships on the water](features/ships.md)
- **Trails that stay**: white water that tears into a net of foam, a smooth lane that lasts for half an hour, and waves that go on for kilometres.
- **Twelve ships** come with Iris, from an open boat to a container ship, chosen by DIS type.
- **A better sea**: foam is a torn net and no longer soft blobs, the sun glitters on the waves, and bright outlines on steep waves are gone. On some
  graphics drivers the sea was flat; it moves there too.
- **Vapour and shock waves of fast aircraft**: clouds over the wings in hard turns and pull-ups, white threads behind their tips, the cone of
  cloud near the speed of sound and, above it, faint shock waves. Nothing new has to be published: they follow from the speed, the turn,
  the height and the humidity. [Vapour and shock waves](features/vapour.md)
- **Trails without gaps**: contrails and the smoke of missiles, engines, flares and burning aircraft no longer look like dotted lines. Each is
  one tube of smoke, lit by the sun. [Effects](features/effects.md#entity-effects)
- **Exhaust plumes in the infrared** were the wrong way round: hottest at their far end. They are hottest at the engine now.
- **Rotors and propellers turn**: a model's `model.yaml` says which parts are rotors. They start and stop with `powerPlantOn` or turn as fast as the
  host's articulated parts say, and fast blades blur. Under them dust, powder snow and spray fly, by what the ground is made of and how wet it
  is, so that a helicopter that hovers low over sand hides in its own cloud. Wheels raise spray on a wet runway or road.
  [Rotors and propellers](features/rotors.md)
- **Less work per frame**: the terrain under airports is asked for one runway at a time, the list of entities goes to the hosts at most ten
  times a second, smoke trails out of sight are not drawn, models read at run time have simpler versions for the distance, and small views
  (insets) draw simpler meshes.
- **Several computers show the same**: the light of refinery flares, bounced light, explosions and sun and moon brightness set on the main
  computer now reach the others. A test fails when a new setting is forgotten.
- **One default bus**: without `publishBus` in the configuration Iris publishes on `iris.control`, as with the shipped one (it was `ig.control`).
- **Cameras of sensors**: the TV and infrared cameras share one base, and one place decides which of them a view shows. Their shaders are files
  of their own (`addons/iris_eo/shaders`, `addons/iris_ir/shaders`).
- **Purple walls after the infrared**: the bounced light took the infrared's temperatures for light, so buildings were purple for a while after
  the infrared camera was switched off. It now waits until the view shows the scene again.
- **Inside Iris**: the sky, clouds, night lights, weather and water moved from the tile loader into Iris (`project/addons/iris_world`), so a
  change there is one pull request and not two. The scene's parts are found in one place (`IrisNodes`), their order in a frame is set in one
  place (`IrisOrder`), and the debug panel and the entities' manager are split by task. The licences of the clouds and of the wave generator
  are now in the `licenses/` folder of a release.
- **A tileset with an address of its own** keeps it: Iris gives the configured one only to a tileset without one.
- **Collision detection** (interface 1.7): a host fixes segments and volumes to its entities, or to places on the map, and Iris reports what
  they touch: the ground, buildings, trees, the models of other entities, other volumes. All that CIGI's collision packets offer, over
  Sen. [Collision detection](features/collisions.md)
- **More in the answers to HAT/HOT and line of sight** (interface 1.8): heights above mean sea level, asked and answered; entities hit at
  their real shape with their colour and material, people in their pose, and no longer at the box around them; the number of the host's
  frame and the time in every answer; a minimum opacity; every surface along a line. [Terrain queries](features/terrain-queries.md)
- **Interface 1.6**: the status says which values are 0 when Iris does not know them.
- **Burning flares**: the flames at the tips of refinery flares move, light up what is around them
  at night, and are shown hot by the infrared camera. They belong to the light group `industry/flares`, so a host can switch them.
  [Refinery flares](features/world.md#refinery-flares)
- **Weather of one place**: a host can set a storm over one town, fog in a valley or snow in the mountains, with the `geoReference` of
  the NETN-METOC objects. It is seen from outside, with its clouds and a curtain of rain, and felt by every camera inside.
  [Weather of one place](features/world.md#weather-of-one-place)
- **People that move**: every `rpr.Lifeform` / `rpr.Human` of the host is a person who walks, runs, crawls, kneels, swims, aims, limps or
  lies down as the host says, with the feet on the ground that is drawn. 61 people come with Iris: civilians, children, soldiers,
  police, firefighters, paramedics and more, chosen by DIS type. [People](features/people.md)
- **Several computers**: a computer that started while others were busy sometimes got no entities from Sen. Fixed.
- **Cars, vans, lorries and buses**: Iris comes with 37 detailed road vehicles, driven by `rpr.GroundVehicle` objects. Wheels turn and steer,
  bodies dive and lean on their springs, every wheel stands on the ground, and lamps, indicators, blue lights and doors work. Headlamps light
  the road at night, and braking vehicles no longer roll backwards between two updates. The DIS types of civilian cars in
  `entity_mappings.yaml` did not follow SISO-REF-010 and now do: check them if your host uses category 81 or 83.
  [Cars, vans, lorries and buses](features/vehicles.md)
- **Trees and crops move in the wind**: trunks lean, boughs swing, leaves flutter and gusts run over the fields, as strong as the wind of the
  host (`netn.Weather`) or of the debug panel, also in the infrared picture and in tilesets made earlier.
  [Trees and crops in the wind](features/world.md#trees-and-crops-in-the-wind)
- **Shadows of trees**: the sun's shadows are four times as sharp within 60 m of the camera. Trees used to cast none, or a faint patch.
- **Hot things are hot in infrared**: engines, exhaust plumes, flares and explosions were drawn as cold as the air. They now show at their
  temperature.
- **A band for each infrared camera**: cameras with different profiles at the same time no longer change each other's picture.
- **Clouds in infrared** drift alike on several computers that show one scene.
- **The old infrared is gone** (`Infrared`, the look by colour from before the infrared module), and with it a set of hidden shapes on every entity.
  Without the infrared module, views through an infrared sensor show the plain picture.
- **Tileset and models are found by themselves**: `tileset: "auto"` and `modelsPath: "auto"`, as shipped, look near Iris, in `Repos` and on
  the desktop. [Configuration](configuration/index.md)
- **Infrared far from the start**: aircraft kept the right heat and fireballs stayed in place only until the scene's origin moved, every
  2 km. Both now follow the world. Models that arrive late get their hot parts at the right size, and infrared that is
  switched off costs no more time while tiles load.
- **Line of sight**: an entity whose model loads later is hit in its real shape, not in a 40 m box; a line through many surfaces ends
  as blocked instead of clear. Heights under bridges and roofs start from the point asked for.
- **Less work per frame**: looking for the view control and for entities by name no longer walks the whole scene. A standing request that
  a host changes in several properties is answered once.
- **Honest status**: `cpu.physicalCores`, `modelId` and `microcodeRevision` are read on Linux and are 0 where Iris does not know them;
  `physicalCores` used to repeat the logical cores.
- **Slow motion**: Iris' own clock follows the engine's time scale.
- **Late views** have the texture filtering and render scale of the first one.
- **Aircraft lights**: navigation, anti-collision, formation and landing lights, as the aircraft says they are on. Red, green and white are
  seen from their real sectors, beacons and strobes flash, and the landing light lights the ground. They find their places on any
  model, or a descriptor places them. [Aircraft lights](features/effects.md#aircraft-lights)
- **Wet and white ground**: rain makes streets, roofs and the terrain dark and shiny and fills puddles along kerbs and in hollows;
  snow covers them. What is under a roof or an awning stays dry, and all of it dries or melts afterwards. A host can set the snow depth
  and the moisture of the ground (`netn.LandSurface`), and the infrared camera sees the snow.
  [Wet and white ground](features/world.md#wet-and-white-ground)
- **Weather of one place**: a host can set a storm over one town, fog in a valley or snow in the mountains, with the `geoReference` of
  the NETN-METOC objects. It is seen from outside, with its clouds and a curtain of rain, and felt by every camera inside.
  [Weather of one place](features/world.md#weather-of-one-place)
- **Several computers, one scene**: walls of screens, domes and cockpit windows driven by several computers, each running Iris. They
  draw every frame together, with the same time, aircraft, waves, clouds, smoke, weather and exposure. A computer that is late
  or lost does not stop the others. Start each one with `Iris -- --channel=<name>`. [Several computers](features/multi-channel.md)
- **Performance test**: `Iris --gpu-profile -- --performance-test` (or `performance_test.bat` on Windows) finds out where every millisecond
  goes: scripts, tiles, drawing, each step of the graphics card, Sen with up to 1000 aircraft, requests and the start. It writes a
  report page in the TALOS style and compares itself with the run before.
  [Performance test](development/performance.md#performance-test)
- **Faster shadows, same picture**: the shadows of a detailed district are cast by simple shapes, made while a tile loads, instead of by
  every drawn detail: a street of La Latina in full HD draws 11 instead of 46 million shadow triangles, in 2,200 instead of 7,800
  draws. Detailed repeated objects get simpler shapes in the distance: 5.8 instead of 12.5 million triangles in the picture itself.
  [Shadow shapes](https://github.com/Sanmopre/godot_twin#readme)
- **Cheaper aircraft**: smoke trails and engine flames that are off no longer cost time or memory, entities at rest are not worked
  out again every frame, the motion of moving ones takes less, and the list of entities on Sen is sent once per frame instead of
  once per entity.
- **Aircraft that left** no longer cost time: their smoke trails stayed for ever when they had never smoked (5 nodes per
  aircraft; found by the performance test).
- **Damaged and collapsed buildings**: the buildings of detailed districts can be shown damaged or collapsed, one by one. A host does it
  over Sen (`iris.BuildingManager`, object `buildings`), explosions do it by themselves (`detonationDamage`), and so does the
  debug panel's **Buildings** page. Shadows, heights and lines of sight follow. [Buildings](features/buildings.md)
- **Every building has an identity**: Iris says which building is at a place, on a line of sight or in the centre of the view,
  with its name, use, height, floors and year. Districts need to be made again with the new generator and tiler.
- **What the ground is made of**: extended HAT/HOT and line-of-sight answers carry the real material (asphalt, paving, brick,
  glass, roof tiles, grass...) instead of only water or unknown. [Terrain queries](features/terrain-queries.md#materials)
- **Airports for hosts**: the object `airport_manager` tells any program on Sen the airports of the world, their runways
  with heights measured on the terrain shown, and where an aircraft starts on a runway or on its final approach. Your
  own airports go in `airports.json` in the configuration folder. [Airports](features/airports.md)
- **Weather and time from the host**: Iris follows the weather objects of NETN-METOC (wind, rain, snow, hail, visibility, fog,
  cloud layers, sea state) and the date and time of `ig_interface.CelestialSphere`, both on `ig.env`.
  [Weather from the host](features/world.md#weather-from-the-host), [Time of day](features/world.md#time-of-day)
- **Camera data in the video, as real drones send it**: streams in MPEG-TS carry KLV metadata (MISB ST 0601) with every frame:
  time, position, angles, field of view, and the ground in the middle and at the corners of the picture. It works with every encoder.
  [KLV metadata](features/streaming.md#klv-metadata-misb-st-0601)
- **Per-frame JSON metadata**: heading, pitch and roll of a camera attached to an entity are now the true ones (they were
  relative to the entity), and all values are from the moment the picture was drawn.
- **Bounced light and reflections** (node `BouncedLight`): sunlit walls light the shaded side of the street in their own
  colour, narrow streets and courtyards get less light from the sky, and windows reflect the street in front of them.
  Worked out while Iris runs, for maps of any size. [Bounced light](features/world.md#bounced-light-and-reflections)
- **Height and line of sight anywhere**: HAT/HOT and line of sight requests are answered in the whole tileset, also
  where no camera has loaded anything, and trees and bushes now block a line of sight (`biomeTree`, `biomeBush`). The
  material mask tells ground, buildings and other objects apart. It needs the small folder `query/` that the tileset generator
  now makes (`tiler query --out <tileset folder>` for a tileset you have); without it, queries work as before.
  [Terrain queries](features/terrain-queries.md#how-it-works)
- **Runway lights with direction**: a PAPI turns from red to white with the pilot's angle, and runway lights show each
  direction its own colours. **Warning lights**: red lamps, steady or flashing together, on wind turbines, pylons, masts,
  chimneys and tall buildings. Both need a tileset made with the new tiler.
  [Runway and warning lights](features/world.md#runway-and-warning-lights)
- **Lights a host can switch**: groups (a PAPI, a runway, an airport, the warning lights, a district) with
  `IrisControl.setLightGroup`, and the city's lights in a circle on the ground with `setLightArea`. Interface 1.4.
  [Switching lights](features/world.md#switching-lights)
- **Surf on beaches only**: waves come in one by one, break in patches, leave foam that dissolves and run up the wet sand. Quays,
  piers, moles, rocks and harbour basins no longer have rings of foam lines. Beaches come from the sand in the tileset's
  land-cover map: existing tilesets need nothing new. [The world](features/world.md#ocean)
- **Soft changes of detail**: when a piece of terrain or a building changes to a finer or simpler version, the new one
  fades in over the old one in 0.4 s instead of jumping (`lod_fade_seconds` of the node `LocalTileset`; 0 = at once).
  [The world](features/world.md)
- **Repeated pieces of detailed districts** (window frames, plants, cars, people) also show where the tiles keep them packed in
  shared files. They were missing before.
- **Streets in the shade** are no longer almost black: by day the camera adapts to dark images, by up to 1.8 stops (node
  `EyeAdaptation`; it works on the finished image, so sensors are not affected).
  Bright clouds in view no longer darken the street, and the shadow of clouds no longer blackens what houses already shade.
  A frame that takes long to draw no longer makes the brightness flash.
- **Lanterns and tall road lights** of detailed districts light their streets at night, which were black before.
- **Infrared of detailed districts**: every part of the Blender districts now has its own material (paint, bare metal, glass, leaves,
  skin, clothes...) and so its own temperature. Stains, grime and graffiti no longer show as warm or cold rectangles, and
  street lamps on metal posts still light up at night. Districts need to be tiled again with the new generator.
  [Infrared](features/sensors.md#infrared)
- **Rooms at night**: the windows of detailed districts show lit rooms, more or fewer of them by the local time of day.
  [Night](features/world.md#night)
- **Speed test**: `Iris -- --speed-test` (or `speed_test.bat` on Windows) measures how fast a computer draws a tileset, by itself,
  and what each effect costs. `--tileset=<tileset.json>` opens another tileset than the configured one.
  [Speed test](development/performance.md#speed-test)
- **Terrain from a web server**: `tileset` can be an `http://` or `https://` address. The tiles are kept on disk
  (`tilesetCachePath`, `tilesetCacheMegabytes`, `tilesetCacheCheckHours`), so they load at once the next time, and
  also when the server is away. [Terrain from a web server](features/world.md#terrain-from-a-web-server)
- **New look**: the debug panel, the quit dialog, the loading screen and the labels have the style of TALOS (dark glass,
  amber for what is on, the font Manrope), and so has this site. It comes from the submodule
  [talos-style](https://github.com/Sanmopre/talos-style) and follows it by itself. Run `python tools/link_addons.py`
  once after updating. The Interface Control Document, the architecture and roadmap PDF and the browsable interface
  reference have it too. [The style](development/ci.md#the-style)
- **Ships' wakes** on the sea: foam behind the stern and on the Kelvin arms, and a slick that stays for minutes after
  the ship has passed (effect kind `wake`; surface vessels get one by default). **USS Enterprise (CVN-65)** model
  (`cvn-65`, external) mapped to US aircraft carriers; `tests/demo_carrier_wake.gd` sails it off Huelva.
  [External models](features/models.md#effect-points)
- **Car models** in the shipped `entity_mappings.yaml`: civilian land vehicles (country 0) map to `sedan`, `coupe`,
  `compact`, `hatchback`, `wagon`, `minivan`, `sport`, `suv`, `pickup` and `offroad` by DIS category and body style.
  [External models](features/models.md)
- **Configuration check**: every key of the configuration files is described in STL
  (`types/stl/iris/config/configuration.stl`); Sen's `sen generate json` makes the schemas (`project/schemas`,
  `tools/gen_schemas.sh`) Iris checks the folder against at every start (problems in the log) and with
  `Iris --check-config` (a report and an exit code, nothing else started): unknown keys with the closest one, types,
  enumerators, ranges, keys given twice, missing includes, `boot.yaml` and `extensions.yaml`.
  [Checking a configuration](configuration/index.md#checking-a-configuration)
- **Interface version**: `IrisControl.interfaceVersion` (1.0), the [interface changelog](sen/interface-changelog.md),
  and a test that fails when the STL changes without a new version. The interface reference is generated from the STL
  with Sen's generators: [pages](sen/reference/interface.md), a browsable reference, a
  [configuration reference](configuration/reference.md) and the Interface Control Document (`docs/Iris_Sen_ICD.pdf`,
  also in every release). [Operator manual](getting-started/operator-manual.md).
- **Crash reports**: a run that does not end cleanly leaves `crash-<date>-<time>.zip` in the log folder at the next
  start (report with the backtrace, the run's log, its configuration, Sen's minidumps).
  [Logs and crash reports](getting-started/operator-manual.md#logs-and-crash-reports)
- **Installers**: `Iris-<version>-windows-x64-setup.exe` (Inno Setup; all users with a firewall rule, or the current
  user; the configuration kept on upgrades) and `iris_<version>_amd64.deb` (`/opt/iris`, configuration in
  `/etc/iris`). The Windows packages include the Microsoft C++ runtime. [Install a release](getting-started/install.md)
- **Visibility and fog**: meteorological visibility (haze) and a ground fog layer with base and top, in the sky, the
  aerial perspective and the clouds alike. [World, sky and weather](features/world.md#visibility-and-fog)
- **Cloud layers**: up to three volumetric layers (cumulus, stratocumulus, stratus; FEW, SCT, BKN, OVC; base and top
  each) and a cirrus sheet. **Cloud shadows** on the ground, and overcast light. [Volumetric clouds](features/world.md#volumetric-clouds)
- **Night scene**: street lamps of the furniture layer glow and light the street near the camera, building windows
  light up by the local time of day, the city glows on fog and clouds, the exposure keeps the night readable.
  [Night](features/world.md#night)
- **Late frames** in the status (interface 1.1): `EngineInfo.targetFramesPerSecond`, `lateFrames` (frames longer
  than 1.5 periods of `maxFPS` or the display's refresh rate) and `longestFrameTime`.
  [Interface changelog](sen/interface-changelog.md)
- `Iris.exe` and `Iris.console.exe` carry the Iris icon (`project/icon.svg`; the export now writes the executable's
  resources).
- `sen_configuration.yaml`: a comment line had lost its `#`, so `currentQueries` was given twice (found by the check).

## 0.0.8

**New host interface for views and sensors** (breaking for hosts).

- **Views** are `iris` classes (`types/stl/iris/view.stl`, `gimbal.stl`) derived from `iris.BaseView` (`fov`, `clip`,
  `mirror`, `sensorObject`): `iris.FreeView`, `iris.AttachView` and `iris.GimbalView`. `ig_interface.View` and
  `SensorView` are gone, and so are orbit views, model viewpoints, the orthographic projection, pixel replication,
  `reorder`, and the NVG / SAR / blank sensor images. [Host views](features/views.md)
- **Sensors** are host objects too (`types/stl/iris/sensors/`): `iris.ElectroOpticSensor` and `iris.InfraredSensor`,
  derived from `iris.BaseSensor`, named by a view's `sensorObject`; several views can share one. They replace the
  `eo_<view>` objects (`iris.EoCamera`).
- **Gimbal views**: the host gives a `function` (angles, azimuth / elevation, look at a point or the ground, track an
  entity, lock the ground point, rates, scan, stow, release), a `profile` and `configuration`, and may steer with a
  `joystick` (x, y). They replace the `gimbal_<view>` objects (`iris.Gimbal`) and their methods.
- **Feedback**: Iris publishes `<view>_feedback` (`iris.ViewFeedback`) for every view: why it does not render yet,
  its EO / IR camera's status, its gimbal's state.
- `iris` STL files restyled and documented; `IrisControl.currentTimestamp` and the entity extensions' `skin` and
  `metadata` removed.
- **Units and ranges**: the `iris` STLs use Sen quantities for every physical value (metres, millimetres,
  kilometres, seconds, milliseconds, hertz, degrees, degrees per second, microradians, degrees Celsius), with ranges
  where they make sense (angles, fields of view, fractions, gains). A host value outside its range is saturated by
  Sen and reported as an error. `iris.ElevationDeg` is now -90 .. 90, and the gimbal feedback's `azimuthDeg` is
  -180 .. 180 (it was 0 .. 360). Every type, field, property and function is documented.
- **`ig_interface` STL files cleaned up** the same way: every type, field and function documented, quantities with
  units and ranges (`ElevationDeg` is now -90 .. 90; line of sight ranges are `RangeM`, >= 0; normals are
  `NormalAzimuthDeg` 0 .. 360 and `NormalElevationDeg` -90 .. 90, still `f32`). The types no request, `CelestialSphere`
  or `iris.EntityExtension` used are gone (the CIGI leftovers: articulated parts, warheads, stances, weather, view
  points, look-at and projection modes, `PolarPosition`, `IgEntityId`, `Situation`...). Type and field names of
  what remains are unchanged, and so are their base types (`f32`, `f64`, `u16`).
- **Persistent HAT/HOT requests are host objects** (breaking for hosts): the host publishes an
  `ig_interface.PersistentHatHotRequest` (`request`, `updatePeriod`) on a bus Iris queries (`ig.env`), may change it
  at any time, and unpublishes it to end it. Iris answers each in `<request>_response` (`GeodeticHatHotResponse`,
  `EntityHatHotResponse`, `EntityHatHotExtendedResponse`, now with `requestName`) on the `RequestManager`'s new
  `requestsResponsesBus` (the publish bus). `EntityHatHotRequest` has optional `modelPoints` (up to 10 named
  points), each answered with the request's type in the persistent response's `contactPointsVal`. `requestPersistentHatHot`, `deleteRequest`, `PublishInformation`,
  `lineOfSightBuses` and `lineOfSightResponsesBus` are gone; the line-of-sight requests and their
  `LineOfSightResponse` follow the same pattern (not answered by Iris yet). `requestHatHot` and the one-off
  line-of-sight functions are unchanged. [Terrain queries](features/terrain-queries.md#persistent-requests)
- **Debug mode**: `IrisControl.debugMode` (writable; `debugMode` in `sen_configuration.yaml`, off by default). Off,
  the screen shows only the viewports and the entities: no entity or view labels, debug panel, loading screen,
  hints or quit dialog (Esc does nothing; close the window to quit). On, all of them as before. ++f3++ (or the key
  left of ++1++) switches it in Iris, opening the debug panel; `IrisControl.debugMode` follows.
- **Line of sight**: `requestSegmentLineOfSight` and `requestVectorLineOfSight` answered (LineOfSightService, on the
  HAT/HOT service's terrain): the tilesets' terrain and water by the material mask, entities by the box around their
  model; geodetic or source-entity coordinates; extended answers with colour, normal and material. Persistent
  `LineOfSightSegmentRequest` / `LineOfSightVectorRequest` objects answered by `LineOfSightResponse` objects on
  `requestsResponsesBus` (`latestResponse`, `newResponse`). Drawn in debug mode (source green, ray white, hits red).
  Tests: `test_line_of_sight` (headless, also in CI with `test_hat_hot`), `test_ig_interface` (over Sen). Demo:
  `tests/demo_line_of_sight.gd`.
- **Launchers in `tests/`**: the Windows `.bat` launchers (replays, demos) live in the root `tests` folder and every
  `.bat` is ignored by git (they hold local paths).
- **HAT/HOT queries on screen in debug mode**: the query point (green), the ray to the terrain (white) and the hit
  (red) of each query answered (HatHotDebugDraw, fed by HatHotService.queried). Demo: `tests/demo_hat_hot.gd`, an
  F-16 tumbling in place over Barajas with ten model points in one persistent request.
- **Smoke, fire and flares in front of the clouds**: they were drawn under any cloud behind them (the clouds were
  blended over everything not hidden by opaque depth, and translucent effects write none). The effects now leave
  a cloud mask (`IrisFx.cloud_mask`: their depth, and the coverage of what glows) and the clouds are marched before
  the transparent pass and blended after it: the cloud in front of an effect covers it, the cloud behind it shows
  through its gaps. Water and other translucent tiles stay behind the clouds as before; godot_twin's
  VolumetricCloudsEffect is split in two halves for it.
- **Gimbal tracker more precise**: it tracks the target relative to the camera, as an image tracker does, and takes
  its rate over a short window of delayed measurements instead of a per-frame alpha-beta filter on its absolute
  position. Following a wingman 1.7 km away, the pointing error went from 0.02 degrees RMS (0.1 degrees peaks, a
  visible wobble in a narrow field of view) to 0.003 degrees RMS; latency, lead, noise, coasting and the servo's
  limits are modelled as before.
- **Entity mappings take any model name**: `iris.EntityMapping.model` is a string, and the `iris.EntityModel` enum is
  gone. A mapping names a model of the models folder (or a built-in visual such as `flare`) by its name, whatever it
  is, so adding a model needs no change to the interface. [External models](features/models.md)
- The physical IR module no longer crashes Godot on quit: the thermal model's worker-thread run is waited for when
  the IR scene leaves the tree.

## 0.0.7

**Effects, an EO camera simulation, live video streaming, and this documentation site.**

- **Effects**: afterburner flames, rocket motor flames and smoke, contrails, dust, engine smoke, smoke columns and fire,
  switched by RPR attributes; explosions from `munitionDetonation` events (air, ground and water bursts); an Effects
  page on the debug panel with test explosions and a demo battle. [Effects](features/effects.md)
- **EO camera** (`project/addons/iris_eo`): a physically based electro-optical camera on any camera: sensor, zoom
  lens, haze, turbulence, sun glare (veil, bloom, diffraction star, ghosts, blooming, smear, occlusion by buildings),
  Bayer demosaic, noise, AGC, sharpening, compression, interlacing. Four profiles; Iris defaults to a drone gimbal
  camera look. ++f7++ on the free camera, `SensorView` `sensorType: eo` for host views, an EO page on the debug panel,
  and `iris.EoCamera` Sen objects (`eo_free`, `eo_<view>`). About 1 ms per frame at 1080p.
  [EO camera](features/eo-camera.md)
- **Video streaming** (new submodule [godot_streaming](https://github.com/Sanmopre/godot_streaming)): the window, the
  free camera and every host view as H.264 / HEVC / AV1 / MJPEG over SRT, UDP multicast, RTP, RTSP, RTMP or WebRTC
  (WHIP), or recorded to .mkv / .mp4 / .ts. Hardware encoding (NVENC, Quick Sync, AMF, VAAPI, Media Foundation),
  capture on the GPU without stalling Iris, per-frame metadata (time, camera position and attitude). Set up in
  `sen_configuration.yaml` (`streaming`), by the host (`iris.VideoStream` objects `stream_<source>`) or on the debug
  panel's Streaming page. HEVC needs a GPU encoder (the bundled LGPL FFmpeg has no software HEVC encoder).
  [Video streaming](features/streaming.md)
- **Documentation site**: [www.santiagomoliner.com/Iris](https://www.santiagomoliner.com/Iris/), built with MkDocs
  Material and published to GitHub Pages.
- The release archive's `licenses/` folder now includes FFmpeg's (LGPL-2.1+) and godot_streaming's.
- **`base` FOM module rewritten for Iris**: `base.MunitionEventSource` and `base.CollisionEventSource` keep their
  names and events, so hosts and recordings still match. The radio classes (`base.RadioEventSource`,
  `base.Link16RadioTransmitter`) and the radio events of `rpr.RadioTransmitter` were removed: Iris never used them.
- SISO and NATO attributions for the FOM files, in their folders and in the release's `licenses/`.

New Sen types: `iris.EoCamera` (`eo.stl`) and `iris.VideoStream` (`streaming.stl`).

## 0.0.6

- **External models**: glTF + YAML descriptors loaded at run time, chosen by DIS type, with articulated parts driven
  from Sen. F-16 mapping for every F-16 version.
- **Orbit camera** on entities (++f++); entity labels just above the visual, hidden by clouds and terrain.
- `replay_planes.bat`: three F-18s over Madrid.

## 0.0.5

- **Iris' Sen interface**: the `iris` package (control, display, status, entity extensions) and the YAML
  configuration folder, with the Unreal IG's layout.
- The tileset comes from `sen_configuration.yaml` only (`--tileset`, `IRIS_TILESET` and `iris.cfg` removed).

## 0.0.4

- Entities from other processes in exported builds; the Sen query editable at run time.

## 0.0.3

- Sen type sources in the project (`project/types`) and `tools/gen_types.sh`; CI checks the generated types, runs
  headless tests and a stricter smoke test.

## 0.0.2 and earlier

The first builds: 3D Tiles terrain, sky, clouds, ocean, weather and airport lights from godot_twin; RPR entities over
Sen with dead reckoning; host views from `ig_interface`; HAT/HOT requests; NVG and infrared sensors; the debug panel
and the quit dialog; Windows and Linux builds in CI.
