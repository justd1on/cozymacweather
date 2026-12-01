#!/usr/bin/env python3
"""The Thanksgiving costume: plain autumn clothes. He wears a brown jacket, she an orange coat; no shovel, a leaf on
the hat where the pompom was. Same canvas, pivots and joints as the original drawings.

    python3 scripts/make_thanksgiving_costume.py -> Sprites/rig/<style>_<part>_thanksgiving.png, thanksgiving/pom_leaf.png
"""
from pathlib import Path
from PIL import Image, ImageDraw
from make_halloween_costume import recolour, navy, pink, FACE

ROOT = Path(__file__).resolve().parent.parent / "Sources/Resources/Sprites"
RIG = ROOT / "rig"
INK = (24, 22, 40, 255)
MAN = (navy, 24 / 360, 0.85, 0.95)       # brown
WOMAN = (pink, 24 / 360, 1.3, 1.05)      # orange
SHOVEL = {
    "man": dict(clear=[(248, 108, 286, 211), (245, 252, 288, 342), (200, 334, 327, 444)], fist=(245, 210, 292, 252), pompom=(53, 24, 31)),
    "woman": dict(clear=[(254, 112, 288, 207), (250, 252, 292, 346), (206, 340, 331, 449)], fist=(242, 206, 296, 251), pompom=(60, 22, 31)),
}


def leaf():
    K = 4
    img = Image.new("RGBA", (56 * K, 56 * K), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    pts = [(28, 4), (36, 16), (48, 14), (44, 26), (54, 34), (40, 38), (36, 50), (28, 42), (20, 50), (16, 38), (2, 34), (12, 26), (8, 14), (20, 16)]
    d.polygon([(x * K, y * K) for x, y in pts], fill=(224, 96, 42, 255), outline=INK, width=4 * K)
    d.line([(28 * K, 12 * K), (28 * K, 54 * K)], fill=INK, width=3 * K)
    return img.resize((56, 56), Image.LANCZOS)


def main():
    lf = leaf()
    lf.save(ROOT / "thanksgiving/pom_leaf.png", optimize=True)
    for style, s in SHOVEL.items():
        img = Image.open(RIG / f"{style}_upper.png").convert("RGBA")
        for box in s["clear"]:
            img.paste((0, 0, 0, 0), box)
        x0, y0, x1, y1 = s["fist"]
        px = img.load()
        mitten = px[x0 + 4, y0 + 20]
        for y in range(y0, y1):  # the handle through the fist: mitten now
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
        img.alpha_composite(lf.resize((44, 44), Image.LANCZOS).rotate(-20, resample=Image.BICUBIC), (cx - 22, cy - 18))
        img.save(RIG / f"{style}_upper_thanksgiving.png", optimize=True)
    for part in ("torso", "upperArm", "forearm", "head"):
        img = Image.open(RIG / f"man_{part}.png").convert("RGBA"); recolour(img, *MAN)
        img.save(RIG / f"man_{part}_thanksgiving.png", optimize=True)
    for part in ("torso", "upperArm", "forearm", "mitten", "head", "scarf"):
        img = Image.open(RIG / f"woman_{part}.png").convert("RGBA"); recolour(img, *WOMAN, face=FACE.get(part), vmin=0.5)
        img.save(RIG / f"woman_{part}_thanksgiving.png", optimize=True)
    print("done")


if __name__ == "__main__":
    main()
