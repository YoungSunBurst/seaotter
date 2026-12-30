"""Render the Equal Earth world map used by the in-game minimap.

Usage:
    python3 tools/make_world_map.py <ne_50m_land.geojson> <out.png> [world_elevation.png [world_sea_depth.png]]

Needs Pillow, and numpy for the snow.

Input: Natural Earth 1:50m land polygons (public domain),
https://github.com/nvkelso/natural-earth-vector/blob/master/geojson/ne_50m_land.geojson

The projection constants and MAP_SCALE must match scripts/equal_earth.gd.
Land pixels are drawn with red > blue and ocean pixels with blue > red; the game
relies on that to tell land from sea when picking a random spawn point.

With the elevation map (tools/make_elevation.py) land under snow and ice is
drawn white: all of Antarctica, and elsewhere land above a snow line that is
high in the tropics and reaches the sea near 76 degrees north. SNOW_LINE must
match shaders/start_map.gdshader.

With the sea depth map too (tools/make_sea.py) the sea is lighter over the
shelves and darker in the deep, by SEA_SHADES, which must also match the shader.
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
# Still a little redder than blue, so it counts as land (see above).
SNOW = (236, 236, 230)

# Snow line (km) by latitude: high in the tropics, low near the poles. Set
# above the dry Tibetan plateau so only its peaks are white.
SNOW_LINE = ((0.0, 5.5), (20.0, 5.5), (35.0, 5.2), (45.0, 3.0), (55.0, 1.8), (65.0, 0.8), (72.0, 0.3), (76.0, 0.0))
# Height (km) over the snow line where it is all white.
SNOW_FADE = 0.3
# South of this all land is ice.
ICE_SOUTH = -60.0
# Must match tools/make_elevation.py.
ELEVATION_MAX_KM = 6.5
ELEVATION_PER_DEGREE = 20
SNOW_SAMPLES = 4
# Sea colour by depth (m); between them it changes smoothly.
SEA_DEPTHS = (20.0, 200.0, 1000.0, 3000.0, 5000.0)
SEA_SHADES = ((56, 120, 140), (40, 92, 124), (24, 62, 96), (20, 54, 88), (14, 42, 72))
# Must match tools/make_sea.py.
DEPTH_PER_DEGREE = 5
DEEPEST = 6000.0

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


def smoothstep(edge0, edge1, x):
    import numpy as np

    t = np.clip((x - edge0) / (edge1 - edge0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def sea_shades(depth_path: Path) -> Image.Image:
    """The sea coloured by depth, at the final size."""
    import numpy as np

    depth_map = np.asarray(Image.open(depth_path).convert("L"), dtype=np.float64) / 255.0
    rows, cols = depth_map.shape
    shades = np.array(SEA_SHADES, dtype=np.float64)
    total = np.zeros((HEIGHT, WIDTH, 3))
    for i in range(SNOW_SAMPLES):
        for j in range(SNOW_SAMPLES):
            v, u = np.mgrid[0:HEIGHT, 0:WIDTH]
            lat, lon = unproject((u + (j + 0.5) / SNOW_SAMPLES) / WIDTH, (v + (i + 0.5) / SNOW_SAMPLES) / HEIGHT)
            lat = np.nan_to_num(lat)
            col = np.clip(np.round((lon + 180.0) * DEPTH_PER_DEGREE), 0, cols - 1).astype(int)
            row = np.clip(np.round((90.0 - lat) * DEPTH_PER_DEGREE), 0, rows - 1).astype(int)
            value = depth_map[row, col]
            depth = value * value * DEEPEST
            colour = shades[0] + (shades[1] - shades[0]) * smoothstep(SEA_DEPTHS[0], SEA_DEPTHS[1], depth)[..., None]
            for k in range(1, 4):
                step = smoothstep(SEA_DEPTHS[k], SEA_DEPTHS[k + 1], depth)[..., None]
                colour = colour + (shades[k + 1] - colour) * step
            total += colour
    total /= SNOW_SAMPLES * SNOW_SAMPLES
    return Image.fromarray(np.round(total).astype(np.uint8), "RGB")


def render(geojson_path: Path, out_path: Path, depth_path: Path | None = None) -> None:
    w, h = WIDTH * SUPERSAMPLE, HEIGHT * SUPERSAMPLE
    img = Image.new("RGBA", (w, h), TRANSPARENT)
    draw = ImageDraw.Draw(img)

    border = line(outline_points(), w, h)
    draw.polygon(border, fill=OCEAN)
    if depth_path is not None:
        inside = Image.new("L", (w, h), 0)
        ImageDraw.Draw(inside).polygon(border, fill=OCEAN[3])
        sea = sea_shades(depth_path).resize((w, h), Image.BILINEAR).convert("RGBA")
        sea.putalpha(inside)
        img.paste(sea, (0, 0), inside)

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


def unproject(u, v):
    """Normalised image coords -> (lat, lon) in degrees; NaN beside the world."""
    import numpy as np

    x = (u - 0.5) * 2.0 / MAP_SCALE * X_MAX
    y = (0.5 - v) * 2.0 / MAP_SCALE * Y_MAX
    t = y / A1
    for _ in range(6):
        t2 = t * t
        t6 = t2 * t2 * t2
        f = t * (A1 + A2 * t2 + t6 * (A3 + A4 * t2)) - y
        t = t - f / (A1 + 3.0 * A2 * t2 + t6 * (7.0 * A3 + 9.0 * A4 * t2))
    t2 = t * t
    t6 = t2 * t2 * t2
    s = np.sin(t) / M
    lon = M * x * (A1 + 3.0 * A2 * t2 + t6 * (7.0 * A3 + 9.0 * A4 * t2)) / np.cos(t)
    outside = (np.abs(s) > 1.0) | (np.abs(lon) > math.pi)
    lat = np.degrees(np.arcsin(np.clip(s, -1.0, 1.0)))
    lat[outside] = np.nan
    return lat, np.degrees(lon)


def snow_cover(lat, height_km):
    """0..1: how white land at this latitude and height (km) is."""
    import numpy as np

    lats, lines = zip(*SNOW_LINE)
    line = np.interp(np.abs(lat), lats, lines)
    snow = np.clip((height_km - line) / SNOW_FADE, 0.0, 1.0)
    snow = snow * snow * (3.0 - 2.0 * snow)
    return np.where(lat <= ICE_SOUTH, 1.0, snow)


def add_snow(img: Image.Image, elevation_path: Path) -> Image.Image:
    import numpy as np

    elevation = np.asarray(Image.open(elevation_path).convert("L"), dtype=np.float64) / 255.0
    rows, cols = elevation.shape
    pixels = np.asarray(img, dtype=np.float64)
    h, w = pixels.shape[:2]
    cover = np.zeros((h, w))
    for i in range(SNOW_SAMPLES):
        for j in range(SNOW_SAMPLES):
            v, u = np.mgrid[0:h, 0:w]
            lat, lon = unproject((u + (j + 0.5) / SNOW_SAMPLES) / w, (v + (i + 0.5) / SNOW_SAMPLES) / h)
            inside = ~np.isnan(lat)
            lat = np.where(inside, lat, 0.0)
            col = np.clip(np.round((lon + 180.0) * ELEVATION_PER_DEGREE), 0, cols - 1).astype(int) % cols
            row = np.clip(np.round((90.0 - lat) * ELEVATION_PER_DEGREE), 0, rows - 1).astype(int)
            value = elevation[row, col]
            height = value * value * ELEVATION_MAX_KM
            cover += np.where(inside & (value > 0.0), snow_cover(lat, height), 0.0)
    cover /= SNOW_SAMPLES * SNOW_SAMPLES
    land = pixels[..., 0] > pixels[..., 2]
    cover = np.where(land, cover, 0.0)[..., None]
    rgb = pixels[..., :3] * (1.0 - cover) + np.array(SNOW, dtype=np.float64) * cover
    pixels[..., :3] = rgb
    return Image.fromarray(np.round(pixels).astype(np.uint8), "RGBA")


def main() -> None:
    if len(sys.argv) not in (3, 4, 5):
        sys.exit(__doc__)
    out = Path(sys.argv[2])
    render(Path(sys.argv[1]), out, Path(sys.argv[4]) if len(sys.argv) == 5 else None)
    if len(sys.argv) >= 4:
        add_snow(Image.open(out).convert("RGBA"), Path(sys.argv[3])).save(out)


if __name__ == "__main__":
    main()
