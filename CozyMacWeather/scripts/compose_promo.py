#!/usr/bin/env python3
"""Composes the promo shots taken by make_promo_shots.sh: wallpaper (filling the screen like macOS does), a mock
Dock, the weather layer and the world/characters layer -> <out>/<theme>.jpg (1600 px wide)."""
import sys
from pathlib import Path
from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
out = Path(sys.argv[1])
ICONS = [(90, 160, 240), (240, 90, 80), (80, 190, 120), (250, 190, 60), (150, 110, 230), (60, 170, 200), (240, 140, 60), (120, 120, 130)]


def fill(img, size):
    k = max(size[0] / img.width, size[1] / img.height)
    img = img.resize((round(img.width * k), round(img.height * k)), Image.LANCZOS)
    l, t = (img.width - size[0]) // 2, (img.height - size[1]) // 2
    return img.crop((l, t, l + size[0], t + size[1]))


def dock(size):
    w, h = size
    layer = Image.new("RGBA", size, (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    x0, x1, y1 = int(w * 0.018), int(w * 0.982), h - 10
    y0 = y1 - int(h * 0.05)
    d.rounded_rectangle((x0, y0, x1, y1), radius=28, fill=(255, 255, 255, 70), outline=(255, 255, 255, 110), width=2)
    n = 16
    s = (y1 - y0) - 18
    gap = (x1 - x0 - 40 - n * s) / (n - 1)
    for k in range(n):
        x = x0 + 20 + k * (s + gap)
        c = ICONS[k % len(ICONS)]
        d.rounded_rectangle((x, y0 + 9, x + s, y0 + 9 + s), radius=s // 4.5, fill=c + (245,))
        hi = tuple(min(v + 45, 255) for v in c)
        d.rounded_rectangle((x + 3, y0 + 12, x + s - 3, y0 + 9 + s * 0.5), radius=s // 5, fill=hi + (160,))
        d.ellipse((x + s * 0.3, y0 + 9 + s * 0.3, x + s * 0.7, y0 + 9 + s * 0.7), fill=(255, 255, 255, 200))
    return layer


for theme in ["rain", "christmas", "newYear", "easter", "valentine", "halloween", "thanksgiving", "stPatrick", "summer"]:
    c, w = out / "raw" / f"{theme}_c.png", out / "raw" / f"{theme}_w.png"
    if not c.exists():
        print("missing", theme); continue
    chars = Image.open(c).convert("RGBA")
    size = chars.size
    wp = fill(Image.open(ROOT / f"Sources/Resources/Wallpapers/animated/{theme}.jpg").convert("RGBA"), size)
    wp.alpha_composite(dock(size))
    if w.exists():
        wp.alpha_composite(Image.open(w).convert("RGBA"))
    wp.alpha_composite(chars)
    img = wp.convert("RGB")
    img = img.resize((1600, round(1600 * size[1] / size[0])), Image.LANCZOS)
    img.save(out / f"{theme}.jpg", quality=86, optimize=True, progressive=True)
    print("shot", theme, img.size)
