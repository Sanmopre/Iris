"""Makes Iris' own ships (project/models/<name>/) from the shapes that the terrain generator draws at quays and in marinas.

  1. Build export_ships.cpp against the sources of spain_tileset_generator (tools/ships/README.md) and run it: --print shows how.
  2. python make_ships.py <folder with the .bin files> <spain_tileset_generator> <Iris/project/models>

Needs numpy and Pillow. The ships share their pictures (project/models/ship_pictures)."""
import argparse
import json
import struct
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageFilter

# name: design, length, beam, tiers of containers, seed of its paint, what it is, metacentric height (m)
SHIPS = {
    "container_ship": ("container", 210, 32, 5, 3, "Container ship, 210 m", 1.6),
    "tanker": ("tanker", 183, 32, 0, 4, "Product tanker, 183 m", 3.5),
    "bulk_carrier": ("bulk", 190, 32, 0, 5, "Bulk carrier with cranes, 190 m", 3.0),
    "cargo_ship": ("cargo", 98, 15.5, 0, 6, "Coaster, 98 m", 1.0),
    "ferry": ("ferry", 152, 25, 0, 7, "Car ferry, 152 m", 2.0),
    "cruise_ship": ("cruise", 250, 32, 0, 8, "Cruise ship, 250 m", 2.2),
    "fast_ferry": ("fast_ferry", 86, 24, 0, 9, "Fast catamaran ferry, 86 m", 0),
    "tug": ("tug", 30, 10.5, 0, 10, "Harbour tug, 30 m", 1.4),
    "trawler": ("trawler", 24, 7.2, 0, 11, "Trawler, 24 m", 0.8),
    "yacht": ("yacht", 12, 3.8, 0, 12, "Sailing yacht under engine, 12 m", 1.1),
    "motorboat": ("motorboat", 10, 3.4, 0, 13, "Motorboat, 10 m", 0.9),
    "open_boat": ("open_boat", 6, 2.2, 0, 14, "Open boat with an outboard engine, 6 m", 0.7),
}
HULL_M, PAINT_M = 24.0, 6.0  # metres that a picture covers


def materials():
    def m(name, rough, metal=0.0, tex=None, normal=None, **more):
        pbr = {"roughnessFactor": rough, "metallicFactor": metal}
        if tex is not None:
            pbr["baseColorTexture"] = {"index": tex}
        out = {"name": name, "pbrMetallicRoughness": pbr, **more}
        if normal is not None:
            out["normalTexture"] = {"index": normal}
        return out
    return {
        "hull": m("ship_hull", 0.42, tex=0, normal=1),
        "paint": m("ship_paint", 0.5, tex=2, normal=3),
        "box": m("ship_container", 0.6, tex=4, normal=5),
        "marks": m("ship_marks", 0.6, tex=6, alphaMode="MASK", alphaCutoff=0.5),
        "steel": m("ship_steel", 0.4, 0.6),
        "rubber": m("ship_rubber", 0.92),
        "glass": m("ship_glass", 0.06, 0.1),  # its colour is the material's: Godot leaves out the vertices' for this one
        "lamp": m("ship_lamp", 0.4),
    }


PICTURES = ["hull.jpg", "hull_n.jpg", "paint.jpg", "paint_n.jpg", "container_box.jpg", "container_box_n.jpg", "marks.png"]


def material_of(name):
    base, _, kind = name.partition("#")
    if kind in ("hull", "box", "marks"):
        return kind
    return {"painted_metal": "paint", "steel": "steel", "aluminium": "steel", "rubber": "rubber", "glass": "glass", "light": "lamp",
            "water": "glass", "plastic": "rubber", "metal_sheet": "paint"}.get(base, "paint")


def read(path):
    data, at = path.read_bytes(), 0
    while at < len(data):
        end = data.index(b"\n", at)
        _, name, _level, v, i = data[at:end].decode().split()
        v, i, at = int(v), int(i), end + 1
        verts = np.frombuffer(data, "<f4", v * 11, at).reshape(-1, 11).copy()
        at += v * 44
        idx = np.frombuffer(data, "<u4", i, at).copy()
        at += i * 4
        yield name, verts, idx


def write_glb(path, name, parts):
    """parts: material -> (vertices, indices)."""
    mats = materials()
    used = list(parts)
    chunks, views, accessors, prims = [], [], [], []

    def add(array, target, kind, comp, **more):
        raw = array.tobytes()
        raw += b"\0" * (-len(raw) % 4)
        views.append({"buffer": 0, "byteOffset": sum(map(len, chunks)), "byteLength": len(raw), "target": target})
        chunks.append(raw)
        accessors.append({"bufferView": len(views) - 1, "componentType": comp, "count": len(array), "type": kind, **more})
        return len(accessors) - 1

    for n, mat in enumerate(used):
        v, idx = parts[mat]
        # one vertex for all corners that are the same
        key = np.round(v * np.array([1e3] * 3 + [1e2] * 3 + [255] * 3 + [1e3] * 2)).astype(np.int64)
        _, first, back = np.unique(key, axis=0, return_index=True, return_inverse=True)
        v, idx = v[first], back.reshape(-1)[idx]
        t = idx.reshape(-1, 3)
        t = t[(t[:, 0] != t[:, 1]) & (t[:, 1] != t[:, 2]) & (t[:, 0] != t[:, 2])]
        pos = np.stack([-v[:, 0], v[:, 2], v[:, 1]], 1).astype("<f4")
        nrm = np.stack([-v[:, 3], v[:, 5], v[:, 4]], 1)
        nrm = (nrm / np.maximum(np.linalg.norm(nrm, axis=1, keepdims=True), 1e-9)).astype("<f4")
        col = np.concatenate([np.clip(v[:, 6:9] * 255 + 0.5, 0, 255), np.full((len(v), 1), 255)], 1).astype(np.uint8)
        size = {"hull": HULL_M, "paint": PAINT_M}.get(mat, 1.0)
        attributes = {"POSITION": add(pos, 34962, "VEC3", 5126, min=pos.min(0).tolist(), max=pos.max(0).tolist()),
                      "NORMAL": add(nrm, 34962, "VEC3", 5126)}
        if mat == "glass":
            mats[mat]["pbrMetallicRoughness"]["baseColorFactor"] = [round(float(c), 4) for c in np.median(v[:, 6:9], 0)] + [1.0]
        else:
            attributes["COLOR_0"] = add(col, 34962, "VEC4", 5121, normalized=True)
        if mat in ("hull", "paint", "box", "marks"):
            attributes["TEXCOORD_0"] = add((v[:, 9:11] / size).astype("<f4"), 34962, "VEC2", 5126)
        flat = t.reshape(-1)
        small = len(v) < 65536
        prims.append({"attributes": attributes, "material": n,
                      "indices": add(flat.astype("<u2" if small else "<u4"), 34963, "SCALAR", 5123 if small else 5125)})
    # the pictures that are used
    pictures, chosen = [], []
    for mat in used:
        m = json.loads(json.dumps(mats[mat]))
        for holder, slot in ((m["pbrMetallicRoughness"], "baseColorTexture"), (m, "normalTexture")):
            if slot in holder:
                file = PICTURES[holder[slot]["index"]]
                if file not in pictures:
                    pictures.append(file)
                holder[slot]["index"] = pictures.index(file)
        chosen.append(m)
    doc = {"asset": {"version": "2.0", "generator": "Iris tools/ships/make_ships.py"}, "scene": 0, "scenes": [{"nodes": [0]}],
           "nodes": [{"name": name, "mesh": 0}], "meshes": [{"name": name, "primitives": prims}], "materials": chosen,
           "images": [{"uri": "../ship_pictures/" + f} for f in pictures], "samplers": [{"wrapS": 10497, "wrapT": 10497}],
           "textures": [{"source": i, "sampler": 0} for i in range(len(pictures))],
           "accessors": accessors, "bufferViews": views, "buffers": [{"byteLength": sum(map(len, chunks))}]}
    text = json.dumps(doc, separators=(",", ":")).encode()
    text += b" " * (-len(text) % 4)
    body = b"".join(chunks)
    path.write_bytes(struct.pack("<4sII", b"glTF", 2, 28 + len(text) + len(body)) + struct.pack("<I4s", len(text), b"JSON") + text
                     + struct.pack("<I4s", len(body), b"BIN\0") + body)


def noise(size, cells, rng):
    """Smooth noise that repeats, 0..1; cells: (across, down)."""
    grid = rng.random((cells[1], cells[0]))
    y, x = np.meshgrid(np.arange(size) / size * cells[1], np.arange(size) / size * cells[0], indexing="ij")
    iy, ix = y.astype(int), x.astype(int)
    fy, fx = y - iy, x - ix
    fy, fx = fy * fy * (3 - 2 * fy), fx * fx * (3 - 2 * fx)
    a, b = grid[iy, ix], grid[iy, (ix + 1) % cells[0]]
    c, d = grid[(iy + 1) % cells[1], ix], grid[(iy + 1) % cells[1], (ix + 1) % cells[0]]
    return (a * (1 - fx) + b * fx) * (1 - fy) + (c * (1 - fx) + d * fx) * fy


def hull_picture(folder):
    """Plates with their seams, slightly dented between the frames; faded paint, scrapes, and rust that runs down."""
    n = 1024
    rng = np.random.default_rng(5)
    y, x = np.meshgrid(np.arange(n) / n * HULL_M, np.arange(n) / n * HULL_M, indexing="ij")  # y runs down the ship's side
    row = np.floor(y / 2.4)
    seam_h = np.minimum(y % 2.4, 2.4 - y % 2.4)
    shifted = x + (row % 2) * 4.0
    seam_v = np.minimum(shifted % 8.0, 8.0 - shifted % 8.0)
    weld = np.exp(-(np.minimum(seam_h, seam_v) / 0.03) ** 2)
    dents = 0.010 * np.cos(2 * np.pi * x / 0.8) * (0.4 + 0.6 * noise(n, (12, 10), rng)) + 0.02 * noise(n, (30, 20), rng)
    height = dents + 0.008 * weld
    dx = (np.roll(height, -1, 1) - np.roll(height, 1, 1)) / (2 * HULL_M / n)
    dy = (np.roll(height, -1, 0) - np.roll(height, 1, 0)) / (2 * HULL_M / n)
    normal = np.stack([-dx, dy, np.ones_like(dx)], -1)
    normal /= np.linalg.norm(normal, axis=-1, keepdims=True)
    Image.fromarray(((normal * 0.5 + 0.5) * 255).astype(np.uint8)).save(folder / "hull_n.jpg", quality=90)
    fade = 0.86 + 0.14 * noise(n, (9, 7), rng) - 0.05 * noise(n, (60, 60), rng)
    streaks = noise(n, (170, 3), rng) * noise(n, (40, 4), rng)
    streaks = np.clip((streaks - 0.42) * 3.0, 0, 1)
    scrapes = np.clip((noise(n, (14, 160), rng) * noise(n, (6, 9), rng) - 0.55) * 5, 0, 1)
    rust = np.zeros((n, n))
    for _ in range(26):
        cx, cy, length, w = rng.integers(n), rng.integers(n), rng.integers(40, 260), rng.uniform(1.2, 4)
        d = (np.arange(n) - cx + n / 2) % n - n / 2
        for k in range(length):
            rust[(cy + k) % n] = np.maximum(rust[(cy + k) % n], np.exp(-(d / (w * (1 + k / length))) ** 2) * (1 - k / length) * rng.uniform(0.6, 0.8))
    rust = np.maximum(rust, weld * np.clip(noise(n, (20, 20), rng) - 0.55, 0, 1) * 1.6)
    col = np.repeat((fade - 0.10 * streaks - 0.04 * weld)[..., None], 3, -1)
    col = col * (1 - 0.25 * scrapes[..., None]) + 0.25 * scrapes[..., None] * 0.95
    col = col * (1 - rust[..., None]) + rust[..., None] * np.array([0.62, 0.40, 0.27])
    Image.fromarray((np.clip(col, 0, 1) * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(0.4)).save(folder / "hull.jpg", quality=88)


def main():
    p = argparse.ArgumentParser()
    p.add_argument("bins", nargs="?", type=Path)
    p.add_argument("generator", nargs="?", type=Path)
    p.add_argument("models", nargs="?", type=Path)
    p.add_argument("--print", action="store_true", help="the ships as arguments of export_ships")
    a = p.parse_args()
    if a.print:
        print(" ".join(":".join(map(str, (n, *s[:5]))) for n, s in SHIPS.items()))
        return
    pictures = a.models / "ship_pictures"
    pictures.mkdir(exist_ok=True)
    hull_picture(pictures)
    for f in PICTURES[2:]:
        image = Image.open(a.generator / "assets/textures/industry" / f)
        image.thumbnail((1024, 1024) if f != "marks.png" else (1024, 1024))
        image.save(pictures / f, **({"quality": 88} if f.endswith("jpg") else {}))
    for name, (_, length, beam, _, _, title, gm) in SHIPS.items():
        parts = {}
        for source, v, idx in read(a.bins / f"{name}.bin"):
            parts.setdefault(material_of(source), []).append((v, idx))
        merged = {}
        for mat, pieces in parts.items():
            at = np.cumsum([0] + [len(v) for v, _ in pieces])
            merged[mat] = (np.concatenate([v for v, _ in pieces]), np.concatenate([i + o for (_, i), o in zip(pieces, at)]))
        folder = a.models / name
        folder.mkdir(exist_ok=True)
        write_glb(folder / f"{name}.glb", name, merged)
        lines = ["# Written by tools/ships/make_ships.py", "irisModel: 1", f'description: "{title}"', 'author: "Iris (spain_tileset_generator)"',
                 f"file: {name}.glb", "hull:", "  waterline: 0"]
        if gm:
            lines.append(f"  metacentric_height: {gm}")
        (folder / "model.yaml").write_text("\n".join(lines) + "\n", encoding="utf-8")
        print(name, sum(len(i) // 3 for _, i in merged.values()), "triangles", (folder / f"{name}.glb").stat().st_size // 1024, "KB")


if __name__ == "__main__":
    sys.exit(main())
