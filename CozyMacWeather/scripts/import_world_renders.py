#!/usr/bin/env python3
"""Brings a theme's Blender renders (assets/blender/<theme>.blend, rendered to a folder) into the app.

Houses and islands are rendered with the Christmas ones' cameras, so they are cut with exactly the same box as
Sprites/world/house.png and island.png and keep their door / window / chimney / surface points (copied in
world.json). Props (pyrotechnics…) are cut tight round what's drawn.

    python3 scripts/import_world_renders.py <render folder>
"""
import json, sys
from pathlib import Path
from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
SPRITES = ROOT / "Sources/Resources/Sprites"
renders = Path(sys.argv[1])

# The Christmas renders' boxes (900x900 house, 1100x1100 island) that give house.png 816x767 / island.png 746x606.
HOUSE_BOX = (19, 45, 835, 812)
ISLAND_BOX = (179, 251, 925, 857)

meta = json.loads((SPRITES / "world/world.json").read_text())
for name in ("house_newyear", "house_newyear2", "house_newyear3"):
    im = Image.open(renders / f"{name}.png").convert("RGBA").crop(HOUSE_BOX)
    im.save(SPRITES / f"world/{name}.png", optimize=True)
    meta[name] = dict(meta["house"])
    print("world", name, im.size)
im = Image.open(renders / "island_newyear.png").convert("RGBA").crop(ISLAND_BOX)
im.save(SPRITES / "world/island_newyear.png", optimize=True)
island = dict(meta["island"])
island["lights"] = [dict(l, color="Y") for l in island.get("lights", [])]  # gold party bulbs
meta["island_newyear"] = island
(SPRITES / "world/world.json").write_text(json.dumps(meta, indent=1))
print("world island_newyear", im.size)

for path in sorted(p for p in list(renders.glob("pyro_*.png")) + list(renders.glob("gift_*.png")) if "sheet" not in p.stem):
    im = Image.open(path).convert("RGBA")
    l, t, r, b = im.getbbox()
    im = im.crop((max(l - 4, 0), max(t - 4, 0), min(r + 4, im.width), min(b + 4, im.height)))
    if im.height > 320:
        im = im.resize((round(im.width * 320 / im.height), 320), Image.LANCZOS)
    im.save(SPRITES / f"newyear/{path.stem}.png", optimize=True)
    print("prop", path.stem, im.size)
