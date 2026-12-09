#!/usr/bin/env python3
"""Draw the Notebook app icon and write every Android and Windows icon file.

Run from the project root:  python3 tool/make_icons.py
It needs Pillow (pip install pillow).
"""

from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
DESIGN = 1024

# Palette (same as lib/core/theme/app_palette.dart).
BG_TOP = (139, 124, 232)      # light violet
BG_BOTTOM = (84, 67, 191)     # deep violet
PAGE = (255, 255, 255)
LINE = (218, 213, 243)
ACCENT = (123, 107, 217)      # violet
MINT = (79, 169, 139)         # mint accent
SHADOW = (48, 36, 120, 110)


def vertical_gradient(size: tuple[int, int]) -> Image.Image:
    column = Image.new("RGB", (1, size[1]))
    for y in range(size[1]):
        t = y / (size[1] - 1)
        column.putpixel(
            (0, y),
            tuple(int(round(BG_TOP[i] + (BG_BOTTOM[i] - BG_TOP[i]) * t)) for i in range(3)),
        )
    return column.resize(size, Image.BILINEAR)


def page_art() -> Image.Image:
    """The notebook page, drawn in a 1024 box with a transparent back."""
    art = Image.new("RGBA", (DESIGN, DESIGN), (0, 0, 0, 0))

    shadow = Image.new("RGBA", (DESIGN, DESIGN), (0, 0, 0, 0))
    ImageDraw.Draw(shadow).rounded_rectangle((262, 202, 790, 866), radius=64, fill=SHADOW)
    art.alpha_composite(shadow.filter(ImageFilter.GaussianBlur(15)))

    d = ImageDraw.Draw(art)
    d.rounded_rectangle((256, 180, 784, 844), radius=64, fill=PAGE)
    # Mint spine on the left of the page.
    d.rounded_rectangle((312, 272, 344, 732), radius=16, fill=MINT)
    # Text lines, then one shorter accented line.
    for y in (300, 404, 508, 612):
        d.rounded_rectangle((392, y, 712, y + 36), radius=18, fill=LINE)
    d.rounded_rectangle((392, 716, 648, 752), radius=18, fill=ACCENT)

    return art.crop((240, 164, 800, 864))  # trim the empty border


def place(art: Image.Image, size: int, height_fraction: float) -> Image.Image:
    """Center the art on a size×size transparent canvas."""
    target_h = int(round(size * height_fraction))
    scale = target_h / art.height
    scaled = art.resize(
        (int(round(art.width * scale)), target_h), Image.LANCZOS
    )
    canvas = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    canvas.alpha_composite(scaled, ((size - scaled.width) // 2, (size - scaled.height) // 2))
    return canvas


def full_icon(size: int) -> Image.Image:
    """Rounded violet square with the page on top."""
    icon = vertical_gradient((size, size)).convert("RGBA")
    mask = Image.new("L", (size, size), 0)
    ImageDraw.Draw(mask).rounded_rectangle(
        (0, 0, size - 1, size - 1), radius=int(size * 0.22), fill=255
    )
    icon.putalpha(mask)
    icon.alpha_composite(place(page_art(), size, 0.66))
    return icon


def main() -> None:
    res = ROOT / "android/app/src/main/res"
    legacy = {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}
    for density, size in legacy.items():
        full_icon(size).save(res / f"mipmap-{density}/ic_launcher.png")

    # Adaptive foreground: the page only, kept inside the 66dp safe zone.
    foreground = {"mdpi": 108, "hdpi": 162, "xhdpi": 216, "xxhdpi": 324, "xxxhdpi": 432}
    for density, size in foreground.items():
        place(page_art(), size, 0.52).save(res / f"mipmap-{density}/ic_launcher_foreground.png")

    master = ROOT / "tool/app_icon_1024.png"
    full_icon(DESIGN).save(master)
    full_icon(512).save(ROOT / "windows/runner/resources/app_icon.ico",
                        sizes=[(16, 16), (24, 24), (32, 32), (48, 48),
                               (64, 64), (128, 128), (256, 256)])
    print("wrote Android icons,", master.relative_to(ROOT), "and the Windows icon")


if __name__ == "__main__":
    main()
