"""Draws the 1024x1024 app icon (stopwatch-shaped reticle) as a PNG, no dependencies."""
import math, struct, sys, zlib

N = 1024
BG = (17, 17, 17)
AMBER = (255, 184, 51)
GREEN = (89, 242, 115)
cx, cy = 512, 560

def color_at(x, y):
    dx, dy = x - cx, y - cy
    r = math.hypot(dx, dy)
    # stopwatch crown + button
    if 462 <= x <= 562 and 118 <= y <= 178: return AMBER
    if 492 <= x <= 532 and 178 <= y <= 205: return AMBER
    # outer ring
    if 335 <= r <= 380: return AMBER
    # crosshair with a center gap
    if (abs(dx) <= 9 and 70 <= abs(dy) <= 300) or (abs(dy) <= 9 and 70 <= abs(dx) <= 300): return AMBER
    # mil hash marks on the vertical stem (below center) in green
    for k in range(1, 5):
        if abs(dy - 60 * k - 40) <= 7 and abs(dx) <= 38 and dy > 0: return GREEN
    if r <= 22: return GREEN
    return BG

rows = []
for y in range(N):
    row = bytearray(b"\x00")
    for x in range(N):
        row += bytes(color_at(x, y))
    rows.append(bytes(row))
raw = b"".join(rows)

def chunk(tag, data):
    c = tag + data
    return struct.pack(">I", len(data)) + c + struct.pack(">I", zlib.crc32(c) & 0xFFFFFFFF)

png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", N, N, 8, 2, 0, 0, 0)) \
    + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b"")
for path in sys.argv[1:]:
    open(path, "wb").write(png)
