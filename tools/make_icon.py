#!/usr/bin/env python3
"""Generates the 1024px opaque DayForge app icon (pure Python, no dependencies)."""
import math
import struct
import sys
import zlib

N = 1024


def smooth(edge0, edge1, x):
    t = max(0.0, min(1.0, (x - edge0) / (edge1 - edge0)))
    return t * t * (3 - 2 * t)


def mix(a, b, t):
    return tuple(a[i] + (b[i] - a[i]) * t for i in range(3))


def flame(u, v, scale, cx, top, bottom, sway):
    """Signed coverage of a flame shape; v runs top (tip) to bottom."""
    t = (v - top) / (bottom - top)
    if t <= 0 or t >= 1:
        return 0.0
    if t < 0.68:
        half = scale * (t / 0.68) ** 1.35
    else:
        half = scale * math.sqrt(max(0.0, 1 - ((t - 0.68) / 0.32) ** 2))
    center = cx + sway * math.sin(math.pi * t * 1.15) * (1 - t)
    return smooth(-0.004, 0.004, half - abs(u - center))


INK = (20, 18, 31)
VIOLET = (108, 77, 255)
EMBER = (255, 106, 26)
GOLD = (255, 176, 32)
WHITE = (255, 244, 214)

rows = []
for y in range(N):
    v = y / N
    row = bytearray([0])
    for x in range(N):
        u = x / N
        # Background: deep ink with violet glow bottom-right, ember glow top-left.
        d_v = math.hypot(u - 0.85, v - 0.95)
        d_e = math.hypot(u - 0.2, v - 0.1)
        c = mix(INK, VIOLET, max(0.0, 1 - d_v / 0.9) ** 2 * 0.75)
        c = mix(c, EMBER, max(0.0, 1 - d_e / 0.7) ** 2 * 0.35)
        # Halo behind the flame.
        halo = max(0.0, 1 - math.hypot(u - 0.5, v - 0.56) / 0.42) ** 2
        c = mix(c, EMBER, halo * 0.35)
        # Outer flame: gold to ember vertical gradient.
        outer = flame(u, v, 0.3, 0.5, 0.14, 0.86, 0.07)
        if outer > 0:
            g = mix(GOLD, EMBER, smooth(0.2, 0.9, v))
            c = mix(c, g, outer)
        # Inner flame.
        inner = flame(u, v, 0.15, 0.5, 0.40, 0.84, 0.04)
        if inner > 0:
            c = mix(c, WHITE, inner * (0.9 - 0.4 * smooth(0.5, 0.84, v)))
        row.extend(int(round(max(0, min(255, k)))) for k in c)
    rows.append(bytes(row))

raw = b"".join(rows)


def chunk(tag, data):
    body = tag + data
    return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body) & 0xFFFFFFFF)


png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", N, N, 8, 2, 0, 0, 0)) \
    + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b"")
out = sys.argv[1] if len(sys.argv) > 1 else "icon.png"
with open(out, "wb") as f:
    f.write(png)
print("wrote", out, len(png), "bytes")
