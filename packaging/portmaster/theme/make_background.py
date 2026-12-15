#!/usr/bin/env python3
"""Draws the PortalOS background of the PortMaster theme: the classic XMB
blue (#0012BD -> #2FE0FE, PortalOS default theme) darkened so text stays
readable, with three soft silk waves. Standard library only.

    make_background.py <out.png> [width height]
"""
import math
import struct
import sys
import zlib

DARK = (2, 8, 48)          # top left
MID = (0, 18, 189)         # wave_primary of the PortalOS default theme
LIGHT = (47, 224, 254)     # wave_secondary


def lerp(a, b, t):
    return a + (b - a) * t


def mix(c1, c2, t):
    return tuple(lerp(x, y, t) for x, y in zip(c1, c2))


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


def main():
    out = sys.argv[1]
    w = int(sys.argv[2]) if len(sys.argv) > 2 else 1280
    h = int(sys.argv[3]) if len(sys.argv) > 3 else 720
    # (centre as fraction of height, amplitude, wavelength in widths, phase,
    #  thickness, brightness)
    waves = [
        (0.62, 0.060, 1.15, 0.3, 0.018, 0.55),
        (0.66, 0.045, 0.85, 2.1, 0.010, 0.40),
        (0.70, 0.070, 1.45, 4.0, 0.030, 0.22),
    ]
    rows = []
    for y in range(h):
        fy = y / h
        row = bytearray()
        for x in range(w):
            fx = x / w
            # Diagonal gradient, darkest top left, deep XMB blue bottom right.
            t = min(1.0, max(0.0, 0.55 * fx + 0.65 * fy - 0.1))
            base = mix(DARK, MID, t * 0.55)
            glow = 0.0
            for cy, amp, wl, ph, thick, bright in waves:
                wy = cy + amp * math.sin(2 * math.pi * fx / wl + ph)
                d = (fy - wy) / thick
                glow += bright * math.exp(-d * d)
                # Faint sheen below each wave, like the XMB silk.
                if fy > wy:
                    glow += 0.05 * bright * math.exp(-(fy - wy) * 9)
            glow = min(glow, 1.0)
            c = mix(base, LIGHT, glow * 0.75)
            row += bytes(int(min(255, max(0, v))) for v in c)
        rows.append(row)
    png(out, w, h, rows)


if __name__ == "__main__":
    main()
