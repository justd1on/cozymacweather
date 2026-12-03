#!/usr/bin/env python3
"""Imports the painted ("Theme") backgrounds from the website folder into the app: each is cut to exactly 16:9 from
its middle and, if bigger, scaled down to 3840x2160.

    python3 scripts/import_backgrounds.py   ->  Sources/Resources/Wallpapers/theme/<theme>.jpg
"""
import os
from pathlib import Path
from PIL import Image

Image.MAX_IMAGE_PIXELS = None
ROOT = Path(__file__).resolve().parent.parent
SOURCE = ROOT.parent  # the website folder, where the pictures are dropped
OUT = ROOT / "Sources/Resources/Wallpapers/theme"
NAMES = {"rain": "rain", "christmas": "christmas", "newYear": "silvester", "easter": "easter", "valentine": "valentine",
         "halloween": "halloween", "thanksgiving": "thanksgiving", "stPatrick": "saint-patrick", "summer": "leto"}


def find(name):
    for ext in (".jpg", ".jpeg", ".png", ".webp", ".heic"):
        if (SOURCE / (name + ext)).exists():
            return SOURCE / (name + ext)
    return None


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    for theme, name in NAMES.items():
        path = find(name)
        if not path:
            print(f"{theme:13s} missing ({name}.*)")
            continue
        im = Image.open(path).convert("RGB")
        w, h = im.size
        if w * 9 > h * 16:
            nw = round(h * 16 / 9); box = ((w - nw) // 2, 0, (w - nw) // 2 + nw, h)
        else:
            nh = round(w * 9 / 16); box = (0, (h - nh) // 2, w, (h - nh) // 2 + nh)
        im = im.crop(box)
        if im.width > 3840:
            im = im.resize((3840, 2160), Image.LANCZOS)
        target = OUT / f"{theme}.jpg"
        im.save(target, quality=88, optimize=True, progressive=True)
        low = "  (low resolution: blurry on Retina)" if im.width < 2560 else ""
        print(f"{theme:13s} {path.name:18s} {w}x{h} -> {im.width}x{im.height}  {os.path.getsize(target) // 1024} KB{low}")


if __name__ == "__main__":
    main()
