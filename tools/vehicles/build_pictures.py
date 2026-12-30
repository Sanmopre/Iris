#!/usr/bin/env python3
"""Draws the pictures the vehicles of project/models share: the letters of number plates and displays, and the liveries.

    python tools/vehicles/build_pictures.py        (needs Pillow and the DejaVu fonts)

A livery is the left side of the body as seen from the left (upper half) and the right side as seen from the right (lower half),
from the ground to the roof and over the whole length; where it is transparent, the paint shows.
"""
import os

from PIL import Image, ImageDraw, ImageFont

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "project", "models", "shared")
FONTS = "/usr/share/fonts/truetype/dejavu/"
PX = 440  # pixels per metre while drawing


def glyphs():
    chars = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ"
    w, h = 48, 96
    out = Image.new("L", (w * len(chars), h), 0)
    font = ImageFont.truetype(FONTS + "DejaVuSans-Bold.ttf", 400)
    for i, c in enumerate(chars):
        x0, y0, x1, y1 = font.getbbox(c)
        g = Image.new("L", (x1 - x0, y1 - y0), 0)
        ImageDraw.Draw(g).text((-x0, -y0), c, 255, font=font)
        wide = {"I": 12, "1": 26}.get(c, 38)
        out.paste(g.resize((wide, h - 8), Image.LANCZOS), (i * w + (w - wide) // 2, 4))
    out.save(os.path.join(OUT, "glyphs.png"))


class Side:
    def __init__(self, length, height, mirrored):
        self.l, self.h, self.mirrored = length, height, mirrored
        self.image = Image.new("RGBA", (int(length * PX), int(height * PX)), (0, 0, 0, 0))
        self.draw = ImageDraw.Draw(self.image)

    def at(self, forward, up):
        """Pixel of a point: metres from the front, metres above the ground."""
        x = self.l - forward if self.mirrored else forward
        return (x * PX, (self.h - up) * PX)

    def area(self, points, colour):
        self.draw.polygon([self.at(*p) for p in points], fill=colour)

    def band(self, f0, f1, y0, y1, colour):
        self.area([(f0, y0), (f1, y0), (f1, y1), (f0, y1)], colour)

    def checks(self, f0, f1, y0, y1, rows, a, b):
        s = (y1 - y0) / rows
        for i in range(int((f1 - f0) / s) + 1):
            for r in range(rows):
                self.band(f0 + i * s, min(f0 + (i + 1) * s, f1), y0 + r * s, y0 + (r + 1) * s, a if (i + r) % 2 else b)

    def text(self, forward, up, height, text, colour, font="DejaVuSans-Bold.ttf"):
        f = ImageFont.truetype(FONTS + font, int(height * PX * 1.35))
        x0, y0, x1, y1 = f.getbbox(text)
        line = Image.new("RGBA", (x1 - x0, y1 - y0), colour[:3] + (0,))
        ImageDraw.Draw(line).text((-x0, -y0), text, colour, font=f)
        line = line.resize((int(line.width * 0.8), line.height), Image.LANCZOS)  # a narrower letter
        x, y = self.at(forward, up)
        self.image.alpha_composite(line, (int(x - line.width / 2), int(y - line.height / 2)))


def livery(name, length, height, paint):
    out = Image.new("RGBA", (2048, 1024), (0, 0, 0, 0))
    for i in range(2):
        s = Side(length, height, i == 1)
        paint(s)
        # Transparent pixels keep a colour near their neighbours', or the edges get dark lines
        out.paste(s.image.resize((2048, 512), Image.LANCZOS), (0, 512 * i))
    out.save(os.path.join(OUT, name + ".png"), optimize=True)


WHITE, NAVY, RED = (232, 233, 232, 255), (14, 30, 84, 255), (190, 16, 26, 255)
BLUE, LIGHT = (18, 62, 150, 255), (120, 176, 224, 255)


def taxi(s):
    s.area([(1.55, 0.25), (1.95, 0.25), (2.5, 1.0), (2.1, 1.0)], RED)
    s.text(2.75, 0.72, 0.13, "TAXI", (30, 30, 30, 255))
    s.text(3.05, 0.55, 0.07, "08431", (30, 30, 30, 255))


def national(s):
    s.area([(1.35, 0.42), (3.35, 0.42), (3.6, 0.98), (1.6, 0.98)], WHITE)
    s.area([(3.45, 0.42), (3.55, 0.42), (3.8, 0.98), (3.7, 0.98)], RED)
    s.area([(3.55, 0.42), (3.68, 0.42), (3.93, 0.98), (3.8, 0.98)], (240, 190, 20, 255))
    s.area([(3.68, 0.42), (3.78, 0.42), (4.03, 0.98), (3.93, 0.98)], RED)
    s.text(2.47, 0.72, 0.24, "POLICÍA", NAVY)


def local(s):
    s.band(0.0, 5.0, 0.52, 0.86, BLUE)
    s.checks(0.0, 5.0, 0.42, 0.52, 1, BLUE, WHITE)
    s.checks(0.0, 5.0, 0.86, 0.96, 1, LIGHT, WHITE)
    s.text(2.4, 0.69, 0.2, "POLICÍA LOCAL", WHITE)


def ambulance(s):
    s.checks(0.3, 6.6, 0.72, 1.2, 2, (206, 24, 30, 255), WHITE)
    s.text(4.1, 1.85, 0.36, "AMBULANCIA", (200, 20, 28, 255))
    s.text(1.65, 1.0, 0.24, "112", (20, 20, 24, 255))
    s.band(2.75, 6.6, 2.35, 2.42, (206, 24, 30, 255))


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    glyphs()
    livery("taxi_madrid", 4.61, 1.45, taxi)
    livery("police_national", 4.48, 1.66, national)
    livery("police_local", 4.64, 1.5, local)
    livery("ambulance", 6.08, 2.55, ambulance)
