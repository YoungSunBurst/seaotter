"""Make the loading screen from frames filmed by tools/film_loading.gd.

Writes:
  assets/web/loading.mp4     the clip, looping without a seam (the end fades
                             into the start), shown by the web page
  assets/web/loading.jpg     its first frame, shown until the clip plays
  assets/boot_splash.png     the clip's first frame with the Godot logo, which
                             the game shows next (and the apps when they start)

Both use one layout: a 16:9 picture in the middle of the screen whose edges
fade into the sea colour around it, and the Godot logo at its bottom right.
The web page (export preset "Web", html/head_include) does the same in CSS;
keep the numbers here and there the same. Prints the sea colour, which goes
there and in project.godot (boot_splash/bg_color).

Usage: python tools/make_loading.py <frames folder>   (needs ffmpeg, Pillow)
"""

import subprocess
import sys
import tempfile
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
FPS = 30
FADE = 30  # frames over which the end turns into the start
SIZE = (1280, 720)  # of the clip; the start screen is drawn at full size
GODOT_HEIGHT = 0.12  # of the height
GODOT_RIGHT = 0.025  # of the width, from the right edge
GODOT_BOTTOM = 0.03  # of the height, from the bottom edge
EDGE = 0.08  # how far in from each edge the picture fades to the sea colour


def sea_colour(frame: Image.Image) -> tuple[int, int, int]:
    """The average colour along the picture's edges."""
    w, h = frame.size
    strips = [
        frame.crop((0, 0, w, h // 20)),
        frame.crop((0, h - h // 20, w, h)),
        frame.crop((0, 0, w // 20, h)),
        frame.crop((w - w // 20, 0, w, h)),
    ]
    total = [0, 0, 0]
    count = 0
    for strip in strips:
        tiny = strip.convert("RGB").resize((1, 1), Image.BOX)
        pixel = tiny.getpixel((0, 0))
        n = strip.width * strip.height
        total = [t + c * n for t, c in zip(total, pixel)]
        count += n
    return tuple(round(t / count) for t in total)


def edge_fade(size: tuple[int, int]) -> Image.Image:
    """White in the middle, black at the edges: how much of the picture shows."""
    w, h = size
    inset = round(min(w, h) * EDGE)
    mask = Image.new("L", size, 0)
    ImageDraw.Draw(mask).rectangle((inset, inset, w - inset, h - inset), fill=255)
    return mask.filter(ImageFilter.GaussianBlur(inset / 2))


def main() -> None:
    folder = Path(sys.argv[1])
    paths = sorted(folder.glob("*.png"))
    if len(paths) < FADE * 3:
        sys.exit(f"need at least {FADE * 3} frames, found {len(paths)}")
    first = Image.open(paths[FADE]).convert("RGB")
    sea = sea_colour(first)
    n = len(paths)
    with tempfile.TemporaryDirectory() as tmp:
        # The loop is frames FADE..n-1; over its last FADE frames, frames
        # 0..FADE-1 fade in, so its end leads straight back to its start.
        for i, path in enumerate(paths[FADE:]):
            frame = Image.open(path).convert("RGB").resize(SIZE, Image.LANCZOS)
            into = i - (n - 2 * FADE)
            if into >= 0:
                start = Image.open(paths[into]).convert("RGB").resize(SIZE, Image.LANCZOS)
                frame = Image.blend(frame, start, (into + 1) / (FADE + 1))
            frame.save(Path(tmp) / f"{i:04d}.png")
        subprocess.run(
            ["ffmpeg", "-v", "error", "-y", "-framerate", str(FPS),
             "-i", str(Path(tmp) / "%04d.png"),
             "-c:v", "libx264", "-preset", "slow", "-crf", "27",
             "-pix_fmt", "yuv420p", "-movflags", "+faststart", "-an",
             str(ROOT / "assets/web/loading.mp4")],
            check=True,
        )
    first.resize(SIZE, Image.LANCZOS).save(ROOT / "assets/web/loading.jpg", quality=80)
    splash = Image.new("RGB", first.size, sea)
    splash.paste(first, (0, 0), edge_fade(first.size))
    godot = Image.open(ROOT / "assets/web/godot.png").convert("RGBA")
    h = round(first.height * GODOT_HEIGHT)
    godot = godot.resize((round(godot.width * h / godot.height), h), Image.LANCZOS)
    at = (
        first.width - round(first.width * GODOT_RIGHT) - godot.width,
        first.height - round(first.height * GODOT_BOTTOM) - godot.height,
    )
    splash.paste(godot, at, godot)
    splash.save(ROOT / "assets/boot_splash.png")
    seconds = (n - FADE) / FPS
    size = (ROOT / "assets/web/loading.mp4").stat().st_size
    print(f"loading.mp4: {seconds:.1f} s, {size / 1024:.0f} KB; sea colour #{sea[0]:02x}{sea[1]:02x}{sea[2]:02x} {sea}")


if __name__ == "__main__":
    main()
