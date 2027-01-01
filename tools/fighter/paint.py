"""Pictures of the F/A-18E: two greys, panel joints, fasteners, walkways, letters, oil and soot. Nothing is taken from elsewhere."""
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont
from scipy.ndimage import gaussian_filter

sys.path[:0] = [str(Path(__file__).resolve().parents[1] / d) for d in ("aircraft", "carrier")]
import form as F  # noqa: E402

from importlib.util import module_from_spec, spec_from_file_location  # noqa: E402

_s = spec_from_file_location("carrier_paint", Path(__file__).resolve().parents[1] / "carrier" / "paint.py")
_c = module_from_spec(_s)
_s.loader.exec_module(_c)
noise, normal, orm = _c.noise, _c.normal, _c.orm

FONT = "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"
DARK, LIGHT = np.array([118, 128, 136.]), np.array([152, 160, 166.])   # the two ghost greys
S0, S1 = -.15, 18.55        # length that the pictures cover
WIDE = 7.1                  # half the width of the views from above and below
Z0, Z1 = -2.1, 3.1          # height of the views from the side


class View:
    def __init__(self, n, kind):
        self.kind = kind
        self.k = n / (S1 - S0)
        self.w = n
        self.h = int((2 * WIDE if kind in ("top", "bottom") else Z1 - Z0) * self.k)
        self.lines, self.rivets = Image.new('L', (self.w, self.h)), Image.new('L', (self.w, self.h))
        self.dl, self.dr = ImageDraw.Draw(self.lines), ImageDraw.Draw(self.rivets)
        self.doors = []
        self.r = np.random.default_rng({"top": 1, "bottom": 2, "left": 3, "right": 4}[kind])

    def p(self, s, v):
        """v: x to starboard in the views from above and below, z from the side"""
        if self.kind in ("top", "bottom"):
            return (s - S0) * self.k, (v + WIDE) * self.k
        return (s - S0) * self.k, (Z1 - v) * self.k

    def joint(self, pts, rivets=True, w=.012):
        q = [self.p(*p) for p in pts]
        self.dl.line(q, fill=255, width=max(1, round(w * self.k)))
        if rivets:
            for (a, b), (c, d) in zip(pts, pts[1:]):
                long = np.hypot(c - a, d - b)
                if long < .05:
                    continue
                n = np.array([-(d - b), c - a]) / long * .028
                for t in np.arange(.02, long, .042):
                    x, y = self.p(a + (c - a) * t / long + n[0], b + (d - b) * t / long + n[1])
                    e = .0055 * self.k
                    self.dr.ellipse((x - e, y - e, x + e, y + e), fill=255)

    def door(self, s, v, a, b, r=.03):
        if any(abs(s - c) < (a + e) / 2 + .05 and abs(v - d) < (b + f) / 2 + .03 for c, d, e, f in self.doors):
            return
        self.doors.append((s, v, a, b))
        x0, y0 = self.p(s - a / 2, v - b / 2)
        x1, y1 = self.p(s + a / 2, v + b / 2)
        self.dl.rounded_rectangle((min(x0, x1), min(y0, y1), max(x0, x1), max(y0, y1)), r * self.k, outline=255, width=max(1, round(.010 * self.k)))
        for u in np.arange(-a / 2 + .03, a / 2, .05):
            for q in (-1, 1):
                x, y = self.p(s + u, v + q * (b / 2 - .018))
                e = .0055 * self.k
                self.dr.ellipse((x - e, y - e, x + e, y + e), fill=255)


def _surface_joints(v, f, where, ribs, spars):
    """joints over a lifting surface; where: a point to the picture's (s, v)"""
    for t in ribs:
        v.joint([where(f.at(t, c, 0)) for c in np.linspace(.02, .98, 12)])
    for c in spars:
        v.joint([where(f.at(t, c, 0)) for t in np.linspace(0, 1, 10)])


def view(n, kind):
    """albedo, normal, roughness"""
    v = View(n, kind)
    flat = kind in ("top", "bottom")
    ss = S0 + (np.arange(v.w, dtype=np.float32) + .5)[None, :] / v.k
    if flat:
        vv = -WIDE + (np.arange(v.h, dtype=np.float32) + .5)[:, None] / v.k
    else:
        vv = Z1 - (np.arange(v.h, dtype=np.float32) + .5)[:, None] / v.k
    side = {"left": -1, "right": 1}.get(kind, 0)
    n1, n2, n3 = (noise(v.h, v.w, q * v.k, 50 + i + len(kind)) for i, q in enumerate((1.6, .35, .06)))
    if kind == "top":
        rgb = np.broadcast_to(DARK, (v.h, v.w, 3)).copy()
    elif kind == "bottom":
        rgb = np.broadcast_to(LIGHT, (v.h, v.w, 3)).copy()
    else:
        edge = .10 + .22 * np.clip((ss - 4) / 5, 0, 1) - .2 * np.clip((ss - 12.5) / 3, 0, 1)
        m = np.clip((vv - edge) / .16 + .5 + .5 * (n2 - .5), 0, 1)
        up = np.clip((vv - 1.05) / .08, 0, 1)    # the fins are of the lighter grey
        m = m * (1 - up)
        rgb = LIGHT + (DARK - LIGHT) * m[..., None]
    rgb = rgb.astype(np.float32)
    # --- joints
    for s in (1.95, 3.35, 6.95, 8.35, 9.9, 11.3, 12.75, 14.1, 15.3, 16.2):
        lim = 1.9 if s > 8 else 1.0
        v.joint([(s, -lim if flat else -1.1), (s, lim if flat else .95)])
    if flat:
        for x in (.28, .62, 1.05, 1.42):
            for q in (-x, x):
                v.joint([(7.0 if x < .9 else 9.0, q), (16.0, q)])
        for q in (-1, 1):
            W, T = F.wing(q), F.stabilator(q)
            at = lambda p: (-p[1], p[0])  # noqa: E731
            _surface_joints(v, W, at, (.0, .16, .33, .48, W.span(F.FOLD), .78, .92), (F.LEF - .012, .30, .44, .58, F.TEF + .012))
            _surface_joints(v, T, at, (.22, .55), (.16, .8))
            v.joint([(s, q * (float(F.lex(s)) - .07)) for s in np.linspace(4.1, 8.8, 20)])
        for _ in range(70):
            s, x = v.r.uniform(7.3, 15.5), v.r.choice([.15, .45, .83, 1.22]) * v.r.choice([-1, 1])
            v.door(s, x, v.r.uniform(.15, .55), v.r.uniform(.12, .24))
        for _ in range(26):
            t, c, q = v.r.uniform(.05, .95), v.r.uniform(.24, .66), v.r.choice([-1, 1])
            p = F.wing(q).at(t, c, 0)
            v.door(-p[1], p[0], v.r.uniform(.1, .3), v.r.uniform(.1, .22))
        for _ in range(12):
            v.door(v.r.uniform(2.1, 6.5), v.r.uniform(-.3, .3), v.r.uniform(.2, .5), v.r.uniform(.1, .25))
    else:
        for z in (-.62, -.3, .02, .36, .62):
            v.joint([(2.0 if abs(z) < .4 else 4.5, z), (16.1, z)])
        for _ in range(60):
            v.door(v.r.uniform(2.1, 15.8), v.r.choice([-.46, -.14, .18, .48]), v.r.uniform(.15, .55), v.r.uniform(.12, .24))
        f = F.fin(1)
        at = lambda p: (-p[1], p[2])  # noqa: E731
        _surface_joints(v, f, at, (.12, .32, .55, .78, .93), (.14, .32, .52, .70))
        for _ in range(8):
            p = f.at(v.r.uniform(.1, .8), v.r.uniform(.2, .6), 0)
            v.door(-p[1], p[2], v.r.uniform(.15, .3), v.r.uniform(.12, .25))
    lines, rivets = (np.asarray(i, np.float32) / 255 for i in (v.lines, v.rivets))
    # --- wear: fields of touched-up paint, grime along the joints, streaks with the wind
    patch = np.zeros((v.h, v.w), np.float32)
    for _ in range(150):
        a, b = int(v.r.uniform(0, v.w)), int(v.r.uniform(0, v.h))
        c, d = int(v.r.uniform(.1, .7) * v.k), int(v.r.uniform(.06, .4) * v.k)
        patch[b:b + d, a:a + c] += v.r.uniform(-1, 1) * .5
    patch = gaussian_filter(patch, .012 * v.k)
    shade = 1 + .075 * (n1 - .5) + .055 * (n2 - .5) + .03 * (n3 - .5) + .05 * patch
    grime = np.clip(gaussian_filter(lines, .022 * v.k) * 1.5, 0, 1) * (.25 + .9 * n2)
    smear = gaussian_filter(lines * (n3 > .55), (.006 * v.k, .22 * v.k)) * 2.2
    rgb *= (shade * (1 - .30 * grime) * (1 - .24 * np.clip(smear, 0, 1)))[..., None]
    rgb *= (1 - .30 * lines - .10 * rivets)[..., None]
    rough = .50 + .12 * (n2 - .5) + .10 * grime
    high = -2.2 * lines - .5 * rivets + .25 * n3
    # soot round the engines, oil under them
    hot = np.clip((ss - 15.2) / 1.4, 0, 1) * (np.exp(-(vv / 1.25) ** 4) if flat else np.exp(-((vv + .03) / .7) ** 4))
    rgb *= (1 - .40 * hot * (.5 + .7 * n2))[..., None]
    if kind == "bottom":
        oil = np.clip(noise(v.h, v.w, .9 * v.k, 91) * 2.2 - 1.25, 0, 1) * np.exp(-(vv / 1.3) ** 4) * np.clip((ss - 8) / 2, 0, 1)
        rgb *= (1 - .30 * gaussian_filter(oil, (.01 * v.k, .3 * v.k)))[..., None]
    im = Image.fromarray(np.clip(rgb, 0, 255).astype(np.uint8))
    _markings(v, im, kind, side)
    a = np.asarray(im, np.float32)
    small = (v.w // 2, v.h // 2)
    return (Image.fromarray(a.astype(np.uint8)), normal(np.asarray(Image.fromarray(high).resize(small, Image.BOX)), .4),
            orm(np.asarray(Image.fromarray(rough.astype(np.float32)).resize(small, Image.BOX))))


def _star(d, c, r, col):
    """the national insignia in one grey"""
    x, y = c
    d.rectangle((x - r * 2, y - r * .38, x + r * 2, y + r * .38), outline=col, width=max(2, int(r * .09)))
    d.line((x - r * 2, y, x + r * 2, y), fill=col, width=max(2, int(r * .18)))
    d.ellipse((x - r, y - r, x + r, y + r), fill=col)
    pts = []
    for i in range(10):
        a, q = -np.pi / 2 + i * np.pi / 5, r * (.96 if i % 2 == 0 else .37)
        pts.append((x + q * np.cos(a), y + q * np.sin(a)))
    d.polygon(pts, fill=tuple(int(t * 1.38) for t in col))


def _text(im, v, text, s, at, high, col, turn=0):
    f = ImageFont.truetype(FONT, max(6, int(high * v.k * 1.35)))
    box = f.getbbox(text)
    t = Image.new('L', (box[2] + 8, box[3] + 8))
    ImageDraw.Draw(t).text((4, 4), text, font=f, fill=235)
    if turn:
        t = t.rotate(turn, expand=True)
    if v.kind == "top":   # seen from above with the nose to the left, starboard is up: the picture has it down
        t = t.transpose(Image.FLIP_TOP_BOTTOM)
    x, y = v.p(s, at)
    im.paste(Image.new('RGB', t.size, col), (int(x - t.width / 2), int(y - t.height / 2)), t)


def _markings(v, im, kind, side):
    d = ImageDraw.Draw(im)
    low, mark = (92, 100, 107), (78, 86, 93)
    if kind == "top":
        _star(d, v.p(11.0, -4.0), .36 * v.k, low)
        _text(im, v, "NAVY", 11.0, 3.7, .42, low, turn=90)
        for q in (-1, 1):  # walkways of rough paint on the strakes
            pts = [(s, q * (float(F.lex(s)) - .12)) for s in np.linspace(5.2, 8.6, 12)] + [(8.6, q * .85), (5.2, q * .72)]
            m = Image.new('L', im.size)
            ImageDraw.Draw(m).polygon([v.p(*p) for p in pts], fill=70)
            im.paste(Image.new('RGB', im.size, (74, 79, 84)), (0, 0), m)
    elif kind == "bottom":
        _star(d, v.p(11.0, 4.0), .36 * v.k, (122, 130, 137))
        _text(im, v, "NAVY", 11.0, -3.7, .42, (122, 130, 137), turn=90)
    else:
        # in the picture the nose lies to the left. The starboard side is laid on mirrored, so its letters are drawn mirrored
        def put(text, s, z, h, col):
            if side < 0:
                _text(im, v, text, s, z, h, col)
            else:
                f = ImageFont.truetype(FONT, max(6, int(h * v.k * 1.35)))
                b = f.getbbox(text)
                t = Image.new('L', (b[2] + 8, b[3] + 8))
                ImageDraw.Draw(t).text((4, 4), text, font=f, fill=235)
                t = t.transpose(Image.FLIP_LEFT_RIGHT)
                x, y = v.p(s, z)
                im.paste(Image.new('RGB', t.size, col), (int(x - t.width / 2), int(y - t.height / 2)), t)
        put("201", 2.62, .06, .30, mark)
        put("NAVY", 12.9, -.02, .26, mark)
        put("F/A-18E", 14.25, .23, .07, mark)
        put("68", 13.35, 1.72, .46, mark)
        put("201", 14.35, 2.62, .13, mark)
        _star(d, v.p(9.2, -.05), .24 * v.k, low)
        x, y = v.p(4.9, -.02)  # rescue arrow
        e = .07 * v.k
        d.polygon([(x - 2 * e, y - e), (x + e, y - e), (x + 2 * e, y), (x + e, y + e), (x - 2 * e, y + e)], outline=mark)
        put("RESCUE", 4.88, -.02, .05, mark)
        x0, y0 = v.p(7.55, -.5)  # danger band of the intake
        d.line([v.p(8.02, -.95), v.p(8.02, .30)], fill=(120, 62, 56), width=max(1, int(.03 * v.k)))


def uv(P, kind):
    """places in the picture for points (n x 3) of the aircraft"""
    s = -P[..., 1]
    u = (s - S0) / (S1 - S0)
    if kind in ("top", "bottom"):
        return np.stack([u, (P[..., 0] + WIDE) / (2 * WIDE)], -1)
    return np.stack([u, (Z1 - P[..., 2]) / (Z1 - Z0)], -1)


if __name__ == "__main__":
    for q in ("top", "left"):
        view(2048, q)[0].save(f"/tmp/fa18_{q}.png")
