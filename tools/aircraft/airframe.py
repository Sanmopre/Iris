"""The surfaces of an airliner of the size of an A320 with sharklets, as functions: what the shapes (make_airliner.py) and the
pictures (skins.py) share. s: metres behind the nose, p: metres from the centre line, x: share of the chord, a: degrees round the
body from the keel (0) over the right side (90) to the crown (180), the left side negative.

Axes: x right, y ahead, z up; y = -s; the wheels stand on z = 0."""
import numpy as np
from scipy.interpolate import PchipInterpolator

from meshes import unit

L, SPAN, R, ZC = 37.57, 35.80, 1.975, 3.72
HALF = 18.785  # where the two halves of the body's picture meet


class Tube:
    """a body: top line, bottom line and half width along it"""

    def __init__(self, top, bottom, width, bulge=2.0, low=None):
        def f(pts):
            a = np.array(pts, float)
            g = PchipInterpolator(np.sqrt(a[:, 0] - a[0, 0]), a[:, 1])
            return lambda s: g(np.sqrt(np.clip(s, a[0, 0], a[-1, 0]) - a[0, 0]))
        self.top, self.bot, self.w, self.e = f(top), f(bottom), f(width), 2.0 / bulge
        self.e_low = 2.0 / (low or bulge)

    def at(self, s, a, o=0.0):
        s, q = np.broadcast_arrays(np.asarray(s, float), np.radians(np.asarray(a, float)))
        t, b, w = self.top(s), self.bot(s), self.w(s)
        c, d = np.cos(q), np.sin(q)
        e = np.where(c > 0, self.e_low, self.e)
        x = w * np.sign(d) * np.abs(d) ** e
        z = (t + b) / 2 - (t - b) / 2 * np.sign(c) * np.abs(c) ** e
        P = np.stack([x, -s, z], -1)
        return P if np.all(np.asarray(o) == 0) else P + self.normal(s, a) * np.asarray(o)[..., None]

    def normal(self, s, a):
        s, a = np.broadcast_arrays(np.asarray(s, float), np.asarray(a, float))
        h = np.minimum(0.01, s * 0.3 + 1e-4)
        ds = self.at(s + h, a) - self.at(s - h, a)
        da = self.at(s, a + 0.25) - self.at(s, a - 0.25)
        n = np.cross(da, ds)
        flip = np.sum(n * np.stack([np.sin(np.radians(a)), 0 * a, -np.cos(np.radians(a))], -1), -1) < 0
        return unit(np.where(flip[..., None], -n, n))

    def angle_at(self, s, z, side=1):
        """where the skin is at this height"""
        t, b = self.top(s), self.bot(s)
        c = np.clip(((t + b) / 2 - z) / ((t - b) / 2), -1, 1)
        return side * np.degrees(np.arccos(np.sign(c) * np.abs(c) ** (1 / self.e)))


BODY = Tube(
    [(0, ZC - .50), (.05, ZC - .30), (.2, ZC - .13), (.5, ZC + .08), (1.0, ZC + .34), (1.45, ZC + .56), (1.7, ZC + .72), (2.1, ZC + 1.02), (2.6, ZC + 1.36),
     (3.1, ZC + 1.62), (3.8, ZC + 1.84), (4.8, ZC + 2.0), (6.2, ZC + 2.07), (28, ZC + 2.07), (31, ZC + 2.04), (34, ZC + 1.88), (36.4, ZC + 1.60), (L, ZC + 1.40)],
    [(0, ZC - .50), (.05, ZC - .70), (.2, ZC - .90), (.5, ZC - 1.13), (1.0, ZC - 1.38), (1.7, ZC - 1.62), (2.6, ZC - 1.83), (3.8, ZC - 1.98), (5.2, ZC - 2.05),
     (6.2, ZC - 2.07), (24.3, ZC - 2.07), (26, ZC - 1.98), (28.5, ZC - 1.56), (31.5, ZC - .82), (34.5, ZC + .08), (36.6, ZC + .72), (L, ZC + 1.0)],
    [(0, 0.0), (.05, .22), (.2, .45), (.5, .72), (1.0, 1.02), (1.7, 1.33), (2.6, 1.61), (3.8, 1.83), (5.0, 1.94), (6.2, R), (25.0, R), (27.5, 1.90), (30.5, 1.52), (33.5, .97), (36.2, .42), (L, .19)])

BELLY = Tube(  # the fairing between the wings, which holds the main wheels
    [(10.2, 3.2), (11.3, 3.7), (13, 4.25), (15, 4.35), (18.6, 4.30), (20.3, 4.0), (21.8, 3.5), (23.2, 3.0)],
    [(10.2, 1.78), (11.3, 1.58), (13, 1.38), (15, 1.32), (18.6, 1.32), (20.3, 1.42), (21.8, 1.60), (23.2, 1.85)],
    [(10.2, .25), (11.3, 1.25), (13, 2.08), (15, 2.38), (17, 2.52), (18.6, 2.52), (20.3, 2.18), (21.8, 1.35), (23.2, .25)], bulge=2.35, low=3.5)


def naca(x, t):
    """half thickness of a wing section; closed but for a thin trailing edge"""
    x = np.clip(x, 0, 1)
    return 5 * t * (.2969 * np.sqrt(x) - .1260 * x - .3516 * x ** 2 + .2843 * x ** 3 - .1021 * x ** 4) + .0004 * x


class Foil:
    """a wing, a tailplane or a fin. le, chord, height, thick, twist: functions of p. upright: p runs up"""

    def __init__(self, le, chord, height, thick, twist, camber=0.0, upright=False, aft=0.0):
        self.le, self.c, self.h, self.t, self.tw, self.k, self.up, self.aft = le, chord, height, thick, twist, camber, upright, aft

    def mean(self, p, x):  # height of the middle line and its twist, metres
        c = self.c(p)
        m = 4 * self.k * x * (1 - x) - self.aft * np.clip(x - .62, 0, 1) ** 2
        return c * m - (x - .25) * c * np.sin(np.radians(self.tw(p)))

    def off(self, p, x, u, side=1):
        """x: share of the chord, u: metres above the middle line"""
        p, x, u = np.broadcast_arrays(*(np.asarray(q, float) for q in (p, x, u)))
        y = -(self.le(p) + x * self.c(p))
        z = self.mean(p, x) + u
        return np.stack([z * side, y, self.h(p)], -1) if self.up else np.stack([side * p, y, self.h(p) + z], -1)

    def half(self, p, x):
        return naca(x, self.t(p)) * self.c(p)

    def skin(self, p, r, side=1, o=0.0):
        """the outside; r = sqrt(x), positive above, negative below"""
        r = np.asarray(r, float)
        x = r * r
        return self.off(p, x, np.sign(r) * (self.half(p, x) + o), side)

    def normal(self, p, r, side=1):
        p, r = np.broadcast_arrays(np.asarray(p, float), np.asarray(r, float))
        e = .004
        dr = self.skin(p, np.clip(r + e, -1, 1), side) - self.skin(p, np.clip(r - e, -1, 1), side)
        dp = self.skin(p + .02, r, side) - self.skin(p - .02, r, side)
        n = np.cross(dr, dp)  # r grows aft along the top
        k = 0 if self.up else 2
        s = np.where(r >= 0, 1, -1) * (side if self.up else 1)
        flip = np.where(np.abs(r) > .3, n[..., k] * s < 0, n[..., 1] < 0)
        return unit(np.where(flip[..., None], -n, n))


def lines(*pts):
    a = np.array(pts, float)
    return lambda p: np.interp(p, a[:, 0], a[:, 1])


def soft(*pts):
    a = np.array(pts, float)
    g = PchipInterpolator(a[:, 0], a[:, 1], extrapolate=True)
    return lambda p: g(np.asarray(p, float))


WING = Foil(lambda p: 11.40 + .532 * np.asarray(p, float),
            lambda p: np.where(np.asarray(p) < 6.4, 7.05 - (np.asarray(p) - 1.5) * .60, 4.11 - (np.asarray(p) - 6.4) * .236),
            lambda p: ZC - 1.24 + (np.asarray(p) - 1.5) * np.tan(np.radians(5.1)) + .0009 * np.maximum(np.asarray(p) - 4, 0) ** 2,
            soft((0, .152), (2, .150), (6.4, .118), (17, .106)), soft((0, 4.4), (6.4, 1.6), (17, -1.2)), camber=.012, aft=.10)
TAIL = Foil(lambda p: 31.75 + (np.asarray(p, float) - .3) * .62, lambda p: 3.60 - (np.asarray(p, float) - .3) * .365,
            lambda p: ZC + .78 + (np.asarray(p, float) - .3) * .105, lambda p: .105 + 0 * np.asarray(p, float), lambda p: 0 * np.asarray(p, float))
FIN_FOOT = ZC + 1.75
FIN = Foil(soft((-.4, 28.2), (0, 28.75), (.45, 29.45), (1.0, 30.12), (2.0, 30.98), (3.2, 31.98), (6.05, 34.36)),
           lambda p: lines((-.4, 36.0), (0, 36.05), (6.05, 36.75))(p) - soft((-.4, 28.2), (0, 28.75), (.45, 29.45), (1.0, 30.12), (2.0, 30.98), (3.2, 31.98), (6.05, 34.36))(p),
           lambda p: FIN_FOOT + np.asarray(p, float), soft((-.4, .075), (1.2, .10), (6.05, .10)), lambda p: 0 * np.asarray(p, float), upright=True)

# spans of the moving surfaces
FLAPS = ((2.46, 6.34), (6.40, 12.62))
AILERON = (12.72, 16.40)
SLATS = ((2.95, 5.05), (6.42, 8.82), (8.85, 11.25), (11.28, 13.70), (13.73, 16.30))
SPOILERS = ((3.05, 6.05), (6.62, 8.08), (8.11, 9.57), (9.60, 11.06), (11.09, 12.50))
TIP = 16.60  # where the sharklet begins
SLAT_U, SLAT_L = .150, .035  # how far a slat reaches back above and below


def flap_chord(p):
    return np.where(np.asarray(p) < 6.4, 1.14, .278 * WING.c(p))


def flap_low(p):
    return 1 - flap_chord(p) / WING.c(p)


def flap_up(p):
    return 1 - .70 * flap_chord(p) / WING.c(p)


def spoiler_front(p):
    return flap_up(p) - np.where(np.asarray(p) < 6.4, .66, .160 * WING.c(p)) / WING.c(p)


AILERON_X, ELEVATOR_X, RUDDER_X = .745, .69, .70
ELEVATOR = (.95, 5.95)
RUDDER = (.55, 5.80)

# doors of the wheels
NOSE_BAY = (2.62, 4.58, 5.42, 11.5)  # front, between front and rear doors, back; half width in degrees
MAIN_BAY = (16.98, 18.42, .03, 78.0)  # front, back; degrees round the belly
SLOT = (16.99, 17.88, 2.42, 4.06)  # of the main leg in the wing: front, back; span

# windows
WINDOW_PITCH, WINDOW_Z = .533, ZC + .60
WINDOWS = [6.55 + WINDOW_PITCH * i for i in range(44)]
DOORS = ((4.72, .84, 1.88), (30.55, .80, 1.84))  # centre, width, height
EXITS = (14.55, 15.62)
CARGO = ((8.15, 1.86, 1.28), (22.9, 1.86, 1.26), (25.75, .95, .80))
SILL = ZC - .20
COCKPIT = (  # corners (s, a) of the panes on the right side
    [(1.66, 177.2), (1.71, 143.5), (2.43, 147.0), (2.49, 177.2)],
    [(1.745, 139.6), (2.02, 113.5), (2.74, 119.5), (2.47, 143.6)],
    [(2.795, 120.2), (3.32, 124.6), (3.25, 133.0), (2.98, 143.0), (2.53, 144.0)])


def rounded(corners, r, n=5):
    """a polygon with round corners, radius in the units of the points"""
    c = np.asarray(corners, float)
    out = []
    for i in range(len(c)):
        a, b, d = c[i - 1], c[i], c[(i + 1) % len(c)]
        u, v = unit(a - b), unit(d - b)
        q = min(r, .45 * np.linalg.norm(a - b), .45 * np.linalg.norm(d - b))
        s, e = b + u * q, b + v * q
        t = np.linspace(0, 1, n)[:, None]
        out.extend((1 - t) ** 2 * s + 2 * t * (1 - t) * b + t ** 2 * e)
    return np.array(out)


K = 29.0  # degrees per metre round the body, about


def body_shape(pts, r, n=5):
    """round corners on the body: (s, a) corners, radius in metres"""
    c = np.asarray(pts, float) * [1, 1 / K]
    return rounded(c, r, n) * [1, K]


def window_shape(s, side, grow=0.0, n=5):
    w, h = .115 + grow, .165 + grow
    c = [(s - w, WINDOW_Z - h), (s + w, WINDOW_Z - h), (s + w, WINDOW_Z + h), (s - w, WINDOW_Z + h)]
    q = rounded(c, .095 + grow, n)
    return np.array([(x, BODY.angle_at(x, z, side)) for x, z in q])


def door_shape(s, w, z0, z1, side, r=.12, grow=0.0):
    q = rounded([(s - w / 2 - grow, z0 - grow), (s + w / 2 + grow, z0 - grow), (s + w / 2 + grow, z1 + grow), (s - w / 2 - grow, z1 + grow)], r, 6)
    out = []
    for i in range(len(q)):  # points along the edges, for the curve of the body
        a, b = q[i], q[(i + 1) % len(q)]
        m = max(1, int(np.hypot(*(b - a)) / .15))
        out += [a + (b - a) * k / m for k in range(m)]
    return np.array([(x, BODY.angle_at(x, z, side)) for x, z in out])


def windows(side):
    """those that no door or exit takes the place of"""
    return [s for s in WINDOWS if s < 29.4]


# ---------------------------------------------------------------- where a point lies on the pictures

def uv_body(s, a):
    """4096 x 4096: the front half of the body above, the rear half below; the crown at the edges, the keel in the middle"""
    s, a = np.broadcast_arrays(np.asarray(s, float), np.asarray(a, float))
    rear = s.mean(-1, keepdims=True) > HALF if s.ndim > 1 else s > HALF
    rear = np.broadcast_to(rear, s.shape)
    u = np.where(rear, s - HALF, s) / HALF
    return np.stack([u, ((a + 180) / 360 + rear) / 2], -1)


WING_S0, WING_S = 11.2, 11.9


def uv_wing(s, p, below):
    """4096 x 4096: the wing from above on the left half, from below on the right one"""
    s, p = np.broadcast_arrays(np.asarray(s, float), np.asarray(p, float))
    return np.stack([(np.clip((s - WING_S0) / WING_S, .002, .998) + below) / 2, np.clip(p / 18.0, .001, .999)], -1)


# the third picture, 4096 x 4096: fin, tailplane, engine, belly. (u0, v0, u1, v1)
AREA_FIN, AREA_TAIL, AREA_COWL, AREA_BELLY = (0, 0, .5, .375), (.5, 0, 1, .375), (0, .375, .5, .70), (0, .70, 1, 1)


def _area(box, u, v):
    u0, v0, u1, v1 = box
    m = .002
    u, v = np.broadcast_arrays(u, v)
    return np.stack([u0 + (u1 - u0) * np.clip(u, m, 1 - m), v0 + (v1 - v0) * np.clip(v, m, 1 - m)], -1)


def uv_fin(s, z):
    return _area(AREA_FIN, (np.asarray(s, float) - 28.0) / 9.2, 1 - (np.asarray(z, float) - FIN_FOOT + .4) / 6.6)


def uv_tail(s, p, below=0):
    return _area(AREA_TAIL, ((np.asarray(s, float) - 31.5) / 5.6 + below) / 2, np.asarray(p, float) / 6.4)


def uv_cowl(d, a):
    return _area(AREA_COWL, np.asarray(d, float) / 4.0, (np.asarray(a, float) % 360.0001) / 360)


def uv_belly(s, a):
    return _area(AREA_BELLY, (np.asarray(s, float) - 10.0) / 13.4, (np.asarray(a, float) + 130) / 260)
