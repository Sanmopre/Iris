# Animals

Sheep, goats, cattle and Iberian pigs graze their way over the pastures, pigeons walk about on squares, storks stand on their nests on
church towers, swifts race over the roofs on summer evenings, and gulls circle over harbours.

They come with the tileset: [spain_tileset_generator](https://github.com/Sanmopre/spain_tileset_generator/blob/main/docs/guide/countryside.md)
writes a list of where they live (`countryside/animals.json`, named in `asset.extras.digital_twin.animals` of the `tileset.json`).
Iris reads it at the start, from the disk or from the web server. A tileset without the list has no animals.

| Animal | Where | What it does |
|---|---|---|
| Sheep, goats, cattle, pigs | Fenced pastures; pigs under oaks | The herd grazes for a minute or two, walks on together and grazes again. Heads go down to the grass and up now and then. Nobody walks into another one or through a wall |
| Pigeons | Squares | Three in four walk and peck, the others turn over the roofs |
| Gulls | Harbours | Glide in circles, a few stand on the quay |
| Storks | Church towers | One on the nest, its mate on the warm air above; here until August, back in January |
| Swifts | Over dense parts of towns | April to August, most of them when the sun is low |

Birds go to rest when it gets dark.

- **Not entities.** Hosts neither see nor move them, nothing collides with them, and terrain height and line of sight ignore them.
- **Several computers** show the same animals in the same places: all depends on the shared clock alone.
- **Infrared.** They are warm, and their legs and wings move there too.

## Settings

The page **Animals** of the [debug panel](debug-panel.md) has them; they belong to the node `Wildlife` of `main.tscn`.

| Setting | Default | Meaning |
|---|---|---|
| `enabled` | on | |
| `amount` | 1 | The share of the listed animals that is there |
| `reach` | 1800 m | Herds farther away than this are not drawn; birds: two thirds of it |

The models are Iris' own (`tools/animals/make_animals.py`).
