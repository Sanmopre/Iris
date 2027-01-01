"""The shape of the F/A-18E in numbers. Lengths: 18.38 m long, 13.68 m over the missiles at the wing tips, 4.88 m high, 46.45 square metres of wing
(US Navy fact file, NASA drawings); what lies between from photographs.

Metres: x to starboard, s behind the nose (y = -s), z above the axis of the radome; the ground is at GROUND."""
import numpy as np
from scipy.interpolate import PchipInterpolator

GROUND = -2.05
LONG = 18.38

# ---------------------------------------------------------------------------------- body: middle line, half width, height above and below, squareness
_S = [0, .12, .5, 1.1, 2.0, 2.9, 3.6, 4.4, 5.2, 6.2, 7.2, 8.2, 9.5, 11, 12.5, 14, 15.2, 16.3, 17.0]
_MID = [0, 0, 0, .0, .0, .02, .04, .06, .08, .10, .12, .12, .12, .12, .12, .12, .12, .12, .12]
_HALF = [.004, .085, .21, .345, .47, .54, .58, .61, .63, .66, .70, .78, .90, .98, 1.0, .98, .90, .72, .5]
_OVER = [.004, .085, .205, .33, .45, .53, .60, .66, .72, .80, .84, .84, .80, .74, .66, .55, .42, .27, .12]
_UNDER = [.004, .085, .205, .335, .47, .58, .66, .73, .79, .85, .88, .88, .86, .84, .82, .76, .62, .42, .24]
_SQUARE = [2, 2, 2, 2, 2, 2.05, 2.15, 2.3, 2.4, 2.5, 2.6, 2.7, 2.8, 2.8, 2.7, 2.6, 2.5, 2.3, 2.2]


def _f(v):
    return PchipInterpolator(_S, v)


mid, half, over, under, square = map(_f, (_MID, _HALF, _OVER, _UNDER, _SQUARE))


def body(s, a):
    """a: 0 on top, pi to starboard ... round clockwise seen from behind -> x, z"""
    c, d, n = np.cos(a), np.sin(a), square(s)
    x = half(s) * np.sign(d) * np.abs(d) ** (2 / n)
    h = np.where(c >= 0, over(s), under(s))
    return x, mid(s) + h * np.sign(c) * np.abs(c) ** (2 / n)


# ---------------------------------------------------------------------------------- engine trunks from the intakes to the nozzles
TRUNK_S = [8.05, 8.6, 9.3, 10.4, 11.6, 13.0, 14.4, 15.4, 16.25]
TRUNK_X = [1.24, 1.24, 1.22, 1.14, 1.02, .88, .72, .62, .585]
TRUNK_Z = [-.28, -.28, -.28, -.28, -.25, -.20, -.12, -.06, -.03]
TRUNK_W = [.40, .42, .46, .52, .58, .62, .60, .57, .545]
TRUNK_H = [.50, .52, .54, .57, .59, .60, .60, .575, .545]
TRUNK_N = [7, 7, 6.5, 5, 3.8, 3.0, 2.5, 2.1, 2.0]
trunk = [PchipInterpolator(TRUNK_S, v) for v in (TRUNK_X, TRUNK_Z, TRUNK_W, TRUNK_H, TRUNK_N)]
NOZZLE_X, NOZZLE_Z, NOZZLE_S, NOZZLE_E = .585, -.03, 16.25, 17.45


# ---------------------------------------------------------------------------------- lifting surfaces
def aerofoil(f, thick):
    """half the thickness at a share of the chord (like the 65A sections of the real wing), against the chord"""
    f = np.clip(f, 0, 1)
    return thick * (1.10 * np.sqrt(f) * (1 - f) ** .9 * (1 - .25 * f) + .012 * (1 - f) * np.sqrt(f) + .01)


class Surface:
    """t: 0 at the root, 1 at the tip; f: share of the chord; h: -1 under ... 1 upper side"""

    def __init__(self, root, tip, chord, thick, side=1, twist=0.0, snag=None):
        """root, tip: (x, s, z) of the leading edge; chord, thick: at both"""
        self.a, self.b = np.array(root, float), np.array(tip, float)
        self.chord, self.thick, self.side, self.snag, self.twist = chord, thick, side, snag, twist
        d = self.b - self.a
        n = np.array([-d[2], 0, d[0]])   # square to the span and to the ship's axis, in x, s, z
        self.n = n / np.linalg.norm(n)

    def at(self, t, f, h):
        t, f, h = np.broadcast_arrays(np.asarray(t, float), np.asarray(f, float), np.asarray(h, float))
        le = self.a + (self.b - self.a) * t[..., None]
        c = self.chord[0] + (self.chord[1] - self.chord[0]) * t
        if self.snag is not None:  # the saw tooth: the outer part reaches further ahead
            out = t > self.snag[0]
            ahead = np.where(out, self.snag[1], 0) * np.clip((.45 - f) / .45, 0, 1)
            s = le[..., 1] + f * c - ahead
        else:
            s = le[..., 1] + f * c
        k = self.thick[0] + (self.thick[1] - self.thick[0]) * t
        e = aerofoil(f, k) * c * h
        P = np.stack([le[..., 0] + self.n[0] * e, -s, le[..., 2] + self.n[2] * e - self.twist * t * (f - .4) * c], -1)
        P[..., 0] *= self.side
        return P

    def span(self, x):
        return (x - self.a[0]) / (self.b[0] - self.a[0])


def wing(side):
    return Surface((1.45, 8.52, .36), (6.42, 11.02, .12), (4.62, 1.98), (.050, .036), side, .05, (.625, .22))


def fin(side):
    return Surface((1.18, 11.25, .62), (2.02, 13.40, 2.83), (3.15, 1.42), (.045, .035), side)


def stabilator(side):
    return Surface((1.18, 14.65, -.05), (3.52, 16.90, -.13), (2.95, 1.40), (.045, .032), side)


FOLD = 4.56          # m from the middle line: the outer wing folds here
LEF, TEF = .17, .735  # hinges of leading and trailing edge, share of the chord
FLAP = (1.62, 4.46)   # m from the middle line
AILERON = (4.66, 6.28)

# the strake ahead of the wing: how far out it reaches at s
LEX_S = [3.95, 4.6, 5.4, 6.2, 6.9, 7.5, 8.0, 8.45, 8.9]
LEX_X = [.60, .74, .90, 1.10, 1.32, 1.52, 1.66, 1.74, 1.80]
lex = PchipInterpolator(LEX_S, LEX_X)

# canopy and windscreen: s, half width at the sill, height over the sill
CAN_S = [3.42, 3.7, 4.1, 4.5, 5.0, 5.6, 6.2, 6.8, 7.3]
CAN_W = [.16, .30, .40, .455, .48, .47, .43, .35, .22]
CAN_H = [.015, .20, .43, .60, .70, .68, .55, .36, .17]
can_w, can_h = PchipInterpolator(CAN_S, CAN_W), PchipInterpolator(CAN_S, CAN_H)


def sill(s):
    return mid(s) + over(s) * .80 - .02


MAIN = (1.56, 10.72, GROUND + .381)   # wheels: x, s, z of the axle
NOSE = (.20, 5.30, GROUND + .285)
HOOK = (0.0, 14.45, -.62)
