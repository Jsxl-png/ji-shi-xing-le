#!/usr/bin/env python3
"""Original icon-tile dancer, drawn from geometry; no fonts/assets/dependencies.

Usage: python3 generate_icon.py --output-dir build/resources
Outputs RGBA PNGs: icon29/58/87/512.png and icon.png (58px Settings icon).
Artwork: original composition for 鹏的桌面跳舞, 鹏gg, 2026.
Deterministic: no network, metadata timestamps, private images or random input.
"""
import argparse
import math
from pathlib import Path
import struct
import zlib

MASTER = 1024


def png_bytes(size, rgba):
    def chunk(kind, data):
        return (struct.pack('>I', len(data)) + kind + data
                + struct.pack('>I', zlib.crc32(kind + data) & 0xffffffff))
    stride = size * 4
    rows = b''.join(b'\0' + rgba[y * stride:(y + 1) * stride] for y in range(size))
    return (b'\x89PNG\r\n\x1a\n'
            + chunk(b'IHDR', struct.pack('>IIBBBBB', size, size, 8, 6, 0, 0, 0))
            + chunk(b'IDAT', zlib.compress(rows, 9)) + chunk(b'IEND', b''))


def draw_master():
    n = MASTER
    pixels = bytearray(n * n * 4)
    # Indigo-to-teal atmosphere, full-bleed square for native icon masking.
    for y in range(n):
        for x in range(n):
            glow = max(0.0, 1.0 - math.hypot(x / n - .72, y / n - .22))
            i = (y * n + x) * 4
            pixels[i:i+4] = bytes((int(16 + 9 * glow), int(22 + 34 * glow),
                                    int(57 + 36 * glow), 255))

    def blend(x, y, color, coverage):
        if coverage <= 0:
            return
        a = min(1.0, coverage) * (color[3] / 255 if len(color) > 3 else 1)
        i = (y * n + x) * 4
        for c in range(3):
            pixels[i + c] = round(pixels[i + c] * (1 - a) + color[c] * a)

    def round_box(cx, cy, width, height, radius, color, angle=0):
        # Signed-distance rounded rectangle, coordinates on a 512px artboard.
        k = n / 512
        cx, cy, width, height, radius = [v * k for v in (cx, cy, width, height, radius)]
        co, si = math.cos(angle), math.sin(angle)
        extent = math.hypot(width, height) / 2 + 2
        for y in range(max(0, int(cy - extent)), min(n, int(cy + extent + 1))):
            for x in range(max(0, int(cx - extent)), min(n, int(cx + extent + 1))):
                dx, dy = x + .5 - cx, y + .5 - cy
                qx = abs(dx * co + dy * si) - width / 2 + radius
                qy = abs(-dx * si + dy * co) - height / 2 + radius
                distance = math.hypot(max(qx, 0), max(qy, 0)) + min(max(qx, qy), 0) - radius
                blend(x, y, color, .5 - distance)

    def line(x1, y1, x2, y2, width, color):
        round_box((x1+x2)/2, (y1+y2)/2, math.hypot(x2-x1, y2-y1)+width,
                  width, width/2, color, math.atan2(y2-y1, x2-x1))

    # A subtle stage, orbit strokes and two tiny original sparkle marks.
    round_box(261, 446, 287, 19, 9, (70, 218, 219, 38))
    line(100, 122, 100, 150, 5, (114, 242, 232, 160))
    line(87, 136, 113, 136, 5, (114, 242, 232, 160))
    line(405, 302, 405, 322, 4, (255, 184, 113, 180))
    line(395, 312, 415, 312, 4, (255, 184, 113, 180))
    line(72, 280, 92, 297, 5, (114, 242, 232, 90))
    line(420, 142, 440, 125, 5, (255, 184, 113, 90))

    # Skeleton links are intentionally visible between app-like abstract tiles.
    points = {
        'neck': (255, 174), 'hip': (265, 295),
        'left': (181, 218), 'left_hand': (131, 171),
        'right': (333, 188), 'right_hand': (366, 119),
        'left_knee': (208, 349), 'left_foot': (165, 410),
        'right_knee': (334, 346), 'right_foot': (367, 405),
    }
    for a, b in [('neck', 'left'), ('left', 'left_hand'), ('neck', 'right'),
                 ('right', 'right_hand'), ('neck', 'hip'), ('hip', 'left_knee'),
                 ('left_knee', 'left_foot'), ('hip', 'right_knee'), ('right_knee', 'right_foot')]:
        line(*points[a], *points[b], 15, (123, 235, 229, 175))

    def tile(x, y, size, color, angle=0):
        round_box(x, y+5, size+2, size+2, size*.25, (3, 9, 30, 100), angle)
        round_box(x, y, size, size, size*.25, color, angle)
        # A small top highlight adds depth without copying any app logo.
        round_box(x-2, y-size*.24, size*.50, 3, 1.5, (255, 255, 255, 100), angle)

    tile(255, 119, 72, (255, 192, 119), -.12)
    tile(255, 202, 59, (97, 237, 221), -.08)
    tile(262, 265, 62, (74, 205, 218), .08)
    for p, size, angle in [('left', 42, -.25), ('left_hand', 43, -.32),
                            ('right', 42, .21), ('right_hand', 43, .30),
                            ('left_knee', 46, .22), ('left_foot', 49, .12),
                            ('right_knee', 46, -.2), ('right_foot', 49, -.13)]:
        tile(*points[p], size, (114, 232, 222) if 'left' in p else (255, 178, 116), angle)
    # Friendly face belongs to this original geometric character only.
    round_box(242, 119, 6, 10, 3, (34, 43, 72), -.12)
    round_box(266, 116, 6, 10, 3, (34, 43, 72), -.12)
    line(248, 135, 263, 133, 4, (141, 78, 58))
    return pixels


def resize(master, size):
    # Area-weighted box downsampling retains narrow details at 29px.
    result = bytearray(size * size * 4)
    factor = MASTER / size
    for y in range(size):
        ya, yb = y * factor, (y+1) * factor
        for x in range(size):
            xa, xb = x * factor, (x+1) * factor
            sums = [0., 0., 0.]
            for sy in range(int(ya), math.ceil(yb)):
                wy = min(yb, sy+1) - max(ya, sy)
                for sx in range(int(xa), math.ceil(xb)):
                    weight = wy * (min(xb, sx+1) - max(xa, sx))
                    i = (sy * MASTER + sx) * 4
                    for c in range(3):
                        sums[c] += master[i+c] * weight
            i = (y * size + x) * 4
            result[i:i+4] = bytes([round(v / (factor * factor)) for v in sums] + [255])
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output-dir', type=Path, default=Path(__file__).resolve().parent / 'Resources')
    args = parser.parse_args()
    args.output_dir.mkdir(parents=True, exist_ok=True)
    master = draw_master()
    for size in (29, 58, 87, 512):
        data = png_bytes(size, resize(master, size))
        path = args.output_dir / ('icon%d.png' % size)
        path.write_bytes(data)
        print('%s: %d x %d, %d bytes' % (path, size, size, len(data)))
        if size == 58:
            (args.output_dir / 'icon.png').write_bytes(data)


if __name__ == '__main__':
    main()
