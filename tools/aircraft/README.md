# Aircraft models

`project/models/airliner` is drawn by the program here, pictures included. Nothing in it comes from elsewhere. To make it again:

```sh
pip install numpy scipy pillow bpy
python tools/aircraft/make_airliner.py project/models        # about a minute; --draft: small pictures; --descriptor: only model.yaml
```

| File | What it holds |
|---|---|
| `airframe.py` | The shape as functions: body, wing, tail, where doors, windows and moving surfaces are, and which place of the pictures each point gets |
| `make_airliner.py` | The parts: skin with real holes, moving surfaces, engines, landing gear with its movement, cockpit; and `model.yaml` |
| `skins.py` | Pictures and materials: paint, joints, rivets, dirt, screens |
| `meshes.py` | Tubes, turned parts, boxes, smooth shading, and the glTF writer |

Axes while drawing: x to the right, y ahead, z up, metres; `s` is the distance behind the nose. The landing gear moves by one animation, `Gear`,
from up (0) to down (1); its stays are worked out so that they always end at the leg. After a change to the gear, look at it at several moments of
that animation: wheels, doors and stays pass each other with a few centimetres to spare.

The pictures are files beside the model, so that Godot compresses them for the graphics card. Their settings are in the `.import` files: keep
`compress/mode=2` and `mipmaps/generate=true`.
