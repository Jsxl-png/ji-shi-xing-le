"""Small SYNTHETIC archive/ABI fixtures; never a compiler output or release artifact."""
import hashlib
import io
import plistlib
import struct
import tarfile
from pathlib import Path
import sys
ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "build-support"))
import verify_deb as v
from generate_icon import png


def string_command(cmd, value):
    raw = value.encode() + b"\0"
    length = (24 + len(raw) + 7) & ~7
    return struct.pack("<6I", cmd, length, 24, 0, 0, 0) + raw + bytes(length - 24 - len(raw))


def binary(scheme="rootless", is_bundle=False, minimum=0xf0000, subtype=0x80000002):
    slices = []
    for sub in (0, subtype):
        cmds = struct.pack("<6I", 0x32, 24, 2, minimum, 0x100500, 0)
        for dep in ("/System/Library/Frameworks/Foundation.framework/Foundation", "/System/Library/Frameworks/UIKit.framework/UIKit", "/System/Library/Frameworks/AVFoundation.framework/AVFoundation", "/usr/lib/libSystem.B.dylib", "/usr/lib/libobjc.A.dylib"):
            cmds += string_command(0xc, dep)
        n = 7
        if not is_bundle:
            name = "@loader_path/.jbroot/" + v.TWEAK + ".dylib" if scheme == "roothide" else "@rpath/PengVideoWallpapers.dylib"
            cmds += string_command(0xd, name)
            n += 1
        off = 32 + len(cmds) + 16
        # A tiny ad-hoc CodeDirectory, only for parser tests. Not executable code.
        identifier = b"synthetic-fixture\0"
        hash_offset = 44 + len(identifier)
        cdsize = hash_offset + 32
        sigsize = 20 + cdsize
        cmds += struct.pack("<4I", 0x1d, 16, off, sigsize)
        header = struct.pack("<8I", 0xfeedfacf, 0x100000c, sub, 8 if is_bundle else 6, n, len(cmds), 0, 0)
        content = header + cmds
        cd = struct.pack(">9I4BI", 0xfade0c02, cdsize, 0x20001, 2, hash_offset, 44, 0, 1, off, 32, 2, 0, 12, 0) + identifier + hashlib.sha256(content).digest()
        signature = struct.pack(">5I", 0xfade0cc0, sigsize, 1, 0, 20) + cd
        slices.append(content + signature)
    out = bytearray(struct.pack(">II", 0xcafebabe, 2) + bytes(40))
    for i, data in enumerate(slices):
        while len(out) % 8:
            out.append(0)
        offset = len(out)
        out.extend(data)
        struct.pack_into(">5I", out, 8 + i * 20, 0x100000c, (0, subtype)[i], offset, len(data), 3)
    return bytes(out)


def tar(files):
    output = io.BytesIO()
    with tarfile.open(fileobj=output, mode="w:xz") as tf:
        for name, value in files.items():
            data, mode = value if isinstance(value, tuple) else (value, 0o644)
            entry = tarfile.TarInfo("./" + name)
            entry.size, entry.mode = len(data), mode
            tf.addfile(entry, io.BytesIO(data))
    return output.getvalue()


def ar(members):
    out = bytearray(b"!<arch>\n")
    for name, data in members.items():
        out.extend(f"{name + '/':<16}{0:<12}{0:<6}{0:<6}{'100644':<8}{len(data):<10}`\n".encode())
        out.extend(data)
        if len(data) % 2:
            out.extend(b"\n")
    return bytes(out)


def package(path, scheme="rootless", change_control=None, change_files=None):
    control = v.fields((ROOT / "control").read_bytes())
    control["Architecture"] = v.ARCH[scheme]
    control["Icon"] = "file:///" + v.PREFIX[scheme] + v.BUNDLE + "icon.png"
    if change_control:
        change_control(control)
    prefix = v.PREFIX[scheme]
    files = {prefix + v.TWEAK + ".dylib": (binary(scheme), 0o755),
             prefix + v.TWEAK + ".plist": (ROOT / "PengVideoWallpapers.plist").read_bytes(),
             prefix + v.BUNDLE + "PengVideoWallpapersPrefs": (binary(scheme, True), 0o755),
             prefix + v.BUNDLE + "Info.plist": (ROOT / "Preferences/Resources/Info.plist").read_bytes(),
             prefix + v.BUNDLE + "icon.png": png(),
             prefix + v.LOADER: (ROOT / ("layout/" + v.LOADER)).read_bytes()}
    for name in ("LICENSE", "THIRD_PARTY.md"):
        files[prefix + "usr/share/doc/" + v.PACKAGE + "/" + name] = (ROOT / name).read_bytes()
    if change_files:
        change_files(files)
    ctr = "".join(k + ": " + value + "\n" for k, value in control.items()).encode()
    path.write_bytes(ar({"debian-binary": b"2.0\n", "control.tar.xz": tar({"control": ctr}), "data.tar.xz": tar(files)}))
    return path
