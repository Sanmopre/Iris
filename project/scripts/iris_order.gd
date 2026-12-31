class_name IrisOrder
## The order in which the parts of Iris work in a frame: their process_priority, lowest first. Change it here, not in the nodes.
## Between them come nodes of the tile loader and of the optional modules, which have their own numbers: GeoViews (50) moves the
## scene's origin and calls its placers, the EO and infrared cameras work at 1000.

const CHANNELS := -2000          ## several computers: the shared state, before everything that moves
const ENVIRONMENT := -10         ## the host's weather and time, before what uses them
const VIEWS := 40                ## the host's views, before GeoViews: the origin follows the main view
const ORBIT_CAMERA := 45         ## the free camera around an entity, before GeoViews
const AFTER_ORIGIN := 51         ## what needs this frame's origin (GeoViews, 50)
const ENTITIES := 60             ## the entities are placed
const ON_ENTITIES := 61          ## what is fixed to an entity: effects, lamps, flares
const REQUESTS := 61            ## the standing answers to the host (heights, lines of sight, collisions): about this frame's entities
const TRAILS := 62               ## what an entity's effects leave behind: smoke, flames, explosions
const SENSOR_SETTINGS := 900     ## what tells the EO and infrared cameras (1000) what to show
const STREAMING := (1 << 30) + 1 ## the video streams, when everything stands
