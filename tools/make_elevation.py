"""Build the world land-elevation texture used for the distant coast skylines.

Usage:
    python3 tools/make_elevation.py <etopo1_ice_g_i2.bin> <out.png>

Needs numpy, scipy and Pillow.

Input: NOAA ETOPO1 (ice surface, grid registered, 16-bit little-endian binary),
https://www.ngdc.noaa.gov/mgg/global/relief/ETOPO1/data/ice_surface/grid_registered/binary/

Output: 8-bit greyscale, equirectangular, 3 arc-minutes per pixel. Pixel (i, j)
is centred on lon = -180 + i / 20, lat = 90 - j / 20. The value is
255 * sqrt(height / MAX_HEIGHT), which keeps detail near sea level; 0 is sea.
MAX_HEIGHT and the pixel layout must match scripts/elevation.gd and
shaders/land_skyline.gdshader.
"""

from __future__ import annotations

import sys
from pathlib import Path

import numpy as np
from PIL import Image
from scipy import ndimage

SRC_ROWS, SRC_COLS = 10801, 21601
POOL = 3
MAX_HEIGHT = 6500.0
# Coast pixels never drop below this, so flat islands still show up.
MIN_LAND_VALUE = 10

# (lat, lon) inside each sea that counts as ocean. Anything else at or below
# sea level (Caspian Sea, Dead Sea, polders, ...) is treated as low land.
SEA_SEEDS: tuple[tuple[float, float], ...] = (
    (0.0, -150.0),  # Pacific
    (0.0, -25.0),  # Atlantic
    (-20.0, 80.0),  # Indian Ocean
    (85.0, 0.0),  # Arctic
    (35.0, 18.0),  # Mediterranean
    (43.0, 34.0),  # Black Sea
    (46.0, 36.5),  # Sea of Azov
    (40.7, 28.2),  # Marmara
    (58.0, 20.0),  # Baltic
    (22.0, 38.0),  # Red Sea
    (27.0, 51.0),  # Persian Gulf
)


def ocean_mask(height: np.ndarray) -> np.ndarray:
    labels, _ = ndimage.label(height <= 0)
    # Join components that touch across the antimeridian.
    ids = set()
    for lat, lon in SEA_SEEDS:
        label = labels[round((90.0 - lat) * 60), round((lon + 180.0) * 60)]
        if label == 0:
            sys.exit(f"sea seed ({lat}, {lon}) is on land")
        ids.add(int(label))
    west, east = labels[:, 0], labels[:, -1]
    for a, b in zip(west, east):
        if a and b and (int(a) in ids) != (int(b) in ids):
            ids |= {int(a), int(b)}
    return np.isin(labels, list(ids))


def pool(a: np.ndarray, reduce: str) -> np.ndarray:
    """3x3 pooling with blocks centred on every third sample."""
    padded = np.pad(a, ((1, 1), (0, 0)), mode="edge")
    padded = np.concatenate([padded[:, -1:], padded[:, :-1]], axis=1)
    rows, cols = padded.shape
    blocks = padded.reshape(rows // POOL, POOL, cols // POOL, POOL)
    return getattr(blocks, reduce)(axis=(1, 3))


def build(src: Path, out: Path) -> None:
    raw = np.fromfile(src, dtype="<i2").reshape(SRC_ROWS, SRC_COLS)
    raw = raw[:, :-1]  # +180 duplicates -180
    sea = ocean_mask(raw)
    land_height = np.where(sea, 0, np.maximum(raw, 1)).astype(np.float32)

    # Averaging alone would flatten the peaks that make a skyline.
    height = 0.5 * pool(land_height, "max") + 0.5 * pool(land_height, "mean")
    land_fraction = pool((~sea).astype(np.float32), "mean")

    value = np.sqrt(np.clip(height / MAX_HEIGHT, 0.0, 1.0)) * 255.0
    value = np.where(land_fraction > 0.0, np.maximum(value, MIN_LAND_VALUE), 0.0)
    Image.fromarray(np.round(value).astype(np.uint8), mode="L").save(out, optimize=True)


def main() -> None:
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    build(Path(sys.argv[1]), Path(sys.argv[2]))


if __name__ == "__main__":
    main()
