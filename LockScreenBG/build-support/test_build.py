#!/usr/bin/env python3
"""Offline validator regression. Synthetic Mach-O/DEB fixtures are NOT native builds.

Stdlib-only except the explicitly skipped real dpkg-deb normalization integration.
Run: python3 -m unittest -v test_build.py; python3 -O -m unittest -v test_build.py
Set TMPDIR to an owned evidence directory to confine all temporary writes.
No network, package installation, device execution, or release/pending operations.
"""
import sys
sys.dont_write_bytecode = True
import ast
import hashlib
import io
import json
import os
from pathlib import Path
import plistlib
import shutil
import struct
import subprocess
import tarfile
import tempfile
import unittest
from unittest.mock import patch
import zipfile

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
sys.path.insert(0, str(HERE))
import prepare_variant as pv
import verify_package as vp
import verify_source as vs
import normalize_package as np
import assemble as asm

FIXTURE_NOTICE = b'SYNTHETIC VALIDATOR FIXTURE ONLY - NOT A NATIVE BUILD OR RELEASE\0'
CHECKS = 0


def require(condition, message):
    """Never use Python assert: every check remains active under python -O."""
    global CHECKS
    CHECKS += 1
    if not condition:
        raise AssertionError(message)


def rejected(fn, reason):
    """Only the intended validator ValueError counts; fixture/OS errors must fail."""
    try:
        fn()
    except ValueError as exc:
        require(reason in str(exc), 'wrong rejection: %r, wanted %r' % (str(exc), reason))
        return
    raise AssertionError('validator ACCEPTED negative control: ' + reason)


def sha(data):
    return hashlib.sha256(data).hexdigest()


def dylib_command(cmd, name):
    raw = name.encode() + b'\0'
    size = (24 + len(raw) + 7) & ~7
    return struct.pack('<6I', cmd, size, 24, 0, 0, 0) + raw + bytes(size - 24 - len(raw))


def rpath_command(name):
    raw = name.encode() + b'\0'
    size = (12 + len(raw) + 7) & ~7
    return struct.pack('<3I', 0x8000001C, size, 12) + raw + bytes(size - 12 - len(raw))


def fixture_code_directory(body, htype, page_shift):
    """A real SHA1/SHA256 hash layout for synthetic non-executable code pages."""
    require(htype in (1, 2), 'fixture hash type')
    digest = hashlib.sha1 if htype == 1 else hashlib.sha256
    hsize = digest().digest_size
    page_size = 1 << page_shift
    slots = (len(body) + page_size - 1) // page_size
    ident = b'offline.synthetic.not.native\0'
    hash_off = 44 + len(ident)
    hashes = b''.join(digest(body[n:n+page_size]).digest() for n in range(0, len(body), page_size))
    cd_size = hash_off + slots * hsize
    cd = struct.pack('>9I4B I', 0xFADE0C02, cd_size, 0x20001, 2,
                     hash_off, 44, 0, slots, len(body), hsize, htype, 0, page_shift, 0) + ident + hashes
    require(len(cd) == cd_size, 'fixture CodeDirectory size')
    return cd


def fixture_superblob(body, signature_slots, page_shift):
    index_size = 12 + len(signature_slots) * 8
    index, blobs = b'', b''
    for slot, htype in signature_slots:
        cd = fixture_code_directory(body, htype, page_shift)
        index += struct.pack('>II', slot, index_size + len(blobs))
        blobs += cd
    return struct.pack('>III', 0xFADE0CC0, index_size + len(blobs), len(signature_slots)) + index + blobs


def signed_slice(scheme, marker, subtype, dependencies=None, install_name=None,
                 minimum=0xF0000, signature=True, page_shift=12, rpaths=(),
                 signature_slots=((0, 2),)):
    """Fabricate parser structure + SHA256 CodeDirectory; no compiler/native claim."""
    deps = ['/usr/lib/libobjc.A.dylib'] if dependencies is None else list(dependencies)
    if dependencies is None and scheme == 'roothide':
        deps.append('@loader_path/.jbroot/usr/lib/libroothide.dylib')
    if install_name is None:
        if marker == 'LSBGRootListController':
            install_name = (('/var/jb' if scheme == 'rootless' else '') +
                            '/Library/PreferenceBundles/LockScreenBGPrefs.bundle/LockScreenBGPrefs')
        else:
            install_name = ('@rpath/LockScreenBG.dylib' if scheme == 'rootless' else
                            '@loader_path/.jbroot/Library/MobileSubstrate/DynamicLibraries/LockScreenBG.dylib')
    cmds = [dylib_command(0xD, install_name)]
    cmds += [dylib_command(0xC, name) for name in deps]
    cmds += [rpath_command(name) for name in rpaths]
    cmds.append(struct.pack('<6I', 0x32, 24, 2, minimum, minimum, 0))
    off = 8192
    sig_size = len(fixture_superblob(bytes(off), signature_slots, page_shift))
    if signature:
        cmds.append(struct.pack('<4I', 0x1D, 16, off, sig_size))
    segment_size = 152
    class_offset = 32 + sum(map(len, cmds)) + segment_size
    classes = marker.encode() + b'\0' + FIXTURE_NOTICE
    segment = struct.pack('<II16sQQQQIIII', 0x19, segment_size, b'__TEXT',
                          0, off, 0, off, 7, 5, 1, 0)
    segment += struct.pack('<16s16sQQIIIIIIII', b'__objc_classname', b'__TEXT',
                           0, len(classes), class_offset, 0, 0, 0, 0, 0, 0, 0)
    cmds.append(segment)
    body = struct.pack('<8I', 0xFEEDFACF, 0x100000C, subtype, 6, len(cmds),
                       sum(map(len, cmds)), 0, 0) + b''.join(cmds) + classes
    require(len(body) <= off, 'fixture commands overflow')
    body += bytes(off - len(body))
    if signature:
        blob = fixture_superblob(body, signature_slots, page_shift)
        require(len(blob) == sig_size, 'fixture LC_CODE_SIGNATURE size')
        body += blob
    return body


def universal(scheme, marker, fat64=False, **options):
    slices = [signed_slice(scheme, marker, sub, **options) for sub in (0, 0x80000002)]
    offsets = [4096, (4096 + len(slices[0]) + 4095) & ~4095]
    data = struct.pack('>II', 0xCAFEBABF if fat64 else 0xCAFEBABE, 2)
    for sub, off, body in zip((0, 0x80000002), offsets, slices):
        data += (struct.pack('>IIQQII', 0x100000C, sub, off, len(body), 12, 0) if fat64 else
                 struct.pack('>5I', 0x100000C, sub, off, len(body), 12))
    for off, body in zip(offsets, slices):
        data += bytes(off - len(data)) + body
    return data


def member(name, data=b'', mode=0o644, uid=0, gid=0, kind=tarfile.REGTYPE, link=''):
    return dict(name=name, data=data, mode=mode, uid=uid, gid=gid, kind=kind, link=link)


def archive(entries):
    out = io.BytesIO()
    with tarfile.open(fileobj=out, mode='w:gz', format=tarfile.USTAR_FORMAT) as tar:
        for row in entries:
            m = tarfile.TarInfo(row['name'])
            m.mode, m.uid, m.gid = row['mode'], row['uid'], row['gid']
            m.type, m.linkname, m.mtime = row['kind'], row['link'], 0
            m.size = len(row['data']) if m.isfile() else 0
            tar.addfile(m, io.BytesIO(row['data']) if m.isfile() else None)
    return out.getvalue()


def ar_bytes(members):
    out = b'!<arch>\n'
    for name, data in members:
        require(len(name) <= 16, 'fixture ar name too long')
        header = ('%-16s%-12s%-6s%-6s%-8s%-10s`\n' %
                  (name, '0', '0', '0', '100644', len(data))).encode('ascii')
        require(len(header) == 60, 'fixture ar header size')
        out += header + data + (b'\n' if len(data) % 2 else b'')
    return out


class Fixture:
    def __init__(self, scheme):
        self.scheme = scheme
        f = pv.fields((ROOT / 'control').read_text())
        f['Architecture'] = pv.ARCH[scheme]
        f['Depends'] = ('mobilesubstrate | ellekit, preferenceloader, firmware (>= 15.0)' +
                        (', roothide (>= 0.0.9)' if scheme == 'roothide' else ''))
        self.control = [member('control', ''.join(k + ': ' + v + '\n' for k, v in f.items()).encode()),
                        member('postinst', (ROOT / 'layout/DEBIAN/postinst').read_bytes(), 0o755)]
        base = 'var/jb/Library/' if scheme == 'rootless' else 'Library/'
        bundle = base + 'PreferenceBundles/LockScreenBGPrefs.bundle/'
        self.tweak = base + 'MobileSubstrate/DynamicLibraries/LockScreenBG.dylib'
        self.pref = bundle + 'LockScreenBGPrefs'
        self.files = [member(self.tweak, universal(scheme, 'LSBGVideoView'), 0o755),
                      member(self.pref, universal(scheme, 'LSBGRootListController'), 0o755),
                      member(base + 'MobileSubstrate/DynamicLibraries/LockScreenBG.plist',
                             (ROOT / 'LockScreenBG.plist').read_bytes()),
                      member(base + 'PreferenceLoader/Preferences/LockScreenBGPrefs.plist',
                             (ROOT / 'layout/Library/PreferenceLoader/Preferences/LockScreenBGPrefs.plist').read_bytes())]
        self.files += [member(bundle + p.name, p.read_bytes())
                       for p in sorted((ROOT / 'prefs/Resources').iterdir()) if p.is_file()]
        self.refresh_md5()

    def refresh_md5(self):
        self.control = [m for m in self.control if m['name'] != 'md5sums']
        data = ''.join(hashlib.md5(m['data']).hexdigest() + '  ' + m['name'] + '\n'
                       for m in self.files if m['kind'] == tarfile.REGTYPE).encode()
        self.control.append(member('md5sums', data))

    def raw(self):
        return ar_bytes([('debian-binary', b'2.0\n'),
                         ('control.tar.gz', archive(self.control)),
                         ('data.tar.gz', archive(self.files))])

    def write(self, path):
        path = Path(path)
        path.write_bytes(self.raw())
        return path


class OfflineCase(unittest.TestCase):
    def setUp(self):
        self._temp = tempfile.TemporaryDirectory(prefix='lsbg-offline-tests-')
        self.addCleanup(self._temp.cleanup)
        self.tmp = Path(self._temp.name)

    def valid(self, scheme='rootless'):
        fixture = Fixture(scheme)
        path = fixture.write(self.tmp / (scheme + '-SYNTHETIC-NOT-NATIVE.deb'))
        report = vp.check(path, scheme)
        require(report['passed'] is True and report['device_verified'] is False, 'positive fixture check')
        require(report['sha256'] == sha(path.read_bytes()), 'reported package digest')
        return fixture, path

    def bad_package(self, change, reason, scheme='rootless', refresh=False):
        fixture, path = self.valid(scheme)
        change(fixture)
        if refresh:
            fixture.refresh_md5()
        fixture.write(path)
        rejected(lambda: vp.check(path, scheme), reason)

    def source_copy(self):
        dst = self.tmp / 'source'
        shutil.copytree(ROOT, dst, ignore=shutil.ignore_patterns(
            'build-support', '.theos', 'packages', '__pycache__', '*.deb'))
        (dst / 'build-support').mkdir()
        files = {p.relative_to(dst).as_posix(): sha(p.read_bytes())
                 for p in sorted(dst.rglob('*')) if p.is_file()}
        (dst / 'build-support/source-pins.json').write_text(json.dumps({'files': files}))
        require(vs.verify(dst)['passed'] is True, 'temporary source fixture positive control')
        return dst


class MetadataTests(OfflineCase):
    def test_no_assert_statements_in_regression_or_guards(self):
        for path in [Path(__file__), Path(pv.__file__), Path(vp.__file__),
                     Path(vs.__file__), Path(np.__file__), Path(asm.__file__)]:
            tree = ast.parse(path.read_text(), filename=str(path))
            require(not any(isinstance(node, ast.Assert) for node in ast.walk(tree)),
                    'optimization disables an assert in ' + path.name)

    def test_fields_and_require_survive_optimization(self):
        rejected(lambda: pv.require(False, 'explicit guard'), 'explicit guard')
        for text, reason in [('Package: a\nPackage: b\n', 'duplicate'),
                             (' Architecture: x\n', 'bad control'), ('no-colon\n', 'bad control')]:
            with self.subTest(text=text):
                rejected(lambda: pv.fields(text), reason)

    def test_isolated_variants_touch_only_control(self):
        before = {p.relative_to(ROOT).as_posix(): sha(p.read_bytes())
                  for p in ROOT.rglob('*') if p.is_file() and '__pycache__' not in p.parts}
        snapshots = {}
        for scheme in pv.ARCH:
            dst = self.tmp / scheme
            shutil.copytree(ROOT, dst, ignore=shutil.ignore_patterns('__pycache__'))
            report = pv.prepare(dst, scheme)
            require(report['binary_conversion'] is False and report['native_build_required'] is True,
                    'preparation must never claim binary conversion/native output')
            f = pv.fields((dst / 'control').read_text())
            require(f['Architecture'] == pv.ARCH[scheme], 'variant architecture')
            require(('roothide (>= 0.0.9)' in f['Depends']) == (scheme == 'roothide'), 'isolated dependency')
            after = {p.relative_to(dst).as_posix(): sha(p.read_bytes())
                     for p in dst.rglob('*') if p.is_file() and '__pycache__' not in p.parts}
            require({n for n in before if before[n] != after[n]} <= {'control'}, 'runtime/source modified')
            snapshots[scheme] = (dst / 'control').read_bytes()
        require(snapshots['rootless'] != snapshots['roothide'], 'variants not isolated')
        require(all(sha((ROOT / n).read_bytes()) == h for n, h in before.items()), 'original tree modified')

    def test_prepare_rejects_reused_roothide_copy(self):
        dst = self.source_copy()
        pv.prepare(dst, 'roothide')
        rejected(lambda: pv.prepare(dst, 'rootless'), 'clean rootless')

    def test_prepare_wrong_identity(self):
        dst = self.source_copy()
        p = dst / 'control'
        p.write_text(p.read_text().replace(pv.VERSION, '2.6.1'))
        rejected(lambda: pv.prepare(dst, 'rootless'), 'wrong identity')

    def test_prepare_duplicate_control(self):
        dst = self.source_copy()
        (dst / 'layout/DEBIAN/control').write_text('Package: old\n')
        rejected(lambda: pv.prepare(dst, 'roothide'), 'duplicate control')

    def test_prepare_symlink_control(self):
        dst = self.source_copy()
        p = dst / 'control'
        p.rename(dst / 'real-control')
        try:
            p.symlink_to('real-control')
        except (OSError, NotImplementedError) as exc:
            self.skipTest('OS cannot construct symlink fixture: ' + str(exc))
        require(p.is_symlink(), 'symlink fixture construction')
        rejected(lambda: pv.prepare(dst, 'rootless'), 'symlink control')


class SourceTests(OfflineCase):
    def test_real_source_pins_required_no_weakening(self):
        # Deliberately FAILS (not skipped) if parent has not supplied source-pins.json.
        report = vs.verify(ROOT)
        require(report['passed'] is True and report['pinned_files'] > 0, 'actual source verification')

    def test_temporary_source_positive_and_drift(self):
        dst = self.source_copy()
        (dst / 'src/Tweak.xm').write_bytes((dst / 'src/Tweak.xm').read_bytes() + b'\n// drift\n')
        rejected(lambda: vs.verify(dst), 'source drift src/Tweak.xm')

    def test_temporary_source_missing_file(self):
        dst = self.source_copy()
        (dst / 'src/LSBGRepairSupport.h').unlink()
        rejected(lambda: vs.verify(dst), 'missing/symlink src/LSBGRepairSupport.h')

    def test_runtime_contract_even_if_hash_is_recomputed(self):
        dst = self.source_copy()
        p = dst / 'src/Tweak.xm'
        p.write_text(p.read_text().replace('homeEvidence && !gScreenBlanked', 'homeEvidence'))
        manifest = dst / 'build-support/source-pins.json'
        pins = json.loads(manifest.read_text())
        pins['files']['src/Tweak.xm'] = sha(p.read_bytes())
        manifest.write_text(json.dumps(pins))
        rejected(lambda: vs.verify(dst), 'runtime contract homeEvidence && !gScreenBlanked')


class ArchiveTests(OfflineCase):
    def test_real_ar_tar_roundtrip_both_schemes(self):
        for scheme in pv.ARCH:
            with self.subTest(scheme=scheme):
                fixture, path = self.valid(scheme)
                control, data = vp.ar(path.read_bytes())
                controls, _ = vp.unpack(control, True)
                payload, names = vp.unpack(data)
                require('control' in controls and set(payload) <= names, 'real ar/tar roundtrip')
                require(len(payload) == len(fixture.files), 'payload member count')

    def test_ar_rejects_bad_magic_duplicate_extra_truncation_padding(self):
        fixture, path = self.valid()
        raw = path.read_bytes()
        negatives = [(b'invalid' + raw[7:], 'DEB size/signature'),
                     (raw[:-2], 'ar bounds/duplicate'),
                     (ar_bytes([('debian-binary', b'2.0\n'), ('debian-binary', b'2.0\n')]), 'ar bounds/duplicate'),
                     (ar_bytes([('debian-binary', b'2.0\n'), ('extra', b'x')]), 'DEB archive names'),
                     (ar_bytes([('debian-binary', b'3.0\n')]), 'debian version')]
        padded = ar_bytes([('odd', b'x')])
        negatives.append((padded[:-1] + b'X', 'ar padding'))
        for data, reason in negatives:
            with self.subTest(reason=reason):
                rejected(lambda: vp.ar(data), reason)

    def test_tar_rejects_traversal_absolute_duplicate_alias(self):
        for name, reason in [('../escape', 'archive traversal'), ('./../escape', 'archive traversal'),
                             ('/absolute', 'absolute/empty'), ('a//b', 'archive traversal'),
                             ('a/./b', 'archive traversal')]:
            with self.subTest(name=name):
                raw = archive([member(name, b'fixture')])
                rejected(lambda: vp.unpack(raw), reason)
        rejected(lambda: vp.unpack(archive([member('x'), member('./x')])), 'duplicate member')

    def test_tar_symlink_hardlink_fifo_rejected_not_os_fixture_error(self):
        for kind in (tarfile.SYMTYPE, tarfile.LNKTYPE, tarfile.FIFOTYPE):
            with self.subTest(kind=kind):
                raw = archive([member('unsafe', kind=kind, link='../escape')])
                with tarfile.open(fileobj=io.BytesIO(raw)) as tar:
                    require(tar.getmembers()[0].type == kind, 'special archive fixture not constructed')
                rejected(lambda: vp.unpack(raw), 'links/devices forbidden')

    def test_tar_ownership_permissions_jbroot(self):
        for change, reason in [({'uid': 501}, 'ownership must be root'),
                               ({'gid': 20}, 'ownership must be root'),
                               ({'mode': 0o4755}, 'archive permissions'),
                               ({'mode': 0o777}, 'archive permissions'),
                               ({'name': 'Library/.jbroot'}, 'runtime .jbroot')]:
            row = member('regular', b'x')
            row.update(change)
            with self.subTest(change=change):
                rejected(lambda: vp.unpack(archive([row])), reason)
        files, _ = vp.unpack(archive([member('regular', b'x', uid=501)]), require_root_owner=False)
        require(files['regular'][0] == b'x', 'normalization input ownership exception')

    def test_tar_pax_rejected(self):
        out = io.BytesIO()
        with tarfile.open(fileobj=out, mode='w:gz', format=tarfile.PAX_FORMAT) as tar:
            row = tarfile.TarInfo('file')
            row.pax_headers = {'comment': 'explicit nonempty PAX fixture'}
            tar.addfile(row, io.BytesIO(b''))
        rejected(lambda: vp.unpack(out.getvalue()), 'too many members/PAX')

    def test_tar_member_limit(self):
        raw = archive([member('file-%03d' % i) for i in range(101)])
        rejected(lambda: vp.unpack(raw), 'too many members/PAX')

    def test_package_extra_empty_directory_rejected(self):
        self.bad_package(lambda f: f.files.append(member('unexpected-empty', kind=tarfile.DIRTYPE, mode=0o755)),
                         'unexpected empty directory')

    def test_package_allowed_directories_and_root_directory(self):
        fixture, path = self.valid()
        fixture.files += [member('./', kind=tarfile.DIRTYPE, mode=0o755),
                          member('var/jb/Library', kind=tarfile.DIRTYPE, mode=0o755)]
        fixture.write(path)
        require(vp.check(path, 'rootless')['passed'] is True, 'legitimate ancestor directories')

    def test_control_unexpected_empty_directory_rejected(self):
        # Security regression: control directory entries must not bypass the allowlist.
        self.bad_package(lambda f: f.control.append(member('unexpected-empty', kind=tarfile.DIRTYPE, mode=0o755)),
                         'control')

    def test_payload_directory_must_be_executable(self):
        self.bad_package(lambda f: f.files.append(member('var/jb/Library', kind=tarfile.DIRTYPE, mode=0o644)),
                         'permission')


class PackageTests(OfflineCase):
    def test_control_identity_architecture_and_dependencies(self):
        for scheme in pv.ARCH:
            for old, new, reason in [(pv.VERSION, '2.6.1', 'control identity'),
                                     (pv.ARCH[scheme], 'iphoneos-arm', 'control identity'),
                                     ('firmware (>= 15.0)', 'firmware (>= 14.0)', 'dependencies'),
                                     ('mobilesubstrate | ellekit', 'mobilesubstrate', 'dependencies')]:
                with self.subTest(scheme=scheme, new=new):
                    def change(f, old=old, new=new):
                        f.control[0]['data'] = f.control[0]['data'].replace(old.encode(), new.encode())
                    self.bad_package(change, reason, scheme)

    def test_cross_scheme_packages_rejected(self):
        fixture, path = self.valid('rootless')
        rejected(lambda: vp.check(path, 'roothide'), 'control identity')
        fixture, path = self.valid('roothide')
        rejected(lambda: vp.check(path, 'rootless'), 'control identity')

    def test_control_script_allowlist_and_exact_postinst(self):
        self.bad_package(lambda f: f.control.append(member('preinst', b'#!/bin/sh\nexit 0\n', 0o755)),
                         'control directory allowlist')
        def changed(f):
            f.control[1]['data'] += b'echo unsafe\n'
        self.bad_package(changed, 'postinst exact inert source')

    def test_missing_extra_payload_and_wrong_mode(self):
        self.bad_package(lambda f: f.files.pop(), 'payload allowlist')
        self.bad_package(lambda f: f.files.append(member('var/jb/Library/old-pending.deb', b'old')),
                         'payload allowlist')
        self.bad_package(lambda f: f.files[0].update(mode=0o644), 'payload mode')
        self.bad_package(lambda f: f.files[2].update(mode=0o755), 'payload mode')

    def test_plist_resource_and_info_identity(self):
        def changed_plist(f):
            f.files[2]['data'] = plistlib.dumps({'Filter': {'Bundles': ['wrong']}})
        self.bad_package(changed_plist, 'plist source mismatch', refresh=True)
        def changed_resource(f):
            row = next(m for m in f.files if m['name'].endswith('/icon.png'))
            row['data'] += b'bad'
        self.bad_package(changed_resource, 'resource digest icon.png', refresh=True)
        def changed_info(f):
            row = next(m for m in f.files if m['name'].endswith('/Info.plist'))
            info = plistlib.loads(row['data'])
            info['CFBundleVersion'] = '26200'
            row['data'] = plistlib.dumps(info)
        self.bad_package(changed_info, 'Info identity', refresh=True)

    def test_md5_complete_duplicate_bad_syntax_and_mismatch(self):
        def mutate(f, kind):
            row = next(m for m in f.control if m['name'] == 'md5sums')
            lines = row['data'].splitlines(keepends=True)
            if kind == 'missing': row['data'] = b''.join(lines[:-1])
            if kind == 'duplicate': row['data'] += lines[0]
            if kind == 'syntax': row['data'] = b'not a checksum\n'
            if kind == 'mismatch': row['data'] = b'0' * 32 + row['data'][32:]
        for kind, reason in [('missing', 'complete payload checksums'), ('duplicate', 'duplicate md5'),
                             ('syntax', 'md5 syntax'), ('mismatch', 'complete payload checksums')]:
            with self.subTest(kind=kind):
                self.bad_package(lambda f: mutate(f, kind), reason)


class MachOTests(OfflineCase):
    def test_fat64_and_16k_sha256_signature_pages(self):
        for scheme in pv.ARCH:
            raw = universal(scheme, 'LSBGVideoView', fat64=True, page_shift=14)
            require(len(vp.macho(raw, scheme, 'LSBGVideoView')) == 2, 'FAT64 / 16k positive')
            bad = bytearray(raw)
            bad[4096 + 5000] ^= 1
            rejected(lambda: vp.macho(bytes(bad), scheme, 'LSBGVideoView'), 'code page digest')

    def test_synthetic_signed_two_page_dual_arch_positive(self):
        for scheme in pv.ARCH:
            for marker in ('LSBGVideoView', 'LSBGRootListController'):
                with self.subTest(scheme=scheme, marker=marker):
                    raw = universal(scheme, marker)
                    require(FIXTURE_NOTICE in raw, 'synthetic fixture must self-identify')
                    rows = vp.macho(raw, scheme, marker)
                    require(len(rows) == 2 and all(r['code_signature_sha256_pages_valid'] for r in rows),
                            'synthetic SHA256 page verification')

    def test_signed_page_zero_and_second_page_tampering(self):
        for page_offset in (1000, 5000):
            with self.subTest(page_offset=page_offset):
                raw = bytearray(universal('rootless', 'LSBGVideoView'))
                raw[4096 + page_offset] ^= 1
                rejected(lambda: vp.macho(bytes(raw), 'rootless', 'LSBGVideoView'), 'code page digest')

    def test_signature_hash_algorithm_bounds_slots_and_identifier(self):
        base = signed_slice('rootless', 'LSBGVideoView', 0)
        require(vp.code_signature(base, 8192, len(base)-8192) is True, 'signature baseline')
        # Offsets are CodeDirectory fields relative to the real embedded superblob.
        cd = 8192 + 20
        variants = [(cd + 37, b'\x01', 'SHA256 CodeDirectory required'),
                    (cd + 36, b'\x14', 'SHA256 CodeDirectory required'),
                    (cd + 39, b'\x0b', 'SHA256 CodeDirectory required'),
                    (cd + 28, struct.pack('>I', 1), 'signature code limit/slots'),
                    (cd + 32, struct.pack('>I', 8191), 'signature code limit/slots'),
                    (cd + 16, struct.pack('>I', 0xFFFFFFF0), 'signature hash bounds'),
                    (cd + 20, struct.pack('>I', 0), 'signature identifier')]
        for offset, value, reason in variants:
            with self.subTest(reason=reason, offset=offset):
                raw = bytearray(base)
                raw[offset:offset+len(value)] = value
                rejected(lambda: vp.code_signature(bytes(raw), 8192, len(raw)-8192), reason)
        rejected(lambda: vp.code_signature(base, 8192, len(base)), 'signature bounds')

    def test_missing_signature_wrong_minimum_and_class(self):
        for options, marker, reason in [({'signature': False}, 'LSBGVideoView', 'valid code signature'),
                                        ({'minimum': 0xE0000}, 'LSBGVideoView', 'iOS15.0 deployment'),
                                        ({}, 'OtherClass', 'class metadata missing')]:
            with self.subTest(reason=reason):
                raw = universal('rootless', marker, **options)
                rejected(lambda: vp.macho(raw, 'rootless', 'LSBGVideoView'), reason)

    def test_native_path_and_runtime_linkage_rules(self):
        rows = [('rootless', {'dependencies': ['/Library/old.dylib']}, 'unsafe load path'),
                ('rootless', {'dependencies': ['@rpath/../escape.dylib']}, 'unsafe load path'),
                ('rootless', {'dependencies': ['@rpath/unsafe\\lib.dylib']}, 'unsafe load path'),
                ('rootless', {'dependencies': ['@loader_path/.jbroot/usr/lib/libroothide.dylib']}, 'RootHide dep in rootless'),
                ('roothide', {'dependencies': ['/usr/lib/libobjc.A.dylib']}, 'native RootHide runtime linkage'),
                ('roothide', {'dependencies': ['@loader_path/.jbroot/usr/lib/libroothide.dylib', '/var/jb/usr/lib/old.dylib']}, 'cross-scheme rootless path'),
                ('roothide', {'dependencies': ['@loader_path/.jbroot/usr/lib/libroothide.dylib', '@rpath/libroot.dylib']}, 'ordinary libroot in RootHide')]
        for scheme, options, reason in rows:
            with self.subTest(scheme=scheme, reason=reason):
                raw = universal(scheme, 'LSBGVideoView', **options)
                rejected(lambda: vp.macho(raw, scheme, 'LSBGVideoView'), reason)
        for scheme in pv.ARCH:
            raw = universal(scheme, 'LSBGRootListController', install_name='@rpath/wrong')
            rejected(lambda: vp.macho(raw, scheme, 'LSBGRootListController'), 'native Preferences dylib install name')

    def test_fat_bounds_overlap_identity_and_new_arm64e(self):
        base = universal('rootless', 'LSBGVideoView')
        raw = bytearray(base)
        struct.pack_into('>I', raw, 4, 1)
        rejected(lambda: vp.macho(bytes(raw), 'rootless', 'LSBGVideoView'), 'exactly two slices')
        raw = bytearray(base)
        struct.pack_into('>I', raw, 36, 4096)
        rejected(lambda: vp.macho(bytes(raw), 'rootless', 'LSBGVideoView'), 'overlap')
        raw = bytearray(base)
        struct.pack_into('>I', raw, 16, len(raw) + 100)
        rejected(lambda: vp.macho(bytes(raw), 'rootless', 'LSBGVideoView'), 'slice bounds')
        raw = bytearray(base)
        struct.pack_into('<I', raw, 4096 + 4, 7)
        rejected(lambda: vp.macho(bytes(raw), 'rootless', 'LSBGVideoView'), 'slice identity')
        raw = bytearray(base)
        struct.pack_into('>I', raw, 12, 2)
        struct.pack_into('<I', raw, 4096 + 8, 2)
        rejected(lambda: vp.macho(bytes(raw), 'rootless', 'LSBGVideoView'), 'new arm64e ABI required')

    def test_full_deb_rejects_rehashed_md5_code_page_corruption(self):
        def corrupt(f):
            data = bytearray(f.files[0]['data'])
            data[4096 + 5000] ^= 1
            f.files[0]['data'] = bytes(data)
        self.bad_package(corrupt, 'code page digest', refresh=True)


class NormalizeTests(OfflineCase):
    def test_unsafe_tar_rejected_before_any_dpkg_subprocess(self):
        fixture, path = self.valid()
        fixture.files.append(member('../outside', b'unsafe'))
        fixture.write(path)
        before = path.read_bytes()
        with patch.object(np.subprocess, 'run', side_effect=AssertionError('unsafe archive reached extraction')):
            rejected(lambda: np.normalize(path, 'rootless'), 'archive traversal')
        require(path.read_bytes() == before, 'failed normalization changed input')

    def test_bad_signature_normalization_does_not_replace_original(self):
        if not shutil.which('dpkg-deb'):
            self.skipTest('dpkg-deb unavailable: real extraction/build integration not exercised')
        fixture, path = self.valid()
        data = bytearray(fixture.files[0]['data'])
        data[4096 + 5000] ^= 1
        fixture.files[0]['data'] = bytes(data)
        fixture.refresh_md5()
        fixture.write(path)
        before = path.read_bytes()
        rejected(lambda: np.normalize(path, 'rootless'), 'code page digest')
        require(path.read_bytes() == before, 'normalizer overwrote invalid input')

    def test_real_dpkg_normalization_preserves_all_payload_bytes(self):
        if not shutil.which('dpkg-deb'):
            self.skipTest('dpkg-deb unavailable: real extraction/build integration not exercised')
        for scheme in pv.ARCH:
            with self.subTest(scheme=scheme):
                fixture, path = self.valid(scheme)
                for row in fixture.files + fixture.control:
                    row['uid'], row['gid'] = 501, 20
                fixture.files[0]['mode'] = 0o644  # allowed input, must become executable
                fixture.files[2]['mode'] = 0o755  # allowed input, must become data-only
                fixture.write(path)
                rejected(lambda: vp.check(path, scheme), 'ownership must be root')
                before = path.read_bytes()
                _, tar = vp.ar(before)
                payload_before, _ = vp.unpack(tar, require_root_owner=False)
                result = np.normalize(path, scheme)
                _, tar = vp.ar(path.read_bytes())
                payload_after, _ = vp.unpack(tar)
                require({n: b[0] for n, b in payload_before.items()} ==
                        {n: b[0] for n, b in payload_after.items()}, 'actual payload bytes changed')
                require(result['payload_bytes_unchanged'] is True, 'normalizer result flag')
                require(result['original_deb_sha256'] == sha(before), 'normalizer before hash')
                require(result['normalized_deb_sha256'] == sha(path.read_bytes()), 'normalizer after hash')
                require(vp.check(path, scheme)['passed'] is True, 'normalized output validation')


class AssembleTests(OfflineCase):
    def incoming(self):
        incoming = self.tmp / 'incoming'
        incoming.mkdir()
        for scheme, arch in pv.ARCH.items():
            directory = incoming / scheme
            directory.mkdir()
            name = 'com.saoqiang.lockscreenbg_2.6.2~repair1_' + arch + '.deb'
            path = Fixture(scheme).write(directory / name)
            report = vp.check(path, scheme)
            (directory / 'native-verification.json').write_text(json.dumps(report, indent=2) + '\n')
            self.manifest(directory)
        return incoming

    def manifest(self, directory):
        (directory / 'SHA256SUMS').write_text(''.join(
            sha(p.read_bytes()) + '  ' + p.name + '\n'
            for p in sorted(directory.iterdir()) if p.is_file() and p.name != 'SHA256SUMS'))

    def test_synthetic_assembly_fresh_assets_complete_checksums(self):
        incoming = self.incoming()
        out = self.tmp / 'SYNTHETIC-ASSEMBLY-NOT-FOR-RELEASE'
        result = asm.assemble(incoming, out)
        names = {p.name for p in out.iterdir()}
        expected = {'com.saoqiang.lockscreenbg_2.6.2~repair1_' + a + '.deb' for a in pv.ARCH.values()}
        expected |= {'PACKAGE-VERIFICATION.json', 'TEST-BUILD-NOTICE.txt',
                     'LockScreenBG-2.6.2-repair1-source.zip', 'SHA256SUMS'}
        require(names == expected and set(result['assets']) == expected, 'assembly exact assets')
        require(result['device_verified'] is False, 'assembly device claim')
        require('NOT been verified' in (out / 'TEST-BUILD-NOTICE.txt').read_text(), 'test build limitations')
        checks = {}
        for line in (out / 'SHA256SUMS').read_text().splitlines():
            digest, name = line.split('  ', 1)
            require(digest == sha((out / name).read_bytes()), 'assembled asset checksum')
            checks[name] = digest
        require(set(checks) == expected - {'SHA256SUMS'}, 'assembled checksum coverage')
        with zipfile.ZipFile(out / 'LockScreenBG-2.6.2-repair1-source.zip') as archive_file:
            zipped = archive_file.namelist()
            require('LockScreenBG/build-support/test_build.py' in zipped, 'regression source distributed')
            require(not any(n.endswith(('.deb', '.pyc', '.o')) or '/packages/' in n or '/.theos/' in n
                            for n in zipped), 'source archive contains build assets')

    def test_existing_output_never_merged_or_modified(self):
        out = self.tmp / 'old-output'
        out.mkdir()
        (out / 'old-pending.deb').write_bytes(b'OLD DO NOT TOUCH')
        before = {p.name: p.read_bytes() for p in out.iterdir()}
        rejected(lambda: asm.assemble(self.tmp / 'missing-incoming', out), 'never merge old assets')
        require({p.name: p.read_bytes() for p in out.iterdir()} == before, 'old assets were modified')

    def test_extra_old_incoming_asset_rejected(self):
        incoming = self.incoming()
        (incoming / 'rootless/old-pending.deb').write_bytes(b'old')
        out = self.tmp / 'out'
        rejected(lambda: asm.assemble(incoming, out), 'incoming file allowlist')
        require(not out.exists(), 'invalid incoming created output')

    def test_report_tamper_even_with_recomputed_manifest(self):
        incoming = self.incoming()
        directory = incoming / 'roothide'
        report = directory / 'native-verification.json'
        data = json.loads(report.read_text())
        data['device_verified'] = True
        report.write_text(json.dumps(data))
        self.manifest(directory)
        rejected(lambda: asm.assemble(incoming, self.tmp / 'out'), 'native report mismatch')
        require(not (self.tmp / 'out').exists(), 'tampered report created output')

    def test_manifest_tamper_incomplete_duplicate_traversal(self):
        incoming = self.incoming()
        directory = incoming / 'rootless'
        manifest = directory / 'SHA256SUMS'
        good = manifest.read_text()
        lines = good.splitlines(keepends=True)
        cases = [('0' * 64 + good[64:], 'incoming hash'),
                 (lines[0], 'manifest completeness'),
                 (good + lines[0], 'manifest item'),
                 (sha(b'escape') + '  ../escape\n', 'manifest item')]
        for text, reason in cases:
            with self.subTest(reason=reason):
                manifest.write_text(text)
                rejected(lambda: asm.assemble(incoming, self.tmp / 'out'), reason)
                require(not (self.tmp / 'out').exists(), 'bad manifest created output')
        manifest.write_text(good)

    def test_symlink_incoming_asset_rejected(self):
        incoming = self.incoming()
        path = incoming / 'rootless/native-verification.json'
        real = self.tmp / 'real-report.json'
        path.rename(real)
        try:
            path.symlink_to(real)
        except (OSError, NotImplementedError) as exc:
            self.skipTest('OS cannot construct symlink fixture: ' + str(exc))
        require(path.is_symlink(), 'symlink fixture construction')
        rejected(lambda: asm.assemble(incoming, self.tmp / 'out'), 'incoming symlink/nonregular')


class LoadPathHardeningTests(OfflineCase):
    def test_native_tweak_ids_exact_and_cross_scheme_rejected(self):
        ids = {'rootless': '@rpath/LockScreenBG.dylib',
               'roothide': '@loader_path/.jbroot/Library/MobileSubstrate/DynamicLibraries/LockScreenBG.dylib'}
        for scheme in pv.ARCH:
            raw = universal(scheme, 'LSBGVideoView', install_name=ids[scheme])
            require(len(vp.macho(raw, scheme, 'LSBGVideoView')) == 2, 'actual native tweak ID')
            other = 'roothide' if scheme == 'rootless' else 'rootless'
            for wrong in (ids[other], '/tmp/LockScreenBG.dylib', '@rpath/Other.dylib'):
                with self.subTest(scheme=scheme, wrong=wrong):
                    raw = universal(scheme, 'LSBGVideoView', install_name=wrong)
                    rejected(lambda: vp.macho(raw, scheme, 'LSBGVideoView'), 'native tweak dylib install name')

    def test_dependency_path_whitelist_does_not_accept_arbitrary_locations(self):
        bad = ['/tmp/evil.dylib', '/var/mobile/evil.dylib', 'evil.dylib',
               'usr/lib/libobjc.A.dylib', '@unknown/evil.dylib', '@rpath/evil.dylib',
               '/usr/lib/evil.dylib', '/System/Library/Frameworks/Unknown.framework/Unknown']
        for scheme in pv.ARCH:
            standard = ['/usr/lib/libobjc.A.dylib']
            if scheme == 'roothide':
                standard += ['@loader_path/.jbroot/usr/lib/libroothide.dylib']
            for dependency in bad:
                with self.subTest(scheme=scheme, dependency=dependency):
                    raw = universal(scheme, 'LSBGVideoView', dependencies=standard + [dependency])
                    rejected(lambda: vp.macho(raw, scheme, 'LSBGVideoView'),
                             'unsafe load path: unapproved dependency')

    def test_rpath_whitelist_positive_and_negative(self):
        good = {'rootless': ['/var/jb/Library/Frameworks', '/var/jb/usr/lib',
                             '@loader_path/.jbroot/Library/Frameworks', '@loader_path/.jbroot/usr/lib'],
                'roothide': ['@loader_path/.jbroot/Library/Frameworks', '@loader_path/.jbroot/usr/lib']}
        bad = ['/tmp', '/var/mobile', 'relative', '@unknown/usr/lib', '/usr/lib',
               '@rpath/usr/lib', '@loader_path/.jbroot/evil', '@loader_path/../usr/lib']
        for scheme in pv.ARCH:
            raw = universal(scheme, 'LSBGVideoView', rpaths=good[scheme])
            rows = vp.macho(raw, scheme, 'LSBGVideoView')
            require(all(r['rpaths'] == good[scheme] for r in rows), 'legal native rpaths')
            for rpath in bad:
                with self.subTest(scheme=scheme, rpath=rpath):
                    raw = universal(scheme, 'LSBGVideoView', rpaths=[rpath])
                    reason = ('unapproved compatibility rpath' if scheme == 'rootless' and
                              rpath == '@loader_path/.jbroot/evil' else 'unsafe load path')
                    rejected(lambda: vp.macho(raw, scheme, 'LSBGVideoView'), reason)
        raw = universal('roothide', 'LSBGVideoView', rpaths=['/var/jb/usr/lib'])
        rejected(lambda: vp.macho(raw, 'roothide', 'LSBGVideoView'), 'cross-scheme rootless path')

    def test_known_system_and_scheme_runtime_dependencies_positive(self):
        common = ['/usr/lib/libSystem.B.dylib', '/usr/lib/libobjc.A.dylib',
                  '/System/Library/Frameworks/UIKit.framework/UIKit',
                  '/System/Library/Frameworks/Foundation.framework/Foundation']
        extra = {'rootless': ['@rpath/CydiaSubstrate.framework/CydiaSubstrate', '@rpath/libroot.dylib'],
                 'roothide': ['@loader_path/.jbroot/usr/lib/libroothide.dylib',
                              '@loader_path/.jbroot/usr/lib/libsubstrate.dylib']}
        for scheme in pv.ARCH:
            raw = universal(scheme, 'LSBGVideoView', dependencies=common + extra[scheme])
            rows = vp.macho(raw, scheme, 'LSBGVideoView')
            require(all(r['dependencies'] == common + extra[scheme] for r in rows),
                    'known native system/scheme dependency positive')


class SignatureHardeningTests(OfflineCase):
    def mixed(self, signature_slots=((0, 1), (0x1000, 2))):
        raw = signed_slice('rootless', 'LSBGVideoView', 0, signature_slots=signature_slots)
        require(vp.code_signature(raw, 8192, len(raw) - 8192) is True,
                'mixed signature positive control')
        return raw

    def test_primary_sha1_and_alternate_sha256_dual_arch_positive(self):
        for scheme in pv.ARCH:
            for alternate in range(0x1000, 0x1006):
                with self.subTest(scheme=scheme, alternate=alternate):
                    raw = universal(scheme, 'LSBGVideoView', signature_slots=((0, 1), (alternate, 2)))
                    rows = vp.macho(raw, scheme, 'LSBGVideoView')
                    require(len(rows) == 2, 'legal alternate slot with primary SHA1')

    def test_mixed_signature_code_page_corruption(self):
        for offset in (1000, 5000):
            raw = bytearray(self.mixed())
            raw[offset] ^= 1
            rejected(lambda: vp.code_signature(bytes(raw), 8192, len(raw) - 8192), 'code page digest')

    def test_both_sha1_and_sha256_hash_tables_are_verified(self):
        for index in (0, 1):
            with self.subTest(index=index):
                raw = bytearray(self.mixed())
                slot, start = struct.unpack_from('>II', raw, 8192 + 12 + index * 8)
                cd_start = 8192 + start
                hash_offset = struct.unpack_from('>I', raw, cd_start + 16)[0]
                raw[cd_start + hash_offset] ^= 1
                rejected(lambda: vp.code_signature(bytes(raw), 8192, len(raw) - 8192), 'code page digest')

    def test_b2_codedirectory_in_requirements_or_invalid_slot_rejected(self):
        for slot in (2, 3, 0xFFF, 0x1006, 0x10000):
            with self.subTest(slot=slot):
                # Keep a valid primary: failure must concern the extra illegal CD.
                raw = signed_slice('rootless', 'LSBGVideoView', 0,
                                   signature_slots=((0, 2), (slot, 2)))
                rejected(lambda: vp.code_signature(raw, 8192, len(raw) - 8192),
                         'CodeDirectory in invalid signature slot')

    def test_duplicate_signature_slots_rejected(self):
        raw = bytearray(self.mixed())
        struct.pack_into('>I', raw, 8192 + 20, 0)
        rejected(lambda: vp.code_signature(bytes(raw), 8192, len(raw) - 8192),
                 'signature slot bounds/duplicate')

    def test_signature_subblob_overlap_and_index_overlap_rejected(self):
        for index_overlap in (False, True):
            with self.subTest(index_overlap=index_overlap):
                raw = bytearray(self.mixed())
                first_start = struct.unpack_from('>I', raw, 8192 + 16)[0]
                # Distinct slot IDs; duplicate-slot protection alone cannot catch this.
                struct.pack_into('>I', raw, 8192 + 24, 12 if index_overlap else first_start)
                rejected(lambda: vp.code_signature(bytes(raw), 8192, len(raw) - 8192),
                         'signature slot bounds' if index_overlap else 'signature subblob overlap')

    def test_sha1_only_and_missing_primary_rejected(self):
        for slots in (((0, 1),), ((0x1000, 2),), ((0x1000, 1), (0x1001, 2))):
            with self.subTest(slots=slots):
                raw = signed_slice('rootless', 'LSBGVideoView', 0, signature_slots=slots)
                rejected(lambda: vp.code_signature(raw, 8192, len(raw) - 8192),
                         'no primary/SHA256 CodeDirectory')

    def test_signature_version_and_identifier_hash_layout(self):
        base = signed_slice('rootless', 'LSBGVideoView', 0)
        require(vp.code_signature(base, 8192, len(base) - 8192) is True, 'layout positive control')
        cd = 8192 + 20
        for version in (0x20000, 0x20601):
            raw = bytearray(base)
            struct.pack_into('>I', raw, cd + 8, version)
            rejected(lambda: vp.code_signature(bytes(raw), 8192, len(raw) - 8192),
                     'CodeDirectory version/header')
        raw = bytearray(base)
        struct.pack_into('>I', raw, cd + 8, 0x20600)
        struct.pack_into('>I', raw, cd + 4, 100)
        rejected(lambda: vp.code_signature(bytes(raw), 8192, len(raw) - 8192),
                 'CodeDirectory version/header')
        for hashoff, reason in ((0, 'signature hash bounds'), (44, 'signature identifier')):
            raw = bytearray(base)
            struct.pack_into('>I', raw, cd + 16, hashoff)
            rejected(lambda: vp.code_signature(bytes(raw), 8192, len(raw) - 8192), reason)
        raw = bytearray(base)
        hash_offset = struct.unpack_from('>I', raw, cd + 16)[0]
        raw[cd + 44:cd + hash_offset] = b'X' * (hash_offset - 44)
        rejected(lambda: vp.code_signature(bytes(raw), 8192, len(raw) - 8192), 'signature identifier')


def tearDownModule():
    print('OFFLINE_REQUIRE_CALLS=%d optimize=%d synthetic_only=true' %
          (CHECKS, sys.flags.optimize), flush=True)


if __name__ == '__main__':
    unittest.main(verbosity=2)
