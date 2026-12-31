"""The pictures and materials of Iris' own airliner: paint, joints, rivets, dirt, bare metal, tyres and cockpit screens, all drawn here.

An invented airline: no maker's or real airline's name or mark is on it."""
import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont, ImageOps
from scipy.ndimage import gaussian_filter, zoom

import airframe as f
from airframe import BELLY, BODY, FIN, TAIL, WING, ZC
from meshes import picture

NAME, MARKS = "ALBORADA", "IR-S20"  # not a real airline, nor a real country's prefix
FONT = "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"

WHITE, WINE, PLUM = (238, 239, 238), (112, 14, 36), (52, 8, 34)
ORANGE, GOLD = (226, 92, 24), (240, 170, 44)
GREY, WING_GREY, DARK = (176, 180, 183), (150, 154, 157), (58, 60, 63)


def linear(c):
    c = np.asarray(c, float) / 255
    return np.where(c <= .04045, c / 12.92, ((c + .055) / 1.055) ** 2.4)


def noise(n, cells, seed, octaves=4, stretch=(1, 1)):
    """0..1, soft, repeats at the edges"""
    rng = np.random.default_rng(seed)
    out, amp = np.zeros((n, n), np.float32), 1.0
    for o in range(octaves):
        c = (max(2, int(cells * 2 ** o * stretch[0])), max(2, int(cells * 2 ** o * stretch[1])))
        if max(c) > n // 2:
            break
        g = rng.random(c).astype(np.float32)
        g = np.pad(g, 4, mode='wrap')
        z = zoom(g, (n / c[0], n / c[1]), order=1)
        a, b = int(4 * n / c[0]), int(4 * n / c[1])
        out += amp * z[a:a + n, b:b + n]
        amp *= .55
    out -= out.min()
    return out / out.max()


class Canvas:
    """one set of pictures. rgb 0..255, rough and metal 0..1, high: relief in units of a pixel's slope"""

    def __init__(self, n, colour, rough, metal=0.0):
        self.n, self.k = n, n / 4096
        self.rgb = np.empty((n, n, 3), np.float32)
        self.rgb[:] = colour
        self.rough = np.full((n, n), rough, np.float32)
        self.metal = np.full((n, n), metal, np.float32)
        self.high = np.zeros((n, n), np.float32)
        self.occ = np.ones((n, n), np.float32)

    def mask(self, draw):
        """a picture of what `draw` draws in white, smooth at its edges"""
        z = 2
        im = Image.new('L', (self.n * z, self.n * z))
        draw(ImageDraw.Draw(im), self.n * z)
        return np.asarray(im.resize((self.n, self.n), Image.BOX), np.float32) / 255

    def paint(self, m, colour=None, rough=None, metal=None, high=None):
        if colour is not None:
            self.rgb += m[..., None] * (np.asarray(colour, np.float32) - self.rgb)
        if rough is not None:
            self.rough += m * (rough - self.rough)
        if metal is not None:
            self.metal += m * (metal - self.metal)
        if high is not None:
            self.high += m * high

    def joints(self, paths, width=2.4, depth=1.0, dark=.42):
        """grooves between panels; paths: lists of points, 0..1"""
        m = self.mask(lambda d, n: [d.line([(x * n, y * n) for x, y in p], fill=255, width=max(1, round(width * n / 4096))) for p in paths])
        self.rgb *= 1 - dark * m[..., None]
        self.rough += m * (.75 - self.rough) * .6
        self.high -= depth * m

    def rivets(self, points, radius=1.5, high=.55):
        """heads of rivets, a little proud"""
        n = self.n
        P = np.asarray(points) * n
        P = P[(P.min(1) > 3) & (P.max(1) < n - 4)].astype(int)
        m = np.zeros((n, n), np.float32)
        m[P[:, 1], P[:, 0]] = 1
        s = max(.45, radius * self.k * .6)
        g = gaussian_filter(m, s)
        g /= max(g.max(), 1e-6)
        self.high += g * high
        self.rgb *= 1 - .07 * g[..., None]

    def out(self):
        """colour, roughness and metal, relief: as PIL pictures"""
        gy, gx = np.gradient(gaussian_filter(self.high, .5 * max(self.k, .5)))
        nx, ny = -gx, gy
        l_ = np.sqrt(nx ** 2 + ny ** 2 + 1)
        N = np.stack([nx / l_, ny / l_, 1 / l_], -1)
        im = lambda a: Image.fromarray(np.clip(a, 0, 255).astype(np.uint8))
        orm = np.stack([self.occ * 255, np.clip(self.rough, .05, 1) * 255, np.clip(self.metal, 0, 1) * 255], -1)
        return im(self.rgb), im(orm), im(N * 127.5 + 128)


def text(cv, words, at, high, turn=0, colour=(30, 30, 30), wide=1.0, mirror=False, **more):
    """letters; at: their middle (0..1), high and wide in shares of the picture"""
    ft = ImageFont.truetype(FONT, 240)
    x0, y0, x1, y1 = ft.getbbox(words)
    im = Image.new('L', (x1 - x0 + 8, y1 - y0 + 8))
    ImageDraw.Draw(im).text((4 - x0, 4 - y0), words, 255, ft)
    h = max(2, round(high * cv.n))
    w = max(2, round(h * im.width / im.height * wide))
    if mirror:
        im = ImageOps.mirror(im)
    im = im.resize((w, h), Image.LANCZOS).rotate(turn, expand=True)
    m = np.zeros((cv.n, cv.n), np.float32)
    X, Y = round(at[0] * cv.n - im.width / 2), round(at[1] * cv.n - im.height / 2)
    a = np.asarray(im, np.float32) / 255
    sx, sy = max(0, -X), max(0, -Y)
    ex, ey = min(im.width, cv.n - X), min(im.height, cv.n - Y)
    m[Y + sy:Y + ey, X + sx:X + ex] = a[sy:ey, sx:ex]
    cv.paint(m, colour, **more)
    return m


# ---------------------------------------------------------------- the colours of the airline

def bands(s, z, px):
    """the dawn that sweeps from the belly up into the fin: colour for points (s, z); px: size of a pixel, metres"""
    h = np.maximum(z - (ZC - 2.1), 0)
    d = s - (24.4 + .74 * h + .045 * h ** 1.6)
    c = np.empty(s.shape + (3,), np.float32)
    c[:] = WHITE

    def edge(at, colour):
        nonlocal c
        m = np.clip((d - at) / px + .5, 0, 1)[..., None]
        c = c + m * (colour - c)
    t = np.clip((d - 1.7) / 7.0, 0, 1)[..., None]
    deep = np.array(WINE) * (1 - t) + np.array(PLUM) * t
    for at, col in ((0, GOLD), (.34, WHITE), (.46, ORANGE), (1.10, WHITE), (1.22, deep)):
        edge(at, np.asarray(col, np.float32))
    return c


def body_picture(n):
    cv = Canvas(n, WHITE, .27)
    v, u = np.mgrid[0:n, 0:n].astype(np.float32)
    v, u = (v + .5) / n, (u + .5) / n
    rear = v > .5
    s = u * f.HALF + rear * f.HALF
    a = ((v * 2) % 1) * 360 - 180
    top, bot = BODY.top(s[0]), BODY.bot(s[0])
    top = np.where(rear, BODY.top(s[-1])[None], top[None]).astype(np.float32)
    bot = np.where(rear, BODY.bot(s[-1])[None], bot[None]).astype(np.float32)
    z = (top + bot) / 2 - (top - bot) / 2 * np.cos(np.radians(a))
    cv.rgb[:] = bands(s, z, .008)
    # a grey belly in front, under a fine line
    m = np.clip((ZC - 1.32 - z) / .008 + .5, 0, 1) * np.clip((24.8 + .74 * np.maximum(z - ZC + 2.1, 0) - s - .3) / .01, 0, 1)
    cv.paint(m, (196, 199, 201))
    cv.paint(np.exp(-((z - ZC + 1.30) / .012) ** 2) * (m < .5) * (s < 24.6), GOLD)

    def P(s_, a_):
        q = f.uv_body(np.array([s_]), np.array([a_]))[0]
        return float(q[0]), float(q[1])

    def path(pts):
        """splits at the middle of the body, where the picture does"""
        out = [[], []]
        for s_, a_ in pts:
            r = int(s_ > f.HALF)
            q = (s_ - (f.HALF if r else 0)) / f.HALF
            out[r].append((q, ((a_ + 180) / 360 + r) / 2))
        return [p for p in out if len(p) > 1]
    # joints of the skin
    frames = [1.02, 3.35, 6.20, 9.55, 12.75, 15.95, 19.1, 22.3, 25.4, 28.2, 30.0, 31.6, 33.3, 34.9, 36.75]
    around = np.linspace(-179.9, 179.9, 121)
    J = [path([(x, q) for q in around])[0] for x in frames]
    for q in (24, 50, 78, 122, 150, 179.6):
        for g in (-1, 1):
            b = 34.9 if q in (50, 122) else 31.6
            J += path([(x, g * q) for x in np.linspace(3.35, b, 90)])
    cv.joints(J, 2.2, .8, .26)
    # doors, cargo doors, exits, hatches
    D, seam = [], []
    for g in (-1, 1):
        for c, w, h in f.DOORS:
            D += path(closed(f.door_shape(c, w, f.SILL, f.SILL + h, g, .16)))
            seam += path(closed(f.door_shape(c, w, f.SILL, f.SILL + h, g, .16, .055)))
        for c in f.EXITS:
            D += path(closed(f.door_shape(c, .52, ZC + .18, ZC + 1.20, g, .10)))
    for c, w, h in f.CARGO:
        D += path(closed(f.door_shape(c, w, ZC - 1.62, ZC - 1.62 + h, 1, .09)))
    cv.joints(D, 3.6, 1.6, .62)
    cv.joints(seam, 2.0, .2, .30)
    small = []
    for g, c, z0, w, h in ((1, 6.7, -1.5, .5, .32), (-1, 3.1, -1.25, .42, .35), (-1, 10.2, -1.35, .55, .4), (-1, 7.1, -1.7, .45, .3), (1, 26.9, -.9, .42, .36), (-1, 27.4, -1.0, .6, .42),
                            (-1, 24.2, -1.4, .5, .4), (1, 32.6, .2, .4, .3), (-1, 33.1, .3, .4, .3), (1, 11.0, -1.4, .3, .2), (-1, 22.0, -1.3, .34, .34), (1, 34.8, .9, .8, .5), (-1, 34.8, .9, .8, .5)):
        small += path(closed(f.door_shape(c, w, ZC + z0, ZC + z0 + h, g, .05)))
    cv.joints(small, 2.4, 1.0, .40)
    # handles, sills of bare metal, marks
    H, sill, exits_ = [], [], []
    for g in (-1, 1):
        for c, w, h in f.DOORS:
            H.append(f.door_shape(c + g * 0 + .16, .20, f.SILL + .82, f.SILL + .90, g, .03))
            sill.append(f.door_shape(c, w - .06, f.SILL - .050, f.SILL - .018, g, .01))
    cells = lambda L_: lambda d, m: [d.polygon([(x * m, y * m) for x, y in p], fill=255) for q in L_ for p in path(q)]
    cv.paint(cv.mask(cells(H)), (70, 72, 75), .5, 0, -1.2)
    cv.paint(cv.mask(cells(sill)), (170, 172, 175), .35, .9)
    # rows of rivets along the frames and stringers
    R_ = []
    for x in np.arange(3.4, 34.8, .533):
        R_.append(np.stack([np.full(700, x), np.linspace(-179, 179, 700)], 1))
    for q in np.arange(-174, 175, 12.0):
        x = np.arange(3.4, 34.8, .032)
        R_.append(np.stack([x, np.full(len(x), q)], 1))
    R_ = np.concatenate(R_)
    r = R_[:, 0] > f.HALF
    cv.rivets(np.stack([(R_[:, 0] - r * f.HALF) / f.HALF, ((R_[:, 1] + 180) / 360 + r) / 2], 1), 1.4, .30)
    # names
    px = 1 / f.HALF
    around_ = 1 / 360 / 2 * f.K
    for g in (-1, 1):
        s0, z0 = 10.7, ZC + 1.34
        A = BODY.angle_at(s0, z0, g)
        x, y = P(s0, A)
        # letters 0.92 m high: along the skin, so higher on the picture than wide
        text(cv, NAME, (x, y), .92 * around_, 180 if g > 0 else 0, WINE, wide=px / around_ * 1.12, rough=.25)
        A = BODY.angle_at(33.4, ZC + .92, g)
        x, y = P(31.9, BODY.angle_at(31.9, ZC + .55, g))
        text(cv, MARKS, (x, y), .36 * around_, 180 if g > 0 else 0, WHITE, wide=px / around_, rough=.25)
        for c, w, h in f.DOORS:
            x, y = P(c + .75, BODY.angle_at(c, f.SILL + 1.1, g))
            text(cv, "EXIT", (x, y), .045 * around_, 180 if g > 0 else 0, (150, 30, 30), wide=px / around_)
    # dirt
    streak = noise(n, 5, 3, 5, (14, .7))
    cloud = noise(n, 9, 4, 5)
    low = np.clip((ZC - .7 - z) / 1.5, 0, 1)
    grime = low * (.25 + .75 * streak) * (.35 + .65 * cloud)
    grime += .10 * streak * cloud
    for x0, a0, w, l_ in ((5.4, 0, 14, 7), (27.6, 0, 22, 7), (22.4, 0, 60, 9), (36.4, 170, 60, 2)):  # behind the wheels, drains and the tail pipe
        d = np.clip((s - x0) / l_, 0, 1) * (s > x0)
        grime += .55 * np.exp(-3 * d) * (s > x0) * np.exp(-((a - a0) / w) ** 2) * (.3 + .7 * streak)
    grime = np.clip(grime, 0, .8)
    cv.rgb *= 1 - .30 * grime[..., None] * np.array([.9, 1.0, 1.12], np.float32)
    cv.rough += .30 * grime + .05 * (cloud - .5)
    cv.high += .10 * gaussian_filter(np.random.default_rng(1).random((n, n)).astype(np.float32), 9 * cv.k) * 3  # the skin is not a mirror
    return cv


def closed(p):
    return list(map(tuple, p)) + [tuple(p[0])]


def wing_picture(n, right):
    cv = Canvas(n, WING_GREY, .36)
    v, u = np.mgrid[0:n, 0:n].astype(np.float32)
    p, below = (v + .5) / n * 18, u >= n / 2
    s = (((u + .5) / n * 2) % 1) * f.WING_S + f.WING_S0
    le, c = WING.le(p[:, :1]), WING.c(p[:, :1])
    x = (s - le) / c

    def P(s_, p_, b):
        return ((s_ - f.WING_S0) / f.WING_S + b) / 2, p_ / 18
    cv.paint(((x < .0) & (x > -9)).astype(np.float32) * 0, None)
    # the box between the spars: lighter paint above, and grey below
    box = np.clip((x - .15) / .003, 0, 1) * np.clip((.70 - x) / .003, 0, 1)
    cv.paint(box * ~below, (160, 164, 167))
    cv.paint(box * below, (172, 176, 179))
    J, fine = [], []
    for b in (0, 1):
        for q in (.15, .32, .50, .66):
            J.append([P(WING.le(y) + q * WING.c(y), y, b) for y in np.linspace(2, 16.5, 60)])
        for y in np.arange(3.1, 16.5, .74 if b else 1.48):
            fine.append([P(WING.le(y) + q * WING.c(y), y, b) for q in np.linspace(.15, .66, 12)])
        for y in np.arange(2.9, 16.5, 1.1):
            fine.append([P(WING.le(y) + q * WING.c(y), y, b) for q in np.linspace(.80, 1, 4)])
    cv.joints(J, 2.4, 1.0, .34)
    cv.joints(fine, 1.8, .6, .20)
    ov = []
    for y in np.arange(3.3, 16.2, .74):  # covers of the tanks, below
        for q in (.41,) if y > 9 else (.28, .47):
            sc, r0, r1 = WING.le(y) + q * WING.c(y), .20 if y < 12 else .15, .13
            ov.append([P(sc + r0 * np.cos(t), y + r1 * np.sin(t), 1) for t in np.linspace(0, 2 * np.pi, 41)])
    cv.joints(ov, 2.6, 1.2, .45)
    R_ = []
    for b in (0, 1):
        for q in np.arange(.17, .66, .055):
            y = np.arange(2.6, 16.4, .028)
            R_.append(np.stack(P(WING.le(y) + q * WING.c(y), y, b), 1))
        for q in (.76, .84, .92, .97):
            y = np.arange(2.6, 16.4, .04)
            R_.append(np.stack(P(WING.le(y) + q * WING.c(y), y, b), 1))
    cv.rivets(np.concatenate(R_), 1.4, .30)
    # walkway of the emergency exits and its line
    way = [P(q, y, 0) for q, y in ((13.9, 1.9), (17.0, 1.9), (17.0, 4.0), (15.9, 4.0), (14.6, 2.8))]
    m = cv.mask(lambda d, z: d.polygon([(a * z, b * z) for a, b in way], fill=255))
    cv.paint(m, (92, 95, 98), .85)
    cv.paint(cv.mask(lambda d, z: d.line([(a * z, b * z) for a, b in way + way[:1]], fill=255, width=max(1, z // 700))), (200, 196, 180))
    for y in (7.0, 9.3, 11.6, 14.2):
        q = P(float(WING.le(y) + .62 * WING.c(y)) - .15, y, 0)
        text(cv, "NO STEP", q, .0045 * 2, 90, (50, 50, 52), wide=.6, mirror=right)
    for b, y0 in ((1, 10.6),):
        q = P(float(WING.le(y0) + .40 * WING.c(y0)), y0, b)
        text(cv, MARKS, q, .036, 90, (40, 42, 46), wide=1.35, mirror=not right)
    streak = noise(n, 5, 13, 5, (22, .9))
    cloud = noise(n, 7, 14, 5)
    g = .45 * streak * cloud + .25 * np.clip((x - .55) / .45, 0, 1) * streak + .22 * below * streak
    soot = np.exp(-((p - 5.75) / .55) ** 2) * below * np.clip((x - .1) * 1.4, 0, 1)
    g = np.clip(g + .55 * soot * (.4 + .6 * streak), 0, .85)
    cv.rgb *= 1 - .34 * g[..., None] * np.array([.92, 1, 1.1], np.float32)
    cv.rough += .26 * g + .08 * (cloud - .5)
    # leading edge: worn to the metal
    edge = np.clip((.036 - x) / .004, 0, 1) * (x > -.2)
    cv.paint(edge, (196, 199, 203), .26, .95)
    return cv


def tail_picture(n):
    cv = Canvas(n, WHITE, .27)
    N4 = n
    v, u = np.mgrid[0:n, 0:n].astype(np.float32)
    v, u = (v + .5) / n, (u + .5) / n

    def region(box):
        u0, v0, u1, v1 = box
        i0, i1, j0, j1 = round(v0 * n), round(v1 * n), round(u0 * n), round(u1 * n)
        k = (slice(i0, i1), slice(j0, j1))
        return k, (u[k] - u0) / (u1 - u0), (v[k] - v0) / (v1 - v0)
    streak, cloud = noise(n, 6, 23, 5, (16, .8)), noise(n, 9, 24, 5)

    # fin
    k, a, b = region(f.AREA_FIN)
    s, z = 28.0 + a * 9.2, f.FIN_FOOT - .4 + (1 - b) * 6.6
    c = bands(s, z, .006)
    # its mark: a sun over the horizon
    cx, cz, r = 34.25, f.FIN_FOOT + 3.0, .86
    d = np.hypot(s - cx, z - cz)
    ang = np.degrees(np.arctan2(z - cz, s - cx))
    aa = lambda q: np.clip(q / .005 + .5, 0, 1)[..., None]
    up = aa(z - cz)
    c = c + aa(r - d) * up * (np.array(GOLD) - c)
    ray = np.abs(((ang + 15) % 30) - 15)
    rl = 1.72 - .22 * ((np.round(ang / 30) % 2) == 0)
    c = c + aa((5.2 - ray) * d * np.pi / 180) * aa(d - 1.05) * aa(rl - d) * up * (np.array(ORANGE) - c)
    for q, w in ((-.16, .10), (-.36, .07), (-.52, .04)):
        c = c + aa(w / 2 - np.abs(z - cz - q)) * aa(1.5 + q - np.abs(s - cx)) * (np.array(GOLD) - c)
    corner = (a < .19) & (b < .30)  # the sharklets
    c[corner] = np.array(WINE)
    cv.rgb[k] = c
    # tailplane
    k, a, b = region(f.AREA_TAIL)
    cv.rgb[k] = np.array(WING_GREY) + 14
    cv.rough[k] = .34
    s, p, low = 31.5 + ((a * 2) % 1) * 5.6, b * 6.4, a > .5
    x = (s - TAIL.le(p[:, :1])) / TAIL.c(p[:, :1])
    e = np.clip((.05 - x) / .004, 0, 1)
    cv.rgb[k] += e[..., None] * (np.array((198, 200, 204)) - cv.rgb[k])
    cv.metal[k] = e * .95
    cv.rough[k] += e * (.26 - cv.rough[k])
    # cowl
    k, a, b = region(f.AREA_COWL)
    d = a * 4.0
    c = np.empty(d.shape + (3,), np.float32)
    c[:] = WINE
    for q0, q1, col in ((2.62, 2.74, GOLD), (2.80, 2.98, ORANGE), (3.04, 9, WHITE)):
        c = c + (np.clip((d - q0) / .004, 0, 1) * np.clip((q1 - d) / .004, 0, 1))[..., None] * (np.array(col) - c)
    cv.rgb[k] = c
    # belly
    k, a, b = region(f.AREA_BELLY)
    cv.rgb[k] = (196, 199, 201)

    J, fine, R_ = [], [], []
    uf = lambda s_, z_: tuple(f.uv_fin(s_, z_))
    for h in (1.2, 2.6, 4.0, 5.3):
        J.append([uf(FIN.le(h) + q * FIN.c(h), f.FIN_FOOT + h) for q in np.linspace(0, 1, 20)])
    for q in (.08, .24, .69):
        J.append([uf(FIN.le(h) + q * FIN.c(h), f.FIN_FOOT + h) for h in np.linspace(-.3, 6, 40)])
    for h in np.arange(.5, 6, .5):
        R_.append(np.array([uf(FIN.le(h) + q * FIN.c(h), f.FIN_FOOT + h) for q in np.linspace(.09, .68, 130)]))
    for low in (0, 1):
        ut = lambda s_, p_: tuple(f.uv_tail(s_, p_, low))
        for q in (.08, .30, .66):
            J.append([ut(TAIL.le(p_) + q * TAIL.c(p_), p_) for p_ in np.linspace(.3, 6.1, 30)])
        for p_ in np.arange(1.2, 6, .8):
            fine.append([ut(TAIL.le(p_) + q * TAIL.c(p_), p_) for q in np.linspace(.08, 1, 14)])
            R_.append(np.array([ut(TAIL.le(p_ + .05) + q * TAIL.c(p_ + .05), p_ + .05) for q in np.linspace(.1, .65, 60)]))
    uc = lambda d_, a_: tuple(f.uv_cowl(d_, a_))
    for d_ in (1.02, 2.55):
        J.append([uc(d_, q) for q in np.linspace(0, 359.9, 60)])
    for q in (2, 88, 92, 178, 270):
        J.append([uc(d_, q) for d_ in np.linspace(.27 if q in (270,) else 1.02, 3.58, 30)])
    for q0, d0, w, h in ((150, 1.4, .30, 14), (30, 1.4, .30, 14), (215, 1.7, .5, 20), (325, 1.7, .5, 20)):
        fine.append([uc(d0, q0), uc(d0 + w, q0), uc(d0 + w, q0 + h), uc(d0, q0 + h), uc(d0, q0)])
    for q in np.arange(5, 360, 20):
        for d_ in (1.0, 1.05, 2.53, 2.58):
            R_.append(np.array([uc(d_, q + t) for t in np.linspace(0, 19, 14)]))
    ub = lambda s_, a_: tuple(f.uv_belly(s_, a_))
    for s_ in (11.6, 13.2, 14.9, 16.9, 18.5, 20.1, 21.7):
        J.append([ub(s_, q) for q in np.linspace(-124, 124, 70)])
    for q in (-95, -60, -30, 0, 30, 60, 95):
        J.append([ub(s_, q) for s_ in np.linspace(10.6, 16.9, 30)])
        J.append([ub(s_, q) for s_ in np.linspace(18.5, 22.9, 30)])
    for s_ in np.arange(10.8, 23, .4):
        R_.append(np.array([ub(s_, q) for q in np.linspace(-122, 122, 260)]))
    cv.joints(J, 2.2, .9, .32)
    cv.joints(fine, 1.9, .7, .28)
    cv.rivets(np.concatenate(R_), 1.4, .30)
    for q, turn in ((60, 90), (240, 90)):
        pass
    # dirt: most on the belly, streaks behind the engine's joints
    g = .28 * streak * cloud
    k, a, b = region(f.AREA_BELLY)
    d = np.abs(b * 260 - 130)
    g[k] += np.clip(1 - d / 90, 0, 1) * (.25 + .5 * streak[k]) + .5 * np.exp(-((d - 45) / 18) ** 2) * (a > .62) * streak[k]
    k, a, b = region(f.AREA_COWL)
    g[k] += .35 * np.exp(-(((b * 360 - 270) / 40) ** 2)) * streak[k] + .15 * np.clip(a * 1.3 - .3, 0, 1) * streak[k]
    g = np.clip(g, 0, .8)
    cv.rgb *= 1 - .34 * g[..., None] * np.array([.92, 1, 1.1], np.float32)
    cv.rough += .28 * g + .05 * (cloud - .5)
    cv.high += .10 * gaussian_filter(np.random.default_rng(2).random((n, n)).astype(np.float32), 9 * cv.k) * 3
    return cv


def grunge(n):
    """a picture that repeats: fine dirt and scratches, for everything without one of its own"""
    a, b = noise(n, 6, 31, 6), noise(n, 24, 32, 4)
    c = 1 - .09 * np.clip(a * 1.6 - .75, 0, 1) - .04 * b
    rgb = np.repeat((c * 255)[..., None], 3, -1).astype(np.uint8)
    im = Image.new('L', (n, n), 0)
    d = ImageDraw.Draw(im)
    rng = np.random.default_rng(7)
    for _ in range(140):
        x, y = rng.random(2) * n
        t, l_ = rng.random() * 6.28, rng.random() ** 2 * n * .12
        d.line((x, y, x + np.cos(t) * l_, y + np.sin(t) * l_), fill=int(60 + 120 * rng.random()), width=1)
    scr = np.asarray(im, np.float32) / 255
    rough = np.clip(.72 + .16 * a + .08 * b - .12 * scr, 0, 1)
    gy, gx = np.gradient(gaussian_filter(a * 1.5 + b * 1.5 - scr * 1.0, .7, mode='wrap'))
    N = np.stack([-gx, gy, np.ones_like(gx)], -1)
    N /= np.linalg.norm(N, axis=-1, keepdims=True)
    orm = np.stack([np.full_like(rough, 1), rough, np.ones_like(rough)], -1)
    return Image.fromarray(rgb), Image.fromarray((orm * 255).astype(np.uint8)), Image.fromarray((N * 127.5 + 128).astype(np.uint8))


def screens(n=2048):
    """instruments: six screens on the left three quarters, overhead panel and pedestal on the right"""
    im = Image.new('RGB', (n, n // 2), (4, 5, 7))
    d = ImageDraw.Draw(im)
    q = n // 4
    ft = lambda h: ImageFont.truetype(FONT, h)
    green, cyan, amber, white, magenta = (40, 230, 90), (60, 210, 240), (250, 160, 30), (230, 235, 240), (230, 80, 220)

    def pfd(x, y):
        x0, y0, x1, y1 = x + q * .24, y + q * .16, x + q * .76, y + q * .78
        m = (y0 + y1) / 2 + q * .03
        d.rounded_rectangle((x0, y0, x1, y1), q // 14, fill=(28, 112, 206))
        d.rectangle((x0, m, x1, y1 - q / 14), fill=(120, 72, 30))
        d.rounded_rectangle((x0, m, x1, y1), q // 14, fill=(120, 72, 30))
        d.line((x0, m, x1, m), fill=white, width=3)
        for i in range(-3, 4):
            w = q * (.09 if i % 2 == 0 else .05)
            if i:
                d.line((x + q / 2 - w, m + i * q * .065, x + q / 2 + w, m + i * q * .065), fill=white, width=2)
        for g in (-1, 1):
            d.rectangle((x + q / 2 + g * q * .17 - q * .06, m - 5, x + q / 2 + g * q * .17 + q * .06, m + 5), fill=(0, 0, 0), outline=(250, 220, 40), width=2)
        for a, b in ((.06, .20), (.80, .92)):
            d.rectangle((x + q * a, y0, x + q * b, y1), fill=(50, 54, 60))
            for i in range(9):
                yy = y0 + (y1 - y0) * (i + .5) / 9
                d.line((x + q * (b - .02), yy, x + q * b, yy), fill=white, width=2)
                d.text((x + q * (a + .012), yy - q * .02), str((320 - i * 20) if a < .5 else 100 - i * 5), white, ft(q // 26))
            d.rectangle((x + q * (a - .01), m - q * .032, x + q * (b + .01), m + q * .032), fill=(0, 0, 0), outline=(250, 220, 40), width=2)
            d.text((x + q * (a + .01), m - q * .022), "241" if a < .5 else "080", green, ft(q // 20))
        d.rectangle((x0, y + q * .84, x1, y + q * .92), fill=(50, 54, 60))
        for i in range(8):
            d.text((x0 + (x1 - x0) * (i + .2) / 8, y + q * .855), str(20 + i), white, ft(q // 28))
        for i, t in enumerate(("SPEED", "ALT CRZ", "NAV", "AP1")):
            d.text((x + q * (.06 + .23 * i), y + q * .05), t, green, ft(q // 24))

    def nd(x, y):
        c = (x + q / 2, y + q * .80)
        for r in (.28, .56):
            d.arc((c[0] - q * r, c[1] - q * r, c[0] + q * r, c[1] + q * r), 200, 340, fill=white, width=2)
        for a in range(200, 341, 10):
            t = np.radians(a)
            r0 = .56 if a % 20 else .60
            d.line((c[0] + np.cos(t) * q * .53, c[1] + np.sin(t) * q * .53, c[0] + np.cos(t) * q * r0, c[1] + np.sin(t) * q * r0), fill=white, width=2)
        pts = [c, (c[0] + q * .03, c[1] - q * .24), (c[0] - q * .12, c[1] - q * .42), (c[0] - q * .05, c[1] - q * .60)]
        d.line(pts, fill=green, width=4)
        for p, t in zip(pts[1:], ("LEPAL", "BAZAS", "HORNO")):
            d.regular_polygon((p[0], p[1], q * .018), 4, fill=None, outline=green)
            d.text((p[0] + q * .03, p[1] - q * .02), t, green, ft(q // 26))
        d.polygon([(c[0], c[1] - q * .04), (c[0] - q * .03, c[1] + q * .04), (c[0] + q * .03, c[1] + q * .04)], outline=(250, 220, 40))
        d.text((x + q * .05, y + q * .05), "GS 452  TAS 447", white, ft(q // 24))
        d.text((x + q * .70, y + q * .05), "HORNO", green, ft(q // 24))
        d.text((x + q * .70, y + q * .10), "38 NM", cyan, ft(q // 24))

    def engines(x, y):
        for i, g in enumerate((.30, .70)):
            for j, (h, t, v) in enumerate(((.20, "N1", "84.6"), (.46, "EGT", "612"))):
                c = (x + q * g, y + q * h)
                d.arc((c[0] - q * .12, c[1] - q * .12, c[0] + q * .12, c[1] + q * .12), 180, 20, fill=white, width=3)
                t_ = np.radians(300 - 8 * j)
                d.line((c[0], c[1], c[0] + np.cos(t_) * q * .12, c[1] + np.sin(t_) * q * .12), fill=green, width=4)
                d.text((c[0] - q * .02, c[1] + q * .02), v, green, ft(q // 18))
                if i == 0:
                    d.text((x + q * .465, y + q * h - q * .02), t, white, ft(q // 24))
        for i, (t, v) in enumerate((("N2", "91.3   91.2"), ("FF", "1180   1190"), ("FOB", "9840 KG"))):
            d.text((x + q * .16, y + q * (.64 + .06 * i)), t, white, ft(q // 24))
            d.text((x + q * .36, y + q * (.64 + .06 * i)), v, green, ft(q // 22))
        d.line((x + q * .06, y + q * .84, x + q * .94, y + q * .84), fill=white, width=2)
        d.text((x + q * .08, y + q * .87), "SEAT BELTS", green, ft(q // 22))

    def systems(x, y):
        d.text((x + q * .40, y + q * .05), "FUEL", white, ft(q // 16))
        for i in range(3):
            x0 = x + q * (.08 + .30 * i)
            d.rectangle((x0, y + q * .30, x0 + q * .24, y + q * .52), outline=white, width=3)
            d.text((x0 + q * .04, y + q * .38), ("4210", "1420", "4210")[i], green, ft(q // 18))
            d.line((x0 + q * .12, y + q * .30, x0 + q * .12, y + q * .18), fill=green, width=4)
            d.rectangle((x0 + q * .09, y + q * .21, x0 + q * .15, y + q * .26), outline=green, width=3)
        d.line((x + q * .20, y + q * .18, x + q * .80, y + q * .18), fill=green, width=4)
        d.text((x + q * .06, y + q * .86), "TAT -18 C   SAT -47 C    16 H 40", white, ft(q // 24))
    for i, g in enumerate((pfd, nd, engines, systems, nd, pfd)):
        g((i % 3) * q, (i // 3) * q)
    rng = np.random.default_rng(5)
    for y0, over in ((0, True), (q, False)):  # buttons
        d.rectangle((3 * q, y0, 4 * q, y0 + q), fill=(38, 44, 52) if over else (34, 39, 46))
        for i in range(9):
            for j in range(11):
                x, y = 3 * q + q * (.05 + .105 * i), y0 + q * (.04 + .087 * j)
                if rng.random() < .16:
                    continue
                w = q * .062
                if rng.random() < .25:
                    d.ellipse((x + w * .1, y, x + w * .9, y + w * .8), fill=(18, 19, 21), outline=(120, 124, 128))
                    d.line((x + w * .5, y + w * .4, x + w * .75, y + w * .1), fill=white, width=2)
                else:
                    lit = rng.random()
                    d.rectangle((x, y, x + w, y + w * .72), fill=(16, 17, 19), outline=(90, 94, 98))
                    if lit < .42:
                        d.rectangle((x + w * .2, y + w * .42, x + w * .8, y + w * .58), fill=(green, amber, cyan, white)[int(lit * 9.5) % 4])
                d.line((x, y + w * .92, x + w, y + w * .92), fill=(110, 116, 122), width=1)
    return im


def make(n):
    """materials and pictures; n: size of the large pictures"""
    pics = {}
    for name, cv in (("body", body_picture(n)), ("wing", wing_picture(n, False)), ("wing_r", wing_picture(n, True)), ("tail", tail_picture(n))):
        rgb, orm, high = cv.out()
        pics[name] = picture(rgb)
        if name == "wing_r":  # only its letters differ
            continue
        pics[name + "_orm"] = picture(orm.resize((n // 2, n // 2), Image.BOX), quality=90)
        pics[name + "_normal"] = picture(high, quality=94)
        del cv
    g = grunge(1024 if n > 2000 else 512)
    pics["grunge"], pics["grunge_orm"], pics["grunge_normal"] = picture(g[0]), picture(g[1], quality=90), picture(g[2])
    pics["screens"] = picture(screens(), quality=94)

    def m(rgb, rough, metal=0.0, own=None, bump=None, glow=None, **more):
        """own: a set of pictures; else the fine dirt over a plain colour"""
        s = own or "grunge"
        pbr = {"baseColorTexture": {"index": s}, "metallicRoughnessTexture": {"index": s + "_orm"}}
        if own:
            pbr |= {"metallicFactor": 1.0, "roughnessFactor": 1.0}
        else:
            pbr |= {"baseColorFactor": [*np.round(linear(rgb), 5).tolist(), 1.0], "metallicFactor": metal, "roughnessFactor": min(1.0, rough / .80)}
        out = {"pbrMetallicRoughness": pbr, "normalTexture": {"index": s + "_normal", "scale": 1.0 if bump is None else bump}}
        if glow:
            out["emissiveFactor"] = glow
        return out | more

    def plain(rgb, rough, metal=0.0, alpha=1.0, glow=None, **more):
        out = {"pbrMetallicRoughness": {"baseColorFactor": [*np.round(linear(rgb), 5).tolist(), alpha], "metallicFactor": metal, "roughnessFactor": rough}}
        if glow:
            out["emissiveFactor"] = glow
        if alpha < 1:
            out |= {"alphaMode": "BLEND"}
        return out | more
    two = {"doubleSided": True}
    mats = {
        "airliner_body": m(0, 0, own="body"), "airliner_wing": m(0, 0, own="wing"), "airliner_tail": m(0, 0, own="tail"),
        "airliner_wing_r": m(0, 0, own="wing"),
        "airliner_white": m((236, 237, 236), .28, bump=.12), "airliner_grey": m((168, 172, 175), .36, bump=.15),
        "airliner_slat": m((206, 208, 211), .30, 1.0, bump=.10), "airliner_metal": m((172, 175, 178), .42, .9, bump=.25),
        "airliner_metal_dark": m((96, 97, 100), .48, .9, bump=.3), "airliner_inner": m((88, 92, 88), .70, .1, bump=.5),
        "airliner_bay": m((176, 178, 168), .62, bump=.5), "airliner_gear": m((206, 209, 211), .36, bump=.25),
        "airliner_chrome": plain((222, 224, 227), .07, 1.0), "airliner_steel": m((150, 152, 156), .34, 1.0, bump=.3),
        "airliner_engine": m((128, 116, 104), .40, 1.0, bump=.3), "airliner_hot": m((92, 78, 68), .48, 1.0, bump=.5),
        "airliner_fan": m((74, 78, 84), .30, .85, bump=.1), "airliner_spinner": m((34, 35, 38), .35, bump=.1),
        "airliner_duct": m((112, 115, 118), .55, bump=.4), "airliner_soot": m((22, 21, 21), .92, bump=.5),
        "airliner_tyre": m((30, 30, 31), .86, bump=1.0), "airliner_wheel": m((196, 198, 200), .38, .55, bump=.35),
        "airliner_brake": m((62, 58, 56), .60, .8, bump=.6), "airliner_hose": m((26, 27, 29), .55, bump=.3),
        "airliner_seal": plain((20, 21, 22), .70), "airliner_trim": m((222, 222, 218), .55, bump=.1),
        "airliner_glass": plain((40, 50, 54), .03, 0.0, .15), "airliner_cabin_window": plain((14, 17, 21), .06, 0.0),
        "airliner_lamp": plain((245, 246, 248), .05, .2, glow=[.12, .12, .12]), "airliner_lamp_red": plain((190, 22, 16), .08, glow=[.05, 0, 0]),
        "airliner_lamp_green": plain((16, 150, 70), .08, glow=[0, .04, .01]),
        "airliner_lining": m((206, 210, 213), .80, bump=.6, **two), "airliner_carpet": m((66, 74, 90), .95, bump=1.0),
        "airliner_panel": m((126, 142, 156), .62, bump=.4), "airliner_shield": m((26, 27, 29), .92, bump=1.0),
        "airliner_seat": m((62, 82, 122), .85, bump=1.0), "airliner_display": plain((10, 10, 10), .3, glow=[.55, .30, .05]),
        "airliner_screen": {"pbrMetallicRoughness": {"baseColorTexture": {"index": "screens"}, "metallicFactor": 0.0, "roughnessFactor": .22},
                            "emissiveTexture": {"index": "screens"}, "emissiveFactor": [.55, .55, .55]},
    }
    mats["airliner_wing_r"]["pbrMetallicRoughness"]["baseColorTexture"] = {"index": "wing_r"}
    return mats, pics
