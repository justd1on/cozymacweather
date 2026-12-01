#!/usr/bin/env python3
"""The Rain costume for the two characters. The man puts the shovel away (the umbrella he holds is a separate
picture, Sprites/rain/umbrella_held.png, put in his fist by the app); the woman wears a yellow raincoat and rain
hat: every pink of her winter clothes turned rain-yellow (same shading, same canvas, pivots and joints), and the
shovel's handle taken out of her mitten.

    python3 scripts/make_rain_costume.py  ->  Sources/Resources/Sprites/rig/<style>_<part>_rain.png
"""
import colorsys
from pathlib import Path
from PIL import Image, ImageDraw

RIG = Path(__file__).resolve().parent.parent / "Sources/Resources/Sprites/rig"
# The shovel in the standing figure: boxes to clear (stick above / below the fist, the blade) and the fist.
SHOVEL = {
    "man": dict(clear=[(248, 108, 286, 211), (245, 252, 288, 342), (200, 334, 327, 444)], fist=(245, 210, 292, 252)),
    "woman": dict(clear=[(254, 112, 288, 207), (250, 252, 292, 346), (206, 340, 331, 449)], fist=(242, 206, 296, 251)),
}
# The woman's face (cheeks are pink too): kept as it is. Boxes in each drawing's pixels.
FACE = {"upper": (80, 112, 200, 177), "head": (70, 92, 190, 170)}
YELLOW_HUE = 46 / 360


def is_stick(p):
    r, g, b, a = p
    return a > 0 and r > 130 and 70 < g < 150 and b < 100 and r - b > 70


def raincoat(img, face=None):
    px = img.load()
    for y in range(img.height):
        for x in range(img.width):
            r, g, b, a = px[x, y]
            if a == 0 or (face and face[0] <= x < face[2] and face[1] <= y < face[3]):
                continue
            h, s, v = colorsys.rgb_to_hsv(r / 255, g / 255, b / 255)
            if s > 0.18 and (h > 0.80 or h < 0.02) and v > 0.5:  # pink / magenta
                nv = min(v * 1.08 + 0.04, 1)
                ns = min(s * 1.25 + 0.15, 0.92)
                nr, ng, nb = colorsys.hsv_to_rgb(YELLOW_HUE, ns, nv)
                px[x, y] = (round(nr * 255), round(ng * 255), round(nb * 255), a)


def main():
    for style, s in SHOVEL.items():
        img = Image.open(RIG / f"{style}_upper.png").convert("RGBA")
        for box in s["clear"]:
            img.paste((0, 0, 0, 0), box)
        if style == "woman":  # her empty mitten: the handle through it becomes mitten
            x0, y0, x1, y1 = s["fist"]
            px = img.load()
            mitten = (229, 107, 144, 255)
            for y in range(y0, y1):
                for x in range(x0, x1):
                    if is_stick(px[x, y]):
                        px[x, y] = mitten
            raincoat(img, FACE["upper"])
        img.save(RIG / f"{style}_upper_rain.png", optimize=True)
        print("wrote", f"{style}_upper_rain.png")
    for part in ("torso", "upperArm", "forearm", "mitten", "head", "pompom", "scarf"):
        img = Image.open(RIG / f"woman_{part}.png").convert("RGBA")
        raincoat(img, FACE.get(part))
        img.save(RIG / f"woman_{part}_rain.png", optimize=True)
        print("wrote", f"woman_{part}_rain.png")


if __name__ == "__main__":
    main()
