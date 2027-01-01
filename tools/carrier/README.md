# The aircraft carrier

`project/models/cvn-68` is drawn by the program here, pictures included. Nothing in it comes from elsewhere. Photographs and published
measures of the real ships were looked at to get shapes, places and colours right; none of them is in the model. To make it again:

```sh
pip install numpy scipy pillow
python tools/carrier/make_carrier.py project/models        # --draft: small pictures
```

| File | What it holds |
|---|---|
| `shape.py` | The hull and the outline of the flight deck as functions |
| `structure.py` | Hull, sponsons, hangar, flight deck with its elevators, catapults, deflectors and wires |
| `topside.py` | The island with its masts and radars, and what stands along the edges: launchers, guns, rafts, nets, antennas |
| `paint.py` | The pictures: the deck in four pieces with its markings and wear, the hull, bare painted steel, number, flag |
| `make_carrier.py` | Puts it together, with materials, movement and `model.yaml` |

It uses `tools/aircraft/meshes.py` for its shapes and the glTF file. Axes while drawing: x to starboard, y ahead, z up, metres, from the middle
of the ship at the waterline. The flight deck lies 18.6 m above it. Hosts that land aircraft rely on that place and on the places of wires and
catapults, so leave them where they are.

The pictures are files beside the model, so that Godot compresses them for the graphics card. Their settings are in the `.import` files. The
deck's are large: the first import takes some minutes.
