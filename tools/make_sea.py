"""Build the sea textures: depth, and sea temperature and sea ice month by month.

Usage:
    python3 tools/make_sea.py <etopo_0.2.nc> <oisst folder> <out folder>

Needs numpy, scipy and h5py.

Inputs (public domain, NOAA):
- Depth: ETOPO1 every 0.2 degrees, as netCDF from ERDDAP:
  https://upwell.pfeg.noaa.gov/erddap/griddap/etopo180.nc?altitude[(-90):12:(90)][(-180):12:(180)]
- Sea temperature and ice: NOAA OISST v2.1 daily files for the 15th of every
  month of a few years, e.g.
  https://www.ncei.noaa.gov/data/sea-surface-temperature-optimum-interpolation/v2.1/access/avhrr/202501/oisst-avhrr-v02r01.20250115.nc
  Every month is the average of the years given.

Outputs, both equirectangular with row 0 at the north and must match
scripts/sea_data.gd and shaders/start_map.gdshader:
- world_sea_depth.png: 8-bit grey, 1801 x 901, pixel (i, j) centred on
  lon = -180 + i / 5, lat = 90 - j / 5. The value is 255 * sqrt(depth / 6000 m),
  at least 1 at sea; 0 is land.
- world_sea_months.png: grey + alpha, 12 maps of 360 x 180 (1 degree, pixel
  centred on lon = -179.5 + i, lat = 89.5 - j) laid 4 across and 3 down,
  January at the top left. Grey is the sea temperature, 255 * (t + 2) / 34
  for -2..32 C; alpha is the share of the sea under ice. Land takes the value of
  the nearest sea, so the coast blends well.
"""

from __future__ import annotations

import sys
from pathlib import Path

import h5py
import numpy as np
from PIL import Image
from scipy import ndimage
from scipy.io import netcdf_file

DEEPEST = 6000.0
COLD, WARM = -2.0, 32.0
MONTH_W, MONTH_H = 360, 180
ACROSS = 4


def make_depth(etopo: Path) -> Image.Image:
    with netcdf_file(etopo, mmap=False) as f:
        lat = f.variables["latitude"][:].copy()
        altitude = f.variables["altitude"][:].astype(np.float64)
    if lat[0] < lat[-1]:
        altitude = altitude[::-1]  # north at the top
    depth = np.clip(-altitude, 0.0, DEEPEST)
    value = np.round(255.0 * np.sqrt(depth / DEEPEST))
    value = np.where(depth > 0.0, np.maximum(value, 1.0), 0.0)
    return Image.fromarray(value.astype(np.uint8), "L")


def read_day(path: Path) -> tuple[np.ndarray, np.ndarray]:
    """Sea temperature (C, NaN on land) and ice share (0..1) on the 0.25 degree grid."""
    with h5py.File(path, "r") as f:
        def field(name: str) -> np.ndarray:
            v = f[name]
            raw = v[0, 0].astype(np.float64)
            fill = v.attrs.get("_FillValue")
            if fill is not None:
                raw[raw == np.asarray(fill).item()] = np.nan
            return raw * float(np.asarray(v.attrs.get("scale_factor", 1.0)).item()) + float(
                np.asarray(v.attrs.get("add_offset", 0.0)).item()
            )

        sst = field("sst")
        ice = np.nan_to_num(field("ice"), nan=0.0)
    # OISST runs from the south, 0 to 360 east; turn to north first, -180 to 180.
    return np.roll(sst[::-1], 720, axis=1), np.roll(ice[::-1], 720, axis=1)


def to_degree(field: np.ndarray) -> np.ndarray:
    """0.25 degree cells to 1 degree, ignoring land."""
    cells = field.reshape(MONTH_H, 4, MONTH_W, 4)
    with np.errstate(invalid="ignore"):
        return np.nanmean(cells, axis=(1, 3))


def fill_land(field: np.ndarray) -> np.ndarray:
    """Land cells take the value of the nearest sea cell."""
    land = np.isnan(field)
    if not land.any():
        return field
    _, (rows, cols) = ndimage.distance_transform_edt(land, return_indices=True)
    return field[rows, cols]


def make_months(folder: Path) -> Image.Image:
    atlas = np.zeros((MONTH_H * 3, MONTH_W * ACROSS, 2), dtype=np.uint8)
    for month in range(12):
        days = sorted(folder.glob(f"oisst-avhrr-v02r01.????{month + 1:02d}15.nc"))
        if not days:
            sys.exit(f"no file for month {month + 1}")
        sst_sum = np.zeros((720, 1440))
        sst_n = np.zeros((720, 1440))
        ice_sum = np.zeros((720, 1440))
        for day in days:
            sst, ice = read_day(day)
            sea = ~np.isnan(sst)
            sst_sum += np.where(sea, sst, 0.0)
            sst_n += sea
            ice_sum += ice
        with np.errstate(invalid="ignore"):
            sst = np.where(sst_n > 0, sst_sum / sst_n, np.nan)
        ice = np.where(np.isnan(sst), np.nan, ice_sum / len(days))
        sst = fill_land(to_degree(sst))
        ice = fill_land(to_degree(ice))
        row, col = divmod(month, ACROSS)
        block = atlas[row * MONTH_H : (row + 1) * MONTH_H, col * MONTH_W : (col + 1) * MONTH_W]
        block[..., 0] = np.round(255.0 * np.clip((sst - COLD) / (WARM - COLD), 0.0, 1.0))
        block[..., 1] = np.round(255.0 * np.clip(ice, 0.0, 1.0))
        print(f"month {month + 1}: {len(days)} days, ice-covered cells {(ice > 0.15).sum()}")
    return Image.fromarray(atlas, "LA")


def main() -> None:
    if len(sys.argv) != 4:
        sys.exit(__doc__)
    out = Path(sys.argv[3])
    out.mkdir(parents=True, exist_ok=True)
    make_depth(Path(sys.argv[1])).save(out / "world_sea_depth.png", optimize=True)
    make_months(Path(sys.argv[2])).save(out / "world_sea_months.png", optimize=True)


if __name__ == "__main__":
    main()
