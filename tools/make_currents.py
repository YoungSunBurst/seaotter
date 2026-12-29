"""Build the world ocean-current texture the otter drifts with.

Usage:
    python3 tools/make_currents.py <drifter_annualmeans.nc> <out.png>

Needs numpy, scipy and Pillow.

Input: annual mean near-surface velocity measured by drifting buoys of the NOAA
Global Drifter Program (CC BY 4.0), netCDF-3 from its ERDDAP server, one URL:
https://erddap.aoml.noaa.gov/gdp/erddap/griddap/drifter_annualmeans.nc
    ?U[(-179.875):(179.875)][(-72.875):(84.875)]
    ,V[(-179.875):(179.875)][(-72.875):(84.875)]

Output: 8-bit RGB, equirectangular, 4 pixels per degree. Pixel (i, j) is centred
on lon = -179.875 + i / 4, lat = 89.875 - j / 4. Red is the eastward and green the
northward speed, stored as 128 + 127 * sign(s) * sqrt(|s| / MAX_SPEED) so slow
currents keep their detail. Must match scripts/currents.gd.
"""

from __future__ import annotations

import sys
from pathlib import Path

import numpy as np
from PIL import Image
from scipy import ndimage
from scipy.io import netcdf_file

MAX_SPEED = 2.5
ROWS, COLS = 720, 1440
FIRST_LAT = -72.875
# Currents are carried this far (pixels) into coasts and unmapped seas.
COAST_FALLOFF = 8.0


def read_component(nc: netcdf_file, name: str) -> np.ndarray:
    """Component on the full north-up grid, NaN where there is no data."""
    data = np.array(nc.variables[name][:], dtype=np.float32).T  # -> (lat, lon)
    data[~np.isfinite(data) | (np.abs(data) > 20.0)] = np.nan
    full = np.full((ROWS, COLS), np.nan, dtype=np.float32)
    south = round((FIRST_LAT + 89.875) * 4)
    full[ROWS - south - data.shape[0] : ROWS - south] = data[::-1]
    return full


def fill_gaps(a: np.ndarray) -> np.ndarray:
    """Extend the nearest current into gaps, fading with distance."""
    wrapped = np.concatenate([a, a, a], axis=1)
    distance, index = ndimage.distance_transform_edt(np.isnan(wrapped), return_indices=True)
    filled = wrapped[tuple(index)] * np.exp(-distance / COAST_FALLOFF)
    filled = np.where(distance == 0, wrapped, filled)
    return filled[:, COLS : 2 * COLS]


def encode(speed: np.ndarray) -> np.ndarray:
    scaled = np.sign(speed) * np.sqrt(np.clip(np.abs(speed) / MAX_SPEED, 0.0, 1.0))
    return np.round(128.0 + 127.0 * scaled).astype(np.uint8)


def build(src: Path, out: Path) -> None:
    with netcdf_file(src, "r", mmap=False) as nc:
        east, north = (fill_gaps(read_component(nc, name)) for name in ("U", "V"))
    blue = np.full_like(encode(east), 128)
    Image.fromarray(np.dstack([encode(east), encode(north), blue]), mode="RGB").save(
        out, optimize=True
    )


def main() -> None:
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    build(Path(sys.argv[1]), Path(sys.argv[2]))


if __name__ == "__main__":
    main()
