# Birds

Pigeons and sparrows feed on squares and lawns, take off together, fly some rounds over the roofs and come down again. Gulls sail over the
shore, swifts race over the roofs on summer evenings, storks stand on church towers, clouds of starlings turn in the winter dusk, and geese
and cranes cross the sky in a V on their way south and north.

They come from two places:

- **Random birds**, wherever the camera is. Iris looks at what is around (town, fields, water, how high the roofs are) and adds flocks that
  suit it. They need no preparation and work with every tileset. The setting `random_birds` switches them on and off.
- **The tileset** can say where some live: pigeons on mapped squares, storks on churches, swifts over old towns, gulls in harbours.
  [spain_tileset_generator](https://github.com/Sanmopre/spain_tileset_generator/blob/main/docs/guide/countryside.md) writes that list
  (`countryside/birds.json`, named in `asset.extras.digital_twin.birds` of the `tileset.json`).

| Bird | Where | When | What it does |
|---|---|---|---|
| Pigeons | Squares, pavements, lawns | all year | Walk and peck; up together, a few rounds, down again there or nearby |
| Sparrows | The same, and in the country | all year | Hop about in small groups, short flights |
| Starlings | Fields and lawns | all year; clouds of hundreds from October to February at sunset | |
| Magpies | Fields and parks | all year | In twos to fives |
| Gulls | Over water | all year | Sail in circles, each at a height of its own |
| Swifts | Towns | April to August, most when the sun is low | Race in parties |
| Storks | Churches; over the country | on the nest until August | One on the nest, its mate on the warm air |
| Geese, cranes | High up | October to March | 9 to 33 in a V or a slanting line; south in autumn, north in spring. Gulls do the same at other times |

They keep away from things: a flock comes down only on open, level ground that is no street, no roof and no water, flies over what stands in
its way, and every bird has a place of its own in the flock, so no two meet. Birds go to rest when it gets dark.

- **Not entities.** Hosts neither see nor move them, nothing collides with them, and terrain height and line of sight ignore them.
- **Several computers** show the same birds in the same places: all depends on the place and the shared clock.
- **Infrared.** They are warm, and their wings and legs move there too.

## Settings

The page **Birds** of the [debug panel](debug-panel.md) has them; they belong to the node `Birds` of `main.tscn`.

| Setting | Default | Meaning |
|---|---|---|
| `enabled` | on | All birds |
| `random_birds` | on | Birds wherever the camera is; off: only those of the tileset |
| `amount` | 1 | 0 none, 1 as usual, up to 3 times as many random flocks |
| `reach` | 1800 m | Flocks farther away than this are not drawn; small birds are lost from sight before |

The models are Iris' own (`tools/birds/make_birds.py`): every flight feather is there, with three levels of detail.
