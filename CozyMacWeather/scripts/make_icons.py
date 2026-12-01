#!/usr/bin/env python3
"""Builds the app icon and the menu bar icon from assets/raw/logo.*.

    python3 scripts/make_icons.py

  Support/AppIcon.icns                          logo on a frosty macOS squircle (all sizes, via iconutil)
  Sources/Resources/Sprites/app/AppIcon.png     512 px copy, used as the Dock icon when running unbundled
  Sources/Resources/Sprites/app/MenuBarIcon.png 36x36 template (18 pt @2x): the logo's silhouette with the
                                                screen cut out and the glowing window kept, which still
                                                reads at menu bar size where the full-colour logo does not.
"""
import shutil
import subprocess
import tempfile
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageFilter

from slice_assets import RAW, ROOT, matte

# Logo geometry in source pixels (2048 px sheet): the monitor's screen and the round window on it.
SCREEN = (682, 840, 1366, 1234)
WINDOW = (1025, 1031, 146)  # centre x, centre y, radius including its outline


def menu_bar_icon(cut: Image.Image) -> Image.Image:
    mask = cut.getchannel("A").point(lambda a: 255 if a >= 128 else 0)
    d = ImageDraw.Draw(mask)
    d.rectangle(SCREEN, fill=0)
    x, y, r = WINDOW
    d.ellipse((x - r, y - r, x + r, y + r), fill=255)
    mask = mask.crop(mask.getbbox())
    side = max(mask.size)
    square = Image.new("L", (side, side), 0)
    square.paste(mask, ((side - mask.width) // 2, (side - mask.height) // 2))
    small = square.resize((36, 36), Image.LANCZOS)
    icon = Image.new("RGBA", (36, 36), (0, 0, 0, 0))
    icon.putalpha(small)
    return icon


def app_icon(cut: Image.Image) -> Image.Image:
    """1024 px: 824 px squircle body (Apple's macOS grid) with a soft drop shadow, logo centred on it."""
    size, body, radius = 1024, 824, 185
    inset = (size - body) // 2
    shape = Image.new("L", (size, size), 0)
    ImageDraw.Draw(shape).rounded_rectangle((inset, inset, inset + body, inset + body), radius, fill=255)

    top, bottom = (236, 244, 252), (178, 204, 232)  # frosty sky, so the navy monitor stands out
    gradient = Image.new("RGB", (1, size))
    for y in range(size):
        t = y / (size - 1)
        gradient.putpixel((0, y), tuple(round(a + (b - a) * t) for a, b in zip(top, bottom)))
    gradient = gradient.resize((size, size))

    icon = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    shadow = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    shadow.putalpha(ImageChops.offset(shape, 0, 10).point(lambda a: a * 0.3).filter(ImageFilter.GaussianBlur(14)))
    icon.alpha_composite(shadow)
    tile = gradient.convert("RGBA")
    tile.putalpha(shape)
    icon.alpha_composite(tile)

    logo = cut.crop(cut.getchannel("A").getbbox())
    scale = 640 / max(logo.size)
    logo = logo.convert("RGBa").resize((round(logo.width * scale), round(logo.height * scale)), Image.LANCZOS).convert("RGBA")
    icon.alpha_composite(logo, ((size - logo.width) // 2, (size - logo.height) // 2 + 6))
    return icon


def main() -> None:
    cut = matte(Image.open(next(RAW.glob("logo.*"))))

    out = ROOT / "Sources" / "Resources" / "Sprites" / "app"
    out.mkdir(parents=True, exist_ok=True)
    menu_bar_icon(cut).save(out / "MenuBarIcon.png", optimize=True)

    big = app_icon(cut)
    big.resize((512, 512), Image.LANCZOS).save(out / "AppIcon.png", optimize=True)  # Dock icon under `swift run`
    with tempfile.TemporaryDirectory() as tmp:
        iconset = Path(tmp) / "AppIcon.iconset"
        iconset.mkdir()
        for pt in (16, 32, 128, 256, 512):
            for scale in (1, 2):
                px = pt * scale
                name = f"icon_{pt}x{pt}{'@2x' if scale == 2 else ''}.png"
                big.resize((px, px), Image.LANCZOS).save(iconset / name)
        subprocess.run(["iconutil", "-c", "icns", str(iconset), "-o", str(ROOT / "Support" / "AppIcon.icns")], check=True)
        shutil.rmtree(iconset)
    print("Wrote Support/AppIcon.icns and Sprites/app/MenuBarIcon.png")


if __name__ == "__main__":
    main()
