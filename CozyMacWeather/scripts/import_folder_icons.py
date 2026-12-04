#!/usr/bin/env python3
"""Brings the folder icons rendered by make_folder_icons.py into the app: cut round what's drawn, centred on a
square 1024 canvas the way macOS draws folder icons (a little margin all round), Sprites/folders/xmas_<name>.png.

    python3 scripts/import_folder_icons.py <render folder>
"""
import sys
from pathlib import Path
from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "Sources/Resources/Sprites/folders"
OUT.mkdir(parents=True, exist_ok=True)
for path in sorted(Path(sys.argv[1]).glob("folder_*.png")):
    im = Image.open(path).convert("RGBA")
    im = im.crop(im.getbbox())
    side = 1024
    k = min(side * 0.92 / im.width, side * 0.92 / im.height)
    im = im.resize((round(im.width * k), round(im.height * k)), Image.LANCZOS)
    canvas = Image.new("RGBA", (side, side), (0, 0, 0, 0))
    canvas.alpha_composite(im, ((side - im.width) // 2, (side - im.height) // 2 + round(side * 0.02)))
    name = "xmas_" + path.stem.removeprefix("folder_")
    canvas.save(OUT / f"{name}.png", optimize=True)
    print(name, im.size)
