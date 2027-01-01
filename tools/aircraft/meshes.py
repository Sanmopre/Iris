"""Shapes and the glTF writer of Iris' own aircraft (make_airliner.py).

Everything is drawn in the axes of the aircraft, metres: x to the right, y ahead, z up. The writer turns them into glTF's (y up,
nose to -z). A Part is what moves as one piece: its triangles are given where they lie at rest, and it turns about its own origin."""
import io
import json
import struct

from pathlib import Path

import numpy as np

SMOOTH = np.cos(np.radians(38))  # faces that meet flatter than this are shaded as one


def unit(v):
    v = np.asarray(v, float)
    return v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-12)


def spin(axis, angle):
    """rotation matrix about a unit axis, radians"""
    x, y, z = unit(axis)
    c, s = np.cos(angle), np.sin(angle)
    k = np.array([[0, -z, y], [z, 0, -x], [-y, x, 0]])
    return np.eye(3) + s * k + (1 - c) * (k @ k)


class Part:
    REPEATS = 2.0  # of a picture that repeats, each metre

    def __init__(self, name, origin=(0, 0, 0), axis_x=(1, 0, 0), parent=None):
        """axis_x: the local x axis (a hinge); z stays as upright as it can"""
        self.name, self.parent, self.origin = name, parent, np.array(origin, float)
        x = unit(axis_x)
        up = np.array([0, 0, 1.0]) if abs(x[2]) < 0.8 else np.array([0, 1.0, 0])
        y = unit(np.cross(up, x))
        self.basis = np.stack([x, y, np.cross(x, y)], 1)
        self.tris = []  # (material, positions n x 3 x 3, normals or nan n x 3 x 3, uv n x 3 x 2)
        self.clips = {}  # animation -> [(time, rotation matrix, translation[, scale along its own axes])] of the whole aircraft's axes, against rest
        self.move = None  # while set, everything added goes through it: (matrix, offset)

    def add(self, mat, pos, nor=None, uv=None):
        pos = np.asarray(pos, float).reshape(-1, 3, 3)
        nor = np.full(pos.shape, np.nan) if nor is None else np.asarray(nor, float).reshape(-1, 3, 3)
        if uv is None:  # a picture that repeats, laid on from the side the face looks to
            k = np.argmax(np.abs(np.cross(pos[:, 1] - pos[:, 0], pos[:, 2] - pos[:, 0])), 1)
            uv = np.take_along_axis(pos, np.array([[1, 2], [0, 2], [0, 1]])[k][:, None, :].repeat(3, 1), 2) * self.REPEATS
        uv = np.asarray(uv, float).reshape(-1, 3, 2)
        keep = np.linalg.norm(np.cross(pos[:, 1] - pos[:, 0], pos[:, 2] - pos[:, 0]), axis=1) > 1e-9
        if self.move is not None:
            m, t = self.move
            pos, nor = pos @ m.T + t, nor @ m.T
        self.tris.append((mat, pos[keep], nor[keep], uv[keep]))

    # ------------------------------------------------------------ shapes

    def grid(self, mat, P, uv=None, N=None, flip=False):
        """a surface through a grid of points i x j x 3; seen from where i x j points at (flip: from the other side)"""
        P = np.asarray(P, float)

        def quads(A):
            a, b, c, d = A[:-1, :-1], A[1:, :-1], A[1:, 1:], A[:-1, 1:]
            q = [a, b, c, a, c, d] if not flip else [a, c, b, a, d, c]
            return np.stack(q, 2).reshape(-1, 3, A.shape[-1])

        self.add(mat, quads(P), None if N is None else quads(np.asarray(N, float)), None if uv is None else quads(np.asarray(uv, float)))

    def loft(self, mat, rings, caps=(True, True), closed=True, uv=None, flip=False):
        """skin over cross-sections of the same number of points, each counterclockwise seen from the first towards ... the last"""
        R = np.asarray(rings, float)
        G = np.concatenate([R, R[:, :1]], 1) if closed else R
        # outward: away from the middle line
        a = np.cross(G[1:, :-1] - G[:-1, :-1], G[:-1, 1:] - G[:-1, :-1])
        mid = R.mean(1)
        side = np.sum(a * (G[:-1, :-1] - mid[:-1, None]))
        f = (side < 0) != flip
        self.grid(mat, G, uv=uv, flip=f)
        for k, on in ((0, caps[0]), (-1, caps[1])):
            if on:
                self.cap(mat, R[k], R[k].mean(0) - R[-1 if k == 0 else 0].mean(0))

    def cap(self, mat, ring, towards):
        ring = np.asarray(ring, float)
        c = ring.mean(0)
        n = len(ring)
        T = np.array([[c, ring[i], ring[(i + 1) % n]] for i in range(n)])
        s = np.cross(T[:, 1] - T[:, 0], T[:, 2] - T[:, 0]).sum(0)
        if s @ np.asarray(towards, float) < 0:
            T = T[:, [0, 2, 1]]
        self.add(mat, T)

    def tube(self, mat, pts, r, n=12, caps=True):
        """a pipe along points; r: one radius or one for each"""
        pts = np.asarray(pts, float)
        r = np.broadcast_to(np.asarray(r, float), len(pts))
        d = unit(np.gradient(pts, axis=0))
        u = np.array([0, 0, 1.0]) if abs(d[0][2]) < 0.9 else np.array([0, 1.0, 0])
        rings = []
        for p, t, q in zip(pts, d, r):
            u = unit(u - t * (u @ t))
            w = np.cross(t, u)
            a = np.arange(n) * 2 * np.pi / n
            rings.append(p + q * (np.cos(a)[:, None] * u + np.sin(a)[:, None] * w))
        self.loft(mat, rings, (caps, caps))

    def rod(self, mat, a, b, r, n=14, bevel=0.0):
        """a straight round bar with bevelled ends"""
        a, b = np.asarray(a, float), np.asarray(b, float)
        if not bevel:
            return self.tube(mat, [a, b], r, n)
        t = unit(b - a) * bevel
        self.lathe(mat, a, b - a, [(0, r - bevel), (bevel, r), (np.linalg.norm(b - a) - bevel, r), (np.linalg.norm(b - a), r - bevel)], n)

    def lathe(self, mat, at, axis, profile, n=24, caps=True, inside=False):
        """turned about an axis; profile: (distance along it, radius)"""
        t = unit(axis)
        u = np.array([0, 0, 1.0]) if abs(t[2]) < 0.9 else np.array([0, 1.0, 0])
        u = unit(u - t * (u @ t))
        w = np.cross(t, u)
        a = np.arange(n + 1) * 2 * np.pi / n
        P = np.array([np.asarray(at, float) + t * d + r * (np.cos(a)[:, None] * u + np.sin(a)[:, None] * w) for d, r in profile])
        self.grid(mat, P, flip=not inside, uv=np.stack(np.meshgrid(np.arange(len(profile)) * 1.0, a / 6.2832, indexing='ij'), -1))
        if caps:
            for k, s in ((0, -1), (-1, 1)):
                if profile[k][1] > 1e-6:
                    self.cap(mat, P[k][:-1], t * s)

    def box(self, mat, lo, hi, bevel=0.0, m=None, at=(0, 0, 0)):
        """a block with bevelled edges; m, at: turned and moved"""
        lo, hi = np.minimum(lo, hi).astype(float), np.maximum(lo, hi).astype(float)
        b = min(bevel, *(hi - lo) * 0.45)
        rings = []
        for z, e in ((lo[2], b), (lo[2] + b, 0), (hi[2] - b, 0), (hi[2], b)) if b else ((lo[2], 0), (hi[2], 0)):
            x0, y0, x1, y1 = lo[0] + e, lo[1] + e, hi[0] - e, hi[1] - e
            c = b
            q = [(x0 + c, y0), (x1 - c, y0), (x1, y0 + c), (x1, y1 - c), (x1 - c, y1), (x0 + c, y1), (x0, y1 - c), (x0, y0 + c)] if b else \
                [(x0, y0), (x1, y0), (x1, y1), (x0, y1)]
            rings.append([(x, y, z) for x, y in q])
        R = np.array(rings)
        if m is not None:
            R = R @ np.asarray(m).T
        self.loft(mat, R + np.asarray(at, float))

    def plate(self, mat, outline, thick, bevel=0.0):
        """a flat plate: outline (3D points in one plane), thickness to both sides of it"""
        P = np.asarray(outline, float)
        c = P.mean(0)
        n = unit(sum(np.cross(P[i] - c, P[(i + 1) % len(P)] - c) for i in range(len(P))))
        if not bevel:
            return self.loft(mat, [P - n * thick / 2, P + n * thick / 2])
        q = P + unit(c - P) * bevel
        h = thick / 2
        self.loft(mat, [q - n * h, P - n * (h - bevel), P + n * (h - bevel), q + n * h])

    # ------------------------------------------------------------ out

    def finished(self):
        """material -> positions, normals, uv in the part's own axes (still z up), one row per corner"""
        if not self.tris:
            return {}
        pos = np.concatenate([t[1] for t in self.tris])
        nor = np.concatenate([t[2] for t in self.tris])
        uv = np.concatenate([t[3] for t in self.tris])
        mats = [t[0] for t in self.tris]
        cnt = [len(t[1]) for t in self.tris]
        group = np.repeat(np.arange(len(mats)), cnt)
        area = np.cross(pos[:, 1] - pos[:, 0], pos[:, 2] - pos[:, 0])
        fn = unit(area)
        key = np.round(pos.reshape(-1, 3) * 20000).astype(np.int64)
        _, idx = np.unique(np.column_stack([key, np.repeat(group, 3)]), axis=0, return_inverse=True)
        idx = idx.ravel()
        order = np.argsort(idx, kind='stable')
        starts = np.flatnonzero(np.r_[True, np.diff(idx[order]) > 0])
        out = nor.reshape(-1, 3).copy()
        need = np.isnan(out[:, 0])
        # angle at the corner times area: even shading on uneven triangles
        e = [unit(pos[:, (k + 1) % 3] - pos[:, k]) for k in range(3)]
        ang = np.stack([np.arccos(np.clip(-np.sum(e[k] * e[k - 1], 1), -1, 1)) for k in range(3)], 1).ravel()
        size = np.diff(np.r_[starts, len(order)])
        for k in np.unique(size):  # corners that share a place, all places with as many corners at once
            for at in np.array_split(starts[size == k], max(1, (size == k).sum() * k * k // 4000000)):
                c = order[at[:, None] + np.arange(k)]
                f = fn[c // 3]
                w = (np.einsum('aik,ajk->aij', f, f) > SMOOTH) * ang[c][:, None, :]
                out[c] = np.where(need[c][..., None], unit(np.einsum('aij,ajk->aik', w, f)), out[c])
        p = (pos.reshape(-1, 3) - self.origin) @ self.basis
        n = unit(out) @ self.basis
        res = {}
        for m in dict.fromkeys(mats):
            sel = np.repeat(np.isin(group, [i for i, x in enumerate(mats) if x == m]), 3)
            res[m] = (p[sel], n[sel], uv.reshape(-1, 2)[sel])
        return res


ZUP = np.array([[1, 0, 0], [0, 0, 1], [0, -1, 0.0]])  # aircraft -> glTF


def quaternion(m):
    m = np.asarray(m, float)
    w = np.sqrt(max(0, 1 + np.trace(m))) / 2
    if w > 0.05:
        q = np.array([m[2, 1] - m[1, 2], m[0, 2] - m[2, 0], m[1, 0] - m[0, 1]]) / (4 * w)
        return np.array([*q, w])
    i = int(np.argmax(np.diag(m)))
    j, k = (i + 1) % 3, (i + 2) % 3
    q = np.zeros(4)
    q[i] = np.sqrt(max(0, 1 + m[i, i] - m[j, j] - m[k, k])) / 2
    q[j], q[k] = (m[j, i] + m[i, j]) / (4 * q[i]), (m[k, i] + m[i, k]) / (4 * q[i])
    q[3] = (m[k, j] - m[j, k]) / (4 * q[i])
    return q


def tangents(p, n, uv, tri):
    a, b, c = p[tri[:, 0]], p[tri[:, 1]], p[tri[:, 2]]
    u = uv[tri]
    d1, d2 = u[:, 1] - u[:, 0], u[:, 2] - u[:, 0]
    det = d1[:, 0] * d2[:, 1] - d2[:, 0] * d1[:, 1]
    r = np.where(np.abs(det) > 1e-14, 1 / np.where(np.abs(det) > 1e-14, det, 1), 0)[:, None]
    t = ((b - a) * d2[:, 1:2] - (c - a) * d1[:, 1:2]) * r
    s = ((c - a) * d1[:, :1] - (b - a) * d2[:, :1]) * r
    T, S = np.zeros_like(p), np.zeros_like(p)
    for k in range(3):
        np.add.at(T, tri[:, k], t)
        np.add.at(S, tri[:, k], s)
    T = T - n * np.sum(T * n, 1, keepdims=True)
    bad = np.linalg.norm(T, axis=1) < 1e-9
    T[bad] = np.cross(n[bad], [0.31, 0.95, 0.05])
    T = unit(T)
    w = np.where(np.sum(np.cross(n, T) * S, 1) < 0, -1.0, 1.0)
    return np.column_stack([T, w])


def write_glb(path, parts, materials, pictures, generator):
    """pictures: name -> (bytes, mime). materials: name -> glTF material whose textures name their picture"""
    blob, views, accs = bytearray(), [], []

    def view(data, target=None):
        while len(blob) % 4:
            blob.append(0)
        views.append({'buffer': 0, 'byteOffset': len(blob), 'byteLength': len(data)} | ({'target': target} if target else {}))
        blob.extend(data)
        return len(views) - 1

    def acc(a, kind, target=None, bounds=False, index=False):
        a = np.asarray(a, np.uint32 if index else np.float32)
        d = {'bufferView': view(a.tobytes(), target), 'componentType': 5125 if index else 5126, 'count': len(a), 'type': kind}
        if bounds:
            b = a.reshape(len(a), -1)
            d |= {'min': b.min(0).tolist(), 'max': b.max(0).tolist()}
        accs.append(d)
        return len(accs) - 1

    used, images = [], []
    names = list(pictures)
    mats = []

    def link(o):
        if isinstance(o, dict):
            return {k: names.index(v) if k == 'index' and isinstance(v, str) else link(v) for k, v in o.items()}
        return o

    nodes, meshes, count = [], [], 0
    where = {p.name: i for i, p in enumerate(parts)}
    for p in parts:
        base, off = ZUP @ p.basis @ ZUP.T, ZUP @ p.origin
        if p.parent is not None:
            q = p.parent
            pb = ZUP @ q.basis @ ZUP.T
            base, off = pb.T @ base, pb.T @ (off - ZUP @ q.origin)
        node = {'name': p.name, 'translation': off.tolist(), 'rotation': quaternion(base).tolist()}
        prims = []
        for m, (v, n, uv) in p.finished().items():
            if m not in used:
                used.append(m)
                mats.append({'name': m} | link(materials[m]))
            v, n = v @ ZUP.T, n @ ZUP.T
            rows = np.column_stack([np.round(v, 5), np.round(n, 3), np.round(uv, 6)])
            _, first, inv = np.unique(rows, axis=0, return_index=True, return_inverse=True)
            tri = inv.reshape(-1, 3)
            v, n, uv = v[first], unit(n[first]), uv[first]
            count += len(tri)
            at = {'POSITION': acc(v, 'VEC3', 34962, True), 'NORMAL': acc(n, 'VEC3', 34962), 'TEXCOORD_0': acc(uv, 'VEC2', 34962)}
            if 'normalTexture' in materials[m]:
                at['TANGENT'] = acc(tangents(v, n, uv, tri), 'VEC4', 34962)
            prims.append({'attributes': at, 'indices': acc(tri.ravel(), 'SCALAR', 34963, True, True), 'material': used.index(m)})
        if prims:
            meshes.append({'name': p.name, 'primitives': prims})
            node['mesh'] = len(meshes) - 1
        nodes.append(node)
    for p in parts:
        if p.parent is not None:
            nodes[where[p.parent.name]].setdefault('children', []).append(where[p.name])
    clips = {}
    for p in parts:
        for clip, keys in p.clips.items():
            a = clips.setdefault(clip, {'name': clip, 'channels': [], 'samplers': []})
            t = acc(np.array([[k[0]] for k in keys]), 'SCALAR', bounds=True)
            par = p.parent
            pb, po = (np.eye(3), np.zeros(3)) if par is None else (par.basis, par.origin)
            pos, rot, last = [], [], None
            for _, m, d, *_ in keys:  # keys of a child are against the pose of its parent
                pos.append(ZUP @ (pb.T @ (m @ (p.origin) + d - po)))
                q = quaternion(ZUP @ pb.T @ m @ p.basis @ ZUP.T)
                q = -q if last is not None and q @ last < 0 else q
                last = q
                rot.append(q)
            tracks = [('translation', pos, 'VEC3'), ('rotation', rot, 'VEC4')]
            if len(keys[0]) > 3:
                tracks.append(('scale', [(k[3][0], k[3][2], k[3][1]) for k in keys], 'VEC3'))
            for path_, v, kind in tracks:
                a['samplers'].append({'input': t, 'output': acc(np.array(v), kind), 'interpolation': 'LINEAR'})
                a['channels'].append({'sampler': len(a['samplers']) - 1, 'target': {'node': where[p.name], 'path': path_}})
    for name in names:
        data, mime = pictures[name]  # beside the model, so that Godot can compress each in its own way
        file = f"{Path(path).stem}_{name}.{'jpg' if mime == 'image/jpeg' else 'png'}"
        (Path(path).parent / file).write_bytes(data)
        images.append({'name': name, 'uri': file})
    doc = {'asset': {'version': '2.0', 'generator': generator}, 'scene': 0,
           'scenes': [{'nodes': [i for i, p in enumerate(parts) if p.parent is None]}], 'nodes': nodes, 'meshes': meshes, 'materials': mats,
           'accessors': accs, 'bufferViews': views, 'buffers': [{'byteLength': len(blob)}]}
    if clips:
        doc['animations'] = list(clips.values())
    if images:
        doc |= {'images': images, 'textures': [{'source': i, 'sampler': 0} for i in range(len(images))],
                'samplers': [{'magFilter': 9729, 'minFilter': 9987, 'wrapS': 10497, 'wrapT': 10497}]}
    if any('extensions' in m for m in mats):
        doc['extensionsUsed'] = sorted({e for m in mats for e in m.get('extensions', {})})
    j = json.dumps(doc, separators=(',', ':')).encode()
    j += b' ' * (-len(j) % 4)
    blob.extend(b'\0' * (-len(blob) % 4))
    with open(path, 'wb') as f:
        f.write(struct.pack('<III', 0x46546C67, 2, 28 + len(j) + len(blob)) + struct.pack('<II', len(j), 0x4E4F534A) + j)
        f.write(struct.pack('<II', len(blob), 0x004E4942) + blob)
    return count


def picture(img, kind='JPEG', quality=93):
    b = io.BytesIO()
    if kind == 'JPEG':
        img.convert('RGB').save(b, 'JPEG', quality=quality, subsampling=0)
        return b.getvalue(), 'image/jpeg'
    img.save(b, 'PNG', optimize=True)
    return b.getvalue(), 'image/png'
