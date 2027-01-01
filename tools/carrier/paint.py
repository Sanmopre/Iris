"""The pictures of the carrier: flight deck with its lines and wear, hull with plates, rust and draft marks, painted steel."""
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont
from scipy.ndimage import gaussian_filter, zoom

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "aircraft"))
import shape as S  # noqa: E402
from meshes import picture  # noqa: E402

FONT = "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"
WHITE, YELLOW, RED = (226, 226, 220), (214, 172, 44), (168, 44, 32)
TILE = 83.0       # m along the ship that one deck picture covers, four of them
WIDE0 = -41.5     # x of its port side
Y0 = -166.0


def noise(h, w, size, seed, octaves=4):
    """0..1; size: of its largest blotches, in pixels"""
    r = np.random.default_rng(seed)
    out, amp, total = np.zeros((h, w), np.float32), 1.0, 0.0
    for o in range(octaves):
        s = max(size / 2 ** o, 2)
        g = r.random((int(h / s) + 3, int(w / s) + 3)).astype(np.float32)
        z = zoom(g, s, order=1)[:h, :w]
        out += amp * z
        total += amp
        amp *= .55
    return np.clip((out / total - .5) * 1.9 + .5, 0, 1)


def normal(high, k=1.0):
    """relief (up = brighter) to a normal map"""
    gy, gx = np.gradient(high.astype(np.float32))
    n = np.stack([-gx * k, gy * k, np.ones_like(high)], -1)
    n /= np.linalg.norm(n, axis=-1, keepdims=True)
    return Image.fromarray(((n * .5 + .5) * 255).round().astype(np.uint8))


def orm(rough, metal=0.0):
    a = np.stack([np.ones_like(rough), rough, np.broadcast_to(np.float32(metal), rough.shape)], -1)
    return Image.fromarray((np.clip(a, 0, 1) * 255).astype(np.uint8))


def block(d, digit, x, y, w, h, t, fill):
    """a digit 6 or 8 of straight strokes with cut corners, as on the ship; x, y: its top left"""
    c = t * .75
    mid = y + h * .47
    ring = lambda a, b: [(x + t / 2 + c, a), (x + w - t / 2 - c, a), (x + w - t / 2, a + c), (x + w - t / 2, b - c), (x + w - t / 2 - c, b), (x + t / 2 + c, b),  # noqa: E731
                         (x + t / 2, b - c), (x + t / 2, a + c)]
    top, low = y + t / 2, y + h - t / 2

    def stroke(p, closed):
        p = p + p[:1] if closed else p
        d.line(p, fill=fill, width=int(t), joint='curve')
        for q in (p if closed else p[:-1]):
            d.ellipse((q[0] - t / 2, q[1] - t / 2, q[0] + t / 2, q[1] + t / 2), fill=fill)
    if digit == '8':
        stroke(ring(top, mid), True)
        stroke(ring(mid, low), True)
    else:
        stroke(ring(mid, low), True)
        stroke([(x + t / 2, mid + c), (x + t / 2, top + c), (x + t / 2 + c, top), (x + w - t / 2 - c, top), (x + w - t / 2, top + c),
                (x + w - t / 2, top + c + h * .09), (x + w - t / 2, top + c + h * .09)], False)


# ---------------------------------------------------------------------------------------------------- deck
def deck_tile(i, n):
    """the i-th quarter of the deck from the stern: albedo, normal, roughness. Up in the picture is ahead, right is starboard"""
    k = n / TILE
    y0 = Y0 + i * TILE

    def at(y, x):
        return ((x - WIDE0) * k, (y0 + TILE - y) * k)

    def layer(draw, width=1):
        im = Image.new('L', (n, n))
        draw(ImageDraw.Draw(im))
        return np.asarray(im, np.float32) / 255

    def line(d, a, b, w, fill=255):
        a, b = np.array(at(*a)), np.array(at(*b))
        t = (b - a) / max(np.hypot(*(b - a)), 1e-6)
        s = np.array([-t[1], t[0]]) * w * k / 2
        d.polygon([tuple(a + s), tuple(b + s), tuple(b - s), tuple(a - s)], fill=fill)

    def dashes(d, a, b, w, on, off, fill=255, start=0.0):
        a, b = np.array(a, float), np.array(b, float)
        long = np.hypot(*(b - a))
        t = start
        while t < long:
            line(d, a + (b - a) * t / long, a + (b - a) * min(t + on, long) / long, w, fill)
            t += on + off

    def outline(d, pts, w, on=None, off=0.0):
        for a, b in zip(pts, pts[1:] + pts[:1]):
            line(d, a, b, w) if on is None else dashes(d, a, b, w, on, off)

    yy = y0 + TILE - (np.arange(n, dtype=np.float32) + .5)[:, None] / k
    xx = WIDE0 + (np.arange(n, dtype=np.float32) + .5)[None, :] / k
    c, s = np.cos(S.ANGLE), np.sin(S.ANGLE)
    oy, ox = S.landing(0, 0)
    along, aside = (yy - oy) * c - (xx - ox) * s, (yy - oy) * s + (xx - ox) * c  # in the landing area

    # non-skid: dark, in patches laid at different times, trodden and washed out
    tone = 47 + 9 * (noise(n, n, 15 * k, 10 + i) - .5) + 9 * (noise(n, n, 2.2 * k, 20 + i) - .5) + 8 * (noise(n, n, 6, 30 + i, 2) - .5)
    rng = np.random.default_rng(5)
    for _ in range(46):  # new patches of non-skid, squared with the ship or with the landing area
        py, px, h, w = rng.uniform(-155, 158), rng.uniform(-36, 34), rng.uniform(4, 22), rng.uniform(3, 11)
        t, rot = rng.uniform(-9, 8), rng.random() < .4
        if rot:
            a0, b0 = (py - oy) * c - (px - ox) * s, (py - oy) * s + (px - ox) * c
            m = (np.abs(along - a0) < h) & (np.abs(aside - b0) < w)
        else:
            m = (np.abs(yy - py) < h) & (np.abs(xx - px) < w)
        tone = tone + m * t
    rgb = np.repeat(tone[..., None], 3, 2) * np.array([.985, 1.0, 1.02], np.float32)
    rough = .86 + .10 * (noise(n, n, 1.5 * k, 40 + i) - .5)
    high = .8 * np.random.default_rng(50 + i).random((n, n), np.float32)
    high += 1.2 * noise(n, n, 5, 60 + i, 1)
    metal = np.zeros((n, n), np.float32)

    def paint(m, colour, r=None, wear=.0):
        nonlocal rgb, rough
        if wear:
            m = m * np.clip(1.15 - wear * worn, 0, 1)
        rgb = rgb + m[..., None] * (np.array(colour, np.float32) - rgb)
        if r is not None:
            rough = rough + m * (r - rough)
    worn = np.clip(noise(n, n, .9 * k, 70 + i) * 1.5 - .25 + .5 * (noise(n, n, 7, 75 + i, 2) - .5), 0, 1)

    # weld seams of the deck plates
    m = layer(lambda d: [line(d, (y, -42), (y, 42), .03) for y in np.arange(-160, 168, 9.15)] + [line(d, (-166, x), (166, x), .03) for x in np.arange(-36, 40, 3.05)])
    high += 1.6 * m
    rgb = rgb * (1 - .08 * m[..., None])

    # dirt and oil that wheels carry about; the landing area with its skid marks; the catapults with burnt grease
    rgb *= (1 - .16 * np.clip(noise(n, n, 7 * k, 80 + i) * 1.6 - .8, 0, 1))[..., None]
    lane = np.exp(-(aside / 4.2) ** 2) * np.clip((along - 30) / 18, 0, 1) * np.clip((205 - along) / 90, 0, 1)
    streak = zoom(np.random.default_rng(3).random((1400, 24)).astype(np.float32), (1, 20), order=1)
    st = streak[np.clip(((aside + 12) / 24 * 1399).astype(int), 0, 1398), np.clip((along / 240 * 479).astype(int), 0, 478)]
    rgb *= (1 - lane * (.18 + .42 * np.clip(st * 1.7 - .55, 0, 1)))[..., None]
    rough -= .18 * lane * st
    for j, ((a, ax), (b, bx)) in S.CATAPULTS.items():
        u = np.clip((yy - a) / (b - a), -.15, 1.08)
        off = np.abs(xx - (ax + (bx - ax) * u))
        inside = (yy > a - 14) & (yy < b + 7)
        g = np.exp(-(off / 1.9) ** 2) * inside
        rgb *= (1 - .42 * g * (.6 + .6 * noise(n, n, 1.1 * k, 90 + j)))[..., None]
        rough -= .22 * g
    if i == 0:  # the round-down and the ramp: bare, light
        ramp = along < 4.4
        rgb = np.where(ramp[..., None], rgb * .25 + np.array([150, 148, 140]) * .75 * (.85 + .3 * worn[..., None]), rgb)

    # the lines. Across the landing area first, then the others
    def L(a, o):
        return S.landing(a, o)
    ends = 262
    m = layer(lambda d: [line(d, L(0, -8.75), L(232, -8.75), .9), line(d, L(0, 8.75), L(ends, 8.75), .9)])
    paint(m, WHITE, .62, .55)
    m = layer(lambda d: [dashes(d, L(0, 0), L(242, 0), .9, 9, 3)])
    paint(m, WHITE, .62, .75)
    m = layer(lambda d: [line(d, L(0, o), L(242, o), .14) for o in (-.62, .62)])
    paint(m, YELLOW, .62, .9)
    m = layer(lambda d: [dashes(d, L(4, o), L(ends if o > 0 else 225, o), .32, 3, 3) for o in (-12.3, 12.3)])
    paint(m, WHITE, .62, .6)
    m = layer(lambda d: [dashes(d, L(4, o), L(ends if o > 0 else 225, o), .32, 3, 3, start=3.0) for o in (-12.3, 12.3)])
    paint(m, RED, .62, .6)
    m = layer(lambda d: [line(d, L(a, o * 9.3), L(a, o * 11.9), 2.6) for a, o in
                         [(17, -1), (40, -1), (63, -1), (86, -1), (110, -1), (133, -1), (156, -1), (180, -1), (203, -1),
                          (21, 1), (43, 1), (134, 1), (157, 1), (203, 1), (227, 1)]])
    paint(m, WHITE, .62, .8)
    if i == 0:
        m = layer(lambda d: [line(d, L(4.6, -16.5), L(4.6, 15), .9)])
        paint(m, WHITE, .6, .5)
    m = layer(lambda d: [line(d, L(a, -S.WIRE_HALF), L(a, S.WIRE_HALF), .5) for a in S.WIRES.values()])  # greased where the wires lie
    rgb *= (1 - .35 * gaussian_filter(m, .25 * k))[..., None]

    # catapults: slot and covers of steel, a yellow-red border for the steam
    def track(f):
        return layer(lambda d: [f(d, (a[0], a[1]), (b[0], b[1])) for a, b in S.CATAPULTS.values()])
    m = track(lambda d, a, b: line(d, a, b, 1.15))
    paint(m, (78, 76, 73), .50)
    metal += .55 * m
    rgb *= (1 - .25 * m * (noise(n, n, 9, 98, 2)))[..., None]
    m = track(lambda d, a, b: dashes(d, a, b, 1.15, .03, .97))
    rgb *= (1 - .55 * m)[..., None]
    high -= 3 * m
    m = track(lambda d, a, b: line(d, a, b, .09))
    rgb *= (1 - .93 * m)[..., None]
    high -= 9 * m

    def sides(d, a, b):
        t = np.array(b) - np.array(a)
        o = np.array([-t[1], t[0]]) / np.hypot(*t)
        for q in (-.72, .72):
            dashes(d, np.array(a) + o * q, np.array(b) + o * q, .10, 1.2, 1.2)
    paint(track(sides), WHITE, .6, 1.0)
    # the 'ladder' that the nose wheel is steered by behind each catapult
    m = track(lambda d, a, b: line(d, np.array(a) - (np.array(b) - a) / np.hypot(*(np.array(b) - a)) * 22, a, .16))
    paint(m, WHITE, .6, .8)

    # the blast deflectors, the elevators, the weapons elevators
    def frame(pt, half, long, d, w):
        (y, x) = pt
        outline(d, [(y, x - half), (y, x + half), (y - long, x + half), (y - long, x - half)], w)
    m = layer(lambda d: [frame((p[0] + .25, p[1]), h + .25, l + .5, d, .22) for p, h, l in S.DEFLECTORS.values()])
    paint(m, YELLOW, .6, .7)
    for e in S.ELEVATORS.values():
        m = layer(lambda d: outline(d, [(y, x) for y, x in e], .34, 1.1, 1.1))
        paint(m, YELLOW, .6, .6)
        m = layer(lambda d: outline(d, [(y, x) for y, x in e], .07))
        rgb *= (1 - .85 * m)[..., None]
        high -= 6 * m
    lifts = [[(76, 4.7), (76, 8.5), (82.4, 8.5), (82.4, 4.7)], [(-8.5, 14.4), (-8.5, 18.1), (-2.1, 18.1), (-2.1, 14.4)], [(-34.5, 23.4), (-34.5, 26.9), (-38.6, 26.9), (-38.6, 23.4)]]
    m = layer(lambda d: [outline(d, e, .22, .6, .6) for e in lifts])
    paint(m, YELLOW, .6, .5)
    m = layer(lambda d: [outline(d, e, .06) for e in lifts])
    rgb *= (1 - .8 * m)[..., None]
    # the foul line round the island and along the starboard side, and the edge of the deck in white
    m = layer(lambda d: [dashes(d, (-32, 20.6), (-84, 22.2), .22, 1.5, 1.5), dashes(d, (52, 24.0), (-5, 20.3), .18, 1, 1)])
    paint(m, YELLOW, .6, .7)
    edge = []
    for side in (S.PORT, S.STARBOARD):
        edge += [(a, b) for a, b in zip(side, side[1:])]
    m = layer(lambda d: [line(d, a, b, .8) for a, b in edge])
    paint(m, (172, 172, 166), .62, .9)
    if i == 3:  # the number at the bow, read from astern: outlined as on the ship
        im = Image.new('L', (n, n))
        d = ImageDraw.Draw(im)
        for digit, x in (('6', -6.4), ('8', -.2)):
            a, b = at(161.5, x)
            block(d, digit, a, b, 5.0 * k, 9.5 * k, 1.5 * k, 255)
        for digit, x in (('6', -6.4), ('8', -.2)):
            a, b = at(161.5, x)
            o = .36 * k
            inner = Image.new('L', (n, n))
            block(ImageDraw.Draw(inner), digit, a + o, b + o, 5.0 * k - 2 * o, 9.5 * k - 2 * o, 1.5 * k - 2 * o, 255)
            im.paste(0, mask=inner)
        m = np.asarray(im, np.float32) / 255
        paint(m, WHITE, .6, .7)
    # tie-down cups: a cross in a small bowl, every 2.3 m
    ys, xs = np.meshgrid(np.arange(np.floor(y0 / 2.3) * 2.3, y0 + TILE, 2.3), np.arange(-39.1, 40, 2.3), indexing='ij')
    r = .125 * k
    cups, cross = Image.new('L', (n, n)), Image.new('L', (n, n))
    dc, dx = ImageDraw.Draw(cups), ImageDraw.Draw(cross)
    for y, x in zip(ys.ravel(), xs.ravel()):
        a, b = at(y, x)
        dc.ellipse((a - r, b - r, a + r, b + r), fill=255)
        dx.line((a - r, b, a + r, b), fill=255, width=max(1, int(.05 * k)))
        dx.line((a, b - r, a, b + r), fill=255, width=max(1, int(.05 * k)))
    cups, cross = np.asarray(cups, np.float32) / 255, np.asarray(cross, np.float32) / 255
    rgb *= (1 - .62 * cups)[..., None]
    rgb += (cross * 26)[..., None]
    high += -5 * cups + 4 * cross
    # rust that runs out of seams, and chalky salt
    m = np.clip(noise(n, n, 1.4 * k, 120 + i) * 2.6 - 1.85, 0, 1)
    paint(m * .16, (88, 72, 58))
    half = n // 2
    return (Image.fromarray(np.clip(rgb, 0, 255).astype(np.uint8)), normal(np.asarray(Image.fromarray(gaussian_filter(high, .6)).resize((half, half), Image.BOX)), .3),
            orm(np.asarray(Image.fromarray(np.clip(rough, .3, 1)).resize((half, half), Image.BOX)), np.asarray(Image.fromarray(metal).resize((half, half), Image.BOX))))


# ---------------------------------------------------------------------------------------------------- hull
HULL_LONG, HULL_TOP, HULL_HIGH = 336.0, 19.5, 42.0   # m that the hull's picture covers; the upper half is starboard, the lower port


def hull_uv(y, z, side):
    """side: +1 starboard (bow to the right), -1 port"""
    u = (np.asarray(y) + 168.0) / HULL_LONG
    v = np.clip((HULL_TOP - np.asarray(z)) / HULL_HIGH, 0, 1) * .5
    return np.stack([u, v + (0 if side > 0 else .5)], -1)


def hull_picture(w):
    h = w // 4
    k = w / HULL_LONG
    half = h // 2
    kv = half / HULL_HIGH
    out_rgb, out_rough, out_high = [], [], []
    for side, seed in ((1, 200), (-1, 300)):
        z = HULL_TOP - (np.arange(half) + .5)[:, None] / kv
        y = -168 + (np.arange(w) + .5)[None, :] / k
        base = np.array([133, 139, 143], np.float32)
        rgb = np.ones((half, w, 3), np.float32) * base
        shade = 1 + .10 * (noise(half, w, 26 * k, seed) - .5) + .07 * (noise(half, w, 5 * k, seed + 1) - .5)
        r = np.random.default_rng(seed)
        high = np.zeros((half, w), np.float32)
        for _ in range(70):  # touched up with paint of another day
            a, b, c, d = r.uniform(-165, 165), r.uniform(0, 17), r.uniform(1.5, 12), r.uniform(.8, 3.2)
            shade = shade + ((np.abs(y - a) < c) & (np.abs(z - b) < d)) * r.uniform(-.05, .045)
        im = Image.new('L', (w, half))
        d = ImageDraw.Draw(im)
        strakes = np.arange(-10, 18, 2.45)
        for q in strakes:
            d.line((0, (HULL_TOP - q) * kv, w, (HULL_TOP - q) * kv), fill=255)
        for j, q in enumerate(strakes):
            for p in np.arange(-166 + (j % 2) * 4.5, 168, 9.0):
                d.line(((p + 168) * k, (HULL_TOP - q) * kv, (p + 168) * k, (HULL_TOP - q - 2.45) * kv), fill=255)
        seams = np.asarray(im, np.float32) / 255
        high += 1.5 * seams
        # plates dished between the frames
        high += .35 * np.sin(y * 2 * np.pi / 2.4) ** 2 * (.5 + noise(half, w, 9 * k, seed + 2))
        rgb *= shade[..., None]
        rgb *= (1 - .10 * seams)[..., None]
        # dark streaks and rust that run down
        runs = zoom(r.random((1, w // 3)).astype(np.float32), (half, 3), order=1)[:half, :w]
        runs = np.pad(runs, ((0, 0), (0, w - runs.shape[1])), mode='edge')
        fall = zoom(r.random((8, w // 24)).astype(np.float32), (half / 8, 24), order=1)[:half, :w]
        fall = np.pad(fall, ((0, half - fall.shape[0]), (0, w - fall.shape[1])), mode='edge')
        m = np.clip(runs * 2.2 - 1.45, 0, 1) * fall * (z > 0)
        rgb *= (1 - .20 * m)[..., None]
        rust = Image.new('L', (w, half))
        d = ImageDraw.Draw(rust)
        for _ in range(210):
            a, b, c = r.uniform(-163, 158), r.uniform(1.5, 16), r.uniform(.8, 6.5)
            q, t = (a + 168) * k, (HULL_TOP - b) * kv
            e = r.uniform(.03, .10) * k
            d.polygon([(q - e, t), (q + e, t), (q + e * .3, t + c * kv), (q - e * .3, t + c * kv)], fill=int(255 * r.uniform(.15, 1) ** 2))
        rust = gaussian_filter(np.asarray(rust, np.float32) / 255, (.08 * k, .035 * k))
        rgb += (rust * .8)[..., None] * (np.array([112, 74, 48]) - rgb)
        # scuppers, discharges: dark holes with their stain
        im = Image.new('L', (w, half))
        d = ImageDraw.Draw(im)
        for _ in range(70):
            a, b = r.uniform(-158, 135), r.choice([1.6, 2.4, 4.0, 5.4, 6.9])
            q, t, o = (a + 168) * k, (HULL_TOP - b) * kv, r.uniform(.06, .17) * k
            d.ellipse((q - o, t - o, q + o, t + o), fill=255)
        holes = np.asarray(im, np.float32) / 255
        rgb *= (1 - .8 * holes)[..., None]
        # the waterline: black boot topping, red below, weed and salt above
        wave = .25 * (noise(half, w, 14 * k, seed + 5)[:1] - .5)
        rgb = np.where((z < .9)[..., None], np.array([30, 31, 33]) * (.8 + .5 * noise(half, w, 3 * k, seed + 6)[..., None]), rgb)
        rgb = np.where((z < -1.2)[..., None], np.array([104, 40, 34]) * (.8 + .4 * noise(half, w, 4 * k, seed + 7)[..., None]), rgb)
        salt = np.exp(-((z - 1.4 - wave * 4) / .7) ** 2) * (z > .9)
        rgb += (salt * .30 * noise(half, w, 2 * k, seed + 8))[..., None] * (np.array([176, 176, 170]) - rgb)
        rough = np.where(z < .9, .55, .58) + .12 * (noise(half, w, 4 * k, seed + 9) - .5) + .2 * rust
        # draft marks at bow and stern
        im = Image.fromarray(np.clip(rgb, 0, 255).astype(np.uint8))
        d = ImageDraw.Draw(im)
        f = ImageFont.truetype(FONT, max(6, int(.55 * kv)))
        for a in (146.0, -152.0):
            for m_ in range(34, 52, 2):
                d.text(((a + 168) * k, (HULL_TOP - (m_ * .3048 - 11.3)) * kv), str(m_), font=f, fill=(215, 215, 210), anchor='lb')
        out_rgb.append(np.asarray(im))
        out_rough.append(rough.astype(np.float32))
        out_high.append(high)
    hi = np.concatenate(out_high)
    small = (w // 2, h // 2)
    return (Image.fromarray(np.concatenate(out_rgb)), normal(np.asarray(Image.fromarray(hi).resize(small, Image.BOX)), .35),
            orm(np.asarray(Image.fromarray(np.concatenate(out_rough)).resize(small, Image.BOX))))


# ---------------------------------------------------------------------------------------------------- painted steel that repeats, 8 m wide
def steel(n):
    """a tint to multiply a colour with: plates, runs of dirt and rust; repeats"""
    def wrap(f):  # blend the edges so that it repeats
        g = f(n * 2, n * 2)[:n + n // 4, :n + n // 4]
        b = n // 4
        t = np.linspace(0, 1, b, dtype=np.float32)
        g[:, :b] = g[:, :b] * t + g[:, n:n + b] * (1 - t)
        g[:b] = g[:b] * t[:, None] + g[n:n + b] * (1 - t[:, None])
        return g[:n, :n]
    k = n / 8
    tone = .93 + .09 * (wrap(lambda a, b: noise(a, b, 3 * k, 400)) - .5) + .06 * (wrap(lambda a, b: noise(a, b, .5 * k, 401)) - .5)
    rgb = np.repeat(tone[..., None], 3, 2)
    im = Image.new('L', (n, n))
    d = ImageDraw.Draw(im)
    for q in (0, 2, 4, 6):
        d.line((0, q * k, n, q * k), fill=255, width=max(1, n // 700))
    for q in (1, 5):
        d.line((q * k, 0, q * k, n), fill=255, width=max(1, n // 700))
    seams = np.asarray(im, np.float32) / 255
    r = np.random.default_rng(402)
    runs = np.zeros((n, n), np.float32)
    rust = np.zeros((n, n), np.float32)
    for _ in range(70):
        a, b, c, w = int(r.uniform(0, n)), int(r.uniform(0, n)), int(r.uniform(.15, 1.6) * k), max(1, int(r.uniform(.006, .03) * k))
        ramp = np.linspace(1, 0, c)[:, None]
        rows, cols = (b + np.arange(c)) % n, (a + np.arange(w)) % n
        (rust if r.random() < .28 else runs)[np.ix_(rows, cols)] += ramp * r.uniform(.3, 1)
    runs, rust = gaussian_filter(runs, 1.2, mode='wrap'), gaussian_filter(rust, 1.4, mode='wrap')
    rgb *= (1 - .12 * seams - .16 * np.clip(runs, 0, 1))[..., None]
    rgb += (np.clip(rust, 0, 1) * .6)[..., None] * (np.array([.62, .40, .26]) - rgb)
    high = 1.5 * seams + .5 * wrap(lambda a, b: noise(a, b, 1.2 * k, 404))
    rough = .82 + .12 * (wrap(lambda a, b: noise(a, b, 1.0 * k, 403)) - .5)
    return Image.fromarray((np.clip(rgb, 0, 1) * 255).astype(np.uint8)), normal(high, .8), orm(rough)


def number(side):
    """68 in white with a dark edge, on clear ground"""
    im = Image.new('RGBA', (1024, 1024), (200, 200, 200, 0))
    d = ImageDraw.Draw(im)
    for o, c in ((-16, (28, 30, 32, 255)), (10, (232, 232, 228, 255))):
        for digit, x in (('6', 30), ('8', 540)):
            block(d, digit, x + o, 30 + o, 455 - 2 * o, 964 - 2 * o, 150 - 2 * o, c)
    return im


def net(n=256):
    im = Image.new('RGBA', (n, n), (52, 52, 50, 0))
    d = ImageDraw.Draw(im)
    for q in range(0, n, 32):
        d.line((q, 0, q, n), fill=(60, 60, 57, 255), width=5)
        d.line((0, q, n, q), fill=(60, 60, 57, 255), width=5)
    return im


def lattice(n=512):
    """the face of a radar: slats across, struts up"""
    im = Image.new('RGBA', (n, n), (120, 124, 126, 0))
    d = ImageDraw.Draw(im)
    for q in range(8, n, 32):
        d.line((0, q, n, q), fill=(168, 170, 170, 255), width=10)
    for q in range(16, n, 64):
        d.line((q, 0, q, n), fill=(140, 143, 144, 255), width=9)
    return im


def flag(n=512):
    w, h = n, int(n / 1.9)
    im = Image.new('RGB', (w, h), (235, 235, 232))
    d = ImageDraw.Draw(im)
    for i in range(0, 13, 2):
        d.rectangle((0, i * h / 13, w, (i + 1) * h / 13), fill=(158, 32, 44))
    d.rectangle((0, 0, w * .4, h * 7 / 13), fill=(34, 42, 84))
    for r in range(9):
        for c in range(6 - r % 2):
            x, y = w * .4 * (1 + 2 * c + r % 2) / 12, h * 7 / 13 * (r + 1) / 10
            d.ellipse((x - n * .006, y - n * .006, x + n * .006, y + n * .006), fill=(240, 240, 240))
    return im


if __name__ == "__main__":
    from multiprocessing import Pool
    with Pool(4) as p:
        jobs = [p.apply_async(deck_tile, (q, 2048)) for q in range(4)] + [p.apply_async(hull_picture, (4096,))]
        done = [j.get()[0] for j in jobs]
    a = Image.new('RGB', (8192, 2048))
    for q in range(4):
        a.paste(done[q].rotate(-90, expand=True), (q * 2048, 0))
    a.resize((2000, 500)).save("/tmp/deck.png")
    a.crop((4200, 0, 5600, 1300)).save("/tmp/deckz.png")
    done[4].save("/tmp/hull.png")
    number(1).save("/tmp/68.png")
