#!/usr/bin/env python3
"""Makes the vehicles of project/models from the source models (vehicles.json says which, and where they come from).

    python tools/vehicles/build_vehicles.py <folder with the unpacked sources> [name ...]

The sources are cars of 40 to 60 separate parts with some 20 materials each: over a hundred draws per car. Iris shows hundreds of
cars, so every vehicle becomes one mesh whose parts are moved by the shader (scripts/entities/vehicles/vehicle.gdshader):

  <name>.glb   mesh "near": surfaces body, tyres, glass, halo; mesh "far": body without the interior and the small things, halo
    COLOR_0      rgb: the square root of the linear colour; a: ambient occlusion (body, tyres, far) or opacity (glass)
    TEXCOORD_0   metallic, roughness; on plates and displays: the place on them
    TEXCOORD_1   part (what it moves with: PARTS) / 255, kind (paint, plate, which lamp: KINDS) / 255
  model.yaml   the descriptor, with the `vehicle` block: size, wheels, parts and lamps, for GroundVehicleDriver

Axes of the result: +Z forward, +Y up, +X left (glTF), metres; the origin is on the ground under the middle of the body.
Needs numpy; embreex and trimesh for the ambient occlusion, fast-simplification and scipy for the far mesh.
"""
import json
import os
import struct
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "..", "project", "models")

# What a vertex moves with. Kept equal to vehicle.gdshader.
BODY, STEERING_WHEEL, UNDERBODY = 0, 1, 2
WHEEL = 8        # 8..15: wheel i, spins and steers
HUB = 16         # 16..23: its calliper, steers only
DOOR = 24        # 24..31: door i of the descriptor

# What a surface is, where the shader does something of its own.
KIND = {"none": 0, "paint": 1, "plate": 2, "display": 3, "glass": 4, "interior": 5, "lens": 6,
        "low": 10, "high": 11, "day": 12, "tail": 13, "brake": 14, "left": 15, "right": 16, "reverse": 17,
        "fog_front": 18, "fog_rear": 19, "plate_lamp": 20, "beacon_a": 21, "beacon_b": 22, "position": 23, "taxi": 24}
LAMP_OF_NODE = [("Light_Low_Beam", "low"), ("Light_High_Beam", "high"), ("Light_Day", "day"), ("Light_Position", "position"),
                ("Light_Tail", "tail"), ("Light_Brake", "brake"), ("Light_Indicator_Left", "left"),
                ("Light_Indicator_Right", "right"), ("Light_Reverse", "reverse"), ("Light_License_Plate", "plate_lamp")]
DOOR_NAMES = {"Door_Left_0": "front_left", "Door_Right_0": "front_right", "Door_Left_1": "rear_left", "Door_Right_1": "rear_right",
              "Door_Rear_0": "boot", "Door_Rear_1": "boot_2", "Door_Front_0": "bonnet", "Door_Top_0": "roof"}
CTYPE = {5120: np.int8, 5121: np.uint8, 5122: np.int16, 5123: np.uint16, 5125: np.uint32, 5126: np.float32}
WIDTH = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}


class Glb:
    def __init__(self, path):
        data = open(path, "rb").read()
        n = struct.unpack("<I", data[12:16])[0]
        self.json = json.loads(data[20:20 + n])
        self.bin = data[20 + n + 8:]

    def accessor(self, i):
        a = self.json["accessors"][i]
        v = self.json["bufferViews"][a["bufferView"]]
        t, w = np.dtype(CTYPE[a["componentType"]]), WIDTH[a["type"]]
        start = v.get("byteOffset", 0) + a.get("byteOffset", 0)
        stride = v.get("byteStride", 0) or t.itemsize * w
        raw = np.frombuffer(self.bin, np.uint8, stride * (a["count"] - 1) + t.itemsize * w, start)
        rows = np.lib.stride_tricks.as_strided(raw, (a["count"], t.itemsize * w), (stride, 1))
        out = np.ascontiguousarray(rows).view(t).reshape(a["count"], w)
        return out / float(np.iinfo(t).max) if a.get("normalized") else out


def matrix(node):
    if "matrix" in node:
        return np.array(node["matrix"], float).reshape(4, 4).T
    m = np.eye(4)
    x, y, z, w = node.get("rotation", [0, 0, 0, 1])
    m[:3, :3] = np.array([[1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)],
                          [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)],
                          [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)]]) * np.array(node.get("scale", [1, 1, 1]))
    m[:3, 3] = node.get("translation", [0, 0, 0])
    return m


# The sources look along +X: turn them to +Z.
TURN = np.array([[0, 0, -1, 0], [0, 1, 0, 0], [1, 0, 0, 0], [0, 0, 0, 1]], float)


class Piece:
    """Triangles of one material that move together."""
    def __init__(self, pos, nrm, tri, colour, metal, rough, part=BODY, kind="none", surface="body", tag=""):
        self.pos, self.nrm, self.tri = pos, nrm, tri
        self.colour, self.metal, self.rough = colour, metal, rough
        self.part, self.kind, self.surface, self.tag = part, kind, surface, tag
        self.uv = None


def compact(p):
    used, inverse = np.unique(p.tri.ravel(), return_inverse=True)
    p.pos, p.nrm, p.tri = p.pos[used], p.nrm[used], inverse.reshape(-1, 3)
    if p.uv is not None:
        p.uv = p.uv[used]
    return p


def components(pos, tri):
    """Connected pieces of a triangle soup (vertices at the same place count as one): a label per triangle."""
    _, same = np.unique(np.round(pos * 5000).astype(np.int64), axis=0, return_inverse=True)
    t = same.ravel()[tri]
    label = np.arange(same.max() + 1)
    while True:
        low = label[t].min(axis=1)
        new = label.copy()
        for k in range(3):
            np.minimum.at(new, t[:, k], low)
        new = new[new]
        if (new == label).all():
            break
        label = new
    return label[t[:, 0]]


def primitives(glb):
    """(names from the root down, world matrix, positions, normals, triangles, material) of every primitive."""
    j = glb.json

    def walk(i, m, names):
        node = j["nodes"][i]
        m = m @ matrix(node)
        names = names + [(node.get("name", ""), m)]
        if "mesh" in node:
            for p in j["meshes"][node["mesh"]]["primitives"]:
                pos = glb.accessor(p["attributes"]["POSITION"]).astype(float)
                nrm = glb.accessor(p["attributes"]["NORMAL"]).astype(float)
                tri = glb.accessor(p["indices"]).reshape(-1, 3).astype(np.int64)
                if np.linalg.det(m[:3, :3]) < 0:
                    tri = tri[:, ::-1]
                world = pos @ m[:3, :3].T + m[:3, 3]
                n = nrm @ np.linalg.inv(m[:3, :3])
                n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-9)
                yield names, m, world, n, tri, j["materials"][p["material"]], pos
        for c in node.get("children", []):
            yield from walk(c, m, names)
    for r in j["scenes"][j.get("scene", 0)]["nodes"]:
        yield from walk(r, TURN, [])


def plate(names, m, pos, local, tri, colour):
    """A number plate: its front, with the place on it in the uv (0,0 lower left as read, 1,1 upper right)."""
    p = Piece(pos, None, tri, colour, 0.0, 0.4, kind="plate", tag="plate")
    lo, hi = local.min(axis=0), local.max(axis=0)
    # The plate's own axes: +X out of it, +Y up; read from outside, right is up x out = Y x X = -Z
    p.uv = np.stack([(hi[2] - local[:, 2]) / (hi[2] - lo[2]), (local[:, 1] - lo[1]) / (hi[1] - lo[1])], axis=1)
    return p


def read_openx(path, entry):
    glb = Glb(path)
    pieces, wheels, doors, lamps, steering = [], {}, {}, [], None
    for names, m, pos, nrm, tri, material, local in primitives(glb):
        last = names[-1][0]
        chain = [n for n, _ in names]
        mat = material["name"]
        pbr = material.get("pbrMetallicRoughness", {})
        base = pbr.get("baseColorFactor", [1, 1, 1, 1])
        p = Piece(pos, nrm, tri, np.array(base[:3]), pbr.get("metallicFactor", 1.0), pbr.get("roughnessFactor", 1.0), tag=last)
        # What it moves with
        for n, nm in names:
            if n.startswith("Grp_Wheel_") and n[10].isdigit():
                axle, side = int(n[10]), int(n[12])
                i = axle * 2 + (0 if side == 1 else 1)  # 0 front left, 1 front right, 2 rear left, 3 rear right
                wheels.setdefault(i, {"pivot": nm[:3, 3].copy(), "axle": axle, "radius": 0.0})
                spins = any(c.startswith("Grp_Wheel_Steering_Rotating") for c in chain)
                p.part = (WHEEL if spins else HUB) + i
                if spins:
                    r = np.linalg.norm(pos[:, 1:] - nm[1:3, 3], axis=1).max()
                    wheels[i]["radius"] = max(wheels[i]["radius"], r)
            elif n.startswith("Grp_Door_") and n[4:] in DOOR_NAMES and n[4:] not in entry.get("fixed", []):
                d = doors.setdefault(n[4:], {"pivot": nm[:3, 3].copy(), "axis": nm[:3, 1].copy(), "points": []})
                d["points"].append(pos)
                p.part = DOOR + list(doors).index(n[4:])
            elif n == "Grp_Steering_Wheel":
                p.part = STEERING_WHEEL
                steering = steering or {"pivot": nm[:3, 3].copy(), "axis": None, "points": []}
                steering["points"].append(pos)
        # What it is
        lamp = next((k for prefix, k in LAMP_OF_NODE if last.startswith(prefix)), None)
        if last.startswith("Light_Fog"):
            lamp = "fog_front" if pos[:, 2].mean() > 0 else "fog_rear"
        interior = any(c.startswith("Grp_Interior") for c in chain)
        if "License_Plate" in last and not last.startswith("Light"):
            if mat == "License_Plate_Black":
                continue  # the letters: the shader draws them
            if mat == "License_Plate_White":
                q = plate(names, m, pos, local, tri, np.array([0.8, 0.8, 0.8]))
                q.nrm, q.part = nrm, p.part
                p = q
        elif lamp is not None and mat.startswith("Lamp"):
            p.kind = lamp
            lamps.append({"kind": lamp, "at": pos.mean(axis=0), "size": float(np.ptp(pos, axis=0).max()), "part": p.part})
        elif mat in ("Body", "Body_Alt", "Body_Mirror") and not interior:
            p.kind = "paint"
        elif interior:
            p.kind = "interior"
        if material.get("alphaMode") == "BLEND":
            p.surface = "glass"
            p.kind = "glass" if "Glass" in mat else "lens"
            p.alpha = base[3]
        elif mat.startswith("Tire") or mat == "Black_Rubber":
            p.surface = "tyres"
        pieces.append(p)
    if steering is not None:
        pts = np.concatenate(steering["points"]) - steering["pivot"]
        _, _, v = np.linalg.svd(pts - pts.mean(axis=0), full_matrices=False)
        axis = v[2] if v[2][2] < 0 else -v[2]  # a ring: the thinnest direction is the column; towards the driver
        steering["axis"] = axis
    return pieces, wheels, doors, lamps, steering




def read_3dcity(path, entry):
    """Vehicles of 3dcity: one mesh per material, so wheels and lamps are told apart by where they are."""
    glb = Glb(path)
    parts, lamps, doors = [], [], {}
    tyres = []
    for names, m, pos, nrm, tri, material, _ in primitives(glb):
        pbr = material["pbrMetallicRoughness"]
        mat = material["name"]
        base = np.array(pbr["baseColorFactor"][:3])
        label = components(pos, tri)
        for l in np.unique(label):
            p = compact(Piece(pos, nrm, tri[label == l], base, pbr.get("metallicFactor", 0.0), pbr.get("roughnessFactor", 0.5), tag=mat))
            parts.append(p)
            if mat == "tyre":
                tyres.append(p)
    ground = min(p.pos[:, 1].min() for p in tyres)
    whole = np.concatenate([p.pos for p in parts])
    middle = (whole[:, 2].max() + whole[:, 2].min()) / 2
    for p in parts:
        p.pos = p.pos - np.array([0, ground, middle])
    # A wheel: tyres of about the same height as the axle, near one another
    wheels = {}
    spots = []
    for p in tyres:
        c = (p.pos.max(axis=0) + p.pos.min(axis=0)) / 2
        r = np.ptp(p.pos[:, 1]) / 2
        near = next((s for s in spots if abs(s["pivot"][2] - c[2]) < 0.4 and s["pivot"][0] * c[0] > 0), None)
        if near is None:
            spots.append({"pivot": c, "radius": r})
        elif r > near["radius"]:
            near["radius"], near["pivot"] = r, c
    rows = sorted({round(s["pivot"][2], 1) for s in spots}, reverse=True)
    for s in spots:
        axle = rows.index(round(s["pivot"][2], 1))
        wheels[axle * 2 + (0 if s["pivot"][0] > 0 else 1)] = {"pivot": s["pivot"], "axle": axle, "radius": s["radius"]}
    top, front, rear = whole[:, 1].max() - ground, whole[:, 2].max() - middle, whole[:, 2].min() - middle
    for p in parts:
        c = p.pos.mean(axis=0)
        if p.tag in ("tyre", "rim", "hub", "chrome"):
            for i, w in wheels.items():
                d = p.pos - w["pivot"]
                if np.linalg.norm(d[:, 1:], axis=1).max() < w["radius"] * 1.05 and abs(d[:, 0]).max() < 0.6 and w["pivot"][0] * c[0] > 0:
                    p.part = WHEEL + i
        if p.tag == "tyre":
            p.surface = "tyres"
        elif p.tag == "paint":
            p.kind = "paint"
        elif p.tag == "glass":
            p.kind = "glass"
        elif p.tag == "screen":
            p.kind = "glass"
        elif p.tag in ("plate", "white") and abs(c[2]) > front - 0.2 and np.ptp(p.pos[:, 0]) < 0.7:
            p.kind = "plate"
            lo, hi = p.pos.min(axis=0), p.pos.max(axis=0)
            p.uv = np.stack([(p.pos[:, 0] - lo[0]) / (hi[0] - lo[0]), (p.pos[:, 1] - lo[1]) / (hi[1] - lo[1])], axis=1)
            if c[2] < 0:
                p.uv[:, 0] = 1.0 - p.uv[:, 0]
        elif p.tag == "gloss" and "bus" in entry["name"] and c[2] > front - 0.6 and c[1] > 2.3 and np.ptp(p.pos[:, 0]) > 1.0:
            p.kind = "display"
            lo, hi = p.pos.min(axis=0), p.pos.max(axis=0)
            p.uv = np.stack([(hi[0] - p.pos[:, 0]) / (hi[0] - lo[0]), (p.pos[:, 1] - lo[1]) / (hi[1] - lo[1])], axis=1)
            p.uv[:, 0] = 1.0 - p.uv[:, 0]
        elif c[1] < top * 0.75:
            if p.tag == "lamp":
                p.kind = "low" if c[2] > front - 1.0 else ("reverse" if c[2] < rear + 1.0 else "none")
            elif p.tag == "red" and c[2] < rear + 1.0:
                p.kind = "tail" if (int(abs(c[1]) * 20) % 2) else "brake"
            elif p.tag == "amber" and (c[2] > front - 1.0 or c[2] < rear + 1.0):
                p.kind = "left" if c[0] > 0 else "right"
        if KIND[p.kind] >= 10:
            lamps.append({"kind": p.kind, "at": c, "size": float(np.ptp(p.pos, axis=0).max())})
    if not any(p.kind == "tail" for p in parts):
        for p in parts:
            if p.kind == "brake":
                p.kind = "tail"
        for l in lamps:
            l["kind"] = "tail" if l["kind"] == "brake" else l["kind"]
    return parts, wheels, doors, lamps, None


def box(lo, hi, colour, metal=0.0, rough=0.5, kind="none", surface="body"):
    pos, nrm, tri = [], [], []
    for axis in range(3):
        for s in (0, 1):
            u, v = (axis + 1) % 3, (axis + 2) % 3
            n = np.zeros(3)
            n[axis] = 1 if s else -1
            quad = []
            for a, b in ((0, 0), (1, 0), (1, 1), (0, 1)):
                c = np.zeros(3)
                c[axis], c[u], c[v] = s, a, b
                quad.append(np.array(lo) + c * (np.array(hi) - np.array(lo)))
            k = len(pos)
            pos += quad
            nrm += [n] * 4
            t = [(0, 1, 2), (0, 2, 3)] if s else [(0, 2, 1), (0, 3, 2)]
            tri += [[k + i for i in x] for x in t]
    return Piece(np.array(pos), np.array(nrm), np.array(tri), np.array(colour, float), metal, rough, kind=kind, surface=surface, tag="extra")


def roof_height(pieces, x, z, reach=0.12):
    ys = [p.pos[(abs(p.pos[:, 0] - x) < reach) & (abs(p.pos[:, 2] - z) < reach), 1] for p in pieces if p.kind == "paint" or p.kind == "glass"]
    ys = np.concatenate(ys) if ys else np.zeros(0)
    return float(ys.max()) if len(ys) else max(p.pos[:, 1].max() for p in pieces if p.kind == "paint")


def add_extras(pieces, lamps, entry):
    """Light bars and taxi signs on the roof."""
    top = entry.get("roof")
    if top is None:
        return
    z, half = top["z"], top.get("half_width", 0.55)
    y = max(roof_height(pieces, x, z) for x in np.linspace(0, half * 0.6, 4)) + 0.02
    if top["what"] == "beacons":
        pieces.append(box([-half, y, z - 0.13], [half, y + 0.035, z + 0.13], [0.03, 0.03, 0.03]))
        for side, kind in ((1, "beacon_a"), (-1, "beacon_b")):
            a, b = sorted((side * 0.12, side * (half - 0.02)))
            pieces.append(box([a, y + 0.035, z - 0.11], [b, y + 0.12, z + 0.11], [0.01, 0.05, 0.6], rough=0.15, kind=kind))
            lamps.append({"kind": kind, "at": np.array([(a + b) / 2, y + 0.08, z]), "size": half})
        pieces.append(box([-0.12, y + 0.035, z - 0.1], [0.12, y + 0.1, z + 0.1], [0.75, 0.75, 0.75], rough=0.3))
    elif top["what"] == "taxi":
        pieces.append(box([-0.21, y, z - 0.07], [0.21, y + 0.03, z + 0.07], [0.02, 0.02, 0.02]))
        pieces.append(box([-0.19, y + 0.03, z - 0.05], [0.19, y + 0.14, z + 0.05], [0.8, 0.8, 0.78], rough=0.35))
        pieces.append(box([-0.05, y + 0.14, z - 0.035], [0.05, y + 0.19, z + 0.035], [0.02, 0.35, 0.08], rough=0.2, kind="taxi"))
        lamps.append({"kind": "taxi", "at": np.array([0, y + 0.165, z]), "size": 0.1})


def occlusion(pieces, rays=48, reach=1.6):
    """Share of the sky a vertex sees, with the road below: the shade under the car, in the arches and the cabin."""
    import trimesh
    from trimesh.ray.ray_pyembree import RayMeshIntersector
    solid = [p for p in pieces if p.surface != "glass"]
    v, f, n = [], [], 0
    for p in solid:
        v.append(p.pos)
        f.append(p.tri + n)
        n += len(p.pos)
    v.append(np.array([[-9, 0, -9], [9, 0, -9], [9, 0, 9], [-9, 0, 9]], float))
    f.append(np.array([[0, 1, 2], [0, 2, 3]]) + n)
    caster = RayMeshIntersector(trimesh.Trimesh(np.concatenate(v), np.concatenate(f), process=False), scale_to_box=False)
    rng = np.random.default_rng(1)
    k = np.arange(rays) + 0.5
    phi, z = np.pi * (1 + 5 ** 0.5) * k, np.sqrt(1 - k / rays)  # towards the normal, by the cosine
    r = np.sqrt(1 - z * z)
    fan = np.stack([r * np.cos(phi), r * np.sin(phi), z], axis=1)
    for p in pieces:
        side = np.cross(p.nrm, np.where(np.abs(p.nrm[:, :1]) > 0.7, [[0, 1, 0]], [[1, 0, 0]]))
        side /= np.maximum(np.linalg.norm(side, axis=1, keepdims=True), 1e-9)
        up = np.cross(p.nrm, side)
        d = (fan[None, :, 0, None] * side[:, None] + fan[None, :, 1, None] * up[:, None] + fan[None, :, 2, None] * p.nrm[:, None])
        # A little inside the surface: a corner behind a rib must not darken a whole panel
        inside, count = np.zeros_like(p.pos), np.zeros(len(p.pos))
        for k in range(3):
            np.add.at(inside, p.tri[:, k], p.pos[p.tri].mean(axis=1))
            np.add.at(count, p.tri[:, k], 1)
        inward = inside / np.maximum(count, 1)[:, None] - p.pos
        far_off = np.linalg.norm(inward, axis=1, keepdims=True)
        inward *= np.minimum(1.0, 0.15 / np.maximum(far_off, 1e-6)) * 0.6
        o = np.repeat(p.pos + inward + p.nrm * 0.004, rays, axis=0)
        d = d.reshape(-1, 3)
        # Everything beyond `reach` is open sky: a hit counts by how near it is
        at, ray, _ = caster.intersects_location(o, d, multiple_hits=False)
        shade = np.zeros(len(o))
        if len(ray):
            shade[ray] = np.clip(1.0 - np.linalg.norm(at - o[ray], axis=1) / reach, 0, 1) ** 0.6
        p.ao = np.clip(1.0 - shade.reshape(-1, rays).mean(axis=1), 0.0, 1.0)
        p.ao = np.where(far_off[:, 0] > 0.7, np.maximum(p.ao, 0.8), p.ao)  # corners of large panels say little about the panel


def simpler(pieces, share, least=60):
    """The pieces with about `share` of their triangles, joined where they look alike and move together; normals and shade of the
    nearest point of the original."""
    import fast_simplification
    from scipy.spatial import cKDTree
    groups = {}
    for p in pieces:
        groups.setdefault((p.part, p.kind, p.surface, tuple(np.round(p.colour, 3)), round(p.metal, 2), round(p.rough, 2),
                           round(getattr(p, "alpha", 1.0), 2), p.uv is not None), []).append(p)
    out = []
    for key, group in groups.items():
        pos = np.concatenate([p.pos for p in group])
        nrm = np.concatenate([p.nrm for p in group])
        ao = np.concatenate([p.ao for p in group])
        start = np.cumsum([0] + [len(p.pos) for p in group])
        tri = np.concatenate([p.tri + s for p, s in zip(group, start)])
        if len(tri) < least or key[-1]:
            out += group
            continue
        _, first, same = np.unique(np.round(pos * 5000).astype(np.int64), axis=0, return_index=True, return_inverse=True)
        welded = same.ravel()[tri]
        welded = welded[(welded[:, 0] != welded[:, 1]) & (welded[:, 1] != welded[:, 2]) & (welded[:, 0] != welded[:, 2])]
        v, f = fast_simplification.simplify(pos[first].astype(np.float32), welded.astype(np.int32), target_count=max(int(len(tri) * share), least // 2))
        if len(f) == 0:
            continue
        # Flat triangles, each corner with the normal of the original that fits the triangle best
        corner = v[f].reshape(-1, 3).astype(float)
        flat = np.repeat(np.cross(v[f[:, 1]] - v[f[:, 0]], v[f[:, 2]] - v[f[:, 0]]), 3, axis=0)
        flat = flat / np.maximum(np.linalg.norm(flat, axis=1, keepdims=True), 1e-12)
        _, near = cKDTree(pos).query(corner, k=min(8, len(pos)))
        best = np.argmax(np.einsum("ijk,ik->ij", nrm[near], flat), axis=1)
        pick = near[np.arange(len(near)), best]
        q = Piece(corner, nrm[pick], np.arange(len(corner)).reshape(-1, 3), group[0].colour, group[0].metal, group[0].rough,
                  key[0], key[1], key[2], group[0].tag)
        q.ao = ao[pick]
        if hasattr(group[0], "alpha"):
            q.alpha = group[0].alpha
        out.append(q)
    return out


def surface(pieces, far=False):
    pos, nrm, col, uv, ids, tri, n = [], [], [], [], [], [], 0
    for p in pieces:
        k = len(p.pos)
        pos.append(p.pos)
        nrm.append(p.nrm)
        c = np.empty((k, 4))
        c[:, :3] = np.sqrt(np.clip(p.colour, 0, 1))
        c[:, 3] = getattr(p, "alpha", 1.0) if p.surface == "glass" and not far else p.ao
        col.append(c)
        uv.append(p.uv if p.uv is not None else np.tile([min(p.metal, 1.0), p.rough], (k, 1)))
        ids.append(np.tile([p.part, KIND[p.kind]], (k, 1)))
        tri.append(p.tri + n)
        n += k
    pos, nrm = np.concatenate(pos).astype(np.float32), np.concatenate(nrm).astype(np.float32)
    col = np.round(np.clip(np.concatenate(col), 0, 1) * 255).astype(np.uint8)
    uv = np.round(np.clip(np.concatenate(uv), 0, 1) * 65535).astype(np.uint16)
    ids = np.concatenate(ids).astype(np.uint8)
    tri = np.concatenate(tri)
    # The same vertex once
    key = np.concatenate([np.round(pos * 10000).astype(np.int32), np.round(nrm * 60).astype(np.int32), col.astype(np.int32), uv.astype(np.int32), ids.astype(np.int32)], axis=1)
    _, first, inverse = np.unique(key, axis=0, return_index=True, return_inverse=True)
    tri = inverse.ravel()[tri]
    tri = tri[(tri[:, 0] != tri[:, 1]) & (tri[:, 1] != tri[:, 2]) & (tri[:, 0] != tri[:, 2])]
    return pos[first], nrm[first], col[first], uv[first], ids[first], tri


def halos(lamps):
    """A square per lamp, drawn by vehicle_halo.gdshader: centre + corner * 2 cm, the way it shines as the normal."""
    pos, nrm, col, uv, ids, tri = [], [], [], [], [], []
    for l in lamps:
        if l["kind"] == "plate_lamp":
            continue
        k = len(pos)
        for a, b in ((0, 0), (1, 0), (1, 1), (0, 1)):
            pos.append(l["at"] + np.array([a * 2 - 1, b * 2 - 1, 0]) * 0.02)
            nrm.append([0, 0, 1 if l["at"][2] > 0 else -1])
            uv.append([a, b])
            ids.append([l.get("part", BODY), KIND[l["kind"]]])
        tri += [[k, k + 1, k + 2], [k, k + 2, k + 3]]
    return (np.array(pos, np.float32), np.array(nrm, np.float32), np.full((len(pos), 4), 255, np.uint8),
            (np.array(uv) * 65535).astype(np.uint16), np.array(ids, np.uint8), np.array(tri))


class Writer:
    def __init__(self):
        self.bin, self.views, self.accessors = bytearray(), [], []

    def add(self, a, ctype, kind, target, normalized=False, bounds=False, stride=0):
        while len(self.bin) % 4:
            self.bin.append(0)
        view = {"buffer": 0, "byteOffset": len(self.bin), "byteLength": a.nbytes, "target": target}
        if stride:
            view["byteStride"] = stride
        self.views.append(view)
        self.bin += a.tobytes()
        acc = {"bufferView": len(self.views) - 1, "componentType": ctype, "type": kind, "count": len(a)}
        if normalized:
            acc["normalized"] = True
        if bounds:
            acc["min"], acc["max"] = [float(x) for x in a.min(axis=0)], [float(x) for x in a.max(axis=0)]
        self.accessors.append(acc)
        return len(self.accessors) - 1

    def primitive(self, s, material):
        pos, nrm, col, uv, ids, tri = s
        pad = np.zeros((len(ids), 4), np.uint8)
        pad[:, :2] = ids
        flat = tri.astype(np.uint16 if len(pos) < 65535 else np.uint32).ravel()
        idx = self.add(flat, 5123 if flat.dtype == np.uint16 else 5125, "SCALAR", 34963)
        n8 = np.zeros((len(nrm), 4), np.int8)
        n8[:, :3] = np.round(nrm / np.maximum(np.linalg.norm(nrm, axis=1, keepdims=True), 1e-9) * 127)
        return {"attributes": {"POSITION": self.add(pos, 5126, "VEC3", 34962, bounds=True), "NORMAL": self.add(n8, 5120, "VEC3", 34962, True, stride=4),
                "COLOR_0": self.add(col, 5121, "VEC4", 34962, True), "TEXCOORD_0": self.add(uv, 5123, "VEC2", 34962, True),
                "TEXCOORD_1": self.add(pad, 5121, "VEC2", 34962, True, stride=4)}, "indices": idx, "material": material}


def write_glb(path, name, near, far, halo, credit):
    w = Writer()
    surfaces = ["body", "tyres", "glass"]
    materials = [{"name": n, "doubleSided": True, "pbrMetallicRoughness": {"metallicFactor": 0}} for n in surfaces + ["far", "halo"]]
    prims = [w.primitive(near[s], i) for i, s in enumerate(surfaces) if s in near]
    meshes = [{"name": "near", "primitives": prims}, {"name": "far", "primitives": [w.primitive(far, 3)]}]
    for mesh in meshes if halo else []:
        mesh["primitives"].append(w.primitive(halo, 4))
    doc = {"asset": {"version": "2.0", "generator": "Iris tools/vehicles/build_vehicles.py", "copyright": credit},
           "extensionsUsed": ["KHR_mesh_quantization"],  # Godot reads the normals in bytes, but refuses the file if this is "required"
           "scene": 0, "scenes": [{"nodes": [0]}],
           "nodes": [{"name": name, "children": [1, 2]}, {"name": "near", "mesh": 0}, {"name": "far", "mesh": 1}],
           "meshes": meshes, "materials": materials, "accessors": w.accessors, "bufferViews": w.views, "buffers": [{"byteLength": len(w.bin)}]}
    text = json.dumps(doc, separators=(",", ":")).encode()
    text += b" " * (-len(text) % 4)
    w.bin += b"\0" * (-len(w.bin) % 4)
    with open(path, "wb") as f:
        f.write(struct.pack("<III", 0x46546C67, 2, 28 + len(text) + len(w.bin)))
        f.write(struct.pack("<II", len(text), 0x4E4F534A) + text + struct.pack("<II", len(w.bin), 0x004E4942) + bytes(w.bin))


def vec(v):
    return "[" + ", ".join("%.4g" % (round(float(x), 4) + 0.0) for x in v) + "]"


def opening(name, door):
    """Sign that turns the door outwards, and how far it opens (rad)."""
    pts = np.concatenate(door["points"])
    r = pts.mean(axis=0) - door["pivot"]
    move = np.cross(door["axis"], r)
    out = {"bonnet": [0, 1, 0], "roof": [0, 1, 0]}.get(name)
    if out is None:
        lateral = abs(door["axis"][0]) > 0.7
        out = [0, 0.4, -1] if name.startswith("boot") and lateral else ([0, 0, -1] if name.startswith("boot") else [np.sign(door["pivot"][0]), 0, 0])
    sign = 1.0 if np.dot(move, out) >= 0 else -1.0
    angle = {"bonnet": 0.95, "boot": 1.25, "boot_2": 1.25, "roof": 0.4}.get(name, 1.1)
    if name.startswith("boot") and abs(door["axis"][1]) > 0.7:
        angle = 1.7
    return sign * angle


def group_lamps(lamps):
    """One lamp per kind, side and end."""
    seen = {}
    for l in lamps:
        key = (l["kind"], 0 if abs(l["at"][0]) < 0.15 else (1 if l["at"][0] > 0 else -1), l["at"][2] > 0)
        seen.setdefault(key, []).append(l)
    return [{"kind": key[0], "at": np.mean([g["at"] for g in group], axis=0), "size": max(g["size"] for g in group),
             "part": group[0].get("part", BODY)} for key, group in seen.items()]


def build(entry, sources):
    name = entry["name"]
    path = os.path.join(sources, entry["file"])
    reader = read_openx if entry["from"] == "openx" else read_3dcity
    pieces, wheels, doors, lamps, steering = reader(path, entry)
    met = list(doors)  # the parts are numbered in the order the doors were met
    drop = entry.get("without", [])
    pieces = [p for p in pieces if not any(p.tag.startswith(d) for d in drop)]
    add_extras(pieces, lamps, entry)
    lo = np.min([p.pos.min(axis=0) for p in pieces], axis=0)
    hi = np.max([p.pos.max(axis=0) for p in pieces], axis=0)
    # The middle of the body on the ground
    painted = np.concatenate([p.pos for p in pieces if p.kind == "paint"])
    shift = np.array([0, -min(w["pivot"][1] - w["radius"] for w in wheels.values()), -(lo[2] + hi[2]) / 2])
    for p in pieces:
        p.pos = p.pos + shift
        compact(p)
    for o in list(wheels.values()) + list(doors.values()) + ([steering] if steering else []):
        o["pivot"] = o["pivot"] + shift
        if "points" in o:
            o["points"] = [q + shift for q in o["points"]]
    for l in lamps:
        l["at"] = l["at"] + shift
    occlusion(pieces)
    # Tyres modelled down to the sipes
    treads = [p for p in pieces if p.surface == "tyres" and p.part >= WHEEL]
    count = sum(len(p.tri) for p in treads)
    if count > 9000:
        pieces = [p for p in pieces if not any(p is t for t in treads)] + simpler(treads, 9000 / count)
    near = {s: surface([p for p in pieces if p.surface == s]) for s in ("body", "tyres", "glass") if any(p.surface == s for p in pieces)}
    small = [p for p in pieces if p.kind != "interior" and p.part not in (STEERING_WHEEL,) and not (HUB <= p.part < HUB + 8) and p.kind != "lens"]
    far = surface(simpler(small, entry.get("far", 7000) / sum(len(p.tri) for p in small)), far=True)
    groups = group_lamps(lamps)
    halo = halos(groups) if groups else None
    folder = os.path.join(OUT, name)
    os.makedirs(folder, exist_ok=True)
    write_glb(os.path.join(folder, name + ".glb"), name, near, far, halo, entry["credit"])
    size = hi - lo
    width = float(np.ptp(painted[abs(painted[:, 1] + shift[1] - 0.6) < 0.35][:, 0])) if len(painted) else size[0]
    out = ["# Written by tools/vehicles/build_vehicles.py", "irisModel: 1", "description: \"%s\"" % entry["title"],
           "author: \"%s\"" % entry["credit"], "license: \"%s\"" % entry["license"], "file: %s.glb" % name, "vehicle:",
           "  length: %.3f" % size[2], "  width: %.3f" % size[0], "  body_width: %.3f" % width, "  height: %.3f" % (hi[1] + shift[1]),
           "  mass: %d" % entry.get("mass", 1400)]
    for key in ("paint", "livery", "joint"):
        if key in entry:
            out.append("  %s: %s" % (key, json.dumps(entry[key])))
    if steering is not None:
        out.append("  steering_wheel: { pivot: %s, axis: %s }" % (vec(steering["pivot"]), vec(steering["axis"])))
    out.append("  wheels:   # front to rear, left then right")
    steered = entry.get("steered_axles", 1)
    for i in sorted(wheels):
        w = wheels[i]
        out.append("    - { index: %d, pivot: %s, radius: %.4f, steers: %s }" % (i, vec(w["pivot"]), w["pivot"][1], "true" if w["axle"] < steered else "false"))
    if doors:
        out.append("  doors:   # open: the angle about the axis, radians")
        for i, d in enumerate(met):
            label = DOOR_NAMES[d]
            if entry.get("sliding") and label.startswith("rear_"):  # no axis: it slides back so far (m)
                long = np.ptp(np.concatenate(doors[d]["points"])[:, 2])
                out.append("    - { index: %d, name: %s, pivot: %s, axis: [0, 0, 0], open: %.3f }" % (i, label, vec(doors[d]["pivot"]), long * 0.92))
                continue
            out.append("    - { index: %d, name: %s, pivot: %s, axis: %s, open: %.3f }" % (i, label, vec(doors[d]["pivot"]), vec(doors[d]["axis"]), opening(label, doors[d])))
    out.append("  lamps:")
    for l in groups:
        out.append("    - { kind: %s, at: %s, size: %.3f }" % (l["kind"], vec(l["at"]), l["size"]))
    with open(os.path.join(folder, "model.yaml"), "w") as f:
        f.write("\n".join(out) + "\n")
    count = {k: len(v[5]) for k, v in near.items()}
    print("%-24s %s far %d tris, %.2f x %.2f x %.2f m, %d wheels, %d doors, %.1f MB" % (name, count, len(far[5]), size[2], size[0], size[1],
          len(wheels), len(doors), os.path.getsize(os.path.join(folder, name + ".glb")) / 1e6))


def main():
    entries = json.load(open(os.path.join(HERE, "vehicles.json")))["vehicles"]
    names = sys.argv[2:]
    for e in entries:
        if not names or e["name"] in names:
            build(e, sys.argv[1])


if __name__ == "__main__":
    main()
