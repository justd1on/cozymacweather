#!/usr/bin/env python3
"""Brings a theme's Blender renders (assets/blender/<theme>.blend: scenes "House <Theme>", "Island <Theme>" and the
props) into the app. Houses and the island use the Christmas cameras, so they are cut with the same boxes as
house.png / island.png and share their anchors; props (p_<name>.png) are cut tight into Sprites/<theme>/.

    python3 scripts/import_theme_renders.py <theme> <render folder>     e.g.  easter /tmp/renders
"""
import json, sys
from pathlib import Path
from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
SPRITES = ROOT / "Sources/Resources/Sprites"
theme, renders = sys.argv[1], Path(sys.argv[2])
HOUSE_BOX = (19, 45, 835, 812)
ISLAND_BOX = (179, 251, 925, 857)

meta = json.loads((SPRITES / "world/world.json").read_text())
for name in (f"house_{theme}", f"house_{theme}2", f"house_{theme}3"):
    if not (renders / f"{name}.png").exists():
        continue
    im = Image.open(renders / f"{name}.png").convert("RGBA").crop(HOUSE_BOX)
    im.save(SPRITES / f"world/{name}.png", optimize=True)
    meta[name] = dict(meta["house"])
    print("world", name, im.size)
if (renders / f"island_{theme}.png").exists():
    im = Image.open(renders / f"island_{theme}.png").convert("RGBA").crop(ISLAND_BOX)
    im.save(SPRITES / f"world/island_{theme}.png", optimize=True)
    island = dict(meta["island"])
    island["lights"] = []
    meta[f"island_{theme}"] = island
    print("world", f"island_{theme}", im.size)
(SPRITES / "world/world.json").write_text(json.dumps(meta, indent=1))

out = SPRITES / theme
out.mkdir(exist_ok=True)
for path in sorted(renders.glob("p_*.png")):
    im = Image.open(path).convert("RGBA")
    l, t, r, b = im.getbbox()
    im = im.crop((max(l - 4, 0), max(t - 4, 0), min(r + 4, im.width), min(b + 4, im.height)))
    if im.height > 320:
        im = im.resize((round(im.width * 320 / im.height), 320), Image.LANCZOS)
    im.save(out / f"{path.stem[2:]}.png", optimize=True)
    print("prop", path.stem[2:], im.size)
