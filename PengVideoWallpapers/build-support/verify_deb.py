#!/usr/bin/env python3
"""Fail-closed DEB validation, with no extraction and no third-party dependencies."""
import argparse
import hashlib
import io
import plistlib
import struct
import tarfile
from pathlib import Path, PurePosixPath

PACKAGE = "com.penggg.videowallpapers"
VERSION = "0.1.0"
ARCH = {"rootless": "iphoneos-arm64", "roothide": "iphoneos-arm64e"}
PREFIX = {"rootless": "var/jb/", "roothide": ""}
DEPS = {"mobilesubstrate (>= 0.9.5000)", "preferenceloader", "firmware (>= 15.0)"}
BUNDLE = "Library/PreferenceBundles/PengVideoWallpapersPrefs.bundle/"
TWEAK = "Library/MobileSubstrate/DynamicLibraries/PengVideoWallpapers"
LOADER = "Library/PreferenceLoader/Preferences/PengVideoWallpapers.plist"


class Invalid(ValueError):
    pass


def need(condition, message):
    if not condition:
        raise Invalid(message)


def fields(raw):
    try:
        lines = raw.decode("utf-8").splitlines()
    except UnicodeError as e:
        raise Invalid("non-UTF8 control") from e
    out = {}
    for line in lines:
        need(bool(line) and not line[0].isspace() and ": " in line, "invalid control field/continuation")
        key, value = line.split(": ", 1)
        need(key not in out and bool(value), "duplicate/empty control field")
        out[key] = value
    return out


def ar_members(raw):
    need(raw.startswith(b"!<arch>\n"), "not a DEB/ar archive")
    offset, out = 8, {}
    while offset < len(raw):
        need(offset + 60 <= len(raw), "truncated ar header")
        header = raw[offset:offset + 60]
        need(header[58:60] == b"`\n", "invalid ar header")
        try:
            name = header[:16].decode("ascii").strip().rstrip("/")
            size = int(header[48:58])
        except (ValueError, UnicodeError) as e:
            raise Invalid("invalid ar name/size") from e
        need(name not in out and size >= 0, "duplicate ar member")
        offset += 60
        need(offset + size <= len(raw), "truncated ar member")
        out[name] = raw[offset:offset + size]
        offset += size
        if size % 2:
            need(raw[offset:offset + 1] == b"\n", "invalid ar padding")
            offset += 1
    need(set(out) == {"debian-binary", "control.tar.xz", "data.tar.xz"}, "expected exactly Debian 2.0 + xz control/data")
    need(out["debian-binary"] == b"2.0\n", "unsupported Debian version")
    return out


def tar_members(raw):
    need(len(raw) <= 64 * 1024 * 1024, "oversized compressed archive")
    files, dirs, names = {}, set(), set()
    try:
        with tarfile.open(fileobj=io.BytesIO(raw), mode="r:xz") as tf:
            total = 0
            for m in tf:
                name = m.name
                if name.startswith("./"):
                    name = name[2:]
                name = name.rstrip("/")
                if name in ("", "."):
                    need(m.isdir() and "." not in names, "invalid/duplicate tar root")
                    names.add(".")
                    continue
                p = PurePosixPath(name)
                need(not name.startswith("/") and all(x not in ("", ".", "..") for x in name.split("/")), "unsafe archive path")
                need(str(p) == name and name not in names, "duplicate/aliased archive path")
                names.add(name)
                need(m.uid == 0 and m.gid == 0, "non-root archive ownership")
                need(m.mode & 0o6022 == 0, "set-id or writable archive entry")
                need(m.isfile() or m.isdir(), "links/devices/special archive entries forbidden")
                if m.isdir():
                    dirs.add(name)
                else:
                    total += m.size
                    need(m.size <= 32 * 1024 * 1024 and total <= 64 * 1024 * 1024, "oversized payload")
                    data = tf.extractfile(m).read()
                    need(len(data) == m.size, "truncated payload")
                    files[name] = (data, m.mode)
    except (tarfile.TarError, EOFError) as e:
        raise Invalid("invalid xz tar archive") from e
    return files, dirs


def check_dependency(value, scheme):
    system = {"/usr/lib/libSystem.B.dylib", "/usr/lib/libobjc.A.dylib", "/usr/lib/libc++.1.dylib", "/usr/lib/libcompression.dylib", "/usr/lib/libz.1.dylib"}
    frameworks = {"UIKit", "Foundation", "AVFoundation", "AVKit", "Photos", "PhotosUI", "UniformTypeIdentifiers", "ImageIO", "CoreGraphics", "QuartzCore", "CoreFoundation", "CoreMedia", "CoreVideo", "AudioToolbox", "AVFAudio", "Security", "MobileCoreServices", "VideoToolbox"}
    allowed = system | {"/System/Library/Frameworks/" + x + ".framework/" + x for x in frameworks}
    allowed.add("/System/Library/PrivateFrameworks/Preferences.framework/Preferences")
    if scheme == "rootless":
        allowed |= {"/var/jb/usr/lib/libsubstrate.dylib", "@rpath/libsubstrate.dylib", "@rpath/libroot.dylib", "/var/jb/usr/lib/libroot.dylib", "@rpath/CydiaSubstrate.framework/CydiaSubstrate", "/var/jb/Library/Frameworks/CydiaSubstrate.framework/CydiaSubstrate"}
    else:
        allowed |= {"@loader_path/.jbroot/usr/lib/libsubstrate.dylib", "@loader_path/.jbroot/usr/lib/libroothide.dylib", "@loader_path/.jbroot/Library/Frameworks/CydiaSubstrate.framework/CydiaSubstrate"}
    need(value in allowed, "unapproved exact library/framework install name: " + value)


def macho(raw, scheme):
    """Require real fat arm64 + versioned arm64e; inspect every load command."""
    need(len(raw) >= 8 and raw[:4] == b"\xca\xfe\xba\xbe", "not a big-endian universal Mach-O")
    count = struct.unpack_from(">I", raw, 4)[0]
    need(count == 2 and len(raw) >= 48, "must contain exactly arm64 and arm64e slices")
    seen, ranges, summaries = set(), [], []
    for index in range(count):
        cpu, subtype, offset, size, align = struct.unpack_from(">IIIII", raw, 8 + index * 20)
        need(cpu == 0x0100000c and subtype in (0, 0x80000002), "wrong CPU or unversioned/fake arm64e ABI")
        need(subtype not in seen, "duplicate architecture")
        seen.add(subtype)
        need(align <= 20 and offset % (1 << align) == 0 and offset >= 48 and size >= 32 and offset + size <= len(raw), "invalid fat slice range/alignment")
        need(all(offset + size <= a or offset >= b for a, b in ranges), "overlapping Mach-O slices")
        ranges.append((offset, offset + size))
        data = raw[offset:offset + size]
        need(data[:4] == b"\xcf\xfa\xed\xfe", "slice is not little-endian 64-bit Mach-O")
        _, innercpu, inner_subtype, filetype, ncmds, cmdbytes, flags, reserved = struct.unpack_from("<8I", data)
        need((innercpu, inner_subtype) == (cpu, subtype), "fat/slice architecture mismatch")
        need(filetype in (6, 8) and 0 < ncmds < 2048 and 32 + cmdbytes <= size, "invalid dylib/bundle header")
        pos, mins, loads, identifiers, signed = 32, [], [], [], False
        for _ in range(ncmds):
            need(pos + 8 <= 32 + cmdbytes, "truncated load command")
            cmd, length = struct.unpack_from("<II", data, pos)
            need(length >= 8 and length % 8 == 0 and pos + length <= 32 + cmdbytes, "invalid load command bounds")
            if cmd == 0x32:  # LC_BUILD_VERSION
                need(length >= 24, "invalid build version")
                platform, minimum, sdk, tools = struct.unpack_from("<4I", data, pos + 8)
                need(platform == 2 and minimum == 0x000f0000 and sdk >= minimum, "requires iOS platform, minimum exactly 15.0 and real SDK")
                need(24 + tools * 8 <= length, "invalid build tools")
                mins.append(minimum)
            elif cmd == 0x25:  # LC_VERSION_MIN_IPHONEOS
                need(length == 16, "invalid legacy minimum command")
                minimum, sdk = struct.unpack_from("<II", data, pos + 8)
                need(minimum == 0x000f0000 and sdk >= minimum, "wrong iOS deployment version")
                mins.append(minimum)
            elif cmd in (0xC, 0xD, 0x80000018, 0x8000001F, 0x20, 0x80000023, 0x8000001C):
                need(length >= (12 if cmd == 0x8000001C else 24), "invalid dylib/rpath command")
                start = struct.unpack_from("<I", data, pos + 8)[0]
                need(12 <= start < length and b"\0" in data[pos + start:pos + length], "invalid dependency string")
                try:
                    value = data[pos + start:pos + length].split(b"\0", 1)[0].decode("utf-8")
                except UnicodeError as e:
                    raise Invalid("invalid dependency encoding") from e
                need(not any(x in value for x in ("/Users/", "/home/", "/opt/", "/tmp/", "/private/var/")), "build-host path leaked")
                if scheme == "roothide":
                    need("/var/jb" not in value and not value.endswith("/libroot.dylib"), "rootless linkage leaked into native RootHide")
                else:
                    v2_rpaths = {"@loader_path/.jbroot/Library/Frameworks", "@loader_path/.jbroot/usr/lib"}
                    need("libroothide" not in value and (".jbroot" not in value or (cmd == 0x8000001C and value in v2_rpaths)), "unapproved RootHide linkage in rootless")
                if cmd == 0x8000001C:
                    rootless_paths = {"/var/jb/Library/Frameworks", "/var/jb/usr/lib", "@loader_path/.jbroot/Library/Frameworks", "@loader_path/.jbroot/usr/lib"}
                    roothide_paths = {"@loader_path/.jbroot/Library/Frameworks", "@loader_path/.jbroot/usr/lib"}
                    need(value in (rootless_paths if scheme == "rootless" else roothide_paths), "unapproved exact rpath")
                elif cmd != 0xD:
                    check_dependency(value, scheme)
                (identifiers if cmd == 0xD else loads).append(value)
            elif cmd == 0x1D:
                need(length == 16, "invalid code signature command")
                sigoff, sigsize = struct.unpack_from("<II", data, pos + 8)
                need(sigsize > 8 and sigoff + sigsize <= len(data), "missing/invalid embedded signature")
                from code_signature import verify_signature
                need(not signed, "duplicate signature command")
                verify_signature(data, sigoff, sigsize, need)
                signed = True
            pos += length
        need(pos == 32 + cmdbytes and len(mins) == 1 and signed, "missing/ambiguous platform minimum or signature")
        need("/usr/lib/libSystem.B.dylib" in loads and "/usr/lib/libobjc.A.dylib" in loads, "exact libSystem/libobjc linkage required")
        for framework in ("Foundation", "UIKit", "AVFoundation"):
            need("/System/Library/Frameworks/" + framework + ".framework/" + framework in loads, "required framework missing: " + framework)
        summaries.append({"arch": "arm64e" if subtype else "arm64", "subtype": hex(subtype), "minimum": "15.0", "loads": loads, "id": identifiers})
    need(seen == {0, 0x80000002}, "missing native architecture")
    return summaries


def validate(path, scheme, source=None):
    path = Path(path)
    need(path.is_file() and not path.is_symlink() and path.stat().st_size <= 64 * 1024 * 1024, "invalid DEB file")
    need(path.name == f"{PACKAGE}_{VERSION}_{ARCH[scheme]}.deb", "unexpected DEB filename/version/architecture")
    members = ar_members(path.read_bytes())
    control, control_dirs = tar_members(members["control.tar.xz"])
    need("control" in control and set(control) <= {"control", "md5sums"} and not control_dirs, "maintainer scripts or unexpected control payload")
    c = fields(control["control"][0])
    need(c.get("Package") == PACKAGE and c.get("Version") == VERSION and c.get("Architecture") == ARCH[scheme], "control identity/scheme mismatch")
    need(c.get("Name") == "鹏的视频壁纸" and c.get("Section") == "Tweaks", "wrong package name/section")
    need({x.strip() for x in c.get("Depends", "").split(",")} == DEPS, "missing or unexpected package dependencies")
    prefix = PREFIX[scheme]
    need(c.get("Icon") == "file:///" + prefix + BUNDLE + "icon.png", "wrong scheme-specific control icon")
    need("kissalexandra" in c.get("Author", "") and "NSSpiral" in c.get("Author", ""), "missing upstream attribution")
    need(set(c) <= {"Package", "Name", "Version", "Architecture", "Description", "Maintainer", "Author", "Section", "Depends", "Icon", "Homepage", "Installed-Size", "Priority", "Tag"}, "unexpected control metadata")
    f, dirs = tar_members(members["data.tar.xz"])
    expected = {TWEAK + ".dylib", TWEAK + ".plist", BUNDLE + "PengVideoWallpapersPrefs", BUNDLE + "Info.plist", BUNDLE + "icon.png", LOADER,
                "usr/share/doc/" + PACKAGE + "/LICENSE", "usr/share/doc/" + PACKAGE + "/THIRD_PARTY.md"}
    allowed = {prefix + s for s in expected}
    need(set(f) == allowed or set(f) == allowed | {prefix + BUNDLE + "PkgInfo"}, "missing files, wrong scheme paths, extra executable or bundled media")
    parent_dirs = set()
    for name in f:
        parent_dirs.update(str(p) for p in PurePosixPath(name).parents if str(p) != ".")
    need(dirs <= parent_dirs, "unrelated installation directory")
    root = Path(source) if source else Path(__file__).resolve().parents[1]
    from generate_icon import png
    need(f[prefix + BUNDLE + "icon.png"][0] == png(), "missing/corrupt/non-original icon")
    filter_plist = plistlib.loads(f[prefix + TWEAK + ".plist"][0])
    need(filter_plist == {"Filter": {"Bundles": ["com.apple.springboard"]}}, "injection scope must be SpringBoard only")
    info = plistlib.loads(f[prefix + BUNDLE + "Info.plist"][0])
    need(info.get("CFBundleIdentifier") == PACKAGE + ".preferences" and info.get("CFBundleExecutable") == "PengVideoWallpapersPrefs" and info.get("NSPrincipalClass") == "PVWRootController" and info.get("MinimumOSVersion") == "15.0", "invalid Preferences bundle info")
    entry = plistlib.loads(f[prefix + LOADER][0]).get("entry", {})
    need(entry.get("bundle") == "PengVideoWallpapersPrefs" and entry.get("detail") == "PVWRootController" and entry.get("icon") == "icon.png", "invalid PreferenceLoader entry")
    for installed, local in [(TWEAK + ".plist", "PengVideoWallpapers.plist"), (LOADER, "layout/" + LOADER),
                             ("usr/share/doc/" + PACKAGE + "/LICENSE", "LICENSE"),
                             ("usr/share/doc/" + PACKAGE + "/THIRD_PARTY.md", "THIRD_PARTY.md")]:
        need(f[prefix + installed][0] == (root / local).read_bytes(), "payload does not match source: " + local)
    binaries = {}
    for rel in (TWEAK + ".dylib", BUNDLE + "PengVideoWallpapersPrefs"):
        raw, mode = f[prefix + rel]
        need(mode & 0o111 != 0, "binary is not executable")
        binaries[rel] = macho(raw, scheme)
        if rel.endswith(".dylib"):
            for sl in binaries[rel]:
                expected_id = "@loader_path/.jbroot/" + TWEAK + ".dylib" if scheme == "roothide" else "@rpath/PengVideoWallpapers.dylib"
                need(sl["id"] == [expected_id], "dylib lacks scheme-native install_name")
    return {"scheme": scheme, "file": path.name, "sha256": hashlib.sha256(path.read_bytes()).hexdigest(), "architecture": ARCH[scheme], "binaries": binaries}


if __name__ == "__main__":
    import json
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("deb", type=Path)
    p.add_argument("--scheme", choices=ARCH, required=True)
    p.add_argument("--source", type=Path)
    a = p.parse_args()
    try:
        print(json.dumps(validate(a.deb, a.scheme, a.source), indent=2))
    except (Invalid, OSError, ValueError) as e:
        raise SystemExit("DEB REJECTED: " + str(e))
