#!/usr/bin/env python3
"""The St. Patrick's Day costume: dressed in green (a green jacket for him, a green coat for her), no shovel, and a
shamrock on the hat where the pompom was. Same canvas, pivots and joints as the original drawings.

    python3 scripts/make_stpatrick_costume.py -> Sprites/rig/<style>_<part>_stpatrick.png, stpatrick/pom_clover.png
"""
import math
from pathlib import Path
from PIL import Image, ImageDraw
from make_halloween_costume import recolour, navy, pink, FACE
from make_thanksgiving_costume import SHOVEL

ROOT = Path(__file__).resolve().parent.parent / "Sources/Resources/Sprites"
RIG = ROOT / "rig"
INK = (24, 22, 40, 255)
MAN = (navy, 135 / 360, 0.95, 1.2)
WOMAN = (pink, 128 / 360, 1.0, 0.85)


def heart(cx, cy, s, angle):
    pts = []
    for k in range(60):
        t = k / 60 * 2 * math.pi
        x = 16 * math.sin(t) ** 3
        y = -(13 * math.cos(t) - 5 * math.cos(2 * t) - 2 * math.cos(3 * t) - math.cos(4 * t))
        ca, sa = math.cos(angle), math.sin(angle)
        pts.append((cx + (x * ca - y * sa) * s, cy + (x * sa + y * ca) * s))
    return pts


def clover():
    K = 4
    img = Image.new("RGBA", (60 * K, 60 * K), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.line([(30 * K, 32 * K), (34 * K, 50 * K)], fill=INK, width=7 * K)
    d.line([(30 * K, 32 * K), (34 * K, 50 * K)], fill=(60, 150, 70, 255), width=3 * K)
    for k in range(3):  # each heart's tip at the middle, lobes outwards
        a = -math.pi / 2 + k * 2 * math.pi / 3
        cx, cy = 30 + math.cos(a) * 12, 28 + math.sin(a) * 12
        d.polygon([(x * K, y * K) for x, y in heart(cx, cy, 0.8, a + math.pi / 2)], fill=(70, 170, 80, 255), outline=INK, width=3 * K)
    return img.resize((60, 60), Image.LANCZOS)


def main():
    cl = clover()
    cl.save(ROOT / "stpatrick/pom_clover.png", optimize=True)
    for style, s in SHOVEL.items():
        img = Image.open(RIG / f"{style}_upper.png").convert("RGBA")
        for box in s["clear"]:
            img.paste((0, 0, 0, 0), box)
        x0, y0, x1, y1 = s["fist"]
        px = img.load()
        mitten = px[x0 + 4, y0 + 20]
        for y in range(y0, y1):
            for x in range(x0, x1):
                r, g, b, a = px[x, y]
                if a > 0 and r > 130 and 70 < g < 150 and b < 100 and r - b > 70:
                    px[x, y] = mitten
        if style == "man":
            recolour(img, *MAN)
        else:
            recolour(img, *WOMAN, face=FACE["upper"], vmin=0.5)
        cx, cy, r = s["pompom"]
        hole = Image.new("L", img.size, 0)
        ImageDraw.Draw(hole).ellipse((cx - r - 4, cy - r - 10, cx + r + 4, cy + r - 12), fill=255)
        img.paste((0, 0, 0, 0), mask=hole)
        img.alpha_composite(cl.resize((48, 48), Image.LANCZOS).rotate(-15, resample=Image.BICUBIC), (cx - 24, cy - 22))
        img.save(RIG / f"{style}_upper_stpatrick.png", optimize=True)
    for part in ("torso", "upperArm", "forearm", "head"):
        img = Image.open(RIG / f"man_{part}.png").convert("RGBA"); recolour(img, *MAN)
        img.save(RIG / f"man_{part}_stpatrick.png", optimize=True)
    for part in ("torso", "upperArm", "forearm", "mitten", "head", "scarf"):
        img = Image.open(RIG / f"woman_{part}.png").convert("RGBA"); recolour(img, *WOMAN, face=FACE.get(part), vmin=0.5)
        img.save(RIG / f"woman_{part}_stpatrick.png", optimize=True)
    print("done")


if __name__ == "__main__":
    main()
