#!/usr/bin/env python3
"""The Easter costume for the two characters. Both wear bunny ears where the beanie's pompom was and carry a basket
of eggs instead of the shovel (its handle in the fist); he has a spring mint jacket and hat instead of the navy
ones. Same canvas, pivots and joints as the original drawings.

    python3 scripts/make_easter_costume.py  ->  Sources/Resources/Sprites/rig/<style>_<part>_easter.png,
                                                Sources/Resources/Sprites/easter/bunny_ears.png
"""
import colorsys, math
from pathlib import Path
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent / "Sources/Resources/Sprites"
RIG = ROOT / "rig"
INK = (24, 22, 40, 255)
STYLES = {
    "man": dict(clear=[(248, 108, 286, 211), (245, 252, 288, 342), (200, 334, 327, 444)], fist=(266, 231),
                pompom=(53, 24, 31), ears_base=(56, 44), tilt=-0.25),
    "woman": dict(clear=[(254, 112, 288, 207), (250, 252, 292, 346), (206, 340, 331, 449)], fist=(271, 228),
                  pompom=(60, 22, 31), ears_base=(62, 42), tilt=-0.2),
}
MINT_HUE = 158 / 360


def ears():
    """Two tall bunny ears on a little band: white with pink insides, the ink outline. Drawn at 4x."""
    K = 4
    w, h = 70, 74
    img = Image.new("RGBA", (w * K, h * K), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    for cx, lean in ((22, -0.18), (48, 0.14)):
        pts_out, pts_in = [], []
        for k in range(41):
            a = k / 40 * 2 * math.pi
            x, y = math.sin(a) * 11, -math.cos(a) * 30
            x += -y * lean
            pts_out.append(((cx + x) * K, (40 + y) * K))
            pts_in.append(((cx + x * 0.5) * K, (44 + y * 0.72) * K))
        d.polygon(pts_out, fill=(250, 248, 244, 255), outline=INK, width=4 * K)
        d.polygon(pts_in, fill=(246, 168, 192, 255))
    d.rounded_rectangle((8 * K, 64 * K, 62 * K, 72 * K), radius=4 * K, fill=(246, 168, 192, 255), outline=INK, width=3 * K)
    return img.resize((w, h), Image.LANCZOS)


def mint(img, skip=None):
    px = img.load()
    for y in range(img.height):
        for x in range(img.width):
            r, g, b, a = px[x, y]
            if a == 0:
                continue
            h, s, v = colorsys.rgb_to_hsv(r / 255, g / 255, b / 255)
            if 0.52 < h < 0.7 and s > 0.2 and v > 0.25:  # the navy jacket and hat
                nr, ng, nb = colorsys.hsv_to_rgb(MINT_HUE, min(s * 0.9, 0.6), min(v * 1.55 + 0.1, 0.95))
                px[x, y] = (round(nr * 255), round(ng * 255), round(nb * 255), a)


def main():
    e = ears()
    e.save(ROOT / "easter/bunny_ears.png", optimize=True)
    basket = Image.open(ROOT / "easter/basket.png").convert("RGBA")
    for style, s in STYLES.items():
        img = Image.open(RIG / f"{style}_upper.png").convert("RGBA")
        for box in s["clear"]:
            img.paste((0, 0, 0, 0), box)
        if style == "man":
            mint(img)
        cx, cy, r = s["pompom"]  # the pompom off, the ears on
        hole = Image.new("L", img.size, 0)
        ImageDraw.Draw(hole).ellipse((cx - r, cy - r - 6, cx + r, cy + r - 12), fill=255)
        img.paste((0, 0, 0, 0), mask=hole)
        ear = e.resize((int(e.width * 1.25), int(e.height * 1.25)), Image.LANCZOS).rotate(math.degrees(-s["tilt"]), resample=Image.BICUBIC, expand=True)
        bx, by = s["ears_base"]
        img.alpha_composite(ear, (max(int(bx - ear.width / 2), 0), max(int(by - ear.height + 14), 0)))
        # the basket hangs from the fist by its handle
        bw = 120
        b = basket.resize((bw, round(basket.height * bw / basket.width)), Image.LANCZOS)
        fx, fy = s["fist"]
        canvas = Image.new("RGBA", img.size, (0, 0, 0, 0))
        canvas.alpha_composite(b, (int(fx - bw / 2), int(fy - 14)))
        canvas.alpha_composite(img)  # the fist in front of the handle
        # ...but the basket body in front of the coat
        body = b.crop((0, 40, bw, b.height))
        canvas.alpha_composite(body, (int(fx - bw / 2), int(fy - 14 + 40)))
        canvas.save(RIG / f"{style}_upper_easter.png", optimize=True)
        print("wrote", f"{style}_upper_easter.png")
    for part in ("torso", "upperArm", "forearm", "head"):
        img = Image.open(RIG / f"man_{part}.png").convert("RGBA")
        mint(img)
        img.save(RIG / f"man_{part}_easter.png", optimize=True)
        print("wrote", f"man_{part}_easter.png")


if __name__ == "__main__":
    main()
