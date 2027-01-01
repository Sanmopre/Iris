"""The Nimitz class in numbers: where deck, hull, elevators, catapults and wires are.

Measured in the US government's laser survey of Norfolk naval base (USGS 3DEP, VA_Norfolk_2013), which has two ships of the class at
the pier: deck outline, elevators, painted lines, catapult tracks, blast deflectors, and the heights of island and masts, to about
0.3 m. The lengths agree with the published ones (deck 332 m over all, 76.8 m wide). Hull lines under the deck are from photographs.

Metres: x to starboard, y ahead from amidships, z above the waterline."""
import numpy as np

DECK = 18.6     # height of the flight deck, loaded ship
HANGAR = 7.7    # of the hangar deck: the elevators go down 10.9 m
ROOF = 15.6     # the ceiling of the hangar
KEEL = -11.3
ANGLE = np.radians(10.04)  # of the landing area, to port

# The edge of the flight deck from stern to bow: (y, x)
PORT = [(-165.3, -12.3), (-127.0, -16.2), (-125.9, -19.5), (-122.6, -33.8), (-120.5, -34.6), (-30, -34.8), (10, -35.1), (20, -36.6),
        (34, -39.2), (57, -39.7), (61.5, -37.6), (86, -20.2), (90, -18.9), (110, -17.6), (130, -16.3), (150, -14.8), (163.6, -13.5), (165.4, -12.2)]
STARBOARD = [(-160.6, 25.4), (-152.5, 24.5), (-150.5, 25.2), (-145, 30.3), (-128, 33.8), (-111.9, 35.6), (-111.89, 38.2), (-85.5, 38.2), (-34.0, 38.4),
             (-33.99, 38.0), (12.4, 37.6), (12.41, 37.6), (39, 37.4), (62.5, 37.0), (65.5, 36.3), (87, 20.6), (90, 19.5), (98, 18.4), (110, 17.3),
             (130, 15.2), (150, 13.0), (163.6, 11.6), (165.4, 10.4)]
STERN_PORT, STERN_STARBOARD = PORT[0], STARBOARD[0]
RAMP = 4.6      # m of round-down at the stern

# Elevators: the corners, (y, x), seen from above. 1 to 3 to starboard from ahead, 4 to port
ELEVATORS = {
    1: [(12.5, 21.4), (34.0, 21.4), (34.9, 28.0), (39.0, 35.2), (39.0, 37.4), (12.5, 37.6)],
    2: [(-34.0, 21.7), (-12.3, 21.7), (-11.3, 28.3), (-7.0, 35.6), (-7.0, 37.8), (-34.0, 38.2)],
    3: [(-112.0, 22.1), (-90.3, 22.1), (-89.3, 28.6), (-85.3, 35.9), (-85.3, 38.2), (-112.0, 38.2)],
    4: [(-122.0, -18.7), (-96.4, -18.7), (-96.4, -34.6), (-120.5, -34.6), (-122.5, -33.8)],
}
# Catapult tracks: (y, x) where the shuttle starts and where it stops
CATAPULTS = {1: ((58.0, 18.0), (152.5, 8.5)), 2: ((56.0, -3.9), (150.5, -8.2)), 3: ((-46.0, -17.9), (48.5, -26.4)), 4: ((-67.0, -30.3), (27.5, -31.7))}
# Jet blast deflectors: middle of the hinge (its forward edge) as (y, x), half the width, length
DEFLECTORS = {1: ((41.3, 19.6), 5.5, 4.4), 2: ((36.9, -2.9), 5.5, 4.4), 3: ((-54.6, -16.9), 5.5, 4.4), 4: ((-74.6, -30.0), 4.5, 4.4)}


def landing(along, aside=0.0):
    """a place in the landing area: metres from the ramp along its centre line, and to starboard of it -> (y, x)"""
    y0, x0 = -161.8, 12.4
    return y0 + along * np.cos(ANGLE) + aside * np.sin(ANGLE), x0 - along * np.sin(ANGLE) + aside * np.cos(ANGLE)


WIRES = {1: 54.0, 2: 66.2, 3: 78.4, 4: 90.6}  # m from the ramp along the centre line
WIRE_HALF = 15.3  # m from the centre line to the sheaves
WIRE_RUN = 104.0  # m a wire can be pulled out


def edge(side, y):
    """x of the deck's edge there, elevators in their place"""
    p = np.array(PORT if side < 0 else STARBOARD)
    return np.interp(y, p[:, 0], p[:, 1])


# ---------------------------------------------------------------------------------------------------- hull
_Y = [-162, -155, -145, -130, -110, -80, -40, 0, 40, 70, 90, 105, 120, 132, 142, 150, 155, 159.5]
_WATER = [13.5, 16.2, 18.0, 19.4, 20.2, 20.4, 20.4, 20.4, 20.3, 19.2, 16.6, 13.6, 9.9, 6.7, 3.9, 1.9, 0.75, 0.05]   # half width at the waterline
_TOP = [18.6, 19.6, 20.6, 21.3, 21.5, 21.5, 21.5, 21.5, 21.5, 21.4, 20.6, 19.2, 17.0, 14.8, 12.6, 10.6, 9.0, 7.4]      # below the flight deck
_KEEL = [-1.5, -2.6, -4.6, -7.4, -10.0, -11.3, -11.3, -11.3, -11.3, -11.3, -11.3, -11.3, -11.3, -11.2, -10.9, -9.6, -7.0, -2.5]
_FLAT = [2.0, 2.0, 2.2, 2.8, 4.5, 8.0, 9.0, 9.0, 8.0, 5.5, 4.0, 3.0, 2.3, 1.9, 1.6, 1.4, 1.2, 1.1]     # fullness under water
_FLARE = [1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.15, 1.35, 1.55, 1.8, 2.0, 2.15, 2.3, 2.4, 2.5]   # how hollow it is over the water


def _at(table, y):
    from scipy.interpolate import PchipInterpolator
    return PchipInterpolator(_Y, table)(y)


def hull(y, z):
    """half the width of the hull at a station and height. The stem leans forward over the water: y is taken along it"""
    y, z = np.broadcast_arrays(np.asarray(y, float), np.asarray(z, float))
    b, t, k, n, f = (_at(c, y) for c in (_WATER, _TOP, _KEEL, _FLAT, _FLARE))
    up = np.clip(z / 8.0, 0, None)
    over = b + (t - b) * np.where(f < 1.1, np.clip(up, 0, 1), np.clip(z / 15.5, 0, 1) ** f)
    d = np.clip(-z / np.maximum(-k, 0.1), 0, 1)
    under = b * (1 - d ** n) ** (1 / np.clip(n * 0.35, 1, 2.2))
    return np.where(z >= 0, over, under)


def rake(y, z):
    """the stem leans: how far ahead of its station a point of the hull is"""
    s = np.clip((np.asarray(y, float) - 120) / 39.5, 0, 1) ** 2.2
    return s * np.where(np.asarray(z) >= 0, np.clip(np.asarray(z) / 15.5, 0, 1.1) * 5.2, np.asarray(z) * 0.35)
