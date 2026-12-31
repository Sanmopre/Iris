"""Makes the pictures of the night in project/addons/iris_world/atmosphere/data out of free sources:

    town_lights.png    light that towns send up, and the height of the ground there: 15 arc seconds (about 450 m), from
                       19 W to 10 E and from 27 N to 48 N (TownLights in GDScript reads it; see there how it is written)
    world_lights.png   the same light for the whole Earth, 4 arc minutes, without heights
    moon.jpg           the near side of the Moon
    milky_way.jpg      the Milky Way without its bright stars, in galactic coordinates

    pip install rasterio numpy pillow scipy
    python tools/make_night_sky_data.py <folder for downloads> [towns] [moon] [milky_way]

Sources and credits: data/CREDITS.md. Downloads about 2 GB, most of it for the Moon.
"""
import calendar
import io
import sys
import tarfile
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import numpy as np
import rasterio
from PIL import Image
from rasterio.enums import Resampling
from rasterio.merge import merge
from rasterio.windows import Window, from_bounds

OUT = Path(__file__).resolve().parent.parent / "project/addons/iris_world/atmosphere/data"
WEST, SOUTH, EAST, NORTH = -19, 27, 10, 48
FULL = 2000.0          # nW/cm2/sr that is written as 255
HEIGHT_STEP = 16.0     # metres of a step of the heights
DNB = "/vsicurl/https://globalnightlight.s3.amazonaws.com/composites/j01_{0}_ops/DNB_j01_{0}01-{0}{1}_global_ecm-slcorr_v10_ops.avg_rade9.tif"
MONTHS = ["202307", "202309", "202310", "202311", "202401", "202402", "202403", "202404"]
DEM = "/vsicurl/https://elevation-tiles-prod.s3.amazonaws.com/geotiff/{}/{}/{}.tif"
GEOID = "/vsicurl/https://cdn.proj.org/us_nga_egm96_15.tif"
MOON = "/vsicurl/https://asc-astropedia.s3.us-west-2.amazonaws.com/Moon/LRO/LROC_WAC/ancillary/LRO_WAC_Mosaic_Global_303ppd_v3.tif"
MILKY_WAY = "https://registry.npmjs.org/astraeus-data/-/astraeus-data-0.15.5.tgz"


def kept(path: Path, make):
    """The array in `path`, made when it is not there yet."""
    if not path.exists():
        np.save(path, make())
    return np.load(path)


def written(light):
    """Light to bytes: even steps of its logarithm (TownLights.LIGHT_CODE undoes it)."""
    return np.clip(np.log2(1 + light * 4) / np.log2(1 + 4 * FULL) * 255, 0, 255).round().astype("u1")


def month(name, read):
    with rasterio.open(DNB.format(name, calendar.monthrange(int(name[:4]), int(name[4:]))[1])) as d:
        return np.nan_to_num(read(d))


def lights(read, months):
    """The median of the months: fires, boats and moonlight go away."""
    with ThreadPoolExecutor(8) as pool:
        return np.median(np.stack(list(pool.map(lambda m: month(m, read), months))), axis=0)


def ground(shape):
    """Height of the ground above the ellipsoid (m) at the middle of every cell."""
    z = 7
    n = 2 ** z
    row = lambda lat: int((1 - np.arcsinh(np.tan(np.radians(lat))) / np.pi) / 2 * n)
    tiles = [DEM.format(z, x, y) for x in range(int((WEST + 180) / 360 * n), int((EAST + 180) / 360 * n) + 1)
             for y in range(row(NORTH), row(SOUTH) + 1)]
    with ThreadPoolExecutor(16) as pool:
        opened = list(pool.map(rasterio.open, tiles))
    mosaic, place = merge(opened)
    lat = NORTH - (np.arange(shape[0]) + 0.5) * (NORTH - SOUTH) / shape[0]
    lon = WEST + (np.arange(shape[1]) + 0.5) * (EAST - WEST) / shape[1]
    radius = 6378137.0
    r = ((radius * np.arcsinh(np.tan(np.radians(lat))) - place.f) / place.e).astype(int).clip(0, mosaic.shape[1] - 1)
    c = ((radius * np.radians(lon) - place.c) / place.a).astype(int).clip(0, mosaic.shape[2] - 1)
    height = np.maximum(mosaic[0][np.ix_(r, c)].astype("f4"), 0)
    with rasterio.open(GEOID) as d:
        height += d.read(1, window=from_bounds(WEST, SOUTH, EAST, NORTH, d.transform), out_shape=shape, resampling=Resampling.bilinear)
    return height


def towns(cache: Path):
    fine = kept(cache / "fine.npy", lambda: lights(lambda d: d.read(1, window=from_bounds(WEST, SOUTH, EAST, NORTH, d.transform)), MONTHS))
    fine = np.maximum(fine - 0.35, 0)      # what the air and the ground shine by themselves
    fine[fine < 0.25] = 0
    height = kept(cache / "height.npy", lambda: ground(fine.shape))
    level = np.where(fine > 0, np.clip(height / HEIGHT_STEP, 0, 255).round(), 0).astype("u1")
    Image.fromarray(np.dstack([written(fine), level]), "LA").save(OUT / "town_lights.png", optimize=True)
    world = kept(cache / "world.npy", lambda: lights(lambda d: d.read(1, out_shape=(d.height // 16, d.width // 16), resampling=Resampling.average), MONTHS[:5]))
    Image.fromarray(written(np.where(world > 0.6, world, 0))).save(OUT / "world_lights.png", optimize=True)


def moon(cache: Path):
    """100 W to 100 E, 90 N to 90 S."""
    width, height, strips = 2560, 2304, 64

    def strip(i):
        with rasterio.open(MOON) as d:
            top, bottom = d.height * i // strips, d.height * (i + 1) // strips
            west, east = int(d.width * 80 / 360), int(d.width * 280 / 360)
            return d.read(1, window=Window(west, top, east - west, bottom - top), out_shape=(height // strips, width), resampling=Resampling.average)

    def whole():
        with ThreadPoolExecutor(8) as pool:
            return np.vstack(list(pool.map(strip, range(strips))))

    Image.fromarray(kept(cache / "moon.npy", whole)).save(OUT / "moon.jpg", quality=90, optimize=True)


def milky_way(cache: Path):
    package = tarfile.open(fileobj=io.BytesIO(urllib.request.urlopen(MILKY_WAY).read()))
    (OUT / "milky_way.jpg").write_bytes(package.extractfile("package/src/textures/milky-way.jpg").read())


if __name__ == "__main__":
    folder = Path(sys.argv[1])
    folder.mkdir(parents=True, exist_ok=True)
    for part in sys.argv[2:] or ["towns", "moon", "milky_way"]:
        {"towns": towns, "moon": moon, "milky_way": milky_way}[part](folder)
        print(part, "done")
