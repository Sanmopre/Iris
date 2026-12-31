"""Makes Iris' own airliner (project/models/airliner): a twin jet for 180 passengers, with every control surface, the flaps, slats,
spoilers and the landing gear with its doors as parts that move. See README.md.

    python make_airliner.py <Iris/project/models> [--draft]      --draft: small pictures, for a quick look

Needs numpy, scipy, Pillow and bpy (its triangulation only)."""
import argparse
from pathlib import Path

import numpy as np

import airframe as f
import skins
from airframe import BELLY, BODY, FIN, TAIL, WING, ZC
from meshes import Part, picture, spin, unit, write_glb

MIDDLE = 17.0  # the reference point, metres behind the nose (ZC above the ground)
TIPS = {}  # the ends of the wings, where threads of vapour start
GAP = .004  # half a joint between two parts
ROOT = Part("Airframe")
PARTS = [ROOT]


def part(name, origin, axis_x=(1, 0, 0), parent=None):
    p = Part(name, origin, axis_x, parent)
    PARTS.append(p)
    return p


# ---------------------------------------------------------------- body

def inside(P, poly):
    x, y = P[:, 0], P[:, 1]
    r = np.zeros(len(P), bool)
    for (x0, y0), (x1, y1) in zip(poly, np.roll(poly, -1, 0)):
        c = (y0 > y) != (y1 > y)
        r ^= c & (x < (x1 - x0) * (y - y0) / np.where(y1 == y0, 1e-12, y1 - y0) + x0)
    return r


def near(P, poly):
    d = np.full(len(P), np.inf)
    for a, b in zip(poly, np.roll(poly, -1, 0)):
        e = b - a
        t = np.clip(((P - a) @ e) / max(e @ e, 1e-12), 0, 1)
        d = np.minimum(d, np.linalg.norm(P - a - t[:, None] * e, axis=1))
    return d


def fine(poly, step=.10):
    """the same outline with no side longer than step metres on the skin, so that it follows a bent surface"""
    out = []
    for a, b in zip(poly, np.roll(poly, -1, 0)):
        n = max(1, int(np.ceil(np.linalg.norm((b - a) * [1, 1 / f.K]) / step)))
        out += [a + (b - a) * k / n for k in range(n)]
    return np.array(out)


def sheet(ss, aa, holes):
    """triangles (n x 3 x 2: s, a) that cover ss x aa except for the holes"""
    import bpy  # noqa: F401  (mathutils comes with it)
    from mathutils import Vector
    from mathutils.geometry import delaunay_2d_cdt
    q = np.array([1, 1 / f.K])
    ss, aa = np.asarray(ss, float), np.asarray(aa, float)
    holes = [fine(h) for h in holes]
    pts, edges = [], []

    def ring(poly):
        k = len(pts)
        pts.extend(poly)
        edges.extend((k + i, k + (i + 1) % len(poly)) for i in range(len(poly)))
    ring([(s, aa[0]) for s in ss[:-1]] + [(ss[-1], a) for a in aa[:-1]] + [(s, aa[-1]) for s in ss[:0:-1]] + [(ss[0], a) for a in aa[:0:-1]])
    G = np.stack(np.meshgrid(ss[1:-1], aa[1:-1], indexing='ij'), -1).reshape(-1, 2)
    keep = np.ones(len(G), bool)
    for h in holes:
        ring([tuple(x) for x in h])
        lo, hi = h.min(0) - [.3, 9], h.max(0) + [.3, 9]
        c = np.all((G > lo) & (G < hi), 1) & keep
        w = min(.07, .25 * np.ptp(h[:, 0]))
        keep[c] = ~inside(G[c], h) & (near(G[c] * q, h * q) > w)
    pts.extend(map(tuple, G[keep]))
    V, _, F, *_ = delaunay_2d_cdt([Vector(np.array(p) * q) for p in pts], edges, [], 0, 1e-7)
    V = np.array([tuple(v) for v in V]) / q
    T = V[np.array([t for t in F if len(t) == 3])]
    c = T.mean(1)
    for h in holes:
        T, c = (lambda k: (T[k], c[k]))(~inside(c, h))
    return T


def on_body(to, mat, T, o=0.0, inner=False, tube=BODY, uv=f.uv_body):
    """triangles in (s, a) laid on the body, o metres outside it"""
    P, N = tube.at(T[..., 0], T[..., 1], o), tube.normal(T[..., 0], T[..., 1])
    U = uv(T[..., 0], T[..., 1])
    out = np.sum(np.cross(P[:, 1] - P[:, 0], P[:, 2] - P[:, 0]) * N[:, 0], 1) > 0
    swap = out == inner
    for A in (P, N, U):
        A[swap] = A[swap][:, [0, 2, 1]]
    to.add(mat, P, -N if inner else N, U)


def rim(to, mat, poly, o0, o1, tube=BODY, uv=None):
    """the wall of a hole, from o0 to o1 metres outside the skin; it looks into the hole"""
    q = np.vstack([poly, poly[:1]])
    P = np.stack([tube.at(q[:, 0], q[:, 1], o0), tube.at(q[:, 0], q[:, 1], o1)])
    c = P.mean((0, 1))
    n = np.cross(P[1, 0] - P[0, 0], P[0, 1] - P[0, 0])
    U = None if uv is None else np.stack([uv(q[:, 0], q[:, 1])] * 2)
    to.grid(mat, P, uv=U, flip=n @ (c - P[0, 0]) < 0)


def pane(to, mat, poly, o, n=1, inner=False, tube=BODY):
    """a surface over a hole, following the body; n rings"""
    c = poly.mean(0)
    q = np.vstack([poly, poly[:1]])
    T = []
    for k in range(n):
        a, b = c + (q - c) * k / n, c + (q - c) * (k + 1) / n
        for i in range(len(q) - 1):
            T.append((b[i], b[i + 1], a[i]))
            if k:
                T.append((a[i], b[i + 1], a[i + 1]))
    on_body(to, mat, np.array(T), o, inner, tube)


def body():
    stations = np.r_[.004, .02, .05, .1, .17, .26, .38, .52, .7, .9, 1.15, 1.4, np.arange(1.7, 6.4, .28), np.linspace(6.6, 24.6, 34), np.linspace(25.1, f.L, 32)]
    stations = np.unique(np.r_[stations[np.abs(stations - f.HALF) > .15], f.HALF])
    ring = np.linspace(-180, 180, 85)
    panes, cabin = [], []
    for side in (-1, 1):
        panes += [fine(f.body_shape([(s, side * a) for s, a in c], .07, 5)) for c in f.COCKPIT]
        cabin += [f.window_shape(s, side) for s in f.windows(side)]
        for s, w, h in f.DOORS:  # the small window of a door
            cabin.append(f.window_shape(s, side, -.045))
    s0, s1, s2, w = f.NOSE_BAY
    e = np.linspace
    bay = np.vstack([np.c_[e(s0, s2, 9)[:-1], np.full(8, -w)], np.c_[np.full(5, s2), e(-w, w, 6)[:-1]],
                     np.c_[e(s2, s0, 9)[:-1], np.full(8, w)], np.c_[np.full(5, s0), e(w, -w, 6)[:-1]]])
    b0, b1 = f.MAIN_BAY[:2]
    belly = np.vstack([np.c_[e(b0, b1, 7)[:-1], np.full(6, -84)], np.c_[np.full(20, b1), e(-84, 84, 21)[:-1]],
                       np.c_[e(b1, b0, 7)[:-1], np.full(6, 84)], np.c_[np.full(20, b0), e(84, -84, 21)[:-1]]])
    holes = panes + cabin + [bay, belly]
    for a, b in ((stations[0], f.HALF), (f.HALF, f.L)):
        on_body(ROOT, "airliner_body", sheet(stations[(stations >= a) & (stations <= b)], ring,
                                             [h for h in holes if a < h[:, 0].mean() < b]))
    tip = BODY.at(np.full(24, .004), np.arange(24) * 15.0)
    ROOT.cap("airliner_body", tip, (0, 1, 0))
    for h in cabin:
        rim(ROOT, "airliner_trim", h, 0, -.030)
        c = h.mean(0)
        pane(ROOT, "airliner_cabin_window", h, -.026, 1)
        blind = h.copy()  # a blind, half down in some of them
        k = hash((round(c[0] * 10), c[1] > 0)) % 7
        if k < 3:
            up = np.abs(h[:, 1])
            blind[:, 1] = np.sign(c[1]) * np.maximum(up, up.min() + (up.max() - up.min()) * (.35, .6, .8)[k])
            pane(ROOT, "airliner_trim", blind, -.022, 1)
    for h in panes:
        rim(ROOT, "airliner_seal", h, .004, -.044)
        pane(ROOT, "airliner_glass", h, -.010, 5)
        g = h.mean(0) + (h - h.mean(0)) * .985
        m = (h - h.mean(0)) * [1, 1 / f.K]  # the black seal round the pane, on the skin
        o = h + (m / np.linalg.norm(m, axis=1, keepdims=True) * .022) * [1, f.K]
        P = np.stack([np.vstack([g, g[:1]]), np.vstack([o, o[:1]])])
        A = BODY.at(P[..., 0], P[..., 1], np.array([[.004], [.003]]))
        n = np.cross(A[1, 0] - A[0, 0], A[0, 1] - A[0, 0])
        ROOT.grid("airliner_seal", A, flip=n @ BODY.normal(*h[0]) < 0)
    # tail pipe of the auxiliary power unit
    c = np.array([0, -f.L, (BODY.top(f.L) + BODY.bot(f.L)) / 2])
    end = BODY.at(np.full(24, f.L), np.arange(24) * 15.0)
    inn = c + (end - c) * .84
    ROOT.loft("airliner_metal_dark", [end, inn + [0, .0, 0]], (False, False), flip=False)
    ROOT.loft("airliner_soot", [inn, inn * [1, 1, 1] + [0, .45, 0]], (False, True), flip=True)
    # the bay of the nose wheel
    box_in(ROOT, bay, 2.95, .02, 12)
    bt = BELLY
    ss = np.unique(np.r_[np.linspace(10.25, 13, 10), np.linspace(13, 19.6, 14), b0, b1, np.linspace(19.6, 23.15, 12)])
    main = []
    for side in (-1, 1):
        a0, a1 = side * f.MAIN_BAY[2], side * f.MAIN_BAY[3]
        main.append(np.vstack([np.c_[e(b0, b1, 7)[:-1], np.full(6, a0)], np.c_[np.full(16, b1), e(a0, a1, 17)[:-1]],
                               np.c_[e(b1, b0, 7)[:-1], np.full(6, a1)], np.c_[np.full(16, b0), e(a1, a0, 17)[:-1]]]))
    T = sheet(ss, np.linspace(-125, 125, 61), main)
    on_body(ROOT, "airliner_tail", T, 0, False, bt, f.uv_belly)
    for h in main:
        rim(ROOT, "airliner_bay", h, 0, -.05, bt)
    # the main bay: ceiling, walls, frames
    x1, z1, y0, y1 = 2.42, 3.30, -b0 + .03, -b1 - .03
    for side in (-1, 1):
        W = [(0.03, 1.28), (0.03, z1), (2.33, z1), (x1, 2.95), (x1, 2.60)]
        for (xa, za), (xb, zb) in zip(W, W[1:]):
            P = np.array([[[side * xa, y, za] for y in (y0, y1)], [[side * xb, y, zb] for y in (y0, y1)]])
            n = np.cross(P[1, 0] - P[0, 0], P[0, 1] - P[0, 0])
            ROOT.grid("airliner_bay", P, flip=n @ (np.array([side * 1.2, -17.7, 2.3]) - P[0, 0]) < 0)
        for y in (y0, y1):
            a = np.radians(np.linspace(0, 80, 14))
            low = [tuple(BELLY.at(-y, side * q, -.02)) for q in np.degrees(a)]
            low = [(max(abs(v[0]), .03) * side, y, v[2]) for v in low]
            P = np.array([low, [(side * min(abs(v[0]), 2.31), y, z1) for v in low]])
            ROOT.grid("airliner_bay", P, flip=(np.cross(P[1, 0] - P[0, 0], P[0, 1] - P[0, 0])[1] * (-17.7 - y)) < 0)
        for y in np.linspace(y0 - .2, y1 + .2, 4):
            ROOT.box("airliner_bay", (side * .05, y - .02, z1 - .05), (side * 2.30, y + .02, z1), .008)
        for i, (x, z) in enumerate(((.10, 3.05), (.16, 2.9), (.10, 2.72))):  # pipes
            ROOT.tube(("airliner_steel", "airliner_hose", "airliner_steel")[i], [(side * x, y0, z), (side * (x + .02), -17.7, z + .03), (side * x, y1, z)], .017, 8)


def box_in(to, hole, z, slope, n):
    """the walls and the roof of a bay over a hole in the body"""
    q = np.vstack([hole, hole[:1]])
    low = BODY.at(q[:, 0], q[:, 1])
    top = low.copy()
    top[:, 2] = z
    top[:, 0] *= 1 - slope
    c = top.mean(0)
    P = np.stack([low, top])
    n0 = np.cross(P[1, 0] - P[0, 0], P[0, 1] - P[0, 0])
    to.grid("airliner_bay", P, flip=n0 @ (c - P[0, 0]) < 0)
    to.cap("airliner_bay", top[:-1], (0, 0, -1))
    for s in np.linspace(hole[:, 0].min() + .25, hole[:, 0].max() - .25, 6):
        to.box("airliner_bay", (-.37, -s - .015, z - .035), (.37, -s + .015, z), .006)
    for side in (-1, 1):
        to.tube("airliner_steel", [(side * .35, -hole[:, 0].min() - .05, z - .05), (side * .35, -hole[:, 0].max() + .05, z - .05)], .013, 8)
        to.tube("airliner_hose", [(side * .31, -hole[:, 0].min() - .05, z - .04), (side * .31, -hole[:, 0].max() + .05, z - .04)], .010, 6)


# ---------------------------------------------------------------- wings

def across(lo, hi, n, nose=False):
    """n + 1 shares of the chord between two limits, as r = sqrt(x)"""
    t = np.linspace(0, 1, n + 1)
    a, b = np.sqrt(lo), np.sqrt(hi)
    return a[..., None] + (b - a)[..., None] * t if np.ndim(a) else a + (b - a) * t


def strip(to, mat, foil, ps, lo, hi, n, sign, side, uv, o=0.0):
    """a piece of the skin of a wing: lo, hi: shares of the chord (functions of p), sign +1 above, -1 below"""
    ps = np.asarray(ps, float)
    a = np.sqrt(np.broadcast_to(lo(ps) if callable(lo) else lo, ps.shape).astype(float))
    b = np.sqrt(np.broadcast_to(hi(ps) if callable(hi) else hi, ps.shape).astype(float))
    t = np.linspace(0, 1, n + 1)
    r = sign * (a[:, None] + (b - a)[:, None] * t)
    p = np.broadcast_to(ps[:, None], r.shape)
    P, N = foil.skin(p, r, side, o), foil.normal(p, r, side)
    k = np.cross(P[1:, :-1] - P[:-1, :-1], P[:-1, 1:] - P[:-1, :-1])
    to.grid(mat, P, uv=uv(p, r), N=N, flip=np.sum(k * N[:-1, :-1]) < 0)
    return P


def ruled(to, mat, A, look):
    """a surface through rows of points, seen from the direction `look`"""
    P = np.asarray(A, float)
    n = np.cross(P[1:, :-1] - P[:-1, :-1], P[:-1, 1:] - P[:-1, :-1]).sum((0, 1))
    to.grid(mat, P, flip=n @ np.asarray(look, float) < 0)


def curve(A, B, C, D, n):
    t = np.linspace(0, 1, n + 1)[None, :, None]
    A, B, C, D = (np.asarray(q)[:, None] for q in (A, B, C, D))
    return (1 - t) ** 3 * A + 3 * t * (1 - t) ** 2 * B + 3 * t * t * (1 - t) * C + t ** 3 * D


def spans(a, b, step=.45):
    return np.linspace(a, b, max(2, int(round((b - a) / step)) + 1))


def uv_of_wing(p, r):
    return f.uv_wing(WING.le(p) + r * r * WING.c(p), p, (np.asarray(r).mean(-1, keepdims=True) < 0) * 1.0)


def uv_of_tail(p, r):
    return f.uv_tail(TAIL.le(p) + r * r * TAIL.c(p), p, (np.asarray(r).mean(-1, keepdims=True) < 0) * 1.0)


def uv_of_fin(p, r):
    return f.uv_fin(FIN.le(p) + r * r * FIN.c(p), FIN.h(p))


def closed_surface(name, foil, side, a, b, front, uv, mat, axis_up=False):
    """an aileron, an elevator or a rudder: from `front` (share of the chord) to the trailing edge, about its nose"""
    ps = spans(a + GAP, b - GAP)
    x0 = front if callable(front) else (lambda p: front + 0 * np.asarray(p, float))
    ends = np.array([a, b])
    h = foil.off(ends, x0(ends) + foil.half(ends, x0(ends)) / foil.c(ends) * 1.02, 0, side)
    axis = h[1] - h[0] if axis_up or side > 0 else h[0] - h[1]
    to = part(name, h.mean(0), axis)

    def g(p):
        return x0(p) + foil.half(p, x0(p)) / foil.c(p) * 1.02
    for sign in (1, -1):
        strip(to, mat, foil, ps, g, 1.0, 5, sign, side, uv)
    rad = foil.half(ps, g(ps))
    rows = []
    for q in np.linspace(90, -90, 9):  # the round nose
        rows.append(foil.off(ps, g(ps) - rad * np.cos(np.radians(q)) / foil.c(ps), rad * np.sin(np.radians(q)), side))
    ruled(to, "airliner_seal", np.stack(rows, 1), (0, 1, 0))
    tail_edge(to, mat, foil, ps, side)
    for p, k in ((ps[0], -1), (ps[-1], 1)):
        r = np.linspace(0, 1, 7)
        x = g(p) + (1 - g(p)) * r
        nose = [foil.off(p, g(p) - foil.half(p, g(p)) * np.cos(np.radians(q)) / foil.c(p), foil.half(p, g(p)) * np.sin(np.radians(q)), side) for q in np.linspace(-70, 70, 5)]
        out = np.vstack([nose, [foil.off(p, v, foil.half(p, v), side) for v in x], [foil.off(p, v, -foil.half(p, v), side) for v in x[::-1]]])
        to.cap("airliner_inner", out, (0, 0, k) if foil.up else (side * k, 0, 0))
    # the hollow it turns in
    back = spans(a, b)
    rad = foil.half(back, g(back)) + .012
    rows = [foil.skin(back, np.sqrt(x0(back)), side)]
    for q in np.linspace(75, -75, 7):
        rows.append(foil.off(back, g(back) - rad * np.cos(np.radians(q)) / foil.c(back), rad * np.sin(np.radians(q)) * .93, side))
    rows.append(foil.skin(back, -np.sqrt(x0(back)), side))
    ruled(ROOT, "airliner_inner", np.stack(rows, 1), (0, -1, 0))
    return to


def tail_edge(to, mat, foil, ps, side):
    A = np.stack([foil.skin(ps, 1.0, side), foil.skin(ps, -1.0, side)], 1)
    ruled(to, mat, A, (0, -1, 0))


def rib(foil, p, lo, hi, side, k, n=12):
    """closes a wing at p between two shares of the chord; k: which way it looks"""
    x = lo + (hi - lo) * np.linspace(0, 1, n)
    out = np.vstack([foil.off(p, x, foil.half(p, x), side), foil.off(p, x[::-1], -foil.half(p, x[::-1]), side)])
    ROOT.cap("airliner_inner", out, (0, 0, k) if foil.up else (side * k, 0, 0))


def wing(side):
    S = "R" if side > 0 else "L"
    W, uv, mat = WING, uv_of_wing, "airliner_wing_r" if side > 0 else "airliner_wing"
    up, low = (lambda p: f.SLAT_U + 0 * p), (lambda p: f.SLAT_L + 0 * p)

    def zone(ps, lo, hi, sign, n):
        strip(ROOT, mat, W, ps, lo, hi, n, sign, side, uv)
    # what the front and the rear of the wing are made of, along the span
    cuts = sorted({1.2, f.TIP, *[q for s in f.SLATS for q in s], *[q for s in f.FLAPS for q in s], *f.AILERON, f.SLOT[2], f.SLOT[3], *[q for s in f.SPOILERS for q in s]})
    slot0, slot1 = (lambda p: (f.SLOT[0] - W.le(p)) / W.c(p)), (lambda p: (f.SLOT[1] - W.le(p)) / W.c(p))
    for a, b in zip(cuts, cuts[1:]):
        m = (a + b) / 2
        ps = spans(a, b)
        slat = any(s[0] < m < s[1] for s in f.SLATS)
        flap = any(s[0] < m < s[1] for s in f.FLAPS)
        ail = f.AILERON[0] < m < f.AILERON[1]
        spoil = any(s[0] < m < s[1] for s in f.SPOILERS)
        fu, fl = (up, low) if slat else (0.0, 0.0)
        ru, rl = (f.flap_up, f.flap_low) if flap else (lambda p: f.AILERON_X + 0 * p,) * 2 if ail else (1.0, 1.0)
        if b <= f.SLOT[2]:  # inside the body: nothing in the bay of the wheels
            for sign in (1, -1):
                zone(ps, 0.0, lambda p: (f.MAIN_BAY[0] - W.le(p)) / W.c(p), sign, 12)
                zone(ps, lambda p: (f.MAIN_BAY[1] - W.le(p)) / W.c(p), 1.0, sign, 4)
            tail_edge(ROOT, mat, W, ps, side)
            continue
        if spoil:
            zone(ps, fu, f.spoiler_front, 1, 12)
        else:
            zone(ps, fu, ru, 1, 14)
        if f.SLOT[2] <= a and b <= f.SLOT[3]:
            zone(ps, fl, slot0, -1, 12)
            zone(ps, slot1, rl, -1, 2)
        else:
            zone(ps, fl, rl, -1, 14)
        if not flap and not ail:
            tail_edge(ROOT, mat, W, ps, side)
        if slat:  # the fixed nose behind the slats
            A = W.off(ps, f.SLAT_U, W.half(ps, f.SLAT_U) - .0, side)
            D = W.off(ps, f.SLAT_L, -W.half(ps, f.SLAT_L), side)
            B, C = W.off(ps, .062, W.half(ps, .062) * .72, side), W.off(ps, .022, W.half(ps, .03) * -.05, side)
            ruled(ROOT, "airliner_metal", curve(A, B, C, D, 10), (0, 1, .3))
        if flap:  # the hollow the flaps slide out of: a thin lip above, then the rear spar
            A = W.skin(ps, np.sqrt(f.flap_up(ps)), side)
            A2 = W.off(ps, f.flap_up(ps), W.half(ps, f.flap_up(ps)) - .018, side)
            x = f.spoiler_front(ps) if spoil else f.flap_low(ps)
            if spoil:
                x = f.flap_low(ps) - .0
                rows = np.stack([W.off(ps, f.spoiler_front(ps), W.half(ps, f.spoiler_front(ps)), side), W.off(ps, f.spoiler_front(ps), W.half(ps, f.spoiler_front(ps)) - .055, side),
                                 W.off(ps, np.maximum(x - .012, f.spoiler_front(ps) + .004), W.half(ps, x) - .075, side), W.off(ps, x - .010, -W.half(ps, x) * .5, side), W.skin(ps, -np.sqrt(f.flap_low(ps)), side)], 1)
            else:
                rows = np.stack([A, A2, W.off(ps, x + .02, W.half(ps, x + .02) - .03, side), W.off(ps, x - .010, 0, side), W.skin(ps, -np.sqrt(f.flap_low(ps)), side)], 1)
            ruled(ROOT, "airliner_inner", rows, (0, -1, .2))
    # a second skin just inside: where pieces of the outer one meet, no light shines through
    for sign, x0 in ((1, .19), (-1, .10)):
        strip(ROOT, mat, W, np.linspace(f.SLOT[3] + .02, f.TIP, 50), x0, .57, 14, sign, side, uv, -.010)
    for a, b in f.SLATS:
        for p, k in ((a, 1), (b, -1)):
            rib(W, p, 0.0008, f.SLAT_U, side, k)
    for a, b in f.FLAPS:
        for p, k in ((a, 1), (b, -1)):
            rib(W, p, f.flap_low(p) - .02, 1.0 if p < 3 else f.flap_up(p), side, k)
    for p, k in ((f.AILERON[0], 1), (f.AILERON[1], -1)):
        rib(W, p, .70, 1.0 if k < 0 else f.AILERON_X, side, k)
    # the slot of the main leg
    q = [(f.SLOT[0], f.SLOT[2]), (f.SLOT[1], f.SLOT[2]), (f.SLOT[1], f.SLOT[3]), (f.SLOT[0], f.SLOT[3])]
    ring = [(s0 + (s1 - s0) * t, p0 + (p1 - p0) * t) for (s0, p0), (s1, p1) in zip(q, q[1:] + q[:1]) for t in np.arange(6) / 6]
    lo = np.array([W.skin(p, -np.sqrt((s - W.le(p)) / W.c(p)), side) for s, p in ring])
    hi = np.array([W.off(p, (s - W.le(p)) / W.c(p), W.half(p, (s - W.le(p)) / W.c(p)) - .03, side) for s, p in ring])
    P = np.stack([np.vstack([lo, lo[:1]]), np.vstack([hi, hi[:1]])])[:, 6:]  # open towards the body
    c = hi.mean(0)
    ROOT.grid("airliner_bay", P, flip=np.cross(P[1, 0] - P[0, 0], P[0, 1] - P[0, 0]) @ (c - P[0, 0]) < 0)
    ROOT.cap("airliner_bay", hi, (0, 0, -1))

    slats, flaps = part("Slats_" + S, (side * 9.6, -16.6, 3.0)), None
    for i, (a, b) in enumerate(f.SLATS):
        ps = spans(a + GAP * 2, b - GAP * 2)
        r = np.r_[np.linspace(-np.sqrt(f.SLAT_L), 0, 5), np.linspace(0, np.sqrt(f.SLAT_U) - .002, 12)[1:]]
        G = np.broadcast_to(r, (len(ps), len(r)))
        pp = np.broadcast_to(ps[:, None], G.shape)
        P, N = W.skin(pp, G, side), W.normal(pp, G, side)
        k = np.cross(P[1:, :-1] - P[:-1, :-1], P[:-1, 1:] - P[:-1, :-1])
        slats.grid("airliner_slat", P, uv=uv(pp, np.maximum(G, 0.01)), N=N, flip=np.sum(k * N[:-1, :-1]) < 0)
        A = W.skin(ps, r[-1], side)
        D = W.skin(ps, r[0], side)
        B, C = W.off(ps, .055, W.half(ps, .055) * .82, side), W.off(ps, .012, W.half(ps, .03) * -.05, side)
        ruled(slats, "airliner_metal", curve(A, B, C, D, 8), (0, -1, -.3))
        for p, k in ((ps[0], -1), (ps[-1], 1)):
            inner = curve(*[q[None] for q in (W.skin(p, r[-1], side), W.off(p, .055, W.half(p, .055) * .82, side), W.off(p, .012, W.half(p, .03) * -.05, side), W.skin(p, r[0], side))], 8)[0]
            out = W.skin(np.full(9, p), np.linspace(r[0], r[-1], 9), side)
            ruled(slats, "airliner_metal", np.stack([out, inner[::-1]], 0), (side * k, 0, 0))
        for p in np.linspace(a + .3, b - .3, 2):  # tracks that carry it
            y, z = W.off(p, .05, 0, side)[1:]
            slats.box("airliner_steel", (side * p - .02, y - .42, z - .045), (side * p + .02, y + .10, z + .045), .008)
    lead = unit(WING.skin(16.0, 0, 1) - WING.skin(3.0, 0, 1)) * [side, 1, 1]
    lead = lead * side
    keys = []
    for t in np.linspace(0, 1, 9):
        m = spin(lead, np.radians(-23.0 * t))
        c = np.array([side * 9.6, -(WING.le(9.6) + .20 * WING.c(9.6)), WING.h(9.6) - .24 * WING.c(9.6)])
        keys.append((t, m, c - m @ c))
    slats.clips["Slats_" + S] = keys

    for i, (a, b) in enumerate(f.FLAPS):
        ps = spans(a + GAP * 2, b - GAP * 2)
        flap = part("Flap_%s_%s" % (("Inner", "Outer")[i], S), W.off((a + b) / 2, f.flap_low((a + b) / 2), 0, side))
        xu, xl = lambda p: f.flap_up(p) + .004, lambda p: f.flap_low(p) + .006
        strip(flap, mat, W, ps, xu, 1.0, 5, 1, side, uv)
        strip(flap, mat, W, ps, lambda p: xl(p) + .05, 1.0, 6, -1, side, uv)
        nose = [W.skin(ps, np.sqrt(xu(ps)), side), W.off(ps, xu(ps) - .02, W.half(ps, xu(ps)) - .030, side), W.off(ps, xl(ps) + .06, W.half(ps, xl(ps) + .06) * .45, side), W.off(ps, xl(ps) + .012, -W.half(ps, xl(ps)) * .10, side),
                W.off(ps, xl(ps), -W.half(ps, xl(ps)) * .50, side), W.off(ps, xl(ps) + .012, -W.half(ps, xl(ps)) * .86, side), W.skin(ps, -np.sqrt(xl(ps) + .05), side)]
        ruled(flap, "airliner_metal", np.stack(nose, 1), (0, 1, .4))
        tail_edge(flap, mat, W, ps, side)
        for e, k in ((0, -1), (-1, 1)):
            p = ps[e]
            u, l_ = np.linspace(xu(p), 1, 5), np.linspace(1, xl(p) + .05, 6)
            out = np.vstack([[q[e] for q in nose[::-1]], W.off(p, u, W.half(p, u), side)[1:], W.off(p, l_, -W.half(p, l_), side)[:-1]])
            flap.cap("airliner_metal", out, (side * k, 0, 0))
        n0, n1 = W.off(a, f.flap_low(a), 0, side), W.off(b, f.flap_low(b), 0, side)
        ax = unit(n1 - n0) * side
        c = (n0 + n1) / 2
        ch = float(np.mean(f.flap_chord(ps)))
        keys = []
        for t in np.linspace(0, 1, 13):
            m = spin(ax, np.radians(35.0 * t ** 1.35))
            d = np.array([0, -.30 * ch * (1 - (1 - t) ** 1.7), -.075 * ch * t])
            keys.append((t, m, c - m @ c + d))
        flap.clips["Flaps_" + S] = keys
        for p in ((4.62,) if i == 0 else (8.35, 11.65)):  # covers of the tracks: the front stays, the rear goes with the flap
            fairing(p, side, flap)

    n = part("Spoilers_" + S, W.off(8, .6, 0, side))
    for i, (a, b) in enumerate(f.SPOILERS):
        ps = spans(a + GAP * 1.5, b - GAP * 1.5)
        x0, x1 = lambda p: f.spoiler_front(p) + .003, lambda p: f.flap_up(p)
        h = W.skin(np.array([a, b]), np.sqrt(x0(np.array([a, b]))), side)
        sp = part("Spoiler_%s%d" % (S, i + 1), h.mean(0), (h[1] - h[0]) * side)
        strip(sp, mat, W, ps, x0, x1, 4, 1, side, uv)
        under = [W.skin(ps, np.sqrt(x0(ps)), side), W.skin(ps, np.sqrt(x0(ps)), side, -.035), W.skin(ps, np.sqrt(x1(ps)), side, -.014), W.skin(ps, np.sqrt(x1(ps)), side)]
        ruled(sp, "airliner_metal", np.stack(under, 1), (0, 0, -1))
        for e, k in ((0, -1), (-1, 1)):
            sp.cap("airliner_metal", np.array([q[e] for q in under]), (side * k, 0, 0))
        for p in (ps[0] + .3, ps[-1] - .3):  # hinge arms and the ram below
            q = W.skin(p, np.sqrt(x0(p) + .4 * (x1(p) - x0(p))), side, -.05)
            sp.box("airliner_steel", q - [.012, .16, .02], q + [.012, .12, .02], .004)
    PARTS.remove(n)

    closed_surface("Aileron_" + S, W, side, *f.AILERON, f.AILERON_X, uv, mat)
    sharklet(side)
    for x in (.78, .86, .94):  # static wicks
        pass
    for p in (13.4, 14.6, 15.8):
        q = W.skin(p, 1.0, side)
        ROOT.tube("airliner_seal", [q + [0, .02, 0], q + [0, -.13, -.004]], .0035, 5)


def fairing(p, side, flap):
    c = WING.c(p)
    y0 = -(WING.le(p) + c * (f.flap_low(p) - 1.05 / c))
    l = 2.35 if p < 6 else 2.05 if p < 10 else 1.75
    split = 1.10 / l

    def ring(d, n=20):
        w = .155 * np.sin(np.pi * np.clip(d, 0, 1) ** .72) ** .62 + .004
        h = 1.30 * w
        x = (-y0 + d * l - WING.le(p)) / c
        z = WING.off(p, min(x, .995), -WING.half(p, min(x, .995)), side)[2] - .11 * np.sin(np.pi * min(d, 1) ** .8) - max(0, x - 1) * c * .05
        a = np.arange(n) * 2 * np.pi / n
        return np.stack([side * p + w * np.cos(a), np.full(n, y0 - d * l), z + h * np.sin(a)], 1)
    d = np.linspace(0, split - .006, 9)
    ROOT.loft("airliner_grey", [ring(q) for q in d], (True, True))
    flap.loft("airliner_grey", [ring(q) for q in np.linspace(split, 1, 12)], (True, True))


def sharklet(side):
    """swept-up tip: a bend, then a blade that leans out a little"""
    W = WING
    rings, uvs = [], []
    rs = np.r_[np.linspace(1, 0, 13), np.linspace(0, -1, 13)[1:]]
    p0, z0, c0 = f.TIP, float(W.h(f.TIP)), float(W.c(f.TIP))
    le0 = float(W.le(f.TIP))
    x, z, le, bend = p0, z0, le0, np.radians(6.5)
    steps = [(.0, 6.5)] + [(.085, 6.5 + 70 * (i + 1) / 11) for i in range(11)] + [(.19, 76.5)] * 9 + [(.05, 76.5), (.03, 76.5), (.015, 76.5)]
    along = 0.0
    total = sum(q[0] for q in steps)
    for k, (d, ang) in enumerate(steps):
        a = np.radians(ang)
        x, z, along = x + d * np.cos(a), z + d * np.sin(a), along + d
        le += d * (.53 + .55 * min(1, along / .9))
        t = along / total
        c = c0 * (1 - .60 * t ** 1.05)
        if t > .93:  # the tip is cut round
            cut = (t - .93) / .07
            le += .10 * cut * c
            c *= 1 - .45 * cut ** 2
        th = .106 - .03 * t
        r = np.abs(rs)
        h = np.sign(rs) * naca_c(r ** 2, th) * c + 4 * .006 * r ** 2 * (1 - r ** 2) * c * (1 - t)
        h = h + (W.mean(f.TIP, r ** 2) - 4 * .006 * r ** 2 * (1 - r ** 2) * c0) * max(0, 1 - along / .4) * (c / c0)
        rings.append(np.stack([side * (x - h * np.sin(a)), -(le + r ** 2 * c), z + h * np.cos(a)], 1))
        uvs.append(f._area(f.AREA_FIN, .02 + .16 * r ** 2, np.full(len(rs), .04 + .22 * (1 - t))) if along > .5 else f._area(f.AREA_FIN, .02 + .16 * r ** 2, np.full(len(rs), .04 + .22 * (1 - t))))
    R = np.array(rings)
    TIPS[side] = R[-1].mean(0) - [0, .25, 0]
    ROOT.loft("airliner_tail", R, (False, True), uv=np.concatenate([np.array(uvs), np.array(uvs)[:, :1]], 1))


def naca_c(x, t):
    return f.naca(x, t)


def tails():
    for side in (-1, 1):
        S = "R" if side > 0 else "L"
        a, b = f.ELEVATOR
        for lo, hi, cut in ((.25, a, 1.0), (a, b, f.ELEVATOR_X), (b, 6.12, 1.0)):
            ps = spans(lo, hi)
            for sign in (1, -1):
                strip(ROOT, "airliner_tail", TAIL, ps, 0.0, cut, 16, sign, side, uv_of_tail)
            if cut == 1.0:
                tail_edge(ROOT, "airliner_tail", TAIL, ps, side)
        rib(TAIL, a, .66, 1.0, side, 1)
        rib(TAIL, b, .66, 1.0, side, -1)
        tip(TAIL, 6.12, 6.24, side, uv_of_tail, "airliner_tail")
        closed_surface("Elevator_" + S, TAIL, side, a, b, f.ELEVATOR_X, uv_of_tail, "airliner_tail")
        for p in (4.2, 5.0, 5.7):
            q = TAIL.skin(p, 1.0, side)
            ROOT.tube("airliner_seal", [q + [0, -.0, 0], q + [0, -.001, 0]], .001, 4)
    a, b = f.RUDDER
    for lo, hi, cut in ((-.35, a, 1.0), (a, b, f.RUDDER_X), (b, 6.0, 1.0)):
        ps = spans(lo, hi, .3)
        for sign in (1, -1):
            strip(ROOT, "airliner_tail", FIN, ps, 0.0, cut, 18, sign, 1, uv_of_fin)
        if cut == 1.0:
            tail_edge(ROOT, "airliner_tail", FIN, ps, 1)
    rib(FIN, a, .66, 1.0, 1, 1)
    rib(FIN, b, .66, 1.0, 1, -1)
    tip(FIN, 6.0, 6.10, 1, uv_of_fin, "airliner_tail")
    closed_surface("Rudder", FIN, 1, a, b, f.RUDDER_X, uv_of_fin, "airliner_tail", axis_up=True)


def tip(foil, p0, p1, side, uv, mat):
    """rounds off the end of a tail surface"""
    rs = np.r_[np.linspace(1, 0, 13), np.linspace(0, -1, 13)[1:]]
    rows, us = [], []
    for t in np.linspace(0, 1, 7):
        p = p0 + (p1 - p0) * np.sin(t * np.pi / 2)
        k = np.cos(t * np.pi / 2)
        x = rs ** 2
        x = x * (.97 + .03 * k) + .012 * (1 - k)
        rows.append(foil.off(np.full(len(rs), p), x, np.sign(rs) * foil.half(p0, rs ** 2) * k, side))
        us.append(uv(np.full(len(rs), p0), np.abs(rs)))
    P = np.array(rows)
    d = foil.off(p1, .4, 0, side) - foil.off(p0 - 1, .4, 0, side)
    n = np.cross(P[1:, :-1] - P[:-1, :-1], P[:-1, 1:] - P[:-1, :-1])
    mid = P.mean((0, 1)) - d * .2
    ROOT.grid(mat, P, uv=np.array(us), flip=np.sum(n * (P[:-1, :-1] - mid)) < 0)


# ---------------------------------------------------------------- engines

ENGINE = (5.75, 10.62, 1.83)  # across, how far behind the nose the intake lies, height


def engine(side):
    S = "R" if side > 0 else "L"
    c = np.array([side * ENGINE[0], -ENGINE[1], ENGINE[2]])
    from scipy.interpolate import PchipInterpolator as Smooth
    out = Smooth([0, .03, .10, .25, .55, 1.0, 1.7, 2.5, 3.2, 3.62], [1.045, 1.092, 1.130, 1.172, 1.215, 1.240, 1.245, 1.205, 1.105, 1.010])
    inn = Smooth([0, .02, .08, .2, .4, .7, .95], [1.045, 1.012, .985, .972, .978, .995, 1.0])

    def ring(d, r, n=73, droop=0.0):
        a = np.linspace(0, 2 * np.pi, n)
        flat = np.where(np.sin(a) < 0, 1 - .035 * np.sin(a) ** 2, 1.0)  # a little flat below
        return np.stack([c[0] + r * np.cos(a), np.full(n, c[1] - d) + .06 * np.sin(a) * max(0, 1 - d / 1.2), c[2] + r * np.sin(a) * flat], 1)

    def shell(mat, prof, n=73, outward=True, uv=None):
        P = np.array([ring(d, r, n) for d, r in prof])
        U = None
        if uv:
            a = np.degrees(np.linspace(0, 2 * np.pi, n))
            U = np.array([f.uv_cowl(d, a) for d, _ in prof])
        ROOT.grid(mat, P, uv=U, flip=outward)
    lip = [(d, float(out(d))) for d in (.25, .18, .10, .05, .02, .005, 0)] + [(d, float(inn(d))) for d in (.004, .012, .03, .08, .16, .24)]
    shell("airliner_chrome", lip[::-1], outward=True)
    shell("airliner_tail", [(d, float(out(d))) for d in np.linspace(.25, 3.62, 26)], uv=True)
    shell("airliner_duct", [(d, float(inn(d))) for d in np.linspace(.24, .95, 8)], outward=False)
    shell("airliner_metal_dark", [(3.62, 1.010), (3.625, .995), (3.3, 1.00), (2.6, 1.02)], outward=False)
    # behind the fan: vanes, then the core
    shell("airliner_soot", [(.95, 1.0), (1.25, 1.0)], outward=False)
    P = np.array([ring(1.25, .30), ring(1.25, 1.02)])
    ROOT.grid("airliner_soot", P, flip=np.cross(P[1, 0] - P[0, 0], P[0, 1] - P[0, 0])[1] < 0)
    for k in range(30):
        a = k * 2 * np.pi / 30
        u, w = np.array([np.cos(a), 0, np.sin(a)]), np.array([-np.sin(a), 0, np.cos(a)])
        o = c + [0, -1.05, 0]
        ruled2 = np.array([[o + u * r + w * .03 + [0, .06, 0], o + u * r - w * .02 + [0, -.10, 0]] for r in (.42, .72, 1.0)])
        ROOT.grid("airliner_metal_dark", ruled2)
        ROOT.grid("airliner_metal_dark", ruled2, flip=True)
    P = np.array([ring(2.75, .60), ring(2.75, 1.02)])
    ROOT.grid("airliner_soot", P, flip=np.cross(P[1, 0] - P[0, 0], P[0, 1] - P[0, 0])[1] > 0)
    shell("airliner_engine", [(2.70, .66), (3.1, .73), (3.5, .73), (3.95, .66), (4.45, .545), (4.75, .475)], 61)
    shell("airliner_hot", [(4.75, .475), (4.752, .462), (4.5, .475), (4.2, .50)], 61, False)
    P = np.array([ring(4.25, .10, 41), ring(4.25, .52, 41)])
    ROOT.grid("airliner_soot", P, flip=np.cross(P[1, 0] - P[0, 0], P[0, 1] - P[0, 0])[1] > 0)
    shell("airliner_hot", [(4.2, .30), (4.55, .335), (4.85, .27), (5.2, .13), (5.36, .045), (5.38, .002)], 41)
    # fan
    fan = part("Fan_" + S, c + [0, -.62, 0], (1, 0, 0))
    n = 18
    for k in range(n):
        a0 = k * 2 * np.pi / n
        G = []
        for r in np.linspace(.27, .972, 9):
            t = (r - .27) / .702
            pitch = np.radians(18 + 44 * t ** .9)  # from along the engine to nearly across it
            ch = .30 + .09 * np.sin(np.pi * min(1, t * .8 + .1))
            sweep = -.05 * np.sin(np.pi * t) + .07 * t ** 3
            row = []
            for q in np.linspace(-.5, .5, 7):
                camber = .05 * (1 - (2 * q) ** 2)
                ax = -(q * np.cos(pitch) - camber * np.sin(pitch)) * ch + -sweep
                ta = (q * np.sin(pitch) + camber * np.cos(pitch)) * ch
                a = a0 + ta / r * -1
                row.append((r, ax, a, .013 * (1 - .6 * t) * np.sqrt(max(0, 1 - (2 * q) ** 2)) + .0008))
            G.append(row)
        G = np.array(G)
        for sgn in (1, -1):
            a = G[..., 2] + sgn * G[..., 3] / G[..., 0]
            P = fan.origin + np.stack([G[..., 0] * np.cos(a), G[..., 1], G[..., 0] * np.sin(a)], -1)
            nn = np.cross(P[1:, :-1] - P[:-1, :-1], P[:-1, 1:] - P[:-1, :-1])
            tang = np.stack([-np.sin(a), 0 * a, np.cos(a)], -1)[:-1, :-1] * sgn
            fan.grid("airliner_fan", P, flip=np.sum(nn * tang) < 0)
    fan.lathe("airliner_spinner", fan.origin + [0, .40, 0], (0, -1, 0), [(0, .002), (.03, .055), (.10, .125), (.20, .195), (.32, .250), (.44, .275), (.56, .28)], 36)
    sp = []
    for t in np.linspace(0, 1, 40):  # the white swirl
        d = .05 + .30 * t
        r = float(np.interp(d, [0, .03, .10, .20, .32, .44], [.002, .055, .125, .195, .25, .275])) + .0015
        a = 2 * np.pi * 1.15 * t
        w = .020 + .012 * np.sin(np.pi * t)
        d2 = d + w
        r2 = float(np.interp(d2, [0, .03, .10, .20, .32, .44], [.002, .055, .125, .195, .25, .275])) + .0015
        sp.append([fan.origin + [r * np.cos(a), .40 - d, r * np.sin(a)], fan.origin + [r2 * np.cos(a), .40 - d2, r2 * np.sin(a)]])
    ruled(fan, "airliner_white", np.array(sp)[:12], unit(np.mean(np.array(sp)[:12], (0, 1)) - fan.origin - [0, .1, 0]))
    P = np.array(sp)
    fan.grid("airliner_white", P)
    fan.grid("airliner_white", P, flip=True)
    # pylon
    rs = []
    for y, w, z0, z1 in ((11.55, .02, 3.02, 3.05), (11.9, .10, 2.90, 3.14), (12.6, .17, 2.8, 3.27), (13.6, .20, 2.55, 3.36), (14.5, .21, 2.45, 3.24), (15.4, .20, 2.42, 2.98), (16.4, .14, 2.45, 2.85), (17.3, .03, 2.58, 2.76)):
        a = np.arange(16) * 2 * np.pi / 16
        rs.append(np.stack([c[0] + w * np.sign(np.cos(a)) * np.abs(np.cos(a)) ** .5, np.full(16, -y), (z0 + z1) / 2 + (z1 - z0) / 2 * np.sign(np.sin(a)) * np.abs(np.sin(a)) ** .7], 1))
    ROOT.loft("airliner_white", rs)
    # strake on the inner side
    a = np.radians(38)
    u = np.array([-side * np.cos(a), 0, np.sin(a)])
    P = [c + u * (float(out(1.05)) - .01) + [0, -1.05, 0], c + u * (float(out(1.9)) - .01) + [0, -1.9, 0], c + u * (float(out(1.9)) + .20) + [0, -1.9, 0], c + u * (float(out(1.7)) + .20) + [0, -1.62, 0]]
    ROOT.plate("airliner_white", P, .012, .003)


# ---------------------------------------------------------------- landing gear

def wheel(to, at, r, w, out, holes=9, brake=True):
    """a tyre and its hub; the axle lies across. out: which side looks outwards"""
    at = np.asarray(at, float)
    x = (out, 0, 0)
    h = w / 2
    g = .009 * r / .58
    tread = [(-h * .62, r * .985)]
    for k in (-.42, -.14, .14, .42):  # grooves
        tread += [(k * w - .012, r), (k * w - .010, r - g), (k * w + .010, r - g), (k * w + .012, r)]
    tread += [(h * .62, r * .985)]
    side_ = [(h * .84, r * .955), (h * .97, r * .88), (h * 1.0, r * .78), (h * .95, r * .66), (h * .80, r * .575), (h * .72, r * .555)]
    prof = [(-d, q) for d, q in side_[::-1]] + tread + side_
    to.lathe("airliner_tyre", at, x, prof, 48, False)
    rim_ = [(h * .72, r * .555), (h * .80, r * .545), (h * .80, r * .505), (h * .58, r * .48), (h * .34, r * .42), (h * .30, r * .30), (h * .42, r * .20), (h * .62, r * .175), (h * .66, r * .15), (h * .68, 0.001)]
    to.lathe("airliner_wheel", at, x, rim_, 48, False)
    to.lathe("airliner_wheel", at, (-out, 0, 0), [(h * .72, r * .555), (h * .80, r * .54), (h * .5, r * .50), (h * .1, r * .48)], 40, False)
    for k in range(holes):
        a = k * 2 * np.pi / holes
        q = at + np.array([out * h * .325, r * .362 * np.cos(a), r * .362 * np.sin(a)])
        to.lathe("airliner_soot", q, x, [(0, r * .046), (h * .012, r * .046)], 10)
        a += np.pi / holes
        q = at + np.array([out * h * .52, r * .455 * np.cos(a), r * .455 * np.sin(a)])
        to.lathe("airliner_steel", q, x, [(0, r * .024), (h * .10, r * .024), (h * .13, r * .012)], 6)
    if brake:
        to.lathe("airliner_brake", at, (-out, 0, 0), [(-.02, r * .42), (0, r * .45), (h * .25, r * .45), (h * .26, r * .42), (h * .34, r * .42), (h * .35, r * .45), (h * .55, r * .45), (h * .56, r * .42), (h * .64, r * .42), (h * .65, r * .45), (h * .82, r * .45), (h * .9, r * .2)], 32)
        for k in range(7):  # pistons
            a = k * 2 * np.pi / 7
            q = at + np.array([-out * h * .82, r * .34 * np.cos(a), r * .34 * np.sin(a)])
            to.lathe("airliner_steel", q, (-out, 0, 0), [(0, r * .055), (h * .22, r * .055), (h * .26, r * .04)], 12)


def links(to, y0, z0, z1, side, w0, w1, reach, mat="airliner_gear"):
    """the two arms behind a leg that keep its wheels straight"""
    x = 0 if side is None else side
    k = np.array([x, y0 - reach, (z0 + z1) / 2])
    for z, s in ((z0, 1), (z1, -1)):
        a = np.array([x, y0, z])
        d = unit(k - a)
        n = unit(np.cross(d, (1, 0, 0)))
        for q in (-1, 1):  # each arm is an A of two bars and a web
            to.tube(mat, [a + [q * w0, 0, 0], (a + k) / 2 + [q * (w0 + w1) / 2, 0, 0], k + [q * w1, 0, 0]], [.030, .024, .026], 10)
        to.plate(mat, [a + [w0, 0, 0] + d * .04, a + [-w0, 0, 0] + d * .04, k + [-w1, 0, 0] - d * .04, k + [w1, 0, 0] - d * .04], .016, .003)
        to.rod("airliner_steel", a - [w0 + .05, 0, 0], a + [w0 + .05, 0, 0], .022, 12, .004)
    to.rod("airliner_steel", k - [w1 + .05, 0, 0], k + [w1 + .05, 0, 0], .024, 12, .004)


SWING = 13  # keys while a leg swings
T_OPEN, T_MOVE0, T_MOVE1 = .26, .22, .80  # of the clip, which runs from up (0) to down (1)


def smooth(t):
    t = np.clip(t, 0, 1)
    return t * t * (3 - 2 * t)


def down(t):
    """how far down a leg is at this moment of the clip"""
    return smooth((t - T_MOVE0) / (T_MOVE1 - T_MOVE0))


def opened(t, stays=False):
    o = smooth(t / T_OPEN)
    return o if stays else o * (1 - smooth((t - .78) / .22))


TIMES = np.linspace(0, 1, 41)


def main_gear(side):
    S = "R" if side > 0 else "L"
    pivot = np.array([side * 3.80, -17.56, 2.60])
    foot = np.array([side * 3.80, -17.71, .585])
    leg = part("Gear_Main_" + S, pivot, (1, 0, 0))
    up = np.radians(88) * side

    def pose(d):  # d: 1 down, 0 up
        m = spin((0, 1, 0), up * (1 - d))
        return m, pivot - m @ pivot
    clip = "Gear"
    leg.clips[clip] = [(t, *pose(down(t))) for t in TIMES]
    x = side * 3.80
    ax = unit(foot - pivot)
    G, C = "airliner_gear", "airliner_chrome"
    leg.lathe(G, pivot - ax * .10, ax, [(0, .10), (.02, .118), (.42, .122), (.44, .128), (.50, .128), (.52, .120), (1.12, .120), (1.14, .134), (1.24, .134), (1.27, .118), (1.30, .098)], 32)
    leg.rod(G, pivot + [0, .27, .0], pivot - [0, .27, .0], .085, 20, .015)
    for q in (-1, 1):
        leg.box(G, pivot + [-.09, q * .13 - .035, -.36], pivot + [.09, q * .13 + .035, .04], .02)
        leg.rod("airliner_steel", pivot + [0, q * .27, 0], pivot + [0, q * .30, 0], .055, 16, .006)
    leg.lathe(C, pivot + ax * 1.18, ax, [(0, .092), (.55, .092)], 28)
    leg.lathe(G, pivot + ax * 1.68, ax, [(0, .094), (.02, .115), (.22, .125), (.34, .13), (.44, .11), (.47, .06)], 28)
    leg.rod(G, foot - [.60, 0, 0], foot + [.60, 0, 0], .062, 20, .01)
    y = -17.71 + .16
    links(leg, y - .27, 1.30, .74, x, .10, .05, .29)
    leg.box(G, (x - .12, y - .32, 1.24), (x + .12, y - .12, 1.36), .015)
    leg.box(G, (x - .12, y - .32, .68), (x + .12, y - .12, .80), .015)
    for q in (-1, 1):
        w = np.array([x + q * .42, -17.71, .585])
        wh = part("Wheel_Main_%s%d" % (S, 1 if q < 0 else 2), w, (1, 0, 0), leg)
        wheel(wh, w, .585, .39, q)
    # hoses, wires, clamps
    for k, (dx, m, r) in enumerate(((.10, "airliner_hose", .011), (-.10, "airliner_hose", .011), (.05, "airliner_steel", .008), (-.05, "airliner_steel", .008))):
        p = [pivot + ax * .1 + [dx * .8, .132, 0], pivot + ax * .7 + [dx * .8, .135, 0], pivot + ax * 1.2 + [dx, .165, 0]]
        if k < 2:
            p += [pivot + ax * 1.36 + [dx * 1.5, .27, 0], pivot + ax * 1.60 + [dx * 1.6, .24, 0], foot + [dx * 2.0, .13, .10], foot + [dx * 2.6, .07, .06]]
        else:
            p += [pivot + ax * 1.28 + [dx, .150, 0]]
        leg.tube(m, bend(p), r, 8)
    for d in (.35, .68, 1.0):
        leg.lathe("airliner_steel", pivot + ax * d, ax, [(0, .1), (0, .130), (.025, .130), (.025, .1)], 28, False)
        leg.box("airliner_steel", pivot + ax * d + [-.10, .10, -.02], pivot + ax * d + [.10, .148, .005], .004)
    leg.box("airliner_white", pivot + ax * .86 + [-.05, -.130, -.04], pivot + ax * .86 + [.05, -.122, .04], .002)  # data plate

    # the cover on the leg closes the slot in the wing
    cover = np.array([(s, p) for s, p in [(f.SLOT[0] + .008, f.SLOT[2] + .08), (f.SLOT[1] - .008, f.SLOT[2] + .08), (f.SLOT[1] - .008, f.SLOT[3] - .008), (f.SLOT[0] + .008, f.SLOT[3] - .008)]])
    m, _ = pose(0)
    leg.move = (m.T, pivot - m.T @ pivot)
    ps = spans(cover[0, 1], cover[2, 1], .16)
    xs = np.linspace(f.SLOT[0] + .008, f.SLOT[1] - .008, 7)
    r = -np.sqrt((xs[None] - WING.le(ps)[:, None]) / WING.c(ps)[:, None])
    pp = np.broadcast_to(ps[:, None], r.shape)
    P, N = WING.skin(pp, r, side), WING.normal(pp, r, side)
    n = np.cross(P[1:, :-1] - P[:-1, :-1], P[:-1, 1:] - P[:-1, :-1])
    fl = np.sum(n * N[:-1, :-1]) < 0
    leg.grid("airliner_wing", P, uv=uv_of_wing(pp, r), N=N, flip=fl)
    Q = P - N * .022
    leg.grid("airliner_bay", Q, flip=not fl)
    edge = lambda A: np.vstack([A[0], A[1:, -1], A[-1, -2::-1], A[-2:0:-1, 0]])
    a, b = edge(P), edge(Q)
    leg.grid("airliner_metal", np.stack([np.vstack([a, a[:1]]), np.vstack([b, b[:1]])]), flip=np.cross(b[0] - a[0], a[1] - a[0]) @ (a[0] - P.mean((0, 1))) < 0)
    for i in range(1, len(ps) - 1, 3):  # stiffeners
        c = Q[i].mean(0)
        leg.box("airliner_bay", c - [.012, .24, .0], c + [.012, .24, .035], .004)
    for i in (2, len(ps) - 3):  # arms to the leg
        c = Q[i].mean(0)
        leg.rod(G, c + [0, .08, 0], (c[0], pivot[1] - .02, pivot[2] - side * 0 + (-.10)), .02, 10)
        leg.rod(G, c + [0, -.12, 0], (c[0], pivot[1] - .02, pivot[2] - .10), .02, 10)
    leg.move = None

    # the folding side stay: two links whose elbow swings forward
    at0 = pivot + ax * .86
    leg.box(G, at0 + [-.17, -.05, -.06], at0 + [.17, .05, .06], .02)
    stay(S, clip, np.array([side * 2.60, -17.55, 2.45]), at0 - [side * .11, 0, 0], .72, pose, (0, 1, 0), .045)
    # the ram that lifts the leg: a cylinder on the wing and a rod on the leg
    ram(S, clip, np.array([side * 2.9, -17.80, 2.52]), pivot + ax * .34 + [0, -.19, 0], pose, side)
    leg.box(G, pivot + ax * .34 + [-.04, -.24, -.05], pivot + ax * .34 + [.04, -.08, .05], .012)

    # the big door under the belly
    b0, b1, a0, a1 = f.MAIN_BAY
    door("Door_Main_" + S, BELLY, b0, b1, side * a0, side * a1, side * a0, np.radians(86) * side, lambda t: opened(t), f.uv_belly, "airliner_tail", clip, n=18, thick=.022, gap=.01)


def stay(S, clip, fixed, at0, l1, pose, fold, wide=.055, cross=(.25, .5, .75)):
    """two links from the airframe to a leg, straight when it is down; `fold`: which way their elbow goes"""
    G, fold = "airliner_gear", np.asarray(fold, float)
    l2 = np.linalg.norm(at0 - fixed) - l1 + .004
    poses = []
    for t in TIMES:
        mm, d = pose(down(t))
        q = mm @ at0 + d
        D = np.linalg.norm(q - fixed)
        assert abs(l1 - l2) < D, (S, D, l1, l2)
        u = (q - fixed) / D
        e = (l1 ** 2 - l2 ** 2 + D ** 2) / (2 * D)
        w = unit(fold - u * (u @ fold))
        poses.append((q, fixed + u * e + w * np.sqrt(max(0, l1 ** 2 - e ** 2)), w))
    q1, e1, f1 = poses[-1]
    A, B = part("Stay_Upper_" + S, fixed), part("Stay_Lower_" + S, e1)

    def frame(a, b, w):
        x_ = unit(b - a)
        z_ = unit(np.cross(x_, w))
        return np.stack([x_, np.cross(z_, x_), z_], 1)
    F1, F2 = frame(fixed, e1, f1), frame(e1, q1, f1)
    A.clips[clip], B.clips[clip] = [], []
    for t, (q, e, w) in zip(TIMES, poses):
        m = frame(fixed, e, w) @ F1.T
        A.clips[clip].append((t, m, fixed - m @ fixed))
        m = frame(e, q, w) @ F2.T
        B.clips[clip].append((t, m, e - m @ e1))
    for to, a, b, F in ((A, fixed, e1, F1), (B, e1, q1, F2)):
        for q in (-1, 1):
            o = F[:, 2] * q * wide
            to.tube(G, [a + o, b + o], .030, 14)
        for t in cross:
            c = a + (b - a) * t
            to.rod(G, c - F[:, 2] * wide, c + F[:, 2] * wide, .018, 10)
        to.rod("airliner_steel", b - F[:, 2] * (wide + .025), b + F[:, 2] * (wide + .025), .032, 14, .006)
    A.rod(G, fixed - F1[:, 2] * (wide + .025), fixed + F1[:, 2] * (wide + .025), .040, 14, .008)


def bend(p, n=6):
    """a smooth line through points"""
    from scipy.interpolate import CubicSpline
    p = np.asarray(p, float)
    d = np.r_[0, np.cumsum(np.linalg.norm(np.diff(p, axis=0), axis=1))]
    return CubicSpline(d, p, axis=0)(np.linspace(0, d[-1], (len(p) - 1) * n + 1))


def ram(S, clip, fixed, moving, pose, side):
    cyl, rod = part("Ram_Cylinder_" + S, fixed), part("Ram_Rod_" + S, moving)
    q = [(lambda m, d: m @ moving + d)(*pose(down(t))) for t in TIMES]
    rest = unit(moving - fixed)
    size = np.linalg.norm(np.array(q) - fixed, axis=1)
    cyl.clips[clip], rod.clips[clip] = [], []

    def turn(v):
        a = np.cross(rest, v)
        s, c = np.linalg.norm(a), rest @ v
        return np.eye(3) if s < 1e-9 else spin(a / s, np.arctan2(s, c))
    for t, p in zip(TIMES, q):
        m = turn(unit(p - fixed))
        cyl.clips[clip].append((t, m, fixed - m @ fixed))
        rod.clips[clip].append((t, m, p - m @ moving))
    l = size.min() * .86
    cyl.rod("airliner_gear", fixed, fixed + rest * l, .048, 16, .01)
    cyl.rod("airliner_steel", fixed - [0, .07, 0], fixed + [0, .07, 0], .03, 12)
    rod.rod("airliner_chrome", moving - rest * (size.min() * .9), moving, .026, 14)
    rod.rod("airliner_steel", moving - [0, .06, 0], moving + [0, .06, 0], .034, 12)


def door(name, tube, s0, s1, a0, a1, hinge, angle, how, uv, mat, clip, n=8, thick=.030, gap=.15):
    """a door of a bay, on the skin of `tube` between s0..s1 and a0..a1, about the edge at angle `hinge`"""
    g = .004
    ss = np.linspace(s0 + g, s1 - g, 7)
    k = np.sign(a1 - a0) * gap
    aa = np.linspace(a0 + k, a1 - k, n + 1)
    h = tube.at(np.array([s0, s1]), np.array([hinge, hinge]), -.01)
    to = part(name, h.mean(0), h[0] - h[1])
    ax = unit(h[0] - h[1])
    to.clips[clip] = []
    for t in TIMES:
        m = spin(ax, angle * how(t))
        to.clips[clip].append((t, m, h.mean(0) - m @ h.mean(0)))
    Sg, Ag = np.meshgrid(ss, aa, indexing='ij')
    P, N = tube.at(Sg, Ag), tube.normal(Sg, Ag)
    c = np.cross(P[1:, :-1] - P[:-1, :-1], P[:-1, 1:] - P[:-1, :-1])
    fl = np.sum(c * N[:-1, :-1]) < 0
    to.grid(mat, P, uv=uv(Sg, Ag), N=N, flip=fl)
    Q = P - N * thick
    to.grid("airliner_bay", Q, flip=not fl)
    edge = lambda A: np.vstack([A[0], A[1:, -1], A[-1, -2::-1], A[-2:0:-1, 0]])
    a, b = edge(P), edge(Q)
    to.grid("airliner_metal", np.stack([np.vstack([a, a[:1]]), np.vstack([b, b[:1]])]), flip=np.cross(b[0] - a[0], a[1] - a[0]) @ (a[0] - P.mean((0, 1))) < 0)
    inner = P - N * (thick + .012)  # frames on the inside
    for i in range(1, len(ss) - 1, 2):
        to.tube("airliner_bay", inner[i, 1:-1], .014, 8)
    for j in (2, n - 2):
        to.tube("airliner_bay", inner[1:-1, j], .012, 8)
    for i in (1, len(ss) - 2):  # hinge fittings
        q = P[i, 0 if abs(hinge - a0) < abs(hinge - a1) else -1] - N[i, 0] * .03
        to.box("airliner_steel", q - [.03, .035, .012], q + [.03, .035, .03], .005)
    return to


def nose_gear():
    pivot, foot = np.array([0, -4.98, 2.30]), np.array([0, -5.07, .383])
    leg = part("Gear_Nose", pivot)
    ax = unit(foot - pivot)
    clip = "Gear"

    def pose(d):
        m = spin((1, 0, 0), np.radians(-1) * -1 * (-94) * (1 - d) * -1)
        return m, pivot - m @ pivot
    # up: the foot swings ahead (+y)
    test = pose(0)[0] @ (foot - pivot)
    assert test[1] > 1.5, test
    leg.clips[clip] = [(t, *pose(down(t))) for t in TIMES]
    G, C = "airliner_gear", "airliner_chrome"
    leg.lathe(G, pivot - ax * .08, ax, [(0, .06), (.02, .085), (.62, .088), (.64, .10), (.72, .10), (.74, .088), (1.02, .086)], 28)
    leg.rod(G, pivot - [.27, 0, 0], pivot + [.27, 0, 0], .055, 18, .01)
    for q in (-1, 1):
        leg.tube(G, [pivot + [q * .24, 0, 0], pivot + ax * .55 + [q * .05, 0, 0]], [.034, .028], 12)
    # what turns when the wheels are steered
    steer = part("Nose_Steering", pivot + ax * 1.02, (1, 0, 0), leg)
    steer.lathe(G, pivot + ax * .94, ax, [(0, .092), (.01, .112), (.13, .112), (.15, .095), (.20, .07)], 28)
    for q in (-1, 1):  # steering rams on the leg
        leg.rod(G, pivot + ax * .99 + [q * .13, .05, 0], pivot + ax * .99 + [q * .13, -.13, 0], .034, 14, .006)
    steer.lathe(C, pivot + ax * 1.08, ax, [(0, .056), (.62, .056)], 24)
    steer.lathe(G, foot - ax * .22, ax, [(0, .058), (.02, .072), (.17, .078), (.26, .075), (.29, .04)], 24)
    steer.rod(G, foot - [.24, 0, 0], foot + [.24, 0, 0], .038, 16, .006)
    links(steer, foot[1] - .05, 1.16, .50, 0, .055, .03, .26)
    for q in (-1, 1):
        w = foot + [q * .205, 0, 0]
        wh = part("Wheel_Nose_%d" % (1 if q < 0 else 2), w, (1, 0, 0), steer)
        wheel(wh, w, .383, .205, q, 7, False)
    # lamps: two landing and taxi lights and a small one above
    for q, z, r in ((-1, 1.52, .095), (1, 1.52, .095), (0, 1.20, .055)):
        c = np.array([q * .20, -4.87 if q else -4.86, z])
        leg.lathe("airliner_metal", c, (0, 1, 0), [(-.08, .02), (-.055, r * .7), (0, r), (.012, r), (.012, r * .92)], 24, False)
        leg.lathe("airliner_lamp", c, (0, 1, 0), [(.006, r * .92), (.012, r * .5), (.014, .002)], 24, False)
        if q:
            leg.rod(G, (0, -5.0, z), c - [0, .05, 0], .018, 10)
    for dx, m in ((.06, "airliner_hose"), (-.06, "airliner_hose"), (.03, "airliner_steel")):
        leg.tube(m, bend([pivot + ax * .1 + [dx, .09, 0], pivot + ax * .5 + [dx, .10, 0], pivot + ax * .9 + [dx * 1.2, .115, 0]]), .008, 7)
    # the drag brace ahead of the leg; its links pass the leg on both sides
    at0 = pivot + ax * .80
    leg.rod(G, at0 - [.17, 0, 0], at0 + [.17, 0, 0], .036, 14, .006)
    stay("Nose", clip, np.array([0, -4.22, 2.55]), at0, .60, pose, (0, .5, -1), .135, ())
    s0, s1, s2, w = f.NOSE_BAY
    for side in (-1, 1):
        S = "R" if side > 0 else "L"
        door("Door_Nose_Front_" + S, BODY, s0, s1, side * .15, side * w, side * w, np.radians(-94) * side, lambda t: opened(t), f.uv_body, "airliner_body", clip, 4, .022)
        door("Door_Nose_Rear_" + S, BODY, s1, s2, side * .15, side * w, side * w, np.radians(-94) * side, lambda t: opened(t, True), f.uv_body, "airliner_body", clip, 4, .022)


# ---------------------------------------------------------------- cockpit

def cockpit():
    to = ROOT
    # lining: the skin from inside, with the holes of the windows
    holes = [f.body_shape([(s, side * a) for s, a in c], .07, 5) for side in (-1, 1) for c in f.COCKPIT]
    for ring in (np.linspace(-180, -60, 14), np.linspace(60, 180, 14)):
        T = sheet(np.linspace(1.46, 4.3, 12), ring, [h for h in holes if ring[0] < h[0, 1] < ring[-1]])
        on_body(to, "airliner_lining", T, -.036, True)
    floor = 3.42

    def wide(s, z):
        """from the middle to the lining at this height"""
        return float(abs(BODY.at(s, BODY.angle_at(s, z), -.045)[0]))
    ruled(to, "airliner_carpet", [[(k * wide(s, floor), -s, floor) for k in (-1, 0, 1)] for s in np.linspace(1.5, 4.29, 9)], (0, 0, 1))
    out = BODY.at(np.full(40, 4.28), np.linspace(-180, 171, 40), -.04)
    out[:, 2] = np.maximum(out[:, 2], floor)
    to.cap("airliner_lining", out, (0, 1, 0))
    to.box("airliner_panel", (-.36, -4.27, floor), (.36, -4.24, floor + 1.85), .02)  # its door
    to.box("airliner_steel", (.24, -4.24, floor + .95), (.30, -4.20, floor + 1.02), .008)
    # main panel, screens, glareshield
    back = .18
    to.move = (np.eye(3), np.array([0, -back, 0]))
    tilt = np.radians(14)
    m = spin((1, 0, 0), -tilt)
    o = np.array([0, -1.98, 4.03])

    def on(x, z, d=0.0):
        return o + m @ np.array([x, -d, z])
    to.box("airliner_panel", (-1.0, 0, -.42), (1.0, .08, .22), .02, m, o)
    screens = [(-.80, .0), (-.54, .0), (0, .05), (0, -.20), (.54, .0), (.80, .0)]
    for i, (x, z) in enumerate(screens):
        s = .105
        Q = np.array([[on(x - s, z - s, .006), on(x + s, z - s, .006)], [on(x - s, z + s, .006), on(x + s, z + s, .006)]])
        # seen from behind, x runs to the right
        u0, v0 = (i % 3) / 4, (i // 3) / 2
        U = np.array([[(u0, v0 + .5), (u0 + .25, v0 + .5)], [(u0, v0), (u0 + .25, v0)]])
        n = np.cross(Q[1, 0] - Q[0, 0], Q[0, 1] - Q[0, 0])
        to.grid("airliner_screen", Q, uv=U, flip=n[1] > 0)
        for a, b in (((x - s - .012, z - s - .012), (x + s + .012, z - s)), ((x - s - .012, z + s), (x + s + .012, z + s + .012)), ((x - s - .012, z - s), (x - s, z + s)), ((x + s, z - s), (x + s + .012, z + s))):
            to.box("airliner_seal", (a[0], -.014, a[1]), (b[0], .002, b[1]), .002, m, o)
    shield = []
    for k in np.linspace(-1, 1, 17):
        shield.append([(k * wide(y + back, z), -y, z) for y, z in ((1.62, 4.22), (1.80, 4.29), (2.02, 4.32), (2.11, 4.305), (2.12, 4.275), (2.02, 4.262))])
    ruled(to, "airliner_shield", shield, (0, -.2, 1))
    to.box("airliner_panel", (-.46, -2.155, 4.235), (.46, -2.04, 4.325), .008)  # autopilot
    for x in (-.36, -.24, -.12, .12, .24, .36):
        to.lathe("airliner_steel", (x, -2.155, 4.272), (0, -1, 0), [(0, .014), (.022, .013), (.026, .010)], 14)
        to.box("airliner_display", (x - .035, -2.158, 4.296), (x + .035, -2.154, 4.314))
    # pedestal
    to.box("airliner_panel", (-.24, -3.05, floor), (.24, -2.10, 3.93), .02)
    Q = np.array([[(-.23, -3.04, 3.935), (.23, -3.04, 3.935)], [(-.23, -2.12, 3.935), (.23, -2.12, 3.935)]])
    ruled_uv(to, "airliner_screen", Q, [[(.752, .99), (.998, .99)], [(.752, .505), (.998, .505)]], (0, 0, 1))
    for q in (-1, 1):  # thrust levers, trim wheels
        to.box("airliner_seal", (q * .045 - .013, -2.52, 3.93), (q * .045 + .013, -2.49, 4.07), .006)
        to.box("airliner_white", (q * .045 - .030, -2.545, 4.06), (q * .045 + .030, -2.475, 4.10), .012)
        to.lathe("airliner_seal", (q * .135 - .012, -2.50, 3.93), (1, 0, 0), [(0, .09), (.004, .10), (.020, .10), (.024, .09)], 28)
    to.box("airliner_white", (.15, -2.86, 3.935), (.19, -2.80, 4.02), .008)
    to.box("airliner_white", (-.19, -2.86, 3.935), (-.15, -2.80, 4.02), .008)
    # overhead panel
    m2 = spin((1, 0, 0), np.radians(-17))
    o2 = np.array([0, -3.0, 5.09])
    to.box("airliner_panel", (-.36, -.42, 0), (.36, .42, .05), .01, m2, o2)
    Q = np.array([[o2 + m2 @ [x, y, -.002] for x in (-.34, .34)] for y in (-.40, .40)])
    ruled_uv(to, "airliner_screen", Q, [[(.752, .01), (.998, .01)], [(.752, .495), (.998, .495)]], (0, 0, -1))
    for side in (-1, 1):
        x = side * .56
        to.box("airliner_panel", (side * .90, -3.3, floor), (side * 1.40, -2.20, 3.98), .03)  # side desk
        to.lathe("airliner_seal", (side * 1.02, -2.42, 3.98), (side * -.12, .10, 1), [(0, .045), (.012, .045), (.03, .016), (.09, .014), (.10, .020), (.16, .024), (.20, .020), (.215, .008)], 14)
        to.lathe("airliner_panel", (side * 1.16, -2.30, 3.98), (0, 0, 1), [(0, .06), (.02, .05)], 20)
        seat(x, -2.98, floor, side)
        # pedals
        for q in (-1, 1):
            to.box("airliner_steel", (x + q * .11 - .045, -1.86, 3.56), (x + q * .11 + .045, -1.83, 3.72), .006)
    to.move = None


def ruled_uv(to, mat, P, U, look):
    P = np.asarray(P, float)
    n = np.cross(P[1, 0] - P[0, 0], P[0, 1] - P[0, 0])
    to.grid(mat, P, uv=np.asarray(U, float), flip=n @ np.asarray(look, float) < 0)


def cushion(to, mat, at, size, m=None, soft_=.055):
    sx, sy, sz = np.asarray(size, float) / 2
    a = np.linspace(-np.pi / 2, np.pi / 2, 9)
    b = np.linspace(0, 2 * np.pi, 25)
    e = .35
    g = lambda q: np.sign(q) * np.abs(q) ** e
    P = np.array([[(sx * g(np.cos(u)) * g(np.cos(v)), sy * g(np.cos(u)) * g(np.sin(v)), sz * g(np.sin(u))) for v in b] for u in a])
    if m is not None:
        P = P @ np.asarray(m).T
    P = P + np.asarray(at, float)
    n = np.cross(P[4, 1] - P[4, 0], P[5, 0] - P[4, 0])
    to.grid(mat, P, flip=n @ (P[4, 0] - np.asarray(at)) > 0)


def seat(x, y, z, side):
    to = ROOT
    to.box("airliner_steel", (x - .20, y - .22, z), (x + .20, y + .20, z + .06), .01)
    to.box("airliner_panel", (x - .12, y - .14, z + .06), (x + .12, y + .12, z + .32), .02)
    cushion(to, "airliner_seat", (x, y + .02, z + .40), (.48, .50, .14))
    m = spin((1, 0, 0), np.radians(12))
    cushion(to, "airliner_seat", np.array([x, y - .27, z + .78]), (.46, .13, .66), m)
    cushion(to, "airliner_seat", np.array([x, y - .355, z + 1.20]), (.28, .09, .17), m)
    to.box("airliner_seal", (x - .21, -.05, -.34), (x + .21, -.02, .34), .02, m, (0, y - .31, z + .78)) if False else None
    for q in (-1, 1):
        to.box("airliner_seal", (x + q * .27 - .03, y - .26, z + .60), (x + q * .27 + .03, y + .12, z + .645), .015)
        to.box("airliner_seat", (x + q * .10 - .022, y - .205, z + .50), (x + q * .10 + .022, y - .175, z + 1.02), .006)  # harness


# ---------------------------------------------------------------- small things

def details():
    to = ROOT
    for s, side_, h in ((7.6, 1, .30), (12.2, 1, .34), (22.8, 1, .30), (11.0, -1, .30), (8.6, -1, .26)):  # blade antennas
        z = float(BODY.top(s) if side_ > 0 else (BELLY.bot(s) if 10.3 < s < 23 else BODY.bot(s)))
        prof = []
        for t in np.linspace(0, 1, 6):
            c = .36 - .16 * t
            x = np.r_[np.linspace(1, 0, 7), np.linspace(0, 1, 7)[1:-1]]
            sg = np.r_[np.ones(7), -np.ones(5)]
            prof.append(np.stack([sg * f.naca(x, .12) * c * (1 if t < 1 else .2), -(s + .16 * t + x * c), np.full(12, z + side_ * (-.02 + (h + .02) * t))], 1))
        to.loft("airliner_white", prof, (False, True))
    # satellite dome
    P = []
    for u in np.linspace(0, 1, 13):
        w = np.sin(np.pi * u ** .75) ** .7
        s = 24.0 + 1.9 * u
        P.append([(.52 * w * np.sin(a), -s, float(BODY.top(s)) - .05 + (.05 + .26 * w) * np.cos(a)) for a in np.linspace(-1.5, 1.5, 13)])
    ruled(to, "airliner_white", P, (0, 0, 1))
    for side in (-1, 1):
        for s, a in ((1.12, 106), (1.32, 84), (1.42, 74)):  # pitot tubes
            q, n = BODY.at(s, side * a), BODY.normal(s, side * a)
            to.tube("airliner_steel", bend([q - n * .01, q + n * .07 + [0, .02, 0], q + n * .095 + [0, .09, 0], q + n * .095 + [0, .26, 0]]), .011, 10)
        q, n = BODY.at(1.75, side * 88), BODY.normal(1.75, side * 88)  # angle of attack vane
        to.lathe("airliner_steel", q - n * .005, n, [(0, .05), (.008, .05), (.012, .02), (.03, .02)], 18)
        to.plate("airliner_steel", [q + n * .022 + [0, .03, 0], q + n * .022 + [0, -.10, .01], q + n * .10 + [0, -.13, 0], q + n * .10 + [0, -.03, 0]], .006, .002)
        for s in (4.55, 6.0):  # static ports
            q, n = BODY.at(s, side * 62), BODY.normal(s, side * 62)
            to.lathe("airliner_steel", q - n * .004, n, [(0, .045), (.006, .045), (.007, .01)], 18)
        # wipers
        q = [BODY.at(1.735 + .010 * k, side * (173 - 5.0 * k), .012) for k in range(6)]
        to.tube("airliner_seal", q, .009, 7)
        a, b = BODY.at(1.60, side * 171, .0), BODY.at(1.755, side * 161, .034)
        to.tube("airliner_seal", [a, BODY.at(1.61, side * 170, .03), b], .010, 7)
        to.lathe("airliner_seal", a, BODY.normal(1.60, side * 171), [(0, .022), (.03, .020), (.036, .01)], 12)
        # landing lights in the wing root and lamps in the tips
        q = WING.skin(2.65, .06, side)
        to.lathe("airliner_lamp", q + [0, .004, 0], (0, 1, 0), [(-.02, .10), (0, .095), (.012, .05), (.016, .002)], 24, False)
        q = WING.skin(16.52, 0.0, side)
        cushion(to, "airliner_lamp_green" if side > 0 else "airliner_lamp_red", q + [0, -.05, 0], (.10, .16, .055), soft_=.02)
        q = WING.skin(16.52, 1.0, side)
        cushion(to, "airliner_lamp", q + [0, .01, 0], (.07, .07, .035))
        # air inlets under the belly
        for s, w, h in ((12.4, .36, .15), (13.4, .20, .10)):
            ax_ = side * (.55 if s < 13 else 1.0)
            z = min(float(BELLY.at(s, a)[2]) for a in (side * np.degrees(np.arcsin(min(.95, abs(ax_) / float(BELLY.w(s))))),))
            to.box("airliner_soot", (ax_ - w / 2, -s - .10, z - h * .5), (ax_ + w / 2, -s + .02, z + .02), .01)
            to.plate("airliner_white", [(ax_ - w / 2 - .03, -s + .06, z - h * .5 - .01), (ax_ + w / 2 + .03, -s + .06, z - h * .5 - .01), (ax_ + w / 2 + .02, -s - .65, z + .01), (ax_ - w / 2 - .02, -s - .65, z + .01)], .015, .003)
        for q in (-1, 1):
            pass
    for z, s, k in ((float(BODY.top(15.6)), 15.6, 1), (float(BELLY.bot(16.2)), 16.2, -1)):  # beacons
        to.lathe("airliner_steel", (0, -s, z - k * .01), (0, 0, k), [(0, .10), (.025, .095)], 24)
        to.lathe("airliner_lamp_red", (0, -s, z + k * .012), (0, 0, k), [(0, .075), (.05, .070), (.085, .045), (.095, .002)], 24)
    for s, z0 in ((13.9, 0), (25.6, 0)):  # drain masts
        z = float(BELLY.bot(s) if s < 20 else BODY.bot(s))
        to.plate("airliner_steel", [(.0, -s, z + .02), (.0, -s - .13, z + .02), (.0, -s - .21, z - .16), (.0, -s - .14, z - .16)], .02, .004)
    cushion(to, "airliner_lamp", (0, -f.L - .0, float(BODY.top(f.L)) + .03), (.06, .08, .05))


MODEL = """# Written by tools/aircraft/make_airliner.py
irisModel: 1
description: "Airliner, twin jet for 180 passengers"
author: "Iris"
file: airliner.glb
transform:
  forward: -Z
  up: +Y
  origin: [0, {oz}, {oy}]   # on the centre line of the cabin, over the main wheels' front; the wheels stand {oz} m below
articulations:
  # Angles in radians: ailerons and elevators positive with the trailing edge down, the rudder with it to the right
  - {{ part: LeftAileron, metric: Elevation, node: Aileron_L, frame: local, axis: [1, 0, 0], min: -0.44, max: 0.44, smoothing: 0.15 }}
  - {{ part: RightAileron, metric: Elevation, node: Aileron_R, frame: local, axis: [1, 0, 0], min: -0.44, max: 0.44, smoothing: 0.15 }}
  - {{ part: LeftStabilatorStabilatorNumber1, metric: Elevation, node: Elevator_L, frame: local, axis: [1, 0, 0], min: -0.52, max: 0.30, smoothing: 0.15 }}
  - {{ part: RightStabilatorStabilatorNumber2, metric: Elevation, node: Elevator_R, frame: local, axis: [1, 0, 0], min: -0.52, max: 0.30, smoothing: 0.15 }}
  - {{ part: Rudder, metric: Azimuth, node: Rudder, frame: local, axis: [1, 0, 0], min: -0.52, max: 0.52, smoothing: 0.15 }}
  # 0 in, 1 full
  - {{ part: LeftFlap, metric: Position, animation: Flaps_L, travel: 14 }}
  - {{ part: RightFlap, metric: Position, animation: Flaps_R, travel: 14 }}
  - {{ part: LeftLeadingEdgeFlapSlat, metric: Position, animation: Slats_L, travel: 9 }}
  - {{ part: RightLeadingEdgeFlapSlat, metric: Position, animation: Slats_R, travel: 9 }}
  - {{ part: SpeedBrake, metric: Position, motion: rotate, nodes: [Spoiler_L1, Spoiler_L2, Spoiler_L3, Spoiler_L4, Spoiler_L5, Spoiler_R1, Spoiler_R2, Spoiler_R3, Spoiler_R4, Spoiler_R5], frame: local, axis: [1, 0, 0], scale: -0.87, min: -0.87, max: 0, travel: 1.2 }}
  # 0 up, 1 down: doors, legs, stays and doors again, in that order
  - {{ part: LandingGear, metric: Position, animation: Gear, default: 1.0, travel: 11 }}
  - {{ part: LandingGearNose, metric: Azimuth, node: Nose_Steering, frame: local, axis: [0, 1, 0], min: -1.3, max: 1.3, smoothing: 0.3 }}
  - {{ part: LandingGear, metric: Rotation, motion: rotate, nodes: [Wheel_Main_L1, Wheel_Main_L2, Wheel_Main_R1, Wheel_Main_R2], frame: local, axis: [-1, 0, 0] }}
  - {{ part: LandingGearNose, metric: Rotation, motion: rotate, nodes: [Wheel_Nose_1, Wheel_Nose_2], frame: local, axis: [-1, 0, 0] }}
rotors:
  - {{ kind: other, node: Fan_L, axis: [0, 0, -1], rpm: 3000, spin_up: 25, hub: 0.28 }}
  - {{ kind: other, node: Fan_R, axis: [0, 0, -1], rpm: 3000, spin_up: 25, hub: 0.28 }}
# Places of effects and lamps: metres in the axes of the glb, whose origin is on the ground under the nose
effects:
  - {{ kind: exhaust, position: [-5.75, 1.830, 15.95], size: 0.46 }}
  - {{ kind: exhaust, position: [5.75, 1.830, 15.95], size: 0.46 }}
  - {{ kind: vortex, position: [{vl}], size: 0.12 }}
  - {{ kind: vortex, position: [{vr}], size: 0.12 }}
  - {{ kind: wheel_spray, position: [-3.8, 0.100, 17.90], size: 1.4 }}
  - {{ kind: wheel_spray, position: [3.8, 0.100, 17.90], size: 1.4 }}
lights:
  - {{ kind: navigation_left, position: [{tl}] }}
  - {{ kind: navigation_right, position: [{tr}] }}
  - {{ kind: navigation_tail, position: [0, {tailz}, 37.66] }}
  - {{ kind: beacon, position: [0, {b1}, 15.60] }}
  - {{ kind: beacon, position: [0, {b2}, 16.20] }}
  - {{ kind: strobe, position: [{sl}] }}
  - {{ kind: strobe, position: [{sr}] }}
  - {{ kind: landing, position: [{ll}], direction: [-0.20, -0.08, -0.977] }}  # outwards: past the nose
  - {{ kind: landing, position: [{lr}], direction: [0.20, -0.08, -0.977] }}
"""


def build():
    body()
    for side in (-1, 1):
        wing(side)
        engine(side)
        main_gear(side)
    tails()
    nose_gear()
    cockpit()
    details()


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("models", type=Path)
    ap.add_argument("--draft", action="store_true")
    ap.add_argument("--descriptor", action="store_true", help="only model.yaml")
    a = ap.parse_args()
    out = a.models / "airliner"
    out.mkdir(parents=True, exist_ok=True)
    build()
    if a.descriptor:
        n = 0
    else:
        mats, pics = skins.make(1024 if a.draft else 4096)
        n = write_glb(out / "airliner.glb", PARTS, mats, pics, "Iris tools/aircraft/make_airliner.py")

    def at(v, d=(0, 0, 0)):
        v = np.asarray(v, float) + d
        return "%.3f, %.3f, %.3f" % (v[0], v[2], -v[1])
    (out / "model.yaml").write_text(MODEL.format(
        oy="%.2f" % MIDDLE, vl=at(TIPS[-1]), vr=at(TIPS[1]), oz="%.2f" % ZC, tl=at(WING.skin(16.52, 0, -1), (-.06, .06, 0)), tr=at(WING.skin(16.52, 0, 1), (.06, .06, 0)),
        tailz="%.3f" % (float(BODY.top(f.L)) + .03), b1="%.3f" % (float(BODY.top(15.6)) + .12), b2="%.3f" % (float(BELLY.bot(16.2)) - .12),
        sl=at(WING.skin(16.52, 1, -1), (-.05, -.06, 0)), sr=at(WING.skin(16.52, 1, 1), (.05, -.06, 0)),
        ll=at(WING.skin(2.65, .06, -1), (0, .05, 0)), lr=at(WING.skin(2.65, .06, 1), (0, .05, 0))))
    print(f"{n} triangles, {(out / 'airliner.glb').stat().st_size / 1e6:.1f} MB, {len(PARTS)} parts")


if __name__ == "__main__":
    main()
