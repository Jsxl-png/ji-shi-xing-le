#!/usr/bin/env python3
"""Original geometric play/wing wallpaper icon; deterministic, no image dependencies."""
import argparse
import struct
import zlib
from pathlib import Path


def png(size=120):
    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xffffffff)
    rows = bytearray()
    for y in range(size):
        rows.append(0)
        for x in range(size):
            u, v = x / size, y / size
            # Own geometric artwork, no copied logos, photographs or video frames.
            color = (int(25 + 40 * v), int(75 + 55 * u), int(180 + 45 * v), 255)
            if .27 < u < .78 and abs(v - .5) < (u - .27) * .54:
                color = (135, 233, 255, 255)
            if .39 < u < .70 and abs(v - .50) < (.70 - u) * .62:
                color = (255, 255, 255, 255)
            rows.extend(color)
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", size, size, 8, 6, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(bytes(rows), 9)) + chunk(b"IEND", b"")


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--check", action="store_true")
    a = p.parse_args()
    path = Path(__file__).resolve().parents[1] / "Preferences/Resources/icon.png"
    expected = png()
    if a.check:
        if not path.is_file() or path.read_bytes() != expected:
            raise SystemExit("original icon missing or stale")
    else:
        path.write_bytes(expected)
    print("original icon:", path.name, len(expected), "bytes")
