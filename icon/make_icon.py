# Voice Maker. Copyright (C) 2026 RenaudWay Corp. Free software under the GNU GPL v3 or later (see LICENSE).
# SPDX-License-Identifier: GPL-3.0-or-later
"""Draw the Voice Maker app icon: a black screen with an orange sound wave (1024 x 1024 PNG),
using only the Python standard library.

    python3 icon/make_icon.py [out.png]
"""
import math
import struct
import sys
import zlib
from pathlib import Path

N = 1024

# ---- Colours: change these, then run this script and app/make_dock_app.sh --icon-only ----
COLOURS = {
    "case_top": "#ece9e4",      # the tile, top of its gradient (warm grey)
    "case_bottom": "#d9d4cd",   # the tile, bottom
    "key_top": "#f4f3f0",       # the pill key, top: the app's Claude toggle colour
    "key_bottom": "#f0eeeb",    # the pill key, bottom (55% white over the case)
    "key_shadow": "#a39c94",    # the key's hard shadow (as on the app's keys)
    "light": "#ff6a1f",         # the orange light and the [ ] brackets
    "light_shine": "#ffdbbf",   # the small shine on the light
    "wave": "#2E2723",          # the waveform bars (ink)
    "screen_top": "#1b1817",    # the black display screen's gradient (look.css .display)
    "screen_bottom": "#0f0d0c",
}
FULL_TILE = True  # fill the whole square: macOS rounds the corners (no grey frame around it)


def hexrgb(h):
    h = h.lstrip("#")
    return tuple(int(h[i:i + 2], 16) / 255 for i in (0, 2, 4))


def cover(d, aa=1.0):
    """Signed distance (negative inside) -> coverage 0..1, anti-aliased."""
    return max(0.0, min(1.0, 0.5 - d / aa))


def rrect(x, y, cx, cy, hw, hh, r):
    qx, qy = abs(x - cx) - hw + r, abs(y - cy) - hh + r
    return math.hypot(max(qx, 0), max(qy, 0)) + min(max(qx, qy), 0) - r


def circle(x, y, cx, cy, r):
    return math.hypot(x - cx, y - cy) - r


def blend(px, col, a):
    return tuple(p * (1 - a) + c * a for p, c in zip(px, col))


# layout
CASE = (512, 512, 412, 412, 92)            # cx, cy, half w, half h, radius (macOS icon grid)
KEY = (512, 512, 330, 128, 128)            # the pill key, centred on the tile
SHADOW_DROP = 22
LED = (262, 512, 30)
WAVE_X0, WAVE_X1, WAVE_Y = 330, 790, 512
GAP = (520, 640)                            # the stretch that's cut out
BARS = 23
SPOKEN = 11  # (light-key icon only) bars already 'said' light up orange
SCREEN_WAVE_X0, SCREEN_WAVE_X1 = 236, 788   # the wave spans the black tile
# bar heights from the centre bar outwards (uniform, left matches right, flatter ends)
MIRRORED = [300, 236, 272, 188, 230, 150, 178, 112, 126, 80, 70, 44]


def bar_height(i):
    # a fixed, speech-like waveform
    return 18 + 62 * abs(math.sin(i * 1.7) * math.cos(i * 0.45)) + 10 * (i % 3)


# Shaped by hand to look like a voice wave:
# both edges taper alike (small bars at each end), peaks and dips in the middle are uneven, not a mirror image.
# v4: less "sausage", more variation between neighbouring bars, and slimmer than v3.
BLEND = [40, 74, 134, 62, 176, 92, 236, 118, 196, 72, 258, 146, 280, 98, 212, 64, 184, 108, 150, 58, 104, 68, 40]


def pixel(x, y):
    """Black like the app's display screen, with an orange sound wave."""
    px = (0.0, 0.0, 0.0)
    alpha = 0.0
    c = cover(rrect(x, y, *CASE))
    if c > 0:
        t = (y - (CASE[1] - CASE[3])) / (2 * CASE[3])
        top, bot = hexrgb(COLOURS["screen_top"]), hexrgb(COLOURS["screen_bottom"])
        col = tuple(a + (b - a) * t for a, b in zip(top, bot))
        px, alpha = blend(px, col, c), alpha + c * (1 - alpha)
    # the orange wave, with the display's soft glow
    step = (SCREEN_WAVE_X1 - SCREEN_WAVE_X0) / (BARS - 1)
    glow, bar = 0.0, 0.0
    for i in range(BARS):
        bx = SCREEN_WAVE_X0 + i * step
        if abs(x - bx) > 40:
            continue
        h = BLEND[i]                               # halfway: a spoken wave inside an even taper
        d = rrect(x, y, bx, WAVE_Y, 7, h / 2, 5)    # slimmer bars, softly rounded ends
        bar = max(bar, cover(d))
        glow = max(glow, max(0.0, 1 - max(d, 0) / 34) ** 2)
    px = blend(px, hexrgb(COLOURS["light"]), glow * 0.28 * c)
    px = blend(px, hexrgb(COLOURS["light"]), bar)
    return px, alpha


def png(path, rows):
    raw = b"".join(b"\x00" + bytes(r) for r in rows)
    chunk = lambda t, d: struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xffffffff)
    data = (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", N, N, 8, 6, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b""))
    Path(path).write_bytes(data)


def main(out):
    global CASE, pixel
    if FULL_TILE:
        k = N / (2 * CASE[2])
        CASE = (CASE[0], CASE[1], CASE[2] + 2, CASE[3] + 2, 0)
        draw = pixel
        pixel = lambda x, y: draw(512 + (x - 512) / k, 512 + (y - 512) / k)  # noqa: E731
    rows = []
    for y in range(N):
        row = bytearray()
        for x in range(N):
            (r, g, b), a = pixel(x + 0.5, y + 0.5)
            if a > 0:
                r, g, b = r / max(a, 1e-6) if a < 1 else r, g / max(a, 1e-6) if a < 1 else g, b / max(a, 1e-6) if a < 1 else b
            row += bytes((int(min(1, r) * 255 + .5), int(min(1, g) * 255 + .5),
                          int(min(1, b) * 255 + .5), int(min(1, a) * 255 + .5)))
        rows.append(row)
    png(out, rows)
    return out


if __name__ == "__main__":
    out = sys.argv[1] if len(sys.argv) > 1 else str(Path(__file__).with_name("Voice Maker icon.png"))
    print(main(out))
