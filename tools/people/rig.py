"""Skeletons, clips and glTF files of Iris' people, as numpy arrays. Axes are glTF's: +Y up, the person looks along +Z;
metres; quaternions are x, y, z, w. bpy only reads the FBX files."""
import json
import struct

import bpy
import numpy as np
from mathutils import Matrix

FPS = 30
ROOT = "Root"
HIPS = "Bip01"
# Blender (Z up, looking along -Y) -> glTF
AXES = Matrix(((1, 0, 0, 0), (0, 0, 1, 0), (0, -1, 0, 0), (0, 0, 0, 1)))


# ------------------------------------------------------------------------------------------- quaternions

def qmul(a, b):
    ax, ay, az, aw = np.moveaxis(np.asarray(a, float), -1, 0)
    bx, by, bz, bw = np.moveaxis(np.asarray(b, float), -1, 0)
    return np.stack([aw * bx + ax * bw + ay * bz - az * by, aw * by - ax * bz + ay * bw + az * bx,
                     aw * bz + ax * by - ay * bx + az * bw, aw * bw - ax * bx - ay * by - az * bz], -1)


def qinv(q):
    return np.asarray(q, float) * np.array([-1.0, -1.0, -1.0, 1.0])


def qrot(q, v):
    q = np.asarray(q, float)
    v = np.asarray(v, float)
    t = 2.0 * np.cross(q[..., :3], v)
    return v + q[..., 3:4] * t + np.cross(q[..., :3], t)


def qnorm(q):
    return q / np.linalg.norm(q, axis=-1, keepdims=True)


def axis_angle(axis, degrees):
    axis = np.asarray(axis, float)
    axis = axis / np.linalg.norm(axis)
    half = np.radians(np.asarray(degrees, float)) * 0.5
    return np.concatenate([axis * np.sin(half)[..., None], np.cos(half)[..., None]], -1)


def arc(a, b):
    """The shortest turn from direction a to direction b."""
    a = np.asarray(a, float) / np.linalg.norm(a)
    b = np.asarray(b, float) / np.linalg.norm(b)
    w = 1.0 + a @ b
    if w < 1e-6:
        side = np.cross(a, [1.0, 0, 0]) if abs(a[0]) < 0.9 else np.cross(a, [0, 1.0, 0])
        return np.append(side / np.linalg.norm(side), 0.0)
    return qnorm(np.append(np.cross(a, b), w))


def slerp(a, b, t):
    a, b = np.asarray(a, float), np.asarray(b, float)
    d = np.sum(a * b, -1, keepdims=True)
    b = np.where(d < 0, -b, b)
    d = np.clip(np.abs(d), 0, 1)
    angle = np.arccos(d)
    s = np.sin(angle)
    near = s < 1e-5
    s = np.where(near, 1.0, s)
    out = np.where(near, a + (b - a) * t, (np.sin((1 - t) * angle) * a + np.sin(t * angle) * b) / s)
    return qnorm(out)


def parts(matrix):
    """Position (m) and rotation of a Blender world matrix, in glTF axes."""
    position, rotation, _scale = (AXES @ matrix).decompose()
    return np.array(position), np.array([rotation.x, rotation.y, rotation.z, rotation.w])


# ------------------------------------------------------------------------------------------- skeletons

class Rig:
    """names, parents (index, -1), local rest position and rotation of each bone."""

    def __init__(self, names, parents, positions, rotations):
        self.names = list(names)
        self.parents = list(parents)
        self.positions = np.asarray(positions, float)
        self.rotations = np.asarray(rotations, float)
        self.index = {n: i for i, n in enumerate(self.names)}

    @classmethod
    def from_world(cls, names, parents, wp, wq):
        lp, lq = to_local(parents, np.asarray(wp)[None], np.asarray(wq)[None])
        return cls(names, parents, lp[0], lq[0])

    def world(self, rotations=None, positions=None):
        """World positions and rotations [frame, bone] of local poses [frame, bone]."""
        lq = self.rotations[None] if rotations is None else rotations
        lp = np.broadcast_to(self.positions[None], (len(lq),) + self.positions.shape) if positions is None else positions
        wp, wq = np.zeros_like(lp), np.zeros_like(lq)
        for i, p in enumerate(self.parents):
            if p < 0:
                wp[:, i], wq[:, i] = lp[:, i], lq[:, i]
            else:
                wq[:, i] = qmul(wq[:, p], lq[:, i])
                wp[:, i] = wp[:, p] + qrot(wq[:, p], lp[:, i])
        return wp, wq


def to_local(parents, wp, wq):
    lp, lq = wp.copy(), wq.copy()
    for i, p in enumerate(parents):
        if p >= 0:
            inverse = qinv(wq[:, p])
            lq[:, i] = qmul(inverse, wq[:, i])
            lp[:, i] = qrot(inverse, wp[:, i] - wp[:, p])
    return lp, lq


def import_fbx(path):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.fbx(filepath=path)
    bpy.context.view_layer.update()
    return next(o for o in bpy.data.objects if o.type == "ARMATURE")


def _bones(armature):
    """Bone order: Root, Bip01 (the armature object itself), then the bones, parents first, without the end markers."""
    bones = [b for b in armature.data.bones if not b.name.endswith("Nub")]
    prefix = armature.name.split()[0]  # Bip01; Bip02 for some
    names = [ROOT, HIPS] + [b.name for b in bones]
    index = {n: i for i, n in enumerate(names)}
    parents = [-1, 0] + [index[b.parent.name] if b.parent else 1 for b in bones]
    # 3ds Max hangs the legs on the spine, so they slide when it bends: they belong to the pelvis
    for side in "LR":
        parents[index["%s %s Thigh" % (prefix, side)]] = index[prefix + " Pelvis"]
    return names, parents, prefix


def read_rig(armature):
    names, parents, prefix = _bones(armature)
    world = [parts(Matrix.Identity(4)), parts(armature.matrix_world)]
    world[0] = (np.zeros(3), np.array([0.0, 0, 0, 1]))
    world += [parts(armature.matrix_world @ armature.data.bones[n].matrix_local) for n in names[2:]]
    return Rig.from_world([n.replace(prefix, HIPS, 1) for n in names], parents, [w[0] for w in world], [w[1] for w in world])


def read_clip(armature):
    """(rig, local rotations [frame, bone], hips position [frame], motion helper position [frame])"""
    rig = read_rig(armature)
    bones = _bones(armature)[0][2:]
    scene = bpy.context.scene
    action = armature.animation_data.action
    first, last = (int(round(x)) for x in action.frame_range)
    helper = bpy.data.objects.get("MotionExtractionHelper")
    wp, wq, moved = [], [], []
    for frame in range(first, last + 1):
        scene.frame_set(frame)
        graph = bpy.context.evaluated_depsgraph_get()
        body = armature.evaluated_get(graph)
        world = [(np.zeros(3), np.array([0.0, 0, 0, 1])), parts(body.matrix_world)]
        world += [parts(body.matrix_world @ body.pose.bones[n].matrix) for n in bones]
        wp.append([w[0] for w in world])
        wq.append([w[1] for w in world])
        moved.append(parts(helper.evaluated_get(graph).matrix_world)[0] if helper else np.zeros(3))
    lp, lq = to_local(rig.parents, np.array(wp), np.array(wq))
    return rig, lq, lp[:, 1], np.array(moved)


# ------------------------------------------------------------------------------------------- glTF

class Glb:
    def __init__(self):
        self.json = {"asset": {"version": "2.0", "generator": "Iris tools/people"}, "scene": 0, "scenes": [{"nodes": []}],
                     "nodes": [], "accessors": [], "bufferViews": [], "buffers": [{}]}
        self.data = bytearray()

    def view(self, raw, target=None):
        self.data += b"\0" * (-len(self.data) % 4)
        view = {"buffer": 0, "byteOffset": len(self.data), "byteLength": len(raw)}
        if target:
            view["target"] = target
        self.data += raw
        self.json["bufferViews"].append(view)
        return len(self.json["bufferViews"]) - 1

    def accessor(self, array, kind, target=None, normalized=False):
        array = np.ascontiguousarray(array)
        types = {"f": 5126, "u4": 5125, "u2": 5123, "u1": 5121, "i2": 5122}
        code = types["f" if array.dtype == np.float32 else array.dtype.str[1:]]
        entry = {"bufferView": self.view(array.tobytes(), target), "componentType": code, "count": len(array), "type": kind}
        if normalized:
            entry["normalized"] = True
        if array.dtype == np.float32 and kind in ("VEC3", "SCALAR"):
            flat = array.reshape(len(array), -1)
            entry["min"], entry["max"] = flat.min(0).tolist(), flat.max(0).tolist()
        self.json["accessors"].append(entry)
        return len(self.json["accessors"]) - 1

    def add(self, key, value):
        self.json.setdefault(key, []).append(value)
        return len(self.json[key]) - 1

    def skeleton(self, rig):
        """The bones as nodes 0..n-1 of the scene, and a skin."""
        for i, name in enumerate(rig.names):
            node = {"name": name, "translation": rig.positions[i].tolist(), "rotation": rig.rotations[i].tolist()}
            children = [k for k, p in enumerate(rig.parents) if p == i]
            if children:
                node["children"] = children
            self.json["nodes"].append(node)
        self.json["scenes"][0]["nodes"].append(0)
        wp, wq = rig.world()
        inverse = np.zeros((len(rig.names), 4, 4), np.float32)
        for i in range(len(rig.names)):
            r = np.stack([qrot(qinv(wq[0, i]), axis) for axis in np.eye(3)], 1)
            inverse[i, :3, :3] = r
            inverse[i, :3, 3] = -r @ wp[0, i]
            inverse[i, 3, 3] = 1
        matrices = self.accessor(inverse.transpose(0, 2, 1).reshape(-1, 16), "MAT4")
        return self.add("skins", {"joints": list(range(len(rig.names))), "skeleton": 0, "inverseBindMatrices": matrices})

    def write(self, path):
        self.data += b"\0" * (-len(self.data) % 4)
        self.json["buffers"][0]["byteLength"] = len(self.data)
        text = json.dumps(self.json, separators=(",", ":")).encode()
        text += b" " * (-len(text) % 4)
        with open(path, "wb") as f:
            f.write(struct.pack("<4sII", b"glTF", 2, 28 + len(text) + len(self.data)))
            f.write(struct.pack("<I4s", len(text), b"JSON") + text)
            f.write(struct.pack("<I4s", len(self.data), b"BIN\0") + self.data)


def read_glb_clips(path):
    """(rig, {clip: (local rotations, local positions)}) of a glTF file, sampled at FPS."""
    raw = open(path, "rb").read()
    size = struct.unpack("<I", raw[12:16])[0]
    doc = json.loads(raw[20:20 + size])
    data = raw[28 + size:]

    def read(i):
        a = doc["accessors"][i]
        v = doc["bufferViews"][a["bufferView"]]
        n = {"SCALAR": 1, "VEC3": 3, "VEC4": 4}[a["type"]]
        assert a["componentType"] == 5126 and "byteStride" not in v
        return np.frombuffer(data, "<f4", a["count"] * n, v.get("byteOffset", 0) + a.get("byteOffset", 0)).reshape(-1, n)

    nodes = doc["nodes"]
    parent = {c: i for i, n in enumerate(nodes) for c in n.get("children", [])}
    order = []

    def visit(i):
        order.append(i)
        for c in nodes[i].get("children", []):
            visit(c)

    for top in doc["scenes"][doc.get("scene", 0)]["nodes"]:
        visit(top)
    at = {n: k for k, n in enumerate(order)}
    rig = Rig([nodes[i].get("name", str(i)) for i in order], [at[parent[i]] if i in parent else -1 for i in order],
              [nodes[i].get("translation", [0, 0, 0]) for i in order], [nodes[i].get("rotation", [0, 0, 0, 1]) for i in order])
    clips = {}
    for animation in doc["animations"]:
        tracks = [(c["target"], animation["samplers"][c["sampler"]]) for c in animation["channels"]]
        end = max(read(s["input"])[-1, 0] for _, s in tracks)
        times = np.arange(int(round(end * FPS)) + 1) / FPS
        lq = np.repeat(rig.rotations[None], len(times), 0)
        lp = np.repeat(rig.positions[None], len(times), 0)
        for target, sampler in tracks:
            if target["path"] == "scale" or target["node"] not in at:
                continue
            keys, values = read(sampler["input"])[:, 0], read(sampler["output"])
            k = np.clip(np.searchsorted(keys, times, "right") - 1, 0, len(keys) - 1)
            n = np.minimum(k + 1, len(keys) - 1)
            t = np.clip((times - keys[k]) / np.maximum(keys[n] - keys[k], 1e-6), 0, 1)[:, None]
            bone = at[target["node"]]
            if target["path"] == "rotation":
                lq[:, bone] = slerp(values[k], values[n], t)
            else:
                lp[:, bone] = values[k] * (1 - t) + values[n] * t
        clips[animation["name"]] = (lq, lp)
    return rig, clips
