#!/usr/bin/env python3
"""The Halloween costumes. She's a witch: a purple coat, a tall pointed hat over her beanie and a broom (the shovel's
handle becomes the broomstick, with bristles where the blade was). He's a vampire: a black-purple coat (the red scarf
for a collar), a little bat perched on his hat where the pompom was, and a pumpkin bucket for trick-or-treat in his
fist. Same canvas, pivots and joints as the original drawings.

    python3 scripts/make_halloween_costume.py -> Sprites/rig/<style>_<part>_halloween.png, halloween/pom_bat.png, pom_witch.png
"""
import colorsys, math
from pathlib import Path
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent / "Sources/Resources/Sprites"
RIG = ROOT / "rig"
INK = (24, 22, 40, 255)
FACE = {"upper": (80, 112, 200, 177), "head": (70, 92, 190, 170)}
STYLES = {
    "man": dict(clear=[(248, 108, 286, 211), (245, 252, 288, 342), (200, 334, 327, 444)], fist=(245, 210, 292, 252), stick=266,
                pompom=(53, 24, 31)),
    "woman": dict(clear=[(206, 340, 331, 449)], fist=(242, 206, 296, 251), stick=271, pompom=(60, 22, 31)),
}


def recolour(img, hues, target, sat, val, face=None, vmin=0.25):
    px = img.load()
    for y in range(img.height):
        for x in range(img.width):
            r, g, b, a = px[x, y]
            if a == 0 or (face and face[0] <= x < face[2] and face[1] <= y < face[3]):
                continue
            h, s, v = colorsys.rgb_to_hsv(r / 255, g / 255, b / 255)
            if hues(h) and s > 0.18 and v > vmin:
                nr, ng, nb = colorsys.hsv_to_rgb(target, min(s * sat, 0.95), min(v * val, 0.97))
                px[x, y] = (round(nr * 255), round(ng * 255), round(nb * 255), a)


def navy(h): return 0.52 < h < 0.7
def pink(h): return h > 0.8 or h < 0.02
VAMPIRE = (navy, 272 / 360, 0.7, 0.55)
WITCH = (pink, 275 / 360, 1.0, 0.8)


def witch_hat():
    """A tall crooked pointed hat with a wide brim and an orange band (drawn at 4x)."""
    K = 4
    w, h = 90, 96
    img = Image.new("RGBA", (w * K, h * K), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    dark, band = (52, 34, 78, 255), (242, 134, 42, 255)
    cone = [(28 * K, 78 * K), (62 * K, 78 * K), (52 * K, 30 * K), (70 * K, 6 * K), (44 * K, 26 * K)]
    d.polygon(cone, fill=dark, outline=INK, width=4 * K)
    d.polygon([(29 * K, 72 * K), (61 * K, 72 * K), (59 * K, 63 * K), (32 * K, 63 * K)], fill=band, outline=INK, width=3 * K)
    d.ellipse((4 * K, 72 * K, 86 * K, 90 * K), fill=dark, outline=INK, width=4 * K)
    d.polygon(cone[:2] + [(52 * K, 70 * K)], fill=dark)
    d.rectangle((28 * K + 8, 74 * K, 62 * K - 8, 78 * K), fill=dark)
    return img.resize((w, h), Image.LANCZOS)


def bat():
    b = Image.open(ROOT / "halloween/bat_down.png").convert("RGBA")
    return b.resize((70, round(b.height * 70 / b.width)), Image.LANCZOS)


def bucket():
    """The trick-or-treat pumpkin bucket hanging from a black handle."""
    p = Image.open(ROOT / "halloween/pumpkin_cute.png").convert("RGBA")
    p = p.resize((92, round(p.height * 92 / p.width)), Image.LANCZOS)
    img = Image.new("RGBA", (92, p.height + 30), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.arc((10, 2, 82, 70), 180, 360, fill=INK, width=6)
    img.alpha_composite(p, (0, 30))
    return img


def main():
    hat, b = witch_hat(), bat()
    hat.save(ROOT / "halloween/pom_witch.png", optimize=True)
    b.save(ROOT / "halloween/pom_bat.png", optimize=True)
    for style, s in STYLES.items():
        img = Image.open(RIG / f"{style}_upper.png").convert("RGBA")
        for box in s["clear"]:
            img.paste((0, 0, 0, 0), box)
        if style == "man":
            recolour(img, *VAMPIRE)
        else:
            recolour(img, *WITCH, face=FACE["upper"], vmin=0.5)
        cx, cy, r = s["pompom"]
        hole = Image.new("L", img.size, 0)
        ImageDraw.Draw(hole).ellipse((cx - r - 4, cy - r - 10, cx + r + 4, cy + r - 12), fill=255)
        img.paste((0, 0, 0, 0), mask=hole)
        d = ImageDraw.Draw(img)
        if style == "woman":
            # bristles where the blade was: a fan of straw bound to the stick
            x, top = s["stick"], 336
            straw = [(x - 30, top + 72), (x + 30, top + 72), (x + 9, top), (x - 9, top)]
            d.polygon(straw, fill=(232, 194, 90, 255), outline=INK, width=5)
            for k in range(-3, 4):
                d.line([(x + k * 3, top + 8), (x + k * 8, top + 70)], fill=(190, 150, 60, 255), width=2)
            d.rectangle((x - 11, top - 2, x + 11, top + 10), fill=(242, 134, 42, 255), outline=INK, width=4)
            # (the hat is too tall for this canvas: the app puts it on her head as a layer of its own)
        else:
            img.alpha_composite(b.resize((84, round(b.height * 84 / b.width)), Image.LANCZOS), (cx - 42, max(cy - 26, 0)))
            bk = bucket()
            fx0, fy0, fx1, fy1 = s["fist"]
            canvas = Image.new("RGBA", img.size, (0, 0, 0, 0))
            canvas.alpha_composite(bk, (s["stick"] - bk.width // 2, fy0 + 10))
            canvas.alpha_composite(img)
            img = canvas
            px = img.load()
            for y in range(fy0, fy1):  # the handle through the fist: the bucket's handle now (dark)
                for x in range(fx0, fx1):
                    r_, g_, b_, a_ = px[x, y]
                    if a_ > 0 and r_ > 130 and 70 < g_ < 150 and b_ < 100 and r_ - b_ > 70:
                        px[x, y] = INK
        img.save(RIG / f"{style}_upper_halloween.png", optimize=True)
        print("wrote", f"{style}_upper_halloween.png")
    for part in ("torso", "upperArm", "forearm", "head"):
        img = Image.open(RIG / f"man_{part}.png").convert("RGBA")
        recolour(img, *VAMPIRE)
        img.save(RIG / f"man_{part}_halloween.png", optimize=True)
    for part in ("torso", "upperArm", "forearm", "mitten", "head", "scarf"):
        img = Image.open(RIG / f"woman_{part}.png").convert("RGBA")
        recolour(img, *WITCH, face=FACE.get(part), vmin=0.5)
        img.save(RIG / f"woman_{part}_halloween.png", optimize=True)
    print("parts done")


if __name__ == "__main__":
    main()
