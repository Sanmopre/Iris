"""Makes the ground surfaces of project/addons/iris_world/ground/textures from the scans of Poly Haven (CC0):

    python tools/ground/make_ground_textures.py [cache folder]        (needs numpy and pillow, and the network once)

Two pictures of 4 x 3 tiles of 1024 pixels, which Godot imports as texture arrays:
  ground_colour.webp   rgb: the colour divided by its own mean (0.5 = the mean; sRGB), a: height (0..1 over the scan's range)
  ground_shape.webp    rg: the normal (OpenGL), b: roughness, a: ambient occlusion
The colour has no tint and no mean of its own: the ground keeps the colour of the aerial photo, the scan gives it its detail.
The order of the tiles is the order of LAYERS in ground_detail_shaders.gd.
"""
import json
import sys
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import numpy as np
from PIL import Image, ImageFilter

SIZE, COLUMNS, ROWS = 1024, 4, 3
# scan, how much of its own hue it keeps (the rest is only light and dark)
LAYERS = [
    ("grass_ground", 0.7),          # lawn
    ("forrest_ground_03", 0.6),     # dry grass, thatch
    ("brown_mud_dry", 0.7),         # soil with clods
    ("grass_path_2", 0.8),          # bare ground with weeds
    ("rocky_trail", 0.7),           # grit
    ("rocks_ground_02", 0.6),       # stones in soil
    ("forrest_ground_01", 0.6),     # needles and twigs
    ("leaves_forest_ground", 0.9),  # fallen leaves
    ("gravelly_sand", 0.7),         # sand
    ("rock_boulder_dry", 0.7),      # rock, lying
    ("rock_face_03", 0.7),          # rock, standing
    ("ganges_river_pebbles", 0.9),  # pebbles
]
MAPS = {"Diffuse": "jpg", "nor_gl": "jpg", "Rough": "jpg", "AO": "jpg", "Displacement": "jpg"}
OUT = Path(__file__).resolve().parents[2] / "project/addons/iris_world/ground/textures"


def get(url: str) -> bytes:
    with urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": "texture-fetch/1.0"}), timeout=120) as r:
        return r.read()


def load(cache: Path, name: str, kind: str) -> np.ndarray:
    path = cache / f"{name}_{kind.lower()}_1k.jpg"
    if not path.exists():
        files = json.loads(get(f"https://api.polyhaven.com/files/{name}"))
        path.write_bytes(get(files[kind]["1k"]["jpg"]["url"]))
    picture = Image.open(path)
    return np.asarray(picture.convert("RGB" if kind in ("Diffuse", "nor_gl") else "L"), dtype=np.float32) / 255


def to_linear(c):
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)


def to_srgb(c):
    return np.where(c <= 0.0031308, c * 12.92, 1.055 * np.maximum(c, 1e-6) ** (1 / 2.4) - 0.055)


def without_patches(c: np.ndarray) -> np.ndarray:
    """Large light and dark patches show how often a picture repeats: they go, the photo has patches of its own."""
    n = c.shape[0]
    out = np.empty_like(c)
    f = np.fft.fftfreq(n) * n
    keep = 1 - np.exp(-(f[:, None] ** 2 + f[None, :] ** 2) / (2 * 2.5 ** 2)) * 0.85
    keep[0, 0] = 1
    for i in range(c.shape[2]):
        mean = c[..., i].mean()
        out[..., i] = np.fft.ifft2(np.fft.fft2(c[..., i] / mean) * keep).real
    return np.maximum(out, 0.02)


def tile(cache: Path, name: str, hue: float):
    colour = without_patches(to_linear(load(cache, name, "Diffuse")))       # mean 1 in each channel
    light = colour @ np.array([0.2126, 0.7152, 0.0722], dtype=np.float32)
    colour = light[..., None] * (1 - hue) + colour * hue
    colour /= colour.mean(axis=(0, 1))
    height = load(cache, name, "Displacement")
    low, high = np.percentile(height, [0.5, 99.5])
    height = np.clip((height - low) / (high - low), 0, 1)
    normal = load(cache, name, "nor_gl")
    a = np.dstack([np.clip(to_srgb(np.clip(colour * 0.2140, 0, 1)), 0, 1), height])   # 0.2140: linear value of sRGB 0.5
    b = np.dstack([normal[..., 0], normal[..., 1], load(cache, name, "Rough"), load(cache, name, "AO")])
    return a, b


def main():
    cache = Path(sys.argv[1] if len(sys.argv) > 1 else "ground_scans")
    cache.mkdir(parents=True, exist_ok=True)
    OUT.mkdir(parents=True, exist_ok=True)
    with ThreadPoolExecutor(6) as pool:
        tiles = list(pool.map(lambda l: tile(cache, *l), LAYERS))
    for i, name in enumerate(("ground_colour", "ground_shape")):
        sheet = np.zeros((ROWS * SIZE, COLUMNS * SIZE, 4), dtype=np.uint8)
        for t, pair in enumerate(tiles):
            y, x = t // COLUMNS * SIZE, t % COLUMNS * SIZE
            sheet[y:y + SIZE, x:x + SIZE] = np.round(pair[i] * 255)
        # (exact: the colour below an alpha of 0 counts too)
        Image.fromarray(sheet, "RGBA").save(OUT / f"{name}.webp", quality=80, method=4, exact=True, alpha_quality=80)
        print(name, (OUT / f"{name}.webp").stat().st_size // 1024, "KB")


if __name__ == "__main__":
    main()
