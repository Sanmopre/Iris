#!/usr/bin/env python3
"""Makes project/assets/geoid/geoid.bin: how far mean sea level is above the WGS84 ellipsoid, for Geoid (geoid.gd).

    pip install numpy tifffile imagecodecs
    tools/make_geoid.py <us_nga_egm08_25.tif> <es_ign_egm08-rednap.tif> <es_ign_egm08-rednap-canarias.tif>

All from https://cdn.proj.org: EGM2008 of the whole Earth (NGA, public domain), taken here every 5 arc minutes, and
EGM08-REDNAP of Spain, the mainland with the Balearic Islands and the Canary Islands (IGN, CC BY 4.0), the one the tilesets'
heights are made with.

The file: "GEOID1\\n", the length of a JSON text (u32) and the text, then the blocks. The text lists the grids, the finest
first: west, north, step (degrees), columns, rows, block (cells along a side), blocks ([offset from the first block, bytes],
row by row from the north west). A block has the nodes of its cells, those of the next block's edge included: i16 centimetres,
each the difference to the one west of it (the first of a row: to 0), compressed with zlib.
"""
import json
import pathlib
import struct
import sys
import zlib

import numpy as np
import tifffile

OUT = pathlib.Path(__file__).resolve().parent.parent / "project/assets/geoid/geoid.bin"


def grid(name, metres, west, north, step, block, body):
    cm = np.round(metres * 100).astype("<i2")
    rows, columns = cm.shape
    blocks = []
    for r in range(0, rows - 1, block):
        for c in range(0, columns - 1, block):
            part = cm[r:r + block + 1, c:c + block + 1]
            packed = zlib.compress(np.diff(part, axis=1, prepend=np.int16(0)).astype("<i2").tobytes(), 9)
            blocks.append([len(body), len(packed)])
            body.extend(packed)
    return {"name": name, "west": west, "north": north, "step": step, "columns": columns, "rows": rows, "block": block, "blocks": blocks}


def main():
    world = tifffile.imread(sys.argv[1])[::2, ::2]
    world = np.concatenate([world, world[:, :1]], axis=1)  # 180 E is 180 W
    spain = tifffile.imread(sys.argv[2])
    canaries = tifffile.imread(sys.argv[3])
    body = bytearray()
    grids = [grid("EGM08-REDNAP", spain, -9.5, 44.0, 1 / 60, 120, body),
             grid("EGM08-REDNAP Canary Islands", canaries, -18.5, 29.5, 1 / 60, 120, body), grid("EGM2008", world, -180.0, 90.0, 1 / 12, 120, body)]
    head = json.dumps({"grids": grids}, separators=(",", ":")).encode()
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_bytes(b"GEOID1\n" + struct.pack("<I", len(head)) + head + body)
    print(OUT, OUT.stat().st_size)


main()
