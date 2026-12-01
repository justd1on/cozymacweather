#!/usr/bin/env python3
"""The New Year's Eve costume for the two characters' standing figure (rig/<style>_upper.png): the shovel is taken
out of the hand and a glass of champagne put in it (the handle in the fist becomes the glass's stem), and a party
hat sits on the beanie where the pompom was. Same canvas, pivot and joints as the original drawing.

    python3 scripts/make_newyear_costume.py   ->  Sources/Resources/Sprites/rig/<style>_upper_newyear.png
"""
import math
from pathlib import Path
from PIL import Image, ImageDraw

RIG = Path(__file__).resolve().parent.parent / "Sources/Resources/Sprites/rig"
INK = (24, 22, 40, 255)
GLASS = (232, 240, 248, 255)
WINE = (246, 196, 72, 255)

# Per drawing (original pixels): boxes to clear (the stick above and below the fist, the blade), the fist box and the
# stick's x in it, and the pompom (centre, radius) with where the hat stands on the beanie.
STYLES = {
    "man": dict(clear=[(248, 108, 286, 211), (245, 252, 288, 342), (200, 334, 327, 444)], fist=(245, 210, 292, 252), stick=266,
                pompom=(53, 24, 31), hat_base=(52, 46), hat_tilt=-0.32),
    "woman": dict(clear=[(254, 112, 288, 207), (250, 252, 292, 346), (206, 340, 331, 449)], fist=(242, 206, 296, 251), stick=271,
                  pompom=(60, 22, 31), hat_base=(56, 44), hat_tilt=-0.28),
}


def clear(img, box):
    x0, y0, x1, y1 = box
    img.paste((0, 0, 0, 0), (x0, y0, x1, y1))


def flute(d, x, top, fist_top, fist_bottom):
    """A champagne flute held up in the fist: the cup above it, the stem through it, the foot below."""
    cup = [(x - 17, top), (x + 17, top), (x + 11, fist_top - 6), (x + 4, fist_top + 2), (x - 4, fist_top + 2), (x - 11, fist_top - 6)]
    d.polygon(cup, fill=GLASS)
    wine_top = top + 16
    d.polygon([(x - 15, wine_top), (x + 15, wine_top), (x + 10, fist_top - 6), (x + 4, fist_top), (x - 4, fist_top), (x - 10, fist_top - 6)],
              fill=WINE)
    d.line(cup + cup[:1], fill=INK, width=7, joint="curve")
    for bx, by, r in [(x - 5, wine_top + 14, 3), (x + 5, wine_top + 26, 2.5), (x - 1, wine_top + 38, 2)]:
        d.ellipse((bx - r, by - r, bx + r, by + r), fill=(255, 255, 240, 230))
    d.line([(x + 9, top + 6), (x + 6, fist_top - 14)], fill=(255, 255, 255, 200), width=4)  # glint
    # stem below the fist and the foot
    d.line([(x, fist_bottom - 2), (x, fist_bottom + 22)], fill=INK, width=9)
    d.line([(x, fist_bottom - 2), (x, fist_bottom + 22)], fill=GLASS, width=3)
    d.ellipse((x - 16, fist_bottom + 18, x + 16, fist_bottom + 30), fill=GLASS, outline=INK, width=6)


def hat(img, base, tilt):
    """A blue-and-gold striped cone with a pink pompom, standing on the beanie (drawn at 4x, then scaled in)."""
    K = 4
    w, h = 54, 50
    layer = Image.new("RGBA", (w * K, (h + 12) * K), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    cx, by = w / 2, h + 6
    cone = [(cx * K, 8 * K), ((cx + 22) * K, by * K), ((cx - 22) * K, by * K)]
    d.polygon(cone, fill=(70, 120, 230, 255))
    for i in (1, 2, 3):
        t0, t1 = i / 4 - 0.07, i / 4 + 0.04
        def at(t, side):
            return ((cx + side * 22 * t) * K, (8 + (by - 8) * t) * K)
        d.polygon([at(t0, -1), at(t0, 1), at(t1, 1), at(t1, -1)], fill=(246, 196, 72, 255))
    d.line(cone + cone[:1], fill=INK, width=6 * K, joint="curve")
    d.ellipse(((cx - 8) * K, 0, (cx + 8) * K, 16 * K), fill=(232, 80, 160, 255), outline=INK, width=4 * K)
    layer = layer.resize((w, h + 12), Image.LANCZOS).rotate(math.degrees(-tilt), resample=Image.BICUBIC, expand=True)
    x = int(base[0] - layer.width / 2)
    y = int(base[1] - layer.height + 8)
    img.alpha_composite(layer, (max(x, 0), max(y, 0)))


def main():
    for style, s in STYLES.items():
        img = Image.open(RIG / f"{style}_upper.png").convert("RGBA")
        for box in s["clear"]:
            clear(img, box)
        px = img.load()
        x0, y0, x1, y1 = s["fist"]
        for y in range(y0, y1):  # the handle showing through the fist: the glass's stem now
            for x in range(x0, x1):
                r, g, b, a = px[x, y]
                if a > 0 and r > 130 and 70 < g < 150 and b < 100 and r - b > 70:
                    px[x, y] = GLASS
        d = ImageDraw.Draw(img)
        flute(d, s["stick"], 132, y0, y1)
        cx, cy, r = s["pompom"]  # take the pompom off; the hat goes on in its place
        hole = Image.new("L", img.size, 0)
        ImageDraw.Draw(hole).ellipse((cx - r, cy - r - 6, cx + r, cy + r - 12), fill=255)
        img.paste((0, 0, 0, 0), mask=hole)
        hat(img, s["hat_base"], s["hat_tilt"])
        img.save(RIG / f"{style}_upper_newyear.png", optimize=True)
        print("wrote", f"{style}_upper_newyear.png")


if __name__ == "__main__":
    main()
