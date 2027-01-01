"""Island, masts, radars, weapons, catwalks, life rafts, nets and the small things of the carrier."""
import numpy as np

import shape as S
from meshes import Part, spin, unit
from structure import D, deck_z, face

UP = (0, 0, 1)


def prism(to, mat, ring, z0, z1, bevel=.06, top=None, grow=0.0):
    """a block over a ground plan (x, y), counterclockwise; grow: how much wider its top is"""
    r = np.asarray(ring, float)
    c = r.mean(0)

    def out(e):  # every side moved outwards by e
        a, b = np.roll(r, 1, 0), np.roll(r, -1, 0)
        n0, n1 = unit(r - a)[:, ::-1] * (1, -1), unit(b - r)[:, ::-1] * (1, -1)
        m = unit(n0 + n1)
        return r + m * (e / np.maximum(np.sum(m * n0, 1, keepdims=True), .4))
    L = [np.column_stack([out(e), np.full(len(r), z)]) for e, z in ((0, z0), (grow, z1 - bevel), (grow - bevel, z1))]
    to.loft(mat, L, (False, False))
    face(to, top or mat, L[-1], UP)
    face(to, mat, L[0], (0, 0, -1))
    return c


def rect(x0, x1, y0, y1, cut=0.0):
    if not cut:
        return [(x0, y0), (x1, y0), (x1, y1), (x0, y1)]
    return [(x0, y0), (x1, y0), (x1, y1 - cut), (x1 - cut, y1), (x0 + cut, y1), (x0, y1 - cut)]


def rail(to, pts, high=1.07, step=1.6, mat="cvn_gray", bars=3, chain=False):
    """posts and bars along points"""
    P = np.asarray(pts, float)
    for a, b in zip(P, P[1:]):
        long = np.linalg.norm(b - a)
        n = max(1, int(round(long / step)))
        for q in range(n + 1):
            c = a + (b - a) * q / n
            to.box(mat, c - (.022, .022, 0), c + (.022, .022, high))
        for h in np.linspace(high / bars, high, bars):
            to.tube(mat, [a + (0, 0, h), b + (0, 0, h)], .017, 4, False)


def platform(to, ring, z, thick=.12, rails=None, mat="cvn_gray"):
    """a landing with a rail; rails: which sides have one (all)"""
    prism(to, mat, ring, z - thick, z, .01, "cvn_walk")
    r = [np.array((*p, z)) for p in ring]
    for i in range(len(r)):
        if rails is None or i in rails:
            rail(to, [r[i], r[(i + 1) % len(r)]])


def windows(to, pts, z0, z1, pitch=1.15, lean=0.0, lit=False):
    """a band of window panes along a line (x, y), seen from its right hand side going along; lean: the top stands out"""
    P = np.asarray(pts, float)
    for a, b in zip(P, P[1:]):
        t = unit(b - a)
        n = np.array([t[1], -t[0]])
        long = np.linalg.norm(b - a)
        k = max(1, int(round(long / pitch)))
        for q in range(k):
            p, r = a + t * (long * q / k + .09), a + t * (long * (q + 1) / k - .09)
            G = np.array([[(*(p + n * .035), z0), (*(p + n * (.035 + lean)), z1)], [(*(r + n * .035), z0), (*(r + n * (.035 + lean)), z1)]])
            to.grid("cvn_glass", G, flip=False)
        for q in range(k + 1):
            c = a + t * long * q / k
            to.plate("cvn_gray", [(*(c - t * .05 + n * .03), z0 - .06), (*(c + t * .05 + n * .03), z0 - .06), (*(c + t * .05 + n * (.03 + lean)), z1 + .06), (*(c - t * .05 + n * (.03 + lean)), z1 + .06)], .10)
        for z, e in ((z0 - .08, 0), (z1 + .08, lean)):
            c = [(*(a + n * (.03 + e)), z), (*(b + n * (.03 + e)), z)]
            to.plate("cvn_gray", [(c[0][0], c[0][1], z - .05), (c[1][0], c[1][1], z - .05), (c[1][0], c[1][1], z + .05), (c[0][0], c[0][1], z + .05)], .14)


def dome(to, at, r, mat="cvn_white", foot=.3, n=32):
    """a radome on a short ring"""
    at = np.asarray(at, float)
    to.lathe("cvn_gray", at, UP, [(0, r * .62), (foot, r * .62)], n)
    a = np.linspace(-np.pi / 2 + .9, np.pi / 2, 14)
    to.lathe(mat, at + (0, 0, foot + r * np.sin(.9 + 0) * .78), UP, [(r * np.sin(q), max(r * np.cos(q), .001)) for q in a], n)


def whip(to, a, b, r=.045):
    a, b = np.asarray(a, float), np.asarray(b, float)
    d = unit(b - a)
    to.rod("cvn_white", a, a + d * .9, .11, 10)
    to.tube("cvn_white", [a + d * .9, b], [r, r * .4], 8)


def door(to, x, y, z, side):
    """in a wall that looks to port (-1) or starboard (1)"""
    to.box("cvn_gray_dark", (x - .05, y - .42, z), (x + .05, y + .42, z + 1.85), .03)
    to.box("cvn_gray", (x + side * .05, y - .30, z + .2), (x + side * .09, y + .30, z + 1.65), .02)


def ladder(to, x, y, z0, z1, n=(0, -1, 0)):
    n = unit(n)
    t = np.cross(n, UP)
    c = np.array([x, y, 0.0])
    for s in (-.22, .22):
        to.tube("cvn_gray", [c + t * s + (0, 0, z0), c + t * s + (0, 0, z1)], .022, 5, False)
    for z in np.arange(z0 + .2, z1, .32):
        to.tube("cvn_gray", [c - t * .22 + (0, 0, z), c + t * .22 + (0, 0, z)], .013, 4, False)


def clutter(to, seed, lo, hi, count, wall, biggest=.9):
    """boxes, vents, lamps and pipes on a wall: wall is the axis and side they stand out to, as ('x', 1)"""
    r = np.random.default_rng(seed)
    lo, hi = np.asarray(lo, float), np.asarray(hi, float)
    ax = 0 if wall[0] == 'x' else 1
    u = 1 - ax
    for _ in range(count):
        c = lo + (hi - lo) * r.random(3)
        w, h, d = r.uniform(.15, biggest), r.uniform(.15, biggest), r.uniform(.06, .32)
        a, b = c.copy(), c.copy()
        a[u], b[u], a[2], b[2] = c[u] - w / 2, c[u] + w / 2, c[2] - h / 2, c[2] + h / 2
        b[ax] = a[ax] + wall[1] * d
        to.box(r.choice(["cvn_gray", "cvn_gray", "cvn_gray_dark"]), a, b, .02)
    for _ in range(count // 3):  # pipes and cables upwards
        c = lo + (hi - lo) * r.random(3)
        c[ax] += wall[1] * .06
        top = min(hi[2], c[2] + r.uniform(1.5, 6))
        to.tube("cvn_gray", [c, (c[0], c[1], top)], r.uniform(.03, .07), 6, False)


# ---------------------------------------------------------------------------------------------------- island
def island(to):
    h = lambda z: D + z  # noqa: E731
    trunk = rect(27.0, 35.5, -67, -43)
    prism(to, "cvn_gray", trunk, h(-.05), h(9.1))
    levels = [(9.0, 11.9, (25.9, 36.6, -69.2, -40.6)), (11.9, 14.4, (25.5, 37.0, -69.7, -39.9)), (14.4, 16.6, (25.2, 37.2, -70.2, -39.2))]
    for z0, z1, (x0, x1, y0, y1) in levels:
        ring = rect(x0, x1, y0, y1, 2.2)
        prism(to, "cvn_gray", ring, h(z0), h(z1), .05, "cvn_walk")
        front = [(x1, y1 - 9.5), (x1, y1 - 2.2), (x1 - 2.2, y1), (x0 + 2.2, y1), (x0, y1 - 2.2), (x0, y1 - 9.5)]
        windows(to, front, h(z0 + 1.0), h(z0 + 1.95), 1.1, .10)
        # a walkway round the front under the windows
        w = [(x1 + 1.0, y1 - 11), (x1 + 1.0, y1 - 1.9), (x1 - 1.9, y1 + 1.0), (x0 + 1.9, y1 + 1.0), (x0 - 1.0, y1 - 1.9), (x0 - 1.0, y1 - 11)]
        inner = [(x0 + .05, y1 - 11), (x0 + .05, y1 - 2.2), (x0 + 2.2, y1 - .05), (x1 - 2.2, y1 - .05), (x1 - .05, y1 - 2.2), (x1 - .05, y1 - 11)]
        face(to, "cvn_walk", [(*p, h(z0)) for p in w + inner], UP)
        face(to, "cvn_gray", [(*p, h(z0) - .12) for p in w + inner], (0, 0, -1))
        for a, b in zip(w, w[1:]):
            to.grid("cvn_gray", [[(*a, h(z0) - .12), (*a, h(z0))], [(*b, h(z0) - .12), (*b, h(z0))]])
        rail(to, [(*p, h(z0)) for p in w])
        for a in w:
            to.plate("cvn_gray", [(a[0], a[1], h(z0) - .12), ((a[0] + 31) / 2 + (a[0] - 31) * .28, a[1] - .6, h(z0) - .12), ((a[0] + 31) / 2 + (a[0] - 31) * .28, a[1] - .6, h(z0) - 1.1)], .07)
    # flag bridge: a balcony ahead of the trunk
    prism(to, "cvn_gray", rect(27.3, 35.2, -43, -40.4, 1.2), h(4.7), h(7.3), .05, "cvn_walk", grow=.25)
    windows(to, [(35.35, -42.9), (35.35, -41.55), (34.1, -40.28), (28.4, -40.28), (27.15, -41.55), (27.15, -42.9)], h(5.7), h(6.6), 1.0, .08)
    platform(to, [(26.2, -47), (27, -47), (27, -41.2), (28.3, -39.6), (34.2, -39.6), (35.5, -41.2), (36.3, -41.2), (34.6, -38.7), (27.9, -38.7), (26.2, -40.8)], h(4.6), rails=(7, 8, 9, 0))
    for x in (28.2, 31.2, 34.2):
        to.plate("cvn_gray", [(x, -43, h(4.5)), (x, -38.9, h(4.5)), (x, -43, h(2.2))], .09)
    # a control room that juts out to starboard at the after end
    prism(to, "cvn_gray", rect(36.8, 39.7, -69.0, -61.5, .0), h(12.9), h(15.9), .05, "cvn_walk", grow=.15)
    windows(to, [(37.3, -69.15), (39.8, -69.15), (39.8, -61.35), (37.3, -61.35)], h(14.0), h(15.2), 1.0, .14)
    platform(to, rect(36.6, 40.6, -70, -60.5), h(16.6), .14, rails=(0, 1, 2))
    for y in (-68, -65.2, -62.4):
        to.plate("cvn_gray", [(36.9, y, h(12.9)), (39.5, y, h(12.9)), (36.9, y, h(10.7))], .1)
    # galleries along both sides, bulwarks with angled tops, as on the real one
    for side, x in ((-1, 25.9), (1, 36.6)):
        for z, y0, y1, w in ((9.0, -69, -51.8, 1.25), (12.0, -61.5, -51.5, 1.05) if side < 0 else (12.0, -69, -51, 1.2)):
            a, b = x, x + side * w
            r = rect(min(a, b), max(a, b), y0, y1)
            prism(to, "cvn_gray", r, h(z - .15), h(z), .01, "cvn_walk")
            to.grid("cvn_gray", [[(b, y0, h(z)), (b + side * .18, y0, h(z + 1.0))], [(b, y1, h(z)), (b + side * .18, y1, h(z + 1.0))]], flip=side < 0)
            to.grid("cvn_gray", [[(b, y0, h(z)), (b + side * .18, y0, h(z + 1.0))], [(b, y1, h(z)), (b + side * .18, y1, h(z + 1.0))]], flip=side > 0)
            for y in np.arange(y0 + 1, y1, 2.6):
                to.plate("cvn_gray", [(a, y, h(z - .15)), (b, y, h(z - .15)), (a, y, h(z - 1.3))], .08)
    # aft: platforms with ladders between them
    for z, w in ((2.9, 1.8), (6.0, 2.3), (9.0, 2.4), (12.0, 1.6)):
        y1 = -67 if z < 9 else -69.3
        platform(to, rect(28.0, 35.0, y1 - w, y1), h(z), rails=(0, 1, 3))
        ladder(to, 29 + (z % 2) * 4, y1 - .25, h(z - 3.0), h(z + .9))
    for z in (.1, 3.0, 6.1, 9.1):
        to.box("cvn_gray_dark", (31, -67.05 - (2.25 if z > 9 else 0), h(z)), (31.85, -66.9 - (2.25 if z > 9 else 0), h(z + 1.85)), .03)
    for y, z in ((-62, .15), (-49.5, .15), (-46, .15), (-64.3, 3.2), (-45.5, 7.1)):
        door(to, 27.0, y, h(z), -1)
        door(to, 35.5, y + 1, h(z), 1)
    clutter(to, 1, (27.0, -66.5, h(.8)), (27.0, -59.5, h(8.3)), 30, ('x', -1))
    clutter(to, 2, (27.0, -50.3, h(.8)), (27.0, -43.5, h(4.1)), 22, ('x', -1))
    clutter(to, 3, (35.5, -66.5, h(.8)), (35.5, -60, h(8.3)), 30, ('x', 1))
    clutter(to, 4, (35.5, -50.0, h(.8)), (35.5, -43.5, h(8.3)), 30, ('x', 1))
    clutter(to, 5, (27.6, -67.0, h(.8)), (34.9, -67.0, h(8.6)), 24, ('y', -1))
    clutter(to, 6, (27.6, -43.0, h(.6)), (34.9, -43.0, h(4.0)), 18, ('y', 1))
    clutter(to, 7, (25.9, -68.8, h(9.4)), (25.9, -51.5, h(11.6)), 26, ('x', -1), .7)
    clutter(to, 8, (25.5, -60.5, h(12.2)), (25.5, -50.5, h(14.1)), 18, ('x', -1), .6)
    clutter(to, 9, (36.6, -68.8, h(9.4)), (36.6, -51.5, h(11.6)), 26, ('x', 1), .7)
    clutter(to, 10, (37.0, -69, h(12.2)), (37.0, -50.5, h(14.1)), 22, ('x', 1), .6)
    clutter(to, 11, (25.9, -69.2, h(9.3)), (36.2, -69.2, h(11.6)), 20, ('y', -1), .7)
    clutter(to, 12, (25.9, -70.2, h(12.2)), (36.2, -70.2, h(16.2)), 30, ('y', -1), .8)
    for side, x in ((-1, 26.975), (1, 35.525)):  # the ship's number
        y0, y1, z0, z1 = -58.6, -51.4, h(1.3), h(7.5)
        G = np.array([[(x + side * .02, y0, z0), (x + side * .02, y0, z1)], [(x + side * .02, y1, z0), (x + side * .02, y1, z1)]])
        uv = np.array([[(0, 1), (0, 0)], [(1, 1), (1, 0)]], float)
        if side < 0:
            uv[..., 0] = 1 - uv[..., 0]
        to.grid("cvn_number", G, uv=uv, flip=side < 0)
        to.box("cvn_gray_dark", (x, -51.0, h(3.6)), (x + side * .07, -47.6, h(6.0)), .03)  # boards: battle stars and ribbons
        for q, c in enumerate(("cvn_yellow", "cvn_rescue", "cvn_white", "cvn_blue", "cvn_yellow", "cvn_rescue")):
            to.box(c, (x + side * .06, -50.8 + .5 * q, h(3.8)), (x + side * .09, -50.4 + .5 * q, h(5.8)))
    roof(to)


def roof(to):
    z = D + 16.6
    rail(to, [(25.4, -70, z), (25.4, -41.6, z), (27.5, -39.5, z), (34.9, -39.5, z), (37.0, -41.6, z), (37.0, -70, z), (25.4, -70, z)])
    # signal bridge: a wide open front with shade
    platform(to, [(24.2, -47.5), (38.2, -47.5), (38.2, -40.8), (35.6, -37.9), (26.8, -37.9), (24.2, -40.8)], z + .35, .16)
    prism(to, "cvn_gray", rect(28.3, 34.6, -66.8, -56.2), z, z + 2.5, .05, "cvn_walk")
    prism(to, "cvn_gray", rect(26.4, 29.4, -51, -48), z, z + 2.0, .05)
    prism(to, "cvn_gray", rect(33.0, 36.3, -49.2, -44.5), z, z + 1.9, .05)
    dome(to, (29.2, -45.4, z + .2), 1.95, foot=.5)
    dome(to, (35.2, -52.4, z), .8, foot=1.2)
    dome(to, (26.9, -55.6, z), .7, foot=1.3)
    for x, y, h, r in ((26.5, -64.5, 4.6, 1.15), (26.7, -67.6, 3.7, 1.05), (36.0, -65.4, 3.9, 1.0), (36.0, -68.3, 3.1, .95)):  # satellite communication
        to.rod("cvn_gray", (x, y, z), (x, y, z + h - r * .8), .34, 12)
        to.lathe("cvn_gray", (x, y, z + h - r), UP, [(0, .4), (.3, r * .8), (.45, r * .8)], 20)
        dome(to, (x, y, z + h - r * .8), r, foot=.1, n=26)
    clutter(to, 20, (28.3, -66, z + .2), (28.3, -57, z + 2.3), 16, ('x', -1), .7)
    clutter(to, 21, (34.6, -66, z + .2), (34.6, -57, z + 2.3), 16, ('x', 1), .7)
    r = np.random.default_rng(8)
    for _ in range(46):
        x, y = r.uniform(25.9, 36.5), r.uniform(-69.5, -41)
        if 28 < x < 35 and y < -51:
            continue
        w = r.uniform(.25, .8, 3)
        to.box(r.choice(["cvn_gray", "cvn_white", "cvn_gray_dark"], p=[.7, .15, .15]), (x, y, z), (x + w[0], y + w[1], z + w[2] * 1.3), .03)
    for x, y, h in ((25.6, -41.5, 5.5), (36.8, -41.5, 5.5), (25.5, -60, 7), (36.9, -58, 7), (36.9, -47, 4), (30, -69.9, 6)):
        whip(to, (x, y, z), (x, y, z + h))
    for s, x in ((-1, 25.3), (1, 37.1)):  # signal lamps, pelorus stands
        for y in (-46.5, -43):
            to.rod("cvn_gray", (x, y, z + .35), (x, y, z + 1.5), .07, 8)
            to.lathe("cvn_gray", (x - s * .25, y, z + 1.75), (s, 0, 0), [(0, .18), (.1, .26), (.5, .28)], 16)
            to.lathe("cvn_lamp", (x + s * .25, y, z + 1.75), (s, 0, 0), [(0, .25), (.02, .24)], 16)


def yard(to, c, z, half, deep, seed, arms=2.0):
    """a cross platform of the mast with rails, struts and aerials"""
    x, y = c
    ring = [(x - half, y - deep * .35), (x - 1.6, y - deep * .5), (x + 1.6, y - deep * .5), (x + half, y - deep * .35), (x + half, y + deep * .35), (x + 1.6, y + deep * .5), (x - 1.6, y + deep * .5), (x - half, y + deep * .35)]
    platform(to, ring, z, .16)
    for s in (-1, 1):
        for q in (-.3, .3):
            to.tube("cvn_gray", [(x + s * half * .72, y + deep * q, z - .16), (x + s * 1.0, y + deep * q * .6, z - arms * 1.5)], .11, 8, False)
        for k in range(3):
            to.tube("cvn_gray", [(x + s * half * (.3 + .2 * k), y - deep * .3, z - .1), (x + s * half * (.3 + .2 * k), y + deep * .3, z - .1)], .09, 6, False)
    r = np.random.default_rng(seed)
    for k in range(13):
        s = np.linspace(-1, 1, 13)[k]
        if abs(s) < .25:
            continue
        p = np.array([x + s * (half - .15), y + r.choice([-1, 1]) * deep * .33, z])
        kind = r.integers(0, 4)
        if kind == 0:
            to.rod("cvn_white", p, p + (0, 0, r.uniform(1.2, 2.6)), .05, 8)
        elif kind == 1:
            to.lathe("cvn_white", p, UP, [(0, .12), (.5, .2), (.8, .2), (.95, .08)], 12)
        elif kind == 2:
            to.rod("cvn_gray", p, p - (0, 0, r.uniform(.8, 1.6)), .05, 8)
            to.lathe("cvn_white", p - (0, 0, 1.5), UP, [(0, .1), (.1, .19), (.5, .19), (.6, .1)], 12)
        else:
            to.box("cvn_gray", p - (.22, .22, 0), p + (.22, .22, .75), .04)
            to.rod("cvn_white", p + (0, 0, .7), p + (0, 0, 1.6), .035, 6)


def mainmast(to):
    c = (33.0, -61.0)
    z = D + 16.6

    def column(z0, z1, w0, w1, d0, d1):
        rings = []
        for h, w, d in ((z0, w0, d0), (z1, w1, d1)):
            e = min(w, d) * .28
            rings.append([(c[0] + a, c[1] + b, h) for a, b in ((-w, -d + e), (-w + e, -d), (w - e, -d), (w, -d + e), (w, d - e), (w - e, d), (-w + e, d), (-w, d - e))])
        to.loft("cvn_gray", rings)
    column(z, z + 10.4, 1.75, 1.35, 1.9, 1.45)
    column(z + 10.4, z + 16.2, 1.30, 1.0, 1.35, 1.05)
    column(z + 16.2, z + 20.8, .95, .72, 1.0, .75)
    for h, half, deep, seed in ((10.0, 7.9, 3.0, 41), (16.0, 6.9, 2.7, 42), (20.7, 6.75, 2.9, 43)):
        yard(to, c, z + h, half, deep, seed)
    for h in (4.2, 7.2, 13.2):  # small landings with boxes
        platform(to, rect(c[0] - 2.5, c[0] + 2.5, c[1] - 2.6, c[1] + 1.9), z + h, .1)
        clutter(to, int(h * 10), (c[0] - 1.7, c[1] - 1.5, z + h + .2), (c[0] - 1.7, c[1] + 1.5, z + h + 2), 10, ('x', -1), .7)
        clutter(to, int(h * 10) + 1, (c[0] - 1.5, c[1] - 1.7, z + h + .2), (c[0] + 1.5, c[1] - 1.7, z + h + 2), 10, ('y', -1), .7)
    ladder(to, c[0], c[1] - 2.0, z + .1, z + 10)
    ladder(to, c[0], c[1] - 1.45, z + 10, z + 20.7)
    # top: the landing aid's drum, topmast with lights and wind vanes
    t = z + 20.7
    to.rod("cvn_gray", (c[0] - .2, c[1], t), (c[0] - .2, c[1], t + 1.1), .45, 14)
    to.lathe("cvn_white", (c[0] - .2, c[1], t + 1.1), UP, [(0, .9), (.08, .98), (1.75, .98), (1.9, .85)], 32)
    p = np.array([c[0] + 2.7, c[1] + .2, t])
    to.rod("cvn_gray", p, p + (.15, 0, 3.2), .2, 12)
    to.rod("cvn_gray", p + (.15, 0, 3.2), p + (.2, 0, 5.1), .09, 10)
    for h, r in ((2.1, .75), (3.2, .65), (4.5, .4)):
        to.lathe("cvn_gray", p + (.12, 0, h), UP, [(0, .25), (.12, r), (.2, r)], 14)
    for a in np.arange(6) * np.pi / 3:
        q = p + (.12 + .65 * np.cos(a), .65 * np.sin(a), 3.4)
        to.lathe("cvn_lamp_red", q, UP, [(0, .06), (.16, .06)], 8)
    to.rod("cvn_gray", p + (.2, -.5, 5.0), p + (.2, .5, 5.0), .03, 6)
    for s in (-1, 1):  # halyards down to the signal bridge, stays
        for k, q in enumerate((.9, .7, .5)):
            to.tube("cvn_black", [(c[0] + s * 7.6 * q, c[1] + .9, z + 9.9), (c[0] + s * (4.6 - k * .5), -49.5 - k, z + .6)], .012, 3, False)
        to.tube("cvn_black", [(c[0] + s * 6.3, c[1] + .8, z + 20.5), (c[0] + s * 3.8, -42.0, z + .5)], .014, 3, False)
    # the flag at the gaff
    a = np.array([c[0] - .2, c[1] - 1.6, z + 18.9])
    to.rod("cvn_gray", a, a + (0, -2.6, 1.5), .05, 8)
    u, v = np.meshgrid(np.linspace(0, 1, 15), np.linspace(0, 1, 8), indexing='ij')
    F = np.stack([a[0] + .22 * np.sin(u * 9 + v) * u, a[1] - 2.3 - u * 3.6, a[2] + .9 - v * 1.9 - .35 * u * u + .06 * np.sin(u * 11)], -1)
    to.grid("cvn_flag", F, uv=np.stack([u, v], -1))


def aftmast(to):
    c, z = (33.5, -78.5), D
    for z0, z1, w0, w1 in ((0, 17.4, 1.9, 1.15),):
        e = .5
        rings = [[(c[0] + a * w, c[1] + b * w, z + h) for a, b in ((-1, -1 + e), (-1 + e, -1), (1 - e, -1), (1, -1 + e), (1, 1 - e), (1 - e, 1), (-1 + e, 1), (-1, 1 - e))] for h, w in ((z0, w0), (z1, w1))]
        to.loft("cvn_gray", rings)
    yard(to, c, z + 17.5, 4.3, 3.6, 51, 1.6)
    platform(to, rect(c[0] - 2.1, c[0] + 2.1, c[1] - 6.3, c[1] - 1.2), z + 9.2)
    for s in (-1, 1):
        to.tube("cvn_gray", [(c[0] + s * 1.8, c[1] - 6.1, z + 9.05), (c[0] + s * 1.1, c[1] - 1.6, z + 5.6)], .14, 8)
    dome(to, (c[0], c[1] - 4.0, z + 9.2), 2.15, foot=.5, n=40)
    platform(to, rect(c[0] - 2.8, c[0] + 2.4, c[1] - 2.4, c[1] + 2.2), z + 13.2, .1)
    platform(to, rect(c[0] - 2.9, c[0] + 2.6, c[1] - 2.4, c[1] + 2.6), z + 4.3, .1)
    for seed, z0, z1, x in ((61, .6, 4, 1.85), (62, 4.6, 9, 1.65), (63, 9.4, 13, 1.45)):
        clutter(to, seed, (c[0] - x, c[1] - 1, z + z0), (c[0] - x, c[1] + 1, z + z1), 14, ('x', -1), .8)
        clutter(to, seed + 10, (c[0] + x, c[1] - 1, z + z0), (c[0] + x, c[1] + 1, z + z1), 14, ('x', 1), .8)
    ladder(to, c[0], c[1] + 1.95, z, z + 17.4, (0, 1, 0))
    whip(to, (c[0] - 4.1, c[1] - 1, z + 17.5), (c[0] - 4.1, c[1] - 1, z + 22))
    whip(to, (c[0] + 4.1, c[1] - 1, z + 17.5), (c[0] + 4.1, c[1] - 1, z + 23))
    to.rod("cvn_gray", (*c, z + 17.5), (*c, z + 20.0), .55, 16)
    prism(to, "cvn_gray", rect(31, 36, -84.5, -76), z - .05, z + 2.4, .05, "cvn_walk")


def radars():
    out = []
    z = D + 16.6
    # SPS-48E: a flat array on a slanted frame
    o = np.array([29.9, -53.3, z + 4.3])
    p = Part("Radar_SPS48", o)
    t = np.radians(18)
    f = np.array([0, np.cos(t), np.sin(t)])           # where it looks: ahead and up
    u = np.array([1.0, 0, 0])
    v = np.cross(u, f)
    c = o + (0, .55, 2.65)
    at = lambda a, b, d: c + u * a + v * b + f * d  # noqa: E731
    m = np.stack([u, f, v], 1)
    p.box("cvn_gray_dark", (-2.15, -.30, -2.55), (2.15, .05, 2.55), .05, m, c)
    for q in np.linspace(-2.4, 2.4, 33):
        p.box("cvn_gray", (-2.1, .05, q - .035), (2.1, .13, q + .035), 0, m, c)
    for q in np.linspace(-2.15, 2.15, 9):
        p.box("cvn_gray", (q - .03, -.75, -2.4), (q + .03, -.28, 2.4), 0, m, c)
    for q in (-2.0, -.7, .7, 2.0):
        p.tube("cvn_gray", [at(-1.9, q, -.75), at(1.9, q, -.75)], .07, 8)
    p.box("cvn_gray", (-.8, -1.5, -1.9), (.8, -.6, -.4), .1, m, c)
    p.rod("cvn_gray", o, o + (0, 0, 1.1), .62, 18)
    for s in (-1, 1):
        p.tube("cvn_gray", [o + (s * .5, 0, .6), at(s * 1.3, .4, -.7)], .13, 8)
    out.append(p)
    # SPS-49: a bowl of open lattice
    o = np.array([33.5, -78.5, D + 20.0])
    p = Part("Radar_SPS49", o)
    a, b = np.meshgrid(np.linspace(-3.65, 3.65, 19), np.linspace(-1.75, 1.75, 9), indexing='ij')
    G = np.stack([o[0] + a, o[1] + .6 + .075 * a * a + .11 * b * b - .9, o[2] + 2.6 + b], -1)
    uv = np.stack([(a + 3.65) / 3.5, (1.75 - b) / 3.5], -1)
    p.grid("cvn_lattice", G, uv=uv)
    for k in range(0, 9, 2):
        p.tube("cvn_gray", G[:, k], .035, 5, False)
    for k in range(0, 19, 3):
        p.tube("cvn_gray", G[k], .035, 5, False)
        p.tube("cvn_gray", [G[k, 4], o + (a[k, 0] * .45, -1.0, 1.5)], .035, 5, False)
    p.tube("cvn_gray", [o + (-1.9, -1.0, 1.5), o + (1.9, -1.0, 1.5)], .09, 8)
    p.rod("cvn_gray", o, o + (0, 0, 1.3), .5, 16)
    p.box("cvn_gray", o + (-.5, -1.1, .9), o + (.5, .5, 1.6), .06)
    for s in (-.5, .5):
        p.tube("cvn_gray", [o + (s, -.2, 1.0), o + (s * .5, 2.9, 2.1)], .06, 6)
    p.box("cvn_gray", o + (-.45, 2.7, 1.95), o + (.45, 3.1, 2.5), .05)
    out.append(p)
    # a navigation radar's bar on the mast
    o = np.array([30.9, -59.6, z + 7.3])
    p = Part("Radar_Navigation", o)
    p.rod("cvn_gray", o, o + (0, 0, .55), .18, 12)
    p.box("cvn_white", o + (-1.5, -.14, .5), o + (1.5, .14, .82), .06)
    out.append(p)
    return out


# ---------------------------------------------------------------------------------------------------- weapons
def shelf(to, side, y0, y1, out, z, deep, rails=True):
    """a sponson: a shelf that stands out from the side, hollow underneath"""
    ys = np.linspace(y0, y1, 15)
    t = np.linspace(-1, 1, 15)
    top, low = [], []
    for y, q in zip(ys, t):
        e = max(abs(S.edge(side, y)), float(S.hull(y, z)) if y < 88 else 0)
        w = e + out * (1 - abs(q) ** 3.5)
        top.append((side * w, y, z))
        low.append((side * (float(S.hull(y, max(z - deep, 0))) - .2), y, z - deep))
    top, low = np.array(top), np.array(low)
    inner = top.copy()
    inner[:, 0] = side * np.array([min(abs(S.edge(side, y)), float(S.hull(y, z))) - 1.2 for y in ys])
    face(to, "cvn_walk", np.concatenate([top, inner[::-1]]), UP)
    mid = top.copy()
    mid[:, 2] -= .5
    to.grid("cvn_hull", np.stack([mid, top]).transpose(1, 0, 2), uv=_huv(np.stack([mid, top]).transpose(1, 0, 2), side), flip=side < 0)
    G = np.stack([low + (mid - low) * k ** 1.0 - np.array([side * 1.2, 0, 0]) * np.sin(k * np.pi) for k in np.linspace(0, 1, 7)], 1)
    to.grid("cvn_hull", G, uv=_huv(G, side), flip=side < 0)
    if rails:
        rail(to, top, step=2.2)
    return top


def _huv(G, side):
    import paint
    return paint.hull_uv(G[..., 1], G[..., 2], side)


def sea_sparrow(name, at, yaw):
    """Mk 29: eight cells on a pedestal"""
    at = np.array(at, float)
    p = Part(name, at)
    p.rod("cvn_gray", at, at + (0, 0, 1.0), .75, 20)
    for s in (-1, 1):
        p.box("cvn_gray", at + (s * .28 - .14, -.6, .9), at + (s * .28 + .14, .6, 2.1), .05)
        for c in range(4):
            a = at + (s * (.55 + .55 * (c % 2)) + s * .1, 0, 1.45 + .62 * (c // 2))
            p.box("cvn_white", a + (-.26, -1.85, -.28), a + (.26, 1.85, .28), .04)
            p.box("cvn_gray_dark", a + (-.21, 1.82, -.23), a + (.21, 1.88, .23), .02)
    m = spin(UP, yaw)
    for t in range(len(p.tris)):
        k, pos, nor, uv = p.tris[t]
        p.tris[t] = (k, (pos - at) @ m.T + at, nor @ m.T, uv)
    return p


def ram(name, at, yaw):
    at = np.array(at, float)
    p = Part(name, at)
    p.rod("cvn_gray", at, at + (0, 0, .9), .65, 20)
    for s in (-1, 1):
        p.box("cvn_gray", at + (s * .95 - .1, -.5, .8), at + (s * .95 + .1, .5, 2.3), .05)
    p.box("cvn_gray", at + (-1.0, -.5, .8), at + (1.0, .5, 1.0), .05)
    p.box("cvn_gray", at + (-.82, -1.4, 1.2), at + (.82, 1.4, 2.6), .06)
    for a in range(5):
        for b in range(4):
            p.lathe("cvn_gray_dark", at + (-.6 + a * .3, 1.4, 1.42 + b * .3), (0, 1, 0), [(0, .11), (.03, .11)], 10)
    m = spin(UP, yaw)
    for t in range(len(p.tris)):
        k, pos, nor, uv = p.tris[t]
        p.tris[t] = (k, (pos - at) @ m.T + at, nor @ m.T, uv)
    return p


def ciws(name, at, yaw):
    """Mk 15: a white drum and dome over a six-barrelled gun"""
    at = np.array(at, float)
    p = Part(name, at)
    p.lathe("cvn_gray", at, UP, [(0, 1.15), (.5, 1.15), (.6, .9), (.8, .9)], 24)
    for s in (-1, 1):
        p.box("cvn_white", at + (s * .62 - .14, -.7, .8), at + (s * .62 + .14, .55, 2.5), .06)
    p.box("cvn_white", at + (-.5, -.9, 1.3), at + (.5, .4, 2.3), .08)
    p.lathe("cvn_gray_dark", at + (0, -.3, 1.15), (0, 0, 1), [(0, .52), (.5, .52)], 20)
    a = np.linspace(0, np.pi / 2, 8)
    p.lathe("cvn_white", at + (0, -.1, 2.35), UP, [(0, .62), (1.55, .62)] + [(1.55 + .62 * np.sin(q), max(.62 * np.cos(q), .001)) for q in a[1:]], 28)
    for q in range(6):
        d = np.array([.07 * np.cos(q * np.pi / 3), 0, .07 * np.sin(q * np.pi / 3)])
        p.rod("cvn_steel", at + d + (0, .3, 1.85), at + d + (0, 2.0, 1.85), .025, 6)
    for y in (1.0, 1.7):
        p.lathe("cvn_steel", at + (0, y, 1.85), (0, 1, 0), [(0, .12), (.06, .12)], 12)
    m = spin(UP, yaw)
    for t in range(len(p.tris)):
        k, pos, nor, uv = p.tris[t]
        p.tris[t] = (k, (pos - at) @ m.T + at, nor @ m.T, uv)
    return p


def weapons(to):
    zf = D - 3.2
    shelf(to, -1, 92, 112, 3.6, zf, 6.0)
    shelf(to, 1, 88, 106, 4.0, zf, 6.0)
    shelf(to, -1, -158, -139, 5.3, D - 4.0, 5.2)
    shelf(to, 1, -157, -144, 2.5, D - 4.0, 5.2)
    shelf(to, -1, -165 + 3.4, -150, 2.6, 7.4, 3.6)
    shelf(to, 1, -165 + 3.4, -150, 2.6, 7.4, 3.6)
    shelf(to, -1, -136, -124, 9.5, D - 4.4, 5.0)
    dome(to, (-24.8, -129.5, D - 4.4), 2.6, foot=.6, n=40)
    shelf(to, -1, 88.5, 91.9, 2.2, D - 3.4, 3)
    dome(to, (-20.3, 90.3, D - 3.4), 1.25)
    out = [sea_sparrow("Launcher_1", (20.6, 99.5, zf), -.9), sea_sparrow("Launcher_2", (-22.9, -148.5, D - 4.0), 2.2),
           ram("Launcher_3", (-20.2, 104, zf), .9), ram("Launcher_4", (26.5, -150.5, D - 4.0), -2.4),
           ciws("Turret_1", (-19.3, -156.5, 7.4), 2.6), ciws("Turret_2", (19.3, -156.5, 7.4), -2.6), ciws("Turret_3", (20.3, 92.6, zf), -1.2)]
    for x, y, z in ((-20.5, -144.2, D - 4), (-23.4, -144.0, D - 4), (18.6, 103.4, zf)):  # the radars that guide the missiles
        to.rod("cvn_gray", (x, y, z), (x, y, z + 1.3), .2, 10)
        for s in (-.42, .42):
            to.lathe("cvn_white", (x + s, y, z + 1.7), (-1 if x < 0 else 1, 0, .1), [(0, .1), (.06, .5), (.35, .55), (.5, .3)], 18)
    return out


# ---------------------------------------------------------------------------------------------------- along the edge
def _path(side, y0, y1, out, step=2.0):
    """(x, y) along the deck's edge, moved out from it"""
    pts = [p for p in (S.PORT if side < 0 else S.STARBOARD) if y0 + .2 < p[0] < y1 - .2]
    marks = np.array(sorted([y0, y1] + [p[0] for p in pts]))
    P = np.array([(S.edge(side, y), y) for y in marks])
    fine = [P[0]]
    for a, b in zip(P, P[1:]):
        n = max(1, int(np.ceil(np.linalg.norm(b - a) / step)))
        fine += [a + (b - a) * q / n for q in range(1, n + 1)]
    P = np.array(fine)
    t = unit(np.gradient(P, axis=0))
    n = t[:, ::-1] * (1, -1) * side
    return P + n * out, n


WALKS = [(-1, -126.0 - 35, -128.0), (-1, -95.5, 60.5), (-1, 63, 87), (-1, 92, 162), (1, -158, -113), (1, -84.3, -35), (1, -6, 11.5), (1, 40, 64.5), (1, 66.5, 87), (1, 90, 162)]


def catwalks(to):
    r = np.random.default_rng(12)
    for side, y0, y1 in WALKS:
        P, n = _path(side, y0, y1, 0.0)
        Q = P + n * 1.25
        z = np.minimum(deck_z(P[:, 0], P[:, 1]), D) - 1.75
        a, b = np.column_stack([P - n * .25, z]), np.column_stack([Q, z])
        G = np.stack([a, b], 1)
        to.grid("cvn_grate", G, flip=side < 0)
        to.grid("cvn_gray_dark", G - (0, 0, .07), flip=side > 0)
        e = np.stack([b - (0, 0, .2), b + (0, 0, .12)], 1)
        to.grid("cvn_gray", e, flip=side < 0)
        to.grid("cvn_gray", e - np.column_stack([n * .03, 0 * z])[:, None], flip=side > 0)
        rail(to, b[::1] if len(b) < 3 else np.concatenate([b[:-1:2], b[-1:]]), 1.05, 2.2)
        for k in range(0, len(P), 2):  # brackets, and boxes, hoses and reels on the inner wall
            to.plate("cvn_gray", [a[k] - (0, 0, .07), b[k] - (0, 0, .07), a[k] - (0, 0, 1.0)], .07)
        for k in range(len(P) - 1):
            if r.random() < .55:
                w, h = r.uniform(.25, .7), r.uniform(.3, 1.1)
                c = a[k] + (a[k + 1] - a[k]) * r.random()
                m = np.stack([np.r_[n[k], 0], np.r_[-n[k][1], n[k][0], 0], (0, 0, 1.0)], 1)
                to.box(r.choice(["cvn_gray", "cvn_gray_dark", "cvn_rescue", "cvn_white"], p=[.6, .25, .08, .07]), (.0, -w, .1), (.35, w, .1 + h), .03, m, c)
        for k in range(1, len(P), 5):  # hoses of fuel and fire water under the edge
            to.lathe("cvn_gray_dark", np.r_[P[k] + n[k] * .05, z[k] + .9], np.r_[n[k], 0], [(0, .32), (.2, .32)], 14)
        pipe = np.column_stack([P + n * .02, z + 1.38])
        for d, rr in ((0, .07), (.17, .05)):
            to.tube("cvn_gray", pipe - (0, 0, d), rr, 6, False)


RAFTS = [(-1, -92, -52), (-1, -43, -29), (-1, -19, 10), (-1, 14, 33), (-1, 114, 128), (1, -149, -130), (1, -82, -38), (1, 43, 61), (1, 112, 126), (-1, -158, -146)]


def rafts(to):
    """white canisters in two rows outside the catwalks"""
    a = np.array([0, .03, .12, .2, .62, .7, .76, .84, 1.26, 1.34, 1.43, 1.46])
    b = np.array([.05, .24, .31, .33, .33, .345, .345, .33, .33, .31, .24, .05])
    for side, y0, y1 in RAFTS:
        for y in np.arange(y0, y1 - 1.6, 1.62):
            if int((y - y0) / 1.62) % 9 == 8:
                continue
            p, q = np.array([S.edge(side, y), y]), np.array([S.edge(side, y + 1.5), y + 1.5])
            t = unit(q - p)
            n = np.array([t[1], -t[0]]) * side
            for h, out in ((-1.25, 1.72), (-1.98, 1.72)):
                c = np.r_[p + n * out, D + h]
                to.lathe("cvn_raft", c, np.r_[t, 0], list(zip(a, b)), 12, False)
                for k in (.3, 1.15):
                    to.box("cvn_gray", (-.28, k - .04, -.40), (.34, k + .04, -.33), 0, np.stack([np.r_[n, 0], np.r_[t, 0], (0, 0, 1.0)], 1), c)


def nets(to):
    """safety nets along the bow and stern, slanting out"""
    for side, y0, y1 in ((-1, 92, 163), (1, 90, 163), (-1, -160, -129), (1, -156, -114), (-1, -95, -20)):
        P, n = _path(side, y0, y1, 0.0, 2.4)
        a, b = np.column_stack([P, np.full(len(P), D - .28)]), np.column_stack([P + n * 1.2, np.full(len(P), D - .05)])
        u = np.r_[0, np.cumsum(np.linalg.norm(np.diff(P, axis=0), axis=1))] / 1.2
        uv = np.stack([np.stack([u, 0 * u], -1), np.stack([u, 0 * u + 1], -1)], 1)
        to.grid("cvn_net", np.stack([a, b], 1), uv=uv)
        to.tube("cvn_gray", b, .03, 5, False)
        for k in range(len(P)):
            to.tube("cvn_gray", [a[k], b[k]], .03, 5, False)


def aerials(to):
    """whips that lie out to the side while aircraft fly, on hinged feet"""
    for side, ys in ((-1, (-88, -46, 2, 36, 122)), (1, (-118, -138, 52, 118, 142))):
        for y in ys:
            p, n = _path(side, y, y + 1, 1.3)
            a = np.r_[p[0], D - 1.3]
            to.box("cvn_gray", a - (.3, .3, .5), a + (.3, .3, .1), .04)
            whip(to, a, a + np.r_[n[0] * 9.3, -3.2], .07)


def landing_aids(to):
    """the lens that shows the glide path, the landing signal officers' platform"""
    y = -24.0
    x = S.edge(-1, y) - 1.6
    platform(to, rect(x - 1.9, x + 1.2, y - 3.2, y + 3.2), D - 1.0, rails=(0, 2, 3))
    for s in (-1, 1):
        to.plate("cvn_gray", [(x + 1.2, y + s * 2.6, D - 1.1), (x - 1.8, y + s * 2.6, D - 1.1), (x + 1.2, y + s * 2.6, D - 3.6)], .12)
    c = np.array([x - .4, y, D + 1.2])
    a = -S.ANGLE * 0 + np.radians(4)
    m = spin(UP, a)
    q = lambda u, v, w: c + m @ np.array([u, w, v])  # noqa: E731
    to.box("cvn_gray_dark", (-.38, -.35, -2.0), (.38, .35, 1.1), .05, m, c)       # twelve cells, one above the other
    for k in range(12):
        z = -.95 + k * .165
        to.box("cvn_rescue" if k < 2 else "cvn_lens", (-.3, -.40, z), (.3, -.34, z + .13), .01, m, c)
    for s in (-1, 1):  # datum lamps in green, wave-off in red
        to.box("cvn_gray_dark", (s * .6, -.12, -.12), (s * 2.5, .12, .12), .03, m, c)
        for k in range(6):
            to.lathe("cvn_lamp_green", q(s * (.75 + .31 * k), 0, -.12), m @ np.array([0, -1, 0]), [(0, .1), (.04, .09)], 12)
        for k in range(4):
            to.lathe("cvn_lamp_red", q(s * .62, -.7 + .4 * k, -.3), m @ np.array([0, -1, 0]), [(0, .1), (.04, .09)], 12)
    # signal officers, port aft, with a wind break
    y = -118.5
    p, n = _path(-1, -146, -140, 0)
    r = [(-19.2, -139), (-14.9, -139), (-14.2, -145.5), (-19.2, -145.5)]
    platform(to, r[::-1], D - .9, rails=())
    rail(to, [(-19.2, -145.5, D - .9), (-19.2, -139, D - .9)])
    to.box("cvn_black", (-19.0, -138.9, D - .9), (-15.2, -138.75, D + 1.2), .03)
    for k in range(3):
        to.box("cvn_gray_dark", (-18.4 + k * 1.1, -139.4, D - .9), (-17.8 + k * 1.1, -139.0, D + .2), .03)
    to.grid("cvn_net", [[(-21.4, -145.5, D - 1.9), (-21.4, -139, D - 1.9)], [(-19.2, -145.5, D - 1.2), (-19.2, -139, D - 1.2)]], uv=[[(0, 0), (5, 0)], [(0, 2), (5, 2)]])


def bow(to):
    ys = np.linspace(135, 158, 200)
    for s in (-1, 1):  # anchors, gilded: the prize for the best kept ship
        z = 7.6
        y = float(ys[np.argmin(abs(S.hull(ys, z) - 5.4))])
        o = np.array([s * 5.4, y + float(S.rake(y, z)), z])
        n = unit(np.array([s * 1.0, .42, -.45]))
        v = unit(np.array([0, 0, 1.0]) - n * n[2])
        u = np.cross(v, n)
        m = np.stack([u, v, n], 1)
        q = o + n * .1
        to.lathe("cvn_gray", q, n, [(0, .95), (.25, .95), (.45, .6), (.2, .45)], 24)
        to.box("cvn_gold", (-.16, -1.5, .3), (.16, .9, .62), .06, m, q)
        for k in (-1, 1):
            to.plate("cvn_gold", [q + m @ np.array(p_) for p_ in ((0, -1.7, .45), (k * .5, -1.75, .45), (k * 1.25, -.35, .62), (k * .95, .35, .7), (k * .62, -.6, .55), (0, -1.1, .45))], .3, .05)
    for x, rr in ((0, .55), (-1.9, .42), (1.9, .42), (-5.6, .3), (-6.8, .3), (5.6, .3), (6.8, .3)):  # mooring holes round the stem
        z = 12.0
        yy = np.linspace(140, 159.5, 300)
        w = S.hull(yy, z)
        if abs(x) < float(w[-1]):
            e = float(w[-1])
            y = 159.5 + float(S.rake(159.5, z)) + np.sqrt(1 - (x / e) ** 2) * (e * .33 + .25)
            n = unit(np.array([x / e ** 2, np.sqrt(1 - (x / e) ** 2) / (e * .33 + .25), -.3]))
        else:
            k = int(np.argmin(abs(w - abs(x))))
            y = yy[k] + float(S.rake(yy[k], z))
            n = unit(np.array([np.sign(x), .35, -.3]))
        to.lathe("cvn_gray", (np.array([x, y, z]) - n * .2), n, [(0, rr), (.38, rr), (.42, rr * .7)], 20, False)
        to.lathe("cvn_black", (np.array([x, y, z]) - n * .2), n, [(.0, rr * .7), (.36, rr * .7)], 20)
    for x in np.linspace(-9.5, 8.5, 10):  # gussets under the front edge, mooring openings
        to.plate("cvn_gray", [(x, 165.0, D - 1.2), (x, 166.2, D - 1.2), (x, 165.0, D - 2.4)], .1)
    face(to, "cvn_grate", [(-11.5, 165.0, D - 1.15), (9.8, 165.0, D - 1.15), (9.8, 166.3, D - 1.15), (-11.5, 166.3, D - 1.15)], UP)
    to.box("cvn_gray", (-12.0, 164.9, D - 2.3), (10.2, 165.45, D - .36), .05)
    face(to, "cvn_gray_dark", [(-11.5, 165.0, D - 1.2), (9.8, 165.0, D - 1.2), (9.8, 166.3, D - 1.2), (-11.5, 166.3, D - 1.2)], (0, 0, -1))
    rail(to, [(-11.5, 165.2, D - 1.15), (-11.5, 166.25, D - 1.15), (9.8, 166.25, D - 1.15), (9.8, 165.2, D - 1.15)], .9)


def side_details(to):
    """openings, walkways and ladders on the hull"""
    r = np.random.default_rng(31)
    for side in (-1, 1):
        for y in (-140, -86, -72, -55, -25, -8, 5, 24, 42, 56, 74):
            if any(abs(y - q) < 11 for q in ((23, -23, -101) if side > 0 else (-109,))):
                continue
            z = r.choice([8.6, 9.4])
            d = abs(S.edge(side, y)) - float(S.hull(y, z))
            if d > 6:
                z = 4.9
            x = side * (float(S.hull(y, z)) + .02)
            w = r.uniform(1.2, 3.4)
            to.box("cvn_gray_dark", (x - side * .1, y - w, z - .9), (x + side * .05, y + w, z + .9), .1)
            to.box("cvn_gray", (x, y - w - .15, z - 1.05), (x + side * .09, y + w + .15, z - .9), .02)
            to.box("cvn_gray", (x, y - w - .15, z + .9), (x + side * .16, y + w + .15, z + 1.05), .02)
        for y0, y1, z in ((-142, -124, 6.2),):
            x = side * (float(S.hull((y0 + y1) / 2, z)) - .1)
            r0 = rect(*sorted((x, x + side * 1.5)), y0, y1)
            platform(to, r0, z)
        for y in (-89, -36.5, 65, 112):
            z = np.linspace(.8, 7.0 if y < 100 else 11, 20)
            x = S.hull(y, z) * side
            for q in range(len(z)):
                to.tube("cvn_gray", [(x[q] + side * .1, y - .22, z[q]), (x[q] + side * .1, y + .22, z[q])], .02, 4, False)


# ---------------------------------------------------------------------------------------------------- on deck
def tractor(to, x, y, yaw, kind=0):
    at, m = np.array([x, y, D]), spin(UP, yaw)
    b = lambda mat, lo, hi, e=.05: to.box(mat, lo, hi, e, m, at)  # noqa: E731
    b("cvn_yellow", (-.85, -1.6, .35), (.85, 1.6, .95), .08)
    b("cvn_yellow", (-.75, .6, .9), (.75, 1.5, 1.15), .06)
    b("cvn_black", (-.35, -.5, .95), (.35, .0, 1.25), .05)
    b("cvn_black", (-.35, -.65, .95), (.35, -.5, 1.7), .04)
    for s in (-1, 1):
        for y_ in (-1.05, 1.05):
            c = at + m @ np.array([s * .75, y_, .36])
            to.lathe("cvn_black", c - m @ np.array([.16, 0, 0]), m @ np.array([1.0, 0, 0]), [(0, .30), (.05, .36), (.27, .36), (.32, .30)], 16)
    if kind:
        b("cvn_yellow", (-.7, -1.5, .95), (.7, -.8, 1.55), .08)


def crane(to, x, y, yaw):
    """the crash crane beside the island"""
    at, m = np.array([x, y, D]), spin(UP, yaw)
    b = lambda mat, lo, hi, e=.06: to.box(mat, lo, hi, e, m, at)  # noqa: E731
    p = lambda *v: at + m @ np.array(v, float)  # noqa: E731
    b("cvn_yellow", (-1.7, -4.5, .9), (1.7, 4.0, 1.7))
    b("cvn_yellow", (-1.5, -4.3, 1.7), (1.5, -1.2, 3.6), .1)
    b("cvn_yellow", (-1.55, 1.2, 1.7), (-.2, 3.0, 3.5), .1)
    b("cvn_glass", (-1.57, 1.5, 2.5), (-.18, 3.05, 3.3), .02)
    for s in (-1, 1):
        for q in (-3.2, 2.8):
            to.lathe("cvn_black", p(s * 1.5 - .35, q, .95), m @ np.array([1.0, 0, 0]), [(0, .8), (.1, .95), (.6, .95), (.7, .8)], 22)
    a, t = np.array([0, -.8, 2.6]), np.array([0, 9.2, 8.6])
    for u in (-1, 1):
        for v in (0, 1):
            to.tube("cvn_yellow", [p(u * .7, a[1], a[2] + v * .9), p(u * .3, t[1], t[2] + v * .3)], .08, 6)
    for k in range(12):
        f, g = k / 12, (k + 1) / 12
        for u in (-1, 1):
            lo = a + (t - a) * f + (u * (.7 - .4 * f), 0, 0)
            hi = a + (t - a) * g + (u * (.7 - .4 * g), 0, .9 - .6 * g)
            to.tube("cvn_yellow", [p(*lo), p(*hi)], .04, 5, False)
    to.tube("cvn_black", [p(0, 9.2, 8.6), p(0, 9.2, 4.0)], .03, 5)
    to.tube("cvn_black", [p(0, -3.5, 3.7), p(0, 9.2, 8.9)], .03, 5)
    b("cvn_black", (-.2, 9.0, 3.5), (.2, 9.4, 4.1))


def deck_gear(to):
    """tractors, the crane, fire engines and bomb carts behind the island: out of the way of everything that flies"""
    crane(to, 33.0, -94.5 + 7.6, np.radians(8)) if False else crane(to, 24.0, -74.5, np.radians(3))
    for x, y, a, k in ((28.3, -72.6, 1.4, 0), (28.3, -74.9, 1.5, 1), (29.0, -86.5, .1, 0), (31.2, -86.8, -.1, 0), (33.6, -86.4, .05, 1), (29.5, -36.6, 1.2, 0), (32.6, -36.9, 1.5, 1), (35.4, -36.5, 1.57, 0)):
        if y > -86 or x < 99:
            tractor(to, x, y, a, k)
    r = np.random.default_rng(77)
    for y in np.arange(-66, -44, 1.5):  # carts and boxes beside the island, to starboard
        w = r.uniform(.4, .9)
        to.box(r.choice(["cvn_gray", "cvn_yellow", "cvn_white", "cvn_gray_dark"]), (36.1 - w * .5, y, D), (36.1 + w * .5, y + r.uniform(.6, 1.2), D + r.uniform(.5, 1.3)), .05)


def lamps(to):
    """flush lights of the landing area: along its centre line and edges, and the line of lamps down the stern"""
    for a in np.arange(6, 225, 9.0):
        for s in (-12.8, 0, 12.8):
            y, x = S.landing(a, s)
            if abs(x) > abs(S.edge(-1 if x < 0 else 1, y)) - .5 or (s == 0 and a % 18 < 9):
                continue
            to.lathe("cvn_lamp", (x, y, D - .01), UP, [(0, .09), (.022, .07)], 8)
    for z in np.arange(8.4, 17.0, .8):
        to.lathe("cvn_lamp_red", (12.9, -163.75, z), (0, -1, 0), [(0, .08), (.08, .07)], 8)
    to.box("cvn_gray", (12.8, -163.75, 7.8), (13.0, -163.4, D - 1.2), .02)
