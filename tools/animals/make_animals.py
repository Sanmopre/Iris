"""Makes project/models/animals/*.glb: the animals of Iris (Wildlife, project/scripts/wildlife). Shapes, colours and weights are all made here;
nothing is taken from anywhere (CC0).

  python tools/animals/make_animals.py [species ...]        needs numpy, scikit-image and bpy (only to thin the meshes out)

An animal is a union of tapered round limbs that flow into each other (a distance field), turned into a mesh and thinned to three levels: the
glb holds the meshes lod0, lod1 and lod2. Metres, the animal looks along -Z, Y is up, its feet are at 0. The shader moves the parts
(animal.gdshader), told by
  UV    x: the part (PARTS), y: how far the vertex follows it, 0..1
  UV2   x: how far down a leg below its knee, out along a wing or up along a neck, 0..1;  y: length of the hair or wool
  COLOR what colour the coat's own colour is multiplied with, alpha: 0 where that colour is not used (hooves, beaks, eyes)
animals.json lists the pivots of the parts.
"""
from __future__ import annotations

import json
import math
import struct
import sys
from pathlib import Path

import numpy as np

OUT = Path(__file__).resolve().parents[2] / "project" / "models" / "animals"
PARTS = ("body", "front_left", "front_right", "back_left", "back_right", "head", "tail", "wing_left", "wing_right")
V = lambda *a: np.array(a, float)


class Shape:
    """limbs in (right, forward, up)"""

    def __init__(self, size):
        self.size, self.limbs, self.pivots = size, [], {}

    def limb(self, part, a, b, ra, rb, k=.03, color=(1, 1, 1), own=False, flat=(1, 1, 1), hair=0.0):
        """a tapered round limb from a to b; k: how softly it flows into the rest; own: its colour is its own, not the coat's;
        flat: stretches space round its middle, so (1, 1, 2) is half as high"""
        self.limbs.append(dict(part=part, a=V(*a), b=V(*b), ra=ra, rb=rb, k=k, color=V(*color), own=own, flat=V(*flat), hair=hair)); return self

    def pair(self, part, a, b, *q, **kw):
        """the same on both sides; part: with {} for left, right"""
        self.limb(part.format("left"), (-a[0], *a[1:]), (-b[0], *b[1:]), *q, **kw)
        return self.limb(part.format("right"), a, b, *q, **kw)

    def one(self, l, P):
        m = (l["a"] + l["b"]) / 2; P = (P - m) * l["flat"] + m; a, b = (l["a"] - m) * l["flat"] + m, (l["b"] - m) * l["flat"] + m
        d = b - a; t = np.clip(((P - a) @ d) / max(d @ d, 1e-12), 0, 1)
        return np.linalg.norm(P - a - t[..., None] * d, axis=-1) - (l["ra"] + (l["rb"] - l["ra"]) * t)

    def field(self, P):
        d = None
        for l in self.limbs:
            e = self.one(l, P) / max(l["flat"].max(), 1)
            if d is None: d = e; continue
            h = np.clip(.5 + .5 * (d - e) / l["k"], 0, 1); d = d * (1 - h) + e * h - l["k"] * h * (1 - h)
        return d

    def mesh(self, cells=150):
        from skimage.measure import marching_cubes
        P = np.array([p for l in self.limbs for p in (l["a"], l["b"])]); r = max(max(l["ra"], l["rb"]) for l in self.limbs); lo, hi = P.min(0) - r - .02, P.max(0) + r + .02
        s = (hi - lo).max() / cells; n = np.ceil((hi - lo) / s).astype(int) + 1; g = np.stack(np.meshgrid(*(lo[i] + np.arange(n[i]) * s for i in range(3)), indexing="ij"), -1)
        v, f, *_ = marching_cubes(self.field(g), 0.0, spacing=(s, s, s)); v = v + lo
        return v, f

    def normals(self, v):
        e = 2e-3 * self.size; return unit(np.stack([self.field(v + np.eye(3)[i] * e) - self.field(v - np.eye(3)[i] * e) for i in range(3)], -1))

    def paint(self, v):
        """part, weight, along, hair, colour of each vertex, from the limbs near it"""
        D = np.stack([self.one(l, v) / max(l["flat"].max(), 1) for l in self.limbs], 1); W = np.exp(-np.maximum(D, -.02 * self.size) / (.012 * self.size)); W /= W.sum(1, keepdims=True)
        color = W @ np.stack([l["color"] for l in self.limbs]); hair = W @ np.array([l["hair"] for l in self.limbs]); own = W @ np.array([float(l["own"]) for l in self.limbs])
        share = {}
        for i, l in enumerate(self.limbs): share[l["part"]] = share.get(l["part"], 0) + W[:, i]
        names = [n for n in PARTS if n in share]; S = np.stack([share[n] for n in names], 1); S[:, names.index("body")] *= .999; best = S.argmax(1)
        # (what hangs between body and limb follows the limb a little)
        no_body = S.copy(); no_body[:, names.index("body")] = 0; limb = no_body.argmax(1); w = no_body[np.arange(len(v)), limb]; part = np.where(w > .02, np.array([PARTS.index(n) for n in names])[limb], 0); along = np.zeros(len(v))
        for n, p in self.pivots.items():
            m = part == PARTS.index(n); q = v[m]
            if "front" in n or "back" in n: w[m] *= smooth((p["at"][2] - q[:, 2]) / (p["at"][2] * .35) + .35); along[m] = smooth((p["knee"][2] - q[:, 2]) / (.05 * self.size) + .5)
            if n == "head": t = np.clip(((q - p["at"]) @ unit(p["to"] - p["at"])) / np.linalg.norm(p["to"] - p["at"]), 0, 1); along[m] = t; w[m] = np.maximum(w[m] * t, smooth(t * 1.3 - .15) * (w[m] > .3))
            if n == "tail": along[m] = np.clip((p["at"][2] - q[:, 2]) / (.45 * self.size), 0, 1)
        return part, np.clip(w, 0, 1), along, hair, np.concatenate([np.clip(color, 0, 1), 1 - own[:, None]], 1)


def unit(a): return a / np.maximum(np.linalg.norm(a, axis=-1, keepdims=True), 1e-12)
def smooth(x): x = np.clip(x, 0, 1); return x * x * (3 - 2 * x)


def thin(v, f, target):
    if len(f) <= target: return v, f
    import bpy
    me = bpy.data.meshes.new("m"); me.from_pydata(v.tolist(), [], f.tolist()); ob = bpy.data.objects.new("m", me); bpy.context.scene.collection.objects.link(ob); m = ob.modifiers.new("d", "DECIMATE"); m.ratio = target / len(f); m.use_symmetry = True; m.symmetry_axis = "X"
    e = ob.evaluated_get(bpy.context.evaluated_depsgraph_get()).to_mesh(); e.calc_loop_triangles(); p = np.array([q.co[:] for q in e.vertices]); t = np.array([q.vertices[:] for q in e.loop_triangles]); bpy.data.objects.remove(ob); return p, t


# ------------------------------------------------------------------ on four legs
HORN, HOOF, NOSE, EYE = (.62, .56, .44), (.10, .09, .08), (.16, .12, .11), (.015, .012, .01)


def legs(s, x, fy, by, top, r, foot=.0, shade=(1, 1, 1), hair=0.0, hock=.09, thigh=1.9):
    """four legs; top: height of the shoulder joints, r: thickness of the shin, hock: how far the hind knee points back"""
    H = top; c = dict(color=shade, hair=hair, k=r * 1.2)
    s.pair("front_{}", (x, fy - .02 * H, H), (x, fy + .03 * H, H * .50), r * 2.6, r * 1.35, **{**c, "k": r * 2.2}); s.pair("front_{}", (x, fy + .03 * H, H * .50), (x, fy, H * .16), r * 1.25, r * .88, **c); s.pair("front_{}", (x, fy, H * .16), (x, fy + .05 * H, H * .07), r * 1.05, r * 1.0, **c)
    s.pair("back_{}", (x * .95, by + .10 * H, H * 1.04), (x * 1.06, by + .16 * H, H * .66), r * 2.0 * thigh, r * 1.9 * (thigh / 1.9) ** .5, **{**c, "k": r * 2.6}); s.pair("back_{}", (x * 1.06, by + .16 * H, H * .66), (x, by - hock * H, H * .42), r * 1.9 * (thigh / 1.9) ** .5, r * 1.15, **c)
    s.pair("back_{}", (x, by - hock * H, H * .42), (x, by - hock * H * .45, H * .15), r * 1.15, r * .9, **c); s.pair("back_{}", (x, by - hock * H * .45, H * .15), (x, by + .02 * H, H * .07), r * 1.05, r * 1.0, **c)
    for side, y in (("front_{}", fy + .06 * H), ("back_{}", by + .03 * H)): s.pair(side, (x, y - .012 * H, H * .045), (x, y + .035 * H, H * .028), r * 1.12, r * 1.0, k=r * .3, color=HOOF, own=True)
    for n, y, q in (("front_{}", fy, fy + .03 * H), ("back_{}", by + .1 * H, by - hock * H)):
        for side, sx in (("left", -1), ("right", 1)): s.pivots[n.format(side)] = {"at": V(sx * x, y, H * .98), "knee": V(sx * x, q, H * (.50 if "front" in n else .42))}


def sheep():
    s = Shape(1.0); wool = dict(hair=1.0)
    s.limb("body", (0, -.30, .60), (0, .24, .62), .205, .195, k=.05, flat=(1.04, 1, 1), **wool).limb("body", (0, -.36, .63), (0, -.10, .60), .175, .20, k=.08, **wool).limb("body", (0, .26, .60), (0, .33, .66), .165, .13, k=.08, **wool).limb("body", (0, -.12, .53), (0, .14, .52), .17, .17, k=.08, color=(.86, .83, .80), **wool)
    legs(s, .10, .25, -.36, .56, .026, shade=(1.02, 1, .98), hair=.12, thigh=2.2)
    s.limb("head", (0, .33, .69), (0, .47, .86), .125, .085, k=.07, **wool).limb("head", (0, .48, .895), (0, .58, .85), .078, .058, k=.03, color=(1.02, 1, .98), hair=.2).limb("head", (0, .58, .85), (0, .675, .775), .056, .036, k=.03, hair=.05).limb("head", (0, .675, .77), (0, .69, .755), .032, .026, k=.012, color=(.55, .42, .40), own=True)
    s.pair("head", (.06, .47, .90), (.175, .455, .865), .026, .016, k=.015, flat=(1, 1, 1.9), color=(1, .93, .9)); s.pair("head", (.052, .555, .885), (.054, .558, .885), .019, .019, k=.004, color=EYE, own=True)
    s.limb("tail", (0, -.50, .70), (0, -.545, .42), .045, .035, k=.04, **wool); s.pivots["head"] = {"at": V(0, .30, .66), "to": V(0, .50, .89)}; s.pivots["tail"] = {"at": V(0, -.50, .70)}; return s


def goat():
    s = Shape(1.0); fur = dict(hair=.35)
    s.limb("body", (0, -.30, .62), (0, .22, .62), .15, .15, k=.05, flat=(1.08, 1, 1), **fur).limb("body", (0, -.36, .66), (0, -.10, .60), .115, .16, k=.08, **fur).limb("body", (0, .24, .61), (0, .32, .68), .12, .09, k=.08, **fur).limb("body", (0, -.10, .54), (0, .10, .54), .135, .13, k=.08, color=(.75, .7, .66), **fur)
    legs(s, .085, .24, -.36, .57, .024, hair=.1, thigh=2.0)
    s.limb("head", (0, .32, .70), (0, .45, .90), .085, .060, k=.06, **fur).limb("head", (0, .46, .935), (0, .55, .90), .063, .050, k=.03, hair=.1).limb("head", (0, .55, .90), (0, .655, .82), .047, .031, k=.03).limb("head", (0, .655, .815), (0, .667, .80), .028, .024, k=.01, color=NOSE, own=True).limb("head", (0, .60, .80), (0, .60, .70), .018, .006, k=.02, hair=.6)
    s.pair("head", (.05, .45, .945), (.165, .44, .90), .022, .012, k=.012, flat=(1, 1, 1.9)); s.pair("head", (.043, .525, .93), (.045, .528, .93), .016, .016, k=.004, color=EYE, own=True)
    s.pair("head", (.028, .45, .985), (.045, .39, 1.08), .017, .013, k=.008, color=HORN, own=True); s.pair("head", (.045, .39, 1.08), (.075, .30, 1.12), .013, .005, k=.008, color=HORN, own=True)
    s.limb("tail", (0, -.47, .72), (0, -.53, .76), .024, .012, k=.03, **fur); s.pivots["head"] = {"at": V(0, .29, .66), "to": V(0, .48, .93)}; s.pivots["tail"] = {"at": V(0, -.47, .72)}; return s


def cow():
    s = Shape(2.2)
    s.limb("body", (0, -.62, 1.02), (0, .48, .98), .335, .325, k=.10, flat=(1.12, 1, 1)).limb("body", (0, -.78, 1.16), (0, -.35, 1.10), .235, .27, k=.18).limb("body", (0, .52, 1.02), (0, .74, 1.14), .27, .20, k=.16).limb("body", (0, -.35, .84), (0, .20, .82), .29, .28, k=.16, color=(.9, .88, .86))
    s.pair("body", (.17, -.70, 1.27), (.19, -.62, 1.25), .055, .055, k=.12); s.limb("body", (0, .30, 1.30), (0, .60, 1.28), .07, .08, k=.16); s.limb("body", (0, .72, .92), (0, .55, .74), .06, .09, k=.12)
    legs(s, .205, .52, -.80, 1.02, .053, thigh=2.35, hock=.075)
    s.limb("body", (0, -.52, .70), (0, -.42, .69), .115, .10, k=.08, color=(1.0, .72, .66), own=True)
    for y in (-.53, -.43): s.pair("body", (.05, y, .62), (.055, y, .55), .018, .014, k=.012, color=(.85, .55, .5), own=True)
    s.limb("head", (0, .70, 1.16), (0, 1.02, 1.30), .205, .135, k=.13, flat=(1.2, 1, 1)).limb("head", (0, 1.06, 1.36), (0, 1.22, 1.24), .128, .105, k=.07, flat=(1.0, 1, 1)).limb("head", (0, 1.20, 1.25), (0, 1.42, 1.02), .102, .075, k=.06).limb("head", (0, 1.41, 1.03), (0, 1.455, .985), .079, .070, k=.03, color=(.30, .22, .20), own=True)
    s.pair("head", (.11, 1.05, 1.39), (.31, 1.03, 1.34), .042, .028, k=.03, flat=(1, 1, 2.1)); s.pair("head", (.098, 1.17, 1.33), (.101, 1.175, 1.33), .033, .033, k=.006, color=EYE, own=True)
    s.pair("head", (.075, 1.03, 1.46), (.24, 1.05, 1.50), .032, .024, k=.02, color=HORN, own=True); s.pair("head", (.24, 1.05, 1.50), (.31, 1.13, 1.62), .024, .008, k=.015, color=HORN, own=True)
    s.limb("tail", (0, -1.0, 1.28), (0, -1.09, 1.05), .032, .022, k=.05).limb("tail", (0, -1.09, 1.05), (0, -1.09, .62), .020, .015, k=.02).limb("tail", (0, -1.09, .62), (0, -1.08, .42), .026, .034, k=.02, color=(.45, .42, .40), hair=.8)
    s.pivots["head"] = {"at": V(0, .66, 1.12), "to": V(0, 1.08, 1.36)}; s.pivots["tail"] = {"at": V(0, -1.0, 1.28)}; return s


def pig():
    s = Shape(1.25)
    s.limb("body", (0, -.36, .50), (0, .26, .50), .195, .20, k=.06).limb("body", (0, -.42, .54), (0, -.15, .52), .17, .19, k=.1).limb("body", (0, .28, .50), (0, .42, .54), .175, .145, k=.1).limb("body", (0, -.18, .42), (0, .14, .41), .185, .18, k=.1, color=(1.1, 1.05, 1.02))
    legs(s, .125, .28, -.42, .46, .030, thigh=2.3, hock=.06)
    s.limb("head", (0, .40, .55), (0, .56, .57), .145, .118, k=.1).limb("head", (0, .58, .57), (0, .70, .50), .100, .068, k=.06).limb("head", (0, .70, .50), (0, .835, .42), .062, .044, k=.04).limb("head", (0, .835, .42), (0, .85, .412), .046, .046, k=.008, color=(.40, .27, .26), own=True, flat=(1, 1, 1))
    s.pair("head", (.075, .54, .66), (.105, .68, .60), .038, .020, k=.02, flat=(1, 1, 1.8)); s.pair("head", (.066, .655, .56), (.068, .658, .56), .017, .017, k=.004, color=EYE, own=True)
    s.limb("tail", (0, -.60, .58), (.02, -.66, .46), .016, .009, k=.02).limb("tail", (.02, -.66, .46), (0, -.65, .34), .010, .008, k=.01, hair=.8)
    s.pivots["head"] = {"at": V(0, .38, .53), "to": V(0, .64, .56)}; s.pivots["tail"] = {"at": V(0, -.60, .58)}; return s


# ------------------------------------------------------------------ birds
def wings(s, root, span, chord, sweep, tip, color, tip_color, tip_from, dihedral=.10, thick=.010, fingers=0):
    """wings held out, as a sheet of its own: root (forward, up) of the leading edge at the body; chord(t), sweep(t) along the half span"""
    n, m = 22, 8; V_, F, Q = [], [], []
    for side in (-1, 1):
        for face in (1, -1):
            b = len(V_)
            for i in range(n + 1):
                t = i / n; c = chord(t)
                for j in range(m + 1):
                    u = j / m; cut = (1 - .42 * fingers * smooth((t - .72) / .28) * (.5 + .5 * math.cos(t * n * math.pi)) * u) if fingers else 1
                    z = root[1] + dihedral * span * math.sin(t * 2.2) * .5 + c * .11 * math.sin(math.pi * min(u * 1.25, 1)) * (1 - .6 * t) + face * thick * (1 - u) * (1 - .8 * t) * (.4 + math.sin(math.pi * min(1, u + .12)) * .8)
                    V_.append((side * (.02 + t * span), root[0] - sweep(t) - u * c * cut, z)); k = smooth((t - tip_from) / .10); q = np.array(color) * (1 - k) + np.array(tip_color) * k; Q.append((8 if side > 0 else 7, t, (*(q * (.92 if face < 0 else 1)), 0.0)))
            for i in range(n):
                for j in range(m):
                    a, d, e, g = b + i * (m + 1) + j, b + (i + 1) * (m + 1) + j, b + (i + 1) * (m + 1) + j + 1, b + i * (m + 1) + j + 1
                    for tri in ((a, d, e), (a, e, g)): F.append(tri if side * face < 0 else tri[::-1])
    s.sheet = np.array(V_), np.array(F), Q; s.pivots["wing_left"] = {"at": V(-.02, root[0] - chord(0) * .4, root[1])}; s.pivots["wing_right"] = {"at": V(.02, root[0] - chord(0) * .4, root[1])}


def bird(L, body, back, head, bill, leg, flying, bill_len, neck=(.0, .0), leg_len=0.0, wing=None, tail=.28, tail_color=None, hang=False, fold=True):
    """a bird of length L (bill to tail) without its wings, level when flying, upright on its feet otherwise"""
    s = Shape(L); own = dict(own=True); tail_color = tail_color or back; r = L * .155
    if flying:
        z = 0.0; s.limb("body", (0, -.14 * L, z), (0, .16 * L, z), r * .82, r * .86, k=.05 * L, color=body, **own).limb("body", (0, -.10 * L, z + .035 * L), (0, .12 * L, z + .04 * L), r * .70, r * .68, k=.03 * L, color=back, **own)
        for x in (-1, 0, 1): s.limb("tail", (0, -.20 * L, z + .01 * L), (x * .075 * L, -(.20 + tail) * L, z), r * .42, r * .16, k=.03 * L, flat=(1, 1, 2.6), color=tail_color, **own)
        n1 = (0, .18 * L, z + .01 * L); n2 = (0, (.27 + neck[0]) * L, z + .035 * L); s.limb("head", n1, n2, r * .62 * (1 - neck[1]), r * .42 * (1 - neck[1] * .5), k=.05 * L, color=head, **own); h = (0, n2[1] + .04 * L, n2[2] + .01 * L); s.limb("head", n2, h, r * .48, r * .46, k=.03 * L, color=head, **own)
        s.limb("head", (0, h[1] + r * .3, h[2] - .005 * L), (0, h[1] + r * .4 + bill_len, h[2] - .018 * L), r * .17, r * .05, k=.01 * L, color=bill, **own); s.pair("head", (r * .36, h[1] + r * .16, h[2] + r * .12), (r * .37, h[1] + r * .17, h[2] + r * .12), r * .12, r * .12, k=.002 * L, color=EYE, **own)
        if hang: s.pair("body", (.018 * L, -.18 * L, z - .03 * L), (.018 * L, -.20 * L - leg_len, z - .02 * L), .009 * L, .007 * L, k=.01 * L, color=leg, **own)
        s.pivots["head"] = {"at": V(*n1), "to": V(*h)}
    else:
        z = leg_len + r * .9; a, b = V(0, -.16 * L, z - .02 * L), V(0, .10 * L, z + .055 * L); s.limb("body", a, b, r * .80, r * .92, k=.05 * L, color=body, **own); s.limb("body", a + V(0, -.02, .02) * L, b + V(0, -.04, .045) * L, r * .62, r * .70, k=.03 * L, color=back, **own)
        s.pair("body", (r * .55, .06 * L, z + .05 * L), (r * .30, -.34 * L, z - .035 * L), r * .52, r * .16, k=.02 * L, flat=(1.9, 1, 1), color=back, **own)          # folded wings
        s.pair("body", (r * .24, -.30 * L, z - .02 * L), (r * .10, -.46 * L, z - .055 * L), r * .17, r * .07, k=.02 * L, color=wing or back, **own); s.limb("tail", (0, -.22 * L, z - .03 * L), (0, -(.22 + tail) * L * .92, z - .07 * L), r * .34, r * .16, k=.03 * L, flat=(.7, 1, 2.2), color=tail_color, **own)
        n1 = (0, .13 * L, z + .08 * L); n2 = (0, (.16 + neck[0] * .35) * L, z + (.17 + neck[0] * .95) * L); s.limb("head", n1, n2, r * .60 * (1 - neck[1]), r * .42 * (1 - neck[1] * .5), k=.05 * L, color=head, **own); h = (0, n2[1] + .035 * L, n2[2] + .02 * L); s.limb("head", n2, h, r * .48, r * .46, k=.03 * L, color=head, **own)
        s.limb("head", (0, h[1] + r * .3, h[2] - .005 * L), (0, h[1] + r * .4 + bill_len, h[2] - .03 * L), r * .17, r * .05, k=.01 * L, color=bill, **own); s.pair("head", (r * .36, h[1] + r * .16, h[2] + r * .12), (r * .37, h[1] + r * .17, h[2] + r * .12), r * .12, r * .12, k=.002 * L, color=EYE, **own)
        for side, sx in (("left", -1), ("right", 1)):
            x = sx * r * .38; q = .013 * L if leg_len < .2 else .009 * L; s.limb(f"front_{side}", (x, .0, z - r * .5), (x, -.01 * L, leg_len * .5), q * 1.7, q, k=.02 * L, color=leg if leg_len > .2 else body, **own); s.limb(f"front_{side}", (x, -.01 * L, leg_len * .5), (x, .0, q), q, q * .9, k=q, color=leg, **own)
            for t in (-.45, 0, .45, math.pi): s.limb(f"front_{side}", (x, 0, q * .8), (x + math.sin(t) * r * .55, math.cos(t) * r * (.55 if t < 3 else .3), q * .6), q * .75, q * .5, k=q, color=leg, **own)
            s.pivots[f"front_{side}"] = {"at": V(x, 0, z - r * .4), "knee": V(x, -.01 * L, leg_len * .5)}
        s.pivots["head"] = {"at": V(*n1), "to": V(*h)}
    s.pivots["tail"] = {"at": V(0, -.2 * L, z)}
    return s


def gull(flying):
    s = bird(.60, (.93, .93, .92), (.55, .58, .61), (.94, .94, .93), (.80, .55, .08), (.80, .62, .30), flying, .055, leg_len=.095, wing=(.05, .05, .055), tail=.22, tail_color=(.93, .93, .92))
    if flying: wings(s, (.085, .035), .66, lambda t: .165 * (1 - .15 * t) * (1 - max(0, t - .45) / .55 * .82), lambda t: -.05 * math.sin(math.pi * min(1, t / .5)) + .17 * max(0, t - .42) ** 1.2, 1, (.58, .61, .64), (.04, .04, .045), .80, dihedral=.12)
    return s


def pigeon(flying):
    s = bird(.33, (.36, .39, .44), (.50, .53, .58), (.17, .22, .25), (.14, .14, .15), (.60, .18, .16), flying, .016, leg_len=.05, wing=(.13, .13, .15), tail=.26, tail_color=(.28, .30, .34))
    if flying: wings(s, (.055, .018), .31, lambda t: .115 * (1 - .1 * t) * (1 - max(0, t - .5) / .5 * .85), lambda t: -.03 * math.sin(math.pi * min(1, t / .5)) + .10 * max(0, t - .4), 1, (.52, .55, .60), (.18, .18, .20), .72, dihedral=.08, thick=.007)
    return s


def stork(flying):
    s = bird(1.05, (.93, .92, .89), (.93, .92, .89), (.94, .93, .90), (.72, .12, .05), (.70, .13, .07), flying, .18, neck=(.13, .35), leg_len=.52 if not flying else .36, wing=(.035, .035, .04), tail=.13, tail_color=(.93, .92, .89), hang=flying)
    if flying: wings(s, (.13, .05), .95, lambda t: .34 * (1 - max(0, t - .7) / .3 * .55), lambda t: -.05 * math.sin(math.pi * min(1, t / .6)) + .06 * max(0, t - .5), 1, (.92, .91, .88), (.03, .03, .035), .34, dihedral=.06, thick=.013, fingers=1)
    return s


def swift(flying=True):
    s = bird(.17, (.055, .048, .042), (.05, .044, .04), (.09, .08, .07), (.03, .03, .03), (.05, .04, .04), True, .004, tail=.30, tail_color=(.045, .04, .036))
    wings(s, (.030, .006), .195, lambda t: .048 * (1 - .35 * t) * math.sqrt(max(0.02, 1 - t ** 2.4)), lambda t: -.012 * math.sin(math.pi * min(1, t * 2.2)) + .115 * t ** 1.8, 1, (.05, .044, .04), (.04, .036, .033), .9, dihedral=.05, thick=.003); return s


def nest():
    """of a stork: a ring of sticks, 1.3 m across"""
    s = Shape(1.3); rng = np.random.default_rng(4); own = dict(own=True); s.limb("body", (-.2, 0, .12), (.2, 0, .12), .30, .30, k=.05, flat=(1, 1, 2.6), color=(.36, .30, .22), **own)
    for i in range(110):
        a = rng.uniform(0, math.tau); z = rng.uniform(.05, .42); r = .50 + z * .22 + rng.normal(0, .035); t = a + math.pi / 2 + rng.normal(0, .35); l = rng.uniform(.16, .36); c = V(math.cos(a) * r, math.sin(a) * r, z); d = V(math.cos(t), math.sin(t), rng.normal(0, .22)) * l; g = rng.uniform(.6, 1.15)
        s.limb("body", c - d, c + d, .019, .013, k=.006, color=(.40 * g, .33 * g, .25 * g), **own)
    s.pivots["body"] = {"at": V(0, 0, 0)}; return s


def grazing(s):
    """how the neck bends down (radians), the skull after it, and how much the neck stretches, so that the mouth is in the grass"""
    p = s.pivots["head"]; a, b = p["at"], p["to"]; mouth = max((l["b"] for l in s.limbs if l["part"] == "head" and abs(l["b"][0]) < .01), key=lambda q: q[1]); best = None
    turn = lambda v, t: V(v[0], v[1] * math.cos(t) + v[2] * math.sin(t), v[2] * math.cos(t) - v[1] * math.sin(t))
    for A in np.arange(.3, 2.0, .05):
        for k in np.arange(1.0, 1.45, .05):
            skull = math.radians(62) + math.atan2(mouth[2] - b[2], mouth[1] - b[1]) - A; q = a + turn((b - a) * k, A) + turn(mouth - b, A + skull); e = abs(q[2] - .03) * 6 + (k - 1) + abs(skull) * .25 + A * .05
            if best is None or e < best[0]: best = e, A, skull, k
    return [round(float(x), 3) for x in best[1:]]


KINDS = {"sheep": (sheep, 1), "goat": (goat, 1), "cow": (cow, 1), "pig": (pig, 1), "gull": (lambda: gull(False), 0), "gull_flying": (lambda: gull(True), 0), "pigeon": (lambda: pigeon(False), 0), "pigeon_flying": (lambda: pigeon(True), 0),
         "stork": (lambda: stork(False), 0), "stork_flying": (lambda: stork(True), 0), "swift_flying": (swift, 0), "nest": (nest, 1)}


# ------------------------------------------------------------------ files
def write(path, levels):
    J = {"asset": {"version": "2.0", "generator": "tools/animals/make_animals.py", "copyright": "CC0 1.0"}, "scene": 0, "scenes": [{"nodes": list(range(len(levels)))}], "nodes": [], "meshes": [], "materials": [{"name": "animal", "pbrMetallicRoughness": {"metallicFactor": 0, "roughnessFactor": .9}}], "accessors": [], "bufferViews": []}; blob = bytearray()
    def put(a, kind, target, lohi=False):
        comp = {np.dtype("<f4"): 5126, np.dtype("<u4"): 5125}[a.dtype]; J["bufferViews"].append({"buffer": 0, "byteOffset": len(blob), "byteLength": a.nbytes, "target": target}); acc = {"bufferView": len(J["bufferViews"]) - 1, "componentType": comp, "count": len(a), "type": kind}
        if lohi: acc.update(min=a.min(0).tolist(), max=a.max(0).tolist())
        J["accessors"].append(acc); blob.extend(a.tobytes()); return len(J["accessors"]) - 1
    for i, (p, n, uv, uv2, c, f) in enumerate(levels):
        g = lambda a: np.stack([a[:, 0], a[:, 2], -a[:, 1]], 1).astype("<f4")
        at = {"POSITION": put(g(p), "VEC3", 34962, True), "NORMAL": put(g(n), "VEC3", 34962), "TEXCOORD_0": put(uv.astype("<f4"), "VEC2", 34962), "TEXCOORD_1": put(uv2.astype("<f4"), "VEC2", 34962), "COLOR_0": put(c.astype("<f4"), "VEC4", 34962)}
        J["meshes"].append({"name": f"lod{i}", "primitives": [{"attributes": at, "indices": put(f.astype("<u4").ravel(), "SCALAR", 34963), "material": 0}]}); J["nodes"].append({"name": f"lod{i}", "mesh": i})
    J["buffers"] = [{"byteLength": len(blob)}]; j = json.dumps(J).encode(); j += b" " * (-len(j) % 4); blob += b"\0" * (-len(blob) % 4)
    path.write_bytes(struct.pack("<4sII", b"glTF", 2, 28 + len(j) + len(blob)) + struct.pack("<II", len(j), 0x4E4F534A) + j + struct.pack("<II", len(blob), 0x004E4942) + bytes(blob))


def make(name):
    build, four = KINDS[name]; s = build(); v, f = s.mesh(150 if four else 130); levels = []
    for target in ((7000, 1600, 320) if four else (2600, 700, 160)):
        p, t = thin(v, f, target); n = s.normals(p); part, w, along, hair, c = s.paint(p); uv, uv2 = np.stack([part, w], 1), np.stack([along, hair], 1)
        if hasattr(s, "sheet"):                                          # the wings
            q, g, Q = s.sheet; keep = {7000: 1, 2600: 1}.get(target, 0)
            fn = np.cross(q[g[:, 1]] - q[g[:, 0]], q[g[:, 2]] - q[g[:, 0]]); vn = np.zeros_like(q)
            for k in range(3): np.add.at(vn, g[:, k], fn)
            b = len(p); p = np.concatenate([p, q]); n = np.concatenate([n, unit(vn)]); uv = np.concatenate([uv, [(a, 1) for a, *_ in Q]]); uv2 = np.concatenate([uv2, [(e, 0) for _, e, _ in Q]]); c = np.concatenate([c, [e for *_, e in Q]])
            if not keep:                                                  # every other row and column
                N, M = 23, 9; g = []
                step = 2 if target == 700 else 4
                for k in range(4):
                    o = k * N * M; rows, cols = [*range(0, N - 1, step), N - 1], [*range(0, M - 1, step), M - 1]; sg = (-1 if k < 2 else 1) * (1 if k % 2 == 0 else -1)
                    for i0, i1 in zip(rows, rows[1:]):
                        for j0, j1 in zip(cols, cols[1:]):
                            a, d, e, h = o + i0 * M + j0, o + i1 * M + j0, o + i1 * M + j1, o + i0 * M + j1
                            for tri in ((a, d, e), (a, e, h)): g.append(tri if sg < 0 else tri[::-1])
                g = np.array(g)
            t = np.concatenate([t, g + b]); used, inv = np.unique(t, return_inverse=True); p, n, uv, uv2, c, t = p[used], n[used], uv[used], uv2[used], c[used], inv.reshape(-1, 3)
        c = np.concatenate([np.where(c[:, :3] <= .04045, c[:, :3] / 12.92, ((c[:, :3] + .055) / 1.055) ** 2.4), c[:, 3:]], 1)          # (glTF's colours are linear)
        levels.append((p, n, uv, uv2, c, t))
    write(OUT / f"{name}.glb", levels); g = lambda a: [round(float(a[0]), 4), round(float(a[2]), 4), round(float(-a[1]), 4)]
    p = levels[0][0]; return {**({"graze": grazing(s)} if "head" in s.pivots and not hasattr(s, "sheet") else {}), "triangles": [len(l[5]) for l in levels], "length": round(float(np.ptp(p[:, 1])), 3), "height": round(float(p[:, 2].max()), 3), "pivots": {k: {n: g(a) for n, a in v.items()} for k, v in s.pivots.items()}}


def main():
    OUT.mkdir(parents=True, exist_ok=True); path = OUT / "animals.json"; doc = json.loads(path.read_text()) if path.exists() else {}
    for n in sys.argv[1:] or KINDS: doc[n] = make(n); print(n, doc[n]["triangles"], doc[n]["length"], doc[n]["height"], flush=True)
    path.write_text(json.dumps({k: doc[k] for k in KINDS if k in doc}, indent=1) + "\n")


if __name__ == "__main__": main()
