"""Writes a tileset for tests, with a district of one tile: a square of ground, 400 m wide, with rows of blocks and streets between them.

usage: python tools/ci/mini_tileset.py <folder> [lat lon height]
"""
import json, math, os, struct, sys


def main():
    folder = sys.argv[1]
    lat, lon, h = map(float, sys.argv[2:5]) if len(sys.argv) > 4 else (40.41265, -3.70895, 690.0)
    points, normals, index = [], [], []

    def quad(a, b, c, d):
        u, v = [q - p for p, q in zip(a, b)], [q - p for p, q in zip(a, d)]
        n = [u[1] * v[2] - u[2] * v[1], u[2] * v[0] - u[0] * v[2], u[0] * v[1] - u[1] * v[0]]
        size = math.sqrt(sum(x * x for x in n))
        i = len(points)
        points.extend((a, b, c, d)); normals.extend([[x / size for x in n]] * 4)
        index.extend((i, i + 1, i + 2, i, i + 2, i + 3))

    # glTF axes: x east, y up, z south
    quad((-200, 0, 200), (200, 0, 200), (200, 0, -200), (-200, 0, -200))
    for x in range(-180, 180, 40):
        for z in range(-180, 180, 40):
            a, b, c, d = (x, z + 26), (x + 26, z + 26), (x + 26, z), (x, z)
            quad(*((p, 15, q) for p, q in (a, b, c, d)))
            for (p, q), (r, s) in ((a, b), (b, c), (c, d), (d, a)):
                quad((p, 0, q), (r, 0, s), (r, 15, s), (p, 15, q))
    flat = lambda rows: struct.pack(f"<{3 * len(rows)}f", *(v for r in rows for v in r))
    parts = [flat(points), flat(normals), struct.pack(f"<{len(index)}I", *index)]
    views, at = [], 0
    for p in parts:
        views.append({"buffer": 0, "byteOffset": at, "byteLength": len(p)}); at += len(p)
    vec = {"componentType": 5126, "type": "VEC3", "count": len(points)}
    doc = {"asset": {"version": "2.0"}, "scene": 0, "scenes": [{"nodes": [0]}], "nodes": [{"mesh": 0}],
           "meshes": [{"primitives": [{"attributes": {"POSITION": 0, "NORMAL": 1}, "indices": 2, "material": 0}]}],
           "materials": [{"pbrMetallicRoughness": {"baseColorFactor": [.7, .65, .55, 1], "metallicFactor": 0}}],
           "accessors": [{**vec, "bufferView": 0, "min": [min(p[i] for p in points) for i in range(3)], "max": [max(p[i] for p in points) for i in range(3)]},
                         {**vec, "bufferView": 1}, {"bufferView": 2, "componentType": 5125, "type": "SCALAR", "count": len(index)}],
           "bufferViews": views, "buffers": [{"byteLength": at}]}
    js = json.dumps(doc).encode()
    js += b" " * (-len(js) % 4)
    blob = b"".join(parts)
    # east, north, up and the origin, in ECEF
    p, l = math.radians(lat), math.radians(lon)
    e2 = 0.00669437999014
    n = 6378137.0 / math.sqrt(1 - e2 * math.sin(p) ** 2)
    transform = [-math.sin(l), math.cos(l), 0, 0,
                 -math.sin(p) * math.cos(l), -math.sin(p) * math.sin(l), math.cos(p), 0,
                 math.cos(p) * math.cos(l), math.cos(p) * math.sin(l), math.sin(p), 0,
                 (n + h) * math.cos(p) * math.cos(l), (n + h) * math.cos(p) * math.sin(l), (n * (1 - e2) + h) * math.sin(p), 1]
    # the layer "district", as the tiler writes it, and the tileset above it
    dlat, dlon = 200 / 6371000, 200 / 6371000 / math.cos(p)
    volume = {"region": [l - dlon, p - dlat, l + dlon, p + dlat, h - 5, h + 25]}
    os.makedirs(os.path.join(folder, "district"), exist_ok=True)
    with open(os.path.join(folder, "district", "tile.glb"), "wb") as f:
        f.write(struct.pack("<4sII", b"glTF", 2, 28 + len(js) + len(blob)) + struct.pack("<I4s", len(js), b"JSON") + js + struct.pack("<I4s", len(blob), b"BIN\0") + blob)
    for file, root in (("district/tileset.json", {"transform": transform, "geometricError": 0, "content": {"uri": "tile.glb"}}),
                       ("tileset.json", {"geometricError": 500, "content": {"uri": "district/tileset.json"}})):
        with open(os.path.join(folder, file), "w") as f:
            json.dump({"asset": {"version": "1.1"}, "geometricError": 500, "root": {"boundingVolume": volume, "refine": "REPLACE", **root}}, f)


main()
