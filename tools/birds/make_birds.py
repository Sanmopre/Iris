"""Makes project/models/birds/*.glb: the birds of Iris (Birds, project/scripts/birds). Shapes and colours are all made here; nothing is taken
from anywhere (CC0).

  python tools/birds/make_birds.py [species ...]        needs numpy

Every species has a flying model with its wings spread and, but for the swift, one that stands with its wings folded. A model is
  - a body: rings round a centre line from the tail to the bill, with the head, the bill, the eyes and the legs;
  - wings: every flight feather is a strip of its own (primaries on the hand, secondaries on the arm), under a sheet of coverts;
  - a tail of twelve feathers.
Barbs, shafts and the small feathers of the body are drawn by the shader (bird.gdshader). A glb holds the meshes lod0, lod1 and lod2.

Metres, the bird looks along -Z, Y is up; standing birds have their feet at 0. The meshes tell the shader in
  UV     x: the part (PARTS), y: how far the vertex follows it (a wing: how much it belongs to the hand), 0..1
  UV2    a flight feather: from its root to its tip 0..1, and across it -1..1; elsewhere the small feathers, one to a unit
  COLOR  the colour, linear; alpha: what it is (BARE, PLUMAGE, SHEEN, FEATHER)
birds.json lists the joints.
"""
from __future__ import annotations

import json
import math
import struct
import sys
from pathlib import Path

import numpy as np

OUT = Path(__file__).resolve().parents[2] / "project" / "models" / "birds"
PARTS = ("body", "leg_left", "leg_right", "head", "tail", "wing_left", "wing_right")
BODY, LEG_L, LEG_R, HEAD, TAIL, WING_L, WING_R = range(7)
BARE, PLUMAGE, SHEEN, FEATHER = 0.0, 0.33, 0.66, 1.0
# rings of the body, points of a ring, pieces of a feather, stations of the coverts and points across them
DETAIL = ({"rings": 46, "round": 28, "feather": 7, "covert": 14, "across": 7, "small": True},
          {"rings": 22, "round": 14, "feather": 3, "covert": 8, "across": 4, "small": True},
          {"rings": 10, "round": 7, "feather": 1, "covert": 4, "across": 2, "small": False})


def smooth(x, a=0.0, b=1.0):
    t = np.clip((np.asarray(x, float) - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def mix(a, b, t):
    t = np.asarray(t, float)[..., None]
    return np.asarray(a, float) * (1 - t) + np.asarray(b, float) * t


def unit(v):
    return v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-12)


def curve(points, t):
    """a smooth line through the points (Catmull-Rom over their distances), at t = 0..1 of its length"""
    p = np.asarray(points, float)
    d = np.concatenate([[0], np.cumsum(np.maximum(np.linalg.norm(np.diff(p[:, :2], axis=0), axis=1), 1e-6))])
    m = np.gradient(p, d, axis=0)
    x = np.asarray(t, float) * d[-1]
    i = np.clip(np.searchsorted(d, x, side="right") - 1, 0, len(d) - 2)
    h = (d[i + 1] - d[i])[:, None]
    u = ((x - d[i]) / h[:, 0])[:, None]
    return ((1 + 2 * u) * (1 - u) ** 2 * p[i] + u * (1 - u) ** 2 * h * m[i] + u * u * (3 - 2 * u) * p[i + 1] + u * u * (u - 1) * h * m[i + 1]), d / d[-1]


class Mesh:
    """points in (right, forward, up)"""

    def __init__(self):
        self.p, self.n, self.uv, self.uv2, self.c, self.f = [], [], [], [], [], []
        self.count = 0

    def add(self, p, faces, part, follow, uv2, color, kind, normals=None):
        p = np.asarray(p, float).reshape(-1, 3)
        k, faces = len(p), np.asarray(faces, int).reshape(-1, 3)
        if normals is None:
            normals = np.zeros_like(p)
            cross = np.cross(p[faces[:, 1]] - p[faces[:, 0]], p[faces[:, 2]] - p[faces[:, 0]])
            for i in range(3):
                np.add.at(normals, faces[:, i], cross)
            normals = unit(normals)
        self.p.append(p)
        self.n.append(normals)
        self.uv.append(np.stack([np.full(k, part) if np.isscalar(part) else part, np.broadcast_to(follow, k)], 1))
        self.uv2.append(np.broadcast_to(uv2, (k, 2)))
        self.c.append(np.concatenate([np.broadcast_to(color, (k, 3)), np.broadcast_to(kind, k)[:, None]], 1))
        self.f.append(faces + self.count)
        self.count += k

    def grid(self, p, *a, closed=False, flip=False, **kw):
        """p: rows x columns x 3; seen from the side where rows x columns is up"""
        r, c = p.shape[:2]
        i, j = np.meshgrid(np.arange(r - 1), np.arange(c if closed else c - 1), indexing="ij")
        a0, b0 = i * c + j, i * c + (j + 1) % c
        a1, b1 = a0 + c, b0 + c
        f = np.concatenate([np.stack([a0, a1, b1], -1).reshape(-1, 3), np.stack([a0, b1, b0], -1).reshape(-1, 3)])
        self.add(p, f[:, ::-1] if flip else f, *a, **kw)

    def tube(self, line, radii, part, follow, color, sides=7, kind=BARE, flat=1.0):
        line, radii = np.asarray(line, float), np.asarray(radii, float)
        way = unit(np.gradient(line, axis=0))
        side = unit(np.cross(way, np.where(np.abs(way[:, 2:3]) > .9, [[0, 1, 0]], [[0, 0, 1]])))
        up = np.cross(side, way)
        a = np.arange(sides) / sides * math.tau
        p = line[:, None] + radii[:, None, None] * (side[:, None] * np.cos(a)[None, :, None] + up[:, None] * np.sin(a)[None, :, None] * flat)
        col = np.broadcast_to(color, (len(line), 3))[:, None].repeat(sides, 1).reshape(-1, 3)
        self.grid(p, part, np.repeat(np.broadcast_to(follow, len(line)), sides), (0, 0), col, kind, closed=True, normals=unit(p - line[:, None]).reshape(-1, 3))

    def arrays(self):
        p, n, uv, uv2, c, f = (np.concatenate(a) for a in (self.p, self.n, self.uv, self.uv2, self.c, self.f))
        turned = lambda a: np.stack([a[:, 0], a[:, 2], -a[:, 1]], 1)
        c = c.copy()
        c[:, :3] = np.where(c[:, :3] <= .04045, c[:, :3] / 12.92, ((np.clip(c[:, :3], 0, 1) + .055) / 1.055) ** 2.4)
        return turned(p), turned(n), uv, uv2, c, f


# ------------------------------------------------------------------------------------------------ the parts of a bird
class Bird:
    """one species; the numbers are metres unless they say otherwise"""
    body = .18              # length of the trunk
    width = .042            # half its width
    deep = 1.0              # its height over its width
    neck = .03              # length of the neck
    neck_r = .020
    head_r = .017
    bill = (.018, .005, .15)        # length, half depth at the base, how far its tip hangs down (of the length)
    eye = (.0035, (.05, .04, .04), (.05, .04, .04))         # radius, iris, ring
    bill_color, leg_color = (.2, .2, .2), (.3, .2, .2)
    small = .010            # a small feather of the body
    # wing: half span from the shoulder, elbow, wrist, tip of the hand (out, forward; of the half span), secondaries, longest primary
    span, elbow, wrist, hand = .30, (.18, -.07), (.40, .07), (.60, .02)
    secondary, primary, primary_way, bend = .10, .17, 62, .10       # (primary_way: degrees outward of the last one; bend: backwards)
    primaries, secondaries, feather_width, fingers = 10, 10, .022, 0.0
    spread, grow = 1.15, 1.0         # how the primaries turn outward and grow from the first to the last
    tail, tail_width, fan, fork = .11, .022, 13, 0.0
    # standing: height of the legs, lean of the trunk (degrees), where the neck goes (forward, up) and how the head sits on it
    leg, lean, rise, thigh, web, toe = .055, 28, (.018, .040), .35, False, .028
    trailing = 0.0          # legs behind the tail in flight
    gait = .5
    stands = True

    # --- colours: s from the tail 0 to the bill 1, a: 1 on the back .. -1 on the belly, at: forward and up in metres
    def coat(self, s, a, head):
        return np.full((*np.shape(s), 3), .5)

    def sheen(self, s, a, head):
        return np.zeros(np.shape(s))

    def flight(self, kind, i, s):                  # kind: "primary", "secondary", "tertial", "tail", "covert"; i: 0..1 outward; s: 0..1 to the tip
        return np.full((*np.shape(s), 3), .4)

    def coverts(self, t, u, top):                  # t: 0..1 along the wing, u: 0..1 from the leading edge back
        return np.full((*np.shape(t), 3), .5)

    def folded(self, s, v):                        # s: 0..1 to the tip, v: 0 lower edge .. 1 at the back
        return self.coverts(.5 - .4 * v, .2 + .8 * s, True)

    # --- shapes
    def line(self, flying):
        """the centre line: forward, up, half width, half height; and where the neck and the head begin"""
        B, W, H = self.body, self.width, self.width * self.deep
        lean = math.radians(3 if flying else self.lean)
        trunk = [(-.60, .10, .16, .10), (-.50, .08, .34, .26), (-.34, .03, .66, .60), (-.12, -.01, .95, .93), (.08, -.02, 1.0, 1.0), (.26, .0, .90, .90), (.40, .05, .68, .70)]
        pts = [(f * B * math.cos(lean) - u * W * math.sin(lean), f * B * math.sin(lean) + u * W, w * W, h * H) for f, u, w, h in trunk]
        f0, u0 = pts[-1][:2]
        r, R, N = self.neck_r, self.head_r, self.neck
        g = min(max(3 * r / W - .9, 0), 1)              # 1: a short thick neck that grows out of the breast, 0: a long thin one
        if flying:
            q = [(f0 + .35 * N + r * .5, u0 + r * .15), (f0 + .75 * N + r * .8, u0 + r * .20), (f0 + N + r * .9, u0 + r * .22)]
            way = -.04
        else:
            rf, ru = self.rise
            rf, ru = rf + .2 * r, ru + .2 * r
            bent = [(rf * .75 + r * .2, ru * .32), (rf * .70, ru * .68), (rf, ru)]
            straight = [(rf * .36, ru * .42), (rf * .70, ru * .76), (rf, ru)]
            q = [(f0 + a[0] * (1 - g) + b[0] * g, u0 + a[1] * (1 - g) + b[1] * g) for a, b in zip(bent, straight)]
            way = -.10
        r0, r1 = (r * 1.18 * (1 - g) + (W * .68 * .58 + R * .42) * g), (r * (1 - g) + (W * .68 * .22 + R * .78) * g)
        pts += [(q[0][0], q[0][1], r0, r0 * 1.04), (q[1][0], q[1][1], r1, r1 * 1.03), (q[2][0], q[2][1], R * (.86 + .08 * g), R * (.88 + .08 * g))]
        c, s = math.cos(way), math.sin(way)
        f, u = q[2]
        at = lambda d, h: (f + d * R * c - h * R * s, u + d * R * s + h * R * c)
        pts += [(*at(.75, .32 if not flying else .10), R, R * 1.0), (*at(1.45, .28 if not flying else .06), R * .84, R * .82), (*at(1.95, .12 if not flying else -.05), R * .52, R * .50), (*at(2.25, .0 if not flying else -.12), R * .22, R * .24)]
        return np.array(pts), 7, 9

    def trunk(self, m, d, flying):
        pts, i_neck, i_head = self.line(flying)
        n = d["rings"]
        _, stations = curve(pts, np.zeros(1))
        # more rings where it bends: half of them on the head and the neck
        t = np.interp(np.linspace(0, 1, n), [0, .48, 1], [0, stations[i_neck - 1], 1])
        q, _ = curve(pts, t)
        self.head_from, self.neck_from = stations[i_head], stations[i_neck - 1]
        way = unit(np.gradient(q[:, :2], axis=0))
        up = np.stack([-way[:, 1], way[:, 0]], 1)
        a = np.arange(d["round"]) / d["round"] * math.tau
        ca, sa = np.cos(a), np.sin(a)                 # sa: 1 on the back
        w, h = np.maximum(q[:, 2], 1e-4)[:, None], np.maximum(q[:, 3], 1e-4)[:, None]
        p = np.stack([w * ca * (1 - .08 * sa), q[:, :1] + up[:, :1] * h * sa, q[:, 1:2] + up[:, 1:] * h * sa], -1)
        head = smooth(t, self.head_from - .02, self.head_from + .05)[:, None] * np.ones(len(a))
        S, A = np.broadcast_arrays(t[:, None], sa[None])
        color = self.coat(S, A, head)
        follow = smooth(t, self.neck_from, self.head_from)[:, None] * np.ones(len(a))
        length = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(q[:, :2], axis=0), axis=1))])
        size = self.small * (1 - .55 * head)
        uv2 = np.stack([-length[:, None] / size, a[None] / math.tau * np.round(math.tau * self.width / self.small) * np.ones((n, 1))], -1)
        kind = PLUMAGE + (SHEEN - PLUMAGE) * np.clip(self.sheen(S, A, head), 0, 1)
        e = np.concatenate([p, p[:, :1]], 1)                                     # (closed by a second first column, for UV2)
        two = lambda x: np.concatenate([x, x[:, :1]], 1)
        uv2 = two(uv2)
        uv2[:, -1, 1] = np.round(math.tau * self.width / self.small)
        part = np.where(two(follow) > 0, HEAD, BODY).astype(float)
        nrm = unit(np.cross(np.gradient(e, axis=0), self._around(p)))
        self.grid_of(m, e, part.ravel(), two(follow).ravel(), uv2.reshape(-1, 2), two(color).reshape(-1, 3), two(kind).ravel(), nrm)
        self.q, self.t, self.up = q, t, up
        self.neck_at = np.array([0, *np.stack([np.interp(self.neck_from, t, q[:, 0]), np.interp(self.neck_from, t, q[:, 1])])])
        self.head_at = np.array([0, np.interp(self.head_from, t, q[:, 0]), np.interp(self.head_from, t, q[:, 1])])
        self.face(m, d, pts, flying)

    @staticmethod
    def _around(p):
        g = (np.roll(p, -1, 1) - np.roll(p, 1, 1)) / 2
        return np.concatenate([g, g[:, :1]], 1)

    @staticmethod
    def grid_of(m, p, part, follow, uv2, color, kind, normals):
        r, c = p.shape[:2]
        i, j = np.meshgrid(np.arange(r - 1), np.arange(c - 1), indexing="ij")
        a0 = i * c + j
        f = np.concatenate([np.stack([a0, a0 + c, a0 + c + 1], -1).reshape(-1, 3), np.stack([a0, a0 + c + 1, a0 + 1], -1).reshape(-1, 3)])
        m.add(p, f, part, follow, uv2, color, kind, normals.reshape(-1, 3))

    def face(self, m, d, pts, flying):
        R = self.head_r
        base = np.array([0, *pts[-2][:2]])
        way = unit(np.array([0, *(pts[-1][:2] - pts[-3][:2])]))
        up = np.array([0, -way[2], way[1]])
        L, b, hang = self.bill
        k = np.linspace(0, 1, 7 if d["small"] else 3)
        for upper in (True, False):
            if not upper and not d["small"]:
                continue
            l = L * (1 if upper else .90)
            r = b * np.clip(1 - k ** 1.6, .06, 1) * (1 if upper else .72)
            line = base + way * (k * l + R * .02)[:, None] + up * ((.30 if upper else -.42) * b * (1 - k) - hang * l * k ** (3 if upper else 2) * (1 if upper else .75))[:, None]
            m.tube(line, r, HEAD, 1.0, self.bill_at(k, upper), sides=8 if d["small"] else 4, flat=1.0)
        # eyes: a ball with its pole outwards; pupil, iris, ring
        r, iris, ring = self.eye
        if not d["small"]:
            return
        c = base - way * R * .62 + up * R * .26
        x = self._half_width_at(c)
        rows, cols = np.linspace(.0, 1.25, 6), np.arange(11) / 10 * math.tau
        for side in (-1, 1):
            o = np.array([side * (x - r * .55), c[1], c[2]])
            out = unit(np.array([side, .25, .12]))
            e1 = unit(np.cross(out, [0, 0, 1.0]))
            e2 = np.cross(e1, out)
            p = o + r * (np.cos(rows)[:, None, None] * out + np.sin(rows)[:, None, None] * (np.cos(cols)[:, None] * e1 + np.sin(cols)[:, None] * e2))
            col = np.where(rows[:, None] < .45, [(.01, .01, .01)], np.where(rows[:, None] < .85, [iris], [ring]))[:, None].repeat(len(cols), 1)
            m.grid(p, HEAD, 1.0, (0, 0), col.reshape(-1, 3), BARE, normals=unit(p - o).reshape(-1, 3))

    def bill_at(self, k, upper):
        return np.broadcast_to(self.bill_color, (len(k), 3))

    def _half_width_at(self, c):
        """half the width of the head at a point of its side"""
        i = np.argmin(np.hypot(self.q[:, 0] - c[1], self.q[:, 1] - c[2]))
        h = np.dot(np.array([c[1], c[2]]) - self.q[i, :2], self.up[i]) / max(self.q[i, 3], 1e-5)
        return self.q[i, 2] * math.sqrt(max(1 - h * h, .1))

    def feather(self, m, d, root, way, length, width, part, follow, color, up=(0, 0, 1), bend=0.0, droop=0.0, finger=0.0, tip=.22, pieces=0):
        """one flight feather: a strip with a round tip that bends sideways and down"""
        n = pieces or d["feather"]
        s = np.linspace(0, 1, n + 1) if n > 1 else np.array([0, 1.0])
        if n > 2:
            s = np.unique(np.concatenate([s[:-1], [1 - tip * .45, 1 - tip * .12, 1.0]]))
        way, up = unit(np.asarray(way, float)), np.asarray(up, float)
        side = unit(np.cross(way, up))
        w = width * smooth(s, -.25, .18) * np.where(s > 1 - tip, np.sqrt(np.maximum(1 - ((s - 1 + tip) / tip) ** 2, .02)), 1) if n > 1 else np.array([.7, .8]) * width
        w = w * (1 - finger * smooth(s, .45, .62))
        line = np.asarray(root, float) + way * (s * length)[:, None] + side * (bend * length * s * s)[:, None] - up * (droop * length * s * s)[:, None]
        cols = np.array([-1, 0, 1.0]) if n > 1 else np.array([-1, 1.0])
        p = line[:, None] + side * (cols[None, :, None] * w[:, None, None]) - up * (np.abs(cols)[None, :, None] * w[:, None, None] * .10)
        col = color(np.repeat(s[:, None], len(cols), 1))
        uv2 = np.stack(np.broadcast_arrays(s[:, None], cols[None]), -1)
        m.grid(p, part, follow, uv2.reshape(-1, 2), col.reshape(-1, 3), FEATHER, flip=True)

    # --- a wing held out: made in (out, forward, up) from the shoulder, for the right side, then mirrored
    def wing(self, m, d, side, shoulder):
        b, part = self.span, WING_R if side > 0 else WING_L
        S, E, W, H = np.zeros(2), *(np.array(q) * b for q in (self.elbow, self.wrist, self.hand))
        w = Mesh()
        low = 0.0
        ls, lp = self.secondary, self.primary
        n = self.secondaries
        width = self.feather_width
        thick = lambda t: .020 * b * (1 - .8 * t)
        # secondaries and tertials, from the elbow's side to the wrist
        for i in range(n + 3):
            k = (i - 3) / (n - 1)
            root = E + (W - E) * max(k, 0) if k >= 0 else E * (1 + k * 2.2) + np.array([0, -.01 * b])
            a = math.radians(-3 + 11 * max(k, 0))
            l = ls * (1 - .10 * (k < 0) * abs(k) * 3) * (1 + .04 * math.sin(k * 5))
            kind = "secondary" if k >= 0 else "tertial"
            hand = .45 * smooth(k, .55, 1.15)
            self.feather(w, d, (*root, low + .0007 * b * (i - n)), (math.sin(a), -math.cos(a), .02), l, width * 1.12, part, hand, lambda s, kind=kind, k=k: self.flight(kind, max(k, 0), s), bend=0, droop=.07)
        # primaries fan out over the hand
        n = self.primaries
        for i in range(n):
            k = i / (n - 1)
            root = W + (H - W) * (k ** .9)
            a = math.radians(10 + (self.primary_way - 10) * k ** self.spread)
            l = ls * 1.02 + (lp - ls) * smooth(k, -.1, .82) ** self.grow * (1 - .05 * smooth(k, .85, 1))
            self.feather(w, d, (*root, low + .0009 * b * (i * .4 - 6)), (math.sin(a), -math.cos(a), .02 + .04 * k), l, width * (1.05 - .22 * k), part, .5 + .5 * smooth(k, -.1, .35),
                         lambda s, k=k: self.flight("primary", k, s), bend=self.bend * (.3 + .7 * k), droop=.04 - .07 * k, finger=self.fingers * smooth(k, .35, .6), tip=.22 + .16 * (1 - self.fingers))
        # greater coverts over their roots
        lead = lambda t: np.array([np.interp(t, [0, self.wrist[0], self.hand[0], self.hand[0] + .08], [.055 * b * 0 + .045 * b, W[1] + .035 * b, H[1] + .018 * b, H[1] - .012 * b])])[0]
        end = self.hand[0] + .06
        back = lambda t: np.interp(t, [0, self.elbow[0], self.wrist[0], self.hand[0], end], [-.44 * ls + E[1] * .2, E[1] - .34 * ls, W[1] - .36 * ls, H[1] - .20 * ls, H[1] - .06 * ls])
        if d["small"]:
            rows = 15
            for i in range(rows):
                t = (i + .3) / rows * self.hand[0]
                a = math.radians(-2 + (.62 * self.primary_way) * smooth(t, self.wrist[0] - .06, self.hand[0]) + 6 * t)
                root = np.array([t * b, back(t) + .16 * ls])
                self.feather(w, d, (*root, thick(t) * .55 + .003 * b), (math.sin(a), -math.cos(a), -.01), ls * .42 * (1 - .15 * t), width * .95, part, smooth(t, self.wrist[0] - .08, self.wrist[0] + .05), lambda s, t=t: self.flight("covert", t, s), droop=.03, pieces=max(d["feather"] // 2, 1))
        # the sheet of the smaller ones, round the leading edge
        t = np.linspace(0, end, d["covert"])
        u = np.linspace(0, 1, d["across"])
        for top in (True, False):
            z = np.sin(np.pi * np.clip(u, 0, 1) ** .55) if top else -.35 * np.sin(np.pi * u ** .6)
            f0, f1 = np.array([lead(x) for x in t]), np.array([back(x) for x in t])
            f1 = f1 if top else f0 + (f1 - f0) * 1.12
            p = np.stack([np.repeat((t * b)[:, None], len(u), 1), f0[:, None] + (f1 - f0)[:, None] * u[None], np.array([thick(x) for x in t])[:, None] * (z[None] + (.10 if top else 0) * u[None]) + (.0035 * b * u[None] if top else -.002 * b * u[None])], -1)
            T, U = np.broadcast_arrays(t[:, None], u[None])
            uv2 = np.stack([U * np.abs(f1 - f0)[:, None] / self.small / 1.3, T * b / self.small / 1.1], -1)
            w.grid(p, part, smooth(T, self.wrist[0] - .08, self.wrist[0] + .05).ravel(), uv2.reshape(-1, 2), self.coverts(T, U, top).reshape(-1, 3), PLUMAGE, flip=top)
        # incidence, then to its side
        a = math.radians(5)
        for p, nrm, uv, uv2, c, f in zip(w.p, w.n, w.uv, w.uv2, w.c, w.f):
            turn = lambda q: np.stack([side * q[:, 0], q[:, 1] * math.cos(a) - q[:, 2] * math.sin(a), q[:, 1] * math.sin(a) + q[:, 2] * math.cos(a)], 1)
            up = turn(nrm)
            if uv.shape[0] and c[0, 3] == FEATHER:                      # (feathers are seen from above in front)
                facing = np.cross(p[f[0] - f.min()][1] - p[f[0] - f.min()][0], p[f[0] - f.min()][2] - p[f[0] - f.min()][0])[2] > 0
                f = f if facing else f[:, ::-1]
                up = up if facing else -up
            m.add(turn(p) + shoulder * [side, 1, 1], (f - f.min()) if side > 0 else (f - f.min())[:, ::-1], part, uv[:, 1], uv2, c[:, :3], c[:, 3], up)

    def rump(self, m, d, flying):
        """the tail: feathers from the outer ones to the middle ones, which lie on top"""
        root = np.array([0, *self.q[0, :2]]) + [0, .10 * self.body, 0]
        way = unit(np.array([0, *(self.q[0, :2] - self.q[max(1, len(self.q) // 9), :2])]))
        if not flying:
            way = unit(way + [0, 0, .16])
        up = np.array([0, -way[2], way[1]]) * (-1 if way[1] > 0 else 1)
        up = up if up[2] > 0 else -up
        fan = self.fan if flying else self.fan * .22
        for i in range(5, -1, -1):
            for side in (-1, 1):
                a = math.radians(fan * (i + .35))
                q = unit(way * math.cos(a) + np.array([side, 0, 0]) * math.sin(a))
                l = (self.tail + .10 * self.body) * self.tail_length(i / 5)
                self.feather(m, d, root + up * (.0010 * (5 - i) + .00025 * (side > 0)) * self.body / .18 + np.array([side * self.width * .05 * i, 0, 0]), q, l, self.tail_width, TAIL, 1.0, lambda s, i=i: self.flight("tail", i / 5, s), up=up, bend=0, droop=.02, tip=.12)

    def tail_length(self, i):
        return 1 - self.fork * (1 - i) - .05 * i

    def legs(self, m, d, flying):
        if flying and self.trailing <= 0 or not d["small"] and self.leg < .15:
            return
        W, B = self.width, self.body
        q = .0030 * (B / .18) ** (.75 if self.leg < .15 else .85)
        toe = self.toe
        for side, part in ((-1, LEG_L), (1, LEG_R)):
            x = side * W * .42
            if flying:
                hip = np.array([x * .8, -.36 * B, -W * .35])
                line = np.array([hip, hip + [0, -self.trailing * .45, W * .05], hip + [0, -self.trailing, W * .02]])
                m.tube(line, [q * 1.4, q * 1.05, q * .9], BODY, 0.0, self.leg_color, sides=6)
                for t in (-.12, 0, .12):
                    m.tube([line[-1], line[-1] + [math.sin(t) * toe, -math.cos(t) * toe, 0]], [q * .8, q * .3], BODY, 0.0, self.leg_color, sides=5)
                continue
            top = np.array([x, self.hip_f, self.hip_u])
            knee = np.array([x, self.hip_f - .10 * self.leg - .02 * B, self.leg * (.92 if self.leg < .15 else .54)])
            foot = np.array([x, self.hip_f + (.01 * B), q * .8])
            down = knee * .55 + top * .45 if self.leg < .15 else top * .62 + knee * .38
            # feathers of the thigh, then the bare leg
            m.tube([top + [0, 0, W * .3], top * .6 + down * .4, down], [W * self.thigh * 1.3, W * self.thigh, q * 1.5], part, 1.0, self.coat(np.full(3, .30), np.full(3, -.8), np.zeros(3)), sides=9 if d["small"] else 5, kind=PLUMAGE)
            m.tube([down, knee, knee * .5 + foot * .5, foot], [q * 1.15, q * 1.25, q * .9, q * 1.05], part, 1.0, self.leg_color, sides=7 if d["small"] else 4)
            if not d["small"]:
                continue
            tips = []
            for t in (-.55, 0, .55, math.pi):
                l = toe * (.5 if t > 3 else 1)
                z = q * .55
                a, e = foot * [1, 1, 0] + [0, 0, z * 1.3], foot * [1, 1, 0] + [math.sin(t) * l, math.cos(t) * l, z]
                tips.append(e)
                m.tube([a, (a + e) / 2 + [0, 0, z * .5], e, e + [math.sin(t) * l * .16, math.cos(t) * l * .16, -z * .5]], [q * .85, q * .75, q * .6, q * .12], part, 1.0, np.array([self.leg_color] * 3 + [np.array(self.leg_color) * .35]), sides=5)
            if self.web:
                a = foot * [1, 1, 0] + [0, 0, q * .7]
                m.add([a, tips[0], tips[1] - [0, .1 * toe, 0], tips[2]], [[0, 2, 1], [0, 3, 2]], part, 1.0, (0, 0), np.array(self.leg_color) * .9, BARE)
        if not flying:
            self.knee = {s: np.array([s * W * .42, self.hip_f - .10 * self.leg - .02 * B, self.leg * (.92 if self.leg < .15 else .54)]) for s in (-1, 1)}

    def folded_wings(self, m, d):
        """a closed wing lies on the side of the trunk, from the shoulder to over the tail"""
        q, t = self.q, self.t
        n, k = (18, 9) if d["feather"] > 3 else ((9, 5) if d["small"] else (5, 3))
        s = np.linspace(0, 1, n)
        first, last = np.interp(.37 * self.body, *self._along()), self.t[0]
        along = first + (last - first) * s
        at = np.stack([np.interp(along, t, q[:, i]) for i in range(4)], 1)
        way = unit(np.stack([np.interp(along, t, np.gradient(q[:, i])) for i in range(2)], 1))
        up = np.stack([-way[:, 1], way[:, 0]], 1)
        lo = np.interp(s, [0, .12, .45, .8, 1], [5, -22, -16, 12, 42])
        hi = np.interp(s, [0, .12, .45, .8, 1], [30, 58, 74, 78, 80])
        v = np.linspace(0, 1, k)
        a = np.radians(lo[:, None] + (hi - lo)[:, None] * v[None])
        off = self.width * (.03 + .13 * np.sin(np.pi * np.clip(s, 0, 1) ** .6)[:, None] * np.sin(np.pi * (.12 + .82 * v))[None])
        w, h = np.maximum(at[:, 2], self.width * .16)[:, None] + off, np.maximum(at[:, 3], self.width * .20)[:, None] + off * .9
        for side in (-1, 1):
            p = np.stack([side * w * np.cos(a), at[:, :1] + up[:, :1] * h * np.sin(a), at[:, 1:2] + up[:, 1:] * h * np.sin(a)], -1)
            S, V_ = np.broadcast_arrays(s[:, None], v[None])
            uv2 = np.stack([S * self.body / self.small / 1.5, V_ * self.width * 1.6 / self.small / 1.2], -1)
            m.grid(p, BODY, 0.0, uv2.reshape(-1, 2), self.folded(S, V_).reshape(-1, 3), PLUMAGE, flip=side > 0)
            # the flight feathers come out under it, one over the other
            count = 7 if d["small"] else 2
            for i in range(count):
                c = i / max(count - 1, 1)
                j = int(round((n - 1) * (.50 + .22 * c)))
                root = p[j, int((k - 1) * (.10 + .55 * c))] * [.93, 1, 1]
                e = np.array([side * self.width * (.16 + .10 * (1 - c)), at[-1, 0] - self.wing_tip * (.35 + .65 * (1 - c)), at[-1, 1] + self.width * .10 + self.tip_up * (1 - c)])
                self.feather(m, d, root, e - root, np.linalg.norm(e - root), self.feather_width * (.62 if c < .6 else .9), BODY, 0.0, lambda x, c=c: self.flight("primary" if c < .75 else "tertial", 1 - c, x), up=unit(np.array([side * .75, 0, .66])), droop=-.02)

    wing_tip = .05          # how far the folded wing reaches behind the trunk
    tip_up = 0.0

    def _along(self):
        """distance forward along the trunk -> t"""
        i = self.t <= self.neck_from + 1e-6
        d = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(self.q[i, :2], axis=0), axis=1))])
        return d - .6 * self.body, self.t[i]

    def make(self, flying, level):
        m, d = Mesh(), DETAIL[level]
        self.trunk(m, d, flying)
        if flying:
            shoulder = np.array([self.width * .45, .22 * self.body, self.width * self.deep * .45])
            for side in (-1, 1):
                self.wing(m, d, side, shoulder)
            joints = {n: (s * (shoulder[0]), *shoulder[1:]) for n, s in (("wing_left", -1), ("wing_right", 1))}
            joints["wrist"] = (shoulder[0] + self.wrist[0] * self.span, shoulder[1] + self.wrist[1] * self.span, shoulder[2])
        else:
            i = np.argmin(np.abs(self.q[:, 0] + .10 * self.body))
            self.hip_f, self.hip_u = self.q[i, 0], self.q[i, 1] - .30 * self.width
            raise_by = self.leg + self.width * .75 - self.hip_u
            joints = {}
            self.folded_wings(m, d)
        self.rump(m, d, flying)
        if not flying:
            for p in m.p:
                p[:, 2] += raise_by
            self.hip_u += raise_by
            self.neck_at[2] += raise_by
            self.head_at[2] += raise_by
        self.legs(m, d, flying)
        if not flying:
            for n, s in (("leg_left", -1), ("leg_right", 1)):
                joints[n] = (s * self.width * .42, self.hip_f, self.hip_u)
                joints[n.replace("leg", "knee")] = tuple(self.knee[s])
        joints.update(neck=tuple(self.neck_at), head=tuple(self.head_at), tail=(0, self.q[0, 0], self.q[0, 1] + (0 if flying else raise_by)))
        return m, joints


TILT = .42              # the trunk leans forward when a bird pecks (radians; bird_move.gdshaderinc)


def pecking(joints, bill):
    """how far the neck bends down and the head after it (radians), and how much the neck stretches, so that the bill touches the ground"""
    a, b, hip = (np.array(joints[k][1:]) for k in ("neck", "head", "leg_left"))
    turn = lambda v, t: np.array([v[0] * math.cos(t) + v[1] * math.sin(t), v[1] * math.cos(t) - v[0] * math.sin(t)])
    d = b - a
    best = None
    for bend in np.arange(.2, 2.4, .05):
        for head in np.arange(-.9, .9, .1):
            for stretch in np.arange(1.0, 1.6, .05):
                end = a + (d * math.sin(bend) + np.array([d[1], -d[0]]) * (1 - math.cos(bend))) / bend * stretch
                tip = hip + turn(end + turn(bill - b, bend + head) - hip, TILT)
                cost = abs(tip[1] - .004) / b[1] * 12 + (stretch - 1) * 1.2 + abs(head) * .3 + bend * .12
                if best is None or cost < best[0]:
                    best = cost, bend, head, stretch
    return [round(float(x), 3) for x in best[1:]]


def nest():
    """of a stork: a ring of sticks, 1.3 m across"""
    levels = []
    for count, sides in ((260, 5), (120, 3), (45, 3)):
        m, rng = Mesh(), np.random.default_rng(4)
        a = np.linspace(0, math.tau, 13 if sides > 3 else 9)
        ring = lambda r, z: np.stack([np.cos(a) * r, np.sin(a) * r, np.full(len(a), z)], -1)
        p = np.stack([ring(.42, .0), ring(.56, .16), ring(.60, .32), ring(.42, .30), ring(.02, .22)])
        m.grid(p, BODY, 0.0, (0, 0), (.20, .165, .12), PLUMAGE, flip=True)
        for i in range(count):
            t = rng.uniform(0, math.tau)
            z = rng.uniform(.02, .40)
            r = .46 + z * .36 + rng.normal(0, .03)
            w = t + math.pi / 2 + rng.normal(0, .35)
            half = np.array([math.cos(w), math.sin(w), rng.normal(0, .16)]) * rng.uniform(.14, .36)
            c = np.array([math.cos(t) * r, math.sin(t) * r, z])
            thick = rng.uniform(.005, .011) * (1 if sides > 3 else 1.6)
            m.tube([c - half, c + [0, 0, rng.normal(0, .02)], c + half], [thick, thick, thick * .5], BODY, 0.0, np.array((.42, .35, .27)) * rng.uniform(.55, 1.15), sides=sides, kind=PLUMAGE)
        levels.append(m.arrays())
    return levels


def bands(s, *stops):
    """colours along s: (place, colour), ..."""
    s = np.asarray(s, float)
    at, col = [p for p, _ in stops], np.array([c for _, c in stops], float)
    return np.stack([np.interp(s, at, col[:, i]) for i in range(3)], -1)


from species import SPECIES  # noqa: E402  (they are made of the classes above)


# ------------------------------------------------------------------------------------------------ files
def write(path, levels):
    doc = {"asset": {"version": "2.0", "generator": "tools/birds/make_birds.py", "copyright": "CC0 1.0"}, "scene": 0, "scenes": [{"nodes": list(range(len(levels)))}], "nodes": [], "meshes": [],
           "materials": [{"name": "bird", "doubleSided": True, "pbrMetallicRoughness": {"metallicFactor": 0, "roughnessFactor": .8}}], "accessors": [], "bufferViews": []}
    blob = bytearray()

    def put(a, kind, target, bounds=False):
        doc["bufferViews"].append({"buffer": 0, "byteOffset": len(blob), "byteLength": a.nbytes, "target": target})
        accessor = {"bufferView": len(doc["bufferViews"]) - 1, "componentType": {np.dtype("<f4"): 5126, np.dtype("<u4"): 5125}[a.dtype], "count": len(a), "type": kind}
        if bounds:
            accessor.update(min=a.min(0).tolist(), max=a.max(0).tolist())
        doc["accessors"].append(accessor)
        blob.extend(a.tobytes())
        return len(doc["accessors"]) - 1

    for i, (p, n, uv, uv2, c, f) in enumerate(levels):
        at = {"POSITION": put(p.astype("<f4"), "VEC3", 34962, True), "NORMAL": put(n.astype("<f4"), "VEC3", 34962), "TEXCOORD_0": put(uv.astype("<f4"), "VEC2", 34962),
              "TEXCOORD_1": put(uv2.astype("<f4"), "VEC2", 34962), "COLOR_0": put(c.astype("<f4"), "VEC4", 34962)}
        doc["meshes"].append({"name": f"lod{i}", "primitives": [{"attributes": at, "indices": put(f.astype("<u4").ravel(), "SCALAR", 34963), "material": 0}]})
        doc["nodes"].append({"name": f"lod{i}", "mesh": i})
    doc["buffers"] = [{"byteLength": len(blob)}]
    head = json.dumps(doc).encode()
    head += b" " * (-len(head) % 4)
    path.write_bytes(struct.pack("<4sII", b"glTF", 2, 28 + len(head) + len(blob)) + struct.pack("<II", len(head), 0x4E4F534A) + head + struct.pack("<II", len(blob), 0x004E4942) + bytes(blob))


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    path = OUT / "birds.json"
    doc = json.loads(path.read_text()) if path.exists() else {}
    for name in sys.argv[1:] or SPECIES:
        for flying in (False, True):
            bird = SPECIES[name]()
            if not flying and not bird.stands:
                continue
            made = [bird.make(flying, level) for level in range(len(DETAIL))]
            levels = [m.arrays() for m, _ in made]
            key = name + "_flying" * flying
            write(OUT / f"{key}.glb", levels)
            size = np.ptp(levels[0][0], axis=0)
            if not flying:
                p, uv = levels[0][0], levels[0][2]
                heads = p[uv[:, 0] == HEAD]
                tip = heads[heads[:, 2].argmin()]
            doc[key] = {**({} if flying else {"peck": pecking(made[0][1], np.array([-tip[2], tip[1]]))}), "triangles": [len(a[-1]) for a in levels], "size": [round(float(x), 3) for x in size],
                        "joints": {k: [round(float(v[0]), 4), round(float(v[2]), 4), round(float(-v[1]), 4)] for k, v in made[0][1].items()}}
            print(key, doc[key]["triangles"], doc[key]["size"], flush=True)
    if not sys.argv[1:]:
        levels = nest()
        write(OUT / "nest.glb", levels)
        doc["nest"] = {"triangles": [len(a[-1]) for a in levels], "size": [1.3, .4, 1.3], "joints": {}}
    path.write_text(json.dumps(doc, indent=1) + "\n")


if __name__ == "__main__":
    main()
