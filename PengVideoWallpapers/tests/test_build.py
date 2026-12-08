import io
import json
import shutil
import struct
import tarfile
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch
from fixtures import ROOT, v, binary, package, tar, ar
import verify_source
import prepare_variant
import assemble_release
import publish_release


class ActualSourceTests(unittest.TestCase):
    def test_final_actual_source_contract(self):
        self.assertTrue(verify_source.verify(ROOT))

    def test_missing_real_source_fails(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp) / "source"
            shutil.copytree(ROOT, root, ignore=shutil.ignore_patterns("__pycache__", ".theos", "packages"))
            (root / "Runtime/Tweak.xm").unlink()
            with self.assertRaises(v.Invalid):
                verify_source.verify(root)

    def test_safe_default_regression_fails(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp) / "source"
            shutil.copytree(ROOT, root, ignore=shutil.ignore_patterns("__pycache__", ".theos", "packages"))
            p = root / "Shared/PVWShared.m"
            p.write_text(p.read_text().replace('@"Enabled":@NO', '@"Enabled":@YES'))
            with self.assertRaises(v.Invalid):
                verify_source.verify(root)

    def test_native_metadata_is_source_only(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            for f in ("control", "LICENSE", "THIRD_PARTY.md"):
                shutil.copyfile(ROOT / f, root / f)
            prepare_variant.prepare(root, "roothide")
            data = v.fields((root / "control").read_bytes())
            self.assertEqual(data["Architecture"], "iphoneos-arm64e")
            self.assertNotIn("/var/jb", data["Icon"])
            prepare_variant.prepare(root, "rootless")
            self.assertEqual(v.fields((root / "control").read_bytes())["Architecture"], "iphoneos-arm64")
            self.assertEqual((root / "layout/usr/share/doc" / v.PACKAGE / "LICENSE").read_bytes(), (ROOT / "LICENSE").read_bytes())


class MachOTests(unittest.TestCase):
    def test_both_native_synthetic_formats(self):
        for scheme in v.ARCH:
            self.assertEqual([x["arch"] for x in v.macho(binary(scheme), scheme)], ["arm64", "arm64e"])

    def test_unversioned_arm64e_rejected(self):
        with self.assertRaises(v.Invalid):
            v.macho(binary(subtype=2), "rootless")

    def test_wrong_minimum_rejected(self):
        for minimum in (0xe0000, 0xf0100, 0x100000):
            with self.subTest(minimum=minimum), self.assertRaises(v.Invalid):
                v.macho(binary(minimum=minimum), "rootless")

    def test_thin_binary_rejected(self):
        with self.assertRaises(v.Invalid):
            v.macho(b"\xcf\xfa\xed\xfe" + bytes(100), "rootless")

    def test_subtype_patched_after_signing_rejected(self):
        raw = bytearray(binary())
        # Change matching fat+inner headers to ABI-v2 from a correctly signed
        # ABI-v2 fixture via header flag mutation; CodeDirectory must reject.
        offset = struct.unpack_from(">I", raw, 8 + 20 + 8)[0]
        struct.pack_into("<I", raw, offset + 24, 1)
        with self.assertRaisesRegex(v.Invalid, "changed after signing"):
            v.macho(bytes(raw), "rootless")

    def test_wrong_native_paths_rejected(self):
        with self.assertRaises(v.Invalid):
            v.macho(binary("roothide"), "rootless")

    def test_slice_header_mismatch_rejected(self):
        raw = bytearray(binary())
        offset = struct.unpack_from(">I", raw, 16)[0]
        struct.pack_into("<I", raw, offset + 8, 0x80000002)
        with self.assertRaises(v.Invalid):
            v.macho(bytes(raw), "rootless")

    def test_truncation_rejected(self):
        with self.assertRaises(v.Invalid):
            v.macho(binary()[:-10], "rootless")


class ArchiveTests(unittest.TestCase):
    def test_positive_synthetic_packages(self):
        with tempfile.TemporaryDirectory() as tmp:
            for scheme, arch in v.ARCH.items():
                path = Path(tmp) / f"{v.PACKAGE}_{v.VERSION}_{arch}.deb"
                package(path, scheme)
                self.assertEqual(v.validate(path, scheme)["architecture"], arch)

    def test_dependency_relabeling_rejected(self):
        with tempfile.TemporaryDirectory() as tmp:
            p = Path(tmp) / f"{v.PACKAGE}_{v.VERSION}_{v.ARCH['rootless']}.deb"
            package(p, change_control=lambda c: c.update(Depends="firmware (>= 15.0)"))
            with self.assertRaises(v.Invalid):
                v.validate(p, "rootless")

    def test_bundled_media_rejected(self):
        with tempfile.TemporaryDirectory() as tmp:
            p = Path(tmp) / f"{v.PACKAGE}_{v.VERSION}_{v.ARCH['rootless']}.deb"
            package(p, change_files=lambda f: f.update({"var/jb/video.mp4": b"private"}))
            with self.assertRaises(v.Invalid):
                v.validate(p, "rootless")

    def test_corrupt_icon_rejected(self):
        with tempfile.TemporaryDirectory() as tmp:
            p = Path(tmp) / f"{v.PACKAGE}_{v.VERSION}_{v.ARCH['rootless']}.deb"
            package(p, change_files=lambda f: f.update({v.PREFIX['rootless'] + v.BUNDLE + 'icon.png': b'wrong'}))
            with self.assertRaises(v.Invalid):
                v.validate(p, "rootless")

    def test_duplicate_control_rejected(self):
        with self.assertRaises(v.Invalid):
            v.fields(b"Package: first\nPackage: second\n")

    def test_ar_extra_member_rejected(self):
        with self.assertRaises(v.Invalid):
            v.ar_members(ar({"debian-binary": b"2.0\n", "control.tar.xz": b"", "data.tar.xz": b"", "other": b""}))

    def test_tar_traversal_rejected(self):
        with self.assertRaises(v.Invalid):
            v.tar_members(tar({"../bad": b"evil"}))

    def test_tar_symlink_rejected(self):
        out = io.BytesIO()
        with tarfile.open(fileobj=out, mode="w:xz") as tf:
            m = tarfile.TarInfo("./bad")
            m.type, m.linkname = tarfile.SYMTYPE, "/etc/passwd"
            tf.addfile(m)
        with self.assertRaises(v.Invalid):
            v.tar_members(out.getvalue())

    def test_tar_duplicate_alias_rejected(self):
        out = io.BytesIO()
        with tarfile.open(fileobj=out, mode="w:xz") as tf:
            for name in ("./same", "same"):
                m = tarfile.TarInfo(name)
                m.size = 1
                tf.addfile(m, io.BytesIO(b"x"))
        with self.assertRaises(v.Invalid):
            v.tar_members(out.getvalue())

    def test_dpkg_root_directory_accepted(self):
        out = io.BytesIO()
        with tarfile.open(fileobj=out, mode="w:xz") as tf:
            m = tarfile.TarInfo(".")
            m.type, m.mode = tarfile.DIRTYPE, 0o755
            tf.addfile(m)
        self.assertEqual(v.tar_members(out.getvalue()), ({}, set()))


class PublicationTests(unittest.TestCase):
    def test_exact_system_dependency_names(self):
        for scheme in v.ARCH:
            v.check_dependency("/usr/lib/libSystem.B.dylib", scheme)
            v.check_dependency("/usr/lib/libobjc.A.dylib", scheme)
            for bad in ("/usr/lib/libfake.dylib", "/usr/lib/libobjc.dylib", "/System/Library/Frameworks/Fake.framework/Fake", "@rpath/libfake.dylib"):
                with self.subTest(scheme=scheme, bad=bad), self.assertRaises(v.Invalid):
                    v.check_dependency(bad, scheme)

    def test_four_assets_assemble_and_revalidate_positive(self):
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            for scheme, arch in v.ARCH.items():
                incoming = base / scheme
                incoming.mkdir()
                p = package(incoming / f"{v.PACKAGE}_{v.VERSION}_{arch}.deb", scheme)
                url, pin = assemble_release.PINS[scheme]
                evidence = dict(schema=1, source_commit="a" * 40, repository="Jsxl-png/ji-shi-xing-le", scheme=scheme, run_id="1", run_attempt="1", theos_repository=url, theos_commit=pin, sdk_commit=assemble_release.SDK_PIN, package=v.validate(p, scheme), sdk_settings_sha256="b" * 64)
                for key in ("compiler", "xcode", "host", "ldid", "gmake", "dpkg", "submodules", "sdk_version"):
                    evidence[key] = "SYNTHETIC TEST EVIDENCE, NOT BUILD OUTPUT"
                (incoming / "native-info.json").write_text(json.dumps(evidence))
            output = base / "release"
            assemble_release.assemble(base / "rootless", base / "roothide", output, "a" * 40, "1", "1")
            self.assertEqual(len(publish_release.release_files(output, "a" * 40)), 4)
            self.assertEqual(len((output / "SHA256SUMS").read_text().splitlines()), 3)
            with self.assertRaises(v.Invalid):
                publish_release.release_files(output, "c" * 40)
            info = output / "build-info.json"
            info.write_text(info.read_text() + " ")
            with self.assertRaises(v.Invalid):
                publish_release.release_files(output, "a" * 40)

    def test_no_input_fails_assembly(self):
        with tempfile.TemporaryDirectory() as tmp:
            with self.assertRaises(v.Invalid):
                assemble_release.assemble(tmp, tmp, Path(tmp) / "out", "a" * 40, "1", "1")

    def test_existing_output_fails(self):
        with tempfile.TemporaryDirectory() as tmp:
            with self.assertRaises(v.Invalid):
                assemble_release.assemble(tmp, tmp, tmp, "a" * 40, "1", "1")

    def test_incomplete_assets_fail(self):
        with tempfile.TemporaryDirectory() as tmp:
            with self.assertRaises(v.Invalid):
                publish_release.release_files(tmp, "a" * 40)

    def test_publisher_without_explicit_ci_authorization_never_calls_network(self):
        with patch.dict("os.environ", {}, clear=True), patch.object(publish_release, "gh") as network:
            with self.assertRaises(v.Invalid):
                publish_release.publish(Path("absent"), "a" * 40, "peng-videowallpapers-build-1-1")
            network.assert_not_called()


if __name__ == "__main__":
    unittest.main()
