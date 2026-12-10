#!/usr/bin/env python3
"""Generates the opaque DayForge app icon (pure Python, no dependencies).

Usage: make_icon.py [output.png] [size]    (size defaults to 1024; use 256 for a quick preview)

The flame is drawn from cubic Bezier outlines and rasterised with exact horizontal
coverage plus vertical sub-sampling, so edges stay smooth at every size.
"""
import math
import random
import struct
import sys
import zlib

SIZE = int(sys.argv[2]) if len(sys.argv) > 2 else 1024

INK = (14, 12, 22)
INDIGO = (48, 30, 116)
VIOLET = (108, 77, 255)
EMBER = (255, 106, 26)
GOLD = (255, 176, 32)
CORAL = (240, 62, 112)
CREAM = (255, 247, 226)

# Outer flame, clockwise from the tip. Each segment is (start, control 1, control 2, end).
FLAME = [
    ((0.560, 0.090), (0.600, 0.250), (0.790, 0.350), (0.790, 0.585)),
    ((0.790, 0.585), (0.790, 0.760), (0.670, 0.870), (0.500, 0.870)),
    ((0.500, 0.870), (0.330, 0.870), (0.210, 0.760), (0.210, 0.585)),
    ((0.210, 0.585), (0.210, 0.460), (0.260, 0.400), (0.325, 0.295)),
    ((0.325, 0.295), (0.335, 0.385), (0.372, 0.448), (0.430, 0.410)),
    ((0.430, 0.410), (0.478, 0.372), (0.515, 0.230), (0.560, 0.090)),
]

# Hot core, a smaller teardrop anchored to the bottom of the flame.
CORE = [
    ((0.510, 0.470), (0.520, 0.560), (0.650, 0.600), (0.650, 0.715)),
    ((0.650, 0.715), (0.650, 0.790), (0.585, 0.835), (0.500, 0.835)),
    ((0.500, 0.835), (0.415, 0.835), (0.350, 0.790), (0.350, 0.715)),
    ((0.350, 0.715), (0.350, 0.620), (0.480, 0.570), (0.510, 0.470)),
]

# Floating embers: (x, y, radius).
SPARKS = [(0.735, 0.215, 0.021), (0.815, 0.335, 0.012), (0.262, 0.205, 0.013)]


def smooth(edge0, edge1, x):
    t = max(0.0, min(1.0, (x - edge0) / (edge1 - edge0)))
    return t * t * (3 - 2 * t)


def mix(a, b, t):
    return (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t)


def contour(segments, steps=64):
    points = []
    for p0, p1, p2, p3 in segments:
        for i in range(steps):
            t = i / steps
            m = 1 - t
            points.append((
                m ** 3 * p0[0] + 3 * m * m * t * p1[0] + 3 * m * t * t * p2[0] + t ** 3 * p3[0],
                m ** 3 * p0[1] + 3 * m * m * t * p1[1] + 3 * m * t * t * p2[1] + t ** 3 * p3[1],
            ))
    return points


def polygon_mask(points, n, sub=6):
    """Per-row coverage (0..1) of a closed polygon given in unit coordinates."""
    edges = []
    for i, (px, py) in enumerate(points):
        qx, qy = points[(i + 1) % len(points)]
        x0, y0, x1, y1 = px * n, py * n, qx * n, qy * n
        if y0 == y1:
            continue
        if y0 > y1:
            x0, y0, x1, y1 = x1, y1, x0, y0
        edges.append((y0, y1, x0, (x1 - x0) / (y1 - y0)))
    top = max(0, int(math.floor(min(e[0] for e in edges))))
    bottom = min(n - 1, int(math.ceil(max(e[1] for e in edges))))
    rows = [None] * n
    weight = 1.0 / sub
    for y in range(top, bottom + 1):
        cover = None
        for s in range(sub):
            sy = y + (s + 0.5) / sub
            xs = sorted(x0 + (sy - y0) * k for (y0, y1, x0, k) in edges if y0 <= sy < y1)
            for i in range(0, len(xs) - 1, 2):
                a, b = max(0.0, xs[i]), min(float(n), xs[i + 1])
                if b <= a:
                    continue
                if cover is None:
                    cover = [0.0] * n
                ia, ib = int(a), int(b)
                if ia == ib:
                    cover[ia] += (b - a) * weight
                else:
                    cover[ia] += (ia + 1 - a) * weight
                    for x in range(ia + 1, ib):
                        cover[x] += weight
                    if ib < n:
                        cover[ib] += (b - ib) * weight
        rows[y] = cover
    return rows


def render(n):
    outer = polygon_mask(contour(FLAME), n)
    core = polygon_mask(contour(CORE), n)
    rng = random.Random(2026)
    aa = 1.4 / n
    rows = []
    for y in range(n):
        v = (y + 0.5) / n
        base = mix(INDIGO, INK, smooth(0.0, 1.0, v))
        outer_row, core_row = outer[y], core[y]
        row = bytearray([0])
        for x in range(n):
            u = (x + 0.5) / n
            c = base
            # Cool light from the top right, warm forge glow behind the flame.
            c = mix(c, VIOLET, max(0.0, 1 - math.hypot(u - 0.80, v - 0.0) / 0.90) ** 2 * 0.42)
            c = mix(c, EMBER, max(0.0, 1 - math.hypot(u - 0.5, v - 0.64) / 0.54) ** 2.2 * 0.46)
            c = mix(c, GOLD, max(0.0, 1 - math.hypot(u - 0.5, v - 0.74) / 0.30) ** 2 * 0.22)
            edge = math.hypot(u - 0.5, v - 0.5) * 1.4142
            shade = 1 - 0.20 * smooth(0.55, 1.0, edge)
            c = (c[0] * shade, c[1] * shade, c[2] * shade)

            if outer_row is not None and outer_row[x] > 0:
                t = (v - 0.09) / (0.87 - 0.09)
                fill = mix(mix(GOLD, EMBER, smooth(0.0, 0.55, t)), CORAL, smooth(0.55, 1.0, t))
                fill = mix(fill, CREAM, 0.16 * (1 - smooth(0.2, 0.8, u)) * (1 - 0.5 * t))
                c = mix(c, fill, min(1.0, outer_row[x]))
            if core_row is not None and core_row[x] > 0:
                t = (v - 0.47) / (0.835 - 0.47)
                fill = mix(GOLD, CREAM, smooth(0.0, 0.85, t))
                c = mix(c, fill, min(1.0, core_row[x]) * (0.70 + 0.28 * t))
            for sx, sy, radius in SPARKS:
                if abs(u - sx) < radius + 0.01 and abs(v - sy) < radius + 0.01:
                    cover = 1 - smooth(radius - aa, radius + aa, math.hypot(u - sx, v - sy))
                    if cover > 0:
                        c = mix(c, mix(GOLD, CREAM, 0.35), cover * 0.95)

            noise = (rng.random() - 0.5) * 1.6
            row.extend(int(max(0, min(255, round(k + noise)))) for k in c)
        rows.append(bytes(row))
    return b"".join(rows)


def chunk(tag, data):
    body = tag + data
    return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body) & 0xFFFFFFFF)


def png(n, raw):
    # Colour type 2 (RGB, no alpha): App Store Connect rejects icons with an alpha channel.
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", n, n, 8, 2, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b""))


if __name__ == "__main__":
    out = sys.argv[1] if len(sys.argv) > 1 else "icon.png"
    data = png(SIZE, render(SIZE))
    with open(out, "wb") as f:
        f.write(data)
    print("wrote", out, len(data), "bytes")
