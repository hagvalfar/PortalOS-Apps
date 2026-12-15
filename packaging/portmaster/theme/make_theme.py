#!/usr/bin/env python3
"""Builds the PortalOS theme for PortMaster from PortMaster's own default
theme (same layout, so it keeps working with PortMaster's theme engine):
XMB wave background, PortalOS font and sounds, XMB colours, no menu music.

    make_theme.py <default_theme/theme.json> <out theme.json>
"""
import json
import sys

TEXT = [235, 240, 255]
ACCENT = [120, 224, 255]      # accent_color of the PortalOS default theme


def main():
    src, out = sys.argv[1], sys.argv[2]
    with open(src, encoding="utf-8") as f:
        theme = json.load(f)

    theme["#info"] = {
        "version": 1,
        "name": "PortalOS",
        "creator": "PortalOS",
        "description": "XMB look for PortMaster on PortalOS: blue waves, "
                       "PortalOS font and sounds.",
        "default-scheme": "PortalOS",
    }

    schemes = theme["#schemes"]
    base = schemes["#base"]
    res = base["#resources"]
    res.pop("click.ogg", None)
    res["scroll.wav"] = {"name": "click"}
    res["background.png"] = {}
    theme["#schemes"] = {
        "#base": base,
        "PortalOS": {
            "#pallet": {
                "background": [2, 8, 48, 255],
                "background_fade": [0, 4, 30, 150],
                "list_text": TEXT + [255],
                "list_selected": ACCENT + [255],
                "list_unselectable": [255, 120, 120, 255],
                "button": TEXT + [255],
                "general_font": TEXT,
                "download_font": [255, 255, 255],
                "panels": [0, 12, 70, 150],
                "selection-fill": [40, 120, 230, 150],
                "secondary-selection-fill": [0, 20, 90, 90],
            },
            "#resources": {
                "buttons.png": {"image-mod": TEXT},
                "pointenfedde.png": {"image-mod": ACCENT},
            },
        },
    }

    theme["#base"]["font"] = "PortalSans.ttf"

    bg = theme["#elements"]["background"]
    bg.pop("music", None)
    bg.pop("music-volume", None)
    bg["image"] = "background.png"
    bg["image-mode"] = "stretch"

    with open(out, "w", encoding="utf-8") as f:
        json.dump(theme, f, indent=4, ensure_ascii=False)
        f.write("\n")


if __name__ == "__main__":
    main()
