#!/usr/bin/env python3
"""Draws the Christmas props in the design sheets' style: thick dark ink outline, flat colours, a darker shade on one
side and a light highlight on the other. Drawn at 4x and scaled down for smooth edges.

    python3 scripts/make_xmas_props.py   ->  Sources/Resources/Sprites/xmas/*.png
"""
import math
from pathlib import Path
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "Sources/Resources/Sprites/xmas"
INK = (24, 22, 40, 255)
K = 4            # supersampling
LINE = 7 * K     # outline width in final px * K (the design's line at the sprites' scale)


def canvas(w, h):
    img = Image.new("RGBA", (w * K, h * K), (0, 0, 0, 0))
    return img, ImageDraw.Draw(img)


def P(points):
    return [(x * K, y * K) for x, y in points]


def poly(d, pts, fill, line=LINE):
    d.polygon(P(pts), fill=fill)
    d.line(P(pts + pts[:1]), fill=INK, width=line, joint="curve")
    for x, y in P(pts):
        d.ellipse((x - line / 2, y - line / 2, x + line / 2, y + line / 2), fill=INK)


def ellipse(d, box, fill, line=LINE):
    x0, y0, x1, y1 = (v * K for v in box)
    d.ellipse((x0, y0, x1, y1), fill=fill, outline=INK, width=line)


def rect(d, box, fill, radius=4, line=LINE):
    x0, y0, x1, y1 = (v * K for v in box)
    d.rounded_rectangle((x0, y0, x1, y1), radius=radius * K, fill=fill, outline=INK, width=line)


def save(img, name):
    OUT.mkdir(parents=True, exist_ok=True)
    w, h = img.size
    img.resize((w // K, h // K), Image.LANCZOS).save(OUT / f"{name}.png", optimize=True)


def darker(c, k=0.75):
    return tuple(int(v * k) for v in c[:3]) + (255,)


def lighter(c, k=0.35):
    return tuple(int(v + (255 - v) * k) for v in c[:3]) + (255,)


def gift(name, box, ribbon):
    img, d = canvas(150, 150)
    # box body and lid
    rect(d, (14, 58, 136, 142), box, radius=6)
    d.rectangle(P([(17, 62), (40, 139)])[0] + P([(17, 62), (40, 139)])[1], fill=darker(box, 0.85))
    rect(d, (14, 58, 136, 142), None, radius=6)
    rect(d, (6, 44, 144, 72), lighter(box, 0.12), radius=6)
    # ribbon
    rect(d, (64, 44, 86, 142), ribbon, radius=2)
    rect(d, (6, 44, 144, 72), None, radius=6)
    # bow
    poly(d, [(75, 46), (40, 18), (30, 34), (44, 46)], ribbon)
    poly(d, [(75, 46), (110, 18), (120, 34), (106, 46)], ribbon)
    ellipse(d, (64, 34, 86, 54), darker(ribbon, 0.85))
    save(img, name)


def tree():
    img, d = canvas(230, 330)
    rect(d, (100, 268, 130, 312), (122, 72, 46, 255), radius=3)               # trunk
    green, shade = (52, 140, 82, 255), (36, 106, 64, 255)
    tiers = [(115, 40, 60, 120), (115, 90, 82, 190), (115, 150, 104, 270)]    # apex x, apex y, half width, base y
    for ax, ay, half, by in reversed(tiers):
        pts = [(ax, ay), (ax + half, by - 6), (ax + half * 0.55, by + 4), (ax, by - 2), (ax - half * 0.55, by + 4), (ax - half, by - 6)]
        d.polygon(P(pts), fill=green)
        d.polygon(P([(ax, ay), (ax - half, by - 6), (ax - half * 0.55, by + 4), (ax, by - 2)]), fill=shade)
        d.line(P(pts + pts[:1]), fill=INK, width=LINE, joint="curve")
        # snow on the tier's edge
        d.line(P([(ax - half + 6, by - 8), (ax - half * 0.55, by + 1), (ax, by - 5), (ax + half * 0.55, by + 1), (ax + half - 6, by - 8)]),
               fill=(245, 248, 255, 255), width=5 * K, joint="curve")
    # garland of lights
    colours = [(255, 80, 70, 255), (255, 214, 80, 255), (90, 160, 255, 255), (255, 150, 60, 255)]
    for row, (y0, y1, x0, x1) in enumerate([(78, 104, 80, 152), (138, 168, 64, 170), (200, 236, 48, 186)]):
        d.line(P([(x0, y0), ((x0 + x1) / 2, (y0 + y1) / 2 + 10), (x1, y1)]), fill=INK, width=2 * K, joint="curve")
        for i in range(5):
            t = (i + 0.5) / 5
            x = x0 + (x1 - x0) * t
            y = y0 + (y1 - y0) * t + math.sin(t * math.pi) * 9
            c = colours[(i + row) % 4]
            ellipse(d, (x - 5, y - 4, x + 5, y + 7), c, line=3 * K)
    # baubles
    for x, y, c in [(100, 122, (230, 50, 60, 255)), (140, 182, (240, 190, 60, 255)), (84, 214, (70, 120, 230, 255)),
                    (150, 246, (230, 50, 60, 255)), (118, 160, (70, 120, 230, 255)), (70, 252, (240, 190, 60, 255))]:
        ellipse(d, (x - 9, y - 9, x + 9, y + 9), c, line=4 * K)
        ellipse(d, (x - 5, y - 5, x - 1, y - 1), (255, 255, 255, 200), line=0)
    # star
    cx, cy, R, r = 115, 32, 26, 11
    star = [(cx + (R if i % 2 == 0 else r) * math.cos(-math.pi / 2 + i * math.pi / 5),
             cy + (R if i % 2 == 0 else r) * math.sin(-math.pi / 2 + i * math.pi / 5)) for i in range(10)]
    poly(d, star, (255, 214, 72, 255), line=5 * K)
    save(img, "tree_decorated")


def candy_cane():
    img, d = canvas(90, 210)
    path = [(30, 196), (30, 58)]
    # the hook: an arc
    arc = [(30 + 22 - 22 * math.cos(a), 58 - 22 * math.sin(a)) for a in [i * math.pi / 12 for i in range(13)]]
    pts = path + arc[1:]
    for x, y in (pts[0], pts[-1]):  # rounded ends
        d.ellipse(((x - 12) * K, (y - 12) * K, (x + 12) * K, (y + 12) * K), fill=INK)
    d.line(P(pts), fill=INK, width=24 * K, joint="curve")
    d.line(P(pts), fill=(250, 250, 252, 255), width=14 * K, joint="curve")
    for x, y in (pts[0], pts[-1]):
        d.ellipse(((x - 7) * K, (y - 7) * K, (x + 7) * K, (y + 7) * K), fill=(250, 250, 252, 255))
    # red stripes
    for i in range(len(pts) - 1):
        (x0, y0), (x1, y1) = pts[i], pts[i + 1]
        seg = math.hypot(x1 - x0, y1 - y0)
        n = max(int(seg / 16), 1)
        for j in range(n):
            t = (j + 0.5) / n
            x, y = x0 + (x1 - x0) * t, y0 + (y1 - y0) * t
            if (i + j) % 2 == 0:
                d.line(P([(x - 7, y + 5), (x + 7, y - 5)]), fill=(220, 40, 52, 255), width=5 * K)
    save(img, "candy_cane")


def wreath():
    img, d = canvas(180, 190)
    cx, cy = 90, 92
    ellipse(d, (14, 16, 166, 168), (46, 130, 74, 255))
    ellipse(d, (54, 56, 126, 128), (0, 0, 0, 0))
    d.ellipse(((54 + 4) * K, (56 + 4) * K, (126 - 4) * K, (128 - 4) * K), fill=(0, 0, 0, 0))
    hole = Image.new("L", img.size, 0)
    ImageDraw.Draw(hole).ellipse((58 * K, 60 * K, 122 * K, 124 * K), fill=255)
    img.paste((0, 0, 0, 0), mask=hole)
    d = ImageDraw.Draw(img)
    d.ellipse((54 * K, 56 * K, 126 * K, 128 * K), outline=INK, width=LINE)
    for i in range(14):  # leaves
        a = i / 14 * math.tau
        x, y = cx + math.cos(a) * 54, cy + math.sin(a) * 54
        d.line(P([(x - 9 * math.sin(a), y + 9 * math.cos(a)), (x + 9 * math.sin(a), y - 9 * math.cos(a))]),
               fill=(30, 100, 56, 255), width=4 * K)
    for i in range(7):  # berries
        a = i / 7 * math.tau + 0.3
        x, y = cx + math.cos(a) * 60, cy + math.sin(a) * 60
        ellipse(d, (x - 7, y - 7, x + 7, y + 7), (225, 44, 56, 255), line=3 * K)
    # bow at the bottom
    red = (220, 44, 56, 255)
    poly(d, [(cx, 158), (cx - 26, 182), (cx - 8, 184)], red, line=5 * K)
    poly(d, [(cx, 158), (cx + 26, 182), (cx + 8, 184)], red, line=5 * K)
    poly(d, [(cx, 160), (cx - 36, 140), (cx - 38, 168)], red, line=5 * K)
    poly(d, [(cx, 160), (cx + 36, 140), (cx + 38, 168)], red, line=5 * K)
    ellipse(d, (cx - 11, 150, cx + 11, 170), darker(red, 0.85), line=5 * K)
    save(img, "wreath")


def gingerbread():
    img, d = canvas(140, 170)
    brown = (196, 120, 64, 255)
    body = [(70, 64), (104, 76), (130, 70), (134, 94), (104, 100), (108, 128), (122, 158), (96, 164), (70, 134),
            (44, 164), (18, 158), (32, 128), (36, 100), (6, 94), (10, 70), (36, 76)]
    poly(d, body, brown)
    ellipse(d, (40, 6, 100, 68), brown)
    d.polygon(P([(36, 76), (70, 64), (104, 76), (104, 100), (70, 104), (36, 100)]), fill=brown)
    for line_pts in ([(14, 82), (28, 86)], [(112, 86), (126, 82)], [(26, 150), (40, 146)], [(100, 146), (114, 150)]):
        d.line(P(line_pts), fill=(255, 255, 255, 255), width=4 * K)  # icing
    for y in (86, 106, 124):
        ellipse(d, (65, y - 5, 75, y + 5), (230, 50, 60, 255), line=3 * K)
    for x in (58, 82):
        ellipse(d, (x - 4, 30, x + 4, 38), INK, line=0)
    d.arc((56 * K, 38 * K, 84 * K, 56 * K), 20, 160, fill=INK, width=3 * K)
    save(img, "gingerbread")


def stocking():
    img, d = canvas(120, 170)
    red = (214, 44, 52, 255)
    leg = [(26, 34), (82, 34), (84, 112), (108, 128), (110, 150), (88, 162), (40, 150), (28, 120)]
    poly(d, leg, red)
    d.polygon(P([(26, 34), (44, 34), (44, 140), (40, 150), (28, 120)]), fill=darker(red, 0.82))
    d.line(P(leg + leg[:1]), fill=INK, width=LINE, joint="curve")
    rect(d, (16, 12, 92, 44), (246, 248, 252, 255), radius=10)  # white cuff
    d.line(P([(84, 132), (104, 140)]), fill=(255, 255, 255, 255), width=4 * K)
    ellipse(d, (60, 4, 74, 18), (240, 196, 70, 255), line=3 * K)  # hanging loop
    save(img, "stocking")


def snowplow():
    """The little yellow snowplow the app always had (same shapes as its old shader drawing): yellow body and cab,
    a window, an orange blade on a grey arm, dark wheels and a beacon (two frames: lit and dim)."""
    S = 3  # pixels per point; the plow is 72 x 40 points, origin at its centre, y up
    def box(d, cx, cy, hx, hy, r, fill):
        x0, y0 = (36 + cx - hx) * S * K, (20 - (cy + hy)) * S * K
        x1, y1 = (36 + cx + hx) * S * K, (20 - (cy - hy)) * S * K
        d.rounded_rectangle((x0, y0, x1, y1), radius=r * S * K, fill=fill)
    def disc(d, cx, cy, r, fill):
        d.ellipse(((36 + cx - r) * S * K, (20 - cy - r) * S * K, (36 + cx + r) * S * K, (20 - cy + r) * S * K), fill=fill)
    yellow, trim = (250, 189, 26, 255), (175, 132, 18, 255)
    for frame, beacon in ((0, (255, 153, 26, 255)), (1, (153, 64, 0, 255))):
        img = Image.new("RGBA", (72 * S * K, 40 * S * K), (0, 0, 0, 0))
        d = ImageDraw.Draw(img)
        box(d, -4, -3, 23, 8.5, 3, trim); box(d, -4, -3, 22, 7.5, 2.5, yellow)
        box(d, -13, 8, 9.5, 8.5, 2.5, trim); box(d, -13, 8, 8.5, 7.5, 2, yellow)
        box(d, -11, 9, 5, 4.5, 1.5, (178, 217, 247, 255))
        disc(d, -13, 17.3, 2.6, beacon)
        box(d, 22, -7, 3, 2.5, 0, (115, 120, 128, 255))
        # The blade's flat bottom sits a little above the wheels' lowest point: the app sets the plow that much into
        # the ground, so the round wheels visibly touch it (only a hairline of a wheel's bottom shows at this size)
        # and the blade rests right on it.
        box(d, 30, -7, 4, 11, 1.5, (242, 107, 20, 255))
        box(d, 30, -7, 4, 1.2, 0, (40, 40, 40, 220))
        for wx in (-20, 10):
            disc(d, wx, -13, 6.5, (31, 31, 31, 255)); disc(d, wx, -13, 2.5, (140, 140, 140, 255))
        save(img, f"snowplow_{frame}")


def speech(name, dots):
    """A little speech bubble with a tail at the bottom left; `dots` of the three are dark (they take turns)."""
    img, d = canvas(120, 90)
    rect(d, (8, 8, 112, 64), (255, 255, 255, 255), radius=24, line=6 * K)
    poly(d, [(30, 58), (22, 84), (50, 60)], (255, 255, 255, 255), line=6 * K)
    d.rectangle((26 * K, 54 * K, 52 * K, 62 * K), fill=(255, 255, 255, 255))
    for i in range(3):
        x = 38 + i * 22
        c = INK if i < dots else (170, 170, 186, 255)
        d.ellipse(((x - 6) * K, (36 - 6) * K, (x + 6) * K, (36 + 6) * K), fill=c)
    save(img, name)


def main():
    for n in (1, 2, 3):
        speech(f"speech_{n}", n)
    # (the snowplow is drawn by the app now, as vectors: `CozyMacWeather --export-plow Sources/Resources/Sprites/xmas`)
    tree()
    gift("gift_red", (214, 48, 58, 255), (250, 210, 80, 255))
    gift("gift_green", (52, 150, 86, 255), (240, 60, 66, 255))
    gift("gift_blue", (64, 112, 214, 255), (246, 246, 252, 255))
    candy_cane()
    wreath()
    gingerbread()
    stocking()
    print("wrote", sorted(p.name for p in OUT.glob("*.png")))


if __name__ == "__main__":
    main()
