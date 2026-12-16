#!/usr/bin/env python3
"""Generate the iCost Clone launcher icons (Android legacy + adaptive, iOS AppIcon).

Run from anywhere: python3 scripts/generate_app_icons.py
Requires Pillow. The generated PNG files are checked into the repository.
"""
from __future__ import annotations

import json
import math
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parent.parent
SS = 3  # supersampling for the 1024px master
MASTER = 1024
FONT_CANDIDATES = [
    "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
    "/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf",
]


def coord(v: float, size: int) -> int:
    return int(round(v * size / MASTER))


def build_background(size: int) -> Image.Image:
    img = Image.new("RGB", (size, size))
    d = ImageDraw.Draw(img)
    top = (52, 137, 103)
    bottom = (27, 79, 59)
    for y in range(size):
        t = y / max(1, size - 1)
        c = tuple(round(top[i] + (bottom[i] - top[i]) * t) for i in range(3))
        d.line((0, y, size, y), fill=c)
    glow = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    gd = ImageDraw.Draw(glow)
    gd.ellipse(
        (
            -int(size * 0.18),
            -int(size * 0.30),
            int(size * 0.72),
            int(size * 0.62),
        ),
        fill=(255, 255, 255, 26),
    )
    glow = glow.filter(ImageFilter.GaussianBlur(size * 0.07))
    return Image.alpha_composite(img.convert("RGBA"), glow).convert("RGB")


def font_path() -> str | None:
    for p in FONT_CANDIDATES:
        if Path(p).exists():
            return p
    return None


def build_glyph(size: int) -> Image.Image:
    """Transparent canvas with a white ledger card and a gold CNY coin."""
    layer = Image.new("RGBA", (size, size), (0, 0, 0, 0))

    # Soft card shadow.
    shadow = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    sd = ImageDraw.Draw(shadow)
    sd.rounded_rectangle(
        (coord(244, size), coord(204, size), coord(720, size), coord(786, size)),
        radius=coord(86, size),
        fill=(5, 35, 25, 100),
    )
    shadow = shadow.filter(ImageFilter.GaussianBlur(coord(22, size)))
    layer = Image.alpha_composite(layer, shadow)
    d = ImageDraw.Draw(layer)

    # Ledger card.
    d.rounded_rectangle(
        (coord(245, size), coord(200, size), coord(720, size), coord(780, size)),
        radius=coord(86, size),
        fill=(252, 252, 248, 255),
    )
    d.rounded_rectangle(
        (coord(245, size), coord(200, size), coord(720, size), coord(780, size)),
        radius=coord(86, size),
        outline=(31, 95, 70, 35),
        width=max(1, coord(4, size)),
    )

    # Header + ledger lines.
    d.rounded_rectangle(
        (coord(312, size), coord(290, size), coord(650, size), coord(326, size)),
        radius=coord(18, size),
        fill=(46, 125, 91, 255),
    )
    for y1, y2 in ((375, 650), (462, 600), (549, 655), (636, 560)):
        d.rounded_rectangle(
            (coord(312, size), coord(y1, size), coord(y2, size), coord(y1 + 32, size)),
            radius=coord(16, size),
            fill=(46, 125, 91, 205),
        )

    # Coin shadow.
    coin_cx, coin_cy, coin_r = 704, 668, 158
    cshadow = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    cd = ImageDraw.Draw(cshadow)
    cd.ellipse(
        (
            coord(coin_cx - coin_r, size),
            coord(coin_cy - coin_r + 20, size),
            coord(coin_cx + coin_r, size),
            coord(coin_cy + coin_r + 20, size),
        ),
        fill=(5, 35, 25, 105),
    )
    cshadow = cshadow.filter(ImageFilter.GaussianBlur(coord(18, size)))
    layer = Image.alpha_composite(layer, cshadow)
    d = ImageDraw.Draw(layer)

    # Coin: warm gold with a pale inner disc.
    d.ellipse(
        (
            coord(coin_cx - coin_r, size),
            coord(coin_cy - coin_r, size),
            coord(coin_cx + coin_r, size),
            coord(coin_cy + coin_r, size),
        ),
        fill=(230, 157, 40, 255),
    )
    inner_r = coin_r - 14
    d.ellipse(
        (
            coord(coin_cx - inner_r, size),
            coord(coin_cy - inner_r, size),
            coord(coin_cx + inner_r, size),
            coord(coin_cy + inner_r, size),
        ),
        fill=(255, 203, 89, 255),
    )
    highlight = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    hd = ImageDraw.Draw(highlight)
    hd.ellipse(
        (
            coord(coin_cx - 116, size),
            coord(coin_cy - 120, size),
            coord(coin_cx - 14, size),
            coord(coin_cy - 28, size),
        ),
        fill=(255, 255, 255, 44),
    )
    highlight = highlight.filter(ImageFilter.GaussianBlur(coord(9, size)))
    layer = Image.alpha_composite(layer, highlight)
    d = ImageDraw.Draw(layer)

    fp = font_path()
    if fp:
        font = ImageFont.truetype(fp, coord(190, size))
        d.text(
            (coord(coin_cx, size), coord(coin_cy + 2, size)),
            "¥",
            font=font,
            fill=(31, 95, 70, 255),
            anchor="mm",
        )
    else:  # pragma: no cover - only if no known font is installed
        d.ellipse(
            (
                coord(coin_cx - 50, size),
                coord(coin_cy - 50, size),
                coord(coin_cx + 50, size),
                coord(coin_cy + 50, size),
            ),
            fill=(31, 95, 70, 255),
        )
    return layer


def master_icon() -> Image.Image:
    size = MASTER * SS
    bg = build_background(size).convert("RGBA")
    glyph = build_glyph(size)
    return Image.alpha_composite(bg, glyph).convert("RGB").resize(
        (MASTER, MASTER), Image.Resampling.LANCZOS
    )


def glyph_1024() -> Image.Image:
    size = MASTER * SS
    return build_glyph(size).resize((MASTER, MASTER), Image.Resampling.LANCZOS)


def rounded_icon(master: Image.Image, radius: int = 184, circle: bool = False) -> Image.Image:
    mask = Image.new("L", master.size, 0)
    md = ImageDraw.Draw(mask)
    if circle:
        md.ellipse((0, 0, master.width - 1, master.height - 1), fill=255)
    else:
        md.rounded_rectangle(
            (0, 0, master.width - 1, master.height - 1), radius=radius, fill=255
        )
    out = master.convert("RGBA")
    out.putalpha(mask)
    return out


def save_resized(img: Image.Image, path: Path, size: int) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    img.resize((size, size), Image.Resampling.LANCZOS).save(path, "PNG", optimize=True)


def generate_android(master: Image.Image, glyph: Image.Image) -> None:
    res = ROOT / "android/app/src/main/res"
    legacy = rounded_icon(master, radius=184)
    legacy_round = rounded_icon(master, radius=0, circle=True)
    # Adaptive foreground: only the glyph, at 70% size, inside the 108dp canvas.
    fg = Image.new("RGBA", (432, 432), (0, 0, 0, 0))
    small = glyph.resize((int(432 * 0.70), int(432 * 0.70)), Image.Resampling.LANCZOS)
    fg.alpha_composite(small, ((432 - small.width) // 2, (432 - small.height) // 2))

    densities = {
        "mdpi": 1.0,
        "hdpi": 1.5,
        "xhdpi": 2.0,
        "xxhdpi": 3.0,
        "xxxhdpi": 4.0,
    }
    for name, factor in densities.items():
        d = res / f"mipmap-{name}"
        save_resized(legacy, d / "ic_launcher.png", int(round(48 * factor)))
        save_resized(legacy_round, d / "ic_launcher_round.png", int(round(48 * factor)))
        save_resized(fg, d / "ic_launcher_foreground.png", int(round(108 * factor)))

    drawable = res / "drawable/ic_launcher_background.xml"
    drawable.parent.mkdir(parents=True, exist_ok=True)
    drawable.write_text(
        """<?xml version="1.0" encoding="utf-8"?>
<shape xmlns:android="http://schemas.android.com/apk/res/android"
    android:shape="rectangle">
    <gradient
        android:angle="315"
        android:endColor="#1F5F46"
        android:startColor="#2E7D5B"
        android:type="linear" />
</shape>
"""
    )
    anydpi = res / "mipmap-anydpi-v26"
    anydpi.mkdir(parents=True, exist_ok=True)
    adaptive = """<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@drawable/ic_launcher_background" />
    <foreground android:drawable="@mipmap/ic_launcher_foreground" />
</adaptive-icon>
"""
    (anydpi / "ic_launcher.xml").write_text(adaptive)
    (anydpi / "ic_launcher_round.xml").write_text(adaptive)


def generate_ios(master: Image.Image) -> None:
    app_icon = ROOT / "ios/Runner/Assets.xcassets/AppIcon.appiconset"
    contents = json.loads((app_icon / "Contents.json").read_text())
    for entry in contents["images"]:
        filename = entry.get("filename")
        if not filename:
            continue
        size = float(entry["size"].split("x")[0])
        scale = float(entry["scale"].replace("x", ""))
        px = int(round(size * scale))
        master.resize((px, px), Image.Resampling.LANCZOS).save(
            app_icon / filename, "PNG", optimize=True
        )


def main() -> None:
    master = master_icon()
    glyph = glyph_1024()
    generate_android(master, glyph)
    generate_ios(master)
    # A preview for reviewers (not part of the app).
    preview = rounded_icon(master, radius=184)
    preview.resize((512, 512), Image.Resampling.LANCZOS).save(
        ROOT.parent / "icon_preview.png", "PNG"
    )
    print("Generated Android adaptive/legacy icons and iOS AppIcon set.")


if __name__ == "__main__":
    main()
