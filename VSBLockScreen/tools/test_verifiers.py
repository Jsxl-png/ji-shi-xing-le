#!/usr/bin/env python3
"""Small negative-fixture suite for the actual parsers; never build evidence."""
import io
import pathlib
import struct
import tarfile
import tempfile
import unittest
from prepare_control import prepare
from verify_package import ar_members, control_fields, inspect_macho, tar_members


def thin(scheme="roothide", sub=0x80000002, version=15 << 16, signed=True, prefs=False, kind=6, rpath_bad=False):
    def string(cmd, value):
        start = 12 if cmd == 0x8000001c else 24
        text = value.encode() + b"\0"
        size = (start + len(text) + 7) & ~7
        return struct.pack("<III", cmd, size, start) + bytes(start - 12) + text + bytes(size - start - len(text))
    target = "VSBLockScreenPrefs.bundle/VSBLockScreenPrefs" if prefs else "VSBLockScreen.dylib"
    install = "/Library/PreferenceBundles/" if prefs else "/Library/MobileSubstrate/DynamicLibraries/"
    if scheme == "roothide":
        ident = ("/Library/PreferenceBundles/" + target) if prefs else ("@loader_path/.jbroot" + install + target)
    else:
        ident = ("/var/jb/Library/PreferenceBundles/" + target) if prefs else ("@rpath/" + target)
    cmds = [string(0xd, ident), struct.pack("<6I", 0x32, 24, 2, version, 16 << 16, 0)]
    if scheme == "roothide":
        cmds += [string(0xc, "@loader_path/.jbroot/usr/lib/libroothide.dylib")]
    else:
        cmds += [string(0x8000001c, p) for p in ["/var/jb/Library/Frameworks", "/var/jb/usr/lib", "@loader_path/.jbroot/Library/Frameworks", "/tmp/bad" if rpath_bad else "@loader_path/.jbroot/usr/lib"]]
    blob = struct.pack(">7I", 0xfade0cc0, 28, 1, 0, 20, 0xfade0c02, 8)
    if signed:
        off = 32 + sum(map(len, cmds)) + 16
        cmds += [struct.pack("<4I", 0x1d, 16, off, len(blob))]
    return struct.pack("<8I", 0xfeedfacf, 0x100000c, sub, kind, len(cmds), sum(map(len, cmds)), 0, 0) + b"".join(cmds) + (blob if signed else b"")


def fat(a, b):
    off = 48
    return b"\xca\xfe\xba\xbe" + struct.pack(">I", 2) + struct.pack(">5I", 0x100000c, 0, off, len(a), 0) + struct.pack(">5I", 0x100000c, 0x80000002, off + len(a), len(b), 0) + a + b


class ParserTests(unittest.TestCase):
    def test_native_roothide(self):
        self.assertEqual(inspect_macho(thin(), "roothide")[0]["arch"], "arm64e")
    def test_prefs_is_dylib6(self):
        self.assertEqual(inspect_macho(thin(prefs=True), "roothide", True)[0]["type"], 6)
    def test_rootless_legitimate_jbroot_rpaths(self):
        data = fat(thin("rootless", 0), thin("rootless"))
        self.assertEqual(len(inspect_macho(data, "rootless")), 2)
    def test_old_raw2_abi_rejected(self):
        with self.assertRaisesRegex(ValueError, "ABI"):
            inspect_macho(thin(sub=2), "roothide")
    def test_unsigned_rejected(self):
        with self.assertRaisesRegex(ValueError, "CodeDirectory"):
            inspect_macho(thin(signed=False), "roothide")
    def test_wrong_minos_rejected(self):
        with self.assertRaisesRegex(ValueError, "minimum"):
            inspect_macho(thin(version=14 << 16), "roothide")
    def test_elf_rejected(self):
        with self.assertRaises(ValueError):
            inspect_macho(b"\x7fELF" + bytes(100), "roothide")
    def test_relocatable_object_rejected(self):
        with self.assertRaises(ValueError):
            inspect_macho(thin(kind=1), "roothide")
    def test_bad_rpath_rejected(self):
        with self.assertRaisesRegex(ValueError, "rpaths"):
            inspect_macho(fat(thin("rootless", 0, rpath_bad=True), thin("rootless", rpath_bad=True)), "rootless")
    def test_duplicate_control_rejected(self):
        with self.assertRaises(ValueError):
            control_fields(b"Package: a\nPackage: b\n")
    def test_traversal_rejected(self):
        buf = io.BytesIO()
        with tarfile.open(fileobj=buf, mode="w") as archive:
            m = tarfile.TarInfo("../escape")
            m.size = 1
            archive.addfile(m, io.BytesIO(b"x"))
        with self.assertRaises(ValueError):
            tar_members("data.tar", buf.getvalue())
    def test_duplicate_ar_rejected(self):
        h = b"x/".ljust(16) + b"0".ljust(12) + b"0".ljust(6) + b"0".ljust(6) + b"644".ljust(8) + b"0".ljust(10) + b"`\n"
        with self.assertRaises(ValueError):
            ar_members(b"!<arch>\n" + h + h)
    def test_no_architecture_relabel(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = pathlib.Path(tmp) / "control"
            original = "Architecture: iphoneos-arm64\nDepends: mobilesubstrate\n"
            path.write_text(original)
            with self.assertRaises(ValueError):
                prepare(path, "roothide")
            self.assertEqual(path.read_text(), original)
    def test_roothide_dependency_idempotent(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = pathlib.Path(tmp) / "control"
            path.write_text("Architecture: iphoneos-arm64e\nDepends: mobilesubstrate\n")
            prepare(path, "roothide")
            prepare(path, "roothide")
            self.assertEqual(path.read_text().count("roothide (>= 0.0.9)"), 1)


if __name__ == "__main__":
    unittest.main(verbosity=2)
