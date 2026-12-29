"""Remake the small fonts used in browsers (assets/fonts/NotoSans*-web.woff2).

They hold only the letters the game uses, plus all of Hangul, so run this again
after adding Japanese or Chinese words to assets/words.csv or the scripts.

Usage: python tools/make_web_fonts.py <folder with NotoSansKR[wght].ttf,
NotoSansJP[wght].ttf and NotoSansSC[wght].ttf from github.com/google/fonts>
Needs: fonttools, brotli.
"""

import csv
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
WEIGHT = 600  # like Godot's own font
BASE = set(chr(c) for c in range(0x20, 0x17F)) | set(
    "←↑→↓·…“”‘’–—•°×÷™©®€₩¥％：；，。、！？（）「」『』【】〜～・"
)


def is_cjk(c: str) -> bool:
    return 0x3400 <= ord(c) <= 0x9FFF or 0xF900 <= ord(c) <= 0xFAFF


def letters() -> dict[str, set[str]]:
    texts = []
    for path in [*ROOT.glob("scripts/*.gd"), *ROOT.glob("scenes/*.tscn"), *ROOT.glob("assets/**/*")]:
        if path.suffix in (".gd", ".tscn", ".csv", ".json", ".txt", ".cfg"):
            texts.append(path.read_text(encoding="utf-8", errors="ignore"))
    used = set("".join(texts))
    rows = list(csv.reader((ROOT / "assets/words.csv").open(encoding="utf-8")))
    head = rows[0]
    ja = set("".join(r[head.index("ja")] for r in rows[1:]))
    zh = set("".join(r[head.index("zh")] for r in rows[1:]))
    other = {c for c in used if is_cjk(c)}
    kana = {chr(c) for c in range(0x3040, 0x3100)}
    return {
        "KR": BASE | {chr(c) for c in range(0xAC00, 0xD7A4)} | {chr(c) for c in range(0x3131, 0x318F)}
        | {c for c in used if not is_cjk(c) and ord(c) >= 0x80},
        "JP": BASE | kana | ja | (other - zh),
        "SC": BASE | zh | other,
    }


def main(source: Path) -> None:
    with tempfile.TemporaryDirectory() as tmp:
        for name, chars in letters().items():
            text = Path(tmp) / f"{name}.txt"
            text.write_text("".join(sorted(chars)), encoding="utf-8")
            fixed = Path(tmp) / f"{name}.ttf"
            subprocess.run([sys.executable, "-m", "fontTools.varLib.instancer", str(source / f"NotoSans{name}[wght].ttf"),
                            f"wght={WEIGHT}", "-q", "-o", str(fixed)], check=True)
            out = ROOT / f"assets/fonts/NotoSans{name}-web.woff2"
            subprocess.run([sys.executable, "-m", "fontTools.subset", str(fixed), f"--text-file={text}",
                            "--layout-features=*", "--flavor=woff2", f"--output-file={out}"], check=True)
            print(f"{out.name}: {len(chars)} letters, {out.stat().st_size // 1024} KB")


if __name__ == "__main__":
    main(Path(sys.argv[1]))
