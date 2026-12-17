#!/usr/bin/env python3
"""Builds the PortalRetro theme for PortMaster: PortMaster's default layout
in the look of PortalRetro (the home screen of PortalOS). One colour scheme
per PortalRetro theme (same colours as src/ui/brick_theme.cpp of PortalOS);
launch.sh picks the scheme of the theme chosen in PortalOS. Every scheme has
its own background (gradient, CRT scanlines, the four-colour stripe at the
top); Pixel 16 also brings the pixel font. Standard library only.

    make_retro_theme.py <default_theme/theme.json> <out dir>
"""
import copy
import json
import os
import struct
import sys
import zlib

# id, name, bg top, bg bottom, card, card focused, text, sub, dim,
# 4 accents, scanline alpha, pixel font
THEMES = [
    ("portal", "Portal", 0x0A0D14, 0x121826, 0x192030, 0x263148, 0xF4F8FF, 0x9EC8F0, 0x7A89A1,
     (0xE63946, 0xF4A261, 0x2A9D8F, 0x4895EF), 0.10, False),
    ("pixel", "Pixel 16", 0x1A1C2C, 0x29366F, 0x333C57, 0x566C86, 0xF4F4F4, 0x94B0C2, 0x8398B0,
     (0xB13E53, 0xEF7D57, 0x38B764, 0x41A6F6), 0.12, True),
    ("lcd", "Green LCD", 0x9BBC0F, 0x8BAC0F, 0x8BAC0F, 0x6F8F0B, 0x0F380F, 0x306230, 0x306230,
     (0x0F380F, 0x306230, 0x0F380F, 0x306230), 0.06, False),
    ("pocket", "Pocket Grey", 0xCBCBC3, 0xB2B2AA, 0xBDBDB5, 0xA4A49C, 0x202020, 0x3E3E3E, 0x5E5E5E,
     (0x8B1E3F, 0x3A3A8C, 0x202020, 0x6E6E6E), 0.04, False),
    ("redcream", "Red & Cream", 0xF1E9D2, 0xE4D9BC, 0xE8DDC2, 0xD6C7A3, 0x3A2A1E, 0x8E2C2C, 0x8A7A66,
     (0xB22222, 0xC9A227, 0x3A2A1E, 0x7A1F1F), 0.04, False),
    ("super", "Super Lilac", 0x2B2540, 0x3D3359, 0x3A3254, 0x4E4470, 0xF0EEF7, 0xC9C2E0, 0x8F86AD,
     (0xD2322D, 0xF5C518, 0x2E9E4B, 0x3C5EC9), 0.08, False),
    ("mega", "Mega Black", 0x0B0B0B, 0x1A1A1A, 0x1E1E1E, 0x2E2E2E, 0xF2F2F2, 0xC9C9C9, 0x8A8A8A,
     (0xE4002B, 0xFFB81C, 0xB8B8B8, 0x1E64C8), 0.10, False),
    ("disc", "Grey Disc", 0x2E3138, 0x3B3F48, 0x444955, 0x585E6D, 0xF5F5F5, 0xBFC6D4, 0x8D94A3,
     (0x3EB489, 0xE0443E, 0x5B8DEF, 0xE68FC2), 0.06, False),
    ("swirl", "Swirl Orange", 0x0E1A2B, 0x14263D, 0x1B2F4A, 0x25406A, 0xF7F9FC, 0xF5B070, 0x8CA0BD,
     (0xF57C20, 0xFFB067, 0xE85D04, 0x4AA3DF), 0.06, False),
    ("redvision", "Red Vision", 0x000000, 0x0C0000, 0x1A0000, 0x360000, 0xFF2A2A, 0xCC1E1E, 0x8A1414,
     (0xFF0000, 0xB00000, 0xFF5050, 0x800000), 0.16, False),
    ("neon", "Arcade Neon", 0x07010F, 0x12021F, 0x1B0830, 0x2C0F4D, 0xFFFFFF, 0x6EF3FF, 0x9A7FC2,
     (0xFF2BD6, 0x00E5FF, 0xFFE600, 0x7CFF4F), 0.12, False),
    ("outrun", "Outrun", 0x1B0B3A, 0x4A1450, 0x2A1150, 0x431A6E, 0xFFF3E6, 0xFFB86B, 0xB08BD0,
     (0xFF3D7F, 0xFF9E3D, 0xFFD23F, 0x3DD9FF), 0.10, False),
    ("amber", "CRT Amber", 0x0D0700, 0x150B00, 0x1E1200, 0x352200, 0xFFB000, 0xE09A00, 0x8A5E00,
     (0xFFB000, 0xCC8C00, 0xFFCC4D, 0x996900), 0.18, False),
    ("phosphor", "CRT Phosphor", 0x000A02, 0x001405, 0x00200A, 0x003814, 0x33FF66, 0x22CC52, 0x117A33,
     (0x33FF66, 0x22CC52, 0x99FFB3, 0x117A33), 0.18, False),
    ("wood", "Woodgrain", 0x2A1A10, 0x3A2416, 0x4A2F1C, 0x60402A, 0xF3E6D3, 0xE8B77C, 0xA8896B,
     (0xD9542B, 0xE8A33C, 0xC08040, 0xF3E6D3), 0.06, False),
]


def rgb(h):
    return [(h >> 16) & 0xFF, (h >> 8) & 0xFF, h & 0xFF]


def mix(a, b, t):
    return [round(x + (y - x) * t) for x, y in zip(a, b)]


def png(path, w, h, rows):
    def chunk(tag, data):
        c = struct.pack(">I", len(data)) + tag + data
        return c + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)
    raw = b"".join(b"\x00" + bytes(r) for r in rows)
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n")
        f.write(chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)))
        f.write(chunk(b"IDAT", zlib.compress(raw, 9)))
        f.write(chunk(b"IEND", b""))


def background(path, top, bottom, accents, scan, w=1280, h=720):
    """Like draw_brick_background() of PortalOS: 24 gradient bands, a dark
    line every 4 pixels, plus the four accent lines of PortalRetro's top bar."""
    bands = 24
    stripe = [rgb(a) for a in accents]
    rows = []
    for y in range(h):
        band = min(bands - 1, y * bands // h)
        c = mix(rgb(top), rgb(bottom), band / (bands - 1))
        if y % 4 == 1:
            c = mix(c, [0, 0, 0], scan)
        if y < 8:
            c = stripe[y // 2]
        rows.append(bytes(c) * w)
    png(path, w, h, rows)


def main():
    src, out = sys.argv[1], sys.argv[2]
    with open(src, encoding="utf-8") as f:
        theme = json.load(f)
    os.makedirs(out, exist_ok=True)

    theme["#info"] = {
        "version": 1,
        "name": "PortalRetro",
        "creator": "PortalOS",
        "description": "PortalRetro look for PortMaster on PortalOS: the colours "
                       "of every PortalRetro theme, CRT lines, pixel font for Pixel 16.",
        "default-scheme": "Portal",
    }

    schemes = theme["#schemes"]
    base = schemes["#base"]
    res = base["#resources"]
    res.pop("click.ogg", None)
    res["scroll.wav"] = {"name": "click"}
    theme["#base"]["font"] = "PortalSans.ttf"
    # A scheme's "#base" replaces the theme's whole "#base": Pixel 16 gets a
    # full copy with the pixel font (other languages keep their Noto fonts).
    pixel_base = copy.deepcopy(theme["#base"])
    pixel_base["font"] = "PixelifySans.ttf"

    new_schemes = {"#base": base}
    for (tid, name, top, bottom, card, card_hi, text, sub, dim, accents, scan, pixel) in THEMES:
        bg_file = f"bg_{tid}.png"
        background(os.path.join(out, bg_file), top, bottom, accents, scan)
        acc = rgb(accents[1])
        scheme = {
            "#pallet": {
                "background": rgb(top) + [255],
                "background_fade": rgb(top) + [160],
                "list_text": rgb(sub) + [255],
                "list_selected": rgb(text) + [255],
                "list_unselectable": rgb(dim) + [255],
                "button": rgb(text) + [255],
                "general_font": rgb(text),
                "download_font": rgb(text),
                "panels": rgb(card) + [235],
                # PortalRetro's focus: the accent over the focused card.
                "selection-fill": mix(rgb(card_hi), acc, 0.35) + [255],
                "secondary-selection-fill": mix(rgb(card), rgb(top), 0.5) + [200],
            },
            "#resources": {
                bg_file: {"name": "RETRO_BACKGROUND"},
                "buttons.png": {"image-mod": rgb(text)},
                "pointenfedde.png": {"image-mod": acc},
            },
        }
        if pixel:
            scheme["#base"] = pixel_base
        new_schemes[name] = scheme
    theme["#schemes"] = new_schemes

    bg = theme["#elements"]["background"]
    bg.pop("music", None)
    bg.pop("music-volume", None)
    bg["image"] = "RETRO_BACKGROUND"
    bg["image-mode"] = "stretch"

    with open(os.path.join(out, "theme.json"), "w", encoding="utf-8") as f:
        json.dump(theme, f, indent=4, ensure_ascii=False)
        f.write("\n")


if __name__ == "__main__":
    main()
