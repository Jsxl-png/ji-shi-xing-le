#!/usr/bin/env python3
"""Prepare source metadata only; never transform compiled binaries or packages."""
import argparse
from pathlib import Path

ARCH = {"rootless": "iphoneos-arm64", "roothide": "iphoneos-arm64e"}
PREFIX = {"rootless": "var/jb/", "roothide": ""}


def prepare(root, scheme):
    path = Path(root) / "control"
    lines = path.read_text().splitlines()
    updates = {"Architecture": ARCH[scheme],
               "Icon": "file:///" + PREFIX[scheme] + "Library/PreferenceBundles/PengVideoWallpapersPrefs.bundle/icon.png"}
    for key, value in updates.items():
        matches = [i for i, s in enumerate(lines) if s.startswith(key + ":")]
        if len(matches) != 1:
            raise ValueError("missing/duplicate control field " + key)
        lines[matches[0]] = key + ": " + value
    path.write_text("\n".join(lines) + "\n")
    import shutil
    docs = Path(root) / "layout/usr/share/doc/com.penggg.videowallpapers"
    docs.mkdir(parents=True, exist_ok=True)
    for filename in ("LICENSE", "THIRD_PARTY.md"):
        shutil.copyfile(Path(root) / filename, docs / filename)


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--root", type=Path, default=Path(__file__).resolve().parents[1])
    p.add_argument("--scheme", choices=ARCH, required=True)
    a = p.parse_args()
    prepare(a.root, a.scheme)
