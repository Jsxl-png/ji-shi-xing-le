#!/usr/bin/env python3
"""Original purple toggle icon, shared by Settings and package storefronts.
Pure Python PNG rasterizer: no downloaded artwork, fonts or external packages.
"""
import argparse, math, pathlib, struct, zlib

ICON_STYLE = 'purple-toggle-v1'
SETTINGS_ICONS = [('icon.png', 29), ('icon@2x.png', 58), ('icon@3x.png', 87)]

def _chunk(kind, data):
    return struct.pack('>I', len(data)) + kind + data + struct.pack('>I', zlib.crc32(kind + data) & 0xffffffff)

def _pill(x, y, half_segment, radius):
    return math.hypot(max(abs(x) - half_segment, 0), y) <= radius

def _pixel(x, y):
    # All dimensions are in the same 29pt design space at every output density.
    qx = max(abs(x) - 8, 0); qy = max(abs(y) - 8, 0)
    if qx*qx + qy*qy > 6.5**2:
        return None
    t = min(1, max(0, (x+y+29)/58))
    color = (round(51-30*t), round(33-18*t), round(83-46*t))
    # Fine inset rim on the dark rounded-square background.
    if math.hypot(max(abs(x)-8, 0), max(abs(y)-8, 0)) > 6.23:
        color = (86, 64, 120)
    if _pill(x, y-1.0, 5, 6.7):
        color = (20, 10, 39)
    if _pill(x, y, 5, 6.5):
        u = min(1, max(0, (x+11.5)/23))
        v = min(1, max(0, (y+6.5)/13))
        color = (round(139+50*u-12*v), round(81+53*u-9*v), round(245+9*u-15*v))
        # Soft highlight across the upper edge of the track.
        if -5.6 < y < -5.2 and abs(x) < 6:
            color = (193, 149, 255)
    # Small ON mark, distinct from the circular thumb even at 29px.
    if math.hypot(x+5.7, max(abs(y)-1.45, 0)) < .63:
        color = (238, 221, 255)
    if math.hypot(x-5.8, y-.6) < 5.55:
        color = (96, 53, 156)
    r = math.hypot(x-5.8, y+.25)
    if r < 5.35:
        u = min(1, max(0, (y+5.6)/10.7))
        color = (round(255-20*u), round(255-23*u), round(255-8*u))
        if r > 5.12:
            color = (226, 207, 252)
    # Tiny four-point glints communicate motion without becoming an eye logo.
    for sx, sy, radius in [(-8.7, -9.4, 1.15), (8.7, 9.4, .8)]:
        if abs(x-sx)+abs(y-sy) < radius:
            color = (205, 173, 255)
    return color

def icon_png(size):
    if not isinstance(size, int) or isinstance(size, bool) or not 16 <= size <= 1024:
        raise ValueError('Icon size must be an integer from 16 to 1024')
    aa = 4 if size <= 128 else 2
    raw = bytearray(); count = aa*aa
    for py in range(size):
        raw.append(0)
        for px in range(size):
            red = green = blue = opaque = 0
            for dy in range(aa):
                y = (py+(dy+.5)/aa)*29/size-14.5
                for dx in range(aa):
                    x = (px+(dx+.5)/aa)*29/size-14.5
                    color = _pixel(x, y)
                    if color is not None:
                        opaque += 1; red += color[0]; green += color[1]; blue += color[2]
            # Straight-alpha PNG; average only covered samples to avoid dark fringes.
            raw.extend((round(red/opaque), round(green/opaque), round(blue/opaque), round(255*opaque/count)) if opaque else (0, 0, 0, 0))
    return b'\x89PNG\r\n\x1a\n'+_chunk(b'IHDR', struct.pack('>IIBBBBB', size, size, 8, 6, 0, 0, 0))+_chunk(b'IDAT', zlib.compress(bytes(raw), 9))+_chunk(b'IEND', b'')

def generate(output, store_icon=None):
    output = pathlib.Path(output); output.mkdir(parents=True, exist_ok=True)
    for name, size in SETTINGS_ICONS:
        (output/name).write_bytes(icon_png(size)); print(f'{name}: {size} x {size}')
    if store_icon is not None:
        dest = pathlib.Path(store_icon); dest.parent.mkdir(parents=True, exist_ok=True)
        dest.write_bytes(icon_png(512)); print('Store icon: 512 x 512, same purple-toggle-v1 artwork')

if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('output', nargs='?', default=pathlib.Path(__file__).resolve().parent/'generated')
    parser.add_argument('--store-icon', help='Optional 512px storefront PNG output path')
    args = parser.parse_args(); generate(args.output, args.store_icon)
