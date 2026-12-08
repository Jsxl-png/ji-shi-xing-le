#!/usr/bin/env python3
"""Targeted source/static gates for this plugin, not simulated UIKit/device tests."""
import argparse
import hashlib
import plistlib
import re
from pathlib import Path
from verify_deb import fields, need, PACKAGE
from generate_icon import png

REQUIRED = {
    "Shared/PVWShared.m": ["PVWReadPreferences", "PVWWritePreferences", "CFPreferencesSynchronize", "kCFPreferencesAnyHost", 'CFSTR("mobile")', "O_NOFOLLOW", "PVWIsValidVideoID", 'com.penggg.videowallpapers.media'],
    "Preferences/PVWMediaStore.m": ["importVideoAtURL:", "deleteVideoWithID:", "updatePosterForVideoID:", "DISPATCH_QUEUE_SERIAL", "startAccessingSecurityScopedResource", "stopAccessingSecurityScopedResource", "O_NOFOLLOW", "AVAssetImageGenerator", '@"LockVideoID"', '@"HomeVideoID"'],
    "Preferences/PVWRootController.m": ["PVWReadPreferences", "PVWWritePreferences", '@"Lock"', '@"Home"', '@"Enabled"', '@"SoundEnabled"', '@"Volume"', "stringByAppendingString", "volumeCancelled:"],
    "Preferences/PVWMediaControllers.m": ["PHPickerViewController", "PHPickerFilter.videosFilter", "UIDocumentPickerViewController", "UTTypeMovie", "AVPlayerViewController", "AVAssetImageGenerator", "UISlider", "UIAlertActionStyleCancel", "UIAlertActionStyleDestructive", "updatePosterForVideoID:", "busy"],
    "Runtime/Tweak.xm": ["%hook SBIconController", "%hook CSCoverSheetViewController", "PVWReadPreferences", "PVWVideoURLForID", "PVWPosterURLForID", "AVPlayerLayer", "generation", "weak", "removeObserver", "removeFromSuperlayer", "AVAudioSessionInterruptionNotification", "displayOn"],
}
HEADERS = ["Shared/PVWShared.h", "Preferences/PVWRootController.h", "Preferences/PVWMediaControllers.h", "Preferences/PVWMediaStore.h"]


def verify(root):
    root = Path(root)
    for rel in ("tests/test_build.py", "tests/fixtures.py", "build-support/verify_deb.py", "build-support/code_signature.py", "build-support/assemble_release.py", "build-support/build_info.py", "build-support/publish_release.py"):
        need((root / rel).is_file() and not (root / rel).is_symlink(), "missing mandatory gate/test input: " + rel)
    for rel in HEADERS + list(REQUIRED):
        path = root / rel
        need(path.is_file() and not path.is_symlink(), "required actual source missing: " + rel)
        text = path.read_text()
        need(len(text) > 100, "empty source/stub: " + rel)
        for token in REQUIRED.get(rel, []):
            need(token in text, rel + " lacks safety/API contract: " + token)
        need(not re.search(r"#error|IMPLEMENT_ME|PLACEHOLDER_IMPLEMENTATION", text), "unfinished source: " + rel)
    shared = (root / "Shared/PVWShared.m").read_text()
    for key in ("Enabled", "LockEnabled", "HomeEnabled", "LockSoundEnabled", "HomeSoundEnabled"):
        need(re.search(r'@"' + key + r'"\s*:\s*@NO', shared) is not None, "unsafe new-install default: " + key)
    for key in ("LockVolume", "HomeVolume"):
        need(re.search(r'@"' + key + r'"\s*:\s*@0\.35', shared) is not None, "unexpected volume default")
    make = (root / "Makefile").read_text()
    prefs = (root / "Preferences/Makefile").read_text()
    for token in ("Runtime/Tweak.xm Shared/PVWShared.m", "arm64 arm64e", "iphone:clang:16.5:15.0", "rootless roothide"):
        need(token in make, "invalid native Makefile: " + token)
    for token in ("PVWRootController.m", "PVWMediaControllers.m", "PVWMediaStore.m", "../Shared/PVWShared.m", "PhotosUI", "UniformTypeIdentifiers", "AVKit", "Preferences"):
        need(token in prefs, "missing real preferences build input: " + token)
    need("PhotosUI" not in make and "after-install::" not in make, "runtime framework scope/automatic install command")
    for rel in ("PengVideoWallpapers.plist", "Preferences/Resources/Info.plist", "layout/Library/PreferenceLoader/Preferences/PengVideoWallpapers.plist"):
        plistlib.loads((root / rel).read_bytes())
    need(plistlib.loads((root / "PengVideoWallpapers.plist").read_bytes()) == {"Filter": {"Bundles": ["com.apple.springboard"]}}, "overbroad injection")
    need((root / "Preferences/Resources/icon.png").read_bytes() == png(), "non-original or stale icon")
    need(hashlib.sha256((root / "LICENSE").read_bytes()).hexdigest() == "3972dc9744f6499f0f9b2dbf76696f2ae7ad8af9b23dde66d6af86c9dfb36986", "full upstream GPLv3 COPYING must be retained")
    third = (root / "THIRD_PARTY.md").read_text()
    need(all(x in third for x in ("kissalexandra", "NSSpiral", "GPL-3.0-only")), "missing attribution")
    c = fields((root / "control").read_bytes())
    need(c.get("Package") == PACKAGE and c.get("Version") == "0.1.0", "wrong package identity")
    for path in root.rglob("*"):
        if any(part in (".theos", "packages", "__pycache__", ".git") for part in path.relative_to(root).parts):
            continue
        need(not path.is_symlink(), "source symlinks forbidden")
        need(path.suffix.lower() not in (".deb", ".dylib", ".mp4", ".mov", ".m4v", ".mp3"), "prebuilt binary or media in source")
    return True


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--root", type=Path, default=Path(__file__).resolve().parents[1])
    a = p.parse_args()
    verify(a.root)
    print("PASS: actual new-source static contracts (not device execution)")
