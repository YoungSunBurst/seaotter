"""Render the Equal Earth world map used by the in-game minimap.

Usage:
    python3 tools/make_world_map.py <ne_50m_land.geojson> <out.png>

Input: Natural Earth 1:50m land polygons (public domain),
https://github.com/nvkelso/natural-earth-vector/blob/master/geojson/ne_50m_land.geojson

The projection constants and MAP_SCALE must match scripts/equal_earth.gd.
Land pixels are drawn with red > blue and ocean pixels with blue > red; the game
relies on that to tell land from sea when picking a random spawn point.
"""

from __future__ import annotations

import json
import math
import sys
from pathlib import Path

from PIL import Image, ImageDraw

A1, A2, A3, A4 = 1.340264, -0.081106, 0.000893, 0.003796
M = math.sqrt(3.0) / 2.0
X_MAX = 2.0 * math.sqrt(3.0) * math.pi / (3.0 * A1)
Y_MAX = A1 * (math.pi / 3) + A2 * (math.pi / 3) ** 3 + A3 * (math.pi / 3) ** 7 + A4 * (math.pi / 3) ** 9
MAP_SCALE = 0.98  # leave a thin margin around the map outline

WIDTH = 1200
HEIGHT = round(WIDTH * Y_MAX / X_MAX)
SUPERSAMPLE = 4

TRANSPARENT = (0, 0, 0, 0)
OCEAN = (20, 54, 88, 235)
GRATICULE = (48, 92, 132, 255)
OUTLINE = (120, 165, 200, 255)
LAND = (200, 182, 138, 255)
COAST = (150, 132, 96, 255)

Point = tuple[float, float]


def project(lon_deg: float, lat_deg: float) -> Point:
    """Equal Earth projection -> normalised image coords (u, v) in [0, 1]."""
    lam = math.radians(max(-180.0, min(180.0, lon_deg)))
    phi = math.radians(max(-90.0, min(90.0, lat_deg)))
    theta = math.asin(M * math.sin(phi))
    t2 = theta * theta
    t6 = t2 * t2 * t2
    denom = 3.0 * (9.0 * A4 * t6 * t2 + 7.0 * A3 * t6 + 3.0 * A2 * t2 + A1)
    x = 2.0 * math.sqrt(3.0) * lam * math.cos(theta) / denom
    y = theta * (A1 + A2 * t2 + t6 * (A3 + A4 * t2))
    u = 0.5 + 0.5 * MAP_SCALE * x / X_MAX
    v = 0.5 - 0.5 * MAP_SCALE * y / Y_MAX
    return u, v


def to_px(p: Point, w: int, h: int) -> Point:
    return p[0] * w, p[1] * h


def line(lonlats: list[Point], w: int, h: int) -> list[Point]:
    return [to_px(project(lo, la), w, h) for lo, la in lonlats]


def outline_points(steps: int = 360) -> list[Point]:
    east = [(180.0, -90.0 + 180.0 * i / steps) for i in range(steps + 1)]
    west = [(-180.0, 90.0 - 180.0 * i / steps) for i in range(steps + 1)]
    return east + west


def rings_of(geometry: dict) -> list[tuple[list[Point], list[list[Point]]]]:
    if geometry["type"] == "Polygon":
        polys = [geometry["coordinates"]]
    elif geometry["type"] == "MultiPolygon":
        polys = geometry["coordinates"]
    else:
        return []
    return [([tuple(c[:2]) for c in poly[0]], [[tuple(c[:2]) for c in r] for r in poly[1:]]) for poly in polys]


def render(geojson_path: Path, out_path: Path) -> None:
    w, h = WIDTH * SUPERSAMPLE, HEIGHT * SUPERSAMPLE
    img = Image.new("RGBA", (w, h), TRANSPARENT)
    draw = ImageDraw.Draw(img)

    border = line(outline_points(), w, h)
    draw.polygon(border, fill=OCEAN)

    lw = max(1, SUPERSAMPLE)
    for lon in range(-150, 181, 30):
        draw.line(line([(lon, -90 + i) for i in range(181)], w, h), fill=GRATICULE, width=lw)
    for lat in range(-60, 61, 30):
        draw.line(line([(-180 + i, lat) for i in range(361)], w, h), fill=GRATICULE, width=lw)

    features = json.loads(geojson_path.read_text())["features"]
    for feature in features:
        for exterior, holes in rings_of(feature["geometry"]):
            ring = line(exterior, w, h)
            if len(ring) >= 3:
                draw.polygon(ring, fill=LAND, outline=COAST, width=lw)
            for hole in holes:
                hole_px = line(hole, w, h)
                if len(hole_px) >= 3:
                    draw.polygon(hole_px, fill=OCEAN, outline=COAST, width=lw)

    draw.line(border + [border[0]], fill=OUTLINE, width=lw * 2)

    img = img.resize((WIDTH, HEIGHT), Image.LANCZOS)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    img.save(out_path)


def main() -> None:
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    render(Path(sys.argv[1]), Path(sys.argv[2]))


if __name__ == "__main__":
    main()
