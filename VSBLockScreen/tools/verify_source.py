#!/usr/bin/env python3
"""Real source/package configuration checks; does not claim device compatibility."""
import argparse
import pathlib
import plistlib
import re
from verify_package import control_fields, require


def verify(root):
    root = pathlib.Path(root)
    read = lambda p: (root / p).read_text()
    plist = lambda p: plistlib.loads((root / p).read_bytes())
    c = control_fields((root / "control").read_bytes())
    require(c["Package"] == "com.peng.vsblockscreen" and c["Version"] == "0.1.0" and c["Name"] == "鹏的锁屏视频", "incorrect project identity")
    require(plist("VSBLockScreen.plist") == {"Filter": {"Bundles": ["com.apple.springboard"]}}, "unsafe filter")
    info = plist("prefs/Resources/Info.plist")
    require(info["CFBundleExecutable"] == "VSBLockScreenPrefs" and info["NSPrincipalClass"] == "VSBRootListController", "incorrect prefs executable/principal class")
    e = plist("prefs/entry.plist")
    require(e == plist("layout/Library/PreferenceLoader/Preferences/VSBLockScreenPrefs.plist"), "entry/layout drift")
    require(e["entry"]["detail"] == info["NSPrincipalClass"] and e["entry"]["bundle"] == info["CFBundleExecutable"], "entry controller mismatch")
    items = plist("prefs/Root.plist")["items"]
    keyed = {x["key"]: x for x in items if "key" in x}
    require(set(keyed) == {"enabled", "soundEnabled", "volume"}, "non-lockscreen preference keys")
    require(keyed["enabled"]["default"] is False and keyed["soundEnabled"]["default"] is False, "unsafe defaults")
    for f in ["Tweak.x", "VSBShared.h", "prefs/VSBRootListController.m", "prefs/VSBLibraryViewController.m", "prefs/VSBPrefsSupport.m", "prefs/VSBPrefsSupport.h"]:
        text = read(f)
        require(not re.search(r'homeEnabled|lockEnabled|ncEnabled|ccEnabled|SBFloatingDock|SBHomeScreenViewController|CCUIModularControlCenter', text), "legacy region logic: " + f)
        require(not re.search(r'killall|sbreload|/var/jb|com\.yourname|VideoSpringBoardPrefs', text), "unsafe/legacy runtime path: " + f)
    hooks = re.findall(r"%hook\s+(\w+)", read("Tweak.x"))
    require(hooks == ["CSCoverSheetViewController"], "unexpected runtime injection hooks")
    pm = read("prefs/Makefile")
    require("PhotosUI" in pm and re.search(r'PRIVATE_FRAMEWORKS\s*=\s*Preferences\s*$', pm, re.M), "framework linking mismatch")
    require("VSBLockScreenPrefs_RESOURCE_FILES = Root.plist" in pm, "Root.plist not copied during make")
    files = re.search(r'^VSBLockScreenPrefs_FILES\s*=\s*(.+)$', pm, re.M)
    require(files is not None and set(files.group(1).split()) == {p.name for p in (root / "prefs").glob("*.m")}, "prefs helper missing from compile list")
    require(not (root / "prefs/Resources/Root.plist").exists(), "duplicate canonical Root.plist")
    for p in root.rglob("*"):
        if any(x in p.parts for x in (".theos", "packages", "__pycache__", ".git")):
            continue
        if p.is_file() and p.name in {"preinst", "postinst", "prerm", "postrm"}:
            raise ValueError("maintainer scripts prohibited")
    require(not (root / ".github/workflows/build.yml").exists(), "old nested workflow still present")
    print("PASS source identity, lockscreen-only hooks/keys, safe defaults, resources, framework linkage and no maintainer scripts")


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("root", nargs="?", default=pathlib.Path(__file__).resolve().parents[1])
    a = p.parse_args()
    try:
        verify(a.root)
    except (ValueError, KeyError, OSError) as exc:
        p.exit(1, "SOURCE VERIFICATION FAILED: " + str(exc) + "\n")
