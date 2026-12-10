#!/usr/bin/env python3
"""Strict, standard-library .deb/Mach-O gate. Synthetic parser tests are not builds."""
import argparse
import hashlib
import io
import json
import lzma
import pathlib
import plistlib
import re
import struct
import subprocess
import sys
import tarfile
import tempfile


def require(ok, message):
    if not ok:
        raise ValueError(message)


def ar_members(data):
    require(data[:8] == b"!<arch>\n", "not a Debian ar archive")
    pos, result = 8, {}
    while pos < len(data):
        h = data[pos:pos + 60]
        require(len(h) == 60 and h[58:] == b"`\n", "invalid ar header")
        name = h[:16].decode("ascii").strip().rstrip("/")
        size = int(h[48:58])
        require(size >= 0 and pos + 60 + size <= len(data), "truncated ar member")
        require(name not in result and "/" not in name, "duplicate/extended ar member")
        result[name] = data[pos + 60:pos + 60 + size]
        pos += 60 + size + size % 2
    require(pos == len(data), "invalid ar padding")
    return result


def tar_members(name, data):
    if name.endswith((".xz", ".lzma")):
        data = lzma.decompress(data)
    result, seen = {}, set()
    with tarfile.open(fileobj=io.BytesIO(data), mode="r:*") as archive:
        for m in archive:
            name = m.name
            while name.startswith("./"):
                name = name[2:]
            require(not name.startswith("/") and ".." not in name.split("/"), "unsafe tar path")
            if not name:
                continue
            require(name not in seen, "duplicate tar member")
            seen.add(name)
            require(m.isdir() or m.isfile(), "links/devices not allowed")
            require(not (m.mode & 0o6000), "setid permission not allowed")
            if m.isfile():
                require(m.size < 32 * 1024 * 1024, "unexpected large package member")
                result[name] = archive.extractfile(m).read()
    return result


def control_fields(data):
    fields = {}
    for line in data.decode("utf-8").splitlines():
        if not line:
            continue
        require(":" in line and not line.startswith((" ", "\t")), "invalid control line")
        key, value = line.split(":", 1)
        require(key not in fields, "duplicate control field")
        fields[key] = value.strip()
    return fields


def macho_slices(data):
    require(len(data) >= 32, "short Mach-O")
    magic = data[:4]
    if magic == b"\xcf\xfa\xed\xfe":
        return [data]
    require(magic == b"\xca\xfe\xba\xbe", "not Mach-O64/fat (ELF and raw objects forbidden)")
    count = struct.unpack_from(">I", data, 4)[0]
    require(1 <= count <= 2 and len(data) >= 8 + count * 20, "invalid fat header")
    slices, ranges = [], []
    for i in range(count):
        cpu, sub, off, size, align = struct.unpack_from(">IIIII", data, 8 + i * 20)
        require(off >= 8 + count * 20 and size >= 32 and off + size <= len(data), "invalid fat slice bounds")
        require(align <= 20 and off % (1 << align) == 0, "fat alignment")
        require(all(off + size <= a or b <= off for a, b in ranges), "overlapping fat slices")
        part = data[off:off + size]
        require(part[:4] == b"\xcf\xfa\xed\xfe" and struct.unpack_from("<II", part, 4) == (cpu, sub), "fat/slice header mismatch")
        slices.append(part)
        ranges.append((off, off + size))
    return slices


def inspect_macho(data, scheme, prefs=False):
    result = []
    for part in macho_slices(data):
        magic, cpu, sub, kind, ncmds, total, flags, reserved = struct.unpack_from("<8I", part)
        require(cpu == 0x100000c and kind == 6, "expected arm64 MH_DYLIB (Theos prefs default is also MH_DYLIB=6)")
        base = sub & 0xffffff
        require(base in (0, 2), "unexpected CPU subtype")
        if base == 2:
            require(sub & 0x80000000, "arm64e old/raw2 ABI rejected; Xcode modern ABI marker missing")
        arch = "arm64e" if base == 2 else "arm64"
        require(0 < ncmds < 2048 and 32 + total <= len(part), "invalid load commands")
        pos, end = 32, 32 + total
        ids, deps, rpaths, minimum, signed = [], [], [], [], False
        for _ in range(ncmds):
            require(pos + 8 <= end, "truncated load command")
            cmd, size = struct.unpack_from("<II", part, pos)
            require(size >= 8 and size % 8 == 0 and pos + size <= end, "bad load command size")
            if cmd in (0xd, 0xc, 0x80000018, 0x8000001f, 0x8000001c):
                offset = struct.unpack_from("<I", part, pos + 8)[0]
                require(12 <= offset < size, "invalid dylib/rpath string offset")
                raw = part[pos + offset:pos + size]
                require(b"\0" in raw, "unterminated path")
                value = raw.split(b"\0", 1)[0].decode()
                (ids if cmd == 0xd else rpaths if cmd == 0x8000001c else deps).append(value)
            elif cmd == 0x32:
                require(size >= 24, "short build version")
                platform, version = struct.unpack_from("<II", part, pos + 8)
                require(platform == 2, "not iOS device platform")
                minimum.append(version)
            elif cmd == 0x25:
                minimum.append(struct.unpack_from("<I", part, pos + 8)[0])
            elif cmd == 0x1d:
                off, length = struct.unpack_from("<II", part, pos + 8)
                require(length >= 20 and off + length <= len(part), "invalid signature bounds")
                blob = part[off:off + length]
                sigmagic, siglen, count = struct.unpack_from(">III", blob)
                require(sigmagic == 0xfade0cc0 and 12 <= siglen <= length and 0 < count < 64 and 12 + 8 * count <= siglen, "invalid embedded signature")
                for j in range(count):
                    slot, at = struct.unpack_from(">II", blob, 12 + 8 * j)
                    require(at + 8 <= siglen, "signature index out of bounds")
                    cmagic, clen = struct.unpack_from(">II", blob, at)
                    require(clen >= 8 and at + clen <= siglen, "invalid signature subblob")
                    if slot == 0 and cmagic == 0xfade0c02:
                        signed = True
            pos += size
        require(pos == end, "load command total mismatch")
        require(minimum == [15 << 16], "expected exactly iOS minimum 15.0")
        require(signed, "missing CodeDirectory; native CI also runs codesign verification")
        require(len(ids) == 1, "expected one dylib ID")
        target = "VSBLockScreenPrefs.bundle/VSBLockScreenPrefs" if prefs else "VSBLockScreen.dylib"
        install = "/Library/PreferenceBundles/" if prefs else "/Library/MobileSubstrate/DynamicLibraries/"
        if scheme == "roothide":
            expected_id = ("/Library/PreferenceBundles/" + target) if prefs else ("@loader_path/.jbroot" + install + target)
            require(ids == [expected_id], "wrong native install name")
            if not prefs:
                require("@loader_path/.jbroot/usr/lib/libroothide.dylib" in deps, "missing native libroothide dependency")
            require(not any("/var/jb" in p for p in ids + deps + rpaths), "rootless path leaked into RootHide")
        else:
            expected_id = ("/var/jb/Library/PreferenceBundles/" + target) if prefs else ("@rpath/" + target)
            require(ids == [expected_id], "wrong rootless install name")
            require(not any("libroothide" in p for p in deps), "RootHide dependency in ordinary rootless")
            if not prefs:
                expected = {"/var/jb/Library/Frameworks", "/var/jb/usr/lib", "@loader_path/.jbroot/Library/Frameworks", "@loader_path/.jbroot/usr/lib"}
                require(set(rpaths) == expected, "missing/unexpected rootless v1/v2 rpaths")
        for p in ids + deps + rpaths:
            require(not any(bad in p for bad in ("/tmp/", "/Users/", "/home/", "raw2", "linux")), "build-host path leaked")
        for p in deps:
            require(p.startswith(("/System/Library/", "/usr/lib/", "@rpath/", "@loader_path/.jbroot/")), "unexpected dependency path")
        result.append({"arch": arch, "subtype": hex(sub), "type": kind, "minOS": "15.0", "id": ids[0], "dependencies": deps, "rpaths": rpaths, "embedded_signature": True})
    expected_archs = ["arm64e"] if scheme == "roothide" else ["arm64", "arm64e"]
    require(sorted(x["arch"] for x in result) == expected_archs, "incorrect/missing/duplicate architecture slices")
    return result


def verify(path, scheme, native=False, source=None):
    raw = pathlib.Path(path).read_bytes()
    members = ar_members(raw)
    controls = [n for n in members if n.startswith("control.tar")]
    datas = [n for n in members if n.startswith("data.tar")]
    require(members.get("debian-binary") == b"2.0\n" and len(controls) == len(datas) == 1 and len(members) == 3, "unexpected Debian archive members")
    control = tar_members(controls[0], members[controls[0]])
    require(set(control) <= {"control", "md5sums"} and "control" in control, "maintainer scripts or unknown control member forbidden")
    c = control_fields(control["control"])
    arch = "iphoneos-arm64e" if scheme == "roothide" else "iphoneos-arm64"
    for key, value in {"Package": "com.peng.vsblockscreen", "Name": "鹏的锁屏视频", "Version": "0.1.0", "Architecture": arch}.items():
        require(c.get(key) == value, "incorrect control " + key)
    deps = [x.strip() for x in c.get("Depends", "").split(",")]
    expected_deps = {"mobilesubstrate", "preferenceloader", "firmware (>= 15.0)"}
    if scheme == "roothide":
        expected_deps.add("roothide (>= 0.0.9)")
    require(len(deps) == len(expected_deps) and set(deps) == expected_deps, "incorrect scheme dependencies")
    data = tar_members(datas[0], members[datas[0]])
    prefix = "var/jb/" if scheme == "rootless" else ""
    tweak = prefix + "Library/MobileSubstrate/DynamicLibraries/VSBLockScreen"
    bundle = prefix + "Library/PreferenceBundles/VSBLockScreenPrefs.bundle/"
    entry = prefix + "Library/PreferenceLoader/Preferences/VSBLockScreenPrefs.plist"
    required = {tweak + ".dylib", tweak + ".plist", bundle + "VSBLockScreenPrefs", bundle + "Info.plist", bundle + "Root.plist", entry}
    require(set(data) == required, "unexpected/missing payload files: " + str(sorted(set(data) ^ required)))
    plists = {n: plistlib.loads(b) for n, b in data.items() if n.endswith(".plist")}
    require(plists[tweak + ".plist"] == {"Filter": {"Bundles": ["com.apple.springboard"]}}, "unsafe injection filter")
    info = plists[bundle + "Info.plist"]
    for key, value in {"CFBundleIdentifier": "com.peng.vsblockscreen.prefs", "CFBundleExecutable": "VSBLockScreenPrefs", "NSPrincipalClass": "VSBRootListController", "MinimumOSVersion": "15.0", "CFBundlePackageType": "BNDL"}.items():
        require(info.get(key) == value, "incorrect bundle " + key)
    e = plists[entry]["entry"]
    require(e.get("bundle") == "VSBLockScreenPrefs" and e.get("detail") == "VSBRootListController" and e.get("isController") is True, "incorrect PreferenceLoader entry")
    require(isinstance(plists[bundle + "Root.plist"].get("items"), list), "invalid Root.plist items")
    if source:
        source = pathlib.Path(source)
        for packaged, original in [(bundle + "Root.plist", "prefs/Root.plist"), (bundle + "Info.plist", "prefs/Resources/Info.plist"), (entry, "prefs/entry.plist"), (tweak + ".plist", "VSBLockScreen.plist")]:
            require(plists[packaged] == plistlib.loads((source / original).read_bytes()), "packaged plist differs from source: " + original)
    binaries = {}
    for name, prefs in [(tweak + ".dylib", False), (bundle + "VSBLockScreenPrefs", True)]:
        binaries[name] = inspect_macho(data[name], scheme, prefs)
        if native:
            require(sys.platform == "darwin", "native signature verification requires macOS")
            with tempfile.TemporaryDirectory() as d:
                binary = pathlib.Path(d) / pathlib.Path(name).name
                binary.write_bytes(data[name])
                subprocess.run(["codesign", "--verify", "--strict", "--all-architectures", str(binary)], check=True)
    return {"package": pathlib.Path(path).name, "sha256": hashlib.sha256(raw).hexdigest(), "scheme": scheme, "control": c, "payload": sorted(data), "binaries": binaries, "native_codesign_verified": native}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("package")
    parser.add_argument("--scheme", required=True, choices=("rootless", "roothide"))
    parser.add_argument("--native", action="store_true")
    parser.add_argument("--source", type=pathlib.Path)
    parser.add_argument("--json", type=pathlib.Path)
    args = parser.parse_args()
    try:
        result = verify(args.package, args.scheme, args.native, args.source)
        text = json.dumps(result, ensure_ascii=False, indent=2) + "\n"
        if args.json:
            args.json.write_text(text)
        print(text, end="")
    except (ValueError, KeyError, OSError, struct.error, subprocess.CalledProcessError) as exc:
        parser.exit(1, "PACKAGE VERIFICATION FAILED: " + str(exc) + "\n")
