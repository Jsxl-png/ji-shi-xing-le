#!/usr/bin/env python3
"""Scheme dependency injection. Never relabel or convert a package."""
import pathlib
import sys


def prepare(path, scheme):
    if scheme not in {"rootless", "roothide"}:
        raise ValueError("unsupported scheme")
    lines = pathlib.Path(path).read_text().splitlines()
    expected = "iphoneos-arm64e" if scheme == "roothide" else "iphoneos-arm64"
    if f"Architecture: {expected}" not in lines:
        raise ValueError("native scheme did not generate expected architecture")
    positions = [i for i, line in enumerate(lines) if line.startswith("Depends:")]
    if len(positions) != 1:
        raise ValueError("expected one Depends field")
    i = positions[0]
    if scheme == "roothide" and "roothide (>= 0.0.9)" not in lines[i]:
        lines[i] += ", roothide (>= 0.0.9)"
    pathlib.Path(path).write_text("\n".join(lines) + "\n")


if __name__ == "__main__":
    prepare(*sys.argv[1:])
