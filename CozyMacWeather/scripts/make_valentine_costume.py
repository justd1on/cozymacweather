#!/usr/bin/env python3
"""The Valentine's Day costume: dressed for a date. He wears a burgundy coat and hat and brings a red rose (its stem
where the shovel's handle was); she wears a red coat and hat and carries a heart-shaped box of chocolates. A little
red heart sits on the hat where the pompom was. Same canvas, pivots and joints as the original drawings.

    python3 scripts/make_valentine_costume.py  ->  Sources/Resources/Sprites/rig/<style>_<part>_valentine.png,
                                                   Sources/Resources/Sprites/valentine/pom_heart.png
"""
import colorsys, math
from pathlib import Path
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent / "Sources/Resources/Sprites"
RIG = ROOT / "rig"
INK = (24, 22, 40, 255)
STYLES = {
    "man": dict(clear=[(248, 108, 286, 211), (245, 252, 288, 342), (200, 334, 327, 444)], fist=(245, 210, 292, 252), stick=266,
                pompom=(53, 24, 31), base=(53, 30)),
    "woman": dict(clear=[(254, 112, 288, 207), (250, 252, 292, 346), (206, 340, 331, 449)], fist=(242, 206, 296, 251), stick=271,
                  pompom=(60, 22, 31), base=(60, 28)),
}
FACE = {"upper": (80, 112, 200, 177), "head": (70, 92, 190, 170)}


def heart_points(cx, cy, s):
    pts = []
    for k in range(80):
        t = k / 80 * 2 * math.pi
        x = 16 * math.sin(t) ** 3
        y = 13 * math.cos(t) - 5 * math.cos(2 * t) - 2 * math.cos(3 * t) - math.cos(4 * t)
        pts.append((cx + x * s, cy - y * s))
    return pts


def pom_heart():
    K = 4
    img = Image.new("RGBA", (60 * K, 56 * K), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.polygon(heart_points(30 * K, 28 * K, 1.6 * K), fill=(226, 56, 74, 255), outline=INK, width=4 * K)
    d.ellipse((14 * K, 14 * K, 22 * K, 22 * K), fill=(255, 255, 255, 150))
    return img.resize((60, 56), Image.LANCZOS)


def recolour(img, hues, target, sat, val, face=None):
    px = img.load()
    for y in range(img.height):
        for x in range(img.width):
            r, g, b, a = px[x, y]
            if a == 0 or (face and face[0] <= x < face[2] and face[1] <= y < face[3]):
                continue
            h, s, v = colorsys.rgb_to_hsv(r / 255, g / 255, b / 255)
            if hues(h) and s > 0.18 and v > 0.25:
                nr, ng, nb = colorsys.hsv_to_rgb(target, min(s * sat, 0.95), min(v * val, 0.97))
                px[x, y] = (round(nr * 255), round(ng * 255), round(nb * 255), a)


def navy(h): return 0.52 < h < 0.7
def pink(h): return h > 0.8 or h < 0.02


def rose(img, x, top, fist_top, fist_bottom):
    d = ImageDraw.Draw(img)
    d.line([(x, fist_bottom - 4), (x - 3, fist_bottom + 40)], fill=INK, width=9)
    d.line([(x, fist_bottom - 4), (x - 3, fist_bottom + 40)], fill=(70, 140, 70, 255), width=4)
    d.line([(x, top + 30), (x, fist_top + 4)], fill=INK, width=9)
    d.line([(x, top + 30), (x, fist_top + 4)], fill=(70, 140, 70, 255), width=4)
    d.ellipse((x - 4, top + 52, x + 22, top + 66), fill=(80, 150, 70, 255), outline=INK, width=4)  # a leaf
    cx, cy = x, top + 16
    d.ellipse((cx - 22, cy - 18, cx + 22, cy + 22), fill=(214, 40, 60, 255), outline=INK, width=6)
    d.arc((cx - 13, cy - 10, cx + 13, cy + 14), 200, 520, fill=(150, 20, 40, 255), width=4)
    d.arc((cx - 6, cy - 4, cx + 6, cy + 8), 0, 300, fill=(150, 20, 40, 255), width=3)
    d.polygon([(cx - 14, cy + 18), (cx, cy + 30), (cx + 14, cy + 18)], fill=(80, 150, 70, 255), outline=INK)


def main():
    h = pom_heart()
    h.save(ROOT / "valentine/pom_heart.png", optimize=True)
    box = Image.open(ROOT / "valentine/chocolates.png").convert("RGBA")
    for style, s in STYLES.items():
        img = Image.open(RIG / f"{style}_upper.png").convert("RGBA")
        for b in s["clear"]:
            img.paste((0, 0, 0, 0), b)
        if style == "man":
            recolour(img, navy, 348 / 360, 1.1, 0.95)
        else:
            recolour(img, pink, 352 / 360, 1.35, 0.92, FACE["upper"])
        x0, y0, x1, y1 = s["fist"]
        px = img.load()
        for y in range(y0, y1):  # the handle through the fist: a stem now (his) / mitten (hers)
            for x in range(x0, x1):
                r, g, b, a = px[x, y]
                if a > 0 and r > 130 and 70 < g < 150 and b < 100 and r - b > 70:
                    px[x, y] = (70, 140, 70, 255) if style == "man" else px[x0 + 2, y]
        cx, cy, rr = s["pompom"]
        hole = Image.new("L", img.size, 0)
        ImageDraw.Draw(hole).ellipse((cx - rr - 4, cy - rr - 10, cx + rr + 4, cy + rr - 12), fill=255)
        img.paste((0, 0, 0, 0), mask=hole)
        hh = h.resize((46, 43), Image.LANCZOS)
        img.alpha_composite(hh, (int(cx - 23), int(cy - 12)))
        if style == "man":
            rose(img, s["stick"], 100, y0, y1)
        else:
            bw = 96
            b = box.resize((bw, round(box.height * bw / box.width)), Image.LANCZOS)
            canvas = Image.new("RGBA", img.size, (0, 0, 0, 0))
            canvas.alpha_composite(img)
            canvas.alpha_composite(b, (int(s["stick"] - bw / 2), int(y1 - b.height * 0.55)))
            img = canvas
        img.save(RIG / f"{style}_upper_valentine.png", optimize=True)
        print("wrote", f"{style}_upper_valentine.png")
    for part in ("torso", "upperArm", "forearm", "head"):
        img = Image.open(RIG / f"man_{part}.png").convert("RGBA")
        recolour(img, navy, 348 / 360, 1.1, 0.95)
        img.save(RIG / f"man_{part}_valentine.png", optimize=True)
    for part in ("torso", "upperArm", "forearm", "mitten", "head", "scarf"):
        img = Image.open(RIG / f"woman_{part}.png").convert("RGBA")
        recolour(img, pink, 352 / 360, 1.35, 0.92, FACE.get(part))
        img.save(RIG / f"woman_{part}_valentine.png", optimize=True)
    print("parts done")


if __name__ == "__main__":
    main()
