#!/usr/bin/env python3
"""Draws the New Year's Eve props in the same style as the Christmas ones (scripts/make_xmas_props.py): thick dark
ink outline, flat colours, a darker shade on one side and a light highlight on the other, drawn at 4x.

    python3 scripts/make_newyear_props.py   ->  Sources/Resources/Sprites/newyear/*.png
"""
import math
import make_xmas_props as xp
from make_xmas_props import INK, K, LINE, P, poly, ellipse, rect, darker, lighter
from PIL import Image, ImageDraw

xp.OUT = xp.ROOT / "Sources/Resources/Sprites/newyear"
canvas, save = xp.canvas, xp.save

GOLD = (246, 196, 72, 255)
SILVER = (206, 214, 230, 255)
RED = (226, 52, 64, 255)
BOTTLE = (34, 96, 62, 255)
WHITE = (250, 250, 252, 255)


def star_points(cx, cy, R, r, n=5, turn=-math.pi / 2):
    return [(cx + (R if i % 2 == 0 else r) * math.cos(turn + i * math.pi / n),
             cy + (R if i % 2 == 0 else r) * math.sin(turn + i * math.pi / n)) for i in range(2 * n)]


def champagne():
    """A green bottle with gold foil round its neck and a cream label."""
    img, d = canvas(90, 230)
    body = [(22, 226), (22, 120), (28, 100), (38, 86), (38, 34), (52, 34), (52, 86), (62, 100), (68, 120), (68, 226)]
    poly(d, body, BOTTLE)
    d.polygon(P([(22, 222), (22, 120), (28, 100), (38, 86), (38, 40), (44, 40), (44, 88), (36, 104), (32, 124), (32, 222)]),
              fill=darker(BOTTLE, 0.78))
    d.line(P(body + body[:1]), fill=INK, width=LINE, joint="curve")
    poly(d, [(36, 18), (54, 18), (56, 72), (34, 72)], GOLD)                     # foil
    d.polygon(P([(36, 22), (42, 22), (40, 70), (35, 70)]), fill=darker(GOLD, 0.82))
    rect(d, (38, 6, 52, 22), (232, 214, 170, 255), radius=4)                   # cork top
    rect(d, (26, 140, 64, 190), (246, 236, 206, 255), radius=4)                # label
    poly(d, star_points(45, 165, 12, 5), GOLD, line=3 * K)
    d.line(P([(60, 112), (60, 210)]), fill=lighter(BOTTLE, 0.45), width=4 * K)  # highlight
    save(img, "champagne")


def flute(d, x, tilt, fill):
    """One champagne flute (x: foot centre), leaning by `tilt` radians."""
    def rot(px, py):
        dx, dy = px - x, py - 190
        c, s = math.cos(tilt), math.sin(tilt)
        return (x + dx * c - dy * s, 190 + dx * s + dy * c)
    cup = [rot(x - 22, 30), rot(x + 22, 30), rot(x + 16, 104), rot(x + 4, 122), rot(x - 4, 122), rot(x - 16, 104)]
    poly(d, cup, (236, 244, 250, 255))
    wine = [rot(x - 19, 56), rot(x + 19, 56), rot(x + 15, 102), rot(x + 4, 118), rot(x - 4, 118), rot(x - 15, 102)]
    d.polygon(P(wine), fill=fill)
    d.line(P(cup + cup[:1]), fill=INK, width=LINE, joint="curve")
    d.line(P([rot(x, 122), rot(x, 182)]), fill=INK, width=LINE)
    poly(d, [rot(x - 22, 182), rot(x + 22, 182), rot(x + 22, 192), rot(x - 22, 192)], (236, 244, 250, 255), line=5 * K)
    for i, (bx, by) in enumerate([(x - 6, 96), (x + 5, 80), (x - 2, 66), (x + 7, 104)]):
        px, py = rot(bx, by)
        r = 2.5 + (i % 2)
        d.ellipse(((px - r) * K, (py - r) * K, (px + r) * K, (py + r) * K), fill=(255, 255, 240, 230))


def glasses():
    """Two flutes clinking, with a little burst of sparkle where they touch."""
    img, d = canvas(170, 200)
    flute(d, 48, 0.12, GOLD)
    flute(d, 122, -0.12, GOLD)
    for a in range(8):
        ang = a / 8 * math.tau
        d.line(P([(85 + math.cos(ang) * 10, 22 + math.sin(ang) * 10), (85 + math.cos(ang) * 20, 22 + math.sin(ang) * 20)]),
               fill=(255, 220, 90, 255), width=3 * K)
    save(img, "glasses")


def rocket(d, x, y, length, body, tilt=0.0):
    """A firework rocket: striped tube, cone tip and a stick, leaning by `tilt`."""
    def rot(px, py):
        dx, dy = px - x, py - y
        c, s = math.cos(tilt), math.sin(tilt)
        return (x + dx * c - dy * s, y + dx * s + dy * c)
    w = length * 0.22
    d.line(P([rot(x, y + length * 0.55), rot(x, y + length * 1.15)]), fill=(150, 100, 60, 255), width=4 * K)  # stick
    tube = [rot(x - w / 2, y), rot(x + w / 2, y), rot(x + w / 2, y + length * 0.6), rot(x - w / 2, y + length * 0.6)]
    poly(d, tube, body, line=5 * K)
    band = [rot(x - w / 2, y + length * 0.22), rot(x + w / 2, y + length * 0.22), rot(x + w / 2, y + length * 0.34), rot(x - w / 2, y + length * 0.34)]
    d.polygon(P(band), fill=WHITE)
    d.line(P(band + band[:1]), fill=INK, width=3 * K)
    poly(d, [rot(x - w / 2 - 2, y), rot(x, y - length * 0.3), rot(x + w / 2 + 2, y)], GOLD, line=5 * K)


def rocket_box():
    """A cardboard box of fireworks: rockets poking out of the top, a star on the front."""
    img, d = canvas(160, 170)
    for x, length, body, tilt in [(50, 80, RED, -0.25), (80, 96, (70, 120, 230, 255), 0.0), (110, 82, (60, 170, 100, 255), 0.25)]:
        rocket(d, x, 30, length, body, tilt)
    box = (198, 150, 96, 255)
    rect(d, (16, 84, 144, 164), box, radius=5)
    d.rectangle(P([(19, 88), (40, 161)])[0] + P([(19, 88), (40, 161)])[1], fill=darker(box, 0.85))
    rect(d, (16, 84, 144, 164), None, radius=5)
    rect(d, (10, 76, 150, 96), lighter(box, 0.15), radius=4)
    poly(d, star_points(80, 128, 22, 9), GOLD, line=4 * K)
    save(img, "rocket_box")


def single_rocket():
    img, d = canvas(70, 170)
    rocket(d, 35, 40, 100, RED)
    save(img, "rocket")


def balloon(name, color):
    """A shiny party balloon on a curly string tied to a little gold weight (which stands on the surface)."""
    img, d = canvas(110, 260)
    cx, cy, rx, ry = 55, 70, 42, 52
    # string: a gentle S down to the weight
    pts = [(cx + math.sin(t * 5) * 7, cy + ry + 8 + t * (226 - cy - ry - 8)) for t in [i / 30 for i in range(31)]]
    d.line(P(pts), fill=INK, width=3 * K, joint="curve")
    ellipse(d, (cx - rx, cy - ry, cx + rx, cy + ry), color)
    d.chord(((cx - rx + 4) * K, (cy - ry + 4) * K, (cx + rx - 4) * K, (cy + ry - 4) * K), 100, 250, fill=darker(color, 0.82))
    ellipse(d, (cx - rx, cy - ry, cx + rx, cy + ry), None)
    poly(d, [(cx - 8, cy + ry + 10), (cx, cy + ry - 2), (cx + 8, cy + ry + 10)], darker(color, 0.85), line=4 * K)  # knot
    d.ellipse(((cx + 12) * K, (cy - 34) * K, (cx + 24) * K, (cy - 12) * K), fill=(255, 255, 255, 190))          # shine
    d.ellipse(((cx + 8) * K, (cy - 8) * K, (cx + 14) * K, (cy + 2) * K), fill=(255, 255, 255, 120))
    rect(d, (cx - 14, 228, cx + 14, 254), GOLD, radius=5)                                                      # weight
    save(img, name)


def disco_ball():
    """A mirror ball turning on a little stand."""
    img, d = canvas(150, 190)
    cx, cy, r = 75, 70, 58
    ellipse(d, (cx - r, cy - r, cx + r, cy + r), (172, 182, 204, 255))
    mask = Image.new("L", img.size, 0)
    ImageDraw.Draw(mask).ellipse(((cx - r + 4) * K, (cy - r + 4) * K, (cx + r - 4) * K, (cy + r - 4) * K), fill=255)
    tiles = Image.new("RGBA", img.size, (0, 0, 0, 0))
    td = ImageDraw.Draw(tiles)
    rows = 9
    for i in range(rows):
        lat0, lat1 = -math.pi / 2 + i * math.pi / rows, -math.pi / 2 + (i + 1) * math.pi / rows
        y0, y1 = cy + r * math.sin(lat0), cy + r * math.sin(lat1)
        cols = max(int(12 * math.cos((lat0 + lat1) / 2)) + 2, 3)
        for j in range(cols):
            u0, u1 = -1 + 2 * j / cols, -1 + 2 * (j + 1) / cols
            w0, w1 = math.cos(lat0) if abs(lat0) < abs(lat1) else math.cos(lat1), math.cos((lat0 + lat1) / 2)
            x0, x1 = cx + r * u0 * w1, cx + r * u1 * w1
            shade = 150 + int(90 * ((i + j * 3) % 5) / 4)
            bright = (shade, shade + 8, min(shade + 24, 255), 255)
            if (i * 7 + j * 3) % 11 == 0:
                bright = (255, 250, 230, 255)
            td.rectangle((x0 * K + 2, y0 * K + 2, x1 * K - 2, y1 * K - 2), fill=bright)
    img.paste(tiles, mask=mask)
    d = ImageDraw.Draw(img)
    d.ellipse(((cx - r) * K, (cy - r) * K, (cx + r) * K, (cy + r) * K), outline=INK, width=LINE)
    for sx, sy, s in [(cx - 26, cy - 30, 12), (cx + 30, cy + 18, 8)]:  # glints
        d.line(P([(sx - s, sy), (sx + s, sy)]), fill=WHITE, width=3 * K)
        d.line(P([(sx, sy - s), (sx, sy + s)]), fill=WHITE, width=3 * K)
    d.line(P([(cx, cy + r), (cx, 172)]), fill=INK, width=LINE)          # stand
    rect(d, (cx - 30, 168, cx + 30, 184), (70, 64, 90, 255), radius=5)
    save(img, "disco_ball")


def banner():
    """"HAPPY NEW YEAR" bunting: pennants on a cord between two little posts."""
    letters = "HAPPY NEW YEAR"
    w = 30 + len(letters) * 26
    img, d = canvas(w, 160)
    for x in (12, w - 12):
        rect(d, (x - 5, 20, x + 5, 156), (120, 86, 60, 255), radius=3)
    cord = [(12 + (w - 24) * t, 28 + math.sin(t * math.pi) * 22) for t in [i / 40 for i in range(41)]]
    d.line(P(cord), fill=INK, width=4 * K, joint="curve")
    colors = [GOLD, RED, SILVER, (70, 120, 230, 255), (60, 170, 100, 255), (232, 110, 180, 255)]
    font = None
    try:
        from PIL import ImageFont
        font = ImageFont.truetype("/System/Library/Fonts/Supplemental/Arial Black.ttf", 15 * K)
    except Exception:
        pass
    for i, ch in enumerate(letters):
        if ch == " ":
            continue
        t = (i + 0.5) / len(letters)
        x, y = 12 + (w - 24) * t, 28 + math.sin(t * math.pi) * 22
        c = colors[i % len(colors)]
        poly(d, [(x - 12, y), (x + 12, y), (x, y + 40)], c, line=4 * K)
        if font:
            d.text((x * K, (y + 13) * K), ch, font=font, fill=INK, anchor="mm")
    save(img, "banner")


def clock():
    """A round party clock on a little stand, its hands at five to midnight."""
    img, d = canvas(140, 180)
    cx, cy, r = 70, 70, 58
    ellipse(d, (cx - r, cy - r, cx + r, cy + r), GOLD)
    ellipse(d, (cx - r + 10, cy - r + 10, cx + r - 10, cy + r - 10), (252, 248, 236, 255), line=4 * K)
    for i in range(12):
        a = i / 12 * math.tau
        inner = 36 if i % 3 else 32
        d.line(P([(cx + math.sin(a) * inner, cy - math.cos(a) * inner), (cx + math.sin(a) * 42, cy - math.cos(a) * 42)]),
               fill=INK, width=(4 if i % 3 == 0 else 2) * K)
    for a, length, width in [(-0.04, 26, 6), (-0.52, 36, 4)]:  # hour near 12, minute at 55
        d.line(P([(cx, cy), (cx + math.sin(a) * length, cy - math.cos(a) * length)]), fill=INK, width=width * K)
    ellipse(d, (cx - 5, cy - 5, cx + 5, cy + 5), RED, line=2 * K)
    poly(d, [(cx - 26, 172), (cx - 10, cy + r - 4), (cx + 10, cy + r - 4), (cx + 26, 172)], (120, 86, 60, 255), line=5 * K)
    save(img, "clock")


def party_hat():
    """A striped cone hat with a pompom (people wear it at the party; also a palette prop)."""
    img, d = canvas(90, 110)
    cone = [(45, 14), (80, 102), (10, 102)]
    poly(d, cone, (70, 120, 230, 255))
    for i in range(1, 4):  # gold stripes
        t0, t1 = i / 4 - 0.07, i / 4 + 0.03
        a0 = (45 - 35 * t0, 14 + 88 * t0); b0 = (45 + 35 * t0, 14 + 88 * t0)
        a1 = (45 - 35 * t1, 14 + 88 * t1); b1 = (45 + 35 * t1, 14 + 88 * t1)
        d.polygon(P([a0, b0, b1, a1]), fill=GOLD)
    d.line(P(cone + cone[:1]), fill=INK, width=LINE, joint="curve")
    rect(d, (6, 96, 84, 106), WHITE, radius=4)
    ellipse(d, (34, 2, 56, 24), (232, 80, 160, 255), line=4 * K)
    save(img, "party_hat")


def star():
    img, d = canvas(120, 120)
    poly(d, star_points(60, 62, 52, 22), GOLD)
    d.ellipse((44 * K, 36 * K, 56 * K, 48 * K), fill=(255, 255, 255, 170))
    save(img, "star")


def cork():
    img, d = canvas(40, 40)
    rect(d, (8, 8, 32, 32), (226, 200, 150, 255), radius=6, line=4 * K)
    d.line(P([(12, 16), (28, 16)]), fill=darker((226, 200, 150, 255), 0.7), width=2 * K)
    save(img, "cork")


def main():
    champagne()
    glasses()
    rocket_box()
    single_rocket()
    balloon("balloon_gold", GOLD)
    balloon("balloon_silver", SILVER)
    balloon("balloon_red", RED)
    disco_ball()
    banner()
    clock()
    party_hat()
    star()
    cork()
    print("wrote", sorted(p.name for p in xp.OUT.glob("*.png")))


if __name__ == "__main__":
    main()
