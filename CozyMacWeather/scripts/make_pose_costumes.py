#!/usr/bin/env python3
"""The theme costumes on the characters' whole drawings too — angry, stumbling, falling, lying — so someone knocked
over doesn't turn back into a Christmas shoveller. Per costume: the clothes recoloured as in its standing figure,
the pompom swapped for the costume's hat (party cone, bunny ears, heart), and no snow: he lies on the falling drawing
(as she does) instead of in a snowdrift, and the heap of snow by her stumbling feet is gone.

    python3 scripts/make_pose_costumes.py  ->  Sources/Resources/Sprites/rig/poses/<style>_<pose>_<costume>.png
                                               + rig/poses/poses.json (size and anchor where they differ)
"""
import colorsys, json, math, sys
from pathlib import Path
from PIL import Image, ImageDraw

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from make_newyear_costume import hat as party_hat  # noqa: E402
from make_easter_costume import ears as bunny_ears  # noqa: E402
from make_valentine_costume import pom_heart  # noqa: E402

ROOT = HERE.parent / "Sources/Resources/Sprites"
OUT = ROOT / "rig/poses"
SRC = ROOT / "interactions_splats"

# The drawings each pose uses, the pompom (centre x, y, radius) and the hat's middle (the way the hat points).
POSES = {
    "man": {
        "angry": ("man_angry", (53, 32, 17), (75, 56)),
        "stumble": ("man_stumble", (40, 15, 16), (70, 36)),
        "fall": ("man_fall", (187, 50, 16), (160, 76)),
        "lying": ("man_fall", (187, 50, 16), (160, 76)),  # not in the snowdrift: the falling drawing, on the ground
    },
    "woman": {
        "angry": ("woman_angry", (73, 30, 16), (90, 56)),
        "stumble": ("woman_stumble", (113, 12, 15), (118, 42)),
        "fall": ("woman_fall", (75, 57, 13), (95, 90)),
        "lying": ("woman_fall", (75, 57, 13), (95, 90)),
    },
}
SKIN = (253, 186, 150)
# Her face in each drawing (cheeks and mouth are pink too, and stay so).
FACES = {"woman_angry": (55, 62, 140, 118), "woman_stumble": (95, 58, 162, 112), "woman_fall": (55, 95, 122, 142)}


def near_skin(px, w, h, x, y, r=3):
    for dy in range(-r, r + 1):
        for dx in range(-r, r + 1):
            xx, yy = x + dx, y + dy
            if 0 <= xx < w and 0 <= yy < h:
                p = px[xx, yy]
                if p[3] > 200 and abs(p[0] - SKIN[0]) < 18 and abs(p[1] - SKIN[1]) < 28 and abs(p[2] - SKIN[2]) < 30:
                    return True
    return False


def recolour(img, hues, target, sat, val, keep_cheeks, face=None):
    src = img.copy().load()
    px = img.load()
    for y in range(img.height):
        for x in range(img.width):
            r, g, b, a = src[x, y]
            if a == 0:
                continue
            h, s, v = colorsys.rgb_to_hsv(r / 255, g / 255, b / 255)
            if hues(h) and s > 0.18 and v > 0.5 if keep_cheeks else hues(h) and s > 0.18 and v > 0.25:
                if face and face[0] <= x < face[2] and face[1] <= y < face[3] and near_skin(src, img.width, img.height, x, y, 5):
                    continue  # a rosy cheek, not the coat
                nr, ng, nb = colorsys.hsv_to_rgb(target, min(s * sat, 0.95), min(v * val, 0.97))
                px[x, y] = (round(nr * 255), round(ng * 255), round(nb * 255), a)


def navy(h): return 0.52 < h < 0.7
def pink(h): return h > 0.8 or h < 0.02


COSTUMES = {
    # costume: per style (recolour or None, hat or None)
    "party": {"man": (None, "party"), "woman": (None, "party")},
    "rain": {"man": (None, None), "woman": ((pink, 46 / 360, 1.25, 1.08), None)},
    "easter": {"man": ((navy, 158 / 360, 0.9, 1.55), "ears"), "woman": (None, "ears")},
    "valentine": {"man": ((navy, 348 / 360, 1.1, 0.95), "heart"), "woman": ((pink, 352 / 360, 1.35, 0.92), "heart")},
    "summer": {"man": ((navy, 8 / 360, 1.35, 1.7), "straw"), "woman": ((pink, 180 / 360, 0.85, 0.85), "straw")},
    "stpatrick": {"man": ((navy, 135 / 360, 0.95, 1.2), "clover"), "woman": ((pink, 128 / 360, 1.0, 0.85), "clover")},
    "thanksgiving": {"man": ((navy, 24 / 360, 0.85, 0.95), "leaf"), "woman": ((pink, 24 / 360, 1.3, 1.05), "leaf")},
    "halloween": {"man": ((navy, 272 / 360, 0.7, 0.55), "bat"), "woman": ((pink, 275 / 360, 1.0, 0.8), "witch")},
}


def put_hat(img, kind, pompom, middle):
    cx, cy, r = pompom
    hole = Image.new("L", img.size, 0)
    ImageDraw.Draw(hole).ellipse((cx - r - 3, cy - r - 3, cx + r + 3, cy + r + 3), fill=255)
    # don't eat into the hat: keep what's on the hat's side of the pompom's base
    mx, my = middle
    d = math.hypot(cx - mx, cy - my) or 1
    ux, uy = (cx - mx) / d, (cy - my) / d  # the way the hat points
    keep = Image.new("L", img.size, 0)
    bx, by = cx - ux * r * 0.55, cy - uy * r * 0.55
    far = 400
    px_, py_ = -uy, ux
    ImageDraw.Draw(keep).polygon([(bx + px_ * far, by + py_ * far), (bx - px_ * far, by - py_ * far),
                                  (bx - px_ * far - ux * far, by - py_ * far - uy * far), (bx + px_ * far - ux * far, by + py_ * far - uy * far)],
                                 fill=255)
    hole = Image.composite(Image.new("L", img.size, 0), hole, keep)
    img.paste((0, 0, 0, 0), mask=hole)
    angle = math.degrees(math.atan2(ux, -uy))  # clockwise from straight up
    if kind == "party":
        layer = Image.new("RGBA", img.size, (0, 0, 0, 0))
        party_hat(layer, (int(bx), int(by)), math.radians(angle))
        img.alpha_composite(layer)
        return
    if kind in ("leaf", "clover"):
        art = Image.open(ROOT / ("thanksgiving/pom_leaf.png" if kind == "leaf" else "stpatrick/pom_clover.png")).convert("RGBA")
        size = (40, 40)
    elif kind == "straw":
        art = Image.open(ROOT / "summer/pom_straw.png").convert("RGBA")
        size = (120, 62)
    elif kind in ("bat", "witch"):
        art = Image.open(ROOT / f"halloween/pom_{kind}.png").convert("RGBA")
        size = (80, round(art.height * 80 / art.width)) if kind == "bat" else (84, round(art.height * 84 / art.width))
    else:
        art = bunny_ears() if kind == "ears" else pom_heart()
        size = (56, 59) if kind == "ears" else (40, 37)
    art = art.resize(size, Image.LANCZOS)
    pad = Image.new("RGBA", (size[0] * 2, size[1] * 2), (0, 0, 0, 0))
    pad.alpha_composite(art, (size[0] // 2, 0))  # the art's bottom at the pad's middle: turn about its base
    pad = pad.rotate(-angle, resample=Image.BICUBIC)
    sink = {"ears": 10, "bat": 10, "witch": 22, "straw": 38}.get(kind, 12)
    img.alpha_composite(pad, (int(bx - pad.width / 2 - ux * sink), int(by - pad.height / 2 - uy * sink)))


PAD = 40  # room round each drawing for the hats


def main():
    OUT.mkdir(exist_ok=True)
    meta = {}
    rig = json.loads((ROOT / "rig/rig.json").read_text())["poses"]
    for costume, styles in COSTUMES.items():
        for style, (paint, hat_kind) in styles.items():
            for pose, (src, pompom, middle) in POSES[style].items():
                raw = Image.open(SRC / f"{src}.png").convert("RGBA")
                if src == "man_fall":
                    raw.paste((0, 0, 0, 0), (194, 128, raw.width, raw.height))  # a speck from the sheet
                if src == "woman_stumble":
                    raw.paste((0, 0, 0, 0), (125, 164, raw.width, raw.height))  # the snow heap by her feet
                img = Image.new("RGBA", (raw.width + 2 * PAD, raw.height + 2 * PAD), (0, 0, 0, 0))
                img.alpha_composite(raw, (PAD, PAD))
                pompom = (pompom[0] + PAD, pompom[1] + PAD, pompom[2])
                middle = (middle[0] + PAD, middle[1] + PAD)
                if paint:
                    f = FACES.get(src)
                    recolour(img, paint[0], paint[1], paint[2], paint[3], keep_cheeks=style == "woman",
                             face=(f[0] + PAD, f[1] + PAD, f[2] + PAD, f[3] + PAD) if f else None)
                if hat_kind:
                    put_hat(img, hat_kind, pompom, middle)
                name = f"{style}_{pose}_{costume}"
                img.save(OUT / f"{name}.png", optimize=True)
                if style == "man" and pose == "lying":  # the falling drawing lying on the ground
                    meta[name] = {"size": [img.width, img.height], "anchor": [img.width / 2, img.height - PAD - 6]}
                else:
                    ax, ay = rig[style][pose]["anchor"]
                    meta[name] = {"size": [img.width, img.height], "anchor": [ax + PAD, ay + PAD]}
                print("wrote", name)
    (OUT / "poses.json").write_text(json.dumps(meta, indent=1))


if __name__ == "__main__":
    main()
