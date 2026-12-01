#!/usr/bin/env python3
"""The Summer costume: a wide straw sun hat (put on by the app as a layer over the beanie), a coral jacket for him
and a turquoise one for her, no shovel. Same canvas, pivots and joints as the original drawings.

    python3 scripts/make_summer_costume.py -> Sprites/rig/<style>_<part>_summer.png, summer/pom_straw.png
"""
from pathlib import Path
from PIL import Image, ImageDraw
from make_halloween_costume import recolour, navy, pink, FACE
from make_thanksgiving_costume import SHOVEL

ROOT = Path(__file__).resolve().parent.parent / "Sources/Resources/Sprites"
RIG = ROOT / "rig"
INK = (24, 22, 40, 255)
MAN = (navy, 8 / 360, 1.35, 1.7)
WOMAN = (pink, 180 / 360, 0.85, 0.85)


def straw_hat():
    K = 4
    w, h = 120, 62
    img = Image.new("RGBA", (w * K, h * K), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    straw, dark, band = (240, 206, 120, 255), (206, 168, 84, 255), (224, 68, 58, 255)
    d.ellipse((4 * K, 34 * K, 116 * K, 58 * K), fill=straw, outline=INK, width=4 * K)
    d.rounded_rectangle((30 * K, 6 * K, 90 * K, 46 * K), radius=18 * K, fill=straw, outline=INK, width=4 * K)
    d.rectangle((32 * K, 32 * K, 88 * K, 42 * K), fill=band)
    d.line([(32 * K, 32 * K), (88 * K, 32 * K)], fill=INK, width=2 * K)
    for k in range(5):
        d.line([((40 + k * 10) * K, 10 * K), ((38 + k * 10) * K, 30 * K)], fill=dark, width=2 * K)
    d.ellipse((76 * K, 28 * K, 92 * K, 44 * K), fill=(255, 220, 60, 255), outline=INK, width=2 * K)  # a little flower
    return img.resize((w, h), Image.LANCZOS)


def main():
    straw_hat().save(ROOT / "summer/pom_straw.png", optimize=True)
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
        img.save(RIG / f"{style}_upper_summer.png", optimize=True)
    for part in ("torso", "upperArm", "forearm", "head"):
        img = Image.open(RIG / f"man_{part}.png").convert("RGBA"); recolour(img, *MAN)
        img.save(RIG / f"man_{part}_summer.png", optimize=True)
    for part in ("torso", "upperArm", "forearm", "mitten", "head", "scarf"):
        img = Image.open(RIG / f"woman_{part}.png").convert("RGBA"); recolour(img, *WOMAN, face=FACE.get(part), vmin=0.5)
        img.save(RIG / f"woman_{part}_summer.png", optimize=True)
    print("done")


if __name__ == "__main__":
    main()
