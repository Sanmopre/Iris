"""Hull, flight deck, hangar, elevators, catapults, blast deflectors and wires of the carrier."""
import numpy as np
import shapely
import shapely.affinity
import shapely.geometry as sg

import paint
import shape as S
from meshes import Part, spin, unit

D = S.DECK
SLAB = 0.35          # of the flight deck's edge
BAYS = {1: (1, 13.5, 33.0), 2: (1, -33.0, -13.3), 3: (1, -111.0, -91.3), 4: (-1, -120.5, -97.4)}  # elevator -> side, from, to: openings of the hangar
FANTAIL = -150.0     # the open deck at the stern reaches from here to the end
MOUTH = (-13.5, 12.0, 8.3, 15.4)  # its opening in the stern: x from, to, z from, to


# ---------------------------------------------------------------------------------------------------- hull
def _column(hull_xy, out_xy, side, top):
    """one line of the ship's side from keel to deck. hull_xy(z) -> x (all positive), y; out_xy: where the deck's edge stands; top: ends there"""
    zs = np.r_[np.linspace(-11.3, -1.2, 11), -.5, .3, .9, np.linspace(1.7, 14.6, 12)]
    hx, hy = hull_xy(np.minimum(zs, 14.6))
    d = out_xy[0] - hx[-1] if top is None else 0.0
    zj = np.interp(d, [-1.5, 0, 3, 16], [13.9, 14.6, 11.5, 7.2])
    zk = np.interp(d, [-1.5, 0, 3, 16], [14.0, 15.0, 15.0, 15.4])
    if top is not None:
        zj = top
    z = np.r_[zs[:14], np.linspace(1.7, zj, 12)]
    hx, hy = hull_xy(z)
    P = np.stack([hx * side, hy, z], 1)
    if top is None:
        j, k = P[-1], np.array([out_xy[0] * side, out_xy[1], zk])
        t = np.linspace(0, 1, 7)[1:, None]
        slope = j + (k - j) * t
        slope[:, 2] += np.sin(t[:, 0] * np.pi) * (-.05 * max(d, 0))   # the sponsons are a little hollow
        wall = [(k[0], k[1], z_) for z_ in np.linspace(zk, D - SLAB, 4)[1:]]
        P = np.concatenate([P, slope, wall])
    return P


def _side_xy(side, y):
    def f(z):
        lim = abs(S.edge(side, y)) - .25 if y > 88 else 99
        keel = S._at(S._KEEL, y)
        x = S.hull(y, np.maximum(z, keel))
        return np.minimum(x, lim), y + S.rake(y, z)
    return f


def _opening(side, y):
    return next((b for b in BAYS.values() if b[0] == side and b[1] <= y <= b[2]), None)


def hull(to):
    for side in (-1, 1):
        marks = {p[0] for p in (S.PORT if side < 0 else S.STARBOARD)}
        cuts = sorted([c for b in BAYS.values() if b[0] == side for c in b[1:]])
        ends = [-162.0, *cuts, 159.5]
        for a, b in zip(ends, ends[1:]):
            mid = (a + b) / 2
            ys = sorted({a, b} | {m for m in marks if a + .05 < m < b - .05} | set(np.round(np.linspace(a, b, max(2, int((b - a) / 2.5) + 1)), 3)))
            top = S.HANGAR if _opening(side, mid) else None
            G = np.array([_column(_side_xy(side, y), (abs(S.edge(side, y)) - .25, y), side, top) for y in ys])
            if b > 159:  # the stem is round: an ellipse from the last station, under the front edge of the deck
                extra = []
                x_last = abs(S.edge(side, 165.4)) - .2
                for t in np.linspace(0, 1, 9)[1:]:
                    def stem(z, t=t):
                        keel = S._at(S._KEEL, 159.5)
                        w = np.minimum(S.hull(159.5, np.maximum(z, keel)), x_last)
                        return w * np.cos(t * np.pi / 2), 159.5 + S.rake(159.5, z) + np.sin(t * np.pi / 2) * (w * .33 + .25)
                    extra.append(_column(stem, (x_last * np.cos(t * np.pi / 2) ** .25 if t < 1 else 0.0, 165.2), side, None))
                # the last station leads over to the front edge
                G = np.concatenate([G, np.array(extra)])
            uv = paint.hull_uv(G[..., 1], G[..., 2], side)
            to.grid("cvn_hull", G, uv=uv, flip=side < 0)
            # bulkheads beside the openings
            if top is None:
                for k, s in ((0, -1), (-1, 1)):
                    if (k == 0 and a in cuts) or (k == -1 and b in cuts):
                        ring = G[k][14:]
                        ring = ring[ring[:, 2] >= S.HANGAR - .01]
                        xin = S.hull(ring[0, 1], 14.) * side
                        poly = np.concatenate([[[G[k][14, 0], ring[0, 1], S.HANGAR]], ring, [[xin - side * .6, ring[0, 1], D - SLAB], [xin - side * .6, ring[0, 1], S.HANGAR]]])
                        face(to, "cvn_gray", poly, (0, s, 0))
    # transom with the mouth of the fantail; its corners are round
    x0, x1, z0, z1 = MOUTH
    top = abs(S.edge(-1, -162)) - .25, abs(S.edge(1, -162)) - .25
    zs = np.r_[np.linspace(-1.5, 0, 4), .9, np.linspace(1.7, z0, 7), np.linspace(z0, z1, 6)[1:], D - 1.2, D - SLAB]

    def skin(x, z):
        w = np.interp(z, [-1.5, 14, 14.6, 30], [0, 0, 1, 1])
        e = float(S.hull(-162., z)) * (1 - w) + np.where(x < 0, *top) * w
        return e
    ts = np.linspace(-1, 1, 41)
    G = np.zeros((len(ts), len(zs), 3))
    for j, z in enumerate(zs):
        for i, t in enumerate(ts):
            e = float(skin(t, z))
            G[i, j] = (np.sign(t) * e * np.sin(abs(t) * np.pi / 2) ** .8, -162 - 1.5 * (1 - abs(t) ** 7), z)
    for i in range(len(ts) - 1):
        for j in range(len(zs) - 1):
            q = G[i:i + 2, j:j + 2]
            if q[..., 0].mean() > x0 and q[..., 0].mean() < x1 and z0 <= q[..., 2].mean() <= z1:
                continue
            to.grid("cvn_hull", q, uv=paint.hull_uv(-150 - q[..., 0] * .5, q[..., 2], -1))
    b = MOUTH  # its frame
    for lo, hi in (((b[0] - 1.2, b[2]), (b[0] + .15, b[3])), ((b[1] - .15, b[2]), (b[1] + 1.2, b[3])), ((b[0] - 1, b[3] - .1), (b[1] + 1, b[3] + .5))):
        to.box("cvn_gray", (lo[0], -163.62, lo[1]), (hi[0], -163.2, hi[1]), .05)
    # the bottom, shut
    for y0, y1 in zip(np.linspace(-162, 158, 41), np.linspace(-162, 158, 41)[1:]):
        k0, k1 = float(S._at(S._KEEL, y0)), float(S._at(S._KEEL, y1))
        w0, w1 = float(S.hull(y0, k0 * .999)), float(S.hull(y1, k1 * .999))
        to.grid("cvn_red", [[(-w0, y0, k0), (w0, y0, k0)], [(-w1, y1, k1), (w1, y1, k1)]], flip=True)
    for s in (-1, 1):  # shafts with struts and propellers, rudders
        for x, y0, y1 in ((6.6, -149, -112), (14.2, -128, -95)):
            to.rod("cvn_red", (s * x, y0, -7.2), (s * x, y1, -6.6), .42)
            to.plate("cvn_red", [(s * x, y0 + 3, -7.2), (s * x, y0 + 5, -7.2), (s * (x - 2), y0 + 6, -2.5), (s * (x - 2), y0 + 3, -2.5)], .3)
            to.lathe("cvn_bronze", (s * x, y0 - 1.4, -7.2), (0, 1, 0), [(0, .05), (.5, .5), (1.6, .62)], 20)
            for q in range(5):
                m = spin((0, 1, 0), q * 2 * np.pi / 5)
                B = np.array([[(.5 - c, .9 * c - .2 * r, r) for c in (-.5, 0, .5)] for r in (.5, 1.4, 2.3, 3.1)]) * [[[1, 1, 1]]]
                B = B @ m.T + (s * x, y0 - .6, -7.2)
                to.grid("cvn_bronze", B)
                to.grid("cvn_bronze", B, flip=True)
        to.plate("cvn_red", [(s * 6.6, -153, -2.0), (s * 6.6, -158.5, -2.0), (s * 6.6, -158, -9.6), (s * 6.6, -153.6, -9.6)], .9, .3)


def face(to, mat, poly, towards, holes=(), uv=None):
    """a flat polygon with holes, looking towards a side"""
    poly = np.asarray(poly, float)
    n = unit(towards)
    u = unit(np.cross(n, (0, 0, 1)) if abs(n[2]) < .9 else np.array([1.0, 0, 0]))
    v = np.cross(n, u)
    o = poly[0]
    flat = sg.Polygon([((p - o) @ u, (p - o) @ v) for p in poly], [[((np.asarray(p, float) - o) @ u, (np.asarray(p, float) - o) @ v) for p in h] for h in holes]).buffer(0)
    for t in _triangles(flat):
        P = o + t[:, :1] * u + t[:, 1:] * v
        to.add(mat, P[None], uv=None if uv is None else uv(P)[None])


def _triangles(shape):
    """counterclockwise triangles that fill it"""
    out = []
    for g in shapely.constrained_delaunay_triangles(shape).geoms if not shape.is_empty else []:
        t = np.array(g.exterior.coords)[:3]
        if (t[1, 0] - t[0, 0]) * (t[2, 1] - t[0, 1]) - (t[1, 1] - t[0, 1]) * (t[2, 0] - t[0, 0]) < 0:
            t = t[[0, 2, 1]]
        out.append(t)
    return out


# ---------------------------------------------------------------------------------------------------- flight deck
def outline():
    """the deck's edge as (x, y), once round"""
    return [(x, y) for y, x in S.PORT] + [(x, y) for y, x in reversed(S.STARBOARD)]


def _along(x, y):
    oy, ox = S.landing(0)
    return (y - oy) * np.cos(S.ANGLE) - (x - ox) * np.sin(S.ANGLE)


def deck_z(x, y):
    """of the flight deck's surface: level, rounded down at the stern"""
    a = np.minimum(_along(np.asarray(x, float), np.asarray(y, float)), 0)
    return D - .082 * a * a


def well(k):
    """corners of a blast deflector's place (x, y)"""
    (y, x), half, long = S.DEFLECTORS[k]
    return [(x - half, y - long), (x + half, y - long), (x + half, y), (x - half, y)]


def _deck_uv(i):
    y0 = paint.Y0 + i * paint.TILE
    return lambda P: np.stack([(P[:, 0] - paint.WIDE0) / paint.TILE, (y0 + paint.TILE - P[:, 1]) / paint.TILE], 1)


def _deck_faces(to, shape, z=None):
    """a piece of deck, each part with the picture of its quarter of the ship"""
    for i in range(4):
        lo = paint.Y0 + i * paint.TILE
        part = shape.intersection(sg.box(-99, lo - (9 if i == 0 else 0), 99, lo + paint.TILE))
        bands = [part]
        if i == 0 and z is None:  # the round-down in narrow strips, square to the landing area
            oy, ox = S.landing(0)
            c, s = np.cos(S.ANGLE), np.sin(S.ANGLE)

            def band(a, b):
                return sg.Polygon([(ox - s * t + c * q, oy + c * t + s * q) for t, q in ((a, -99), (a, 99), (b, 99), (b, -99))])
            bands = [part.intersection(band(-k - .5, -k)) for k in np.arange(0, 7, .5)] + [part.intersection(band(0, 200))]
        for b in bands:
            for t in _triangles(b):
                P = np.column_stack([t, deck_z(t[:, 0], t[:, 1]) if z is None else np.full(3, z)])
                n = np.tile((0, 0, 1.0), (3, 1)) if np.ptp(P[:, 2]) < 1e-6 and P[0, 2] > D - 1e-6 else None
                to.add(f"cvn_deck{i}", P[None], None if n is None else n[None], _deck_uv(i)(P)[None])


def _rim(to, mat, ring, z0, z1, outwards=True):
    """a band along a closed line of (x, y); z0, z1: functions or numbers"""
    ring = np.asarray(ring, float)
    a, b = ring, np.roll(ring, -1, 0)
    area = np.sum(a[:, 0] * b[:, 1] - b[:, 0] * a[:, 1])
    f = (lambda z, p: np.array([z(*q) for q in p])) if callable(z0) else (lambda z, p: np.full(len(p), z))
    for p, q in zip(a, b):
        n = max(1, int(np.hypot(*(q - p)) / 6))
        t = np.linspace(0, 1, n + 1)[:, None]
        L = p + (q - p) * t
        G = np.stack([np.column_stack([L, f(z0, L)]), np.column_stack([L, f(z1, L)])], 1)
        to.grid(mat, G, flip=(area < 0) == outwards)


def deck(to):
    whole = sg.Polygon(outline())
    holes = [sg.Polygon([(x, y) for y, x in S.ELEVATORS[k]]).buffer(.06, join_style=2) for k in S.ELEVATORS] + [sg.Polygon(well(k)) for k in S.DEFLECTORS]
    full = whole
    for h in holes:
        full = full.difference(h)
    _deck_faces(to, full)
    for g in getattr(full, 'geoms', [full]):
        ring = np.array(g.exterior.coords)[:-1]
        _rim(to, "cvn_edge", ring, lambda x, y: deck_z(x, y) - SLAB, lambda x, y: float(deck_z(x, y)))
        for t in _triangles(g.buffer(-.01)):
            P = np.column_stack([t, deck_z(t[:, 0], t[:, 1]) - SLAB])
            to.add("cvn_gray_dark", P[None, [0, 2, 1]])
    for k in S.DEFLECTORS:  # pits under the blast deflectors
        r = np.array(well(k))
        _rim(to, "cvn_gray_dark", r, D - .6, D, outwards=False)
        to.grid("cvn_gray_dark", [[(*r[0], D - .6), (*r[3], D - .6)], [(*r[1], D - .6), (*r[2], D - .6)]])
        for q in np.linspace(.12, .88, 4):
            x = r[0, 0] + (r[1, 0] - r[0, 0]) * q
            to.box("cvn_gray", (x - .2, r[0, 1] + .5, D - .58), (x + .2, r[3, 1] - .4, D - .3), .04)


# ---------------------------------------------------------------------------------------------------- hangar
def hangar(to):
    z0, z1, w = S.HANGAR, 15.2, 20.6
    a, b = -121.5, 62.0
    to.grid("cvn_hangar_floor", [[(-w - .6, a, z0), (-w - .6, b, z0)], [(w + .6, a, z0), (w + .6, b, z0)]])
    to.grid("cvn_hangar", [[(-w, a, z1), (-w, b, z1)], [(w, a, z1), (w, b, z1)]], flip=True)
    for y, s in ((a, 1), (b, -1)):
        face(to, "cvn_hangar", [(-w, y, z0), (w, y, z0), (w, y, z1), (-w, y, z1)], (0, s, 0))
    for side in (-1, 1):
        cuts = [a] + sorted(c for q in BAYS.values() if q[0] == side for c in q[1:]) + [b]
        for p, q in zip(cuts[::2], cuts[1::2]):
            to.grid("cvn_hangar", [[(side * w, p, z0), (side * w, p, z1)], [(side * w, q, z0), (side * w, q, z1)]], flip=side > 0)
        for bay in BAYS.values():
            if bay[0] != side:
                continue
            x1 = side * 21.5
            for y, s in ((bay[1], 1), (bay[2], -1)):  # jambs, lintel
                face(to, "cvn_gray", [(side * w, y, z0), (x1, y, z0), (x1, y, z1), (side * w, y, z1)], (0, s, 0))
            face(to, "cvn_gray", [(side * w, bay[1], z1), (x1, bay[1], z1), (x1, bay[2], z1), (side * w, bay[2], z1)], (0, 0, -1))
            face(to, "cvn_gray", [(x1, bay[1], z1), (x1, bay[2], z1), (x1, bay[2], D - SLAB), (x1, bay[1], D - SLAB)], (side, 0, 0))
            for y in np.linspace(bay[1] + .4, bay[2] - .4, 5):  # guide rails, rollers
                to.box("cvn_gray_dark", (x1, y - .18, z0 - 1.0), (x1 + side * .35, y + .18, D - .5), .03)
            to.box("cvn_gray", (x1, bay[1], z0 - .5), (x1 + side * .25, bay[2], z0 - .08), .03)
            # doors, pushed half shut
            n = bay[1] + (bay[2] - bay[1]) * .18
            to.box("cvn_gray", (side * (w - .5), bay[1], z0), (side * (w - .1), n, z1), .03)
    for y in np.arange(a + 3, b, 3.6):  # frames, and lamps between them
        to.box("cvn_hangar", (-w, y - .12, z1 - .7), (w, y + .12, z1), .0)
        for side in (-1, 1):
            if not _opening(side, y):
                to.box("cvn_hangar", (side * w, y - .15, z0), (side * (w - .5), y + .15, z1), .0)
    for y in np.arange(a + 4.8, b, 7.2):
        for x in (-12, -4, 4, 12):
            to.box("cvn_lamp", (x - .9, y - .15, z1 - .5), (x + .9, y + .15, z1 - .4))


def fantail(to):
    z0, z1, a = MOUTH[2], 15.9, -163.3
    l, r_ = MOUTH[0] - .6, MOUTH[1] + .6
    face(to, "cvn_hangar_floor", [(l, FANTAIL, z0), (l, a, z0), (r_, a, z0), (r_, FANTAIL, z0)], (0, 0, 1))
    face(to, "cvn_gray_dark", [(l, FANTAIL, z1), (l, a, z1), (r_, a, z1), (r_, FANTAIL, z1)], (0, 0, -1))
    face(to, "cvn_gray", [(l, FANTAIL, z0), (r_, FANTAIL, z0), (r_, FANTAIL, z1), (l, FANTAIL, z1)], (0, -1, 0))
    for x, n in ((l, 1), (r_, -1)):
        face(to, "cvn_gray", [(x, FANTAIL, z0), (x, a, z0), (x, a, z1), (x, FANTAIL, z1)], (n, 0, 0))
        for y in np.arange(-161, FANTAIL, 2.6):
            to.box("cvn_gray", (x, y - .1, z0), (x + n * .3, y + .1, z1), .02)
    # a gallery across the mouth
    to.box("cvn_gray", (l + .5, -165.9, z0 - .2), (r_ - .5, -163.0, z0), .03)
    for x in np.arange(l + 1, r_, 3.4):
        to.plate("cvn_gray", [(x, -163.3, z0 - .2), (x, -165.7, z0 - .2), (x, -163.3, z0 - 2.2)], .12)
    for x in np.arange(-11, 22, 4.2):  # brackets under the round-down
        to.plate("cvn_gray", [(x, -163.2, D - .9), (x, -164.3, D - 1.3), (x, -163.2, D - 2.9)], .16)
    for x in (-12.5, -8.2, 9.5):  # doors, lockers, the mouths of the hangar
        to.box("cvn_gray_dark", (x - .5, FANTAIL - .08, z0 + .2), (x + .5, FANTAIL, z0 + 2.2), .03)
    to.box("cvn_gray_dark", (-5, FANTAIL - .12, z0), (5, FANTAIL, z0 + 5.6), .04)
    for x in np.linspace(-4.4, 4.4, 9):
        to.box("cvn_gray", (x - .09, FANTAIL - .25, z0), (x + .09, FANTAIL - .1, z0 + 5.6), .0)
    # an engine on its test stand, looking aft
    at = np.array([-4.5, -158.5, z0 + 1.9])
    to.lathe("cvn_steel", at + (0, 3.8, 0), (0, -1, 0), [(0, .46), (.4, .52), (1.9, .50), (2.1, .42), (3.4, .44), (4.6, .46), (5.0, .40), (5.0, .34), (4.0, .3)], 28)
    to.lathe("cvn_bronze", at + (0, 1.7, 0), (0, -1, 0), [(0, .535), (.3, .535)], 28, caps=False)
    for y in (-157.4, -159.6):
        for s in (-1, 1):
            to.rod("cvn_yellow", (-4.5 + s * .75, y, z0), (-4.5 + s * .42, y, z0 + 1.7), .05, 8)
    to.box("cvn_yellow", (-5.4, -160.4, z0 + .25), (-3.6, -155, z0 + .4), .03)
    r = np.random.default_rng(3)
    for x in np.r_[np.arange(-13, -6, 1.5), np.arange(2, 11, 1.4)]:
        h = r.uniform(.7, 1.9)
        to.box(r.choice(["cvn_gray", "cvn_gray_dark", "cvn_white"]), (x, -151.6 - r.uniform(0, .6), z0), (x + r.uniform(.6, 1.2), -150.3, z0 + h), .04)
    for x in np.arange(-7.5, 6.8, .95):  # wooden fenders hung over the stern
        to.box("cvn_black", (x - .17, -164.7, .3), (x + .17, -164.2, 7.2), .05)
    for z in (2.0, 5.6):
        to.box("cvn_black", (-7.8, -164.3, z - .12), (6.6, -164.0, z + .12), .03)


# ---------------------------------------------------------------------------------------------------- what moves on deck
def elevators():
    out = []
    for k, ring in S.ELEVATORS.items():
        flat = np.array([(x, y) for y, x in ring])
        c = flat.mean(0)
        p = Part(f"Elevator_{k}", (*c, D))
        g = sg.Polygon(flat)
        _deck_faces(p, g, D)
        _rim(p, "cvn_edge", np.array(g.exterior.coords)[:-1], D - .45, D)
        side = BAYS[k][0]
        x0, x1 = sorted((side * 21.9, side * 37.0))
        y0, y1 = flat[:, 1].min() + .6, flat[:, 1].max() - (5.5 if k < 4 else 2.5)
        for t in _triangles(g.buffer(-.02)):
            p.add("cvn_gray_dark", np.column_stack([t, np.full(3, D - .45)])[None, [0, 2, 1]])
        for y in np.linspace(y0, y1, 7):  # girders, deeper towards the ship
            a, b = side * 22.3, side * 36.4
            p.plate("cvn_gray", [(a, y, D - .45), (b, y, D - .45), (b, y, D - 1.0), (a, y, D - 2.3)], .3)
        for x in np.linspace(x0 + .8, x1 - .8, 4):
            h = np.interp(abs(x), [22, 36.4], [1.7, .5])
            p.box("cvn_gray", (x - .15, y0, D - .45 - h), (x + .15, y1, D - .45))
        for y in np.arange(y0, y1, 1.5):  # stanchions with nets at the outer edge, folded
            p.box("cvn_edge", (side * 38.0 - .1, y, D - .5), (side * 38.0 + .1, y + .12, D - .2)) if k < 4 else None
        down = np.array([0, 0, -(D - S.HANGAR)])
        p.clips[f"Elevator_{k}"] = [(0, np.eye(3), np.zeros(3)), (1, np.eye(3), down)]
        out.append(p)
    return out


def deflectors():
    out = []
    for k, ((y, x), half, long) in S.DEFLECTORS.items():
        p = Part(f"Deflector_{k}", (x, y, D))
        for q in range(6):  # six panels, water-cooled
            a, b = x - half + q * half / 3 + .03, x - half + (q + 1) * half / 3 - .03
            i = int((y - 1 - paint.Y0) // paint.TILE)
            P = np.array([(a, y - long + .03, D), (b, y - long + .03, D), (b, y - .03, D), (a, y - .03, D)])
            p.add(f"cvn_deck{i}", P[[0, 1, 2, 0, 2, 3]].reshape(2, 3, 3), uv=_deck_uv(i)(P[[0, 1, 2, 0, 2, 3]]))
            _rim(p, "cvn_steel", P[:, :2], D - .16, D)
            p.grid("cvn_gray_dark", [[P[0] - (0, 0, .16), P[3] - (0, 0, .16)], [P[1] - (0, 0, .16), P[2] - (0, 0, .16)]], flip=True)
            m = (a + b) / 2
            for u in (-.45, .45):
                p.box("cvn_gray", (m + u - .05, y - long + .2, D - .30), (m + u + .05, y - .3, D - .16))
        up = np.radians(50)
        p.clips[f"Deflector_{k}"] = [(t, r, p.origin - r @ p.origin) for t in np.linspace(0, 1, 9) for r in [spin((1, 0, 0), -up * t)]]
        out.append(p)
        # the struts that push it up: one end on the plate, the other slides along the pit
        r, long_, low = 2.0, 2.2, -.5
        s = Part(f"Deflector_{k}_Struts", (x, y - r, D))
        for q in (-.72, -.24, .24, .72):
            s.rod("cvn_steel", (x + q * half, y - r, D - .25), (x + q * half, y - r - long_, D + low), .08, 10)
            s.rod("cvn_gray", (x + q * half, y - r - long_ * .45, D - .25 + (low + .25) * .45), (x + q * half, y - r - long_, D + low), .13, 10)
        keys = []
        for t in np.linspace(0, 1, 9):
            a = up * t
            at = np.array([x, y - r * np.cos(a), D + r * np.sin(a)])
            lift = at[2] - D - low
            turn = spin((1, 0, 0), np.arcsin(min(lift / np.hypot(long_, low), 1)) - np.arcsin(-low / np.hypot(long_, low)))
            keys.append((t, turn, at - turn @ s.origin))
        s.clips[f"Deflector_{k}"] = keys
        out.append(s)
    return out


def shuttles():
    out = []
    for k, ((y0, x0), (y1, x1)) in S.CATAPULTS.items():
        t = unit((x1 - x0, y1 - y0, 0))
        side = np.array([t[1], -t[0], 0])
        o = np.array([x0, y0, D])
        p = Part(f"Shuttle_{k}", o, side)
        m = np.stack([side, t, (0, 0, 1.0)], 1)
        p.box("cvn_steel", (-.13, -.75, .0), (.13, .55, .13), .04, m, o)
        p.box("cvn_steel", (-.10, -.35, .1), (.10, .25, .20), .05, m, o)
        p.clips[f"Shuttle_{k}"] = [(0, np.eye(3), np.zeros(3)), (1, np.eye(3), np.array([x1 - x0, y1 - y0, 0]))]
        out.append(p)
    return out


def wires(to):
    """each wire in two halves that stay at their sheave, turn towards the hook and grow longer"""
    out = []
    ahead = np.array([-np.sin(S.ANGLE), np.cos(S.ANGLE), 0])
    for k, along in S.WIRES.items():
        mid = np.array([*S.landing(along)[::-1], D + .075])
        for s, name in ((-1, "L"), (1, "R")):
            o = np.array([*S.landing(along, s * S.WIRE_HALF)[::-1], D + .075])
            p = Part(f"Wire_{k}{name}", o, mid - o)
            p.rod("cvn_wire", o, mid, .026, 8)
            keys = []
            for t in np.r_[np.linspace(0, .2, 9), np.linspace(.25, 1, 11)]:
                v = mid + ahead * S.WIRE_RUN * t - o
                turn = np.arctan2(v[1], v[0]) - np.arctan2(*(mid - o)[1::-1])
                turn = (turn + np.pi) % (2 * np.pi) - np.pi
                r = spin((0, 0, 1), turn)
                keys.append((t, r, o - r @ o, (np.hypot(*v[:2]) / S.WIRE_HALF, 1, 1)))
            p.clips[f"Wire_{k}"] = keys
            out.append(p)
            to.lathe("cvn_steel", o - (0, 0, .09), (0, 0, 1), [(0, .34), (.10, .34), (.15, .22)], 20)  # sheave, flat on the deck
            for q in (.3, .7):  # springs that hold the wire up
                c = o + (mid - o) * q
                m = np.stack([unit(mid - o) * s, ahead, (0, 0, 1.0)], 1)
                to.box("cvn_steel", (-.03, -.32, -.075), (.03, .32, -.045), .01, m, c)
    return out
