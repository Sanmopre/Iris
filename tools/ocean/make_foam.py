#!/usr/bin/env python3
"""Draws the sea's foam (project/addons/iris_world/water/ocean/foam.png), from nothing but random numbers. Needs numpy, scipy, pillow.

A tile that repeats without seams. Its channels:
  red    where foam is: spread evenly over 0..1, so that `red > 1 - amount` covers `amount` of the sea; the last of it is a torn net
  green  the foam's own light and dark: bubbles and clots
  blue   large soft patches, for breaking up anything regular
"""
import sys
from pathlib import Path

import numpy as np
from PIL import Image
from scipy.ndimage import gaussian_filter, map_coordinates
from scipy.spatial import cKDTree

SIZE = 1024
random = np.random.default_rng(11)


def noise(scale: float, octaves: int = 5, fall: float = 0.55) -> np.ndarray:
    """Soft noise, features about SIZE / scale pixels, 0 mean, 1 deviation."""
    out = np.zeros((SIZE, SIZE))
    for o in range(octaves):
        sigma = SIZE / (scale * 2**o) / 2.5
        layer = gaussian_filter(random.standard_normal((SIZE, SIZE)), sigma, mode="wrap")
        out += layer / layer.std() * fall**o
    return out / out.std()


def cells(count: int, x: np.ndarray, y: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """Distance to the border of the cell around each point, and the cell's radius there (both over the mean spacing)."""
    points = random.random((count, 2))
    for _ in range(2):  # a little more even than chance
        d, i = cKDTree(points, boxsize=1.0).query(points, k=2)
        away = points - points[i[:, 1]]
        away -= np.round(away)
        points = (points + away / np.maximum(d[:, 1:2], 1e-6) * 0.15 / np.sqrt(count)) % 1.0
    d, _ = cKDTree(points, boxsize=1.0).query(np.stack([y.ravel() % 1.0, x.ravel() % 1.0], -1), k=2)
    d = d.reshape(SIZE, SIZE, 2) * np.sqrt(count)
    return d[..., 1] - d[..., 0], d[..., 0]


def even(a: np.ndarray) -> np.ndarray:
    """The same picture with its values spread evenly over 0..1."""
    order = np.empty(a.size)
    order[np.argsort(a, axis=None)] = np.linspace(0.0, 1.0, a.size)
    return order.reshape(a.shape)


def main() -> None:
    v, u = np.mgrid[0:SIZE, 0:SIZE] / SIZE
    wx, wy = noise(5) * 0.022, noise(5) * 0.022
    fx, fy = noise(26, 3) * 0.0045, noise(26, 3) * 0.0045
    x, y = u + wx + fx, v + wy + fy
    net = np.zeros((SIZE, SIZE))
    for count, weight, thick in [(46, 1.0, 0.16), (230, 0.8, 0.2), (1100, 0.55, 0.26), (5200, 0.3, 0.32)]:
        border, _ = cells(count, x, y)
        net = np.maximum(net * 0.92, 0.0) + weight * np.exp(-((border / thick) ** 1.3))
    patches = noise(4, 4)
    clots = noise(60, 4)
    amount = even(net + 0.24 * patches + 0.2 * clots)
    _, inside = cells(9000, x, y)
    light = even(0.8 * noise(90, 3) - 1.1 * inside + 0.5 * net)
    out = np.stack([amount, light, even(noise(3, 6, 0.6))], -1)
    here = Path(__file__).resolve().parents[2] / "project/addons/iris_world/water/ocean/foam.png"
    path = Path(sys.argv[1]) if len(sys.argv) > 1 else here
    Image.fromarray((out * 255 + 0.5).astype(np.uint8)).save(path, optimize=True)
    print(path, path.stat().st_size // 1024, "KB")


if __name__ == "__main__":
    main()
