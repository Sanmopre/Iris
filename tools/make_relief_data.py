"""Makes the maps that say where mountains and the sea are, for lens clouds and sea fog (IrisRelief in GDScript reads them):

    project/addons/iris_world/clouds/data/relief.png        19 W to 10 E, 27 N to 48 N, 30 seconds of arc (about 900 m)
    project/addons/iris_world/clouds/data/world_relief.png  the whole Earth, 180 W to 180 E, 75 N to 75 S, 7.5 minutes of arc

Two channels of 8 bits: the height of the ground (steps of 16 m and of 32 m, the sea 0), and the distance to the coast: 128 at
it, more on land, less over water (steps of 250 m and of 4 km).

    pip install rasterio numpy pillow scipy
    python tools/make_relief_data.py <folder for downloads>

Source: Terrain Tiles on AWS, as in tools/make_night_sky_data.py. Credits: project/addons/iris_world/clouds/data/CREDITS.md
"""
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import numpy as np
import rasterio
from PIL import Image
from rasterio.merge import merge
from scipy import ndimage

OUT = Path(__file__).resolve().parent.parent / "project/addons/iris_world/clouds/data"
DEM = "/vsicurl/https://elevation-tiles-prod.s3.amazonaws.com/geotiff/{}/{}/{}.tif"
RADIUS = 6378137.0


def heights(west, south, east, north, step, zoom, cache):
    """Height (m) of every cell, `step` cells a degree: the mean of the pixels in it. Below 0: the floor of the sea."""
    if cache.exists():
        return np.load(cache)
    n = 2 ** zoom
    row = lambda lat: int((1 - np.arcsinh(np.tan(np.radians(lat))) / np.pi) / 2 * n)
    tiles = [DEM.format(zoom, x, y) for x in range(int((west + 180) / 360 * n), min(int((east + 180) / 360 * n), n - 1) + 1)
             for y in range(row(north), row(south) + 1)]
    with ThreadPoolExecutor(16) as pool:
        opened = list(pool.map(rasterio.open, tiles))
    mosaic, place = merge(opened)
    over = 3
    lat = north - (np.arange((north - south) * step * over) + 0.5) / (step * over)
    lon = west + (np.arange((east - west) * step * over) + 0.5) / (step * over)
    r = ((RADIUS * np.arcsinh(np.tan(np.radians(lat))) - place.f) / place.e).astype(int).clip(0, mosaic.shape[1] - 1)
    c = ((RADIUS * np.radians(lon) - place.c) / place.a).astype(int).clip(0, mosaic.shape[2] - 1)
    fine = mosaic[0][np.ix_(r, c)].astype("f4")
    out = fine.reshape(len(lat) // over, over, len(lon) // over, over).mean(axis=(1, 3))
    np.save(cache, out)
    return out


def coast_distance(height, north, step, metres, smallest):
    """Metres to the coast, positive on land. Waters under 0 m that are smaller than `smallest` cells are land."""
    sea = height <= 0
    label, count = ndimage.label(sea)
    size = np.bincount(label.ravel())
    size[0] = 0
    sea = size[label] >= smallest
    lat = np.radians(north - (height.shape[0] / 2 + 0.5) / step)
    cell = (111320.0 / step, 111320.0 / step * np.cos(lat))
    on_land = ndimage.distance_transform_edt(~sea, sampling=cell)
    at_sea = ndimage.distance_transform_edt(sea, sampling=cell)
    return np.clip((on_land - at_sea) / metres + 128, 0, 255).round().astype("u1"), sea


def write(name, height, north, step, metres, level, smallest):
    distance, sea = coast_distance(height, north, step, metres, smallest)
    h = np.where(sea, 0, np.clip(height / level, 0, 255).round()).astype("u1")
    OUT.mkdir(parents=True, exist_ok=True)
    Image.fromarray(np.dstack([h, distance]), "LA").save(OUT / name, optimize=True)
    print(name, h.shape, (OUT / name).stat().st_size)


if __name__ == "__main__":
    folder = Path(sys.argv[1])
    folder.mkdir(parents=True, exist_ok=True)
    write("relief.png", heights(-19, 27, 10, 48, 120, 7, folder / "relief.npy"), 48, 120, 250.0, 16.0, 400)
    write("world_relief.png", heights(-180, -75, 180, 75, 8, 4, folder / "world.npy"), 75, 8, 4000.0, 32.0, 200)
