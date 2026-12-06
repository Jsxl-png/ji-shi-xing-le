#!/usr/bin/env python3
"""Original MotionWallpaper icon: a luminous portrait wallpaper with a moving horizon.
Pure Python standard library, deterministic RGBA PNG; no borrowed images or fonts.
"""
import math
import pathlib
import struct
import zlib


def rounded(x, y, cx, cy, w, h, r):
    qx = abs(x-cx)-w/2+r
    qy = abs(y-cy)-h/2+r
    return math.hypot(max(qx, 0), max(qy, 0))+min(max(qx, qy), 0)-r <= 0


def pixel(x, y):
    if not rounded(x, y, .5, .5, 1, 1, .22):
        return (0, 0, 0, 0)
    # Midnight indigo frame, tinted by an original diagonal aurora.
    glow = max(0, 1-math.hypot(x-.15, y-.14)/1.1)
    c = (int(23+29*glow), int(22+28*glow), int(61+49*glow), 255)
    if rounded(x, y, .5, .51, .64, .81, .105):
        c = (164, 202, 246, 255)
    if rounded(x, y, .5, .51, .593, .763, .085):
        t = min(1, max(0, (y-.13)/.76))
        c = (int(38+36*t), int(110+46*t), int(168+20*t), 255)
        # The moon and three distinct flowing wallpaper contours.
        if (x-.65)**2+(y-.29)**2 < .043**2:
            c = (246, 244, 220, 255)
        if y > .56 + .055*math.sin(x*8+1):
            c = (82, 103, 199, 255)
        if y > .65 + .065*math.sin(x*7-1.7):
            c = (77, 66, 159, 255)
        if y > .77 + .046*math.sin(x*9+1.4):
            c = (38, 43, 102, 255)
        # A small native-video cue, intentionally not a copied app logo.
        if .445 <= x <= .585 and abs(y-.49) <= (.585-x)*.70:
            c = (250, 252, 255, 255)
    return c


def chunk(kind, data):
    return struct.pack('>I', len(data))+kind+data+struct.pack('>I', zlib.crc32(kind+data)&0xffffffff)


def icon_png(size):
    if not isinstance(size, int) or size < 1 or size > 1024:
        raise ValueError('size must be 1..1024')
    samples = 3 if size <= 87 else 2
    rows = bytearray()
    for y in range(size):
        rows.append(0)
        for x in range(size):
            rgba = [0, 0, 0, 0]
            for sy in range(samples):
                for sx in range(samples):
                    p = pixel((x+(sx+.5)/samples)/size, (y+(sy+.5)/samples)/size)
                    for k in range(4):
                        rgba[k] += p[k]
            rows.extend(round(v/(samples*samples)) for v in rgba)
    header = struct.pack('>IIBBBBB', size, size, 8, 6, 0, 0, 0)
    return b'\x89PNG\r\n\x1a\n'+chunk(b'IHDR', header)+chunk(b'IDAT', zlib.compress(bytes(rows), 9))+chunk(b'IEND', b'')


def main():
    import argparse
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--store-icon', type=pathlib.Path, help='also export the original 512px store icon here')
    args = parser.parse_args()
    out = pathlib.Path(__file__).resolve().parent/'Resources'
    out.mkdir(exist_ok=True)
    for name, size in [('icon.png',29), ('icon@2x.png',58), ('icon@3x.png',87), ('PengMotionWallpaper-icon.png',512)]:
        p = out/name
        data = icon_png(size)
        p.write_bytes(data)
        if size == 512 and args.store_icon:
            args.store_icon.parent.mkdir(parents=True, exist_ok=True)
            args.store_icon.write_bytes(data)
        print(f'{p.name}: {size}x{size}')


if __name__ == '__main__':
    main()
