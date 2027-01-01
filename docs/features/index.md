# Features

| Feature | What it is | Needs |
|---|---|---|
| [Entities and dead reckoning](entities.md) | Every RPR entity on the bus, placed on the globe, dead-reckoned and smoothed, labelled | |
| [External 3D models](models.md) | glTF models with a YAML descriptor, chosen by DIS type, with moving parts driven by Sen | A models folder |
| [People](people.md) | `rpr.Lifeform` objects as moving persons: walking, running, kneeling, aiming..., feet on the ground | |
| [Effects](effects.md) | Afterburners, motors, contrails, dust, smoke, fire, flares, explosions | |
| [Aircraft](aircraft.md) | The airliner that comes with Iris: control surfaces, flaps, landing gear and lamps that a host moves | |
| [Ships on the water](ships.md) | `rpr.SurfaceVessel` objects that ride the waves, waves that break on their hulls, wakes and trails that stay | |
| [Rotors and propellers](rotors.md) | Turning blades on your own models, and the dust, snow and spray under them | A model with `rotors` in its descriptor |
| [Vapour and shock waves](vapour.md) | Clouds over the wings in hard turns, threads behind their tips, the cone at the speed of sound | An aircraft that flies fast or turns hard |
| [Host views](views.md) | Cameras the host defines over Sen, laid out on screen by the host | |
| [Several computers](multi-channel.md) | One scene on several computers, frame by frame together: walls of screens, domes, cockpit windows | A network |
| [World, sky and weather](world.md) | Terrain, atmosphere, sun / moon / stars, clouds, rain and snow, ocean, runway and warning lights | A tileset |
| [Sensors](sensors.md) | Night vision and infrared images | |
| [EO camera](eo-camera.md) | A physically based electro-optical camera model on any camera | |
| [Video streaming](streaming.md) | The window, the free camera and the views as live video or recordings | The `godot_streaming` module |
| [Birds](birds.md) | Flocks on squares and lawns, gulls, storks, swifts, geese and cranes in a V, wherever the camera is | |
| [Collision detection](collisions.md) | Segments and volumes of the host's vehicles against terrain, models and each other, as CIGI defines it, reported over Sen | |
| [Terrain queries](terrain-queries.md) | HAT/HOT and line-of-sight answers to the host's `RequestManager` calls and persistent requests, drawn in debug mode | A tileset |
| [Wildfires](wildfires.md) | Fires that run with the wind and up the slopes, their smoke, and burnt land, by day, at night and in infrared | A tileset with land cover |
| [Buildings](buildings.md) | The single buildings of detailed districts: which one it is, and damaged or collapsed versions switched by the host, by explosions or by hand | A tileset with detailed districts |
| [Names of places](places.md) | Town, district, street and house number of any point, for the host and written over the picture | A new tileset |
| [Airports](airports.md) | The airports and runways of the world for hosts: take-off, landing and where to start an aircraft | |
| [Debug panel](debug-panel.md) | Live editors for every scene setting | |

The optional modules are separate native addons. Without them Iris runs as before: their configuration sections are
ignored (with a warning), their debug panel pages and Sen objects do not appear.
