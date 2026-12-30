# Ship models

The twelve ships in `project/models` come from the ship models that
[spain_tileset_generator](https://github.com/Sanmopre/spain_tileset_generator) puts into harbours, with their hulls under water. To make them again:

1. Build the exporter with the sources of that repository's `tiler/src` (here `$TILER`):

   ```sh
   g++ -std=c++20 -O1 -ffunction-sections -fdata-sections -I"$TILER" -I/usr/include/gdal -Wl,--gc-sections \
       tools/ships/export_ships.cpp "$TILER"/{ship_models,industry_models,objmesh}.cpp -lgdal -o export_ships
   ```

   It needs `nlohmann-json3-dev` and `libgdal-dev`.
2. `python3 tools/ships/make_ships.py` writes the `.glb` and `model.yaml` files; `--help` lists its arguments.

Each model stands with its waterline at the origin, bow forward.
