# The carrier's fighter

`project/models/fa-18e` is drawn by the program here, pictures included. Nothing in it comes from elsewhere. It is simpler than the
airliner: there to try everything that moves, not to be looked at from a metre away. To make it again:

```sh
pip install numpy scipy pillow
python tools/fighter/make_hornet.py project/models        # --draft: small pictures
```

`form.py` has the shape as functions, `paint.py` the pictures, `make_hornet.py` the parts with their hinges, the landing gear's movement and
`model.yaml`. Shapes and the glTF file come from `tools/aircraft/meshes.py`.

The origin is 10.35 m behind the nose. With the struts out the wheels touch 2.05 m below it: the nose wheels 5.05 m ahead, the main wheels
0.37 m behind and 1.56 m to either side. A host needs these to put it on a deck.
