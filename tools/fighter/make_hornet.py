"""Draws the F/A-18E of Iris with everything that moves: python make_hornet.py <models folder> [--draft]"""
import argparse
import sys
import time
from multiprocessing import Pool
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parents[0] / "aircraft"))
sys.path.insert(0, str(HERE))
import form as F  # noqa: E402
import paint  # noqa: E402
from meshes import Part, picture, spin, unit, write_glb  # noqa: E402

Part.REPEATS = 1.0
PARTS = {}
X, Y, Z = np.eye(3)


def part(name, origin=(0, 0, 0), axis=(1, 0, 0), parent=None):
    """origin: x, s, z"""
    PARTS[name] = Part(name, (origin[0], -origin[1], origin[2]), axis, PARTS.get(parent))
    return PARTS[name]


def outward(G):
    """whether a skin round a middle line has to be turned over to look outwards"""
    a = np.cross(G[1:, :-1] - G[:-1, :-1], G[:-1, 1:] - G[:-1, :-1])
    return bool(np.sum(a * (G[:-1, :-1] - G[:-1, :-1].mean(1, keepdims=True))) < 0)


def skin(to, G, flip=None, prefer=None):
    """a painted surface: each patch gets the picture of the side it looks to. prefer: one view for all of it"""
    G = np.asarray(G, float)
    flip = outward(G) if flip is None else flip
    a, b, c, d = G[:-1, :-1], G[1:, :-1], G[1:, 1:], G[:-1, 1:]
    n = np.cross(c - a, d - b) * (-1 if flip else 1)
    n = unit(n)
    kind = np.where(n[..., 2] > .62, 0, np.where(n[..., 2] < -.55, 1, np.where(n[..., 0] < 0, 2, 3)))
    if prefer is not None:
        kind = np.where(n[..., 2] >= 0, 0, 1) if prefer == "flat" else np.where(n[..., 0] < 0, 2, 3) if prefer == "upright" else \
            np.full(n.shape[:2], ("top", "bottom", "left", "right").index(prefer))
    q = np.stack([a, b, c, a, c, d] if not flip else [a, c, b, a, d, c], 2)
    # smooth over the seams between the pictures: normals from the whole grid
    N = np.zeros(G.shape)
    area = np.cross(c - a, d - b) * (-1 if flip else 1)
    for di, dj in ((0, 0), (1, 0), (0, 1), (1, 1)):
        N[di:N.shape[0] - 1 + di, dj:N.shape[1] - 1 + dj] += area
    if np.allclose(G[:, 0], G[:, -1], atol=1e-6):
        N[:, 0] = N[:, -1] = N[:, 0] + N[:, -1]
    N = unit(N)
    na, nb, nc, nd = N[:-1, :-1], N[1:, :-1], N[1:, 1:], N[:-1, 1:]
    m = np.stack([na, nb, nc, na, nc, nd] if not flip else [na, nc, nb, na, nd, nc], 2)
    face = n[:, :, None]
    m = np.where(np.sum(m * face, -1, keepdims=True) > .6, m, face)   # hard edges stay hard
    for k, name in enumerate(("top", "bottom", "left", "right")):
        on = kind == k
        if on.any():
            p = q[on].reshape(-1, 3, 3)
            to.add("fa18_" + name, p, m[on].reshape(-1, 3, 3), paint.uv(p, name))


def skin_cap(to, ring, towards, prefer):
    ring = np.asarray(ring, float)
    c = ring.mean(0)
    n = len(ring)
    T = np.array([[c, ring[i], ring[(i + 1) % n]] for i in range(n)])
    if np.cross(T[:, 1] - T[:, 0], T[:, 2] - T[:, 0]).sum(0) @ np.asarray(towards, float) < 0:
        T = T[:, [0, 2, 1]]
    to.add("fa18_" + prefer, T, None, paint.uv(T, prefer))


# ---------------------------------------------------------------------------------------------------- body
WELLS = {"nose": (4.25, 6.15, .24), "main": (9.35, 11.35, .34)}


def fuselage(to):
    ss = np.r_[np.linspace(0, .5, 9) ** 1.6 * .5 / .5 ** 1.6, np.linspace(.6, 3.4, 15), np.linspace(3.55, 16.2, 52)]
    aa = np.linspace(0, 2 * np.pi, 49)
    G = np.zeros((len(ss), len(aa), 3))
    for i, s in enumerate(ss):
        x, z = F.body(s, aa)
        G[i] = np.stack([x, np.full_like(x, -s), z], 1)
    # cockpit: the top is cut out between the sills
    top = np.minimum(aa, 2 * np.pi - aa)
    cut = lambda s: (s > 3.75) & (s < 5.95)  # noqa: E731
    keep = np.ones((len(ss) - 1, len(aa) - 1), bool)
    for i in range(len(ss) - 1):
        for j in range(len(aa) - 1):
            p = G[i:i + 2, j:j + 2].reshape(-1, 3)
            if cut((ss[i] + ss[i + 1]) / 2) and top[j:j + 2].max() < 1.0 and abs(p[:, 0]).max() < .48:
                keep[i, j] = False
            if (4.3 < ss[i] and ss[i + 1] < 6.2) and p[:, 2].max() < -.35 and abs(p[:, 0]).max() < .30:   # nose gear well
                keep[i, j] = False
    _skin_masked(to, G, keep)
    # aft beaver tail between the engines
    to.lathe("fa18_dark", (0, -1.0, 0), (0, 1, 0), [(0, .012), (1.0, .012)], 6)
    # spine fairing behind the canopy
    ss = np.linspace(6.2, 13.4, 26)
    t = np.linspace(-1, 1, 15)
    h = np.interp(ss, [6.2, 6.9, 7.6, 9, 11, 13.4], [.10, .33, .30, .21, .10, -.03])
    w = np.interp(ss, [6.2, 6.9, 9, 13.4], [.44, .40, .36, .22])
    G = np.array([[(w[i] * 1.15 * q, -s, float(F.mid(s) + F.over(s)) - .10 + (h[i] + .10) * (1 - abs(q) ** 2.3)) for q in t] for i, s in enumerate(ss)])
    skin(to, G, flip=False)


def _skin_masked(to, G, keep):
    """like skin, without some patches; the smooth shading comes from the whole"""
    tmp = Part("tmp")
    skin(tmp, G, flip=False)
    assert not outward(G)
    a, c = G[:-1, :-1][keep], G[1:, 1:][keep]
    good = {tuple(np.round((p + q) / 2, 4)) for p, q in zip(a, c)}
    for mat, pos, nor, uv in tmp.tris:
        # both triangles of a patch share the diagonal a-c: they are (a, b, c) and (a, c, d)
        first = np.round((pos[:, 0] + np.where(np.arange(len(pos))[:, None] % 2 == 0, pos[:, 2], pos[:, 1])) / 2, 4)
        on = np.array([tuple(p) in good for p in first])
        to.tris.append((mat, pos[on], nor[on], uv[on]))


def trunks(to):
    for side in (-1, 1):
        ss = np.linspace(8.05, 16.25, 40)
        aa = np.linspace(0, 2 * np.pi, 41)
        G = []
        for s in ss:
            x, z, w, h, n = (float(f(s)) for f in F.trunk)
            c, d = np.cos(aa), np.sin(aa)
            px = x + w * np.sign(d) * np.abs(d) ** (2 / n)
            pz = z + h * np.sign(c) * np.abs(c) ** (2 / n)
            rake = np.clip((8.9 - s) / .85, 0, 1)   # the lips slope: the top and the inner side stand ahead
            dy = rake * (-.42 * (pz - z) / h - .22 * (px - x) / w)
            G.append(np.stack([side * px, -(s - (-dy)) if False else -(s + dy), pz], 1))
        G = np.array(G)
        skin(to, G)
        lip = G[0]
        inner = []
        for k, (s, q) in enumerate(((0, 1.0), (.06, .93), (.5, .90), (1.6, .86), (3.2, .78), (4.6, .74))):
            c = lip.mean(0)
            r = c + (lip - c) * (q, 1, q)
            r[:, 1] -= s
            r[:, 2] += .05 * s / 4
            r[:, 0] -= side * .09 * s
            if k > 3:  # round at the face of the engine
                e = aa
                r = np.stack([side * (.80 + .36 * np.sin(e)) , r[:, 1] * 0 + r[:, 1].mean(), -.2 + .36 * np.cos(e)], 1)
            inner.append(r)
        inner = np.array(inner)
        to.grid("fa18_white", inner[:4], flip=side < 0)
        to.grid("fa18_white", inner[3:], flip=side < 0)
        c = inner[-1].mean(0)
        to.cap("fa18_dark", inner[-1][:-1], (0, 1, 0))
        for k in range(22):
            m = spin(Y, k * 2 * np.pi / 22)
            to.add("fa18_steel", (np.array([[(0, .02, .08), (.05, .04, .34), (-.02, .02, .35)], [(0, .02, .08), (.05, .04, .34), (.06, .09, .08)]]) @ m.T) + c, None)
        to.lathe("fa18_dark", c, (0, 1, 0), [(0, .1), (.12, .08), (.2, .005)], 16)
        # splitter between body and intake
        to.box("fa18_dark", (side * .74, -9.3, -.62), (side * .86, -8.35, .18), .03)


def strakes(to):
    """leading edge extensions, from the windscreen to the wing"""
    for side in (-1, 1):
        ss = np.linspace(3.95, 8.9, 30)
        rows = []
        for s in ss:
            e = float(F.lex(s))
            z = .36 + .05 * (1 - (s - 3.95) / 4.95)
            inner = .50
            t = .035 + .045 * (s - 3.95) / 4.95
            top = [(inner + (e - inner) * q, z + t * (1 - q ** 3) + .06 * (1 - q) ** 2) for q in np.linspace(0, 1, 7)]
            low = [(inner + (e - inner) * q, z - t * (1 - q ** 3)) for q in np.linspace(1, 0, 7)[1:]]
            rows.append([(side * x, -s, h) for x, h in top + low])
        skin(to, np.array(rows), prefer="flat")
        # shoulder over the intake, back to the wing's root
        ss = np.linspace(8.9, 13.6, 14)
        rows = []
        for s in ss:
            e = np.interp(s, [8.9, 13, 13.6], [1.80, 1.66, 1.5])
            z = .30
            rows.append([(side * x, -s, h) for x, h in ((.6, z + .14), (1.0, z + .13), (1.3, z + .10), (e, z + .05), (e, z - .12), (1.2, z - .2), (.6, z - .2))])
        skin(to, np.array(rows), prefer="flat")
        skin_cap(to, rows[-1], (0, -1, 0), "right" if side > 0 else "left")


# ---------------------------------------------------------------------------------------------------- lifting surfaces
def slab(to, f, t0, t1, f0, f1, prefer, n=8, m=9, nose=0.0, tail=0.0, ends=(True, True), shrink=1.0, cuts=()):
    """a piece of a surface between shares of span and chord; nose, tail: how round its cut edges are (share of chord)"""
    ts = sorted({*np.linspace(t0, t1, n), *cuts})
    u = np.linspace(0, 1, m)
    u = .5 - .5 * np.cos(u * np.pi) if f0 <= .001 else u
    c = f0 + (f1 - f0) * u
    rings = []
    for t in ts:
        up = f.at(t, c, shrink)
        lo = f.at(t, c, -shrink)
        r = []
        if nose:
            a, b = f.at(t, f0, shrink), f.at(t, f0, -shrink)
            k = np.linspace(0, np.pi, 7)[1:-1]
            e = f.at(t, f0 - nose, 0) - f.at(t, f0, 0)
            r = [(a + b) / 2 + (b - a) / 2 * np.cos(q) + e * np.sin(q) for q in k]
        aft = []
        if tail:
            a, b = f.at(t, f1, shrink), f.at(t, f1, -shrink)
            e = f.at(t, f1 + tail, 0) - f.at(t, f1, 0)
            aft = [(a + b) / 2 + (a - b) / 2 * np.cos(q) + e * np.sin(q) for q in np.linspace(0, np.pi, 7)[1:-1]]
        ring = [*up, *aft, *lo[::-1]]
        if nose:
            ring += r
        ring.append(up[0])
        rings.append(ring)
    G = np.array(rings)
    skin(to, G, prefer=prefer)
    for k, on in ((0, ends[0]), (-1, ends[1])):
        if on:
            other = G[-1 if k == 0 else 0].mean(0)
            d = G[k].mean(0) - other
            name = {"flat": "top"}.get(prefer) or ("right" if d[0] > 0 else "left")
            skin_cap(to, G[k][:-1], d, name)


def _hinge(f, t0, t1, c, h=0.0):
    a, b = f.at(t0, c, h), f.at(t1, c, h)
    return a, unit(b - a)


def wing(side):
    q = "L" if side < 0 else "R"
    f = F.wing(side)
    fold = f.span(F.FOLD)
    o = f.at(fold, .45, .6)
    root = PARTS["Body"]
    outer = part(f"Wing_{q}", (o[0], -o[1], o[2]), (0, 1, 0))
    gap = .004
    for to, t0, t1, surfaces in ((root, 0, fold - .002, (F.FLAP, f"Flap_{q}", f"Slat_Inner_{q}")), (outer, fold + .002, 1, (F.AILERON, f"Aileron_{q}", f"Slat_Outer_{q}"))):
        (x0, x1), aft, fore = surfaces
        a, b = f.span(x0), f.span(x1)
        par = None if to is root else outer.name
        slab(to, f, t0, t1, F.LEF + gap, F.TEF - gap, "flat", 9, 9, nose=.0, cuts=())
        # the fixed pieces beside flap and aileron
        slab(to, f, t0, a - .002, F.TEF - gap, 1, "flat", 2)
        slab(to, f, b + .002, t1, F.TEF - gap, 1, "flat", 2)
        p0, ax = _hinge(f, a, b, F.TEF + .012)
        p = part(aft, (p0[0], -p0[1], p0[2]), ax * side, par)     # the hinge's axis looks to starboard
        slab(p, f, a + .002, b - .002, F.TEF + .012, 1, "flat", 5, 7, nose=.014, shrink=.97)
        lo = t0 if to is outer else f.span(1.86)
        p0, ax = _hinge(f, lo, t1, F.LEF - .01, -.6)
        p = part(fore, (p0[0], -p0[1], p0[2]), ax * side, par)
        slab(p, f, lo + .001, t1 - .001, 0, F.LEF - .004, "flat", 7, 9, tail=.014)
        if to is root:
            slab(to, f, 0, lo - .001, 0, F.LEF + gap, "flat", 2, 9)
        for t in np.linspace(a + .1, b - .1, 3):  # fairings of the hinges
            h = f.at(t, F.TEF - .05, -1)
            to.lathe("fa18_light", h + (0, .28, .0), (0, -1, 0), [(0, .005), (.15, .045), (.4, .05), (.62, .004)], 10)
    for k in np.linspace(.27, .68, 6):  # the fold: lugs
        h = f.at(fold, k, 0)
        root.box("fa18_steel", h - (.05, .05, .05), h + (.05, .05, .05), .01)
    # the tip's rail with its missile
    tip = f.at(1, .5, 0) + (side * .06, 0, 0)
    outer.box("fa18_grey", tip - (.05, 1.3, .07), tip + (.05, 1.25, .07), .02)
    missile(outer, tip + (side * .17, .15, -.02), side)
    # pylons, turned 4 degrees outwards like the real ones
    for x, at in ((2.62, root), (3.58, root), (5.05, outer)):
        t = f.span(x)
        a = f.at(t, .12, -1)
        m = spin(Z, -side * np.radians(4))
        prof = [(-.25, .05), (-.55, -.42), (-.3, -.50), (1.55, -.50), (1.75, -.38), (1.6, .05)]
        ring = np.array([a + m @ np.array([0, -s * 1.0, z]) for s, z in prof])
        at.plate("fa18_light", ring, .11, .03)
        at.box("fa18_dark", a + m @ np.array([-.03, -1.3, -.53]), a + m @ np.array([.03, -.1, -.49]), .01)
    # lamps at the tips
    lamp = f.at(.985, .02, 0)
    outer.lathe("fa18_lamp_green" if side > 0 else "fa18_lamp_red", lamp, (0, 1, 0), [(-.06, .03), (0, .03), (.05, .004)], 10)
    return f


def missile(to, c, side):
    """AIM-9X"""
    r = .0635
    to.lathe("fa18_light", c + (0, 1.32, 0), (0, -1, 0), [(.12, .05), (.2, r), (2.85, r), (2.9, .05)], 18)
    a = np.linspace(0, np.pi / 2, 6)
    to.lathe("fa18_glass", c + (0, 1.32, 0), (0, -1, 0), [(.12 - .09 * np.cos(q) if q < 1.5 else .12, max(.05 * np.sin(q), .001)) for q in a], 14)
    to.lathe("fa18_brown", c + (0, .2, 0), (0, -1, 0), [(0, r + .001), (.05, r + .001)], 18)
    for k in range(4):
        m = spin(Y, np.pi / 4 + k * np.pi / 2)
        for s, h, w in ((.62, .10, .14), (2.55, .16, .28)):
            P = np.array([(0, -s, r * .9), (0, -s - w * .5, r + h), (0, -s - w, r + h), (0, -s - w, r * .9)]) @ m.T + c + (0, 1.32, 0)
            to.plate("fa18_grey", P, .012, .003)


def tails(side):
    q = "L" if side < 0 else "R"
    f = F.fin(side)
    body = PARTS["Body"]
    lo, hi = .06, .70
    slab(body, f, -.06, 1, 0, .70, "upright", 12, 12, cuts=(lo, hi))
    slab(body, f, -.06, lo - .003, .695, 1, "upright", 2)
    slab(body, f, hi + .003, 1, .695, 1, "upright", 4)
    p0, ax = _hinge(f, lo, hi, .715)
    p = part(f"Rudder_{q}", (p0[0], -p0[1], p0[2]), ax)
    slab(p, f, lo, hi, .715, 1, "upright", 6, 7, nose=.016, shrink=.97)
    tip = f.at(1, .5, 0)
    for s, e in ((.15, .05), (.55, .03)):  # pods at the tip: warning receivers, dump pipe
        c = f.at(.90, 1.0, 0)
        body.lathe("fa18_grey", c + (0, .10, s * .5 - .08), (0, -1, 0), [(0, .03), (.05, e), (.28, e), (.36, e * .5)], 12)
    body.box("fa18_lamp", f.at(.52, .25, 1.02) - (.006, .22, .02), f.at(.52, .25, 1.02) + (.006, .22, .02), .003)
    # root fairing
    f = F.stabilator(side)
    o = f.at(0, .62, 0)
    p = part(f"Stabilator_{q}", (o[0], -o[1], o[2]), (1, 0, 0))
    slab(p, f, .03, 1, 0, 1, "flat", 10, 15)
    body.rod("fa18_steel", o - (side * .25, 0, 0), o + (side * .09, 0, 0), .09, 16)
    # the shelf between fin and stabilator
    rows = []
    for s in np.linspace(12.6, 17.0, 16):
        w = np.interp(s, [12.6, 13.6, 16, 17.0], [.05, .34, .30, .05])
        z = np.interp(s, [12.6, 17], [.28, .05])
        h = np.interp(s, [12.6, 13.6, 16, 17.0], [.10, .30, .22, .03])
        x = 1.10
        a = np.linspace(0, 2 * np.pi, 17)
        rows.append(np.stack([side * (x + w * np.sin(a)), np.full_like(a, -s), z + h * np.cos(a)], 1))
    skin(body, np.array(rows))


# ---------------------------------------------------------------------------------------------------- engines
def nozzles(side):
    q = "L" if side < 0 else "R"
    body = PARTS["Body"]
    c = np.array([side * F.NOZZLE_X, -F.NOZZLE_S, F.NOZZLE_Z])
    body.lathe("fa18_metal", c, (0, -1, 0), [(-.02, .545), (.16, .535), (.2, .52)], 48, False)
    body.lathe("fa18_hot", c, (0, -1, 0), [(.2, .50), (-.3, .46), (-1.6, .44)], 40, False, True)
    face = c + (0, 1.6, 0)
    body.lathe("fa18_hot", face, (0, -1, 0), [(0, .44), (.01, .001)], 32, False)
    body.lathe("fa18_hot", face, (0, -1, 0), [(0, .2), (.3, .12), (.45, .01)], 20, False)
    for r in (.14, .26, .37):  # flame holders
        body.lathe("fa18_hot", face + (0, -.35, 0), (0, -1, 0), [(0, r - .015), (.05, r), (0, r + .015)], 28, False)
    for k in range(12):
        m = spin(Y, k * np.pi / 6)
        body.tube("fa18_hot", [face + m @ np.array([0, -.35, .1]), face + m @ np.array([0, -.35, .43])], .012, 5)
    n = 12
    hinge, r0, long = .19, .525, F.NOZZLE_E - F.NOZZLE_S - .19
    for k in range(n):
        a = (k + .5) * 2 * np.pi / n
        out = np.array([np.sin(a), 0, np.cos(a)])
        t = np.cross((0, 1.0, 0), out)
        o = c + (0, -hinge, 0) + out * r0
        name = f"Petal_{q}{k + 1}"
        p = part(name, (o[0], -o[1], o[2]), t)
        half = np.pi / n * .985
        for r_, flip, mat, off in ((1.0, False, "fa18_metal", 0), (1.0, True, "fa18_hot", -.028)):
            G = []
            for u in np.linspace(0, 1, 6):
                r1 = (r0 + off) * (1 - .13 * u - .10 * u * u)
                G.append([c + np.array([np.sin(a + b), 0, np.cos(a + b)]) * r1 + (0, -hinge - long * u, 0) for b in np.linspace(-half, half, 5)])
            G = np.array(G)
            nor = np.cross(G[1, 0] - G[0, 0], G[0, 1] - G[0, 0]) @ out > 0
            p.grid(mat, G, flip=bool(nor) == flip)
        e0 = [c + np.array([np.sin(a + b), 0, np.cos(a + b)]) * r0 * .77 + (0, -hinge - long, 0) for b in np.linspace(-half, half, 5)]
        e1 = [c + np.array([np.sin(a + b), 0, np.cos(a + b)]) * (r0 - .028) * .77 + (0, -hinge - long, 0) for b in np.linspace(-half, half, 5)]
        p.grid("fa18_metal", [e0, e1])
        p.grid("fa18_metal", [e0, e1], flip=True)
        for u in (.25, .5, .75):  # ribs
            r1 = r0 * (1 - .13 * u - .10 * u * u) + .006
            p.tube("fa18_metal", [c + np.array([np.sin(a + b), 0, np.cos(a + b)]) * r1 + (0, -hinge - long * u, 0) for b in np.linspace(-half, half, 4)], .01, 5)
        # 0 shut (.30 m of radius), 1 wide open
        keys = []
        for w in np.linspace(0, 1, 5):
            ang = np.radians(9.5 - 17 * w)
            r = spin(t, ang)
            if (r @ np.array([0, -1.0, 0])) @ out > 0 and ang > 0:
                r = spin(t, -ang)
            elif ang < 0 and (r @ np.array([0, -1.0, 0])) @ out < 0:
                r = spin(t, -ang)
            keys.append((w, r, o - r @ o))
        p.clips[f"Nozzle_{q}"] = keys


# ---------------------------------------------------------------------------------------------------- cockpit
def cockpit():
    body = PARTS["Body"]
    ss = np.linspace(3.42, 7.3, 40)
    aa = np.linspace(-np.pi / 2, np.pi / 2, 21)

    def shell(s, a, k=1.0):
        w, h, z = float(F.can_w(s)), float(F.can_h(s)), float(F.sill(s))
        return np.array([w * k * np.sin(a) * (1 + .10 * np.cos(a) ** 2), -s, z + (h * k + .06) * np.cos(a) - .06])
    split = 4.18
    hood = part("Canopy", (0, 6.55, float(F.sill(6.55)) + .02))
    for to, a, b in ((body, 3.42, split), (hood, split + .02, 6.45)):
        sel = np.linspace(a, b, 16)
        G = np.array([[shell(s, t) for t in aa] for s in sel])
        to.grid("fa18_canopy", G, flip=True)
        to.grid("fa18_canopy", G * (1, 1, 1) - (0, 0, .012), flip=False)
        for s in ((a, b) if to is hood else (b,)):  # bows
            to.tube("fa18_dark", [shell(s, t, 1.0) for t in aa], .026, 8)
        for t in (aa[0], aa[-1]):
            to.tube("fa18_dark", [shell(s, t) + (0, 0, .0) for s in sel], .024, 6)
    # the metal end of the canopy
    G = np.array([[shell(s, t) for t in aa] for s in np.linspace(6.45, 7.3, 9)])
    skin(hood, G[:5])
    skin(body, G[4:])
    up = []
    for w in np.linspace(0, 1, 6):
        r = spin(X, np.radians(38) * w)
        up.append((w, r, hood.origin - r @ hood.origin))
    hood.clips["Canopy"] = up
    # tub, seat, panel, sight, pilot
    z0 = -.42
    body.box("fa18_dark", (-.46, -5.95, z0 - .03), (.46, -3.7, z0), .0)
    for s in (-1, 1):
        body.grid("fa18_cockpit", [[(s * .46, -3.7, z0), (s * .46, -3.7, .52)], [(s * .46, -5.95, z0), (s * .46, -5.95, .66)]], flip=s > 0)
        body.box("fa18_cockpit", (s * .27, -5.3, z0), (s * .46, -4.05, .22), .03)
        for k in range(9):
            body.box("fa18_dark", (s * .30, -4.2 - k * .12, .22), (s * .43, -4.28 - k * .12, .235), .004)
    body.grid("fa18_cockpit", [[(-.46, -5.95, z0), (-.46, -5.95, .68)], [(.46, -5.95, z0), (.46, -5.95, .68)]], flip=False)
    body.box("fa18_dark", (-.42, -3.98, -.1), (.42, -3.86, .50), .03)
    body.plate("fa18_dark", [(-.40, -3.45, .56), (.40, -3.45, .56), (.42, -4.0, .56), (-.42, -4.0, .56)], .06, .02)
    for x in (-.25, 0, .25):
        body.box("fa18_screen", (x - .075, -4.0, .2), (x + .075, -3.985, .36), .004)
    body.box("fa18_screen", (-.10, -4.0, -.02), (.10, -3.985, .16), .004)
    body.box("fa18_dark", (-.09, -3.98, .56), (.09, -3.7, .66), .02)
    body.plate("fa18_glass", [(-.085, -3.92, .66), (.085, -3.92, .66), (.08, -3.84, .90), (-.08, -3.84, .90)], .008)
    # seat
    body.box("fa18_seat", (-.23, -5.38, z0 + .12), (.23, -4.85, z0 + .34), .05)
    m = spin(X, np.radians(18))
    o = np.array([0, -5.33, z0 + .3])
    body.box("fa18_dark", (-.24, -.16, 0), (.24, .0, 1.06), .05, m.T if False else spin(X, np.radians(16)), o)
    body.box("fa18_seat", (-.17, .0, .1), (.17, .07, .78), .04, spin(X, np.radians(16)), o)
    body.box("fa18_dark", (-.15, -.03, 1.0), (.15, .10, 1.26), .04, spin(X, np.radians(16)), o)
    for x in (-.05, .05):
        body.tube("fa18_yellow", [o + (x, .10, 1.28), o + (x * .6, .16, 1.34)], .012, 6)
    # pilot
    t = np.array([0, -5.12, z0 + .42])
    lean = spin(X, np.radians(14))
    at = lambda *v: t + lean @ np.array(v, float)  # noqa: E731
    rings = [[at(w * np.cos(a), d * np.sin(a), h) for a in np.linspace(0, 2 * np.pi, 16, endpoint=False)] for h, w, d in ((0, .17, .13), (.18, .19, .14), (.36, .21, .14), (.48, .19, .11), (.55, .07, .07))]
    body.loft("fa18_suit", rings)
    a = np.linspace(-np.pi / 2 + .05, np.pi / 2, 12)
    c = at(0, .03, .72)
    body.lathe("fa18_helmet", c, Z, [(.155 * np.sin(q), max(.14 * np.cos(q), .002)) for q in a], 24)
    for w in np.linspace(-.9, .9, 2):
        pass
    G = np.array([[c + .158 * np.array([np.sin(u) * np.cos(v), np.cos(u) * np.cos(v), np.sin(v)]) for v in np.linspace(-.25, .55, 6)] for u in np.linspace(-1.05, 1.05, 12)])
    body.grid("fa18_visor", G, flip=True)
    body.box("fa18_dark", c + (-.045, .10, -.16), c + (.045, .19, -.05), .03)
    body.tube("fa18_dark", [c + (0, .15, -.13), at(.06, .18, .45), at(.12, .12, .3)], .018, 8)
    for s in (-1, 1):
        body.tube("fa18_suit", [at(s * .2, 0, .47), at(s * .27, .12, .28), np.array([s * .25, -4.72, z0 + .58])], [.062, .052, .042], 10)
        body.tube("fa18_suit", [at(s * .1, .05, .04), np.array([s * .15, -4.62, z0 + .42]), np.array([s * .14, -4.22, z0 + .12])], [.085, .075, .055], 10)


# ---------------------------------------------------------------------------------------------------- landing gear
def wheel(name, c, r, w, parent, side=0):
    p = part(name, (c[0], -c[1], c[2]), (1, 0, 0), parent)
    h = w / 2
    p.lathe("fa18_tyre", np.array(c) - (h, 0, 0), X, [(0, r * .62), (.01, r * .78), (.02, r * .90), (w * .16, r * .975), (w * .3, r), (w * .7, r), (w * .84, r * .975), (w - .02, r * .90), (w - .01, r * .78), (w, r * .62)], 40, False)
    for g in (.38, .5, .62):
        p.lathe("fa18_dark", np.array(c) - (h - w * g + .004, 0, 0), X, [(0, r + .0008), (.008, r + .0008)], 40, False)
    for s in (-1, 1):
        o = np.array(c) + (s * h * .96, 0, 0)
        p.lathe("fa18_white", o, (s, 0, 0), [(0, r * .63), (-.015, r * .58), (-.05, r * .46), (-.045, r * .2), (.0, r * .15), (.012, r * .10)], 32)
        for k in range(8):
            a = k * np.pi / 4
            q = o + (-s * .046, r * .36 * np.cos(a), r * .36 * np.sin(a))
            p.lathe("fa18_dark", q, (s, 0, 0), [(0, .024), (.006, .024)], 10)
    return p


def turn_keys(p, axis, angle, pivot, t0=0.0, t1=1.0, second=None, n=12, reverse=False):
    """keys of a turn about a pivot between two moments of the clip: 0 stowed, 1 down. The part is drawn down"""
    keys = []
    for t in np.linspace(0, 1, n * 2 + 1):
        u = np.clip((t - t0) / (t1 - t0), 0, 1)
        u = u * u * (3 - 2 * u)
        r = spin(axis, angle * (1 - u))
        d = np.asarray(pivot) - r @ np.asarray(pivot)
        if second is not None:  # a turn of its own first, about a point of the part
            ax, an, pv = second
            r2 = spin(ax, an * (1 - u))
            d = r @ (np.asarray(pv) - r2 @ np.asarray(pv)) + d
            r = r @ r2
        keys.append((t, r, d))
    return keys


def gear():
    body = PARTS["Body"]
    # --- nose: retracts forwards into the bay
    x, s, z = F.NOSE
    hinge = np.array([0, -5.12, -.52])
    ax = np.array([0, -s, z])
    leg = part("Gear_Nose", (0, 5.12, -.52), (1, 0, 0))
    leg.rod("fa18_white", hinge, hinge + (ax - hinge) * .52, .085, 20, .012)
    for q in (-1, 1):
        leg.rod("fa18_white", hinge - (0, 0, 0), hinge + (q * .22, 0, .0), .05, 14)
    leg.tube("fa18_white", [hinge + (ax - hinge) * .42 + (0, -.05, 0), hinge + (0, -.62, .08)], .035, 10)  # drag brace
    leg.box("fa18_white", hinge + (ax - hinge) * .30 - (.09, .0, .06), hinge + (ax - hinge) * .30 + (.09, .13, .08), .02)
    leg.lathe("fa18_lamp", hinge + (ax - hinge) * .22 + (0, .10, 0), Y, [(0, .07), (.03, .075), (.05, .06)], 20)   # taxi light
    for k, c in enumerate(("fa18_lamp_green", "fa18_yellow", "fa18_lamp_red")):  # approach lights that the deck sees
        leg.lathe(c, hinge + (ax - hinge) * .36 + (-.05 + .05 * k, .13, 0), Y, [(0, .022), (.012, .018)], 10)
    steer = part("Gear_Nose_Steering", (0, s, z), (1, 0, 0), "Gear_Nose")
    # the axis of steering is the leg itself: local y runs ahead, z up
    slide = np.array([0, -s + 0.0, z + .32])
    steer.rod("fa18_chrome", slide + (0, .05, .48), slide + (0, 0, -.02), .055, 18)
    steer.rod("fa18_white", slide + (0, 0, .02), ax + (0, 0, -.02), .065, 18, .01)
    steer.rod("fa18_white", ax - (.15, 0, 0), ax + (.15, 0, 0), .045, 16)
    for q in (.10,):
        steer.tube("fa18_white", [slide + (0, -.07, .22), slide + (0, -.20, .05), ax + (0, -.06, .07)], .022, 8)  # scissors
    # the launch bar: reaches ahead and down to the shuttle
    bar = part("Launch_Bar", (0, s - .10, z + .05), (1, 0, 0), "Gear_Nose_Steering")
    o = np.array([0, -s + .10, z + .05])
    tip = np.array([0, -s + .78, F.GROUND + .10])
    for q in (-1, 1):
        bar.tube("fa18_steel", [o + (q * .075, 0, 0), o + (tip - o) * .5 + (q * .05, 0, 0), tip + (q * .03, 0, 0)], .020, 8)
    bar.box("fa18_steel", tip - (.10, .04, .025), tip + (.10, .05, .025), .015)
    up = np.radians(62)
    bar.clips["Launch_Bar"] = [(w, r, o - r @ o) for w in np.linspace(0, 1, 7) for r in [spin(X, up * (1 - w))]]
    steer.rod("fa18_steel", ax + (0, -.05, .05), ax + (0, -.34, .02), .022, 10)   # holdback fitting
    for q, n_ in ((-1, 1), (1, 2)):
        wheel(f"Wheel_Nose_{n_}", (q * x, -s, z), .285, .17, "Gear_Nose_Steering")
    leg.clips["Gear"] = turn_keys(leg, X, np.radians(97), hinge, .22, .80)
    steer.clips["Compress_Nose"] = [(0, np.eye(3), np.zeros(3)), (1, np.eye(3), np.array([0, 0, .32]))]
    # --- main: a trailing arm at the foot of a raked leg; folds aft, the wheel turns flat
    for side in (-1, 1):
        q = "L" if side < 0 else "R"
        x, s, z = F.MAIN
        x *= side
        hinge = np.array([side * 1.02, -10.02, -.74])
        knee = np.array([side * 1.33, -10.18, -1.46])
        axle = np.array([x, -s, z])
        leg = part(f"Gear_Main_{q}", (hinge[0], -hinge[1], hinge[2]), (1, 0, 0))
        leg.rod("fa18_white", hinge, knee, .088, 20, .015)
        leg.rod("fa18_white", hinge - (side * .16, 0, 0), hinge + (side * .16, 0, 0), .07, 16, .01)
        leg.tube("fa18_white", [hinge + (knee - hinge) * .62, hinge + (-side * .22, .46, .10)], .038, 10)    # brace
        leg.rod("fa18_white", knee - (side * .07, 0, 0), knee + (side * .12, 0, 0), .078, 18, .01)
        leg.tube("fa18_hose", [hinge + (side * .09, .05, 0), hinge + (knee - hinge) * .5 + (side * .11, .05, 0), knee + (side * .1, .06, .05)], .011, 6)
        arm = part(f"Gear_Arm_{q}", (knee[0], -knee[1], knee[2]), (1, 0, 0), leg.name)
        inner = np.array([x - side * .21, -s, z])
        arm.tube("fa18_white", [knee + (side * .04, 0, 0), inner + (0, .1, .03), inner], [.068, .06, .055], 14)
        arm.rod("fa18_white", inner - (side * .03, 0, 0), axle + (side * .1, 0, 0), .048, 14)
        arm.lathe("fa18_dark", axle - (side * .12, 0, 0), X * side, [(0, .17), (.09, .17)], 22)    # brakes
        shock0, shock1 = hinge + (knee - hinge) * .32 + (side * .03, -.11, 0), inner + (0, .17, .10)
        arm.rod("fa18_chrome", shock1, shock1 + (shock0 - shock1) * .55, .032, 14)
        leg.rod("fa18_white", shock0, shock0 + (shock1 - shock0) * .52, .055, 16, .01)
        wheel(f"Wheel_Main_{q}", axle, .381, .29, arm.name)
        leg.clips["Gear"] = turn_keys(leg, X, np.radians(-88), hinge, .22, .80, (unit(knee - hinge), side * np.radians(-82), knee))
        long = np.hypot(*(axle - knee)[1:])
        a0 = np.arcsin((knee - axle)[2] / long)
        keys = []
        for w in np.linspace(0, 1, 9):
            d = np.arcsin(np.clip((knee - axle)[2] / long - w * .40 / long, -1, 1)) - a0
            r = spin(X, d)
            keys.append((w, r, knee - r @ knee))
        arm.clips[f"Compress_{q}"] = keys
        # doors: one beside the leg, one under the wheel
        for name, a, b, half, hx, ang in ((f"Door_Main_{q}1", 9.35, 10.35, .27, side * 1.50, -side * 88), (f"Door_Main_{q}2", 10.37, 11.45, .29, side * .74, side * 84)):
            d = part(name, (hx, a, -.84), (1, 0, 0))
            edge = hx
            far = hx - np.sign(ang) * (1 if ang * side < 0 else 1) * 0 + (-side * 2 * half if "1" in name[-1] else side * 2 * half)
            G = [[(edge + (far - edge) * u, -a - (b - a) * v, -.865 + .05 * abs(2 * u - 1) ** 2) for v in np.linspace(0, 1, 4)] for u in np.linspace(0, 1, 7)]
            G = np.array(G)
            nz = np.cross(G[1, 0] - G[0, 0], G[0, 1] - G[0, 0])[2]
            skin(d, G, flip=nz > 0, prefer="bottom")
            d.grid("fa18_white", G + (0, 0, .02), flip=nz < 0)
            pv = np.array([hx, 0, -.85])
            sgn = 1 if far > edge else -1       # the free edge swings down
            keys = []
            for t in np.linspace(0, 1, 25):
                u = np.clip(t / .24, 0, 1)
                r = spin(Y, sgn * np.radians(92) * u)
                keys.append((t, r, pv - r @ pv))
            d.clips["Gear"] = keys
        bay(body, side)
    # nose bay, its doors
    w = .29
    body.box("fa18_white", (-w, -6.15, -.18), (w, -4.28, -.15), 0)
    for q in (-1, 1):
        body.grid("fa18_white", [[(q * w, -6.15, -.75), (q * w, -6.15, -.15)], [(q * w, -4.28, -.72), (q * w, -4.28, -.15)]], flip=q < 0)
        d = part(f"Door_Nose_{'L' if q < 0 else 'R'}", (q * .30, 4.3, -.70), (1, 0, 0))
        ss = np.linspace(4.3, 6.15, 9)
        aa = np.linspace(0, 1, 6)
        G = np.array([[(q * .30 * (1 - a), -s, float(F.mid(s) - F.under(s)) + .005 + .03 * (1 - a) ** 2) for a in aa] for s in ss])
        nz = np.cross(G[1, 0] - G[0, 0], G[0, 1] - G[0, 0])[2]
        skin(d, G, flip=nz > 0, prefer="bottom")
        d.grid("fa18_white", G + (0, 0, .02), flip=nz < 0)
        pv = np.array([q * .30, 0, -.72])
        d.clips["Gear"] = [(t, r, pv - r @ pv) for t in np.linspace(0, 1, 25) for r in [spin(Y, -q * np.radians(95) * np.clip(t / .24, 0, 1))]]
    for s, low in ((4.28, -.645), (6.15, -.735)):
        for over in (False, True):
            body.grid("fa18_white", [[(-w, -s, low), (-w, -s, -.15)], [(w, -s, low), (w, -s, -.15)]], flip=over)


def bay(to, side):
    """the main bay is a dark patch that the doors uncover: the trunk over it holds the duct"""
    G = []
    for s in np.linspace(9.38, 11.42, 9):
        x, z, w, h, n = (float(f(s)) for f in F.trunk)
        u = np.linspace(-.72, .72, 9)
        G.append([(side * (x + w * q), -s, z - h * (1 - abs(q) ** n) ** (1 / n) - .004) for q in u])
    to.grid("fa18_bay", G, flip=side < 0)


def hook():
    x, s, z = F.HOOK
    p = part("Tail_Hook", (x, s, z), (1, 0, 0))
    o = np.array([x, -s, z])
    end = o + (0, -2.32, -.02)
    p.rod("fa18_band", o, end, .045, 16)
    for k in range(6):   # black and white bands
        a = o + (end - o) * (.12 + k * .14)
        p.lathe("fa18_dark", a, end - o, [(0, .0465), (.16, .0465)], 16, False)
    p.box("fa18_white", o - (.16, .08, .06), o + (.16, .10, .06), .03)
    p.plate("fa18_steel", [end + (0, .12, .05), end + (0, -.12, .05), end + (0, -.20, -.02), end + (0, -.12, -.13), end + (0, .0, -.13), end + (0, -.04, -.04), end + (0, .1, -.05)], .10, .02)
    down = np.radians(52)
    p.clips["Tail_Hook"] = [(w, r, o - r @ o) for w in np.linspace(0, 1, 9) for r in [spin(X, down * w)]]
    PARTS["Body"].box("fa18_dark", (-.10, -16.75, -.60), (.10, -14.3, -.52), .03)


def details():
    b = PARTS["Body"]
    # tank under the belly
    c = np.array([0, -7.55, -1.33])
    prof = [(0, .004), (.15, .10), (.5, .21), (1.1, .31), (1.7, .345), (3.6, .345), (4.3, .29), (4.85, .17), (5.15, .05), (5.2, .004)]
    b.lathe("fa18_light", c, (0, -1, 0), prof, 36)
    b.plate("fa18_light", [(0, -8.6, -.80), (0, -8.8, -1.05), (0, -11.2, -1.05), (0, -11.4, -.80)], .14, .03)
    for a in (-1, 1):
        b.plate("fa18_light", [c + (a * .2, -4.2, .05), c + (a * .62, -4.75, .05), c + (a * .62, -5.1, .05), c + (a * .1, -5.0, .05)], .02, .005)
    # air data probes, aerials, pods, lamps
    for q in (-1, 1):
        s = 1.75
        x = float(F.half(s))
        b.tube("fa18_steel", [(q * (x - .02), -s, -.16), (q * (x + .10), -s + .02, -.19), (q * (x + .11), -s + .28, -.19)], .014, 8)
        b.box("fa18_lamp", (q * .56, -3.05, .06), (q * .565, -2.62, .11), .002)
        b.box("fa18_lamp", (q * 1.655, -10.6, -.05), (q * 1.66, -10.0, .0), .002)
        b.lathe("fa18_grey", (q * 1.5, -8.9, -.42), (0, -1, 0), [(0, .01), (.1, .05), (.5, .06), (.9, .01)], 12)
    for s, h, w in ((7.9, .22, .26), (10.3, .20, .24)):
        z = float(F.mid(s) + F.over(s)) + .18
        b.plate("fa18_grey", [(0, -s, z - .2), (0, -s - w * .5, z + h), (0, -s - w, z + h), (0, -s - w * 1.2, z - .2)], .02, .005)
    for s in (3.3, 7.4):
        z = float(F.mid(s) - F.under(s))
        b.plate("fa18_grey", [(0, -s, z + .03), (0, -s - .12, z - .17), (0, -s - .25, z - .17), (0, -s - .30, z + .03)], .02, .005)
    b.lathe("fa18_lamp_red", (0, -8.9, 1.10), Z, [(-.1, .07), (.02, .07), (.07, .05), (.09, .004)], 16)
    b.lathe("fa18_lamp_red", (.35, -7.2, -.83), -Z, [(0, .06), (.05, .05), (.07, .004)], 16)
    b.box("fa18_dark", (-.13, -1.62, .30), (.13, -1.05, .36), .03)   # gun port
    b.lathe("fa18_dark", (0, -1.0, .355), (0, 1, .12), [(0, .045), (.05, .045)], 14)


# ---------------------------------------------------------------------------------------------------- out
def linear(rgb):
    c = np.asarray(rgb, float) / 255
    return np.where(c <= .04045, c / 12.92, ((c + .055) / 1.055) ** 2.4)


def _job(a):
    return paint.view(*a) if a[1] != "steel" else paint._c.steel(a[0])


def materials(draft):
    n = 2048 if draft else 6144
    with Pool(3) as pool:
        made = pool.map(_job, [(n, k) for k in ("top", "bottom", "left", "right")] + [(1024, "steel")], chunksize=1)
    pics = {}
    for k, got in zip(("top", "bottom", "left", "right", "fine"), made):
        pics[k], pics[k + "_normal"], pics[k + "_orm"] = picture(got[0]), picture(got[1], quality=92), picture(got[2], quality=88)

    def own(s):
        return {"pbrMetallicRoughness": {"baseColorTexture": {"index": s}, "metallicRoughnessTexture": {"index": s + "_orm"}}, "normalTexture": {"index": s + "_normal"}}

    def fine(rgb, rough, metal=0.0, bump=.2, **more):
        m = own("fine")
        m["pbrMetallicRoughness"] |= {"baseColorFactor": [*np.round(linear(rgb), 5).tolist(), 1.0], "metallicFactor": metal, "roughnessFactor": min(1, rough / .82)}
        m["normalTexture"]["scale"] = bump
        return m | more

    def plain(rgb, rough, metal=0.0, alpha=1.0, glow=None):
        m = {"pbrMetallicRoughness": {"baseColorFactor": [*np.round(linear(rgb), 5).tolist(), alpha], "metallicFactor": metal, "roughnessFactor": rough}}
        if glow:
            m["emissiveFactor"] = glow
        return m | ({"alphaMode": "BLEND"} if alpha < 1 else {})
    mats = {"fa18_" + k: own(k) for k in ("top", "bottom", "left", "right")}
    return mats | {
        "fa18_light": fine((152, 160, 166), .5), "fa18_grey": fine((126, 135, 142), .5), "fa18_white": fine((222, 224, 222), .42), "fa18_dark": fine((40, 42, 45), .6),
        "fa18_bay": fine((26, 27, 28), .9), "fa18_steel": fine((128, 130, 134), .35, .9), "fa18_chrome": plain((222, 224, 227), .08, 1.0), "fa18_metal": fine((88, 84, 82), .42, .9),
        "fa18_hot": fine((72, 62, 56), .55, .8, .4), "fa18_tyre": fine((30, 30, 31), .88, 0, .5), "fa18_hose": plain((24, 25, 27), .6), "fa18_band": fine((214, 214, 210), .45),
        "fa18_brown": plain((112, 82, 46), .5), "fa18_yellow": plain((206, 164, 36), .45), "fa18_cockpit": fine((74, 80, 86), .7), "fa18_seat": fine((66, 74, 58), .9, 0, .5),
        "fa18_suit": fine((84, 92, 70), .92, 0, .5), "fa18_helmet": fine((206, 208, 206), .35), "fa18_visor": plain((14, 15, 18), .05, .5),
        "fa18_screen": plain((8, 14, 12), .25, glow=[.03, .12, .07]), "fa18_glass": plain((60, 74, 76), .04, 0, .22), "fa18_canopy": plain((72, 70, 52), .03, .1, .16),
        "fa18_lamp": plain((214, 220, 190), .2, glow=[.06, .07, .05]), "fa18_lamp_red": plain((180, 20, 14), .12, glow=[.05, 0, 0]), "fa18_lamp_green": plain((16, 150, 70), .12, glow=[0, .04, .01]),
    }, pics


def build():
    body = part("Body")
    fuselage(body)
    trunks(body)
    strakes(body)
    for side in (-1, 1):
        wing(side)
        tails(side)
        nozzles(side)
    cockpit()
    gear()
    hook()
    details()
    fold()
    return list(PARTS.values())


def fold():
    """the outer wings fold up; what hangs on them goes along"""
    for side, q in ((-1, "L"), (1, "R")):
        p = PARTS[f"Wing_{q}"]
        keys = []
        for w in np.linspace(0, 1, 13):
            r = spin(Y, -side * np.radians(100) * w)
            keys.append((w, r, p.origin - r @ p.origin))
        p.clips["Wing_Fold"] = keys


def at(x, s, z):
    return f"[{x:.3f}, {z:.3f}, {s:.3f}]"


def descriptor():
    G = F.GROUND
    lines = []
    for q, L in (("L", "Left"), ("R", "Right")):
        sg = -1 if q == "L" else 1
        lines += [
            f"  - {{ part: {L}Aileron, metric: Elevation, node: Aileron_{q}, frame: local, axis: [1, 0, 0], min: -0.44, max: 0.73, smoothing: 0.08 }}",
            f"  - {{ part: {L}Flap, metric: Elevation, node: Flap_{q}, frame: local, axis: [1, 0, 0], min: -0.14, max: 0.79, smoothing: 0.12 }}",
            f"  - {{ part: {L}LeadingEdgeFlapSlat, metric: Elevation, motion: rotate, nodes: [Slat_Inner_{q}, Slat_Outer_{q}], frame: local, axis: [-1, 0, 0], min: -0.05, max: 0.60, smoothing: 0.12 }}",
            f"  - {{ part: {L}StabilatorStabilatorNumber{1 if sg < 0 else 2}, metric: Elevation, node: Stabilator_{q}, frame: local, axis: [1, 0, 0], min: -0.42, max: 0.19, smoothing: 0.05 }}",
        ]
    return MODEL.format(surfaces="\n".join(lines), ground=-G, l=at(-F.NOZZLE_X, 17.40, F.NOZZLE_Z), r=at(F.NOZZLE_X, 17.40, F.NOZZLE_Z),
                        vl=at(-F.LEX_X[-3], 8.0, .42), vr=at(F.LEX_X[-3], 8.0, .42), wl=at(-6.42, 12.9, .12), wr=at(6.42, 12.9, .12),
                        ml=at(-1.56, 11.1, G + .05), mr=at(1.56, 11.1, G + .05), nl=at(-6.42, 11.0, .12), nr=at(6.42, 11.0, .12), nt=at(-2.0, 14.95, 2.2),
                        b1=at(0, 8.9, 1.2), b2=at(.35, 7.2, -.92), tl=at(0, 5.0, -.9), cg=at(0, 10.35, 0)[1:-1])


MODEL = """# Written by tools/fighter/make_hornet.py
irisModel: 1
description: "F/A-18E Super Hornet"
author: "Iris"
file: fa-18e.glb
transform:
  forward: -Z
  up: +Y
  origin: [{cg}]   # near the centre of gravity; the wheels stand {ground:.2f} m below it with the struts fully out
articulations:
  # Angles in radians: control surfaces positive with the trailing edge down, leading edge flaps with the leading edge down, rudders to the right
{surfaces}
  - {{ part: Rudder, metric: Azimuth, motion: rotate, nodes: [Rudder_L, Rudder_R], frame: local, axis: [1, 0, 0], min: -0.52, max: 0.52, smoothing: 0.05 }}
  # 0 up, 1 down: doors, then the legs
  - {{ part: LandingGear, metric: Position, animation: Gear, default: 1.0, travel: 6 }}
  - {{ part: LandingGearNose, metric: Azimuth, node: Gear_Nose_Steering, frame: local, axis: [0, 1, 0], min: -1.3, max: 1.3, smoothing: 0.1 }}
  # How far the struts are pushed in, metres of wheel travel (nose 0.32, main 0.40)
  - {{ part: LandingGearNose, metric: Extension, animation: Compress_Nose, scale: 3.125 }}
  - {{ part: LandingGearLeftMain, metric: Extension, animation: Compress_L, scale: 2.5 }}
  - {{ part: LandingGearRightMain, metric: Extension, animation: Compress_R, scale: 2.5 }}
  # Wheels, radians turned
  - {{ part: LandingGearNose, metric: Rotation, motion: rotate, nodes: [Wheel_Nose_1, Wheel_Nose_2], frame: local, axis: [-1, 0, 0] }}
  - {{ part: LandingGearLeftMain, metric: Rotation, motion: rotate, nodes: [Wheel_Main_L], frame: local, axis: [-1, 0, 0] }}
  - {{ part: LandingGearRightMain, metric: Rotation, motion: rotate, nodes: [Wheel_Main_R], frame: local, axis: [-1, 0, 0] }}
  # 0 up, 1 down
  - {{ part: TailHook, metric: Position, animation: Tail_Hook, smoothing: 0.05 }}
  - {{ part: OtherExtendableParts, metric: Position, animation: Launch_Bar, smoothing: 0.25 }}
  # 0 spread, 1 folded
  - {{ part: WingOrRotorFold, metric: Position, animation: Wing_Fold, travel: 9 }}
  # 0 shut, 1 open: the canopy; the exhaust nozzles
  - {{ part: TankOrApcHatch, metric: Position, animation: Canopy, travel: 8 }}
  - {{ part: OtherAircraftControlSurfaces, metric: Position, animation: Nozzle_L, default: 0.5, smoothing: 0.5 }}
  - {{ part: OtherAircraftControlSurfaces, metric: Extension, animation: Nozzle_R, default: 0.5, smoothing: 0.5 }}
# Places of effects and lamps: metres in the axes of the glb, whose origin is the tip of the nose
effects:
  - {{ kind: exhaust, position: {l}, size: 0.40 }}
  - {{ kind: exhaust, position: {r}, size: 0.40 }}
  - {{ kind: contrail, position: {l} }}
  - {{ kind: contrail, position: {r} }}
  - {{ kind: vortex, position: {vl}, size: 0.25 }}
  - {{ kind: vortex, position: {vr}, size: 0.25 }}
  - {{ kind: vortex, position: {wl}, size: 0.08 }}
  - {{ kind: vortex, position: {wr}, size: 0.08 }}
  - {{ kind: wheel_spray, position: {ml}, size: 0.5 }}
  - {{ kind: wheel_spray, position: {mr}, size: 0.5 }}
lights:
  - {{ kind: navigation_left, position: {nl} }}
  - {{ kind: navigation_right, position: {nr} }}
  - {{ kind: navigation_tail, position: {nt} }}
  - {{ kind: beacon, position: {b1} }}
  - {{ kind: beacon, position: {b2} }}
  - {{ kind: landing, position: {tl}, direction: [0, -0.10, -0.995] }}
"""


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("models", type=Path)
    ap.add_argument("--draft", action="store_true", help="small pictures")
    a = ap.parse_args()
    out = a.models / "fa-18e"
    out.mkdir(parents=True, exist_ok=True)
    t = time.time()
    (out / "model.yaml").write_text(descriptor())
    parts = build()
    print(f"shapes {time.time() - t:.0f} s")
    mats, pics = materials(a.draft)
    n = write_glb(out / "fa-18e.glb", parts, mats, pics, "Iris tools/fighter/make_hornet.py")
    print(f"{n} triangles, {time.time() - t:.0f} s")


if __name__ == "__main__":
    main()
