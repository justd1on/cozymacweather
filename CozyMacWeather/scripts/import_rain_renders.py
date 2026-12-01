#!/usr/bin/env python3
"""Brings the Rain theme's Blender renders (assets/blender/rain.blend, scenes "House Rain", "Island Rain",
"Props Rain") into the app. Houses and the island use the Christmas cameras, so they are cut with the same boxes
as house.png / island.png and share their anchors; props are cut tight.

    python3 scripts/import_rain_renders.py <render folder>
"""
import json, sys
from pathlib import Path
from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
SPRITES = ROOT / "Sources/Resources/Sprites"
renders = Path(sys.argv[1])
HOUSE_BOX = (19, 45, 835, 812)
ISLAND_BOX = (179, 251, 925, 857)

meta = json.loads((SPRITES / "world/world.json").read_text())
for name in ("house_rain", "house_rain2", "house_rain3"):
    im = Image.open(renders / f"{name}.png").convert("RGBA").crop(HOUSE_BOX)
    im.save(SPRITES / f"world/{name}.png", optimize=True)
    meta[name] = dict(meta["house"])
    print("world", name, im.size)
im = Image.open(renders / "island_rain.png").convert("RGBA").crop(ISLAND_BOX)
im.save(SPRITES / "world/island_rain.png", optimize=True)
island = dict(meta["island"])
island["lights"] = []  # no bulbs on the rainy island (its lamp glows by itself)
meta["island_rain"] = island
(SPRITES / "world/world.json").write_text(json.dumps(meta, indent=1))
print("world island_rain", im.size)

out = SPRITES / "rain"
out.mkdir(exist_ok=True)
for path in sorted(list(renders.glob("p_*.png")) + list(renders.glob("c_*.png"))):
    im = Image.open(path).convert("RGBA")
    l, t, r, b = im.getbbox()
    im = im.crop((max(l - 4, 0), max(t - 4, 0), min(r + 4, im.width), min(b + 4, im.height)))
    if im.height > 320:
        im = im.resize((round(im.width * 320 / im.height), 320), Image.LANCZOS)
    name = path.stem[2:]
    im.save(out / f"{name}.png", optimize=True)
    print("prop", name, im.size)
