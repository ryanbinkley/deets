"""Draws JoshDeets' app icon: the year view in miniature.

Five rows, one per section color, a bigger dot for a bigger day and a grey pin for a quiet one.
Writes the three versions iOS uses into the asset catalog:

  AppIcon.png         light, on white (no transparency: the App Store refuses it on this one)
  AppIcon-Dark.png    dark Home Screens, on a clear background (iOS adds its own dark backdrop)
  AppIcon-Tinted.png  tinted Home Screens, in greys on a clear background (iOS adds the tint)

Run from the repository root:  python3 scripts/app_icon.py
"""
from pathlib import Path
from PIL import Image, ImageDraw

SIZE = 1024
SCALE = 4  # drawn four times larger, then shrunk, for smooth edges
OUT = Path(__file__).resolve().parent.parent / "Deets/Assets.xcassets/AppIcon.appiconset"

B, M, S, P = 60, 42, 27, 0  # big, middle and small days; P is a quiet day, drawn as a grey pin
PIN = 13
ROWS = [[M, B, P, B, S],   # drinks, tangerine
        [B, P, M, S, B],   # weight, marigold
        [S, M, B, P, M],   # activity, green
        [P, B, S, M, B],   # sleep, cobalt
        [B, S, P, B, M]]   # meditate, violet

LIGHT = dict(bg=(255, 255, 255, 255), pin=0xD4D4D4,
             rows=[0xFF4D1A, 0xF0A000, 0x0FA855, 0x2F6BFF, 0x8A4DFF])
# The app's own dark-mode section colors (Theme.swift).
DARK = dict(bg=(0, 0, 0, 0), pin=0x4A4A4A,
            rows=[0xFF4D1A, 0xFFB627, 0x1FD173, 0x2F6BFF, 0x8A4DFF])
# Tinted icons are read for brightness only: every day full white, the pins dim.
TINTED = dict(bg=(0, 0, 0, 0), pin=0x6A6A6A,
              rows=[0xFFFFFF] * 5)


def rgba(hex_color):
    return ((hex_color >> 16) & 255, (hex_color >> 8) & 255, hex_color & 255, 255)


def draw(style):
    big = SIZE * SCALE
    img = Image.new("RGBA", (big, big), style["bg"])
    d = ImageDraw.Draw(img)
    for i, row in enumerate(ROWS):
        for j, r in enumerate(row):
            x, y = (232 + 140 * j) * SCALE, (232 + 140 * i) * SCALE
            radius, color = (PIN, style["pin"]) if r == P else (r, style["rows"][i])
            radius *= SCALE
            d.ellipse((x - radius, y - radius, x + radius, y + radius), fill=rgba(color))
    return img.resize((SIZE, SIZE), Image.LANCZOS)


def main():
    draw(LIGHT).convert("RGB").save(OUT / "AppIcon.png", optimize=True)
    draw(DARK).save(OUT / "AppIcon-Dark.png", optimize=True)
    draw(TINTED).save(OUT / "AppIcon-Tinted.png", optimize=True)
    print("Wrote", ", ".join(p.name for p in sorted(OUT.glob("AppIcon*.png"))))


if __name__ == "__main__":
    main()
